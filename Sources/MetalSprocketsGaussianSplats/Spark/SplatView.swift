#if !arch(x86_64)
import GeometryLite3D
import Metal
import MetalSprockets
import MetalSprocketsGaussianSplatShaders
import MetalSprocketsUI
import simd
import Splats
import SwiftUI

/// A SwiftUI view that renders a Gaussian splat cloud with the Spark renderer.
///
/// `SplatView` sorts, culls, and renders on the GPU each frame, so the caller does
/// not manage sorting.
///
/// ## Basic Usage
///
/// ```swift
/// struct MyView: View {
///     let device = MTLCreateSystemDefaultDevice()!
///     let splatCloud: GPUSplatCloud<SparkSplat>
///
///     @State private var cameraMatrix = simd_float4x4(translation: [0, 0, 3])
///
///     var body: some View {
///         SplatView(
///             splatCloud: splatCloud,
///             cameraMatrix: cameraMatrix,
///             modelMatrix: .identity,
///             projection: PerspectiveProjection(verticalAngleOfView: .degrees(60), depthMode: .standard(zClip: 0.01...1_000))
///         )
///         .interactiveCamera(cameraMatrix: $cameraMatrix, mode: .turntable())
///     }
/// }
/// ```
///
/// ## Known Issues
///
/// On macOS, `.toolbar` or a `NavigationStack` wrapper can leave the underlying
/// `MTKView` with a zero initial size. Then nothing renders until the window is
/// resized. This is a MetalSprockets `RenderView` bug (MetalSprockets#311).
/// Until the fix lands upstream, put the UI controls in an `.overlay` instead of
/// a toolbar, like the demo app does.
public struct SplatView: View {
    private let splatClouds: [GPUSplatCloud<SparkSplat>]
    // The tile, stochastic, and Point renderers draw only the first cloud.
    private var splatCloud: GPUSplatCloud<SparkSplat> { splatClouds[0] }
    private let cameraMatrix: simd_float4x4
    private let modelMatrix: simd_float4x4
    private let projection: PerspectiveProjection

    @Environment(\.splatRenderer) private var renderer
    @Environment(\.displayScale) private var displayScale

    @State private var pointSplatStatistics = PointSplatStatistics()
    @State private var pointSplatReprojection = true
    @State private var pointSplatSupersamplingSetting = 2
    @State private var pointSplatPointsPerThreadSetting = 16
    /// Scratch and output buffers for the GPU sorter (``SplatRenderer/sparkGPU``).
    @State private var sortResources: GPUSortResources
    /// Seed for the noise pattern of the stochastic renderer. It advances once
    /// per camera or model change, so the pattern varies during motion but
    /// freezes when the view is stationary. This removes constant shimmer (#51).
    @State private var stochasticSeed: UInt32 = 0
    /// MetalFX upscale factor for ``SplatRenderer/sparkGPU``. 1 disables it.
    private let metalFXScale: Float
    private let sortMetric: SplatSortMetric
    /// Reduced-size and upscaled targets; nil when MetalFX is off or unsupported.
    @State private var metalFXTargets: MetalFXUpscaleTargets?
    private let device: MTLDevice
    @State private var renderedDrawableSize: CGSize = .zero

    /// Creates a `SplatView` that renders the given splat cloud.
    ///
    /// - Parameters:
    ///   - splatCloud: The GPU splat cloud to render.
    ///   - cameraMatrix: The camera-to-world transform matrix.
    ///   - modelMatrix: The model-to-world transform matrix.
    ///   - projection: The perspective projection to use for rendering.
    ///   - metalFXScale: For the Spark GPU renderer, values above 1 render at
    ///     `size / metalFXScale` and upscale with MetalFX. Ignored when the
    ///     device does not support MetalFX spatial scaling.
    public init(
        splatCloud: GPUSplatCloud<SparkSplat>,
        cameraMatrix: simd_float4x4,
        modelMatrix: simd_float4x4 = .identity,
        sortPrecision: SplatSortPrecision = .float16,
        sortMetric: SplatSortMetric = .viewDepth,
        metalFXScale: Float = 1,
        projection: PerspectiveProjection = PerspectiveProjection(
            verticalAngleOfView: .degrees(60),
            depthMode: .standard(zClip: 0.01 ... 1_000)
        )
    ) {
        self.init(
            splatClouds: [splatCloud],
            cameraMatrix: cameraMatrix,
            modelMatrix: modelMatrix,
            sortPrecision: sortPrecision,
            sortMetric: sortMetric,
            metalFXScale: metalFXScale,
            projection: projection
        )
    }

    /// Creates a `SplatView` that depth-sorts several clouds together. Only
    /// ``SplatRenderer/sparkGPU`` draws all of them; the other renderers draw
    /// the first cloud.
    public init(
        splatClouds: [GPUSplatCloud<SparkSplat>],
        cameraMatrix: simd_float4x4,
        modelMatrix: simd_float4x4 = .identity,
        sortPrecision: SplatSortPrecision = .float16,
        sortMetric: SplatSortMetric = .viewDepth,
        metalFXScale: Float = 1,
        projection: PerspectiveProjection = PerspectiveProjection(
            verticalAngleOfView: .degrees(60),
            depthMode: .standard(zClip: 0.01 ... 1_000)
        )
    ) {
        precondition(!splatClouds.isEmpty, "Must have at least one splat cloud")
        self.splatClouds = splatClouds
        self.cameraMatrix = cameraMatrix
        self.modelMatrix = modelMatrix
        self.projection = projection
        self.metalFXScale = metalFXScale
        self.sortMetric = sortMetric
        let device = MTLCreateSystemDefaultDevice()!
        self.device = device
        _sortResources = State(initialValue: try! GPUSortResources(device: device, capacity: GPUSortResources.requiredCapacity(for: splatClouds), precision: sortPrecision))
        let useMetalFX = metalFXScale > 1 && MetalFXUpscale.isSupported(device: device)
        _metalFXTargets = State(initialValue: useMetalFX ? try? MetalFXUpscaleTargets(device: device) : nil)
    }

    public var body: some View {
        // Reading the size makes a resize update the view, which requests a
        // frame. Remove when MetalSprockets#606 is fixed.
        // swiftlint:disable:next redundant_discardable_let
        let _ = renderedDrawableSize
        RenderView { context, drawableSize in
            if renderer == .pointSplat {
                // Point accumulates over frames, so it keeps drawing.
                context.requestFrame()
            }
            return try frame(context: context, drawableSize: drawableSize)
        }
        // Draw only when SwiftUI updates the view (camera, model, renderer,
        // size) instead of every display refresh (#159).
        .metalIsPaused(true)
        .onDrawableSizeChange { renderedDrawableSize = $0 }
        .overlay(alignment: .top) {
            if splatClouds.count > 1, renderer != .sparkGPU {
                Text("Only the Spark GPU renderer draws multiple clouds. Showing the first.")
                    .font(.caption)
                    .padding(8)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(.white)
                    .padding()
            }
        }
        .overlay(alignment: .bottomLeading) {
            if renderer == .tileBased {
                Text("Work in progress")
                    .font(.caption)
                    .padding(8)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(.white)
                    .padding()
            }
            if renderer == .pointSplat {
                if renderer.isSupported(on: device) {
                    pointSplatStats
                } else {
                    Text("The Point renderer needs an Apple9 or Mac2 GPU.")
                        .font(.caption)
                        .padding(8)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(.white)
                        .padding()
                }
            }
            if renderer == .sparkGPU {
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                    let total = splatClouds.reduce(0) { $0 + $1.count }
                    let survivors = min(sortResources.lastSurvivorCount, total)
                    let culledPercent = total > 0 ? Double(total - survivors) / Double(total) * 100 : 0
                    Group {
                        #if os(macOS)
                        Form {
                            LabeledContent("Splats", value: "\(survivors.formatted()) / \(total.formatted())")
                            LabeledContent("Culled", value: "\(culledPercent.formatted(.number.precision(.fractionLength(1))))%")
                        }
                        #else
                        VStack(spacing: 4) {
                            LabeledContent("Splats", value: "\(survivors.formatted()) / \(total.formatted())")
                            LabeledContent("Culled", value: "\(culledPercent.formatted(.number.precision(.fractionLength(1))))%")
                        }
                        .fixedSize()
                        #endif
                    }
                    .monospacedDigit()
                    .padding(8)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(.white)
                    .padding()
                }
            }
        }
        .metalColorPixelFormat(.bgra8Unorm_srgb)
        .metalDepthStencilPixelFormat(renderer == .stochastic ? .depth32Float : .invalid)
        .onChange(of: cameraMatrix) {
            stochasticSeed &+= 1
        }
        .onChange(of: modelMatrix) {
            stochasticSeed &+= 1
        }
    }

    /// PointSplat constants overlay: splat count, sampling settings, and the
    /// derived per-frame point budget for the current view size.
    @ElementBuilder
    private func frame(context: RenderViewContext, drawableSize: CGSize) throws -> some Element {
        let projectionMatrix = projection.projectionMatrix(for: drawableSize)
        let size = SIMD2<Float>(Float(drawableSize.width), Float(drawableSize.height))
        switch renderer {
        case .sparkGPU:
            if let metalFXTargets {
                let outputSize = SIMD2<Int>(Int(drawableSize.width), Int(drawableSize.height))
                let inputSize = SIMD2<Int>(max(1, Int((size.x / metalFXScale).rounded())), max(1, Int((size.y / metalFXScale).rounded())))
                try MetalFXUpscaledContent(targets: metalFXTargets, inputSize: inputSize, outputSize: outputSize, pixelFormat: .bgra8Unorm_srgb) {
                    try GPUSortedSplatRenderPipeline(
                        splatClouds: splatClouds,
                        projectionMatrices: [projectionMatrix],
                        modelMatrix: modelMatrix,
                        cameraMatrices: [cameraMatrix],
                        drawableSize: SIMD2<Float>(inputSize),
                        sortMetric: sortMetric,
                        resources: sortResources
                    )
                }
            } else {
                try GPUSortedSplatRenderPipeline(
                    splatClouds: splatClouds,
                    projectionMatrices: [projectionMatrix],
                    modelMatrix: modelMatrix,
                    cameraMatrices: [cameraMatrix],
                    drawableSize: size,
                    sortMetric: sortMetric,
                    resources: sortResources
                )
            }
        case .tileBased:
            try TileBasedSplatPass(
                splatCloud: splatCloud,
                projection: projection,
                drawableSize: size,
                cameraMatrix: cameraMatrix,
                modelMatrix: modelMatrix,
                sortMetric: sortMetric
            )
        case .stochastic:
            try RenderPass {
                try StochasticSplatRenderPipeline(
                    splatCloud: splatCloud,
                    projectionMatrix: projectionMatrix,
                    modelMatrix: modelMatrix,
                    cameraMatrix: cameraMatrix,
                    drawableSize: size,
                    frameTime: stochasticSeed
                )
                .depthCompare(function: .less, writes: true)
            }
            .renderPassDescriptorModifier { descriptor in
                descriptor.renderTargetArrayLength = 1
            }
        case .pointSplat:
            // PointSplat's fixed-point depth needs a finite range. Derive
            // it from the projection. Reversed-infinite-Z gets a finite far
            // value only for quantization.
            let depthRange: ClosedRange<Float> = switch projection.depthMode {
            case .standard(let zClip), .reversed(let zClip):
                zClip
            case .reversedInfinite(let zNear):
                zNear...1_000
            }
            // Throwing here would be fatal in RenderView (#171), so draw nothing.
            if renderer.isSupported(on: device) {
                try PointSplatRenderPipeline(
                    splatCloud: splatCloud,
                    projectionMatrix: projectionMatrix,
                    modelMatrix: modelMatrix,
                    cameraMatrix: cameraMatrix,
                    drawableSize: size,
                    frameIndex: UInt32(truncatingIfNeeded: context.frameUniforms.index),
                    configuration: .init(
                        depthRange: depthRange,
                        supersampling: pointSplatSupersamplingSetting,
                        pointsPerThread: pointSplatPointsPerThreadSetting,
                        reprojection: pointSplatReprojection,
                        statistics: pointSplatStatistics
                    )
                )
            }
        }
    }

    private var pointSplatStats: some View {
        GeometryReader { proxy in
            let supersampling = pointSplatSupersamplingSetting
            let pointsPerThread = pointSplatPointsPerThreadSetting
            let pixelWidth = Int(proxy.size.width * displayScale)
            let pixelHeight = Int(proxy.size.height * displayScale)
            let pixels = pixelWidth * pixelHeight
            let budget = PointSplatWorkloadDistributor.capacity(forSupersampledPixels: pixels * supersampling * supersampling, pointsPerThread: pointsPerThread) * pointsPerThread
            let megapixels = Double(pixels) / 1_000_000
            VStack(alignment: .leading, spacing: 4) {
                LabeledContent("Splats", value: splatCloud.count.formatted())
                LabeledContent("Size", value: "\(Int(proxy.size.width))\u{00D7}\(Int(proxy.size.height))\u{00D7}\(Double(displayScale).formatted(.number.precision(.fractionLength(0...1)))) (\(megapixels.formatted(.number.precision(.fractionLength(1)))) MP)")
                LabeledContent("Supersampling") {
                    Picker("Supersampling", selection: $pointSplatSupersamplingSetting) {
                        Text("1\u{00D7}1").tag(1)
                        Text("2\u{00D7}2").tag(2)
                        Text("4\u{00D7}4").tag(4)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.mini)
                    .fixedSize()
                }
                LabeledContent("Points/thread (K)") {
                    Picker("Points/thread", selection: $pointSplatPointsPerThreadSetting) {
                        ForEach([1, 4, 8, 16], id: \.self) { value in
                            Text(value.formatted()).tag(value)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.mini)
                    .fixedSize()
                }
                LabeledContent("Point budget", value: budget.formatted(.number.notation(.compactName)))
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                    let demand = pointSplatStatistics.pointDemand
                    let used = pointSplatStatistics.pointCount
                    LabeledContent("Points", value: "\(used.formatted(.number.notation(.compactName))) / \(demand.formatted(.number.notation(.compactName)))")
                        .foregroundStyle(demand > budget ? .orange : .white)
                }
                LabeledContent("SH degree", value: splatCloud.shCoefficients != nil ? splatCloud.shDegree.formatted() : "off")
                Toggle("Reproject", isOn: $pointSplatReprojection)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            .fixedSize()
            .monospacedDigit()
            .font(.caption)
            .padding(8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding()
        }
    }
}

#endif
