#if !arch(x86_64)
import Metal
@testable import MetalSprocketsGaussianSplats
import Testing

@Suite("SplatRenderer support")
struct SplatRendererSupportTests {
    @Test("Point renderer needs Apple9 or Mac2; the others run anywhere")
    func pointRendererNeedsAtomics() {
        let none: (MTLGPUFamily) -> Bool = { _ in false }
        let apple9: (MTLGPUFamily) -> Bool = { $0 == .apple9 }
        let mac2: (MTLGPUFamily) -> Bool = { $0 == .mac2 }
        #expect(!SplatRenderer.pointSplat.isSupported(supportsFamily: none))
        #expect(SplatRenderer.pointSplat.isSupported(supportsFamily: apple9))
        #expect(SplatRenderer.pointSplat.isSupported(supportsFamily: mac2))
        for renderer in SplatRenderer.allCases where renderer != .pointSplat {
            #expect(renderer.isSupported(supportsFamily: none))
        }
    }
}
#endif
