#if !arch(x86_64)

import Metal
import MetalSprockets
import MetalSprocketsGaussianSplatShaders
import MetalSprocketsSupport
import simd
import Splats

/// One offscreen PointSplat frame (RFC 0003) as a composable element:
/// clear, stochastic point splatting, and a box-filter resolve into
/// `outTexture`.
///
/// Place it in an element tree (a `Runner`, alongside other passes in one
/// submission) and attach modifiers such as `gpuCounters`. Output at 1 sample
/// per pixel is noisy by design. Accumulate frames (vary `frameSeed`) for
/// a converged image. For live rendering with temporal accumulation use
/// ``PointSplatRenderPipeline``. For one-shot images use
/// ``OffscreenSplatRenderer``.
///
/// Requires 64-bit atomics: Apple9 (A17/M3+) or Mac2 GPU family.
public struct PointSplatComputePass: Element {
    private var source: PointSplatSource
    private var modelMatrix: simd_float4x4
    private var viewMatrix: simd_float4x4
    private var projectionMatrix: simd_float4x4
    private var frameSeed: UInt32
    private var planKey: UInt64
    private var outTexture: MTLTexture
    private var nearPlane: Float
    private var farPlane: Float
    private var backgroundColor: SIMD3<Float>
    private var supersampling: Int
    private var pointsPerThread: Int

    @MSState private var resources: PointSplatResources?
    /// Keeps the caller's splat buffer and output texture resident across frames. The pass only sees raw objects
    /// (for example a `PackedSplatCloud` buffer), so it registers them itself and swaps them when they change.
    @MSState private var inputResidency: InputResidency?

    private struct InputResidency {
        var collection: ResourceCollection
        var allocations: [any MTLAllocation]
    }

    @MSEnvironment(\.device)
    private var environmentDevice

    /// Renders one stochastic frame of `splatCloud` into `outTexture`.
    public init(
        splatCloud: GPUSplatCloud<SparkSplat>,
        modelMatrix: simd_float4x4,
        viewMatrix: simd_float4x4,
        projectionMatrix: simd_float4x4,
        frameSeed: UInt32,
        planKey: UInt64? = nil,
        outTexture: MTLTexture,
        nearPlane: Float = 0.2,
        farPlane: Float = 100.0,
        backgroundColor: SIMD3<Float> = .zero,
        supersampling: Int = 1,
        pointsPerThread: Int = 1
    ) {
        self.init(
            source: PointSplatSource(cloud: splatCloud),
            modelMatrix: modelMatrix,
            viewMatrix: viewMatrix,
            projectionMatrix: projectionMatrix,
            frameSeed: frameSeed,
            planKey: planKey,
            outTexture: outTexture,
            nearPlane: nearPlane,
            farPlane: farPlane,
            backgroundColor: backgroundColor,
            supersampling: supersampling,
            pointsPerThread: pointsPerThread
        )
    }

    /// Renders one stochastic frame from a raw splat buffer. When
    /// `packedBounds` is set, it renders from quantized 18-byte packed splats.
    ///
    /// - Parameters:
    ///   - splats: `SparkSplat` (or packed) splat data.
    ///   - splatCount: Number of splats in `splats`.
    ///   - packedBounds: Dequantization bounds. Set when `splats` holds
    ///     18-byte packed splats.
    ///   - modelMatrix: The scene-level model transform.
    ///   - viewMatrix: The world-to-view matrix.
    ///   - projectionMatrix: The camera projection matrix.
    ///   - frameSeed: Varies the stochastic sampling pattern.
    ///   - planKey: Monotonic per-frame key for frame-plan idempotency.
    ///     Defaults to `frameSeed`. Pass an explicit key when seeds can
    ///     repeat across frames.
    ///   - outTexture: Destination texture. Its size sets the output size.
    ///   - nearPlane: View-space near distance for depth quantization and the near cull.
    ///   - farPlane: View-space far distance for depth quantization.
    ///   - backgroundColor: Color of pixels no point lands on.
    ///   - supersampling: Linear supersampling factor S.
    ///   - pointsPerThread: Points splatted per thread (K).
    public init(
        splats: MTLBuffer,
        splatCount: Int,
        packedBounds: GPSPackedSplatBounds? = nil,
        modelMatrix: simd_float4x4,
        viewMatrix: simd_float4x4,
        projectionMatrix: simd_float4x4,
        frameSeed: UInt32,
        planKey: UInt64? = nil,
        outTexture: MTLTexture,
        nearPlane: Float = 0.2,
        farPlane: Float = 100.0,
        backgroundColor: SIMD3<Float> = .zero,
        supersampling: Int = 1,
        pointsPerThread: Int = 1
    ) {
        self.init(
            source: PointSplatSource(splats: splats, count: splatCount, packedBounds: packedBounds),
            modelMatrix: modelMatrix,
            viewMatrix: viewMatrix,
            projectionMatrix: projectionMatrix,
            frameSeed: frameSeed,
            planKey: planKey,
            outTexture: outTexture,
            nearPlane: nearPlane,
            farPlane: farPlane,
            backgroundColor: backgroundColor,
            supersampling: supersampling,
            pointsPerThread: pointsPerThread
        )
    }

    private init(
        source: PointSplatSource,
        modelMatrix: simd_float4x4,
        viewMatrix: simd_float4x4,
        projectionMatrix: simd_float4x4,
        frameSeed: UInt32,
        planKey: UInt64?,
        outTexture: MTLTexture,
        nearPlane: Float,
        farPlane: Float,
        backgroundColor: SIMD3<Float>,
        supersampling: Int,
        pointsPerThread: Int
    ) {
        self.source = source
        self.modelMatrix = modelMatrix
        self.viewMatrix = viewMatrix
        self.projectionMatrix = projectionMatrix
        self.frameSeed = frameSeed
        self.planKey = planKey ?? UInt64(frameSeed)
        self.outTexture = outTexture
        self.nearPlane = nearPlane
        self.farPlane = farPlane
        self.backgroundColor = backgroundColor
        self.supersampling = max(supersampling, 1)
        self.pointsPerThread = max(pointsPerThread, 1)
    }

    /// Resources are created lazily on the device MetalSprockets publishes via
    /// the environment, and rebuilt when any sizing input changes.
    /// `@MSState` persists them across body evaluations and frames.
    private func validatedResources() throws -> PointSplatResources {
        guard let device = environmentDevice else {
            throw MetalSprocketsError.missingEnvironment("device")
        }
        let validated = try PointSplatResources.reusing(
            resources,
            device: device,
            width: outTexture.width,
            height: outTexture.height,
            splatCount: source.count,
            supersampling: supersampling,
            pointsPerThread: pointsPerThread,
            backgroundColor: backgroundColor
        )
        if validated !== resources {
            resources = validated
        }
        return validated
    }

    private func validatedInputResidency(device: MTLDevice) throws -> ResourceCollection {
        let current: [any MTLAllocation] = source.buffers + [outTexture]
        let currentIdentifiers = current.map { ObjectIdentifier($0) }
        let collection: ResourceCollection
        var previous: [any MTLAllocation] = []
        if let inputResidency, inputResidency.collection.device === device {
            if inputResidency.allocations.map({ ObjectIdentifier($0) }) == currentIdentifiers {
                return inputResidency.collection
            }
            collection = inputResidency.collection
            previous = inputResidency.allocations
        } else {
            collection = try ResourceCollection(device: device)
        }
        for allocation in current {
            try collection.register(allocation)
        }
        // In-flight frames keep their leases, so unregistered objects stay resident until those frames finish.
        for allocation in previous where !currentIdentifiers.contains(ObjectIdentifier(allocation)) {
            collection.unregister(allocation)
        }
        inputResidency = InputResidency(collection: collection, allocations: current)
        return collection
    }

    public var body: some Element {
        get throws {
            let resources = try validatedResources()
            let uniforms = resources.uniforms(source: source, modelMatrix: modelMatrix, viewMatrix: viewMatrix, projectionMatrix: projectionMatrix, depthRange: nearPlane...farPlane, frameSeed: frameSeed)
            // Whole frame runs in one serial compute pass. The splat dispatches
            // are indirect from the GPU-side totals.
            return try ComputePass(label: "PointSplat offscreen") {
                try resources.frameElements(source: source, uniforms: uniforms, seed: frameSeed, planKey: planKey)
                // Resolve box-filters the framebuffer the frame work just wrote.
                EncoderBarrier(after: .dispatch, before: .dispatch)
                try resources.resolveElements(uniforms: uniforms, outTexture: outTexture)
            }
            .useResourceCollection(resources.resourceCollection)
            .useResourceCollection(try validatedInputResidency(device: resources.device))
        }
    }
}

#endif
