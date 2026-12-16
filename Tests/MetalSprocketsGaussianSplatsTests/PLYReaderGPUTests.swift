#if !arch(x86_64)
import Foundation
import Metal
import MetalSprocketsGaussianSplatShaders
import simd
@testable import Splats
import Testing

@Suite("PLYReaderGPU", .enabled(if: MetalTestSupport.supportsMetal4))
struct PLYReaderGPUTests {
    @Test("GPU decode matches the CPU reference")
    func parityWithCPUReader() throws {
        let url = try #require(Bundle.module.url(forResource: "test-grid", withExtension: "ply", subdirectory: "Fixtures"))
        let device = try #require(MTLCreateSystemDefaultDevice())

        let cpuReader = try PLYSplatReader(url: url)
        var cpuSplats: [SparkSplat] = []
        var cpuSH: [Float] = []
        try cpuReader.read { _, extended in
            cpuSplats.append(SparkSplat(extended.genericSplat))
            extended.sphericalHarmonics?.forEach { cpuSH.append(contentsOf: $0) }
        }

        let gpu = try PLYReaderGPU(device: device).read(url: url)
        let gpuSplats = Array(gpu.splats)
        #expect(gpu.count == cpuSplats.count)
        #expect(gpu.shDegree == cpuReader.shDegree)

        for index in cpuSplats.indices {
            let cpu = cpuSplats[index]
            let decoded = gpuSplats[index]
            #expect(simd_reduce_max(simd_abs(SIMD3<Float>(cpu.position) - SIMD3<Float>(decoded.position))) < 2e-2)
            #expect(simd_reduce_max(simd_abs(SIMD3<Float>(cpu.scale) - SIMD3<Float>(decoded.scale))) < 2e-2)
            #expect(simd_reduce_max(simd_abs(SIMD4<Float>(cpu.rotation) - SIMD4<Float>(decoded.rotation))) < 2e-2)
            for channel in 0..<4 {
                #expect(abs(Int(cpu.color[channel]) - Int(decoded.color[channel])) <= 1)
            }
        }

        let gpuSH = Array(gpu.shCoefficients)
        #expect(gpuSH.count == cpuSH.count)
        for index in cpuSH.indices {
            #expect(abs(cpuSH[index] - gpuSH[index]) < 1e-5)
        }
    }

    // f_rest is channel-major with 24 coefficients per channel. Only the first
    // 15 per channel are kept, and G and B must come from their own blocks.
    @Test("Degree 4 PLY keeps the degree 3 coefficients of each channel")
    func degreeFourCoefficients() throws {
        let names = ["x", "y", "z", "scale_0", "scale_1", "scale_2", "rot_0", "rot_1", "rot_2", "rot_3", "f_dc_0", "f_dc_1", "f_dc_2", "opacity"]
            + (0..<72).map { "f_rest_\($0)" }
        let header = "ply\nformat binary_little_endian 1.0\nelement vertex 1\n" + names.map { "property float \($0)\n" }.joined() + "end_header\n"
        let values: [Float] = [0, 0, 0, -3, -3, -3, 1, 0, 0, 0, 0, 0, 0, 0] + (0..<72).map(Float.init)
        var data = Data(header.utf8)
        values.withUnsafeBytes { data.append(contentsOf: $0) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("degree4-\(UUID().uuidString).ply")
        try data.write(to: url)
        defer {
            try? FileManager.default.removeItem(at: url)
        }

        let device = try #require(MTLCreateSystemDefaultDevice())
        let result = try PLYReaderGPU(device: device).read(url: url)
        #expect(result.shDegree == 3)
        let coefficients = Array(result.shCoefficients)
        #expect(coefficients.count == 45)
        for index in 0..<min(15, coefficients.count / 3) {
            #expect(Array(coefficients[(index * 3)..<(index * 3 + 3)]) == [Float(index), Float(24 + index), Float(48 + index)])
        }
    }
}
#endif
