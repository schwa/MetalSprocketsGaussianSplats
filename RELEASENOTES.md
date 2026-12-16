# Release Notes

## 0.3.2

### Breaking

- Requires MetalSprockets 0.3.10 (was 0.2.9).
- `SplatView` renders on demand. It draws when SwiftUI updates it (camera, model, renderer,
  size), not on every display refresh. Changes that do not go through SwiftUI do not redraw.
  The Point renderer still draws every frame, because it accumulates over frames.

### Features

- `GPUSortedSplatRenderPipeline(splatClouds:...)` and `SplatView(splatClouds:...)` render
  several clouds, depth-sorted together. In `SplatView`, only the Spark GPU renderer draws all
  clouds; the others draw the first cloud and show a note.
- `SplatRenderer.isSupported(on:)` tells if a renderer can run on a device.

### Fixes

- `SplatView` no longer crashes when the Point renderer is selected on a GPU without Apple9 or
  Mac2. It shows a message instead.
- The offscreen Point renderer (CLI, bench, `OffscreenSplatRenderer`) evaluates spherical
  harmonics. Before, it rendered base color only.

## 0.3.1

### Fixes

- SOG v3 rotations are read from `quats.webp`, the layout that splat-transform 3.13+ and
  Gaussian-Splat-Lite 1.9+ write. Files without `quats.webp` (the pre-release layout) still
  decode.
- PLY files with degree 4 spherical harmonics read the degree 0 to 3 coefficients correctly.
  Before, green and blue came from the red block. Degree 4 still renders as degree 3.

## 0.3.0

### Breaking

- `metalsprockets-gaussian-splat` follows the splat-render command-line spec. The scene is
  positional (was `--splat`). `--camera-lookat` is `--camera-look-at`, `--srgb-to-linear` is
  `--color-space linear`, `--metalfx` is `--upscale-factor`, `--near`/`--far` are aliases of
  `--projection-near`/`--projection-far`. Without `-o` no file is written. The default camera
  is at `0,0,5`. `--config` keys are the camelCase long flag names (`scene`, `cameraLookAt`,
  `projectionNear`, ...), and unknown keys are an error. Exit codes: 64 usage, 65 unreadable
  scene, 1 render failure.
- `IndexedDistance.distanceToCamera` is renamed to `sortDepth`.

### Features

- Added `SplatSortMetric` (`.viewDepth`, default, or `.radialDistance`) to choose the sort
  key for the GPU-sorted spark and tile-based renderers. It is a compile-time function
  constant. Exposed on `GPUSplatSortComputePass`, `GPUSortedSplatRenderPipeline`,
  `SplatView`, `TileBasedSplatPass`, `OffscreenSplatRenderer.Configuration`, and the CLI
  (`--sort-metric`).

## 0.1.9

### Features

- Added GPU-sorted splat pipeline with frustum culling (`GPUSortedSplatRenderPipeline`):
  cull + stable compaction + two-pass radix sort encoded in the same GPU workload as
  rendering, drawing survivors via indirect draw. New `gpu` renderer mode in `SplatView`
  with a splat count / cull percentage stats overlay. Stereo/visionOS rendering supported.
- Removed the CPU sort path and `AsyncSortManager` API. Spark now sorts, culls, and
  renders entirely on the GPU (`GPUSortedSplatRenderPipeline`), which requires GPU
  families with 64-bit atomics. `CPURadixSort`, `CPUSplatRadixSorter`, `SplatSorter`,
  `AsyncSortManager`, `SortEvent`, `SingleValueStream`, the `.sparkCPU` renderer, and
  the CLI `--sort` option are gone.
- New PointSplat renderer: sort-free stochastic Gaussian point splatting (RFC 0003),
  with GPU work distribution, 2x2 supersampling and K points per thread, spherical
  harmonics, occlusion culling, temporal reprojection during camera motion (with
  toggle), proportional thinning under a framebuffer-derived point budget, and
  GPU-side indirect dispatch
- PointSplat: group-level hierarchical culling with optional Morton reorder of splats
  at load time (`ilOrdered:` on `GPUSplatCloud`) for tight group bounds
- Tile-based renderer exposed in `SplatView` and the demo
- visionOS: per-eye sorting for stereo rendering and a turnkey `SplatImmersiveContent`
  immersive space wrapper
- Ported GPU SOG reader from gaussiansplats-ios; added a pure-Swift VP8L fallback
  decoder for lossless WebP textures ImageIO rejects
- Added `managedSortedIndicesStream` to `AsyncSortManager` for simpler buffer-release
  handling
- CLI: `bench` subcommand producing renderer scaling curves (spark, gpu, tile,
  stochastic); README benchmark results section with scaling graph
- Added DocC documentation catalogs and doc comments across the package
- Splats: human-readable error descriptions
- SPZ v4 format support, with parallel ZSTD stream decompression; GPU renderer is now the default
- SOG and SPZ now decode on the GPU: `SPZReaderGPU` compute-shader unpack and a buffer-producing loader API route both formats through the GPU
- ARKit camera passthrough mode in the iOS demo
- Added lion and tomatoes sample splats (with licenses); dropped the bundled butterfly sample
- Demo: `Generate` menu for procedural sphere-rainbow splat clouds
- `OffscreenSplatRenderer`: unified offscreen splat rendering API, backed by the composable `PointSplatComputePass`
- CLI: `render` command gains `--statistics`, `--warmup`/`--frames`, `--sort cpu|gpu`, `--camera-matrix`, and point/tile/stochastic renderer support
- CLI: `bench --sort-detail` reports per-pass GPU-sort timings and a cull sweep; `just sort-perf` renders it as a table. CLI stats add GPU totals and a command-buffer GPU-clock cross-check
- PointSplat: quantized 18-byte packed splat storage, point-size LoD under budget pressure, visibility-weighted point budget, and an exact sub-pixel Bernoulli sampling path
- `Tools/`: `spark-screenshot` and `gsplat-golden` helpers

### API

- Demoted internal-only types from public: tile pipeline internals (`TileSplatResources`,
  binning/prefix-sum/sorting/heatmap passes), `AnyGPUSplatCloud`, `Pool`,
  `SingleValueStream`, `PointSplatWorkloadDistributor`
- Consolidated PointSplat error enums into a single `PointSplatError`
- Configuration structs replace the many-parameter `SparkSplatRenderPipeline` and
  `PointSplatRenderPipeline` initializers
- `SOGReaderGPU.load(url:)` renamed to `read(url:)` for reader consistency
- `SplatImmersiveRenderState.init` now throws instead of crashing via `try!`
- Removed the `SplatReader` facade; `SplatLoader` is the single loading path
- Removed `SOGReaderCPU` (SOG decodes on the GPU only) and `PointSplatRenderer` (`PointSplatComputePass` is the offscreen unit)
- Pinned the MetalSprockets dependency to stable 0.1.11

### Fixes

- Concurrency hardening: `GPUSplatCloud` transform/opacity and `PointSplatStatistics`
  fields are now lock-guarded; `managedSortedIndicesStream` buffering bounded to the
  newest value so slow consumers cannot dequeue released buffers; ARKit demo frames
  delivered in order via a latest-value stream
- Fixed washed-out output in tile and PointSplat renderers
- Fixed mirrored anisotropic splats in PointSplat
- PointSplat resources are recreated when the splat cloud or drawable changes
- PointSplat accumulation is idempotent per frame; GPU sort advances its frame slot
  in init, not body
- Spark: `cloudDataBuffer` cached across body evaluations
- Stochastic renderer: noise seed freezes when the camera is stationary
- Demo: fixed Load button only working once; added drag & drop and a loading indicator
- Shader recreation on setting changes now propagates errors instead of `try!`/`fatalError`

### Performance

- Tile renderer precomputes per-splat conic data: ~3.5x faster
- PointSplat occlusion culling and temporal reprojection (RFC 0005)
- GPU-sort pipeline optimisations (A1–A6): ballot-based peer ranking in the radix scatter, larger compaction blocks, decode folded into the final scatter, `scanOffsets` limited to survivor-covering tiles, block-compacted cull marks with barrier-free scatter, and runtime-tunable blur reduction via function constants

### Other

- Demo project resolves Interaction3D from GitHub instead of a local package override
- All Metal resources now carry debug labels
- Stochastic, tile, and Spark pipelines bind uniforms/textures via `.parameter`
  instead of raw encoder calls
- Golden-image rendering test coverage
- Consolidated offscreen and live PointSplat code paths
- Documented macOS toolbar/NavigationStack blank-render limitation on `SplatView`
- New RFCs: 0002 (TileAlt), 0003 (PointSplat), 0004 (point budget thinning),
  0005 (PointSplat improvements beyond the paper)
- README rewritten in Simplified Technical English and restructured around file formats and usage cases; benchmark writeup moved to `Documentation/Benchmark.md` with charts
- Code comments rewritten in Simplified Technical English
- Demo: unified NavigationStack toolbar chrome across iOS and macOS

## 0.1.8

### Features

- visionOS immersive splat rendering: `SplatImmersiveElement`, an immersive-space toggle, placeholder content while immersive, and the stochastic renderer running in immersive mode
- Renderer picker in the demo via a `SplatRenderer` enum and `.splatRenderer()` modifier (Spark / Stochastic)
- Stereo/amplification support in `StochasticSplatRenderPipeline` for visionOS
- Immersive FPS display through MetalSprockets `.onFrameTimingChange`, plus a `FrameTimingView` overlay in the windowed demo
- SpaceMouse support for camera control
- Model picker to switch between Butterfly and Helmet splats

### Fixes

- Fixed buffer-pool races and an off-by-one preallocation that caused visual glitches when rotating splat clouds
- Fixed washed-out colors in immersive mode (sRGB-to-linear conversion)
- Averaged eye position for the immersive sort camera
- `SplatIndices.init` made internal to prevent a silent release no-op
- Skip sorting when the renderer does not need it
- Fixed `renderTargetArrayLength` for visionOS windowed mode

### Other

- Removed all Antimatter15 code from the library, shaders, CLI, and tests
- Renamed the CLI from `gsplat-render` to `metalsprockets-gaussian-splat`
- Added the `MSGS_SORT_LOG` env var for per-frame sort timing logs
- New app icons; RFC 0001 (adaptive splat sort, rejected)

## 0.1.7

### Features

- Added `SplatView` to encapsulate `AsyncSortManager` complexity
- Added `SplatSorter` one-shot sorter; `gsplat-render` migrated to use it
- Buffer pooling for index/distance buffers in sort manager
- Stochastic and tile-based renderers marked as experimental

### Fixes

- Fixed buffer pool use-after-resize crash when switching splat clouds
- Fixed stray "that" text in MetalSupport.h

### Other

- Replaced local `BUFFER` macro with `MetalSprocketsShaders` import

## 0.1.6

### Changes

- Removed MetalSprocketsAddOns and earcut-swift dependencies, inlined MetalSupport.h

---

## 0.1.5

### Features

- Decoupled sort manager from render pipelines — renderers now take sorted index buffers directly
- Replaced `AsyncChannel` with `SingleValueStream`, removed AsyncAlgorithms dependency
- Added documentation for render pipelines, `AsyncSortManager`, and README usage section
- Added Metal debug labels to Spark and `GPUSplatCloud` buffers
- Made `sortedIndices` non-optional on render pipelines

### Fixes

- Fixed `AsyncSortManager` retain cycle that leaked `GPUSplatCloud`

### Other

- Removed MetalGaussianSplatsSuperDemo from Examples (moved to own repo)
- Pinned MetalSprocketsAddOns to version 0.1.4
- SwiftLint fixes

---

## 0.1.4

### Fixes

- Fixed sequential `AsyncChannel` sends in `sortNowAsync` blocking by splitting into separate Tasks
- Fixed `sortNowSync` called in render pipeline inits — moved to `onChange` handlers

---

## 0.1.3

### Features

- Multi-cloud rendering with argument buffers and per-cloud model transforms
- `SplatScene` document type with multi-cloud management
- Culling bounding box with draggable faces for Spark renderer
- Room navigation mode with fixed camera height and WASD controls
- Debug rendering modes (bounding boxes, debug colors, cloud opacity)
- Inspector tabs and column visibility handling
- Background color support for renders
- Golden image rendering tests for Spark and Antimatter15 renderers
- GitHub Actions CI workflow
- `SplatReader` dispatcher type for unified file format handling
- Simple demo app rendering butterfly-wings-closed.spz

### Fixes

- Fixed `AsyncChannel` send blocking by splitting event and indices sends into separate Tasks
- Fixed initial sort timing and listener startup
- Fixed splash screen Open button to load all file types

### Other

- Unified single and multi-cloud shaders into a single render pipeline
- Renamed types: removed "Unified" prefix, replaced "Content" suffix
- Added SwiftLint custom rule for local dependency paths
- Updated dependencies and platform deployment targets

---

## 0.1.2

### Changes

- Refactored guard statements for clarity in PLYSplatReader and SOGReaderCPU
- Added macOS-specific functionality to SettingsView
- Refactored model extraction process
- Create app support directory on launch

---

## 0.1.1

### Features

- Spherical harmonics rendering support (PLY, SPZ, SOG formats)
- visionOS support with immersive content rendering
- iOS/visionOS platform support with mobile-specific UI
- Gaussian Splats Preview Extension (QuickLook)
- Screenshot export functionality
- "Zoom to Fit" toggle for camera view
- Animated glimmer shader effect
- About view with acknowledgements
- Sample assets download functionality
- Image conversion views
- Multi-window support for iOS

### Fixes

- Fixed SOG quaternion decoding (smallest-3 encoding)
- Fixed SOG WebP decoding (un-premultiplying alpha)
- Corrected SPZ spherical harmonics unpacking
- Fixed x86_64 architecture guards

### Other

- Split `SplatDocumentView` into iOS/macOS and visionOS implementations
- Converted renderer to use SparkSplat exclusively
- Used half precision for `distanceToCamera` in `IndexedDistance`
- CSV export and SH debug logging in gsplat-render CLI

---

## 0.1.0

Initial release.

- Spark and Antimatter15 Gaussian splat renderers
- Tile-based renderer with prefix sum sorting
- Experimental stochastic renderer with temporal accumulation and blue noise
- File format support: `.splat`, `.spz`, `.ply`, `.sog`
- `gsplat-render` CLI tool
- Heat map and tile stats debug overlays
- FPS counter
- Camera management
- Sharp Image to Splat conversion
