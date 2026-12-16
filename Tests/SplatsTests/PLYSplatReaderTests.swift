import Foundation
import MetalSprocketsGaussianSplatShaders
@testable import Splats
import Testing

@Suite
struct PLYSplatReaderTests {
    @Test
    func testPLYSplatReader() throws {
        let url = Bundle.module.url(forResource: "test-grid", withExtension: "ply", subdirectory: "Fixtures")!
        let data = try Data(contentsOf: url)
        let reader = try PLYSplatReader(data: data)

        #expect(reader.splatCount == 100)

        var splats: [GenericSplat] = []
        try reader.read { _, extendedSplat in
            splats.append(extendedSplat.genericSplat)
        }

        #expect(splats.count == 100)

        let first = splats[0]
        #expect(first.position.x.isFinite)
        #expect(first.position.y.isFinite)
        #expect(first.position.z.isFinite)
        #expect(first.color.w > 0) // Has alpha
    }

    // f_rest is channel-major with 24 coefficients per channel. Only the first
    // 15 per channel are kept, and G and B must come from their own blocks.
    @Test("Degree 4 PLY keeps the degree 3 coefficients of each channel")
    func degreeFourCoefficients() throws {
        let reader = try PLYSplatReader(data: Self.degreeFourPLY())
        #expect(reader.shDegree == 3)
        var coefficients: [[Float]] = []
        try reader.read { _, extended in
            coefficients = extended.sphericalHarmonics ?? []
        }
        #expect(coefficients.count == 15)
        for (index, rgb) in coefficients.enumerated() {
            #expect(rgb == [Float(index), Float(24 + index), Float(48 + index)])
        }
    }

    // One splat with f_rest_i = i.
    static func degreeFourPLY() -> Data {
        let names = ["x", "y", "z", "scale_0", "scale_1", "scale_2", "rot_0", "rot_1", "rot_2", "rot_3", "f_dc_0", "f_dc_1", "f_dc_2", "opacity"]
            + (0..<72).map { "f_rest_\($0)" }
        let header = "ply\nformat binary_little_endian 1.0\nelement vertex 1\n" + names.map { "property float \($0)\n" }.joined() + "end_header\n"
        let values: [Float] = [0, 0, 0, -3, -3, -3, 1, 0, 0, 0, 0, 0, 0, 0] + (0..<72).map(Float.init)
        var data = Data(header.utf8)
        values.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}
