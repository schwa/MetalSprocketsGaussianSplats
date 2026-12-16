#if !arch(x86_64)

import Metal
import MetalSprockets
import MetalSprocketsGaussianSplatShaders
import simd

// The splats a PointSplat frame reads. Both front ends (PointSplatRenderPipeline
// and PointSplatComputePass) build frames from this, so they cannot drift
// apart (#189). Packed splats have no shIndex, so they render base color only.
struct PointSplatSource {
    var splats: MTLBuffer
    var count: Int
    var shCoefficients: MTLBuffer?
    var shDegree: Int
    var packedBounds: GPSPackedSplatBounds?

    init(cloud: GPUSplatCloud<SparkSplat>) {
        splats = cloud.splats.unsafeMTLBuffer
        count = cloud.count
        shCoefficients = cloud.shCoefficients?.unsafeMTLBuffer
        shDegree = cloud.shCoefficients != nil ? Int(cloud.shDegree) : 0
        packedBounds = nil
    }

    init(splats: MTLBuffer, count: Int, packedBounds: GPSPackedSplatBounds?) {
        self.splats = splats
        self.count = count
        shCoefficients = nil
        shDegree = 0
        self.packedBounds = packedBounds
    }

    var buffers: [MTLBuffer] {
        [splats] + (shCoefficients.map { [$0] } ?? [])
    }
}

extension PointSplatResources {
    // Returns `existing` when it still fits, else new resources.
    static func reusing(_ existing: PointSplatResources?, device: MTLDevice, width: Int, height: Int, splatCount: Int, supersampling: Int, pointsPerThread: Int, backgroundColor: SIMD3<Float>) throws -> PointSplatResources {
        if let existing, existing.device === device, existing.splatCount == splatCount, existing.width == width, existing.height == height,
           existing.supersampling == supersampling, existing.pointsPerThread == pointsPerThread, existing.backgroundColor == backgroundColor {
            return existing
        }
        return try PointSplatResources(
            device: device,
            drawableSize: SIMD2<Float>(Float(width), Float(height)),
            splatCount: splatCount,
            supersampling: supersampling,
            pointsPerThread: pointsPerThread,
            backgroundColor: backgroundColor
        )
    }

    func uniforms(source: PointSplatSource, modelMatrix: simd_float4x4, viewMatrix: simd_float4x4, projectionMatrix: simd_float4x4, depthRange: ClosedRange<Float>, frameSeed: UInt32) -> PointSplatUniforms {
        let cameraPosition = viewMatrix.inverse.columns.3
        return PointSplatUniforms(
            modelMatrix: modelMatrix,
            viewMatrix: viewMatrix,
            projectionMatrix: projectionMatrix,
            drawableSize: SIMD2<Float>(Float(width * supersampling), Float(height * supersampling)),
            nearPlane: depthRange.lowerBound,
            farPlane: depthRange.upperBound,
            splatCount: UInt32(source.count),
            frameSeed: frameSeed,
            capacity: UInt32(distributor.capacity),
            supersampling: UInt32(supersampling),
            pointsPerThread: UInt32(pointsPerThread),
            cameraPosition: SIMD3<Float>(cameraPosition.x, cameraPosition.y, cameraPosition.z),
            shDegree: UInt32(source.shDegree),
            occlusionPhase: 0,
            pyramidLevels: UInt32(pyramidLevels),
            packedSplats: source.packedBounds == nil ? 0 : 1,
            // Temporal point reuse (RFC 0005 §4) is disabled. Seeding from the
            // resolve chains seeded history recursively, so stale surfaces
            // persist for several frames during rotation (#107).
            reuseFactor: 0
        )
    }

    func frameElements(source: PointSplatSource, uniforms: PointSplatUniforms, seed: UInt32, planKey: UInt64) throws -> AnyElement {
        let plan = framePlan(planKey: planKey, splats: source.splats)
        return try frameElements(
            uniforms: uniforms,
            splats: source.splats,
            shBuffer: source.shCoefficients ?? dummySHBuffer,
            seed: seed,
            packedBounds: source.packedBounds ?? GPSPackedSplatBounds(),
            plan: plan
        )
    }
}

#endif
