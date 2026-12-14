#import "GaussianSplatShaders.h"

#import <metal_stdlib>

using namespace metal;

// GPU splat sort: an 8-bit LSD radix over a 16-bit or 32-bit depth key.
// Two or four passes sort the key. Ported from the GPUSort benchmark
// project's 8-bit radix (the steady iOS winner), specialized to build and carry
// `IndexedDistance` payloads. Intermediate records are `uint2` (see SplatGPUSort.h).

namespace SplatGPUSort {

constant uint RADIX = 256;
constant bool use_float32_keys [[function_constant(7)]];
constant bool fc_use_radial_distance [[function_constant(8)]];
constant bool USE_RADIAL_DISTANCE = is_function_constant_defined(fc_use_radial_distance) ? fc_use_radial_distance : false;

inline uint floatFlip32(uint bits) {
    return bits ^ ((bits & 0x80000000u) ? 0xFFFFFFFFu : 0x80000000u);
}

inline uint floatUnflip32(uint bits) {
    return (bits & 0x80000000u) ? (bits ^ 0x80000000u) : ~bits;
}

// Maps an IEEE-754 half bit-pattern to a ushort that sorts in ascending order,
// negatives included. Branchless. Mirrors floatFlip16() on the Swift side.
inline ushort floatFlip16(ushort f) {
    ushort mask = ushort(short(f) >> 15) | 0x8000u;
    return f ^ mask;
}

inline ushort floatUnflip16(ushort u) {
    return (u & 0x8000u) ? (u ^ 0x8000u) : ushort(~u);
}

// Frustum test in clip space (Metal depth range [0, w]). `guardBand` keeps
// splats whose center is just outside the edges, because their quad can still
// reach in. The dominant, artifact-free cull is `clip.w <= 0`. These are
// splats behind the eye, which for an interior view are about half of them.
inline bool splatPassesCull(float4 clip, float guardBand) {
    if (clip.w <= 0.0) return false;                       // behind camera / at eye
    float wx = clip.w * (1.0 + guardBand);
    if (clip.x < -wx || clip.x > wx) return false;         // left / right
    if (clip.y < -wx || clip.y > wx) return false;         // bottom / top
    if (clip.z > clip.w) return false;                     // beyond far plane
    if (clip.z < -guardBand * clip.w) return false;        // behind near plane
    return true;
}

// Reset the indirect draw arguments before culling. The layout matches
// MTLDrawPrimitivesIndirectArguments { vertexCount, instanceCount, vertexStart,
// baseInstance }. instanceCount is the atomic survivor counter. The cull kernel
// increments it and the render pass draws with it.
//
// Stable pre-sort compaction (3 phases): mark -> scan blocks -> scatter. Culled
// splats are dropped before the radix, so the sort processes only survivors.
// Survivors keep their original gid order, so equal-key ties stay temporally
// stable (no shimmer). Blocks are fixed contiguous ranges of COMPACT_BLOCK
// elements. Block index == threadgroup index, so the dispatch must be uniform.
constant ushort kMaxSurvivorKey = 0xFFFEu;
constant uint COMPACT_BLOCK = 512;

// Phase 1: per-splat cull + distance. Survivors are compacted within their block
// as they are produced. A simd-prefix scan of the alive flags ranks each
// survivor, which lands at records[block*COMPACT_BLOCK + rank]. Culled splats
// write nothing (their record slots stay stale and are never read), so this pass
// and the global scatter after it touch only survivor records instead of the
// full splat count. blockCounts[block] gets the survivor tally.
kernel void splatCullMark(device const SparkSplat  *splats      [[buffer(0)]],
                          device uint2             *records     [[buffer(1)]],
                          constant SplatDistanceParams &p        [[buffer(2)]],
                          device uint              *blockCounts  [[buffer(3)]],
                          uint gid     [[thread_position_in_grid]],
                          uint lid     [[thread_position_in_threadgroup]],
                          uint groupId [[threadgroup_position_in_grid]],
                          uint lane    [[thread_index_in_simdgroup]],
                          uint warp    [[simdgroup_index_in_threadgroup]],
                          uint warps   [[simdgroups_per_threadgroup]]) {
    threadgroup uint warpTotals[COMPACT_BLOCK / 32];
    threadgroup uint tgTotal;

    bool alive = false;
    uint2 rec = uint2(0u, 0u);
    if (gid < p.numElements) {
        float3 position = float3(splats[gid].position);
        float4 viewPos = p.modelView * float4(position, 1.0);
        alive = (p.cullEnabled == 0) || splatPassesCull(p.projection * viewPos, p.guardBand);
        if (!alive && p.viewCount > 1) {
            // Stereo: keep splats visible to either eye, so per-eye visibility
            // never causes incorrect culling.
            float4 viewPos1 = p.modelView1 * float4(position, 1.0);
            alive = splatPassesCull(p.projection1 * viewPos1, p.guardBand);
        }
        // Negative so farther sorts first, matching view-space z.
        float depth = USE_RADIAL_DISTANCE ? -length(viewPos.xyz) : viewPos.z;
        float distance = depth * (p.reversed ? -1.0 : 1.0);
        uint key = use_float32_keys
            ? floatFlip32(as_type<uint>(distance))
            : uint(min(floatFlip16(as_type<ushort>(half(distance))), kMaxSurvivorKey));
        rec = uint2(key, p.indexBase + gid);
    }

    // Exclusive scan of alive flags -> stable in-block rank (gid order).
    uint flag = alive ? 1u : 0u;
    uint lanePrefix = simd_prefix_exclusive_sum(flag);
    if (lane == 31) { warpTotals[warp] = lanePrefix + flag; }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    if (warp == 0) {
        uint v = (lane < warps) ? warpTotals[lane] : 0u;
        uint pfx = simd_prefix_exclusive_sum(v);
        if (lane < warps) { warpTotals[lane] = pfx; }
        if (lane == warps - 1) { tgTotal = pfx + v; }
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);

    uint block = p.blockOffset + groupId;
    if (alive) { records[block * COMPACT_BLOCK + warpTotals[warp] + lanePrefix] = rec; }
    if (lid == 0) { blockCounts[block] = tgTotal; }
}

// Phase 2 (single thread): exclusive prefix sum of the per-block survivor counts
// -> blockBase, and the grand total into the indirect draw args. The layout
// matches MTLDrawPrimitivesIndirectArguments { vertexCount, instanceCount,
// vertexStart, baseInstance }. instanceCount is the survivor count the render
// pass draws.
kernel void splatCompactScanBlocks(device const uint *blockCounts [[buffer(0)]],
                                   device uint        *blockBase   [[buffer(1)]],
                                   device uint        *drawArgs    [[buffer(2)]],
                                   constant uint      &numBlocks   [[buffer(3)]],
                                   uint gid [[thread_position_in_grid]]) {
    if (gid != 0) return;
    uint running = 0;
    for (uint b = 0; b < numBlocks; b++) {
        blockBase[b] = running;
        running += blockCounts[b];
    }
    drawArgs[0] = 4;         // vertexCount: quad as a 4-vertex triangle strip
    drawArgs[1] = running;   // instanceCount: survivor count
    drawArgs[2] = 0;         // vertexStart
    drawArgs[3] = 0;         // baseInstance
}

// Phase 3: copy each block's (already block-compact) survivors to their global
// position. Block order + in-block rank order == original gid order => stable.
// Barrier-free: every thread either copies one survivor record or exits.
kernel void splatCompactScatter(device const uint2 *inRecords   [[buffer(0)]],
                                device uint2       *outRecords  [[buffer(1)]],
                                device const uint  *blockBase   [[buffer(2)]],
                                device const uint  *blockCounts [[buffer(3)]],
                                uint lid     [[thread_position_in_threadgroup]],
                                uint groupId [[threadgroup_position_in_grid]]) {
    if (lid < blockCounts[groupId]) {
        outRecords[blockBase[groupId] + lid] = inRecords[groupId * COMPACT_BLOCK + lid];
    }
}

// One threadgroup per tile: cooperative digit histogram in threadgroup memory.
// hist layout is digit-major: hist[digit * numTiles + tile].
kernel void splatRadixHistogram(device const uint2 *records [[buffer(0)]],
                                device uint         *hist    [[buffer(1)]],
                                constant SplatSortParams &p   [[buffer(2)]],
                                device const uint   *drawArgs [[buffer(3)]],
                                uint tile  [[threadgroup_position_in_grid]],
                                uint lid   [[thread_position_in_threadgroup]],
                                uint tsize [[threads_per_threadgroup]]) {
    uint numElements = drawArgs[1];   // survivor count (compacted to the front)
    threadgroup atomic_uint tgHist[256];
    for (uint d = lid; d < RADIX; d += tsize) {
        atomic_store_explicit(&tgHist[d], 0u, memory_order_relaxed);
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);

    uint start = tile * p.elementsPerTile;
    uint end   = min(start + p.elementsPerTile, numElements);
    for (uint i = start + lid; i < end; i += tsize) {
        uint digit = (records[i].x >> p.shift) & 0xFFu;
        atomic_fetch_add_explicit(&tgHist[digit], 1u, memory_order_relaxed);
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);

    for (uint d = lid; d < RADIX; d += tsize) {
        hist[d * p.numTiles + tile] = atomic_load_explicit(&tgHist[d], memory_order_relaxed);
    }
}

// One thread per digit: exclusive prefix sum of that digit's counts across tiles,
// and the per-digit total.
kernel void splatRadixScanOffsets(device const uint *hist     [[buffer(0)]],
                                  device uint        *offset   [[buffer(1)]],
                                  device uint        *total    [[buffer(2)]],
                                  constant SplatSortParams &p    [[buffer(3)]],
                                  device const uint  *drawArgs  [[buffer(4)]],
                                  uint digit [[thread_position_in_grid]]) {
    if (digit >= RADIX) return;
    // Only tiles that cover survivors were histogrammed, so scan just those.
    // Tiles past the survivors are all zero, so `running` (the digit total)
    // stays the same, and their unused offsets need no write.
    uint usedTiles = min((drawArgs[1] + p.elementsPerTile - 1) / p.elementsPerTile, p.numTiles);
    uint running = 0;
    uint base = digit * p.numTiles;
    for (uint t = 0; t < usedTiles; t++) {
        offset[base + t] = running;
        running += hist[base + t];
    }
    total[digit] = running;
}

// Single thread: exclusive prefix sum of the 256 digit totals.
kernel void splatRadixScanDigitBase(device const uint *total     [[buffer(0)]],
                                    device uint        *digitBase [[buffer(1)]],
                                    uint gid [[thread_position_in_grid]]) {
    if (gid != 0) return;
    uint running = 0;
    for (uint d = 0; d < RADIX; d++) {
        digitBase[d] = running;
        running += total[d];
    }
}

// When set, the scatter writes decoded IndexedDistance records (the same 8-byte
// stride as uint2) instead of raw sort records. The final radix pass then
// replaces the separate splatDecodeIndices kernel and its full-buffer roundtrip.
constant bool decode_output [[function_constant(6)]];

// One SIMD-group per tile: stable scatter into the output buffer. Lane order +
// chunk order == input order => stable.
kernel void splatRadixScatter(device const uint2 *inRecords  [[buffer(0)]],
                              device uint2        *outRecords [[buffer(1)]],
                              device const uint   *offset     [[buffer(2)]],
                              device const uint   *digitBase  [[buffer(3)]],
                              constant SplatSortParams &p      [[buffer(4)]],
                              device const uint   *drawArgs    [[buffer(5)]],
                              // cloudBases[c] = global index of cloud c's first splat (ascending).
                              constant uint       *cloudBases  [[buffer(6), function_constant(decode_output)]],
                              constant uint       &cloudCount  [[buffer(7), function_constant(decode_output)]],
                              uint tile  [[threadgroup_position_in_grid]],
                              uint lane  [[thread_position_in_threadgroup]],
                              uint tsize [[threads_per_threadgroup]]) {
    uint numElements = drawArgs[1];   // survivor count (compacted to the front)
    threadgroup uint cursor[256];
    for (uint d = lane; d < RADIX; d += tsize) {
        cursor[d] = digitBase[d] + offset[d * p.numTiles + tile];
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);

    uint start = tile * p.elementsPerTile;
    uint end   = min(start + p.elementsPerTile, numElements);
    // Guard the unsigned subtraction. When the sort count (survivor count) is
    // smaller than the full-count tile grid, tiles past the survivors have
    // start > numElements, and `end - start` can underflow to a huge uint.
    uint n     = end > start ? end - start : 0u;

    for (uint chunk = 0; chunk < p.elementsPerTile; chunk += tsize) {
        uint local  = chunk + lane;
        bool active = local < n;
        uint2 rec   = active ? inRecords[start + local] : uint2(0u, 0u);
        uint digit  = active ? ((rec.x >> p.shift) & 0xFFu) : 0u;

        // Rank same-digit peers with per-bit ballots: peers = active lanes whose
        // digit matches on every bit. 8 ballots + popcounts instead of a
        // 32-iteration shuffle loop. Lane order within peers is preserved, so the
        // scatter stays stable.
        uint peers = uint((simd_vote::vote_t)simd_ballot(active));
        for (uint b = 0; b < 8; b++) {
            bool bit = (digit >> b) & 1u;
            uint ball = uint((simd_vote::vote_t)simd_ballot(bit));
            peers &= bit ? ball : ~ball;
        }
        uint rank  = popcount(peers & ((1u << lane) - 1u));
        uint total = popcount(peers);

        threadgroup_barrier(mem_flags::mem_threadgroup);
        uint base = active ? cursor[digit] : 0u;
        if (active) {
            if (decode_output) {
                IndexedDistance out;
                // Binary search for the last cloud whose base <= rec.y.
                uint low = 0;
                uint high = cloudCount - 1;
                while (low < high) {
                    uint middle = (low + high + 1) / 2;
                    if (cloudBases[middle] <= rec.y) { low = middle; } else { high = middle - 1; }
                }
                out.splatIndex = rec.y - cloudBases[low];
                out.cloudIndex = ushort(low);
                out.sortDepth = use_float32_keys
                    ? half(as_type<float>(floatUnflip32(rec.x)))
                    : as_type<half>(floatUnflip16(ushort(rec.x & 0xFFFFu)));
                ((device IndexedDistance *)outRecords)[base + rank] = out;
            } else {
                outRecords[base + rank] = rec;
            }
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        if (active && rank == 0) cursor[digit] += total;
        threadgroup_barrier(mem_flags::mem_threadgroup);
    }
}

} // namespace SplatGPUSort
