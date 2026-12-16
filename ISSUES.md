# ISSUES.md

---

## 1: Combine multi and single splat document view

+++
status: closed
priority: medium
kind: none
created: 2026-02-09T00:00:00Z
updated: 2026-02-12T00:00:00Z
closed: 2026-02-12T00:00:00Z
+++

1. Modified SplatDocumentView (iOS/macOS) to use new UnifiedSplatRenderView that wraps MultiCloudRenderView
2. Modified SplatDocumentView (visionOS) to use the same unified infrastructure
3. Updated SplatDocumentViewModel to directly load GPUSplatCloud<SparkSplat>
4. Removed SplatDocumentRenderView.swift and SplatRenderPass.swift (no longer needed)
5. Removed rendererType property and picker (standardized on Spark renderer)
6. Simplified SplatDocumentRendererSettingsView

Benefits:

- `2026-02-09T00:00:00Z`: Single rendering code path for both single and multi-cloud documents
- `2026-02-09T00:00:00Z`: Consistent behavior and visual appearance
- `2026-02-09T00:00:00Z`: Reduced code duplication
- `2026-02-09T00:00:00Z`: Easier to maintain single rendering pipeline
- `2026-04-02T20:21:37Z`: Combined single and multi-splat document views by refactoring SplatDocumentView to use the same MultiCloudRenderView infrastructure as SplatSceneView. Changes include:

---

## 2: Fix the splash screen open button to load all file types

+++
status: closed
priority: medium
kind: none
created: 2026-02-09T00:00:00Z
updated: 2026-02-17T00:00:00Z
closed: 2026-02-17T00:00:00Z
+++

- `2026-04-02T20:21:37Z`: Fixed by adding SplatSceneDocument types to allowedContentTypes and properly accessing security-scoped resources from fileImporter

---

## 3: Investigate testAntimatter15Rendering test failure

+++
status: closed
priority: low
kind: bug
labels: effort:s
created: 2026-02-19T00:00:00Z
updated: 2026-04-09T22:56:28Z
closed: 2026-04-09T22:56:28Z
+++

Test may have pre-existing golden image mismatch. Needs investigation.

- `2026-04-09T16:57:35Z`: Related to #23 (deprecate antimatter15). If #23 is completed, this becomes moot.
- `2026-04-09T22:56:28Z`: Moot: Antimatter15 code removed entirely in #23.

---

## 4: Investigate splat rendering lag vs bounding boxes

+++
status: closed
priority: medium
kind: bug
labels: effort:m, deferred
created: 2026-02-19T00:00:00Z
updated: 2026-10-23T14:17:15Z
closed: 2026-08-24T17:54:36Z
+++

When camera moves, bounding box overlays move immediately but splats lag behind.

Root cause identified: SwiftUI's drag gesture updates cameraMatrix at ~60Hz+, but RenderView (MTKView-backed) only renders at display refresh rate. The bounding box overlay uses .onChange(of: cameraMatrix) so it sees every update. But RenderView's content closure captures cameraMatrix at render time, which may be several camera updates behind.

Example from logs:
- 276.230: Metal renders with camera at (0,0,5)
- 276.240-276.340: BoundingBox sees 10+ camera updates (moving to 4.09,-1.16,2.62)
- 276.354: Metal finally renders again, now with camera at (4.09,-1.16,2.62)

This is a ~100ms lag during fast movement.

Possible fixes:
1. Force MTKView to redraw when camera changes (setNeedsDisplay)
2. Use isPaused=false with preferredFramesPerSecond to match gesture rate
3. Handle at MetalSprockets level - RenderView should observe state changes

- `2026-07-21T21:32:44Z`: Investigated in current codebase: the SwiftUI bounding-box overlay described here no longer exists (only SparkSplatDebugRenderPipeline remains, which draws bounds inside the same Metal pass, so it cannot lag relative to the splats). The underlying mechanism (RenderView content closure sampling cameraMatrix at render time, potentially behind gesture-rate SwiftUI updates) still exists but has no visible artifact without the overlay, and all three proposed fixes live in MetalSprockets' RenderView (setNeedsDisplay on state change / observing state). Unblocker: either close as obsolete, or re-file against MetalSprockets so RenderView redraws (or re-samples state) when observed content state changes.
- `2026-08-24T17:54:36Z`: Closing as obsolete: the SwiftUI bounding-box overlay no longer exists, and Metal-pass bounds cannot lag relative to splats. Any remaining RenderView state-sampling problem belongs upstream in MetalSprockets.

---

## 5: Refactor sorting out of pipeline element

+++
status: closed
priority: critical
kind: enhancement
created: 2026-02-19T00:00:00Z
updated: 2026-03-25T00:00:00Z
closed: 2026-03-25T00:00:00Z
+++

Architecture refactor: Move sort management from SparkSplatRenderPipeline to the view/renderer layer. Pipeline should be pure function of inputs (splatCloud, sortedIndices, camera matrices) with no @MSState, no async, no sort management.

- `2026-04-02T20:21:37Z`: Completed: render pipelines now accept SplatIndices directly, no sort management or async state internally.

---

## 6: Multi-splat mode FPS drops to ~10fps during camera rotation

+++
status: closed
priority: low
kind: bug
labels: effort:xl, not-testable
created: 2026-02-20T00:00:00Z
updated: 2026-09-14T16:35:13Z
closed: 2026-09-14T16:35:13Z
+++

## Problem
In multi-splat mode (.splatscene files), FPS drops dramatically (to ~10fps or less) during camera rotation, while single-splat mode maintains 60fps.

## Key Findings

### What we know:
1. **RenderView.draw() is fast** - Each frame takes only 1-6ms total (content ~0.1ms, update ~1-4ms, setup ~0.1ms, workload ~0.3-1.5ms)
2. **MTKView draw calls are inconsistent** - FPS measured at draw() entry varies wildly: 60fps, then suddenly 13fps, 3fps, 0.8fps, back to 60fps
3. **Single-splat mode works fine** - 60fps maintained during rotation
4. **Sorting is NOT the bottleneck** - Disabling sorting (sortingEnabled=false) doesn't help
5. **Bounding boxes are NOT the issue** - Problem occurs with showBoundingBoxes=false
6. **SwiftUI updates are responsive** - UI elements update smoothly, only Metal view lags

### The mystery:
- CPU work per frame is fast (~1-6ms)
- But MTKView's draw(in:) is not being called at 60fps
- Something is throttling the display link or blocking main thread between draw calls

## Differences between single and multi mode:
1. NavigationSplitView with sidebar (multi only)
2. Cloud list with selection state
3. Multiple clouds being filtered/mapped each frame in `multiRenderView`
4. `preparedData` computation on each render
5. More complex document binding (`multiDocument`)

## Things tried:
- [x] Fire-and-forget AsyncChannel sends (avoid back-pressure blocking)
- [x] Sorting toggle to disable sorting entirely
- [x] LazyView for sidebars/inspector (defer content until appear)
- [x] Starting with sidebar hidden (.detailOnly)
- [ ] None of these fixed the issue

## Debug logging added:
- RenderView.draw timing: content/update/setup/workload/total/fps
- Enable via RENDERVIEW_LOG_FRAME=1 environment variable

## Theories to investigate:
1. NavigationSplitView causing layout thrashing during camera updates
2. Document binding updates causing excessive SwiftUI work
3. @Observable viewModel updates cascading to non-Metal views
4. Some Metal/CAMetalLayer issue with drawable management (note: `[CAMetalLayerDrawable texture] should not be called after already presenting` warning appears)

## Reproduction:
1. Open a .splatscene file with multiple clouds
2. Rotate camera with mouse drag
3. Observe FPS drop in Metal HUD or debug logging

- `2026-04-02T20:21:37Z`: Confirmed: a .splatscene file with just a single cloud reproduces the same FPS drop. Rules out multi-cloud rendering as the cause. Issue is in the multi-mode infrastructure: NavigationSplitView, .onChange handlers syncing camera to document binding, or the Binding<SplatSceneDocument?> triggering SwiftUI re-evaluation.
- `2026-04-02T20:21:37Z`: Root cause confirmed: reading multiDocument (the @Binding<SplatSceneDocument?>) anywhere in the view body during rendering creates a SwiftUI dependency that causes aggressive re-evaluation, starving the MTKView. multiDocument is read in multiRenderView, multiModeMainContent, inspectorContent, buildBoundingBoxInfos, cloudListSidebar, and all onChange handlers. Fix requires refactoring so the ViewModel owns all state needed for rendering (cloud enabled/opacity/transform/debugColor) and multiDocument is only read/written in discrete event handlers, never in computed view body properties.
- `2026-04-02T20:21:37Z`: Deeper root cause found: The issue is NOT specific to multi-mode document binding reads. It affects single-mode too. Any inspector tab that takes @Binding from the @Observable ViewModel triggers the problem. Even $viewModel.cameraMode (which doesn't change during rotation) causes per-frame re-evaluation when passed as a Binding to a child view. This suggests that Binding created via $viewModel.property from an @Observable object causes observation of the entire object, not just that property. During camera rotation, cameraMatrix changes 60x/sec, which invalidates all views holding any Binding from the ViewModel. The SwiftUI Form layout pass in the inspector then starves the MTKView of draw calls. Affected: all inspector tabs (Camera, Render, Cloud) when they take Bindings from the ViewModel. Fix approach: decouple inspector from ViewModel bindings - use plain values with explicit write-back callbacks, or extract inspector-editable state into a separate @Observable object that doesn't include rapidly-changing properties like cameraMatrix.
- `2026-04-02T20:21:37Z`: Proposed fix: Split ViewModel into two @Observable objects. 1) RenderState: rapidly-changing properties (cameraMatrix, currentFPS, sortEvents, frameCount). Only read by the render view, never bound to SwiftUI inspector views. 2) UIState: user-editable settings (cameraMode, backgroundColor, useSphericalHarmonics, showBoundingBoxes, debugMode, etc). Changed only by discrete user actions, safe to bind to SwiftUI forms. This prevents cross-contamination: cameraMatrix changing at 60fps only invalidates the render view, not the inspector. This is likely a general architectural pattern needed for any SwiftUI + Metal app that combines a render loop with SwiftUI controls.
- `2026-04-02T20:21:37Z`: this is a swiftui issue - use the swiftui instrument.

---

## 7: Remove 'Unified' prefix from type names

+++
status: closed
priority: low
kind: enhancement
created: 2026-03-03T00:00:00Z
closed: 2026-03-03T00:00:00Z
+++

The 'Unified' prefix on types like UnifiedDocumentView, UnifiedSplatContentView, UnifiedSplatViewModel, UnifiedInspectorView, UnifiedCameraContent, UnifiedRenderContent, UnifiedCloudInfoContent, UnifiedInspectorTab was an artifact of merging single and multi splat views. Now that they're merged, the prefix is redundant and makes names unnecessarily long. Rename to clearer, shorter names.

- `2026-04-02T20:21:37Z`: Also rename types with 'Content' suffix to use more descriptive names like Inspector, Editor, Detail. For example: UnifiedCameraContent -> CameraInspector, UnifiedRenderContent -> RenderInspector, UnifiedCloudInfoContent -> CloudInfoInspector, UnifiedSplatContentView -> SplatRenderView or similar.

---

## 8: Fix AsyncChannel send blocking: split event and indices sends into separate Tasks

+++
status: closed
priority: critical
kind: bug
created: 2026-03-05T00:00:00Z
updated: 2026-03-25T00:00:00Z
closed: 2026-03-25T00:00:00Z
+++

In AsyncSortManager.startSorting(), _sortEventChannel.send() and _sortedIndicesChannel.send() were in the same Task. If no consumer listened to the event channel, send() would suspend forever, blocking the indices send. Fixed by splitting into separate Tasks. Also moved sort listener startup from init() to onChange(initial: true) to avoid continuous re-sorting.

- `2026-04-02T20:21:37Z`: Resolved by replacing AsyncChannel with SingleValueStream and decoupling sort manager from render pipelines.

---

## 9: renderTargetArrayLength = 1 required on macOS due to visionOS cruft

+++
status: closed
priority: medium
kind: bug
labels: effort:s
created: 2026-03-05T00:00:00Z
updated: 2026-04-09T18:29:58Z
closed: 2026-04-09T18:29:58Z
+++

SparkSplatRenderPipeline requires .renderPassDescriptorModifier { $0.renderTargetArrayLength = 1 } on macOS. This is visionOS stereo rendering cruft leaking into macOS. Should be handled internally by the pipeline or MetalSprockets so callers don't need to set it.

- `2026-04-09T18:29:58Z`: Fixed: renderTargetArrayLength=1 now only applied on non-visionOS via #if. visionOS uses layered rendering with correct array length.

---

## 10: Add rendering unit tests with golden image comparisons

+++
status: closed
priority: high
kind: task
labels: effort:l
created: 2026-03-05T00:00:00Z
updated: 2026-07-21T20:57:00Z
closed: 2026-07-21T20:57:00Z
+++

We need unit tests that render splats via OffscreenRenderer and compare against golden images. Should cover: Spark renderer with test-grid fixture, Spark renderer with butterfly sample, different camera angles, SH on/off. Use the GoldenImage framework for comparisons.

- `2026-07-21T20:57:00Z`: Added golden-image rendering tests: test-grid alternate camera angle, butterfly sample (resolved from Samples/ via #filePath, with SH), and butterfly SH-on vs SH-off with a guard asserting SH actually changes the image (test-ring.sog turned out to carry no SH, which would have made the test vacuous).

---

## 11: Memory leak: AsyncChannel send Tasks accumulate holding Metal buffers

+++
status: closed
priority: high
kind: bug
labels: memory-leak, async, area:metal
created: 2026-03-09T00:00:00Z
updated: 2026-10-23T14:20:44Z
closed: 2026-03-09T00:00:00Z
+++

In AsyncSortManager.sortNowAsync(), the fire-and-forget Task sends to both channels sequentially:

```swift
Task {
    await _sortEventChannel.send(event)
    await _sortedIndicesChannel.send(result)
}
```

AsyncChannel.send() suspends until a consumer receives the value. If _sortEventChannel has no consumer (e.g. the simple demo never calls sortEventChannel()), the event send blocks forever. Because the sends are sequential, the _sortedIndicesChannel send is never reached either. The Task suspends indefinitely, holding a reference to result which contains a TypedMTLBuffer<IndexedDistance> (a Metal buffer).

Every call to sortNowAsync leaks one Metal buffer via a suspended Task. Combined with #12 (sortNowSync called every frame from init), this produces the unbounded accumulation of splats-indexed_distances buffers visible in the GPU debugger.

Affected code: Sources/MetalSprocketsGaussianSplats/Sorting/AsyncSortManager.swift — the Task in sortNowAsync() that sends to both _sortEventChannel and _sortedIndicesChannel sequentially.

- `2026-04-02T20:21:37Z`: Fixed by #12. The leak was caused by sortNowSync being called every frame from init, with each call creating a suspended Task holding a Metal buffer via the blocked _sortEventChannel send. Removing sortNowSync from init eliminates the per-frame buffer accumulation.

---

## 12: sortNowSync called in SparkSplatRenderPipeline.init runs every frame

+++
status: closed
priority: high
kind: bug
labels: performance
created: 2026-03-09T00:00:00Z
closed: 2026-03-09T00:00:00Z
+++

SparkSplatRenderPipeline.init calls sortManager.sortNowSync() to perform an initial sort. Because the struct is recreated every frame as part of the declarative render tree (inside the RenderView closure), this blocking synchronous sort runs every frame instead of once.

The initial sort should be moved to an .onChange(initial: true) handler that only triggers on first creation or when the splat cloud changes.

Same issue likely applies to Antimatter15SplatRenderPipeline and SparkSplatDebugRenderPipeline.

- `2026-04-02T20:21:37Z`: Moved sortNowSync out of init into onChange(initial: true) for all three render pipelines. sortedIndices is now optional, rendering skipped until first sort completes.

---

## 13: Stop using placeholder Metal debug labels

+++
status: closed
priority: medium
kind: task
labels: effort:s, not-testable
created: 2026-03-19T00:00:00Z
updated: 2026-07-21T21:33:47Z
closed: 2026-07-21T21:33:47Z
+++

---

## 14: Make the splat renderers take sorted index buffers instead of sort managers.

+++
status: closed
priority: critical
kind: none
created: 2026-03-20T00:00:00Z
updated: 2026-03-25T00:00:00Z
closed: 2026-03-25T00:00:00Z
+++

- `2026-04-02T20:21:37Z`: Resolved by replacing AsyncChannel with SingleValueStream and decoupling sort manager from render pipelines.

---

## 15: Create docc docs for entire project.

+++
status: closed
priority: medium
kind: documentation
labels: effort:l
created: 2026-03-25T00:00:00Z
updated: 2026-07-21T21:58:57Z
closed: 2026-07-21T21:58:57Z
+++

---

## 16: Create a SplatView that hides sort manager complexity

+++
status: closed
priority: medium
kind: none
created: 2026-03-25T00:00:00Z
updated: 2026-03-31T20:31:19Z
closed: 2026-03-31T20:31:19Z
+++

Using the render pipelines directly requires the caller to manage the AsyncSortManager lifecycle, subscribe to sortedIndicesStream, request sorts on camera/model changes, and guard on nil sortedIndices before constructing the pipeline.

Create a high-level SplatView (SwiftUI) that encapsulates this pattern:
- Owns the AsyncSortManager internally
- Subscribes to sorted indices via .task
- Requests sorts on camera/model changes via .onChange
- Renders nothing until the first sort completes
- Exposes a simple API: pass in a splat cloud, camera, projection, model matrix, and drawable size

This would reduce the interactive rendering setup from ~20 lines to a single view.

- `2026-04-02T20:21:37Z`: Implemented SplatView in Sources/MetalSprocketsGaussianSplats/Spark/SplatView.swift. Owns AsyncSortManager internally, subscribes to sorted indices via .task, requests sorts on camera/model changes via .onChange, renders nothing until first sort completes. Updated demo ContentView to use it.

---

## 17: Move the larger demo into own repo.

+++
status: closed
priority: medium
kind: none
created: 2026-03-25T00:00:00Z
updated: 2026-03-30T00:00:00Z
closed: 2026-03-30T00:00:00Z
+++

Move MetalGaussianSplatsSuperDemo into its own repo at ~/Projects/MetalGaussianSplatsDemo.

Done:
- Copied to ~/Projects/MetalGaussianSplatsDemo
- Changed local package ref to remote GitHub dependency
- Added README and .gitignore
- Initialized jj repo

Remaining:
- Create GitHub repo and push
- Remove Examples/MetalGaussianSplatsSuperDemo from this repo
- Update CI to remove build-super-demo job (or point to new repo)

---

## 18: Allow AsyncSortManager to switch splat cloud

+++
status: closed
priority: medium
kind: feature
created: 2026-03-27T00:00:00Z
closed: 2026-03-27T00:00:00Z
+++

Currently AsyncSortManager is initialised with a fixed set of GPUSplatClouds and cannot be retargeted. When switching between splats at runtime we have to create a new AsyncSortManager per cloud, which causes the sortedIndices to reset to nil on every switch — producing a blank frame and visible flicker.

We need a way to swap the active cloud(s) on an existing AsyncSortManager without recreating it. Something like:

    func setSplatClouds(_ clouds: [GPUSplatCloud<Splat>])

or a mutable splatClouds property. The sorter's internal MTLBuffer capacity would need to grow if the new cloud is larger than the original capacity.

- `2026-04-02T20:21:37Z`: Implemented setSplatClouds(_:) and setSplatCloud(_:) on AsyncSortManager. Added grow(capacity:) to CPUSplatRadixSorter. currentSortedIndices is preserved across cloud switches to prevent blank frames. Added 5 unit tests covering capacity growth, no-shrink, indices preservation, and correct sort count after switch.

---

## 19: Provide a lightweight one-shot sort helper for offline/offscreen rendering

+++
status: closed
priority: medium
kind: feature
created: 2026-03-27T00:00:00Z
updated: 2026-03-30T00:00:00Z
closed: 2026-03-30T00:00:00Z
+++

When rendering offscreen or in a single-frame context (e.g. snapshot, test, CLI tool), the full AsyncSortManager is overkill. It spins up a background task, manages streams, and holds actor state that is never needed for a single sort.

We should provide a simple public enum or struct SplatSorter with static sort methods that perform a synchronous, one-shot sort and return SplatIndices directly — no actor, no streams, no ongoing state.

API should look like:

    // Single cloud
    let indices = try SplatSorter.sort(device: device, splatCloud: cloud, parameters: sortParameters)

    // Multiple clouds
    let indices = try SplatSorter.sort(device: device, splatClouds: clouds, parameters: sortParameters)

CPUSplatRadixSorter already has internal static convenience methods (sort(device:splats:camera:model:reversed:) and sort(device:clouds:camera:sceneModel:reversed:)) that do the heavy lifting. SplatSorter should be a thin public wrapper over those.

- `2026-04-02T20:21:37Z`: Implemented SplatSorter as a public enum with two static sort methods wrapping CPUSplatRadixSorter. Handles empty cloud list gracefully. Added SplatSorterTests with 5 tests (all passing).

---

## 20: Adaptive sort algorithm: insertion sort for small camera deltas, radix sort fallback

+++
status: closed
priority: medium
kind: enhancement
labels: performance, area:sorting
created: 2026-03-30T00:00:00Z
updated: 2026-10-23T14:20:31Z
closed: 2026-04-07T23:28:48Z
+++

## Summary

When the camera moves only slightly between frames, the sort index buffer is nearly sorted already. An insertion sort on nearly-sorted data is O(n) vs our radix sort which always does 2 full passes regardless. We should detect small camera movements and use insertion sort as the fast path, falling back to radix sort for large camera jumps.

## Approach

### Algorithm selection heuristic
Compare current vs previous camera matrix:
- Translation delta: `length(currentPos - previousPos)`
- Rotation delta: `dot(currentForward, previousForward)`
- If both below thresholds → insertion sort, otherwise → radix sort

Alternative/complementary: start insertion sort, count swaps, bail out to radix if swaps exceed a threshold (e.g. 2n–5n).

### Buffer reuse constraint
We intentionally allocate new sort index buffers each frame to avoid modifying a Metal buffer that may still be in-flight on the GPU. For insertion sort to work, we need the *previous* sorted order as a starting point. Options:
- Copy the previous frame's sorted buffer into a fresh buffer, then insertion sort in-place on the copy
- Double/triple-buffer the index buffers and track which are safe to reuse
- Use Metal events or completion handlers to know when a buffer is no longer in use

The copy-then-sort approach is simplest and still wins if the insertion sort pass is fast (memcpy of n elements + O(n) sort ≪ O(2n) radix sort with allocation).

## Complexity

| Scenario | Radix Sort | Insertion Sort |
|---|---|---|
| Nearly sorted | ~2n | ~n |
| Random | ~2n | ~n² (catastrophic) |

The heuristic/bail-out mechanism is critical to avoid the O(n²) case.

## Files likely affected
- `Sources/MetalSprocketsGaussianSplats/Sorting/CPUSplatRadixSorter.swift`
- `Sources/MetalSprocketsGaussianSplats/Sorting/AsyncSortManager.swift`
- New file for insertion sort implementation

Timsort is a better fit than raw insertion sort:
- Exploits existing sorted runs naturally — O(n) on nearly-sorted data
- O(n log n) worst case — no catastrophic O(n²) like insertion sort
- **Eliminates the need for a bail-out mechanism or fine-grained camera heuristic**

### Revised approach
- **Default to Timsort** for all frames
- **Detect camera teleport** (translation delta exceeds a large threshold) and force radix sort in that case
- This is a much simpler heuristic: binary decision (teleport vs not) rather than a gradient

### Tradeoff
- On fully random data, radix (2n) still beats Timsort (n log n ≈ 17n for 100k splats)
- But fully random only happens on teleport, which we catch explicitly
- For everything else Timsort adapts automatically — no tuning needed

Timsort is algorithmically ideal but significantly more complex to implement — hundreds of lines (merge runs, galloping, min-run calculation, merge stack) vs ~10 lines for insertion sort. We'd be writing it from scratch against UnsafeMutableBufferPointer<IndexedDistance>.

Insertion sort + bail-out to radix remains a viable simpler option. Keep Timsort as a future consideration if we find a good Swift implementation or if the bail-out heuristic proves fiddly to tune.

Issue #22 added buffer pooling with a release pattern:

```swift
for await indices in sortManager.sortedIndicesStream {
    if let old = sortedIndices {
        sortManager.release(old)
    }
    sortedIndices = indices
}
```

This gives us access to both the old and new buffers at the transition point. For the insertion sort optimization, we can:

1. Copy old sorted indices into the new buffer before sorting
2. Run insertion sort (or Timsort) on the nearly-sorted copy
3. Release the old buffer

The pool infrastructure is in place to support this.

TL;DR: insertion-sort-from-previous-frame is ~1000x slower than radix sort for 100k+ splats under interactive rotation. The previous-frame permutation has ~13,700 inversions per element on the demo butterfly (149k splats), so the 'nearly sorted' premise doesn't hold. Hybrid mode (insertion with radix fallback) bails out every frame and is ~2x slower than radix-only due to wasted adaptive work.

Adaptive code and MSGS_ADAPTIVE_SORT instrumentation will be reverted in a follow-up commit; the timing log line is worth keeping.

- `2026-04-02T20:21:37Z`: ## Addendum: Timsort instead of insertion sort
- `2026-04-02T20:21:37Z`: ## Note on Timsort complexity
- `2026-04-02T20:21:37Z`: ## Buffer pooling enables copy-from-previous optimization
- `2026-04-07T23:28:48Z`: Experiment rejected. See RFC 0001 (RFCs/0001-adaptive-splat-sort.md) for full findings.

---

## 21: Rename gsplat-render to something less generic

+++
status: closed
priority: low
kind: enhancement
created: 2026-03-30T00:00:00Z
updated: 2026-04-07T21:49:32Z
closed: 2026-04-07T21:49:32Z
+++

The CLI tool is currently named 'gsplat-render' which is generic and could conflict with other Gaussian splat tools. Consider renaming to something that reflects its connection to MetalSprockets, e.g.:

- msplat-render
- metalgsplat
- sprocket-render
- ms-gsplat

The name should be short, memorable, and clearly associated with MetalSprocketsGaussianSplats.

---

## 22: Index/distance buffer pooling for sort manager

+++
status: closed
priority: medium
kind: feature
labels: performance, area:sorting, area:metal
created: 2026-03-31T15:58:34Z
updated: 2026-10-23T14:20:45Z
closed: 2026-03-31T19:59:41Z
+++

Create a thread-safe buffer pool for index and distance buffers used during sorting.

## Design Decisions

### Pool Architecture
- **Scope**: Per `AsyncSortManager` instance (not shared/global)
- **Ownership**: Owned by `AsyncSortManager`, passed to sorter as needed
- **Buffer size strategy**: Single fixed-size (matches `capacity`)

### Generic Pool Implementation
- **Type**: Generic `Pool<T: Sendable>` — not tied to Metal buffers specifically
- **Location**: `Sources/MetalSprocketsGaussianSplats/Support/Pool.swift`
- **Allocator**: Closure with `id: Int` parameter for optional debug labeling

### Preallocation
- Parameter with default of 0
- Typical use: 4 (in-flight MTKView buffers + 1 for sorting)
- Allocates on demand if pool exhausted

### Thread Safety
- Use `Mutex` (from Synchronization framework)
- Fallback to `OSAllocatedUnfairLock` if issues arise

### Buffer Lifecycle
- **Acquire**: `pool.acquire()` returns a buffer (allocates if pool empty)
- **Release**: Manual `pool.release(buffer)` — caller responsible for wiring up `commandBuffer.addCompletedHandler`
- Pool does NOT automatically track GPU completion

### Pool Exhaustion
- Allocate new buffer on demand
- Log warning via `os.Logger` to help tune preallocation count

### Resize Handling
- On `AsyncSortManager.resize()` (see #25), create new pool
- Old pool drains naturally as GPU completions fire and release buffers
- Same behavior for grow or shrink — rare event, simple solution

## API Shape

```swift
public final class Pool<T: Sendable>: @unchecked Sendable {
    public init(allocator: @escaping @Sendable (_ id: Int) -> T, preallocatedCount: Int = 0)
    public func acquire() -> T
    public func release(_ item: T)
}
```

## Integration

1. `AsyncSortManager` creates pool at init
2. Sorter calls `pool.acquire()` to get buffer for sort results
3. `SplatIndices` flows to caller via stream
4. Caller wires up `commandBuffer.addCompletedHandler { pool.release(buffer) }`
5. On `resize()`, manager creates new pool, old one drains

- `2026-04-02T20:21:37Z`: Implementation complete but blocked by MetalSprockets issue: `onCommandBufferCompleted` modifier does not fire. The pool infrastructure is in place and working, but buffer release cannot be wired up until MetalSprockets is fixed. See `releaseIndexBuffer(_:to:)` modifier in SparkSplatRenderPipeline.swift.
- `2026-04-02T20:21:37Z`: Blocked by MetalSprockets#290
- `2026-04-02T20:21:37Z`: Buffer pooling implemented and working. Buffers are released when new sorted indices arrive via `sortManager.release(old)`. See #26 for future ergonomics improvements.

---

## 23: Deprecate antimatter15 code

+++
status: closed
priority: low
kind: task
labels: cleanup, deprecation, effort:m
created: 2026-03-31T15:59:44Z
updated: 2026-04-09T22:56:21Z
closed: 2026-04-09T22:56:21Z
+++

The antimatter15 splat format and rendering code should be deprecated and eventually removed.

**Tasks:**

- `2026-03-31T15:59:44Z`: Mark antimatter15-related types and functions as deprecated
- `2026-03-31T15:59:44Z`: Add deprecation warnings/documentation
- `2026-03-31T15:59:44Z`: Identify all usages and plan migration path
- `2026-03-31T15:59:44Z`: Eventually remove the code once no longer needed
- `2026-04-09T22:56:21Z`: Done: all Antimatter15 code removed — types, render pipeline, reader, shaders, headers, tests, fixtures, CLI paths. IndexedDistance moved to SparkSplatRenderShader.h.

---

## 24: Mark stochastic and tile-based renderers as experimental

+++
status: closed
priority: low
kind: task
labels: area:api, area:documentation
created: 2026-03-31T15:59:58Z
updated: 2026-10-23T14:20:47Z
closed: 2026-03-31T16:02:23Z
+++

The stochastic and tile-based splat renderers should be clearly marked as experimental.

**Tasks:**
- Add @available or documentation annotations marking these as experimental
- Update any public API documentation to note experimental status
- Consider adding runtime warnings or logging when these renderers are used
- Ensure naming conventions reflect experimental status if appropriate

**Stochastic:**
- StochasticSplatRenderPipeline

**Tile-based:**
- TileBasedSplatPipeline
- TileBasedSplatPass
- TileSplatResources
- TileBinningCountPass
- TileBinningWritePass
- TileHeatMapRenderPass
- TilePrefixSumComputePass
- TileSortingComputePass
- TileSplatRenderPass

All types now have documentation comments with:

- `2026-03-31T15:59:58Z`: Important: This renderer/type is **experimental** and may have significant changes or be removed in future versions.
- `2026-04-02T20:21:37Z`: Added experimental documentation comments to all stochastic and tile-based renderer types:

---

## 25: AsyncSortManager.grow -> resize

+++
status: closed
priority: medium
kind: enhancement
labels: effort:xs
created: 2026-03-31T16:10:00Z
updated: 2026-04-09T20:32:10Z
closed: 2026-04-09T20:32:10Z
+++

- `2026-04-09T20:32:10Z`: Won't fix — grow only grows, renaming to resize without changing behavior would be misleading.

---

## 26: Simplify buffer release pattern for sortedIndicesStream consumers

+++
status: closed
priority: low
kind: enhancement
labels: ergonomics, effort:m, area:api
created: 2026-03-31T19:59:36Z
updated: 2026-10-23T14:20:36Z
closed: 2026-07-21T22:35:56Z
+++

The current pattern requires manual release handling:

```swift
.task {
    for await indices in sortManager.sortedIndicesStream {
        if let old = sortedIndices {
            sortManager.release(old)
        }
        sortedIndices = indices
    }
}
```

Consider convenience APIs like:
- `managedSortedIndicesStream` that auto-releases previous
- `sortedIndicesTransitionStream` that yields (old, new) tuples
- `forEach` method that handles the loop pattern

This may be superseded by #16 (SplatView) which would hide this complexity entirely.

---

## 27: Add a simple VIsionPro example to the demo.

+++
status: closed
priority: medium
kind: none
created: 2026-03-31T20:32:59Z
updated: 2026-04-09T16:57:35Z
closed: 2026-04-09T16:57:35Z
+++

- `2026-04-09T16:57:35Z`: Duplicate of #30

---

## 28: SplatIndices public init sets pool to nil causing silent release no-op

+++
status: closed
priority: medium
kind: bug
labels: effort:s
created: 2026-03-31T21:11:46Z
updated: 2026-04-09T20:30:24Z
closed: 2026-04-09T20:30:24Z
+++

The public init(parameters:indices:) on SplatIndices sets pool to nil, meaning release() on indices created outside of AsyncSortManager is a silent no-op. This is a footgun for callers constructing SplatIndices manually (e.g. tests, SplatSorter). Consider making the pool non-optional or removing the public init in favour of the internal one.

---

## 29: Replace local BUFFER macro with MetalSprocketsShaders import

+++
status: closed
priority: medium
kind: feature
created: 2026-04-02T19:15:41Z
updated: 2026-04-02T19:39:10Z
closed: 2026-04-02T19:39:10Z
+++

MetalSupport.h defines its own BUFFER macro and #ifdef __METAL_VERSION__ scaffolding. Replace with import from MetalSprocketsShaders, which now provides these cross-environment macros.

---

## 30: Get sample butterfly-wings-closed.spz working on visionOS headset in simple demo

+++
status: closed
priority: medium
kind: task
labels: effort:m
created: 2026-04-02T20:21:37Z
updated: 2026-04-09T18:29:58Z
closed: 2026-04-09T18:29:58Z
+++

- `2026-04-09T16:57:52Z`: Related: #27 closed as duplicate of this issue.
- `2026-04-09T17:41:00Z`: Basic implementation done: SplatImmersiveElement + SplatImmersiveRenderState render butterfly in immersive space. Demo updated with windowed SplatView + immersive space button. Remaining polish tracked in #35, #36, #37.
- `2026-04-09T18:29:58Z`: Done: SplatImmersiveElement + demo with windowed SplatView and immersive space. Remaining polish in #35, #36, #37.

---

## 31: Buffer pooling causes visual glitches when rotating demo butterfly

+++
status: closed
priority: medium
kind: none
created: 2026-04-07T22:18:08Z
updated: 2026-04-07T22:24:39Z
closed: 2026-04-07T22:24:39Z
+++

---

## 32: Splat buffer pool preallocation is one buffer too low

+++
status: closed
priority: medium
kind: none
created: 2026-04-07T23:16:01Z
updated: 2026-04-07T23:24:52Z
closed: 2026-04-07T23:24:52Z
+++

On startup of SplatView, a single `Pool exhausted, allocating new object (id: 5)` warning fires from the AsyncSortManager's index buffer pool.

The pool is currently preallocated with `pendingReleaseDepth + 2 = 5` buffers (see SplatView.swift), but the steady-state demand is one higher than that during the first few frames: the pending-release queue (3) + the in-flight sort buffer + the just-acquired buffer for the next sort = 5, plus apparently one more transient buffer in the very first frames.

Bumping `preallocatedBufferCount` from `pendingReleaseDepth + 2` to `pendingReleaseDepth + 3` should silence the warning.

Not a correctness issue — the pool grows on demand and stabilizes after the first allocation. Purely a startup-log-cleanliness fix.

Observed during the adaptive sort instrumentation work; see ~/Desktop/adaptive-sort-findings.md for the test runs that surfaced it.

---

## 33: Provide a simple enum / modifier to change SplatView renderer

+++
status: closed
priority: medium
kind: feature
created: 2026-04-09T17:00:29Z
updated: 2026-04-09T19:22:51Z
closed: 2026-04-09T19:22:51Z
+++

Add an enum for selecting the splat renderer (e.g. spark, stochastic, tile-based) and expose it as a SwiftUI modifier on SplatView.

- `2026-04-09T19:22:51Z`: Done: SplatRenderer enum (.spark, .stochastic) with .splatRenderer() SwiftUI modifier. SplatView reads from environment and switches renderer.

---

## 34: Add public SplatScene for visionOS immersive mode

+++
status: closed
priority: medium
kind: feature
labels: effort:l
created: 2026-04-09T17:03:09Z
updated: 2026-04-09T18:29:58Z
closed: 2026-04-09T18:29:58Z
+++

Provide a public RealityKit Scene (or ImmersiveSpace content) in the library that renders a splat cloud in visionOS immersive mode. This would let consumers drop in a splat immersive experience without wiring up Metal rendering manually. The simple demo (#30) can then just use this.

- `2026-04-09T17:41:05Z`: Partial: SplatImmersiveElement is the public reusable element, but it's not as turnkey as SplatView. Consumer must wire up ImmersiveRenderContent → ImmersiveRenderPass → SplatImmersiveElement manually. A convenience ImmersiveSpaceContent wrapper (like the original SplatImmersiveContent attempt) would make this a one-liner. See #37.
- `2026-04-09T18:29:58Z`: Done: SplatImmersiveElement and SplatImmersiveRenderState are the public API. Convenience wrapper tracked in #37.

---

## 35: Support per-eye sorting for visionOS stereo rendering

+++
status: closed
priority: medium
kind: enhancement
labels: visionOS, effort:l, not-testable, area:sorting
created: 2026-04-09T17:40:46Z
updated: 2026-10-23T14:20:31Z
closed: 2026-07-21T21:37:23Z
+++

Currently SplatImmersiveElement sorts once using the left eye's camera matrix and shares the sorted index buffer for both eyes. For distant splats the depth order can differ between eyes, causing flicker. Since CPU sort is cheap (~2ms for 150k splats), we could sort twice — once per eye — using separate buffers. This would eliminate any depth-order disagreement between eyes.

- `2026-04-09T18:02:07Z`: More complex than expected. SparkSplatRenderPipeline uses vertex amplification — both eyes share a single draw call with one sort order. Per-eye sorting requires dropping vertex amplification and rendering each eye separately: two SparkSplatRenderPipeline elements, each with its own sort buffer, projection matrix, camera matrix, and render target layer. This is a meaningful rendering architecture change, not just two sort managers.

---

## 36: Investigate constant minor flicker in visionOS immersive rendering

+++
status: closed
priority: medium
kind: bug
labels: effort:s, visionOS, not-testable, area:sorting
created: 2026-04-09T17:40:54Z
updated: 2026-12-16T18:42:27Z
closed: 2026-12-16T18:42:27Z
+++

Distant splats flicker during immersive rendering. Likely cause: the pending release depth (3 buffers) is too shallow for visionOS stereo rendering, which has more in-flight GPU work. A pool buffer may be returned and overwritten by a new sort while the GPU is still reading it. To diagnose: disable pool release entirely (just allocate fresh buffers) and see if flicker disappears. If confirmed, either increase the pending release depth for visionOS or make it configurable.

1. Sort instability from head tracking micro-movements: splats at similar depths swap order every frame as the camera position changes slightly. Gaussian splats are inherently sensitive to sort stability.
2. Alpha blending differences with rgba16Float (linear HDR) vs bgra8Unorm_srgb (8-bit sRGB): linear color space + alpha blending may behave differently for semi-transparent splats.
3. Sort using only eye 0 camera — minor depth order disagreements between eyes (unlikely to be the cause given small IPD vs splat depths).

The flicker is constant and minor, present even when head is relatively stationary (still tracked).

- `2026-04-09T17:52:31Z`: Pool reuse ruled out — disabling pool release did not fix the flicker. Remaining theories:
- `2026-04-09T17:57:50Z`: Pool reuse confirmed not the cause. Re-enabled pool release. Also tried averaged eye position (#39) — no change. Flicker remains open for further investigation.
- `2026-07-21T21:37:32Z`: Per-eye sorting is now implemented (#35): each eye gets its own sort order and draw call, removing theory 3 (eye-0-only sort / averaged-eye sort) as a variable. Cannot verify on-device from this environment — needs a Vision Pro test. If flicker persists after #35, remaining theories are (1) Float16 sort-key quantization: distanceToCamera is Float16, so head micro-movements push splats across quantization boundaries, reordering them within blend order (try widening the sort key to Float32/UInt32 in IndexedDistance), and (2) rgba16Float linear blending differences. Unblocker: on-device retest with per-eye sorting, then try a 32-bit sort key if still flickering.
- `2026-08-24T17:54:37Z`: Blocked on an on-device Vision Pro retest after per-eye sorting landed.
- `2026-12-16T18:42:27Z`: Closing; will refile if seen again.

---

## 37: Add turnkey SplatImmersiveContent convenience wrapper

+++
status: closed
priority: medium
kind: enhancement
labels: effort:s, visionOS, not-testable, area:api
created: 2026-04-09T17:41:13Z
updated: 2026-10-23T14:20:37Z
closed: 2026-07-21T21:34:32Z
+++

SplatImmersiveElement works but requires the consumer to set up ImmersiveRenderContent → ImmersiveRenderPass → SplatImmersiveElement + SplatImmersiveRenderState. SplatView is a single-line drop-in for windowed rendering — we should have the equivalent for immersive. A SplatImmersiveContent: ImmersiveSpaceContent that hides the boilerplate, so usage is just:

```swift
ImmersiveSpace(id: "Splat") {
    SplatImmersiveContent(splatCloud: cloud)
}
```

The earlier attempt failed due to the renderTargetArrayLength bug (now fixed via #if !os(visionOS) in SparkSplatRenderPipeline). Should be straightforward to reintroduce.

---

## 38: Immersive splat rendering looks washed out compared to windowed rendering

+++
status: closed
priority: medium
kind: bug
labels: effort:xs, visionOS
created: 2026-04-09T17:50:31Z
updated: 2026-04-09T17:57:41Z
closed: 2026-04-09T17:57:41Z
+++

The immersive butterfly appears dull and desaturated compared to the same splat rendered in a window. The windowed SplatView uses bgra8Unorm_srgb with convertSRGBToLinear: true (default). The immersive path uses rgba16Float (linear HDR) with convertSRGBToLinear: false. The splat color data is in sRGB, so when rendered into a linear framebuffer without conversion, colors are interpreted as linear values — making them appear washed out. Fix: set convertSRGBToLinear: true in SplatImmersiveElement.

- `2026-04-09T17:57:41Z`: Fixed: convertSRGBToLinear set to true in SplatImmersiveElement

---

## 39: Use averaged eye position for immersive sort camera

+++
status: closed
priority: low
kind: enhancement
labels: effort:xs, visionOS, area:sorting
created: 2026-04-09T17:51:37Z
updated: 2026-10-23T14:20:31Z
closed: 2026-04-09T17:57:45Z
+++

SplatImmersiveElement currently uses eye 0's camera matrix for sorting. Using the average of both eyes' positions would minimize worst-case sort error for either eye. Unlikely to fix the constant minor flicker but is more correct for stereo.

- `2026-04-09T17:57:45Z`: Implemented: averaging both eye positions for sort. Did not fix flicker but is more correct for stereo.

---

## 40: Demo app icon not showing on visionOS

+++
status: closed
priority: low
kind: bug
labels: effort:s, visionOS, area:demo
created: 2026-04-09T18:09:00Z
updated: 2026-10-23T14:20:35Z
closed: 2026-04-09T19:13:38Z
+++

The demo has an AppIcon.icon file (Icon Composer format) but no icon appears. Icon Composer .icon files only support iOS, iPadOS, macOS, and watchOS. visionOS (and tvOS) require layered image stacks in the asset catalog. The demo needs either a visionOS-specific AppIcon.solidimagestack in Assets.xcassets, or at minimum a fallback single-layer icon in the asset catalog.

- `2026-04-09T19:13:38Z`: Added AppIcon.solidimagestack to asset catalog. Back layer opacity fixed with imagemagick. Filed icon-generator bug (icon-generator#10).

---

## 41: Splat rendering fails silently in visionOS and iPad simulators

+++
status: closed
priority: low
kind: bug
labels: effort:m, simulator
created: 2026-04-09T19:09:47Z
updated: 2026-07-22T03:05:29Z
closed: 2026-07-22T03:05:29Z
+++

SplatView renders nothing in visionOS and iPad simulators — sorting runs but no pixels appear. No errors logged. Works fine on device and on macOS native. The MetalSprockets cube demo renders fine on simulator, so it's specific to the splat pipeline. Likely cause: GPU buffer addresses (gpuAddressAsUnsafeMutablePointer), argument buffers, or other advanced Metal features used by SparkSplatRenderPipeline that aren't supported by simulator Metal.

- `2026-04-09T19:16:07Z`: Root cause found: 'pointers to an argument buffer inside another argument buffer are not supported in the simulator'. SparkSplatRenderPipeline uses nested argument buffers (MultiCloudArgumentBuffer → SplatCloudData → GPU buffer pointers). This is a simulator Metal limitation, not fixable without restructuring the shader argument passing.
- `2026-07-22T03:05:04Z`: Fix reverted: nested-argument-buffer flattening backed out at user request; simulator rendering is broken again by design.
- `2026-07-22T03:05:30Z`: Won't fix: simulator support is not a goal. The nested-argument-buffer binding stays; splat rendering requires a real device (or macOS native).

---

## 42: Add MetalSprockets FPS counter to demo

+++
status: closed
priority: low
kind: enhancement
labels: effort:xs, area:demo
created: 2026-04-09T19:17:42Z
updated: 2026-10-23T14:20:35Z
closed: 2026-04-09T19:53:34Z
+++

The MetalSprockets FrameTimingView provides an FPS overlay. Add it to the demo app for both windowed and immersive rendering to help diagnose performance issues.

---

## 43: Add ARKit camera passthrough mode to iOS demo

+++
status: closed
priority: low
kind: feature
labels: effort:m, iOS, not-testable, area:demo
created: 2026-04-09T19:19:51Z
updated: 2026-10-23T14:20:35Z
closed: 2026-07-21T23:05:17Z
+++

The MetalSprockets demo has an ARKit mode that renders the camera feed (YCbCr billboard) with 3D content overlaid using ARKit world tracking. Add similar support to the splat demo on iOS — render splats on top of the AR camera feed with proper AR projection/view matrices from ARKit. See MetalSprockets Example MobileDemoView for the pattern: ARSessionDelegate + .arkit() modifier + YCbCrBillboardRenderPass.

---

## 44: Investigate why stochastic renderer requires depth buffer

+++
status: closed
priority: low
kind: bug
labels: effort:s, area:stochastic
created: 2026-04-09T20:05:59Z
updated: 2026-10-23T14:20:43Z
closed: 2026-04-09T20:41:51Z
+++

Switching to stochastic mode in SplatView crashes with 'MTLDepthStencilDescriptor sets depth test but MTLRenderPassDescriptor has a nil depthAttachment texture'. The stochastic renderer shouldn't need depth testing — it uses stochastic alpha sampling. Something in the pipeline or MetalSprockets is setting up depth state unexpectedly. Currently worked around by setting .metalDepthStencilPixelFormat(.depth32Float) when in stochastic mode.

- `2026-04-09T20:39:41Z`: Confirmed: stochastic shader and pipeline don't reference depth at all. The depth error comes from MetalSprockets applying a default depth state somewhere. The .metalDepthStencilPixelFormat(.depth32Float) workaround in SplatView is masking a MetalSprockets issue, not a real stochastic requirement.
- `2026-04-09T20:41:45Z`: Stochastic algorithm itself (random alpha thresholding) doesn't use depth. But depth testing IS required for front-to-back occlusion — without it, distant splats overwrite closer ones that already passed the stochastic coin flip. The depth buffer serves as an 'already filled' mask. So the depth requirement is correct, just not for the reason originally assumed.
- `2026-04-09T20:41:51Z`: Resolved: depth is needed for front-to-back occlusion. Current workaround (.metalDepthStencilPixelFormat when stochastic) is correct.

---

## 45: SplatView renders blank when used with .toolbar or NavigationStack on macOS

+++
status: closed
priority: medium
kind: bug
labels: effort:xs, macOS, not-testable, area:demo
created: 2026-04-09T20:07:10Z
updated: 2026-10-23T14:20:35Z
closed: 2026-07-21T21:27:48Z
+++

SplatView (via RenderView/MTKView) renders nothing when .toolbar is applied or when wrapped in NavigationStack on macOS. Resizing the window triggers rendering. Root cause is in MetalSprockets (filed as MetalSprockets#311) — MTKView gets zero initial size and never redraws. Workaround: use .overlay for UI controls instead of .toolbar.

---

## 46: Add tile-based renderer to SplatRenderer enum

+++
status: closed
priority: low
kind: enhancement
labels: effort:m, area:tile-based
created: 2026-04-09T20:08:11Z
updated: 2026-10-23T14:20:38Z
closed: 2026-07-21T20:43:22Z
+++

SplatRenderer currently has .spark and .stochastic but not .tileBased. TileBasedSplatPipeline requires TileSplatResources to be created and managed, so it's not a trivial drop-in. SplatView would need to lazily create and hold TileSplatResources when tile-based mode is selected.

- `2026-07-21T20:43:22Z`: Already implemented: SplatRenderer has .tileBased and SplatView renders it via TileBasedSplatPass (which manages TileSplatResources internally). Obsolete.

---

## 47: SplatView still sorts in stochastic mode

+++
status: closed
priority: medium
kind: bug
labels: effort:s, performance, area:stochastic
created: 2026-04-09T20:08:30Z
updated: 2026-10-23T14:20:43Z
closed: 2026-04-09T20:10:24Z
+++

When SplatView is set to .stochastic renderer, the AsyncSortManager continues sorting every frame even though the stochastic renderer doesn't use sorted index buffers. SplatView should skip sort requests (and ideally pause the sort manager) when the active renderer doesn't need sorting.

- `2026-04-09T20:10:24Z`: Fixed: sort requests are skipped when renderer != .spark. Sort is re-triggered when switching back to spark.

---

## 48: Support magnify gesture and scroll wheel for camera zoom in demo

+++
status: closed
priority: medium
kind: enhancement
labels: effort:m, area:demo
created: 2026-04-09T20:09:00Z
updated: 2026-10-23T14:20:36Z
closed: 2026-04-09T20:23:49Z
+++

The demo only supports turntable drag rotation via .interactiveCamera(). Add pinch-to-zoom (MagnifyGesture) on iOS/visionOS and scroll wheel zoom on macOS. This may need changes in Interaction3D or custom gesture handling in the demo.

- `2026-04-09T20:23:49Z`: Already supported — Interaction3D's InteractiveCameraModifier includes MagnifyGesture (pinch-to-zoom) and .onScrollWheel (macOS scroll wheel) out of the box.

---

## 49: Metal GPU performance HUD disappears during drag/pan gestures

+++
status: closed
priority: low
kind: bug
labels: effort:xs, macOS, deferred
created: 2026-04-09T20:13:18Z
updated: 2026-10-23T14:31:31Z
closed: 2026-09-14T16:35:13Z
+++

The Metal GPU performance overlay disappears while dragging/panning the camera. Reappears when gesture ends. Same issue as MetalSprockets#34/#312. Flickering is reduced when shader validation is enabled (slower frame rate). Likely a SwiftUI overlay/z-ordering issue during gesture handling in RenderView.

- `2026-07-21T22:35:44Z`: Investigated: RenderView is defined in the upstream MetalSprockets package, not this repo, and this repo contains no HUD-related code to patch. The HUD flicker during drags is the same defect tracked upstream as MetalSprockets#34/#312 (RenderView overlay/z-ordering during gestures). Unblocker: fix in MetalSprockets' RenderView and bump the dependency here; nothing actionable in this repo until then.
- `2026-08-24T17:54:37Z`: Blocked on the upstream MetalSprockets RenderView fix (#34/#312); this repository has no HUD implementation to change.

---

## 50: Support stochastic renderer in visionOS immersive mode

+++
status: closed
priority: low
kind: feature
labels: visionOS, effort:s, area:stochastic
created: 2026-04-09T20:13:29Z
updated: 2026-10-23T14:20:43Z
closed: 2026-04-09T21:29:56Z
+++

SplatImmersiveElement currently only uses SparkSplatRenderPipeline. Add support for switching to StochasticSplatRenderPipeline in immersive mode, which would eliminate the need for sorting entirely on visionOS. Would need to handle the depth buffer requirement and stereo rendering setup for stochastic mode.

- `2026-04-09T20:44:44Z`: Stochastic pipeline has no vertex amplification support — shader and pipeline are mono only. Needs: 1) amplification_id/render_target_array_index in shader vertex output 2) per-eye view/projection matrix arrays in pipeline 3) maxVertexAmplificationCount on render pipeline descriptor 4) reverse-Z depth handling for visionOS. Same stereo work Spark already has, ported to stochastic.
- `2026-04-09T21:29:56Z`: Done: SplatImmersiveElement accepts renderer parameter. Stochastic pipeline updated with stereo amplification support. Depth compare moved to caller (reverse-Z on visionOS, standard on macOS/iOS). Demo shares renderer state between windowed and immersive via DemoState.

---

## 51: Investigate stochastic seed behavior when camera is stationary

+++
status: closed
priority: low
kind: enhancement
labels: effort:s, area:stochastic
created: 2026-04-09T20:13:57Z
updated: 2026-10-23T14:20:43Z
closed: 2026-07-21T22:35:29Z
+++

Currently frameTime (frame counter) is passed as the stochastic seed every frame, so the noise pattern changes even when the camera isn't moving. This causes constant visual shimmer. When the camera is stationary, we could either freeze the seed (stable but noisy image) or accumulate/average multiple frames for temporal convergence. Need to investigate what looks best.

---

## 52: Hide windowed SplatView when immersive space is active

+++
status: closed
priority: medium
kind: enhancement
labels: effort:xs, visionOS, area:demo
created: 2026-04-09T21:46:47Z
updated: 2026-10-23T14:20:36Z
closed: 2026-04-09T21:55:41Z
+++

When the user enters immersive mode, the windowed SplatView keeps rendering in the background — wasting GPU/CPU on sorting and rendering that isn't visible. The windowed content should be replaced with a placeholder or hidden when the immersive space is open.

- `2026-04-09T21:55:41Z`: Done: SplatView replaced with Color.clear when immersive mode is active. Ornament with picker and toggle stays visible.

---

## 53: Add render stats overlay for immersive mode

+++
status: closed
priority: low
kind: enhancement
labels: effort:m, visionOS, area:demo
created: 2026-04-09T21:48:27Z
updated: 2026-10-23T14:20:36Z
closed: 2026-04-09T22:32:36Z
+++

FrameTimingView is available for windowed SplatView via .onFrameTimingChange but there's no equivalent for the immersive CompositorServices render loop. Would be useful to have FPS/frame timing stats visible in immersive mode for performance debugging.

- `2026-04-09T21:58:31Z`: Root cause is MetalSprockets — ImmersiveRuntime doesn't expose frame timing. Filed MetalSprockets#313. Can work around by tracking timestamps in SplatImmersiveRenderState but proper fix belongs upstream.
- `2026-04-09T22:32:36Z`: Done: using MetalSprockets .onFrameTimingChange on ImmersiveRenderContent. FrameTimingView shown in ornament when immersive mode is active.

---

## 54: Support gestures in visionOS immersive mode

+++
status: closed
priority: medium
kind: feature
labels: effort:m, visionOS, not-testable, area:demo
created: 2026-04-09T21:57:38Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

The immersive splat currently has no gesture interaction — the splat is static in space. Add gesture support for manipulating the splat in immersive mode.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 55: Generate both macOS (.icon) and visionOS (.solidimagestack) app icons from same content

+++
status: closed
priority: low
kind: task
labels: effort:s, area:demo
created: 2026-04-09T22:00:25Z
updated: 2026-10-23T14:20:36Z
closed: 2026-04-09T22:02:16Z
+++

The demo currently has separate AppIcon.icon (macOS/iOS) and AppIcon.solidimagestack (visionOS) that were generated independently. Should generate both from the same source content to keep them consistent. Could use icon-generator to produce both formats in one step.

- `2026-04-09T22:02:16Z`: Done: both .icon and .solidimagestack generated with butterfly emoji on dark purple gradient/background.

---

## 56: GPU-sorted pipeline does not support stereo/visionOS rendering

+++
status: closed
priority: medium
kind: feature
labels: visionOS, effort:l, not-testable
created: 2026-07-20T18:42:44Z
updated: 2026-07-21T21:59:56Z
closed: 2026-07-21T21:59:56Z
+++

GPUSortedSplatRenderPipeline and GPUSplatSortComputePass take a single projection/camera matrix and render mono only. SparkSplatRenderPipeline supports vertex amplification with per-view matrices, but the GPU sort path has no way to express stereo: the cull uses one projection matrix, so splats visible to only one eye could be culled incorrectly, and the pipeline exposes no multi-matrix initializer. visionOS immersive rendering therefore cannot use the GPU sort path.

---

## 57: SplatImmersiveContent should be able to use the GPU sort pipeline

+++
status: closed
priority: low
kind: enhancement
labels: visionOS, effort:m, not-testable
depends: 56
created: 2026-07-20T18:42:44Z
updated: 2026-07-21T23:02:59Z
closed: 2026-07-21T23:02:59Z
+++

SplatImmersiveContent drives immersive visionOS rendering via the CPU AsyncSortManager path. Once stereo support exists in the GPU-sorted pipeline, immersive content should be able to opt into GPU sorting/culling, removing CPU sort latency in head-tracked rendering where stale sort order is most visible.

- `2026-07-21T23:02:59Z`: Already implemented by the stereo GPU sort work (#56): SplatImmersiveContent(renderer: .gpu) encodes SplatImmersiveGPUSortElement before the render pass and renders both eyes from the GPU-sorted indices via an amplified indirect draw. Verified visionOS build.

---

## 58: Tile-based renderer performance is poor

+++
status: closed
priority: medium
kind: bug
labels: effort:l, area:tile-based
created: 2026-07-20T18:53:32Z
updated: 2026-10-23T14:20:38Z
closed: 2026-07-21T21:48:53Z
+++

The tile-based renderer runs significantly slower than the Spark and GPU-sorted renderers on the same scenes (observed in the demo app on macOS). Frame times are noticeably worse when switching the Renderer picker to Tile.

- `2026-07-21T21:48:53Z`: Precomputed per-splat 2D projection data (screen center, conic/inverse covariance, linear color, AA'd base alpha) once per frame in the binning write kernel; the per-pixel render loop is now a cheap conic evaluation instead of redoing covariance projection + eigendecomposition per splat per pixel. Bench (synthetic, 1024px): 4M splats 436ms -> 125ms, 8M 890ms -> 260ms (~3.5x). Remaining known cost at smaller counts is the serial per-tile radix sort and single-threaded prefix sum. Smoke test added (TileRenderingTests).

---

## 59: Tile-based renderer blending is broken - output is washed out

+++
status: closed
priority: medium
kind: bug
labels: area:tile-based
created: 2026-07-20T18:53:32Z
updated: 2026-10-23T14:20:39Z
closed: 2026-07-21T15:08:16Z
+++

With the tile-based renderer selected, the butterfly model renders washed out compared to the Spark renderer on the same scene: colors are pale and low-contrast, as if alpha accumulation or the sRGB/linear conversion in the tile shader's front-to-back blend is wrong.

Repro:
1. Run MetalSprocketsGaussianSplatsDemo on macOS
2. Select the Butterfly model
3. Switch Renderer between Spark and Tile

Expected: matching color/contrast. Actual: Tile output is visibly washed out.

- `2026-07-21T15:08:17Z`: Tile fragment re-encoded linear back to sRGB before writing to the sRGB render target, double-encoding on store. Now writes linear and lets the target encode.

---

## 60: Investigate reusing GPU pipeline frustum cull in tile-based renderer

+++
status: closed
priority: low
kind: enhancement
labels: area:tile-based
created: 2026-07-20T18:53:32Z
updated: 2026-10-23T14:20:39Z
closed: 2026-07-20T18:55:19Z
+++

The GPU-sorted pipeline (SplatGPUSort) culls splats against the frustum before sorting, so downstream passes only process survivors. The tile-based renderer bins every splat with no pre-cull. Investigate whether running the same cull ahead of binning improves tile-based performance and/or the washed-out blending (fewer overlapping contributions per tile).

- `2026-07-20T18:55:19Z`: Not needed: the binning kernel already culls — splats behind the camera, off-screen, or below the alpha threshold return false from tile-bounds computation and never produce tile entries. A separate pre-cull/compact pass would itself be a full per-splat pass, so it would roughly break even on binning cost, and it cannot affect the washed-out blending (#59), which is an ordering/accumulation problem within visible tiles.

---

## 61: Investigate using SplatGPUSort radix sort for tile-based per-tile ordering

+++
status: closed
priority: low
kind: enhancement
labels: effort:m, area:tile-based
created: 2026-07-20T18:53:32Z
updated: 2026-10-23T14:20:39Z
closed: 2026-07-21T23:01:46Z
+++

The GPU-sorted pipeline has a proper stable two-pass 8-bit radix sort over the half depth key (SplatGPUSort). The tile-based renderer uses its own per-tile sort (TileSplatSort). Investigate whether the per-tile depth ordering is currently incorrect or unstable (a possible contributor to the washed-out blending) and whether the SplatGPUSort radix approach could replace or feed the per-tile sort.

\- `2026-07-20T18:58:32Z`: Findings from code review (2026-07-20):

tile_sort (TileSplatSort.metal) is one thread per tile running a serial 4-pass 8-bit radix: 8 full walks of the tile's list (histogram + scatter x 4 passes) with a 256-entry thread-private histogram. Dense tiles serialize on a single thread — likely the bulk of the poor performance in #58. A 32-bit key is also overkill for depth ordering.

Preferred direction (classic 3DGS pipeline, as in the original CUDA implementation): drop the per-tile sort pass entirely and globally sort the binned tile entries (splat-tile pairs) with a combined key (tileID << 16) | flippedHalfDepth, using the cooperative SplatGPUSort radix already in the codebase (4 x 8-bit passes for the 32-bit key). Entries come out grouped by tile (contiguous, matching existing tileOffsets ranges) and depth-ordered within each tile. Per-tile imageblock rendering is unchanged — the range just arrives pre-sorted.

Note: this is a sort of the binned entries, not the splats — a splat overlapping N tiles appears N times with different tileID keys.

May also be relevant to #59: guarantees a stable, correct front-to-back order per tile (the current kernel sorts descending via key inversion; worth verifying direction against the renderer's expectation).

Related: #58, #59.

\- `2026-07-21T23:01:46Z`: Investigation complete (2026-07-21):

Correctness: per-tile ordering is correct and stable. Camera-space z is negative in front of the camera, so closer = larger value; tile_sort's descending sort (inverted key) therefore yields front-to-back order, matching TileSplatRender's front-to-back accumulation. The LSB-first counting radix is stable. Verified with a new GPU regression test (TileSplatSortTests: ordering across multiple tiles + stability for equal depths). The washed-out blending is NOT caused by sort order/instability.

Also fixed a misleading comment in TileSplatBinning.metal that claimed 'closer = more negative' (it's the opposite).

Performance: the one-thread-per-tile serial radix remains the known bottleneck. The preferred replacement — global SplatGPUSort radix over binned (tileID << 16 | flippedHalfDepth) keys, dropping the per-tile sort pass — is a performance rework and is tracked under #58.

---

## 62: Unified splat pipeline: shared cull + global sort front-end feeding tile-based rendering

+++
status: closed
priority: low
kind: feature
labels: effort:xl, area:tile-based
created: 2026-07-20T19:01:34Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

The GPU-sorted pipeline (SplatGPUSort) and the tile-based renderer are converging on the same front-end tools: frustum cull, depth keys, radix sort. They differ only in back-end — sorted instanced quads with hardware blending (Spark/GPU) vs per-pixel front-to-back imageblock accumulation with early termination (tile).

In practice overdraw is extreme in typical splat scenes, so the Spark/GPU path pays heavily in blend bandwidth. The tile back-end is the structural cure (early termination kills overdraw per pixel), but today it loses everywhere because of its serial per-tile sort (#61) and blending bugs (#59), with overall poor performance (#58).

Target architecture: one shared front-end — cull (from SplatGPUSort), bin, global radix sort of tile entries keyed (tileID, depth) — feeding the per-tile imageblock renderer. The existing quad back-end remains as a consumer of the same cull + depth-sort passes.

Related: #58 (tile perf), #59 (tile blending), #61 (global tile|depth sort replacing per-tile sort).

- `2026-07-20T19:45:10Z`: RFC 0002 (RFCs/0002-tilealt-cull-globalsort-bin-render.md) proposes TileAlt: cull -> global depth sort -> ordered (atomics-free) bin -> stable tileID partition -> tile render, as a sibling of the existing tile renderer. Depends on MetalSprockets#351 (indirect compute dispatch).
- `2026-07-22T00:10:49Z`: RFC 0002 updated: the indirect-dispatch blocker is gone (ComputeDispatch(indirectBuffer:) available and in use since #90).
- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 63: PointSplat: splat stage dispatches over full point budget instead of actual count

+++
status: closed
priority: high
kind: none
labels: performance, area:pointsplat
created: 2026-07-21T14:52:10Z
updated: 2026-10-23T14:20:27Z
closed: 2026-07-21T17:57:49Z
+++

The splat kernel is dispatched over maxPointsPerFrame (default 4M) threads every frame because the total point count only exists GPU-side; threads past totals[0] exit immediately. Wasteful for sparse frames. MetalSprockets doesn't expose dispatchThreadgroups(indirectBuffer:) (same gap noted in RFC 0002). Affects both PointSplatRenderer and PointSplatRenderPipeline.

- `2026-07-21T16:32:51Z`: Now that the point budget auto-scales with drawable size (32/supersampled pixel, ~500M on large drawables), the capacity-sized splat dispatch is the dominant fixed cost. Either expose indirect dispatch in MetalSprockets or clamp thread count another way.
- `2026-07-21T17:57:49Z`: All post-prefix-sum stages (index clear, max-scan, carry apply, splat) now dispatch indirectly from the GPU-side total via dispatchThreadgroups(indirectBuffer:), encoded raw inside the compute pass. Per-frame cost scales with actual point demand instead of the budget ceiling.

---

## 64: PointSplat: no spherical harmonics support

+++
status: closed
priority: medium
kind: none
labels: area:pointsplat
created: 2026-07-21T14:52:10Z
updated: 2026-10-23T14:20:28Z
closed: 2026-07-21T15:17:45Z
+++

PointSplat renders base splat color only; view-dependent SH color (used by Spark and Stochastic renderers) is ignored. Scenes with SH will look flat compared to other renderers in the demo picker.

- `2026-07-21T15:17:45Z`: SH evaluated once per Gaussian in the preprocess kernel (view direction to the mean), cached as packed 36-bit color for the splat stage. Verified visually against Spark.

---

## 65: PointSplat: measure simdgroup dedupe before atomic_min

+++
status: closed
priority: low
kind: none
labels: performance, area:pointsplat
created: 2026-07-21T14:52:10Z
updated: 2026-10-23T14:20:28Z
closed: 2026-07-21T20:23:36Z
+++

The splat kernel has an early depth test (plain aliased read) before atomic_min, but no simdgroup-level dedupe of points targeting the same pixel (Schuetz 2021 reports large wins from warp dedupe under contention). Unknown whether it pays off on Apple GPUs; needs measurement with GPU capture on close-up views.

- `2026-07-21T20:23:36Z`: Measured: replacing atomic_min with a racy plain store (same workload, wrong image) changes nothing - 4M: 15.12 vs 14.97 ms, 8M: 19.40 vs 19.50 ms (within run noise). The splat stage is not atomic-bound on Apple GPUs; the early depth test already absorbs contention. Simdgroup dedupe would add ALU cost for zero atomic savings. Not worth implementing.

---

## 66: PointSplat: profile occupancy, atomic throughput, and scaling vs sorted pipelines

+++
status: closed
priority: medium
kind: task
labels: performance, effort:m, area:pointsplat
created: 2026-07-21T14:52:10Z
updated: 2026-10-23T14:20:28Z
closed: 2026-07-21T21:37:44Z
+++

RFC 0003 verification plan items not yet done: GPU capture to confirm even occupancy across the splat dispatch (the paper's central claim) and atomic throughput; record the frame-time scaling curve vs Spark/GPU/Stochastic on small and multi-million-splat scenes.

- `2026-07-21T19:49:48Z`: Scaling curve done via new 'bench' CLI subcommand (synthetic seeded clouds, no fixtures; Release, 1024x1024, 20 frames, median ms): 100k: point 1.4 / spark 2.9 / gpu 2.9. 1M: 10.7 / 14.2 / 6.7. 4M: 14.7 / 53.0 / 20.5. 8M: 18.2 / 115.7 / 39.8. PointSplat flattens as predicted (bounded by points/pixel); spark is CPU-sort-bound (linear); gpu-sort wins the ~1M middle. Remaining: GPU capture for splat-dispatch occupancy and atomic throughput.
- `2026-07-21T20:23:36Z`: Atomic-throughput half answered via the #65 measurement: atomics cost ~nothing (see #65). The flat scaling curve plus this strongly supports the paper's even-workload claim; a formal occupancy capture remains optional.
- `2026-07-21T21:37:38Z`: Occupancy capture done (M5 Max, macOS 27, gpucapture + gpudebug profile run; 1M synthetic splats, 1024x1024, point renderer). Findings: pointSplatSplat executes as a single contiguous 2.78 ms interval with no straggler tail (interval timeline: one 2µs warmup blip then 11.18-13.96 ms solid), confirming even workload distribution across the dispatch. Kernel occupancy during the splat dispatch ramps to a steady 69.7% and holds flat for the entire back half; per-invocation cost is uniform (31.3M invocations, 0.15% ALU inefficiency, 1 device atomic + 8 device loads per invocation, no spills, 30 temp regs). Cost ranking: splat kernel 30.5% of frame; the workload-distributor scan (workloadScanBlockSums) dominates at 46.6% in this capture — worth a separate look but unrelated to the paper's splat-dispatch claim. Combined with the #65 atomic result (~zero cost) and the flat scaling curve, all RFC 0003 verification items are now done.

---

## 67: PointSplat: near/far planes hardcoded in interactive pipeline

+++
status: closed
priority: medium
kind: none
labels: area:pointsplat
created: 2026-07-21T14:52:10Z
updated: 2026-10-23T14:20:28Z
closed: 2026-07-21T20:36:39Z
+++

PointSplatRenderPipeline hardcodes nearPlane 0.2 / farPlane 200 for the 28-bit fixed-point depth quantization, ignoring the projection's zClip range. Scenes larger than 200 units or with tighter near planes will quantize depth badly. RFC 0003 open question 2 (reversed-infinite-Z reconciliation) is also unresolved.

- `2026-07-21T20:36:39Z`: PointSplatRenderPipeline takes depthRange: ClosedRange<Float>; SplatView derives it from the projection's depthMode (standard zClip directly; reversed-infinite-Z gets a finite far for quantization only). RFC 0003 open question 2 marked resolved.

---

## 68: PointSplat: color space of blit presentation unverified

+++
status: closed
priority: high
kind: none
labels: bug, area:pointsplat
created: 2026-07-21T14:52:11Z
updated: 2026-10-23T14:20:28Z
closed: 2026-07-21T15:08:17Z
+++

The resolve/accumulation textures hold raw (sRGB-encoded) splat color values in rgba16Float; the fullscreen BlitShader samples them and writes into a bgra8Unorm_srgb drawable, which will re-encode. PointSplat output may look washed out or double-encoded next to the other renderers in the demo picker. Needs a visual A/B check.

- `2026-07-21T14:58:20Z`: Visual A/B done: PointSplat is washed out in the same way as the tile renderer (#59), so this is the shared color-pipeline issue rather than a PointSplat-specific double-encode. Keeping open until #59 is understood.
- `2026-07-21T15:08:17Z`: Same double-encode class as #59: PointSplat blit sampled sRGB-encoded accumulation values into an sRGB drawable. Blit fragment now linearizes (function constant on BlitShader). Visually verified against Spark.

---

## 69: PointSplat: occlusion culling and temporal reprojection deferred

+++
status: closed
priority: low
kind: none
labels: area:pointsplat
created: 2026-07-21T14:52:11Z
updated: 2026-10-23T14:20:28Z
closed: 2026-07-21T19:07:30Z
+++

RFC 0003 defers hierarchical/occlusion culling (two-phase scheme, depth mip chain) and reprojection-based temporal reuse. Without them, large occluded scenes waste splat work, and any camera motion resets accumulation to 1 SPP noise. Tracking issue for the follow-up.

- `2026-07-21T19:06:12Z`: Occlusion culling half implemented (WIP commit d9fde5d7): hierarchical max-depth pyramid, two-phase cull per the paper. Known render issues being debugged. Temporal reprojection not started.
- `2026-07-21T19:07:30Z`: Occlusion culling implemented (two-phase hierarchical depth cull, WIP commit d9fde5d7 - render issues being debugged in follow-up work). Temporal reprojection split out to #73.

---

## 70: Parallel code paths for offscreen vs live rendering

+++
status: closed
priority: medium
kind: task
labels: code-style, effort:m, area:pointsplat
created: 2026-07-21T17:47:37Z
updated: 2026-10-23T14:20:28Z
closed: 2026-07-21T21:40:10Z
+++

Offscreen and live rendering have largely parallel/duplicated code paths. Needs a dramatic cleanup to consolidate the shared logic.

---

## 71: SOGReaderCPU: ImageIO rejects some lossless WebP textures

+++
status: closed
priority: medium
kind: bug
labels: effort:m, area:splats
created: 2026-07-21T18:07:20Z
updated: 2026-10-23T14:20:39Z
closed: 2026-07-21T21:42:33Z
+++

Loading sphere-32M.sog fails with failedToDecodeImage(quats.webp). The file is a valid 5660x5656 VP8L (lossless) WebP, 1.3 KB (constant-color, likely all-identity quaternions); CGImageSource creates a source but CGImageSourceCreateImageAtIndex returns nil, while the sibling scales.webp (same dims, also from the same encoder) decodes fine. sips can't read its dimensions either, so this is an ImageIO WebP decoder limitation, not a parsing bug in the reader. Affects SOG files from encoders that emit highly-compressed lossless textures. Possible fix: bundle a small VP8L decoder or special-case via libwebp.

- `2026-07-21T18:12:42Z`: Characterized: ImageIO fails on lossless WebP using the VP8L color-indexing (palette) transform when the palette contains alpha and the image is large (fails at >=4095x4095, works at <=2048x2048; opaque palettes work at all sizes; libwebp decodes everything fine). Reproduced with synthetic cwebp -lossless encodes, so it's not specific to the SOG encoder. Tested on macOS 27 beta - possibly a beta ImageIO regression; worth a feedback report. Workaround options: decode via libwebp for VP8L+palette+alpha, or pre-process textures.

---

## 72: Port GPU SOG reader from gaussiansplats-ios

+++
status: closed
priority: high
kind: enhancement
labels: performance, area:splats
created: 2026-07-21T18:35:05Z
updated: 2026-10-23T14:20:39Z
closed: 2026-07-21T18:40:09Z
+++

Loading large SOG files (e.g. sphere-48M.sog) through SOGReaderCPU takes minutes: per-splat Swift closure over 48M splats plus huge intermediate GenericSplat/ExtendedSplat arrays before the GPU buffer is built. ~/Shared/Projects/Work/gaussiansplats-ios has a GPU path to port: Sources/GaussianSplatMetal/IO/SOGReaderGPU.swift (unzips, decodes the WebP planes concurrently into rgba8Uint textures) + Sources/GaussianSplatShaders/SOGDecodeShader.metal (compute kernel dequantizes per splat straight into a SparkSplat buffer and flattened SH buffer) + SplatCloudBuilder + its MiniZip dependency. Produces the same SparkSplat layout we use. Note: it still decodes WebP via ImageIO, so it does not address #71 (palette+alpha decode failure); large generated files may need both fixes. The demo already parses off-main with a loading indicator, so this slots in behind the existing loadCustomSplat path.

- `2026-07-21T18:40:09Z`: Ported SOGReaderGPU + SOGDecodeShader from gaussiansplats-ios (adapted to ZIPFoundation and this repo's shader bundle lookup). Parity test vs SOGReaderCPU on test-ring.sog passes. Demo loads all .sog files (bundled helmet + custom loads) through the GPU path.

---

## 73: PointSplat: temporal reprojection for camera motion

+++
status: closed
priority: low
kind: feature
labels: area:pointsplat
created: 2026-07-21T19:07:30Z
updated: 2026-10-23T14:20:28Z
closed: 2026-07-21T19:41:31Z
+++

Accumulation resets to 1 SPP noise the moment the camera moves. The paper's reprojection (Sec 3.6) warps the previous accumulated frame into the new view using last frame's depth and view-projection matrices, clamps against the 3x3 color neighborhood to limit ghosting, and blends with EMA weight 0.9. They call it basic and prone to detail loss; a proper spatiotemporal denoiser would do better. Split out from #69.

- `2026-07-21T19:41:31Z`: Reprojection implemented per paper Sec 3.6: warp previous accumulation via min-subpixel-depth world reconstruction and previous view-projection, 3x3 neighborhood color clamp, 0.9 history EMA. Static views keep the exact running mean; model swaps hard-reset.

---

## 74: PointSplat: toggle to disable temporal accumulation/reprojection

+++
status: closed
priority: low
kind: feature
labels: area:pointsplat
created: 2026-07-21T19:45:06Z
updated: 2026-10-23T14:20:28Z
closed: 2026-07-21T20:14:13Z
+++

There is no way to view raw single-frame PointSplat output. Temporal accumulation (static views) and reprojection (camera motion) are always on, which hides per-frame noise characteristics -- useful for debugging (e.g. the current occlusion-culling render issues), for judging SPP quality honestly, and for A/B against StochasticSplats-style output. Wants a runtime toggle (demo UI + PointSplatRenderPipeline parameter) that bypasses the blend/reproject stage and presents the resolve texture directly.

- `2026-07-21T20:14:13Z`: Reproject toggle added: PointSplatRenderPipeline gains reprojection: Bool (default true) and the demo overlay a switch. Off restores pre-#73 behavior (camera motion hard-resets accumulation, showing raw noise during motion); static accumulation always runs.

---

## 75: PointSplat: group-level hierarchical culling

+++
status: closed
priority: medium
kind: enhancement
labels: performance, effort:l, area:pointsplat
created: 2026-07-21T20:18:36Z
updated: 2026-10-23T14:20:28Z
closed: 2026-07-21T21:57:34Z
+++

Per-Gaussian preprocess is O(total splats) every frame even when most of the cloud is frustum- or occlusion-culled: 8M threads run projection just to write count 0. The paper (Sec 3.5) adds a coarse tier: ~1M groups of consecutive Gaussians (Morton or BVH order) with precomputed 3D AABBs, culled first so per-Gaussian work only runs for surviving groups. Prerequisite for 100M-class scenes; needs splat reordering at load time to make groups spatially coherent.

---

## 76: PointSplat: sweep K and supersampling settings on Apple GPUs

+++
status: closed
priority: low
kind: task
labels: performance, effort:s, area:pointsplat
created: 2026-07-21T20:18:36Z
updated: 2026-10-23T14:20:28Z
closed: 2026-07-21T23:03:48Z
+++

We use the paper's defaults (2x2 supersampling, K=4) untested on our hardware. The paper measured K=1 vs K=4 as +37% frame time on NVIDIA; K=8/16, 1x1+accumulation, and 4x4 are unswept here. The bench subcommand makes this a quick experiment: quality (PSNR vs converged) and frame time per configuration, pick per-platform defaults.

- `2026-07-21T20:33:04Z`: Timing sweep done via bench --supersampling/--points-per-thread (1M/8M synthetic, Release, median ms): S1K1 9.6/17.0, S1K4 3.5/10.4, S2K1 40.7/50.9, S2K4 (default) 10.7/19.4, S2K8 6.5/15.3, S2K16 4.6/12.9, S4K4 42.2/72.8, S4K16 20.3/51.3. K dominates: S2K16 is 2.3x faster than the default. Caveat: counts round stochastically to multiples of K, so large K adds per-frame variance on small splats. Demo overlay now has live S and K pickers for the visual half; defaults unchanged pending that judgment.
- `2026-07-21T23:03:48Z`: Quality half done via new 'bench --point-quality' PSNR sweep (single-frame PSNR vs 512-frame converged S2K4 reference, 1M and 8M synthetic, 512px): K has no measurable PSNR cost (S2K1=34.98, S2K4=34.97, S2K8=34.99, S2K16=35.00 dB at 1M; same story at 8M), while S dominates quality (~+6 dB per doubling: S1~29, S2~35, S4~41 dB). Combined with the timing sweep (S2K16 2.3x faster than S2K4), picked S=2, K=16 as the Apple-GPU default: PointSplatRenderPipeline default pointsPerThread 4 -> 16, demo overlay default likewise. Supersampling default stays 2 (S4 doubles quality but is 3-4x slower).

---

## 77: PointSplat: quantized splat storage

+++
status: closed
priority: low
kind: enhancement
labels: effort:l, area:pointsplat, area:splats, area:memory
created: 2026-07-21T20:18:36Z
updated: 2026-10-23T14:20:43Z
closed: 2026-07-21T23:12:18Z
+++

SparkSplat is 32 bytes plus float32 SH coefficients; the paper packs a Gaussian into 21 bytes (fixed-point means, 10-bit log scales, 30-bit quaternion, 8-bit opacity) with 8-bit palette-quantized SH, roughly 4x smaller. Splat-stage read bandwidth and total memory scale accordingly; matters for multi-10M clouds (48M splats = 1.5 GB today before SH). Touches every renderer that consumes SparkSplat, so likely a parallel packed format consumed by PointSplat first.

- `2026-07-21T23:12:18Z`: Implemented the parallel packed format, PointSplat-first as suggested: GPSPackedSplat is 18 bytes vs SparkSplat's 32 (16-bit fixed-point means in the cloud AABB, 3x10-bit log scales, smallest-three 30-bit quaternion, 8-bit rgba). PackedSplatCloud packs on CPU and the PointSplat kernels decode on load behind a uniforms flag (unpacked path unchanged); PointSplatRenderer gained render(packed:), and bench gained --packed. Tests: CPU round-trip accuracy, zero-scale handling, and a GPU packed-vs-unpacked converged PSNR check (>30 dB). Timing at 8M synthetic is neutral-to-slightly-faster (17.6 -> 17.3 ms median); the win is the 44% storage cut. Not done: 8-bit palette-quantized SH (this offscreen path is color-only) and adoption by the other SparkSplat renderers.

---

## 78: PointSplat indirect dispatches bypass the new ComputeDispatch(indirectBuffer:) element

+++
status: closed
priority: low
kind: enhancement
labels: effort:m, deferred, area:pointsplat
created: 2026-07-21T20:37:59Z
updated: 2026-10-23T14:20:29Z
closed: 2026-07-21T23:28:05Z
+++

MetalSprockets 92dbfa0 added declarative indirect dispatch (ComputeDispatch(indirectBuffer:threadsPerThreadgroup:), MetalSprockets#351), but all three indirect dispatch sites here still call encoder.dispatchThreadgroups(indirectBuffer:) on raw encoders: PointSplatWorkloadDistributor.encode, PointSplatResources.encodePhase, and PointSplatRenderer. The surrounding PointSplat frame is raw-encoded for more than just the old dispatch gap (mid-frame distributor re-runs, two-phase occlusion), so adopting the element means refactoring that flow back into declarative elements, not a drop-in swap. Related: #62 (TileAlt, was blocked on MetalSprockets#351), #63 (where the raw workaround landed).

- `2026-07-21T22:41:36Z`: Looked at adopting ComputeDispatch(indirectBuffer:) here. Confirmed the element exists (MetalSprockets 92dbfa0) and works for standalone dispatches, but all three indirect sites live inside the raw-encoded frame flow: PointSplatResources.encodeFrame/encodePhase sequences ~10 pipeline states (clear, group bounds/cull, indirect preprocess, distributor, indirect splat, pyramid build) on one raw encoder, re-running the distributor mid-frame for the two-phase occlusion pass, and PointSplatRenderer drives the same code offscreen with no element System at all. Adopting the element means rewriting that entire flow as declarative ComputePipeline/ComputeDispatch elements (including converting the MTLComputePipelineState-based kernels to ComputeKernel + .parameter bindings) and giving the offscreen renderer an element host. That is a substantial refactor, not a batch-sized change. Unblocker: split this into (1) convert encodePhase to element-built ComputePipelines inside the live pipeline body, (2) port the offscreen PointSplatRenderer to run the same element tree, then the indirect dispatches fall out naturally.
- `2026-07-21T23:28:05Z`: Superseded by #90: element adoption requires rewriting the raw-encoded frame flow first.

---

## 79: SparkSplatRenderPipeline: cloudDataBuffer allocated on every body evaluation

+++
status: closed
priority: medium
kind: bug
labels: performance, code-style, effort:s, area:spark
created: 2026-07-21T20:28:32Z
updated: 2026-10-23T14:20:41Z
closed: 2026-07-21T21:09:07Z
+++

`renderPipeline(sortedIndices:)` (called from `body`) allocates a fresh `cloudDataBuffer` via `device.makeTypedBuffer(values:...)` each time it runs. MetalSprockets element `body` must stay pure and can be evaluated multiple times per frame, so this is an allocation side effect in body: a new MTLBuffer per evaluation, per frame. Expected: buffer allocated once (or on cloud change) and reused; actual: per-evaluation allocation churn.

- `2026-07-21T21:09:07Z`: cloudDataBuffer now cached in @MSState keyed on (modelMatrix, clouds) - reference equality on clouds, so the check is cheap. A changed key allocates a new buffer rather than mutating the old, so in-flight frames keep valid data. Also synced the demo's Package.resolved to the same MetalSprockets revision as the package build (mixed pins made _MTLCreateSystemDefaultDevice ambiguous).

---

## 80: GPUSortedSplatRenderPipeline: slot advance is a side effect in body

+++
status: closed
priority: medium
kind: bug
labels: code-style, effort:s, area:spark, area:gpu-sort
created: 2026-07-21T20:28:39Z
updated: 2026-10-23T14:20:47Z
closed: 2026-07-21T21:12:15Z
+++

`GPUSortedSplatRenderPipeline.body` calls `resources.advance()` and `resources.makeIndices(...)`, which mutate the shared `GPUSortResources` slot state. MetalSprockets `body` can be evaluated multiple times per frame (diffing, re-expansion), so the slot index can advance more than once per rendered frame, breaking the frames-in-flight slot rotation the type documents (slotCount default 3). Side effects belong in lifecycle hooks, not body.

- `2026-07-21T21:12:15Z`: Slot advance and indices creation moved from body to init: the element value is constructed once per frame while body can re-evaluate, so the frames-in-flight rotation now ticks exactly once per constructed pipeline.

---

## 81: StochasticSplatRenderPipeline: uniforms and textures bound via raw encoder calls instead of .parameter

+++
status: closed
priority: low
kind: task
labels: code-style, effort:s, area:stochastic
created: 2026-07-21T20:28:39Z
updated: 2026-10-23T14:20:43Z
closed: 2026-07-21T22:34:34Z
+++

The Draw closure in StochasticSplatRenderPipeline binds `time`, `alphaThreshold`, the blue-noise texture, the SH degree, and the SH buffer with raw `setFragmentBytes`/`setFragmentTexture`/`setVertexBytes`/`setVertexBuffer` at hard-coded indices, while the rest of the pipeline uses reflection-based `.parameter(...)`. These are all small uniforms/textures that `.parameter` handles; no justification is given for bypassing it. Also uses `MemoryLayout<...>.size` rather than `.stride`.

---

## 82: PointSplatRenderPipeline: accumulation step advances ping-pong state inside body

+++
status: closed
priority: medium
kind: bug
labels: code-style, effort:s, area:pointsplat
created: 2026-07-21T20:28:46Z
updated: 2026-10-23T14:20:29Z
closed: 2026-07-21T21:32:07Z
+++

`PointSplatRenderPipeline.body` calls `resources.nextAccumulationStep(...)`, which mutates `frameParity`, `accumulatedFrames`, and the last-matrix tracking. `body` can be evaluated multiple times per frame, so the ping-pong parity and accumulation count can advance more than once per rendered frame, corrupting the running mean. Unlike `validatedResources()` (which has a comment explaining its eager mutation), this side effect is unacknowledged.

- `2026-07-21T21:32:07Z`: nextAccumulationStep is now idempotent per frameIndex: repeat body evaluations for the same frame return the cached step instead of advancing ping-pong parity and accumulation count. Regression test added.

---

## 83: PointSplatResources creates its own MTLDevice instead of using the environment device

+++
status: closed
priority: low
kind: task
labels: code-style, effort:s, area:pointsplat
created: 2026-07-21T20:28:46Z
updated: 2026-10-23T14:20:29Z
closed: 2026-07-21T22:37:31Z
+++

`PointSplatResources.init` calls `MTLCreateSystemDefaultDevice()` directly rather than using the device MetalSprockets publishes via `@MSEnvironment(\.device)` (e.g. allocation in `.onSetupEnter`). This diverges from framework convention, and on multi-GPU systems the resources could be allocated on a different device than the one the render view uses.

---

## 84: TileSplatRenderPass and SparkSplatDebugRenderPipeline bind buffers/uniforms via raw encoder calls instead of .parameter

+++
status: closed
priority: low
kind: task
labels: code-style, effort:s, area:tile-based, area:spark
created: 2026-07-21T20:28:54Z
updated: 2026-10-23T14:20:42Z
closed: 2026-07-21T22:36:48Z
+++

TileSplatRenderPass's first Draw closure binds the splat buffer, tile indices, tile offsets, and uniforms with raw `setFragmentBuffer`/`setFragmentBytes` at hard-coded indices instead of reflection-based `.parameter(...)`. SparkSplatDebugRenderPipeline similarly binds its per-mode debug params and boundingBox with raw `setFragmentBytes`/`setVertexBytes`. No justification is given for bypassing bind-by-name in either. Both also use `MemoryLayout<...>.size` rather than `.stride`.

---

## 85: Shader recreation in .onChange hooks uses try!/fatalError on failure

+++
status: closed
priority: low
kind: task
labels: code-style, effort:s, area:tile-based, area:spark
created: 2026-07-21T20:28:54Z
updated: 2026-10-23T14:20:42Z
closed: 2026-07-21T22:39:16Z
+++

Three renderers recreate function-constant-specialized shaders inside `.onChange` hooks and crash on failure instead of surfacing the error:

- SparkSplatRenderPipeline: `do/catch` with `fatalError("Failed to recreate shaders: ...")`
- TileSplatRenderPass: `try! Self.makeFragmentShader(...)`
- TileHeatMapRenderPass: `try! Self.makeFragmentShader(...)`

A shader-compilation failure at runtime (e.g. bad function constant) takes down the process rather than failing the frame or propagating through MetalSprockets' throwing element machinery.

---

## 86: SparkSplatRenderPipeline: boundingBox and shDegree bound via raw setVertexBytes instead of .parameter

+++
status: closed
priority: low
kind: task
labels: code-style, effort:s, area:spark
created: 2026-07-21T20:28:32Z
updated: 2026-10-23T14:20:42Z
closed: 2026-07-21T22:40:04Z
+++

In SparkSplatRenderPipeline's Draw closure, `shDegreeValue` (index 11) and `boundingBox` (index 12) are bound with raw `commandEncoder.setVertexBytes` instead of MetalSprockets' reflection-based `.parameter(...)`. The shDegree binding has a comment explaining why it must always be bound, but the boundingBox binding has no justification. Raw index-based binding loses bind-by-name reflection and diverges from the framework convention used for the other uniforms in the same pipeline. Also uses `MemoryLayout<...>.size` rather than `.stride`.

---

## 87: Support .lcc2 splat format

+++
status: closed
priority: medium
kind: feature
labels: effort:l, deferred, area:splats
created: 2026-07-21T21:44:25Z
updated: 2026-10-23T14:20:39Z
closed: 2026-07-21T22:58:34Z
+++

The LCC2 format (from XGRIDS) is a Gaussian splat container format that is not currently supported for loading/rendering.

Whitepaper/spec: https://github.com/xgrids/LCC2Whitepaper

- `2026-07-21T22:58:34Z`: Closing: LCC2 is a container format wrapping compressed splat payloads; not planning a reader for it right now.
- `2026-08-27T03:14:52Z`: Related: #146 covers loading original LCC datasets.

---

## 88: Audit code comments against writing-comments skill

+++
status: closed
priority: medium
kind: task
labels: code-style, effort:m
created: 2026-07-21T21:54:29Z
updated: 2026-07-21T23:20:28Z
closed: 2026-07-21T23:20:28Z
+++

Source comments across the project have not been audited against the house writing-comments skill rules. Review comments in Sources/, Examples/, and Tests/ for violations (redundant narration, stale/incorrect comments, commented-out code, etc.) and clean them up.

---

## 89: PointSplat: Morton-reorder splats at load time for group culling coherence

+++
status: closed
priority: medium
kind: enhancement
labels: performance, effort:m, area:pointsplat
created: 2026-07-21T21:57:34Z
updated: 2026-10-23T14:20:29Z
closed: 2026-07-21T22:41:13Z
+++

Group-level hierarchical culling (#75) uses groups of 256 consecutive Gaussians with precomputed AABBs. Culling effectiveness depends on groups being spatially coherent; PLY/SOG files are often only loosely ordered. Add an optional Morton (or BVH) reorder of the splat array at load time so group AABBs are tight and whole groups cull cleanly. Remember to reorder SH coefficient storage alongside positions.

---

## 90: PointSplat: rewrite raw-encoded frame flow as MetalSprockets elements

+++
status: closed
priority: low
kind: enhancement
labels: effort:l, area:pointsplat
created: 2026-07-21T23:28:02Z
updated: 2026-10-23T14:20:29Z
closed: 2026-07-21T23:36:31Z
+++

PointSplatResources.encodeFrame/encodePhase sequences ~10 pipeline states on one raw compute encoder (clear, group bounds/cull, indirect preprocess, distributor, indirect splat, pyramid build), re-running the distributor mid-frame for the two-phase occlusion pass. PointSplatRenderer drives the same code offscreen with no element System. Because of this, the indirect dispatches cannot use ComputeDispatch(indirectBuffer:) (formerly #78).

Two stages: (1) convert encodePhase to element-built ComputePipelines (ComputeKernel + .parameter bindings) inside the live pipeline body; (2) port the offscreen PointSplatRenderer to run the same element tree. The indirect-dispatch element adoption then falls out naturally.

---

## 91: SOGReaderGPU: decode dispatch uses raw encoder instead of MetalSprockets elements

+++
status: closed
priority: low
kind: enhancement
labels: code-style, effort:s, area:splats
created: 2026-07-21T23:43:53Z
updated: 2026-10-23T14:20:40Z
closed: 2026-07-21T23:46:28Z
+++

SOGReaderGPU.load builds a raw command queue/encoder and binds 6 buffers and 7 textures by index for the one-shot SOG decode compute dispatch. The Splats target already depends on MetalSprockets, so this could run a ComputePipeline/ComputeDispatch element tree through a Runner with .parameter name bindings, like PointSplatWorkloadDistributor.build().

---

## 92: BenchCommand: texture readback uses a raw blit encoder

+++
status: closed
priority: low
kind: task
labels: code-style, effort:xs
created: 2026-07-21T23:43:53Z
updated: 2026-07-21T23:46:34Z
closed: 2026-07-21T23:46:34Z
+++

BenchCommand creates its own command queue and a raw MTLBlitCommandEncoder to synchronize a texture for CPU readback. Could use a BlitPass element (or a Runner-driven tree) instead of raw encoding.

---

## 93: GPUSplatCloud: unsynchronized mutable state under @unchecked Sendable

+++
status: closed
priority: medium
kind: bug
labels: effort:s, area:splats, area:concurrency
created: 2026-07-21T23:48:54Z
updated: 2026-10-23T14:20:44Z
closed: 2026-07-21T23:55:14Z
+++

GPUSplatCloud is @unchecked Sendable but modelTransform and opacity are plain vars with no synchronization. The cloud is shared between the main thread (UI mutates transform/opacity) and the AsyncSortManager actor (reads during sorts); simd_float4x4 is 64 bytes so a torn read mid-sort is possible.

---

## 94: managedSortedIndicesStream: unbounded buffering can yield already-released buffers

+++
status: closed
priority: medium
kind: bug
labels: effort:s, area:sorting, area:concurrency
created: 2026-07-21T23:48:54Z
updated: 2026-10-23T14:20:44Z
closed: 2026-07-21T23:55:48Z
+++

AsyncSortManager.managedSortedIndicesStream uses the closure AsyncStream initializer with the default .unbounded buffering policy. The producer task releases superseded indices once they fall out of the pendingReleaseDepth window, but yielded values sit in the stream buffer until consumed - a consumer lagging more than depth values can dequeue SplatIndices whose buffers were already returned to the pool. Also uses the closure initializer instead of AsyncStream.makeStream(of:).

---

## 95: ARSplatView: per-frame unstructured tasks can deliver ARKit frames out of order

+++
status: closed
priority: low
kind: bug
labels: iOS, effort:xs, area:demo, area:concurrency
created: 2026-07-21T23:49:07Z
updated: 2026-10-23T14:20:44Z
closed: 2026-07-21T23:55:05Z
+++

ARSplatSessionModel.session(_:didUpdate:) spawns an unstructured Task { @MainActor in currentFrame = frame } per ARKit frame (60 Hz). Task start order is not FIFO, so currentFrame can go backwards under load, and task creation is unbounded. A latest-value AsyncStream (bufferingNewest(1)) with a single consumer preserves order.

---

## 96: PointSplatStatistics: @unchecked Sendable without synchronization

+++
status: closed
priority: low
kind: task
labels: code-style, effort:xs, area:pointsplat, area:concurrency
created: 2026-07-21T23:49:07Z
updated: 2026-10-23T14:20:44Z
closed: 2026-07-21T23:55:56Z
+++

PointSplatStatistics is @unchecked Sendable but its three fields have no synchronization. Both writer (element workload phase) and reader (SwiftUI polling) are currently the main thread, so it works, but the conformance advertises cross-thread safety it does not have. Either drop the conformance and mark it @MainActor, or guard the fields with OSAllocatedUnfairLock.

---

## 97: DemoState.loadCustomSplat: replace Task.detached with @concurrent function

+++
status: closed
priority: low
kind: enhancement
labels: effort:xs, area:demo, area:concurrency
created: 2026-07-21T23:49:08Z
updated: 2026-10-23T14:20:44Z
closed: 2026-07-21T23:56:49Z
+++

loadCustomSplat offloads parsing via Task.detached(priority: .userInitiated), which sheds priority escalation and task-local context. Swift 6.2 preference is a nonisolated @concurrent async function so the call stays structured. Also add a doc-comment constraint to AsyncSortManager.sortNowSync noting it must not be called from an async context (spin-wait would burn a cooperative-pool thread).

---

## 98: ARSplatView: heavy work and try!/force-unwrap in view init

+++
status: closed
priority: low
kind: bug
labels: iOS, code-style, effort:xs, area:demo
created: 2026-07-21T23:50:42Z
updated: 2026-10-23T14:20:36Z
closed: 2026-07-21T23:55:36Z
+++

ARSplatView.init calls MTLCreateSystemDefaultDevice()! and try! AsyncSortManager(...) to seed @State. View inits can run on every parent body evaluation, and sample code gets copied - crashes on failure instead of degrading, and allocates a sort manager eagerly. Move creation into a model object or .task, and handle failure without force-unwrap/try!.

---

## 99: API: demote unused-externally public types to internal

+++
status: closed
priority: medium
kind: task
labels: effort:s, area:api
created: 2026-07-21T23:52:19Z
updated: 2026-10-23T14:20:37Z
closed: 2026-07-21T23:56:40Z
+++

These public types have no users outside the library (not demo, CLI, or tests): TileSplatResources, TileBinningCountPass, TileBinningWritePass, TilePrefixSumComputePass, TileSortingComputePass, TileHeatMapRenderPass (tile internals; TileBasedSplatPipeline is the public entry), and AnyGPUSplatCloud (unused everywhere). Pool, SingleValueStream, and PointSplatWorkloadDistributor are used only by tests - internal + @testable candidates. Un-publishing after a version tag is breaking, so demote before the next release.

---

## 100: API: consolidate PointSplat error enums

+++
status: closed
priority: low
kind: enhancement
labels: effort:s, area:pointsplat, area:api
created: 2026-07-21T23:52:19Z
updated: 2026-10-23T14:20:37Z
closed: 2026-07-21T23:56:49Z
+++

PointSplat has three public error enums: PointSplatRenderer.RendererError, PointSplatWorkloadDistributor.DistributorError, and PackedSplatCloud.PackError. Callers cannot handle them uniformly, and PointSplatResources throwing PointSplatRenderer.RendererError shows the boundary is wrong. A single PointSplatError enum would cover the cases.

---

## 101: API: configuration structs for SparkSplatRenderPipeline and PointSplatRenderPipeline inits

+++
status: closed
priority: low
kind: enhancement
labels: effort:m, area:api
created: 2026-07-21T23:52:19Z
updated: 2026-10-23T14:20:37Z
closed: 2026-07-21T23:58:39Z
+++

SparkSplatRenderPipeline has three public init overloads with 9 parameters each (single/multi cloud x mono/stereo, plus convertSRGBToLinear/useSphericalHarmonics/boundingBox). PointSplatRenderPipeline.init takes 11 parameters while the offscreen PointSplatRenderer already has a Configuration struct the live pipeline does not share. Introduce configuration types with defaults to collapse the overload matrix.

---

## 102: API: reader naming is inconsistent (read vs load) and SOGReaderGPU skips SplatReaderProtocol

+++
status: closed
priority: low
kind: task
labels: effort:s, area:api, area:splats
created: 2026-07-21T23:52:19Z
updated: 2026-10-23T14:20:40Z
closed: 2026-07-21T23:57:47Z
+++

All splat readers stream via read(_ handler:) and conform to SplatReaderProtocol except SOGReaderGPU, which exposes load(url:) -> Result and does not conform. Three patterns exist for getting splats from a file: init(url:) + read, init(data:), and load(url:). Pick one naming convention; document why the GPU reader's shape differs if it must.

---

## 103: SplatImmersiveRenderState.init uses try! on a public API path

+++
status: closed
priority: low
kind: bug
labels: visionOS, effort:xs, area:api
created: 2026-07-21T23:52:20Z
updated: 2026-10-23T14:20:37Z
closed: 2026-07-21T23:59:38Z
+++

SplatImmersiveRenderState.init constructs its per-eye AsyncSortManagers with try!, crashing instead of throwing on failure. Public API should not force-unwrap; make the init throwing (same class of issue as #98).

---

## 104: PointSplat: angle-stratified intra-thread sampling (RFC 0005 §1)

+++
status: closed
priority: low
kind: enhancement
labels: performance, effort:s, impact:high, area:pointsplat
created: 2026-07-22T00:10:33Z
updated: 2026-10-23T14:20:29Z
closed: 2026-07-22T02:39:41Z
+++

RFC 0005 proposal 1, cheap intermediate: stratify u1 (the angle) across a thread's K samples of one Gaussian. Strictly reduces radial clumping with no new math; measurable variance win. The full stratified re-derivation (binomial-of-strata collision correction, points -~40%) is a separate, larger step. Verify with the RFC 0003 convergence test. Part of RFCs/0005.

---

## 105: PointSplat: importance-driven per-Gaussian budget allocation (RFC 0005 §2a)

+++
status: closed
priority: low
kind: enhancement
labels: performance, effort:s, impact:high, area:pointsplat
created: 2026-07-22T00:10:33Z
updated: 2026-10-23T14:20:29Z
closed: 2026-07-22T02:41:03Z
+++

RFC 0005 proposal 2a: the RFC 0004 budget-scaling pass applies a uniform T/demand scale; make it per-Gaussian, weighting by estimated visibility (depth-pyramid occlusion from #69's pyramid). Depends on the existing depth pyramid. Part of RFCs/0005.

---

## 106: PointSplat: point-size LoD under budget pressure (RFC 0005 §3)

+++
status: closed
priority: low
kind: enhancement
labels: performance, effort:m, impact:medium, area:pointsplat
created: 2026-07-22T00:10:33Z
updated: 2026-10-23T14:20:29Z
closed: 2026-07-22T02:50:25Z
+++

RFC 0005 proposal 3: when over budget, grow point size for small-footprint Gaussians instead of thinning uniformly, engaging only below a scale threshold (e.g. s < 0.5). Builds on RFC 0004's scaling pass. Part of RFCs/0005.

---

## 107: PointSplat: temporal point reuse, reservoir-style (RFC 0005 §4)

+++
status: closed
priority: low
kind: enhancement
labels: performance, effort:m, impact:high, area:pointsplat
created: 2026-07-22T00:10:45Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

RFC 0005 proposal 4: reuse surviving points across frames reservoir-style instead of resampling every frame, reducing noise and work during interactive motion. Depends on the reprojection transform (already available from #73's temporal reprojection). Part of RFCs/0005.

- `2026-07-22T02:47:38Z`: Shipped and reverted: seeding from the resolve texture chains history recursively (the resolve already contains prior seeds), so surfaces from several frames back persist during rotation - visible flashback artifacts. Seeding is now disabled (reuseFactor = 0); the kernel remains. Fix requires a non-chained seed source: either seed from a separate fresh-points-only resolve, or add seed age tracking / depth validation so stale seeds die after one frame.
- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 108: PointSplat: exact sub-pixel splatting (RFC 0005 §5)

+++
status: closed
priority: low
kind: enhancement
labels: effort:m, impact:medium, area:pointsplat
created: 2026-07-22T00:10:45Z
updated: 2026-10-23T14:20:30Z
closed: 2026-07-22T02:54:34Z
+++

RFC 0005 proposal 5: for Gaussians with sub-pixel footprints, splat a single exact point (analytic coverage) instead of stochastic sampling - removes bias and reduces work at distance. Part of RFCs/0005.

---

## 109: PointSplat: full stratified sampling re-derivation (RFC 0005 §1, full)

+++
status: closed
priority: low
kind: enhancement
labels: performance, effort:l, impact:high, area:pointsplat
depends: 104
created: 2026-07-22T00:10:45Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

RFC 0005 proposal 1, full version: re-derive the collision correction with the Poisson model replaced by a binomial-of-strata model for K stratified per-thread samples; tabulate if no closed form. Expected ~40% fewer points for high-opacity Gaussians at equal quality. Depends on #104 landing first as the cheap baseline. Part of RFCs/0005.

- `2026-07-22T02:45:14Z`: Landed the prerequisite #104 (angle stratification). Punting the full re-derivation: replacing the Poisson collision model with a binomial-of-strata correction is open math per the RFC (may need tabulation), and a subtly wrong density would pass the PSNR test while biasing renders. Unblocker: a worked derivation (or a decision to tabulate numerically against Monte Carlo ground truth, with an agreed validation protocol beyond the existing convergence test).
- `2026-08-24T17:54:37Z`: Blocked on a worked binomial-of-strata derivation or an agreed Monte Carlo validation protocol.
- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 110: PointSplat: convergence-weighted accumulation (RFC 0005 §2b)

+++
status: closed
priority: low
kind: enhancement
labels: effort:m, impact:medium, area:pointsplat
depends: 112
created: 2026-07-22T00:10:45Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

RFC 0005 proposal 2b: track per-region variance and weight the temporal accumulation (or budget) toward unconverged regions. Part of RFCs/0005.

- `2026-07-22T02:54:55Z`: Deferring: convergence weighting adds another temporal feedback loop (per-region variance of the accumulation buffer feeding the budget) while #112 (flashback artifacts during rotation) implicates the existing temporal machinery. Unblocker: resolve #112 first so a new history-dependent weighting isn't layered on an unresolved temporal artifact.
- `2026-08-24T17:54:37Z`: Blocked by #112; adding another temporal feedback loop before resolving stale-frame artifacts would confound diagnosis.
- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 111: PointSplat: tighter depth/color packing (RFC 0005 §7)

+++
status: closed
priority: low
kind: enhancement
labels: effort:s, impact:low, area:pointsplat, area:memory
created: 2026-07-22T00:10:45Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

RFC 0005 proposal 7: revisit the 64-bit framebuffer packing - the paper's 28-bit fixed-point view-space depth and 3x12-bit sRGB color over [0,16) leave headroom; small quality/precision polish. Part of RFCs/0005.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 112: PointSplat: flashback/stale-frame artifacts during camera rotation

+++
status: closed
priority: low
kind: bug
labels: not-testable, effort:m, area:pointsplat
created: 2026-07-22T02:48:17Z
updated: 2026-12-16T18:42:41Z
closed: 2026-12-16T18:42:41Z
+++

Rotating the camera shows content that looks a frame or several old, as if rendering lags the camera. Reproduces with temporal point reuse disabled (reuseFactor = 0, #107 reverted), so seeding is not (or not the only) cause.

Suspects, untested:
- Color-space temporal reprojection (#73): warp + clamp of accumulated history on motion frames may retain stale surfaces (accumulatedFrames is clamped to 9, so history carries ~9 frames of weight).
- Visibility-weighted budget (#105): stale depth pyramid downweights newly-disoccluded Gaussians for a frame, delaying their appearance.
- Pre-existing: reprojection ghosting the paper itself admits to.

Repro: demo, PointSplat renderer, rotate camera. Bisect by toggling reprojection (#74 toggle) and reverting #105 to binary occlusion.

- `2026-12-16T18:42:41Z`: Closing; will refile if seen again.

---

## 113: CLI: no performance statistics reporting on the render command

+++
status: closed
priority: low
kind: feature
labels: performance, area:cli
created: 2026-08-11T05:32:09Z
updated: 2026-10-23T14:20:34Z
closed: 2026-08-11T06:45:16Z
+++

The reference splat-render CLI (gaussiansplats-ios) reports render statistics via --statistics text|json: wall time, command-buffer GPU time for sort and render, a per-pass breakdown from GPU timestamp counter sampling (including vertex/fragment stage times), and visible/culled splat counts. It supports --warmup N (discarded frames to warm pipeline caches and GPU clocks) and --frames N (medians over a run), and PNG output is optional so the tool can be used for measurement alone. Our metalsprockets-gaussian-splat render command has none of this — the bench subcommand only measures wall-clock medians, with no per-pass GPU counter timings, no JSON output for tooling, and no stats for a specific render invocation.

- `2026-08-11T06:45:16Z`: Render command now supports --statistics text|json, --warmup, --frames, optional --output, and --sort cpu|gpu with per-pass GPU counter timings (vertex/fragment breakdown, GPU sort compute time, culling counts).

---

## 114: CLI: no MetalFX spatial upscaling option

+++
status: closed
priority: low
kind: feature
labels: performance, area:cli
created: 2026-08-11T05:32:16Z
updated: 2026-10-23T14:20:34Z
closed: 2026-08-24T17:44:45Z
+++

splat-render (gaussiansplats-ios) offers --metalfx <factor>: it renders at a reduced resolution (factor 2 renders a quarter of the fragments) and upscales back to the requested --width/--height using MetalFX spatial upscaling, with a clear error on unsupported devices. Our CLI always renders at full resolution; there is no way to trade fragment work for upscaling quality, which also makes cross-tool performance comparisons at matching settings impossible.

- `2026-08-24T17:44:45Z`: Duplicate of #124, whose scope includes the CLI MetalFX option.

---

## 115: CLI: camera cannot be specified as a full camera-to-world matrix

+++
status: closed
priority: low
kind: feature
labels: area:cli
created: 2026-08-11T05:32:16Z
updated: 2026-10-23T14:20:34Z
closed: 2026-08-11T14:44:24Z
+++

splat-render (gaussiansplats-ios) accepts --camera-matrix with 16 column-major values, defining the entire camera-to-world transform in one flag and overriding the eye/look-at/up flags. Our CLI only supports camera position, look-at target, and rotation as a quaternion or 3x3 matrix; there is no way to pass an exact 4x4 camera matrix, e.g. one exported from another tool or dataset, which makes reproducing a reference camera pose exactly awkward.

- `2026-08-11T14:44:24Z`: Added --camera-matrix (16 column-major camera-to-world values) and the cameraMatrix config field; takes priority over and cannot be combined with the other camera flags.

---

## 116: PointSplatRenderer cannot be timed with GPU counters

+++
status: closed
priority: medium
kind: enhancement
labels: performance, area:pointsplat, area:cli
created: 2026-08-11T06:51:36Z
updated: 2026-10-23T14:20:34Z
closed: 2026-08-11T06:55:18Z
+++

PointSplatRenderer's public API is an imperative class (render(...) -> MTLTexture) rather than a MetalSprockets Element, and the element-building internals (PointSplatResources.frameElements/resolveElements, its private Runner) are internal. Callers therefore cannot attach .gpuCounters() to its compute passes the way they can for SparkSplatRenderPipeline, TileBasedSplatPass, and StochasticSplatRenderPipeline. Concretely, the CLI's --statistics report only shows wall time for --renderer point — no GPU pass time, unlike the other renderers.

- `2026-08-11T06:55:18Z`: PointSplatRenderer gains onGPUCounterSample; the CLI wires it into --statistics so --renderer point reports GPU pass time.

---

## 117: Offscreen point splat rendering is not composable as an element

+++
status: closed
priority: medium
kind: enhancement
labels: area:pointsplat, area:cli
created: 2026-08-11T06:54:29Z
updated: 2026-10-23T14:20:34Z
closed: 2026-08-11T06:58:28Z
+++

PointSplatRenderer is an imperative class: render(...) blocks on its own private Runner and returns an MTLTexture. Unlike SparkSplatRenderPipeline, TileBasedSplatPass, and StochasticSplatRenderPipeline, there is no way to place offscreen point splat rendering inside an element tree (OffscreenRenderer.render, RenderView, or alongside other passes in one submission), attach modifiers (.gpuCounters beyond the ad-hoc onGPUCounterSample hook added for #116), or combine it with other passes in a single command buffer. The live PointSplatRenderPipeline element shares the same PointSplatResources, so the building blocks exist but are not exposed for offscreen composition.

- `2026-08-11T06:58:28Z`: Added PointSplatComputePass, a composable element for offscreen point splat frames; PointSplatRenderer is now a thin blocking wrapper around it.

---

## 118: No unified offscreen rendering API; CLI carries renderer-specific logic

+++
status: closed
priority: medium
kind: enhancement
labels: architecture, area:cli
created: 2026-08-11T06:59:15Z
updated: 2026-10-23T14:20:34Z
closed: 2026-08-11T07:07:33Z
+++

Each splat renderer has a different offscreen shape, so every caller must know per-renderer details: SparkSplatRenderPipeline is an element that must be placed inside a RenderPass and fed sortedIndices from a separately-run CPU or GPU sort (attaching counters to the GPU-sort path means hand-mirroring GPUSortedSplatRenderPipeline's body); TileBasedSplatPass and StochasticSplatRenderPipeline are self-contained elements with differing requirements (stochastic needs depthCompare and a per-frame seed); PointSplatComputePass is compute-only, writes an rgba32Float texture instead of the render target, and callers must convert that to an image themselves since MTLTexture.toCGImage() only handles bgra8.

Concretely, the CLI's performRender has a per-renderer frame function for each pipeline, a separate non-OffscreenRenderer path for point, and its own float->sRGB PNG conversion — logic that any other offscreen consumer (tests, thumbnailers, bench) would have to duplicate. The library has no single 'render one offscreen frame of cloud X with renderer Y (with optional GPU counters)' entry point that hides sorting, pass shape, and output-format differences.

- `2026-08-11T07:07:33Z`: Added OffscreenSplatRenderer: a unified offscreen API over spark (cpu/gpu sort), tile, stochastic, and point, with per-frame GPU counter reports and image conversion. CLI performRender is now a thin driver.

---

## 119: PointSplatRenderer class is redundant now that PointSplatComputePass exists

+++
status: closed
priority: medium
kind: task
labels: architecture, area:pointsplat
created: 2026-08-11T07:11:33Z
updated: 2026-10-23T14:20:30Z
closed: 2026-08-11T07:17:01Z
+++

The element is the main unit of composition; PointSplatRenderer survives only as a thin blocking convenience (private Runner + rgba32Float out texture) around PointSplatComputePass, duplicating what OffscreenSplatRenderer's point path already does. Its remaining users are the bench command (benchmarkPointSplat, pointQualitySweep) and the PointSplat test suites (PointSplatRendererTests, PointSplatConvergenceTests, PackedSplatCloudTests), all of which could drive PointSplatComputePass (or OffscreenSplatRenderer) directly. Keeping the class means two public offscreen entry points for the same compute work.

- `2026-08-11T07:17:01Z`: PointSplatRenderer deleted; PointSplatComputePass is the offscreen unit. Tests and bench drive the element via small local blocking wrappers.

---

## 120: spark-screenshot: flaky 'Timeout waiting for splat to initialize' failures; exits 0 on failure

+++
status: closed
priority: medium
kind: bug
labels: area:tools
created: 2026-08-11T16:23:41Z
updated: 2026-10-23T14:20:46Z
closed: 2026-08-11T16:47:53Z
+++

Tools/spark-screenshot advertises .splat support (--splat help text: .splat, .ply, .spz) but every antimatter15-style .splat file fails after the 30-second init timeout with 'Error: Render error: Timeout waiting for splat to initialize'. .ply, .spz, and .sog files render fine.

Repro:
1. node Tools/spark-screenshot/index.js --splat <any .splat file> --output /tmp/out.png
   (e.g. misc/6Splats.splat or misc/RainbowRing.splat from the local Splats collection)
2. Wait ~30 s

Expected: PNG written. Actual: 'Browser error: Failed to load resource: the server responded with a status of 404 (Not Found)' followed by the timeout error; exit code 0 despite the failure (a second bug — failures should exit non-zero).

- `2026-08-11T16:44:22Z`: Not .splat-specific after all: on a full golden-images run 17 files failed (7 .splat, 4 .sog, 6 .spz), and on an immediate re-run all 17 succeeded — including files that had failed twice in isolated repros. The init timeout is flaky (possibly resource contention or a race in the loader wait). The exit-code-0-on-failure bug stands.

---

## 121: Support SPZ v4 format

+++
status: closed
priority: medium
kind: feature
labels: area:spz, area:format
created: 2026-08-18T18:11:38Z
updated: 2026-10-23T14:20:47Z
closed: 2026-08-18T18:39:44Z
+++

Niantic released SPZ 4 (https://www.nianticspatial.com/en/blog/spz4). Current SPZReader (Sources/Splats/SPZReader.swift) only handles v2/v3: single GZip stream, 16-byte compressed header, SH degree <= 3.

SPZ 4 is a breaking format change and needs a new read path:

- Magic changed from GZip bytes to plaintext ASCII `NGSP` in a 32-byte header at a fixed offset, OUTSIDE the compressed region. Dispatch on first 4 bytes: `NGSP` -> v4 path, GZip magic -> existing legacy path.
- Payload is no longer one GZip stream. Six independently-compressed ZSTD streams, one per attribute (positions, colors, scales, rotations, alphas, SH), with a table-of-contents (offset/size per stream) up front. Needs a ZSTD decoder (Compression framework has no ZSTD; likely need a dependency or libzstd).
- SH degree 4 now allowed (current code rejects > 3).
- Configurable SH quantization bit depth (3-8 bits) instead of fixed layout.
- Optional vendor extension chain (tagged ID + length + payload; skip unknown). First is Adobe 0xADBE0002 Safe Orbit Camera. Can skip/ignore initially.
- Removed 10M-point cap.

Scope note: v4 read support first. Encode/write is separate. Spec: https://github.com/nianticlabs/spz

---

## 122: CLI stats: report combined gpu total (sort+render)

+++
status: closed
priority: low
kind: enhancement
labels: effort:s, area:cli, area:metrics
created: 2026-08-18T18:58:01Z
updated: 2026-10-23T14:20:45Z
closed: 2026-08-24T17:53:10Z
+++

The splat-render CLI in the sibling project (gaussiansplats-ios) reports a `gpuTotal` stat: sort GPU time + render GPU time summarized per frame (the fastest sort and fastest render need not be on the same frame, so it sums per-frame then takes the median/min, not a sum of summaries).

Our CLI (Sources/metalsprockets-gaussian-splat/Statistics.swift) reports `sortGpu` and `renderGpu` separately but no combined total. Add a `gpuTotal: Stat` computed per-frame as sortGPU.duration + render.duration, then summarized, to both text and JSON output.

- `2026-08-24T17:53:10Z`: Already implemented: gpuTotal is calculated per frame, emitted in text and JSON, and verified with a two-frame GPU-sort render.

---

## 123: CLI stats: command-buffer GPU clock as correlation-free cross-check

+++
status: closed
priority: low
kind: enhancement
labels: area:cli, area:metrics
created: 2026-08-18T18:58:01Z
updated: 2026-10-23T14:20:45Z
closed: 2026-08-18T23:15:55Z
+++

The sibling splat-render CLI captures whole-submission GPU time from the command buffer (commandBuffer.gpuEndTime - gpuStartTime) alongside the timestamp-counter-derived per-pass times. It serves as a correlation-free sanity check on the counter numbers (the counters need CPU/GPU timestamp correlation; the command-buffer clock does not).

Our CLI only reports counter-derived GPU times (GPUCounterSample). Add the command-buffer GPU time for the sort and/or render command buffers as a cross-check line in the statistics report. Useful for validating the counter scaling, especially before/after the GPU sort optimization port (see RFC on Desktop).

- `2026-08-18T22:43:05Z`: Blocked by the MetalSprockets dependency. The command-buffer GPU clock (commandBuffer.gpuEndTime - gpuStartTime) is on the MTLCommandBuffer that MetalSprockets OffscreenRenderer.render() creates/commits/waits internally; it returns only Rendering { texture } and never exposes the command buffer or its GPU times. MetalSprockets is a pinned git-URL dependency (separate repo), so this needs an upstream change first: have Runner/OffscreenRenderer capture gpuStartTime/gpuEndTime and surface it on Rendering (or a frame report), then plumb through OffscreenSplatRenderer.FrameReport to the CLI. Deferred until that upstream hook exists.

---

## 124: SplatView: support MetalFX spatial upscaling

+++
status: closed
priority: medium
kind: feature
labels: performance, effort:l, area:rendering, area:cli
created: 2026-08-18T19:00:23Z
updated: 2026-10-23T21:24:52Z
closed: 2026-10-23T21:24:52Z
+++

Add optional MetalFX spatial upscaling to SplatView (Sources/MetalSprocketsGaussianSplats/Spark/SplatView.swift): render the splats at a reduced resolution (e.g. factor 2 = quarter the fragments) and upscale to the final drawable size. A large fragment-cost lever for the Spark/GPU renderers.

MetalFX already exists as first-class MetalSprockets elements (MetalSprockets/Sources/MetalSprockets/Metal/MetalFXSpatial.swift) and MetalSprockets is already a dependency here, so wire those in rather than porting the sibling project’s standalone MetalFXUpscaler. See MetalSprocketsExamples MetalFXDemo for the integration shape.

Scope:
- Opt-in scale factor on SplatView (off/1.0 = no upscaling), plumbed through the render path to an MTLFXSpatialScaler-backed pass.
- Reduced-res offscreen render target + spatial upscale to drawable size; final view size unchanged.
- Graceful fallback when the device does not support MetalFX spatial scaling.
- Wire the same option into the CLI (metalsprockets-gaussian-splat) as a --metalfx <factor> flag, matching the sibling gaussiansplats-ios splat-render, and surface the upscale pass in the statistics per-pass timings.

Out of scope: MetalFX temporal (separate; needs motion vectors + jitter).

---

## 125: Benchmark splat loading across formats

+++
status: closed
priority: low
kind: task
labels: performance, area:io, area:tests
created: 2026-08-18T19:00:51Z
updated: 2026-10-23T14:20:47Z
closed: 2026-08-18T19:40:42Z
+++

We have no benchmark for splat-file loading/decoding time. Add one covering the reader paths in Sources/Splats: SPZ (v2/v3 GZip and v4 parallel-ZSTD), PLY, and SOG (CPU + GPU decode).

Goal: measurable, repeatable load timings so we can track regressions and quantify wins (e.g. SPZ v4 parallel decode, SOGReaderGPU vs CPU).

Approach (pick one):
- Swift Testing benchmark test in Tests/ that times reads over the bundled fixtures / Samples (tomatoes.v4.spz, lion.v3.spz, test-grid.*), reporting median/min ms. Keep it out of the default CI gate (GPU/timing-sensitive) or mark not-testable-on-CI like the golden-image suite. The sibling project has SOGReaderBenchmarkTests as prior art.
- Or a `bench-load` subcommand on the metalsprockets-gaussian-splat CLI, reusing the existing Statistics (median/min, warmup/frames, text|json).

Report per format: file size, splat count, decode wall time (median/min), and MB/s. Include SPZ v4 vs v3 to show the parallel-ZSTD speedup.

---

## 126: Remove SOGReaderCPU; use SOGReaderGPU everywhere

+++
status: closed
priority: low
kind: task
labels: refactor, cleanup, area:io, area:sog
created: 2026-08-18T19:44:55Z
updated: 2026-10-23T14:20:46Z
closed: 2026-08-18T20:39:20Z
+++

SOGReaderGPU (concurrent WebP decode + a compute-shader de-quantize straight into the SparkSplat GPU buffer) is much faster than the pure-CPU SOGReaderCPU. Goal: drop the CPU SOG decoder and route all SOG loading through the GPU path.

Not a trivial swap — resolve these first:

- Protocol/shape mismatch: SOGReaderCPU conforms to SplatReaderProtocol (device-free, streams ExtendedSplat one-at-a-time via a callback). SOGReaderGPU requires an MTLDevice and produces GPU buffers (SparkSplat + SH float buffer), not the ExtendedSplat callback. SplatReader (the format-dispatching, device-free reader) currently picks SOGReaderCPU precisely because it needs no device.
- Callers to migrate: SplatReader (.sog case), the CLI (metalsprockets-gaussian-splat), CrossFormatTests, SOGReaderCPUTests, SOGReaderGPUTests (uses CPU as its correctness oracle — needs a new reference), and the Splats.docc mentions.
- Decide the API: either (a) SplatReader gains an optional MTLDevice and uses GPU for SOG when present, CPU otherwise (keeps CPU as fallback — contradicts "remove"); (b) SplatReader always requires a device (breaking change, forces Metal on all reads incl. headless/CI); or (c) add a device-free ExtendedSplat/CPU-readback adapter over SOGReaderGPU so the streaming contract still holds.
- CI/headless: SOG decode would then require a Metal device; guard tests that run without one.

Prefer (c) or (a) so non-GPU consumers (parsing, tooling, tests without a device) still work. Confirm the GPU path matches CPU output (SOGReaderGPUTests already cross-checks) before deleting SOGReaderCPU.

---

## 127: SPZReaderGPU: compute-shader unpack into SparkSplat

+++
status: closed
priority: low
kind: feature
labels: performance, area:io, area:spz, area:metal
created: 2026-08-18T19:47:02Z
updated: 2026-10-23T14:20:45Z
closed: 2026-08-18T20:49:44Z
+++

Add a GPU SPZ loader mirroring SOGReaderGPU: CPU-decompress the container, upload the decompressed packed byte buffer, then a compute kernel unpacks each splat straight into the SparkSplat GPU buffer (+ SH float buffer), eliminating the per-splat CPU unpack loop and ExtendedSplat allocation that dominate SPZReader today.

Split of costs:
- Decompress (gzip for v2/v3, six ZSTD streams for v4) stays on CPU — no GPU gunzip/zstd. v4 streams are already CPU-parallelizable.
- Per-splat unpack (24-bit fixed positions, byte colors/scales, smallest-three quaternion rotations, SH bytes) is the GPU-friendly part and the current bottleneck.

Design: shape it like SOGReaderGPU (init(device:), returns SparkSplat + SH buffers, not the device-free ExtendedSplat callback). Add an SPZUnpackShader compute kernel; reuse the existing floatFlip/unpack math from SPZReader.metal-side equivalents. Keep the CPU SPZReader for the device-free streaming path.

MEASURE FIRST: the load benchmark uses highly compressible synthetic data, which overstates the unpack fraction. Profile decompress-vs-unpack on a realistic SPZ (larger SH) before building, to confirm the win.

Scope: SPZ only. PLY and .splat are legacy — no GPU treatment for them.

---

## 128: Deprecate per-splat CPU streaming loading; make SplatLoader the public path

+++
status: closed
priority: low
kind: task
labels: deprecation, refactor, area:api, area:io
created: 2026-08-18T20:21:46Z
updated: 2026-10-23T14:20:41Z
closed: 2026-08-18T21:03:46Z
+++

With SplatLoader (GPU buffers) as the primary loading path and SOG decoding ~28x faster on the GPU, the per-splat CPU streaming API (SplatReaderProtocol.read { (Int, ExtendedSplat) in ... } and the concrete SplatReader/SPZReader/PLYSplatReader) is, in practice, only used by decode-correctness tests and internally by SplatLoader. There is no production caller that needs caller-facing CPU structs (the CSV/SH-degree tooling that did was removed).

Goal: signal that GPU buffers are the product and CPU per-splat decode is an implementation detail.

Plan / options:
- Mark the public per-splat streaming surface as deprecated (@available(*, deprecated, message: "Use SplatLoader for GPU buffers")) on SplatReader and SplatReaderProtocol.read(_:), pointing callers to SplatLoader.
- Or reduce visibility: make SplatReaderProtocol / SplatReader package/SPI (test-visible) rather than public, exposing only SplatLoader + read(device:) publicly.
- Keep the CPU readers internally: SplatLoader still streams them to build buffers for PLY/SPZ, and reader tests still need CPU-side values to assert on (decode correctness cannot be checked from an opaque GPU buffer).
- Migrate the remaining production consumer: the `bench` CLI subcommand (BenchCommand) still loads via SplatReader; it has a device, so it can move to SplatLoader.

Non-goal: deleting the CPU decoders (they back SplatLoader and the correctness tests). This is about the public API shape, not removing decode logic.

Depends on / relates to #126 (remove SOGReaderCPU).

---

## 129: Parallelize SPZ v4 ZSTD stream decompression

+++
status: closed
priority: low
kind: enhancement
labels: performance, area:io, area:spz
created: 2026-08-18T20:49:44Z
updated: 2026-10-23T14:20:44Z
closed: 2026-08-18T22:38:12Z
+++

SPZ v4 stores six independently-compressed ZSTD streams (positions, alphas, colors, scales, rotations, SH) precisely so decode can run across cores. Our SPZReader.parseV4 currently decompresses them serially (one ZSTD_decompress after another).

Impact: with GPU unpack (SPZReaderGPU, #127) the decompress is now the dominant cost. The load benchmark shows v4 SLOWER than v3 at 1M splats (93.6ms vs 17.3ms) even though v4 is the format designed for fast parallel decode — because our v4 path is serial while v3 is a single gzip stream via the Compression framework.

Fix: decompress the v4 streams concurrently (e.g. DispatchQueue.concurrentPerform over the TOC entries, each stream into its slice of the payload), mirroring how SOGReaderGPU decodes WebP planes in parallel. Streams are independent and their output offsets are known from the section layout, so this is embarrassingly parallel.

Expected: v4 decode should drop below v3 and approach the SOG timings, realizing the format's intended speedup.

See SPZReader.parseV4 and the SplatLoaderBenchmark numbers.

---

## 130: SPZ v4 decode slower than v3: libzstd vs hardware zlib

+++
status: closed
priority: low
kind: enhancement
labels: performance, effort:m, area:io, area:spz
created: 2026-08-18T22:38:12Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

After parallelizing the v4 ZSTD streams (#129), SPZ v4 load is still much slower than v3 at 1M splats (~82ms vs ~18ms). The gap is NOT serialization (streams now decompress concurrently) — it is decompressor throughput:

- v3: a single zlib stream via Apple's Compression framework (COMPRESSION_ZLIB), which is hardware-accelerated on Apple Silicon and very fast.
- v4: six independent ZSTD streams via facebook/libzstd (software). Even fully parallel, the wall time is bounded by the largest stream and libzstd's per-byte software throughput is slower than Apple's zlib.

Note the synthetic benchmark understates real files: bench-grid compresses to near-nothing (0.45MB -> 29MB), so decompress is a small slice and shared costs (29MB payload alloc + GPU upload) dominate. On realistic, less-compressible v4 files the picture will differ.

Options to evaluate:
- Multithreaded/streaming libzstd decode within a stream (ZSTD_decompressStream, multiple contexts).
- Tune libzstd build flags / window / dictionary.
- Measure on realistic v4 captures before optimizing further (the synthetic data is misleading).
- Accept that v4's value is smaller files + tens-of-millions-of-points support, not fastest decode.

Do not over-optimize against the synthetic fixture; gather a real-world SPZ v4 corpus first.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 131: GPU sort A1: ballot-based peer ranking in splatRadixScatter

+++
status: closed
priority: medium
kind: enhancement
labels: performance, area:sorting, area:gpu
created: 2026-08-18T23:17:37Z
updated: 2026-10-23T14:20:40Z
closed: 2026-08-18T23:52:15Z
+++

Replace the 32-iteration simd_shuffle peer-ranking loop in splatRadixScatter with per-bit ballots: 8 simd_ballot calls + popcount compute each lane's rank and the peer total. Lane order within peers is preserved, so the scatter stays stable.

Biggest single sort win (source: 'sort halved'). Low effort: self-contained kernel-body swap, no dispatch change, output identical.

See ~/Desktop/RFC-port-gpu-sort-render-optimizations.md. Source: ~/Shared/Work/Projects/gaussiansplats-ios (sibling project; our SplatGPUSort.metal is its pre-optimization ancestor). All source commits claim bit-identical output, so no golden-image churn expected (except where the stereo path is touched).

---

## 132: GPU sort A2: COMPACT_BLOCK 256 to 512

+++
status: closed
priority: low
kind: enhancement
labels: performance, area:sorting, area:gpu
created: 2026-08-18T23:17:38Z
updated: 2026-10-23T14:20:40Z
closed: 2026-08-18T23:57:31Z
+++

Change COMPACT_BLOCK from 256 to 512 in SplatGPUSort.metal, halving the block count. Verify the Swift dispatch's block-count math and threadgroup sizing follow the constant.

Trivial. See ~/Desktop/RFC-port-gpu-sort-render-optimizations.md. Source: ~/Shared/Work/Projects/gaussiansplats-ios (sibling project; our SplatGPUSort.metal is its pre-optimization ancestor). All source commits claim bit-identical output, so no golden-image churn expected (except where the stereo path is touched).

---

## 133: GPU sort A3: parallel splatCompactScanBlocks

+++
status: closed
priority: low
kind: enhancement
labels: performance, area:sorting, area:gpu
created: 2026-08-18T23:17:38Z
updated: 2026-10-23T14:20:40Z
closed: 2026-08-19T00:03:37Z
+++

Replace the single-thread serial prefix sum over all blocks in splatCompactScanBlocks with a 256-wide scan (simd-prefix chunks + cross-simd combine + a carry across chunks). Dispatch as one 256-thread threadgroup instead of a single thread.

Low-medium effort; pure reduction, output identical. See ~/Desktop/RFC-port-gpu-sort-render-optimizations.md. Source: ~/Shared/Work/Projects/gaussiansplats-ios (sibling project; our SplatGPUSort.metal is its pre-optimization ancestor). All source commits claim bit-identical output, so no golden-image churn expected (except where the stereo path is touched).

- `2026-08-19T00:03:37Z`: Evaluated on M5 Max, NOT adopted (reverted). The parallel single-threadgroup scan (simd-prefix chunks) helps at 1M (-45 to -50% sort) but REGRESSES at the demanding sizes: 4M -8 to -41%, 8M -15 to -18%, with both 256- and 1024-thread groups. A single threadgroup only occupies one GPU core, so at ~15600 blocks (8M / COMPACT_BLOCK 512) the chunked scan + per-chunk barriers lose to the trivial serial single-thread scan. The sibling saw a win on its hardware; we don't on M5 Max. Cull/survivor counts stayed exact throughout (correctness fine) — this is purely a perf regression. Kept the serial scanBlocks from A2.

---

## 134: GPU sort A4: fold digit-base scan into splatRadixScanOffsets

+++
status: closed
priority: low
kind: enhancement
labels: performance, area:sorting, area:gpu
created: 2026-08-18T23:17:38Z
updated: 2026-10-23T14:20:40Z
closed: 2026-08-19T00:10:38Z
+++

Fold the per-digit-base exclusive scan into splatRadixScanOffsets (one RADIX-thread group, simd-prefix across digits). Deletes the splatRadixScanDigitBase kernel and its serializing dispatch. Dispatch scanOffsets as a RADIX-thread group.

Medium (dispatch topology change). See ~/Desktop/RFC-port-gpu-sort-render-optimizations.md. Source: ~/Shared/Work/Projects/gaussiansplats-ios (sibling project; our SplatGPUSort.metal is its pre-optimization ancestor). All source commits claim bit-identical output, so no golden-image churn expected (except where the stereo path is touched).

- `2026-08-19T00:10:38Z`: Partial adoption. The folding itself (single 256-thread group scanOffsets writing digitBase) forces a single-threadgroup dispatch — same M5-Max pathology as A3 (#133) — and the separate serial scanDigitBase is cheap, so folding gave no clear benefit amid ~12% run-to-run thermal noise at 8M. What DID pay off is the usedTiles optimization from the sibling's kernel: scanOffsets now scans only tiles that cover survivors (drawArgs[1]) instead of all numTiles. Using min_ms (thermal-noise-resistant): neutral at 0% cull (identical code: 1M/0% 0.0%, 4M/0% -1%), and a large win when culling: 1M/50% -36%, 4M/50% -30%, 8M/50% -31%. Cull/survivor counts exact throughout. Kept scanOffsets multi-threadgroup + serial scanDigitBase; added usedTiles only.

---

## 135: GPU sort A5: fold decode into splatRadixScatter (decode_output function constant)

+++
status: closed
priority: low
kind: enhancement
labels: performance, area:sorting, area:gpu
created: 2026-08-18T23:17:38Z
updated: 2026-10-23T14:20:40Z
closed: 2026-08-19T15:26:27Z
+++

Add constant bool decode_output [[function_constant(0)]]. On the final radix pass, the scatter writes decoded IndexedDistance records directly (same 8-byte stride as uint2), deleting the splatDecodeIndices kernel and a full-buffer roundtrip. Compile two scatter variants; Swift dispatch drops the decode stage and selects the decoding variant for the last pass; adjust output buffer stride.

Medium; interacts with A1 (same kernel). See ~/Desktop/RFC-port-gpu-sort-render-optimizations.md. Source: ~/Shared/Work/Projects/gaussiansplats-ios (sibling project; our SplatGPUSort.metal is its pre-optimization ancestor). All source commits claim bit-identical output, so no golden-image churn expected (except where the stereo path is touched).

---

## 136: GPU sort A6: block-compact cullMark + barrier-free scatter (stereo-sensitive)

+++
status: closed
priority: low
kind: enhancement
labels: performance, visionOS, area:sorting, area:gpu
created: 2026-08-18T23:17:38Z
updated: 2026-10-23T14:20:40Z
closed: 2026-08-19T15:32:35Z
+++

splatCullMark compacts survivors within their block via simd_prefix_exclusive_sum of the alive flags (no atomic counter, no sentinel records, only survivor slots written); splatCompactScatter then becomes a barrier-free copy.

WARNING - stereo: our cullMark keeps splats visible to either eye when viewCount>1 (modelView1/projection1). The ported block-compaction must run AFTER the merged two-eye alive test, not replace it. Requires visionOS stereo golden/visual re-verification.

Medium. See ~/Desktop/RFC-port-gpu-sort-render-optimizations.md. Source: ~/Shared/Work/Projects/gaussiansplats-ios (sibling project; our SplatGPUSort.metal is its pre-optimization ancestor). All source commits claim bit-identical output, so no golden-image churn expected (except where the stereo path is touched).

---

## 137: GPU sort A7: dense packed_half3 position stream for cullMark

+++
status: closed
priority: low
kind: enhancement
labels: performance, effort:m, area:sorting, area:gpu, area:memory
created: 2026-08-18T23:17:38Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

cullMark reads position from a dense packed_half3 buffer (6 bytes/splat) built once at load, instead of the 32-byte SparkSplat record. This pass touches every splat so fetch traffic dominates. Add a packed_half3 positions buffer on GPUSplatCloud (built at load), a positions arg + usePositions flag on cullMark, and populate it in the loader/builder.

Half positions are for culling/distance only; the render path stays full-precision, so visual output is unaffected. Extra 6 bytes/splat GPU memory. Medium. See ~/Desktop/RFC-port-gpu-sort-render-optimizations.md. Source: ~/Shared/Work/Projects/gaussiansplats-ios (sibling project; our SplatGPUSort.metal is its pre-optimization ancestor). All source commits claim bit-identical output, so no golden-image churn expected (except where the stereo path is touched).

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 138: bench: add culling sweep via camera positions that cull a target % of splats

+++
status: closed
priority: medium
kind: feature
created: 2026-08-18T23:24:48Z
updated: 2026-08-18T23:34:17Z
closed: 2026-08-18T23:34:17Z
+++

Add culling coverage to the `bench` subcommand. Today `--counts` takes a vector of splat counts ("100000,500000,..."). We want an analogous vector of cull percentages: for each target %, pick/compute a camera position that frustum-culls roughly that fraction of the synthetic cloud, and benchmark at each.

Requirements:
- New `--cull` option: comma-separated list of target cull percentages (e.g. "0,25,50,75"), same style as `--counts`. Default keeps current behavior (0% / no extra culling).
- For each requested %, derive a camera position (distance/orientation off the unit-sphere synthetic cloud) that culls approximately that fraction of splats. Measure actual culled % and report it.
- Sweep is the cross product of `--counts` x `--cull`, so result tables/CSV gain a cull column.
- CSV output (BenchCommand ~line 433) and result rows gain the target/actual cull %.

Context: options in Sources/metalsprockets-gaussian-splat/BenchCommand.swift (`--counts` ~line 32, camera ~line 208 via LookAt position (0,0,2.5)).

---

## 139: Remove CPU sorting and AsyncSortManager APIs

+++
status: closed
priority: low
kind: task
labels: performance, cleanup, refactor, effort:l, area:sorting
created: 2026-08-18T23:38:25Z
updated: 2026-10-23T14:20:32Z
closed: 2026-09-14T16:32:49Z
+++

The library still contains the obsolete CPU sorting path and AsyncSortManager-based API even though rendering now owns GPU sorting directly. This duplicates sorting infrastructure, exposes obsolete choices to clients, and retains code that is no longer needed.

Remove all CPU sort code and all AsyncSortManager code and API. No CPU fallback remains. Rendering must use the directly integrated GPU sort path.

Affected surface includes:
- CPURadixSort, CPUSplatRadixSorter, SplatSorter, and every other CPU sorting implementation or adapter.
- AsyncSortManager and manager-based public API.
- CPU/GPU sort selection enums, renderer cases, CLI options, statistics, benchmarks, tests, and documentation.
- Dead buffer pooling, streams, and support types used only by CPU sorting or AsyncSortManager.

The GPU sort requires 64-bit atomics. Supported deployment targets must therefore require compatible GPU families rather than retaining a CPU fallback.

Motivation data: spark/CPU-sort takes 169 ms versus 81 ms for GPU sorting at 8M splats and scales worse below that.

- `2026-09-14T16:32:49Z`: Removed CPU sort path and AsyncSortManager. Spark now sorts, culls, and renders on the GPU only. Deleted CPURadixSort, CPUSplatRadixSorter, SplatSorter, AsyncSortManager, SortEvent, SingleValueStream, the .sparkCPU renderer, the CLI --sort option, and related tests/docs. Per-eye visionOS sort ordering tracked separately in #164.

---

## 140: Adopt blur-reduction render tuning; make it runtime-configurable

+++
status: closed
priority: medium
kind: enhancement
labels: quality, performance, area:rendering
created: 2026-08-19T00:23:34Z
updated: 2026-10-23T14:20:32Z
closed: 2026-08-19T00:37:14Z
+++

Port the render-quality tuning from the sibling gaussiansplats-ios (its BlurReduction experiments). Our Spark fragment/vertex shader hardcodes softer, larger splat defaults than theirs; matching their tuned values makes the image sharper AND cuts fragment cost (smaller splat footprints = less overdraw), which is the dominant cost at ~1M splats.

Current (Sources/MetalSprocketsGaussianSplatShaders/Metal/SparkSplatRenderShader.metal) vs sibling tuned:
- MAX_STD_DEV: 2.8284 (sqrt 8) -> 2.5   (Gaussian cutoff radius; smaller = tighter splats, ~22% fewer fragments/splat)
- MIN_ALPHA:  0.5/255 -> 2.0/255        (skip more near-transparent splats)
- blurAmount: 0.3 -> 0.05               (AA covariance dilation in px^2; ours is 6x blurrier and inflates every splat) — the big one

Work:
1. Update the three defaults to the tuned values. Low effort (constants), but regenerate the golden images (this is an intentional visual change) after eyeballing on real content.
2. Make them runtime-configurable rather than compile-time constants: add a SplatRenderTuning struct { maxStdDev, minAlpha, blurAmount } passed to the render pipeline (vertex + fragment), mirroring the sibling. Lets callers trade sharpness/perf without recompiling shaders. Wire an optional tuning through SplatView / OffscreenSplatRenderer / the CLI.
3. Measure fragment_ms before/after with `just sort-perf` (reports vertex/fragment split) to quantify the fragment savings.

Other non-perf items from the sibling worth considering later (noted here so they are not lost; file separately if pursued):
- On-demand rendering in the live view (redraw only on change; report redraws skipped).
- Two-buffer cross-fade when switching splat clouds (crossfade shader).
- GPU fault detection after command-buffer completion; label Metal resources + GPU-capture debug groups.
- Reference 3DGS renderer + SparkJS screenshot CLI for quality comparison.
- RFC 0004 stable splat sort order.

Source: ~/Shared/Work/Projects/gaussiansplats-ios (SplatRenderTuning in Sources/GaussianSplatShaders/include/SparkSplatRenderShader.h; defaults in Sources/GaussianSplatMetal/Render/SparkSplatRenderer.swift; BlurReduction/ folder).

---

## 141: CLI renderer lacks equirectangular projection

+++
status: closed
priority: low
kind: enhancement
labels: effort:l, area:rendering, area:cli
created: 2026-08-24T17:30:49Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

The offline renderer only supports perspective projection. It cannot render a 360°×180° equirectangular panorama from a camera position.

- `2026-08-24T17:54:37Z`: Resized to effort:l: equirectangular projection is nonlinear and requires render/shader, culling, seam-handling, and golden-image work rather than only a CLI option.
- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 142: CLI renderer lacks an explicit camera up vector

+++
status: closed
priority: low
kind: enhancement
labels: effort:s, area:rendering, area:cli
created: 2026-08-24T17:30:49Z
updated: 2026-10-23T14:20:35Z
closed: 2026-08-24T17:50:00Z
+++

The offline renderer accepts camera position and look-at target, but has no direct camera-up option. Users cannot define camera roll or resolve look-at orientation without supplying a rotation or full camera matrix.

- `2026-08-24T17:50:00Z`: Added --camera-up and JSON cameraUp support with validation for zero, parallel, matrix, and rotation conflicts.

---

## 143: CLI renderer lacks depth-of-field controls

+++
status: closed
priority: low
kind: enhancement
labels: effort:l, area:rendering, area:cli
created: 2026-08-24T17:30:49Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

The offline renderer cannot simulate depth of field. It has no aperture, focus-distance, or sensor-size controls, so every rendered depth remains equally sharp.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 144: CLI renderer lacks camera motion blur

+++
status: closed
priority: low
kind: enhancement
labels: effort:l, area:rendering, area:cli
created: 2026-08-24T17:30:50Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

The offline renderer cannot accumulate samples along a camera movement. It has no end camera position, target, or up vector, shutter fraction, or motion-sample count.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 145: Debug visualizations only support CPU-sorted Spark rendering

+++
status: closed
priority: medium
kind: enhancement
created: 2026-08-24T19:50:05Z
updated: 2026-08-24T20:02:42Z
closed: 2026-08-24T20:02:42Z
+++

`SparkSplatDebugRenderPipeline` requires caller-provided `SplatIndices` from the CPU sort path. The debug modes cannot use the `sparkGPU` renderer's GPU sorting and frustum culling.

Expected: Spark debug visualizations are available with GPU-sorted rendering, without requiring CPU-sorted indices.

- `2026-08-24T20:02:42Z`: GPU-sorted Spark rendering now accepts debug parameters and renders debug modes from GPU-generated indices.

---

## 146: Support loading LCC splat datasets

+++
status: closed
priority: medium
kind: feature
labels: effort:l, area:splats
created: 2026-08-24T21:15:41Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

Lixel CyberColor (LCC) datasets are not currently supported by `SplatLoader`. An LCC dataset uses a `.lcc` JSON metadata file with companion `index.bin` and `data.bin` files, plus optional spherical-harmonic and environment data.

LCC supports spatial partitioning and multiple LOD levels, so loading requires an explicit LOD policy. The current loader materializes a complete `SplatBufferResult` and does not expose spatial streaming or a separate environment cloud.

References:
- LCC specification: https://github.com/xgrids/LCCWhitepaper
- PlayCanvas LCC reader: https://github.com/playcanvas/splat-transform/blob/main/src/lib/readers/read-lcc.ts
- Minimal LCC decoder: https://github.com/wallabyway/lcc-decoder
- PLY-to-LCC encoder: https://github.com/Deep-In-Sight/ply2lcc
- LCC2 specification: https://github.com/xgrids/LCC2Whitepaper
- Related LCC2 issue: #87

- `2026-08-27T03:14:52Z`: Related: #87 covers the distinct LCC2 container format.
- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 147: Color splats by classification ID in the debug renderer

+++
status: closed
priority: medium
kind: enhancement
labels: effort:m, area:rendering
created: 2026-08-25T01:58:54Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

The debug renderer can color splats by properties such as size, depth, opacity, and cloud index, but it cannot consume a per-splat classification ID and assign a categorical color.

This prevents visual inspection of externally generated classifications, including k-means cluster assignments. Classification IDs must remain associated with the correct splats when clouds use Morton ordering or sorted render indices.

- `2026-10-23T21:16:42Z`: Read the debug pipeline and GPUSplatCloud. Punting: needs API decisions the code can't settle. (1) Where the per-splat IDs live: a side buffer per cloud, or a splat attribute — this overlaps the deferred #156 (custom per-splat attributes). (2) Morton ordering: GPUSplatCloud's Morton init discards the permutation, so caller-supplied IDs in source order can't be matched; we'd need to keep the permutation (or reorder IDs with the splats at load). (3) Palette: fixed hash colors vs caller-supplied table, and the ID cap. Unblocker: should IDs be a per-cloud side buffer reordered with the splats at load (my suggestion), or wait for #156?
- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 148: SplatView owns debug rendering concerns

+++
status: closed
priority: medium
kind: enhancement
created: 2026-08-25T01:59:44Z
updated: 2026-08-25T02:24:14Z
closed: 2026-08-25T02:24:14Z
+++

SplatView reads splatDebugParams from the SwiftUI environment and conditionally selects SparkSplatDebugRenderPipeline through GPUSortedSplatRenderPipeline. This couples the general-purpose view to debug-only configuration and rendering behavior.

SplatView should remain focused on normal renderer selection and presentation. Debug rendering should be available independently, without adding debug state or behavior to SplatView.

- `2026-08-25T02:00:54Z`: Debug rendering is an unusual, uncommon workflow and is not part of the normal rendering flow. SplatView must not use debug views or surface any debug functionality.
- `2026-08-25T02:24:14Z`: Implemented: debug rendering is removed from SplatView and the normal rendering flow, moved into its own SPM product and shader target, and integrated into the example through a separate DebugSplatView/RenderView.

---

## 149: Debug rendering ships in the main library target

+++
status: closed
priority: medium
kind: enhancement
created: 2026-08-25T01:59:53Z
updated: 2026-08-25T02:24:14Z
closed: 2026-08-25T02:24:14Z
+++

Debug rendering types, shaders, and APIs currently ship with the main MetalSprocketsGaussianSplats library and shader targets. Applications that only need production rendering still compile and distribute this debug-only surface.

Debug rendering should be available as a separate Swift Package Manager product and target so clients opt into it explicitly.

- `2026-08-25T02:00:54Z`: Debug rendering is an unusual, uncommon workflow and is not part of the normal rendering flow. SplatView must not use debug views or surface any debug functionality.
- `2026-08-25T02:24:14Z`: Implemented: debug rendering is removed from SplatView and the normal rendering flow, moved into its own SPM product and shader target, and integrated into the example through a separate DebugSplatView/RenderView.

---

## 150: Big-endian binary PLY files bypass GPU decoding

+++
status: closed
priority: low
kind: enhancement
labels: effort:s, area:io
created: 2026-08-25T17:59:31Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

Binary little-endian PLY files use the GPU decoder, but binary big-endian files fall back to CPU decoding. This makes loading large big-endian PLY files substantially slower than equivalent little-endian files.

Expected: Binary PLY files can use the accelerated loading path regardless of byte order.

Actual: Only binary little-endian PLY files use GPU decoding.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 151: Release builds can embed development-only Metal shader source

+++
status: closed
priority: high
kind: bug
labels: release-builds, area:metal
created: 2026-08-25T22:10:25Z
updated: 2026-10-23T14:20:45Z
closed: 2026-08-25T22:53:27Z
+++

The MetalCompilerPlugin is attached to the MetalSprocketsGaussianSplatShaders and MetalSprocketsGaussianSplatsDebugShaders targets, but the manifest does not provide a configuration-dependent compilation condition to the plugin. MetalCompilerPlugin cannot read SwiftPM's active debug or release configuration directly. As a result, its debug metallib behavior cannot differ safely between configurations, and release products can contain development-only embedded Metal shader source. App Store validation reports ITMS-91306 for affected archives.

Expected: Debug builds retain shader debugging support. Release builds produce metallibs without embedded development-only shader source.

Actual: The plugin invocation has no target build-setting signal that distinguishes debug from release.

## Proposed fix (per user)

Update MetalCompilerPlugin to a version that supports configuration conditions. Then add this setting to every target that uses the plugin:

```swift
cSettings: [
    .define("METAL_COMPILER_PLUGIN_DEBUG", .when(configuration: .debug))
],
```

- `2026-08-25T22:53:27Z`: Updated MetalSprockets to 0.1.13 and added debug-only METAL_COMPILER_PLUGIN_DEBUG settings to both shader targets. Debug and release builds plus the full test suite pass.

---

## 152: SOG loading copies stored ZIP entries into Data

+++
status: closed
priority: low
kind: enhancement
labels: effort:s, area:io, area:sog
created: 2026-08-27T03:01:37Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

SOGReaderGPU loads every archive entry through ZipArchive.data(for:), allocating and copying each complete entry into Data before image decoding and Metal upload. SOG bundles use stored ZIP entries, and SwiftZipReader exposes span-based access for those entries.

Expected: stored SOG payloads can flow from the memory-mapped archive into decoding and upload without an intermediate full-entry Data copy. Preserve checksum validation and existing extraction error behavior.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 153: Add unified writers for every readable splat format

+++
status: closed
priority: medium
kind: feature
labels: effort:xl, area:io
created: 2026-08-27T03:59:48Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

Provide a shared writer API for every splat format the library can read, including PLY, SPZ, and SOG. Writers must support Data and file URL output, preserve spherical harmonics where the destination format permits it, and report lossy or unsupported conversions.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 154: Add editable splat cloud storage

+++
status: closed
priority: medium
kind: feature
labels: effort:xl, area:splats
created: 2026-08-27T03:59:49Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

Provide an editable splat-cloud representation that supports inserting, updating, and deleting splats while preserving stable identities. It must support rebuilding or updating the GPU buffers after edits and recovering editable data from loaded clouds.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 155: Add GPU-assisted splat picking and region selection

+++
status: closed
priority: medium
kind: feature
labels: effort:xl, area:rendering
created: 2026-08-27T03:59:49Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

Support point picking, screen-space marquee selection, and 3D bounding-box selection. Selection results must use stable splat identities rather than transient sorted or render-buffer indices.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 156: Support custom per-splat attributes

+++
status: closed
priority: medium
kind: feature
labels: effort:l, area:splats
created: 2026-08-27T03:59:49Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

Add typed custom attribute storage and mutation for individual splats. Preserve attributes through edits and compatible file formats, and report when a destination format cannot encode them.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 157: Provide a complete public splat-cloud initializer

+++
status: closed
priority: medium
kind: feature
labels: effort:m
created: 2026-08-27T03:59:50Z
updated: 2026-09-14T16:57:29Z
closed: 2026-09-14T16:57:29Z
+++

Provide a clear public initializer for constructing a splat cloud from application-generated splat data, including spherical harmonics and other supported attributes. The initializer must produce a cloud ready for rendering without requiring file-format round trips or access to internal APIs.

---

## 158: Support the SGS file format

+++
status: closed
priority: medium
kind: feature
labels: effort:l, area:io
created: 2026-08-27T04:03:21Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

Add SGS file-format support, including format detection, decoding into the library’s splat representation, and encoding when SGS supports writing.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 159: Avoid rendering unchanged splat scenes

+++
status: closed
priority: medium
kind: enhancement
labels: performance, power, effort:m, area:rendering
created: 2026-08-27T06:05:48Z
updated: 2026-12-16T19:05:09Z
closed: 2026-12-16T19:05:09Z
+++

Splat rendering currently produces frames continuously even when the visible scene is unchanged. This wastes GPU time and power when splat data, transforms, camera state, viewport, renderer configuration, and other render inputs remain stable.

Expected behavior: render a new frame when a render-affecting input changes or an animation requires it. Reuse the existing frame while the scene is unchanged. Changes to transforms, splat data, camera state, viewport size, renderer configuration, and other visible inputs must invalidate the frame.

- `2026-10-23T21:16:18Z`: Investigated SplatView/RenderView. Punting: MetalSprockets RenderView's update closure never sets needsDisplay, so enabling .metalEnableSetNeedsDisplay(true)/.metalIsPaused(true) would freeze the view on input changes. A real fix needs a MetalSprockets change (mark needsDisplay in RenderView's update when on-demand drawing is enabled), plus a per-renderer opt-out: stochastic and PointSplat accumulate across frames and need continuous drawing. Unblocker: OK to change MetalSprockets RenderView first (separate repo), or should SplatView own an explicit invalidation API?
- `2026-12-16T18:46:56Z`: MetalSprockets #553 (0.3.9) added on-demand RenderView: SwiftUI updates render a frame, and RenderViewContext.requestFrame() asks for one. This package pins MetalSprockets 0.2.9.

---

## 160: Spark renderer inherits depth state from preceding render pipelines

+++
status: closed
priority: medium
kind: none
created: 2026-08-27T13:43:28Z
updated: 2026-08-27T13:46:06Z
closed: 2026-08-27T13:46:06Z
+++

When SparkSplatRenderPipeline is encoded after a pipeline that binds a depth-stencil state, such as MetalSprocketsAddOns GridShader, Spark unintentionally renders with that previously bound state.

Metal command encoders retain the last depth-stencil state. Spark does not request depth testing, but its pipeline does not explicitly bind a disabled depth state, so the prior pipeline's depth comparison and writes remain active. This causes splats behind the previously rendered grid plane to be clipped.

Expected: SparkSplatRenderPipeline renders without depth testing regardless of pipelines encoded before it.

Actual: Spark inherits the preceding pipeline's bound depth-stencil state.

Reproduction:
1. Create one RenderPass.
2. Encode GridShader, which uses .less depth comparison with writes enabled.
3. Encode SparkSplatRenderPipeline.
4. Observe splats behind the grid plane being rejected.

Spark should explicitly bind a depth-disabled state, or otherwise guarantee that its required depth behavior is independent of encoder state left by preceding elements.

- `2026-08-27T13:46:06Z`: Spark now binds a depth-disabled state before drawing, preventing inherited encoder depth state.
- `2026-08-27T13:48:05Z`: Extended the fix to every depth-free render pipeline: Spark debug, point-splat blit, tile splat passes, and tile heat map. Stochastic rendering keeps its explicit caller-selected depth state because depth testing is required.

---

## 161: TileBasedSplatPass and PointSplatRenderPipeline offer no load-action control over the color attachment

+++
status: closed
priority: medium
kind: none
labels: area:api
created: 2026-09-09T20:23:10Z
updated: 2026-10-23T14:20:37Z
closed: 2026-09-09T20:29:55Z
+++

Both passes unconditionally clear the drawable's color attachment. Callers that draw content before the splat pass (for example a background or scene-guides pass) lose it, and cannot opt into loadAction .load. Radiance works around this by drawing its guides in a separate trailing pass with a renderPassDescriptorModifier, which forces guides to composite on top of splats instead of behind them.

- `2026-09-09T20:29:55Z`: TileBasedSplatPass gained a colorLoadAction init parameter, PointSplatRenderPipeline.Configuration gained colorLoadAction, and the tile heat-map overlay now always loads instead of re-clearing.

---

## 162: Point splat blit overwrites content drawn by earlier passes

+++
status: closed
priority: medium
kind: bug
created: 2026-09-09T20:36:44Z
updated: 2026-09-09T20:37:00Z
closed: 2026-09-09T20:37:00Z
+++

pointSplatResolve writes alpha 1 for every pixel and the fullscreen blit draws without blending, so the point renderer owns the entire framebuffer. Content drawn by earlier passes in the same frame (for example a scene-guides/grid pass that the splat pass composites over via loadAction .load) is overwritten even where no splat covers the pixel.

- `2026-09-09T20:37:00Z`: pointSplatResolve now excludes clear-depth subsamples and writes coverage as premultiplied alpha; the blit blends source-over and unpremultiplies around the sRGB decode.

---

## 163: SH storage is duplicated per splat instead of preserving indexed palettes

+++
status: closed
priority: high
kind: enhancement
labels: performance, effort:xl, impact:high, area:rendering, area:io, area:memory
created: 2026-09-10T05:07:58Z
updated: 2026-10-23T21:42:17Z
closed: 2026-10-23T21:42:17Z
+++

Spherical-harmonics coefficients are currently expanded into a dense row for every splat, and render shaders derive the SH row from the splat index. Formats such as SOG can encode a shared SH palette plus a per-splat palette index, but loading expands that palette and loses the indirection.

This materially increases resident memory and memory bandwidth. The indexed approach in `~/Shared/Work/Projects/gaussiansplats-ios/` preserves the palette, stores `shIndex` in the otherwise padded 32-byte `SparkSplat`, and uses that index during SH evaluation. In that project, this also improved vertex-shader performance by about 15%.

Multi-file rendering makes this difficult: each cloud may have its own SH buffer, palette/index space, coefficient count, and degree. The mapping must remain cloud-local and correct through loading, Morton reordering, sorting, and every renderer that evaluates SH. Dense formats still need an identity mapping or equivalent representation without regressing their load paths.

## Proposed fix (per user)
Preserve indexed SH data through loading and evaluate SH using a per-splat index, following the approach in `gaussiansplats-ios`, while supporting multiple simultaneously rendered files/clouds.

## Acceptance criteria
- Indexed source formats retain one SH palette plus a per-splat index instead of expanding coefficients per splat.
- Multi-file rendering resolves every splat against the correct cloud-local SH buffer and index space.
- Reordering and sorting preserve the splat-to-SH mapping.
- Spark, stochastic, PointSplat, and debug SH paths either support the representation or explicitly use a verified compatible fallback.
- Dense PLY/SPZ and non-SH inputs continue to load and render correctly.
- Tests cover shared palette rows, multiple clouds with overlapping local indices, and reorder/sort correctness.
- Benchmarks report GPU memory and vertex-stage timing before and after the change.

\- `2026-09-14T21:59:18Z`: Benchmark (Helmet.sog, 34,734 splats, SH degree 3, 45 floats/splat):
- SH palette entries: 32,768 (from meta.json shN.count).
- SH memory before (dense, per-splat): 34,734*45*4 = 5.96 MiB.
- SH memory after (shared palette): 32,768*45*4 = 5.63 MiB (~5.7% smaller).
- Render (1024^2, 30f, debug): vertex 0.052ms, gpu sort 0.154ms, render 0.321ms median; no visual regression.

Savings scale with palette sharing. Helmet's palette is nearly as large as its splat count, so the win is small here; heavily-deduplicated SOG palettes (e.g. 64 entries) save the vast majority of SH memory. The pipeline now preserves whatever sharing the source encodes instead of always expanding to one row per splat.

Multi-cloud GPU sort (cloudIndex propagation) tracked separately in #172.

- `2026-10-23T14:20:27Z`: Related: #172 (multi-cloud GPU sort does not carry cloudIndex).
- `2026-10-23T21:42:17Z`: Closing. Stages 1-3 landed earlier (per-splat shIndex everywhere, SOG palette preserved, public palette initializer); #172 fixed the multi-cloud sort. Added multiCloudPalettesWithOverlappingIndicesRenderLikeDense (two clouds both using local index 0 with different palettes, multi-cloud GPU sort + render == dense single cloud; fails if a palette is swapped). Packed PointSplat unpack now sets shIndex = 0 (that path is shDegree 0). Follow-ups: #188 (high-level multi-cloud render path), #189 (packed PointSplat SH).

---

## 164: visionOS Spark renderer uses a single shared sort order across both eyes

+++
status: closed
priority: low
kind: bug
labels: effort:m, area:sorting, visionOS
created: 2026-09-14T16:29:26Z
updated: 2026-12-16T18:46:56Z
closed: 2026-12-16T18:46:56Z
+++

The visionOS immersive Spark path (`SplatImmersiveContent` / `SplatImmersiveGPUSortElement`) sorts once for the whole frame using the left-eye depth as the sort key, then renders both eyes from that one order via vertex amplification.

The removed CPU sort path (issue #139) previously sorted each eye separately, giving each eye its own back-to-front order. Sorting per eye removes depth-order disagreement between the eyes for distant splats, which can matter for stereo correctness.

Restore per-eye sort ordering for the GPU path on visionOS: sort each eye independently (its own GPU sort by that eye's depth) and render each eye with its own sorted indices, rather than sharing one order.

Introduced by the CPU-sort removal in #139.

- `2026-12-16T18:46:56Z`: Closing; refile if a visible stereo artifact shows up.

---

## 165: PointSplat 'empty scene renders background' test fails: all pixels wrong

+++
status: closed
priority: low
kind: bug
labels: effort:s, area:pointsplat, area:tests
created: 2026-09-14T16:34:09Z
updated: 2026-10-23T14:20:46Z
closed: 2026-09-14T17:36:29Z
+++

The test `PointSplatComputePass › emptyScene` (`empty scene renders background`) fails locally with all 768 channel expectations (16×16×3) failing, so the entire output texture is wrong, not just a few pixels.

The test renders a single fully-transparent splat (color alpha 0) over a background of (0.25, 0.5, 0.75) and expects every pixel to equal the background within 0.01. Instead every pixel is off, which suggests the PointSplat compute pass is not clearing/writing the configured background color for a scene with no visible contribution (or is writing black / uninitialized values).

Unrelated to the CPU-sort removal (#139) — the PointSplat compute path was not modified. Appears pre-existing and possibly GPU/driver dependent (other GPU-dependent tests in this suite behave similarly). Needs investigation to determine whether it is a background-fill bug in the point renderer or a test-environment issue.

Location: Tests/MetalSprocketsGaussianSplatsTests/PointSplatComputePassTests.swift, `emptyScene()`.

- `2026-09-14T17:36:29Z`: Stale test, not a renderer bug. Since #162 pointSplatResolve emits premultiplied color with coverage alpha (uncovered subsamples are transparent; background is composited downstream via source-over). The emptyScene test still asserted the old opaque-background contract. Updated it to verify an empty scene resolves to fully transparent.

---

## 166: Refactor Metal shaders into reusable helper functions

+++
status: closed
priority: low
kind: task
labels: code-style, refactor, effort:l, area:rendering, area:shaders
created: 2026-09-14T16:43:24Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

The Metal shader code duplicates logic that should live in shared, reusable helper functions. Shaders should be composed of small, named, reusable parts rather than inlining the same math in each entry point.

Known examples:
- **Quad generation from a splat** — the code that turns a splat's covariance/eigenvectors into a screen-space quad (corner offsets, extents) is written inline in the vertex shaders (e.g. SparkSplatRenderShader, StochasticSplatRenderShader) instead of a single shared function that every renderer calls.
- **Spherical harmonics** — evaluateSH is already shared in SparkSplatSupport.h, but the surrounding SH setup (view direction, degree/index handling, palette lookup) is still partly duplicated at each call site and could be consolidated further.

Desired outcome:
- A pass over all files in Sources/MetalSprocketsGaussianSplatShaders/Metal that identifies logic which is (or should be) common and extracts it into well-named helper functions in shared headers (like SparkSplatSupport.h).
- Extract even single-use blocks when pulling them into a named function improves clarity and future reuse.
- Renderers (Spark, Stochastic, PointSplat, Tile, debug) share the same helpers for quad construction, SH evaluation, projection/culling math, and any other common operations found during the scan.
- No behavior change; output must remain identical (golden-image and convergence tests still pass).

This is primarily a readability/maintainability and reuse refactor, not a functional change.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 167: Pinch to zoom does not work on iPad

+++
status: closed
priority: medium
kind: bug
labels: ipad, area:input
created: 2026-09-14T16:50:39Z
updated: 2026-10-23T14:20:46Z
closed: 2026-09-14T17:02:22Z
+++

Reported on iPad: pinch-to-zoom does not work. Expected: pinching changes the zoom. Actual: the gesture does not zoom the view. Device model and OS version were not specified.

- `2026-09-14T17:02:22Z`: User verified that updating dependencies fixed pinch-to-zoom on iPad. Dependency update committed as 291d97d3 (Interaction3D 0.1.12).

---

## 168: Selecting a sphere size in Generate does nothing on iPad

+++
status: closed
priority: medium
kind: bug
labels: ipad, area:ui
created: 2026-09-14T16:50:39Z
updated: 2026-10-23T14:20:45Z
closed: 2026-09-14T17:13:01Z
+++

Confirmed on iPad: the Generate menu opens, but tapping a sphere size does nothing.

Reproduction:
1. Open the Generate menu on iPad.
2. Tap a sphere size.

Expected: generate and display a sphere of the selected size.
Actual: selecting the size has no visible effect.

This clarifies the earlier report that Generate seemed to require multiple taps. The menu opens successfully; the failure occurs when selecting a sphere size.

- `2026-09-14T17:13:02Z`: Fixed by isolating frame-timing state in a dedicated FrameTimingOverlay view modifier. Per-frame FPS updates were invalidating the whole ContentView (including the toolbar/Generate menu), which swallowed the sphere-size selection. The overlay now owns its own @State so timing updates invalidate only that subtree.

---

## 169: FPS meter flashes at 60 FPS on iPad

+++
status: closed
priority: medium
kind: bug
labels: ipad, effort:xs, area:ui
created: 2026-09-14T17:00:15Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

Reported on iPad: the FPS meter visibly flashes while showing 60 FPS. Expected: the meter remains visually stable while the frame rate is steady. Device model and iPadOS version were not specified.

- `2026-12-16T18:35:40Z`: Question 1: Which iPad model and iPadOS version show the flashing, and does it happen with ProMotion (120 Hz) displays only? Recommended: Test on a ProMotion iPad first
- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 170: visionOS: cp_frame_end_submission() failure when exiting immersive mode

+++
status: closed
priority: high
kind: bug
labels: visionOS
created: 2026-09-14T17:48:28Z
updated: 2026-09-14T21:14:05Z
closed: 2026-09-14T21:14:05Z
+++

Exiting immersive mode on visionOS produces a client error and crash.

Runtime log:
BUG IN CLIENT: cp_frame_end_submission() failed because the frame is not valid. Are failures from calls to cp_frame_query_drawables() or cp_frame_predict_timing() properly handled? (Namespace: 18, Code:2)

Reproduction:
1. Enter immersive mode on visionOS.
2. Exit immersive mode.

Expected: return to the windowed view without error.
Actual: CompositorServices reports an invalid-frame submission and the app crashes.

The message indicates a Compositor Services frame was submitted (cp_frame_end_submission) after it was no longer valid, likely a frame in flight when the immersive space tears down. Device: Apple Vision Pro (model/OS not specified).

- `2026-09-14T21:14:05Z`: Fixed upstream in MetalSprockets#398 (b65b9323), verified by the user on Vision Pro. MSGS now depends on MetalSprockets 0.1.15.

---

## 171: Point renderer crashes on unsupported GPUs instead of failing gracefully

+++
status: closed
priority: high
kind: bug
labels: effort:s, area:pointsplat, area:rendering
created: 2026-09-14T18:53:22Z
updated: 2026-12-16T18:50:16Z
closed: 2026-12-16T18:50:16Z
+++

Selecting the Point renderer on a GPU without 64-bit atomics crashes the app.

PointSplatRenderPipeline.init throws PointSplatError.unsupportedDevice when the device is not Apple9/Mac2. That throw propagates out of the RenderView draw closure and becomes a fatal error:

MetalSprocketsUI/RenderView.swift:632: Fatal error: Error when drawing #0: unsupportedDevice

Reproduction:
1. Run on a GPU that lacks 64-bit atomics (pre-Apple9 / pre-Mac2).
2. Select the Point renderer.

Expected: the Point renderer is unavailable or degrades gracefully (e.g. hidden/disabled in the picker, or a visible message), without crashing.
Actual: the app hits a fatalError in RenderView's draw closure and terminates.

The device-capability throw happens per-frame inside the render loop, where there is no error handling, so any thrown error there is fatal.

---

## 172: Multi-cloud GPU sort does not carry cloudIndex (single-cloud only)

+++
status: closed
priority: medium
kind: enhancement
labels: effort:l, area:sorting, area:rendering, area:gpu, area:multicloud
created: 2026-09-14T21:57:51Z
updated: 2026-10-23T21:19:20Z
closed: 2026-10-23T21:19:20Z
+++

The GPU splat sort (GPUSplatSortComputePass) sorts a single cloud per pass and always emits cloudIndex 0. Rendering supports a MultiCloudArgumentBuffer (each cloud has its own splats, SH palette, and shIndex space, selected by IndexedDistance.cloudIndex), but nothing produces a merged, correctly-tagged sort order across multiple clouds on the GPU.

Additionally, the 32-bit sort-key mode packs the full depth into the key and drops cloudIndex entirely, so even if a multi-cloud producer existed it would be lost in 32-bit mode.

Impact: multiple simultaneously-rendered clouds cannot be depth-sorted together via the GPU path. The indexed-SH work (#163) is correct per cloud, but multi-cloud compositing across clouds is unresolved.

Expected: a GPU sort path that merges splats from several clouds into one back-to-front order while preserving each splat's cloudIndex and per-cloud shIndex, in both 16- and 32-bit key modes.

Context: surfaced while implementing indexed SH palettes (#163).

- `2026-10-23T14:20:27Z`: Related: #163 (indexed SH palettes; per-cloud correct, cross-cloud sort unresolved here).

---

## 173: Stochastic renderer: keep splat buffers resident via ResourceCollection

+++
status: closed
priority: low
kind: enhancement
labels: area:rendering, area:metal4, area:residency
created: 2026-10-02T20:24:36Z
updated: 2026-10-23T14:20:42Z
closed: 2026-10-02T20:44:29Z
+++

Commit 8df76f15 fixed this for the Spark GPU-sort path (`GPUSortResources`, `SparkSplatRenderPipeline`). Long-lived buffers that go through the automatic `ResidencyTracker` are removed from the residency set and added again on every frame. The fix: put them in a `ResourceCollection` that the owner keeps, register each buffer once, and attach the collection with `.useResourceCollection(_:)` (MetalSprockets #474).

Done when a GPU capture of this renderer shows no per-frame `addAllocation`/`removeAllocation` for its long-lived buffers.

Scope: `StochasticSplatRenderPipeline`. It reads each cloud's Splats and SHCoefficients buffers.

- `2026-10-02T20:44:29Z`: Fixed: persistent ResourceCollections and Metal 4 pass barriers for all renderers.

---

## 174: Tile-based renderer: keep TileSplatResources buffers resident via ResourceCollection

+++
status: closed
priority: low
kind: enhancement
labels: area:rendering, area:metal4, area:residency
created: 2026-10-02T20:24:36Z
updated: 2026-10-23T14:20:42Z
closed: 2026-10-02T20:44:29Z
+++

Commit 8df76f15 fixed this for the Spark GPU-sort path (`GPUSortResources`, `SparkSplatRenderPipeline`). Long-lived buffers that go through the automatic `ResidencyTracker` are removed from the residency set and added again on every frame. The fix: put them in a `ResourceCollection` that the owner keeps, register each buffer once, and attach the collection with `.useResourceCollection(_:)` (MetalSprockets #474).

Done when a GPU capture of this renderer shows no per-frame `addAllocation`/`removeAllocation` for its long-lived buffers.

Scope: `TileSplatResources` (TileSplatIndicesA/B, TileCounters, TileOffsets, MaxTileCount, TileCountersReadback, TileProjectedSplats) and the cloud buffers. The buffers are rebuilt on resize, so unregister the old ones then. `TileBasedSplatPass` and `TileBinningComputePass` use `useComputeResources`; replace that or add the collection.

- `2026-10-02T20:44:29Z`: Fixed: persistent ResourceCollections and Metal 4 pass barriers for all renderers.

---

## 175: PointSplat renderer: keep buffers resident via ResourceCollection

+++
status: closed
priority: low
kind: enhancement
labels: area:pointsplat, area:metal4, area:residency
created: 2026-10-02T20:24:36Z
updated: 2026-10-23T14:20:42Z
closed: 2026-10-02T20:44:30Z
+++

Commit 8df76f15 fixed this for the Spark GPU-sort path (`GPUSortResources`, `SparkSplatRenderPipeline`). Long-lived buffers that go through the automatic `ResidencyTracker` are removed from the residency set and added again on every frame. The fix: put them in a `ResourceCollection` that the owner keeps, register each buffer once, and attach the collection with `.useResourceCollection(_:)` (MetalSprockets #474).

Done when a GPU capture of this renderer shows no per-frame `addAllocation`/`removeAllocation` for its long-lived buffers.

Scope: the buffers that `PointSplatRenderPipeline` makes (framebuffer, counts, colors, renderedMask, lodFlags, stats, group culling buffers), the `PointSplatWorkloadDistributor` buffers, and `PackedSplatCloud`. The buffers that depend on drawable size are rebuilt on resize, so unregister the old ones then.

- `2026-10-02T20:44:30Z`: Fixed: persistent ResourceCollections and Metal 4 pass barriers for all renderers.

---

## 176: Debug Spark pipeline: keep CloudData and splat buffers resident via ResourceCollection

+++
status: closed
priority: low
kind: enhancement
labels: debug, area:metal4, area:residency
created: 2026-10-02T20:24:37Z
updated: 2026-10-23T14:20:42Z
closed: 2026-10-02T20:44:30Z
+++

Commit 8df76f15 fixed this for the Spark GPU-sort path (`GPUSortResources`, `SparkSplatRenderPipeline`). Long-lived buffers that go through the automatic `ResidencyTracker` are removed from the residency set and added again on every frame. The fix: put them in a `ResourceCollection` that the owner keeps, register each buffer once, and attach the collection with `.useResourceCollection(_:)` (MetalSprockets #474).

Done when a GPU capture of this renderer shows no per-frame `addAllocation`/`removeAllocation` for its long-lived buffers.

Scope: `SparkSplatDebugRenderPipeline`. It makes a new CloudData buffer on every body evaluation (no cache, unlike `SparkSplatRenderPipeline`), so it churns allocations as well as residency. Copy the cache and collection from `SparkSplatRenderPipeline`.

- `2026-10-02T20:44:30Z`: Fixed: persistent ResourceCollections and Metal 4 pass barriers for all renderers.

---

## 177: Standalone GPUSplatSortComputePass does not keep the Splats buffer resident

+++
status: closed
priority: low
kind: enhancement
labels: area:sorting, area:metal4, area:residency
created: 2026-10-02T20:24:37Z
updated: 2026-10-23T14:20:42Z
closed: 2026-10-02T20:44:30Z
+++

Commit 8df76f15 fixed this for the Spark GPU-sort path (`GPUSortResources`, `SparkSplatRenderPipeline`). Long-lived buffers that go through the automatic `ResidencyTracker` are removed from the residency set and added again on every frame. The fix: put them in a `ResourceCollection` that the owner keeps, register each buffer once, and attach the collection with `.useResourceCollection(_:)` (MetalSprockets #474).

Done when a GPU capture of this renderer shows no per-frame `addAllocation`/`removeAllocation` for its long-lived buffers.

Scope: `GPUSplatSortComputePass` attaches `GPUSortResources.resourceCollection`, but the cloud's Splats buffer is covered only when `SparkSplatRenderPipeline` runs in the same submission. If the sort pass runs alone, Splats goes through the tracker. A possible fix: give `GPUSplatCloud` its own collection, which every renderer can then reuse.

- `2026-10-02T20:44:30Z`: Fixed: persistent ResourceCollections and Metal 4 pass barriers for all renderers.

---

## 178: Tile-based renderer: missing Metal 4 barriers between passes

+++
status: closed
priority: medium
kind: bug
labels: area:rendering, area:metal4, area:barriers
created: 2026-10-02T20:27:01Z
updated: 2026-10-23T14:20:46Z
closed: 2026-10-02T20:44:30Z
+++

Metal 4 does not order encoders, so a pass that reads what an earlier pass wrote needs a barrier. `TileBasedSplatPass` already starts its main render pass with `QueueBarrier(after: .dispatch, before: .vertex)`. Three passes have no barrier:

- `TileBasedSplatPipeline`: the main `RenderPass` (it reads the sorted per-tile lists). The Spark fix in `GPUSplatSortComputePass` uses `.barrierAfterPass(after: .dispatch, beforeQueueStages: .vertex)`; use the same, or a `QueueBarrier` in the consumer.
- `TileBasedSplatPipeline` and `TileBasedSplatPass`: the heat-map `RenderPass` (it reads `tileCounters`).
- `TileBasedSplatPass`: the readback `ComputePass` that copies `tileCounters`. It needs `QueueBarrier(after: .dispatch, before: .blit)`, because the binning write pass reuses the counters.

Also check write-after-read hazards across frames. `TileSplatResources` has a single set of buffers, so the next frame's clear `fill` can overwrite `tileCounters` while the previous frame still reads them.

Done when an Xcode GPU capture shows a dependency edge into each consuming pass.

- `2026-10-02T20:44:30Z`: Fixed: persistent ResourceCollections and Metal 4 pass barriers for all renderers.

---

## 179: Audit Metal 4 inter-pass barriers in the stochastic, PointSplat, and GPU reader paths

+++
status: closed
priority: low
kind: task
labels: area:metal4, area:barriers
created: 2026-10-02T20:27:02Z
updated: 2026-10-23T14:20:46Z
closed: 2026-10-02T20:44:30Z
+++

The Spark sort→render path had no dependency edge between the sort and the render encoder (fixed with `barrierAfterPass` in `GPUSplatSortComputePass`). Check the other paths for the same gap:

- `PointSplatRenderPipeline` has `QueueBarrier(after: .dispatch, before: .fragment)` on its blit pass. Confirm this is enough, and check write-after-read hazards on `PointSplatResources`, which are reused across frames.
- `PointSplatWorkloadDistributor` and `PointSplatComputePass`: check the order of passes inside each submission.
- `StochasticSplatRenderPipeline`: has a single render pass. Confirm it has no compute producer.
- `PLYReaderGPU`, `SOGReaderGPU`, `SPZReaderGPU`: check that decode output is complete before it is used.

Done when each path has its barriers or is marked as not needing them, and a GPU capture shows the expected edges.

- `2026-10-02T20:44:30Z`: Fixed: persistent ResourceCollections and Metal 4 pass barriers for all renderers.

---

## 180: Xcode 'Unused Resource' insight on GPU sort scratch buffers

+++
status: closed
priority: low
kind: task
labels: effort:xs, area:sorting, area:metal4, area:memory
created: 2026-10-02T20:35:57Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

Xcode's GPU capture Insights (Bandwidth) report "Unused Buffer x 8" (about 643 KiB) on the "GPU Splat Sort" encoder. The flagged buffers are the current slot's scratch buffers: `recordsA`, `recordsB`, `hist`, `offset`, `total`, `digitBase`, `blockCounts` and `blockBase`. This was already reported before the Metal 4 port.

## Findings (trace from 2026-10-02, Apple M5 Max, Helmet, 34,736 splats)

The buffers are used. Checked with `gpudebug`:
- The frame uses slot1. The sort dispatches bind the flagged slot1 buffers.
- `blockCounts` is fully written (68 blocks, sum 34,734).
- `drawArgs` = `{4, 34734, 0, 0}`.
- `recordsA` holds valid records (69,467 of 69,468 words are non-zero).
- The final `output` is fully decoded.

They are also registered in `GPUSortResources.resourceCollection` and bound with `.parameter(buffer:)`. Residency and binding are correct.

## What the insight means (inferred, not documented)

Xcode's GPUToolsPlatformSupport has the strings "Unused Resource", "Large Unused Resource" and "Bound Unused Resource", with the advice "Avoid loading unused resources or consider setting their purgeable state to volatile until you need them", and an internal pass `_generateUnusedOutputFindings`. The flagged buffers are exactly the sort outputs that no later encoder reads. `output` and `drawArgs`, which the render pass reads, are not flagged. So the insight probably means "this memory holds data that nothing reads after this encoder". That is true of all scratch memory.

Metal has no flag that marks a buffer as temporary (memoryless storage is for textures only). Reducing the number of scratch buffers will not remove the finding.

## Options

1. Accept the finding as expected. Add a note in `GPUSortResources` (recommended for now).
2. Allocate the scratch from an `MTLHeap` and call `makeAliasable()` after the sort, so other temporary resources in the frame (tile renderer, PointSplat) can reuse the memory. This does not save memory until there are several temporary users. It is not known whether Xcode stops reporting aliased buffers.
3. Set the scratch buffers purgeable (volatile) between uses. This is probably not worth it for data that is rebuilt every frame.

Separate memory saving, not related to the insight: only `output` and `drawArgs` need one copy per frame in flight. The other scratch buffers could be one shared set if the sort pass starts with `QueueBarrier(after: .dispatch, before: .dispatch)`. That is 3x less scratch memory; `recordsA` and `recordsB` are 8 bytes per splat each.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 181: SparkSplatRenderPipeline cloud-data cache misses modelTransform and opacity changes

+++
status: closed
priority: medium
kind: bug
labels: effort:s, area:rendering, area:spark
created: 2026-10-02T20:43:37Z
updated: 2026-10-23T21:15:57Z
closed: 2026-10-23T21:15:57Z
+++

The CloudData cache in `SparkSplatRenderPipeline` rebuilds only when `modelMatrix` changes or `cache.clouds == splatClouds` is false. `GPUSplatCloud` uses reference equality, and its `modelTransform` and `opacity` are mutable. So if you change a cloud's transform or opacity without changing the pipeline's `modelMatrix`, the old CloudData buffer stays in use and the change does not show.

Fix: key the cache on the values that go into `SplatCloudData`, as `SparkSplatDebugRenderPipeline` now does: the clouds, the combined model matrices (`modelMatrix * cloud.modelTransform`), and the opacities.

Done when changing a cloud's `modelTransform` or `opacity` shows in the next frame. Add a test.

---

## 182: Offscreen PointSplat: keep PackedSplatCloud buffer resident

+++
status: closed
priority: low
kind: enhancement
labels: area:pointsplat, area:metal4, area:residency
created: 2026-10-02T20:43:38Z
updated: 2026-10-23T14:20:42Z
closed: 2026-10-02T20:49:16Z
+++

`PointSplatComputePass` (the offscreen path) takes the splats as a raw `MTLBuffer`, which can be a `PackedSplatCloud` buffer. That buffer still uses automatic residency, so on repeated offscreen renders (benchmarks, convergence tests) it is removed from the residency set and added again each frame.

The pass already attaches `PointSplatResources.resourceCollection`. Fix: give `PackedSplatCloud` its own `ResourceCollection` (like `GPUSplatCloud.resourceCollection()`), or let callers pass a collection in, and attach it in `PointSplatComputePass`.

Done when a GPU capture of repeated offscreen PointSplat renders shows no per-frame `addAllocation`/`removeAllocation` for the splat buffer.

- `2026-10-02T20:49:16Z`: PointSplatComputePass keeps its splat buffer and output texture in a persistent ResourceCollection.

---

## 183: Credit PointSplat papers in README Acknowledgments

+++
status: closed
priority: low
kind: documentation
labels: effort:xs
created: 2026-10-07T18:51:45Z
updated: 2026-10-23T21:25:26Z
closed: 2026-10-23T21:25:26Z
+++

README Acknowledgments lists only antimatter15 and sparkjs, and says "the two renderers". The PointSplat renderer is based on work that is not credited there.

Add:
- Rijsdijk et al., *Gaussian Point Splatting* (SIGGRAPH 2026): https://momentsingraphics.de/Siggraph2026.html, reference impl https://github.com/JorisAR/gaussian-point-splatting
- Schütz, Kerbl, Wimmer, *Rendering Point Clouds with Compute Shaders and Vertex Order Optimization* (EGSR/CGF 2021): https://github.com/m-schuetz/compute_rasterizer. Source of the 64-bit depth+color atomic_min framebuffer (cited in PointSplatShaders.h).
- Maybe Schütz et al., *Software Rasterization of 2 Billion Points in Real Time* (HPG 2022), if relevant.

Also fix "the two renderers" wording and check the licenses of the reference code.

---

## 184: No way to cross-fade between two splat cloud groups

+++
status: closed
priority: medium
kind: feature
labels: area:multisplat-walkthrough, effort:m, area:rendering, area:multicloud
created: 2026-10-23T14:11:13Z
updated: 2026-12-16T18:43:22Z
closed: 2026-12-16T18:43:22Z
+++

The multi-cloud path draws every cloud into one pass, and each cloud blends over the earlier ones. There is no way to fade from one set of clouds to another without artifacts.

A per-cloud opacity fade in one pass does not work. When the two clouds cover the same geometry, both are partly transparent at the midpoint, so that geometry goes see-through and the background shows through.

Missing: a way to render two groups of clouds (outgoing and incoming) and show a blend of them controlled by a 0...1 parameter. At every value of the parameter, each group must look fully opaque, as it does when it is drawn alone.

The feature must work with the existing GPU sort and culling, and with MetalFX upscaling when that exists (#124).

- `2026-10-23T14:16:16Z`: Plan: this is built first in Radiance (Radiance#74), using the existing plumbing: per-cloud passes, a renderPassDescriptorModifier that sends each pass to an offscreen target, and a full-screen mix pass. Once it is proven and generic enough, it may move into this library.
- `2026-12-16T18:43:22Z`: Not valid: cross-fade by rendering each group to a texture and blending the textures.

---

## 185: No way to show a second splat cloud group through a screen-space region

+++
status: closed
priority: low
kind: feature
labels: area:multisplat-walkthrough, effort:m, area:rendering, area:multicloud
depends: 184
created: 2026-10-23T14:11:13Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

Some apps need a 'portal' effect. Inside some region of the screen, the user sees a different splat scene from the one around it, and both scenes are viewed with the same camera. The region can be a shape that moves or animates.

Missing: a way to render two groups of clouds and choose, per pixel, which group shows, from a mask or a region shape. Each group must look fully opaque in its part of the screen, with no bleed from the other group.

This is related to #184. A cross-fade uses one global blend value; this needs a blend value for each pixel.

- `2026-10-23T14:16:16Z`: Plan: this is built first in Radiance (Radiance#75), using the same offscreen A/B targets as #184 with a per-pixel mask. Once it is proven, it may move into this library.
- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 186: SOG loading un-premultiplies texture pixels on the CPU

+++
status: closed
priority: medium
kind: enhancement
labels: performance, io
created: 2026-10-23T17:23:00Z
updated: 2026-10-23T17:29:39Z
closed: 2026-10-23T17:29:39Z
+++

SOGReaderGPU decodes each SOG WebP image with ImageIO by drawing it into a premultiplied RGBA8 CGContext. SOGImageDecode.decodeViaImageIO then un-premultiplies every pixel in a scalar Swift loop with Float math. Only after that are the pixels uploaded as .rgba8Uint textures for the GPU decode kernel.

A typical room-sized SOG has 7 images of about 564x560, so this is about 2.2 million pixels per file, all on the CPU.

Measured in Radiance, 13 SOGs (190k-410k splats each) loading in parallel:
- Debug build: 5.7-7.6 s per file
- Release build: about 0.1 s per file

A standalone ImageIO decode of all 7 images in one of these SOGs takes about 90 ms. So the WebP decode is not the main cost. I think this loop is the main Debug cost, but I have not profiled it.

Also: when the image is drawn premultiplied and then un-premultiplied, the color channels lose precision wherever alpha is low. SOG stores data in alpha, so this can change the decoded values.

## Proposed fix (per schwa)
Move the un-premultiply onto the GPU, as part of the existing decode kernel or as a step before it.

---

## 187: Debug renderer looks up SH by splat index instead of shIndex

+++
status: closed
priority: medium
kind: bug
created: 2026-10-23T18:29:47Z
updated: 2026-10-23T18:31:30Z
closed: 2026-10-23T18:31:30Z
+++

SparkSplatDebugRenderShader.metal calls evaluateSH with splatIndex. The other renderers use splat.shIndex. For SOG files with higher-order SH, shCoefficients is a shared palette, not one row per splat. So the debug renderer reads the wrong palette entries, or reads past the end of the buffer. Fix: pass splat.shIndex.

---

## 188: GPUSortedSplatRenderPipeline and SplatView render only one cloud

+++
status: closed
priority: medium
kind: enhancement
labels: effort:m, area:rendering, area:multicloud
created: 2026-10-23T21:42:11Z
updated: 2026-12-16T18:52:23Z
closed: 2026-12-16T18:52:23Z
+++

The GPU sort can merge several clouds into one order (#172), and SparkSplatRenderPipeline accepts several clouds, but GPUSortedSplatRenderPipeline and SplatView take a single GPUSplatCloud. So there is no high-level way to render several clouds (each with its own SH palette, #163) together with GPU sorting. OffscreenSplatRenderer is also single-cloud.

Expected: a GPU-sorted render path and view that take several clouds and depth-sort them together.

---

## 189: PointSplat has two diverging front ends (live pipeline vs offscreen compute pass)

+++
status: closed
priority: low
kind: task
labels: effort:m, area:pointsplat, refactor
created: 2026-10-23T21:42:11Z
updated: 2026-12-16T19:14:23Z
closed: 2026-12-16T19:14:23Z
+++

PointSplatRenderPipeline (live, SplatView) and PointSplatComputePass (offscreen: CLI, bench, OffscreenSplatRenderer, tests) both wrap PointSplatResources.frameElements, but set it up separately. Features land in one front end and not the other.

Known divergences:
- PointSplatComputePass always sets shDegree 0, so SH clouds render with base color only offscreen. The live pipeline evaluates SH.
- Only PointSplatComputePass accepts PackedSplatCloud. GPSPackedSplat has no shIndex, so packed splats cannot reference an SH palette row.

Found while closing #163.

---

## 190: Support SOG format v3

+++
status: closed
priority: medium
kind: feature
labels: effort:l, area:sog
created: 2026-11-11T00:12:47Z
updated: 2026-11-11T02:42:40Z
closed: 2026-11-11T02:42:40Z
+++

SOG reader only handles v2. PlayCanvas proposed SOG v3 (https://github.com/playcanvas/splat-transform/issues/362), which v2 readers must reject. v3 changes:

- Rotation: 24-bit exponential map in alpha channels of means_l, means_u, scales; quats.webp removed
- Opacity: (sh0.a/204)², up to 1.5625; meta.opacity.max when >1
- SH bands: 1–4 (v2: 1–3)
- SH palette: up to 2^24 entries (shN_labels.b holds bits 16–23)
- Optional blind_<i>.webp per-gaussian data
- Optional top-level extras and comments in meta (and Streamed SOG lod-meta.json)

Expected: v3 .sog files load and render correctly. Actual: unsupported.

- `2026-11-11T02:42:40Z`: Implemented per the final spec (splat-transform #362/#370, released in 3.11). Reads v3 rotations (24-bit exponential map in the alpha channels), opacity ((a/204)²), 24-bit SH labels, and 4 SH bands. Limits: opacity above 1 is clamped to 1 (the spec allows this for renderers without the opaque-core profile). The 4th SH band is dropped, since the renderer evaluates up to degree 3. Blind data, extras, and comments are ignored. 24-bit labels have no fixture: a palette above 65536 needs a scene with more than 65536 splats. Checked against gsplat by rendering splat-transform v2/v3 pairs of the same scenes: sh-sphere 48.01/48.08 dB, cluster-fly 37.87/37.85 dB, lion 35.62/35.64 dB.

---

## 191: sRGB to linear conversion uses pow 2.2, not the sRGB curve

+++
status: closed
priority: low
kind: bug
labels: area:shaders, effort:xs
created: 2026-11-11T00:26:57Z
updated: 2026-11-11T02:43:54Z
closed: 2026-11-11T02:43:54Z
+++

With `convertSRGBToLinear`, the shaders convert splat colors with `pow(rgba.rgb, float3(2.2))`. This is an approximation of the sRGB transfer curve. The exact curve is `c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)`. The difference is largest in dark tones.

Places:
- `Sources/MetalSprocketsGaussianSplatShaders/Metal/SparkSplatRenderShader.metal:202`
- `Sources/MetalSprocketsGaussianSplatShaders/Metal/StochasticSplatRenderShader.metal:168`
- `Sources/MetalSprocketsGaussianSplatShaders/Metal/TileSplatBinning.metal:108`
- `Sources/MetalSprocketsGaussianSplatsDebugShaders/Metal/SparkSplatDebugRenderShader.metal:262`

The colors are base color plus SH, computed in float in the vertex shader, so a hardware sRGB texture decode cannot do this conversion.

Found by splat-render (`~/Projects/Scratch/splat-render`, issue #5).

---

## 192: Anti-aliasing opacity scale cannot be turned off separately from dilation

+++
status: closed
priority: medium
kind: bug
labels: area:shaders, effort:s
created: 2026-11-11T00:26:58Z
updated: 2026-11-11T00:45:43Z
closed: 2026-11-11T00:45:43Z
+++

`SparkSplatRenderShader.metal` (around line 154) adds `BLUR_AMOUNT` to the 2D covariance and then always multiplies the opacity by `sqrt(detOrig / det)` (the Mip-Splatting anti-aliasing scale). No setting turns the opacity scale off while keeping the dilation.

The INRIA rasterizer and gsplat in its default mode dilate without the opacity scale. Scenes trained that way render darker in fine detail when the scale is applied. Only scenes trained in the anti-aliased mode expect it.

Expected: the dilation and the opacity scale can be set separately (for example a tuning flag).

Found by splat-render (`~/Projects/Scratch/splat-render`, issue #4). Its metalsprockets backend scores about 10 dB lower PSNR against gsplat than the other backends (issue #9). This may be one of the causes, but that is not checked.

- `2026-11-11T00:35:07Z`: gaussiansplats-ios removed the opacity scale outright in `rypoqvxv` (dilation only, as in gsplat "classic" mode). Here the scale is also in `SparkSplatDebugRenderShader.metal`, `StochasticSplatRenderShader.metal` and `TileSplatBinning.metal`. The default blur value depends on this, see #196.

---

## 193: Spark renderer SH colors are mirrored

+++
status: closed
priority: high
kind: bug
labels: area:shaders, effort:s
created: 2026-11-11T00:31:57Z
updated: 2026-11-11T00:44:01Z
closed: 2026-11-11T00:44:01Z
+++

On a sphere with strong SH (`Samples/sh-sphere/sh-sphere.ply`, band 1 red, band 2 green, band 3 blue), the view-dependent colors are mirrored: the magenta and green halves are swapped. With SH degree 0 the sphere is gray, as expected.

PSNR against gsplat at 128×96, camera at (0, 0, 3.5) looking at the origin, up +Y:

| Renderer | PSNR |
|---|---|
| MetalSprocketsGaussianSplats | 15.27 dB |
| GaussianSplatMetal (gaussiansplats-ios) | 37.55 dB |
| WebGPU port | 48.03 dB |

The result is the same from `.ply` and from `.sog` (15.27 dB both), so the loaders are not the cause.

Found by splat-render (`~/Projects/Scratch/splat-render`), which renders the same scenes with several renderers and compares them with gsplat by PSNR. The samples are in `~/Projects/Scratch/splat-render/Samples`. Its metalsprockets backend pins commit `7829a8d` and uses `SplatLoader.read`, `GPUSplatSortComputePass`, and `SparkSplatRenderPipeline`.

Repro: `cd ~/Projects/Scratch/splat-render/tests && uv run pytest test_reference.py --reference --backend metalsprockets -k sh-sphere`

- `2026-11-11T00:35:06Z`: gaussiansplats-ios fixed this in `nxqqxxsv` (its #34): degree-1 y and x terms negated, signed `SH_C2`/`SH_C3` arrays as in INRIA, the INRIA polynomial forms, and C3 term 5 uses 1.4453 instead of 2.8906. Our `SparkSplatSupport.h` still has the old basis.
- `2026-11-11T02:47:30Z`: Lead, not checked: the Rust/WGSL port of this renderer (splat-render-wgpu) scored exactly the same 15.27 dB on this scene. Its cause was SH constants with the signs dropped (all positive). Fixing the signs gives 37+ dB. The constants in `SparkSplatSupport.h` here have the correct signs, so the cause here is probably somewhere else with the same effect, for example a flipped view direction.

---

## 194: .splat loader makes rotated splats too large

+++
status: closed
priority: medium
kind: bug
labels: area:io, effort:s
created: 2026-11-11T00:31:57Z
updated: 2026-11-11T02:15:50Z
closed: 2026-11-11T02:15:50Z
+++

`Samples/test-splats/plane.splat` is a 21×21 grid of splats with rotation (-0.5, -0.5, -0.5, -0.5) and scale 0.1. Loaded from `.splat`, every splat is drawn much larger, so the grid becomes a solid square. `six-splats.splat` (identity rotation) is correct.

PSNR against gsplat at 128×96:

| Input | MetalSprocketsGaussianSplats | GaussianSplatMetal |
|---|---|---|
| `plane.splat` | 21.63 dB | 51.97 dB |
| the same scene as `.ply` | 29.73 dB | 51.81 dB |
| the same scene as `.sog` | 29.74 dB | 51.79 dB |

So the `.splat` path loses about 8 dB more than `.ply` and `.sog`. The remaining gap from `.ply` and `.sog` is not explained.

Found by splat-render (`~/Projects/Scratch/splat-render`), which renders the same scenes with several renderers and compares them with gsplat by PSNR. The samples are in `~/Projects/Scratch/splat-render/Samples`. Its metalsprockets backend pins commit `7829a8d` and uses `SplatLoader.read`, `GPUSplatSortComputePass`, and `SparkSplatRenderPipeline`.

Repro: `cd ~/Projects/Scratch/splat-render/tests && uv run pytest test_reference.py --reference --backend metalsprockets -k plane`

- `2026-11-11T02:15:50Z`: Cause: the .splat rotation bytes in plane.splat are 0, which decode to (-1, -1, -1, -1) (length 2), not (-0.5, ...). The reader did not normalize, so the shader scaled each splat by |q|² = 4. splat-render plane.splat: 21.63 → 60.44 dB.

---

## 195: Real captures render darker than gsplat

+++
status: closed
priority: high
kind: bug
labels: area:shaders, effort:m
created: 2026-11-11T00:31:57Z
updated: 2026-11-11T00:49:35Z
closed: 2026-11-11T00:49:35Z
+++

Real captures render darker than gsplat and the other renderers.

PSNR against gsplat at 128×96:

| Scene | MetalSprocketsGaussianSplats | GaussianSplatMetal | Spark (sparkjs) |
|---|---|---|---|
| `cluster-fly.ply` (25,627 splats, SH 3) | 27.99 dB | 38.20 dB | 38.65 dB |
| `cluster-fly.sog` | 28.11 dB | 38.34 dB | 38.94 dB |
| `lion.spz` (195,099 splats, SH 2) | 20.43 dB | 35.67 dB | 37.21 dB |

On 100 poses of a larger demo scene at 640×480, the mean is 27.59 dB, against 36–39 dB for the other renderers.

The cause is not known. A possible cause is the anti-aliasing opacity scale (#192), which gsplat does not apply. The SH problem (#193) can also contribute on scenes with SH.

Found by splat-render (`~/Projects/Scratch/splat-render`), which renders the same scenes with several renderers and compares them with gsplat by PSNR. The samples are in `~/Projects/Scratch/splat-render/Samples`. Its metalsprockets backend pins commit `7829a8d` and uses `SplatLoader.read`, `GPUSplatSortComputePass`, and `SparkSplatRenderPipeline`.

Repro: `cd ~/Projects/Scratch/splat-render/tests && uv run pytest test_reference.py --reference --backend metalsprockets -k "cluster-fly or lion"`

- `2026-11-11T00:36:06Z`: Related: #192 (opacity scale), #193 (SH mirrored), #196 (default blur/footprint). Re-measure after those land.
- `2026-11-11T00:49:35Z`: Fixed by #193, #192 and #196. splat-render re-measured against gsplat at 128×96 with the metalsprockets backend pointed at this repo: cluster-fly.ply 27.99 → 38.03 dB, cluster-fly.sog 28.11 → 38.39 dB, lion.spz 20.43 → 35.62 dB (gaussiansplats-ios: 38.20 / 38.34 / 35.67). sh-sphere 15.27 → 47.98 dB, rainbow-ring → 40.9 dB. No regression test here: the check needs the external gsplat reference renders; SparkShadingTests cover the underlying causes.

---

## 196: Default AA dilation and footprint cutoff differ from gsplat

+++
status: closed
priority: medium
kind: bug
labels: area:shaders, effort:xs
depends: 192
created: 2026-11-11T00:35:02Z
updated: 2026-11-11T00:47:21Z
closed: 2026-11-11T00:47:21Z
+++

The default `SplatRenderTuning` (`Sources/MetalSprocketsGaussianSplats/Spark/SplatRenderTuning.swift`) differs from INRIA 3DGS / gsplat:

| Setting | Here | gsplat |
|---|---|---|
| `blurAmount` (2D covariance dilation, px²) | 0.05 | 0.3 (`eps2d`) |
| `maxStdDev` (footprint cutoff) | 2.5σ | 3σ |

Scenes trained with gsplat expect the gsplat values. The smaller dilation makes thin splats too sharp and too thin. The smaller cutoff clips the tails of every splat.

An earlier issue lowered `blurAmount` from 0.3 to 0.05 because 0.3 looked too blurry. That result was measured with the anti-aliasing opacity scale on (#192). With the opacity scale off, as gsplat does it, 0.3 is the reference value.

gaussiansplats-ios made the same changes in `rvnrxwko` (blur 0.05 → 0.3) and `lszttvop` (maxStdDev 2.5 → 3.0, its issue #39).

May contribute to #195.

---

## 197: metalsprockets-gaussian-splat CLI flags differ from the splat-render spec

+++
status: closed
priority: medium
kind: enhancement
labels: area:cli, effort:m
created: 2026-11-11T02:16:45Z
updated: 2026-11-11T02:35:31Z
closed: 2026-11-11T02:35:31Z
+++

The `metalsprockets-gaussian-splat` command line does not match the splat-render spec (`~/Projects/Scratch/splat-render/docs/help.txt` and `docs/spec.md`). The splat-render metalsprockets backend (`splat-render-metalsprockets`) has its own wrapper because of this.

Differences:

| splat-render | metalsprockets-gaussian-splat |
|---|---|
| scene is a positional argument | `--splat <path>` |
| `-o, --output`; omit to write no file | `--output`; default `output.png` unless `--statistics` |
| `-w, --width` | `--width` (no short form) |
| `--camera-position, --eye` | `--camera-position` |
| `--camera-look-at, --look-at` | `--camera-lookat` |
| `--camera-up, --up` | `--camera-up` |
| `--camera-matrix` combined with another camera flag is a usage error | `--camera-matrix` overrides the other camera flags |
| `-f, --projection-fov, --fov` (default 60) | `--projection-fov` (no default shown) |
| `--projection-near, --near` | `--near` |
| `--projection-far, --far` | `--far` |
| `--spherical-harmonics-degree, --sh-degree <0-3>` | missing |
| `--dilation/--no-dilation` (default on) | missing |
| `--color-space <srgb\|linear>` | `--srgb-to-linear` flag |
| `--upscale-factor <factor>` | `--metalfx <factor>` |
| `--statistics, --stats [text\|json]`; bare means text | `--statistics, --stats <text\|json>` |
| `--warmup-frames, --warmup` | `--warmup` |
| `--measured-frames, --frames` | `--frames` |

Other spec points not checked against this CLI: exit codes (64 usage, 65 unreadable scene), validating arguments before loading the scene, and the `--config` JSON schema (`docs/config.schema.json`, camelCase long flag names, unknown key is a usage error).

Flags that exist only here (`--renderer`, `--supersampling`, `--points-per-thread`, `--sort-precision`, `--capture`, `--reveal`, the `bench` subcommand) are allowed by the spec as backend-specific extras.

---

## 198: CLI --statistics json output does not match the splat-render statistics schema

+++
status: closed
priority: low
kind: enhancement
labels: area:cli, effort:s
created: 2026-11-11T02:35:21Z
updated: 2026-11-11T04:29:21Z
closed: 2026-11-11T04:29:21Z
+++

With `--statistics json`, `metalsprockets-gaussian-splat` writes its own report (`splats`, `shDegree`, `wall`, `sortGpu`, `renderGpu`, `vertex`, `fragment`, `culledSplats`, ...). The splat-render spec requires the schema in `~/Projects/Scratch/splat-render/docs/statistics.schema.json`: `backend`, `scene`, `splatCount`, `width`, `height`, `warmupFrames`, `measuredFrames`, `wallMilliseconds` and optional `gpuMilliseconds` and `passes`, each timing as `{median, min, max}`, with `additionalProperties: false`.

splat-render tests that fail against this CLI: `test_statistics.py::test_json_matches_schema`, `test_json_values`, `test_one_frame_has_one_value`.

Left over from #197.

---

## 199: SOG model: antialiased is ignored

+++
status: blocked
priority: medium
kind: bug
labels: area:sog, area:shaders, effort:s
created: 2026-11-11T02:42:40Z
updated: 2026-12-16T18:46:56Z
+++

SOG meta.json can have `"model": "antialiased"` (v2 and v3). The sample `cluster-fly.sog` has it. Scenes trained in that mode expect the anti-aliasing opacity scale `sqrt(det Σ / det(Σ + filter))`, with a 0.1 px² filter instead of the 0.3 px² dilation (see the SOG v3 proposal, playcanvas/splat-transform#362, "Rendering opacity above 1").

The reader does not read `model`, and the Spark renderer uses the default tuning (0.3 px² dilation, no opacity scale, #196) for every scene. `SplatRenderTuning.antialiasOpacityScale` (#192) exists, but nothing sets it from the file.

- `2026-11-11T04:26:52Z`: Tried: read meta.json "model" into SplatBufferResult.renderModel, added SplatRenderTuning(model:) (antialiased = 0.1 px² filter + opacity scale, per the SOG v3 spec text), and used it in the CLI. Result: cluster-fly.sog (tagged antialiased) dropped from 38.4 to 28.1 dB against the splat-render gsplat reference, while cluster-fly.ply (same capture, no tag) stays at 38.0 dB. The gsplat reference renders classic mode, so this only shows disagreement with it, not that the change is wrong. Punting: I cannot tell whether cluster-fly was really trained antialiased, or whether the filter should be 0.1 px² (SOG spec) or 0.3 px² with compensation (gsplat antialiased). Unblocker: a scene with known antialiased training and ground-truth images, or a gsplat reference rendered with rasterize_mode="antialiased" to compare against.
- `2026-12-16T18:46:56Z`: Blocked: needs a scene with known antialiased training and ground truth, or a gsplat reference rendered with rasterize_mode="antialiased".

---

## 200: Stochastic, tile and debug renderers convert sRGB to linear with pow 2.2

+++
status: closed
priority: low
kind: bug
labels: area:shaders, effort:xs
created: 2026-11-11T02:43:54Z
updated: 2026-11-11T04:28:19Z
closed: 2026-11-11T04:28:19Z
+++

With convertSRGBToLinear, these shaders still convert splat colors with `pow(rgba.rgb, float3(2.2))` instead of the exact sRGB curve. The difference is largest in dark tones.

- `Sources/MetalSprocketsGaussianSplatShaders/Metal/StochasticSplatRenderShader.metal`
- `Sources/MetalSprocketsGaussianSplatShaders/Metal/TileSplatBinning.metal`
- `Sources/MetalSprocketsGaussianSplatsDebugShaders/Metal/SparkSplatDebugRenderShader.metal`

The Spark renderer was fixed in #191.

---

## 201: Depends on GeometryLite3D 0.2.x / SwiftMesh 0.0.x; the rest of the stack has moved to 0.3 / 0.1

+++
status: closed
priority: high
kind: task
labels: dependencies
created: 2026-11-11T21:15:47Z
updated: 2026-11-11T21:19:54Z
closed: 2026-11-11T21:19:54Z
+++

This package still requires:

- GeometryLite3D `.upToNextMinor(from: "0.2.6")`

MetalSprocketsPBR 0.1.1, MetalSprocketsGLTF 0.0.4 and SwiftMesh 0.1.0 now require GeometryLite3D `.upToNextMinor(from: "0.3.0")` (and SwiftMesh `0.1.0`). SwiftPM cannot resolve both ranges in one graph, so apps that use this package together with PBR or GLTF (SceneSprockets, MetalSprocketsExamples) can only build by overriding GeometryLite3D and SwiftMesh with `branch: "main"` in their root package.

GeometryLite3D 0.3.0 has source-breaking changes that code here may hit:

- `Transform3D.rotation` is `Rotation3D` (`.euler` or `.quaternion`), not `simd_quatf`. Read with `.quaternion`, write with `Rotation3D(q)`.
- `Transform3D` stores `.matrix` or `.components`; matrix initializers are `init(storing:)` and `init?(decomposing:tolerance:)`.
- `Transform3D` and `Rotation3D` are `Hashable`; `==` compares the represented transform.

Expected: this package requires GeometryLite3D 0.3.x (and SwiftMesh 0.1.x where used), builds and passes its tests, and is tagged so dependents can resolve without branch overrides.

Reported from SceneSprockets #378.

---

## 202: Spark GPU sort only supports view-plane depth (no radial distance option)

+++
status: closed
priority: medium
kind: feature
labels: area:sorting, effort:s
created: 2026-12-14T19:49:26Z
updated: 2026-12-14T21:15:03Z
closed: 2026-12-14T21:15:03Z
+++

SplatGPUSort.metal (cull+distance phase) sorts by view-space z, i.e. distance to the camera plane, not Euclidean distance to the camera position. Plane-depth ordering changes as the camera rotates without translating, which can produce popping/floaters, notably when looking down or with wide FOV. There is no way to choose the sort metric.

Wanted: a selectable sort metric (view-plane depth vs radial distance to camera) for the Spark/GPU-sorted pipelines, exposed via renderer config and the CLI. Also: `IndexedDistance.distanceToCamera` is misnamed for the current plane-depth value.

---

## 203: Tile-based renderer only supports view-plane depth sort (no radial distance option)

+++
status: closed
priority: medium
kind: feature
labels: area:sorting, area:tile-based, effort:s
created: 2026-12-14T19:49:26Z
updated: 2026-12-14T21:15:03Z
closed: 2026-12-14T21:15:03Z
+++

TileSplatBinning.metal sets depth = viewCenter.z and TileSplatSort.metal sorts by it, i.e. distance to the camera plane rather than Euclidean distance to the camera. Same rotation-dependent ordering artifacts (floaters when looking down / wide FOV) as the Spark sort. No way to choose the metric.

Wanted: a selectable sort metric (view-plane depth vs radial distance) for the tile-based pipeline, consistent with the Spark renderer option and exposed via the CLI.

---

## 204: Stochastic renderer output is noisy; no MetalFX denoising

+++
status: closed
priority: low
kind: enhancement
labels: area:rendering, area:metal4, effort:m, area:stochastic
created: 2026-12-16T18:11:17Z
updated: 2026-12-16T19:46:58Z
closed: 2026-12-16T19:46:58Z
+++

The stochastic splat renderer (Sources/MetalSprocketsGaussianSplats/Stochastic/) produces noisy frames at low sample counts.

Metal 4 / MetalFX (WWDC25) adds an ML-based temporal denoised upscaler, `MTLFXTemporalDenoisedScaler`. It takes noisy color plus depth, motion vectors, normals, albedo, and roughness, and outputs a denoised, upscaled frame. The stochastic renderer does not use it.

Open questions:
- Which of the required auxiliary inputs (normals, albedo, roughness, motion vectors) the stochastic renderer can produce for splats.
- Platform/GPU availability of the denoised scaler.

- `2026-12-16T19:46:58Z`: Not a good fit. MTLFXTemporalDenoisedScaler needs noise-free auxiliary inputs (world-space normals, diffuse albedo, roughness, specular albedo) besides color/depth/motion (WWDC25 211). The stochastic renderer's noise is coverage noise from stochastic transparency, so depth, normals, and albedo are as noisy as color; splats also have no true normals. Roughness/specular would be invented constants. The denoiser targets ray-traced lighting noise with clean G-buffers. Unavailable on visionOS. The plain MetalFX temporal upscaler (color, depth, motion) may suit this noise better; untested.

---

## 205: SH degree 4 splats are loaded as degree 3 with corrupted coefficients

+++
status: closed
priority: medium
kind: bug
labels: effort:s, area:io
created: 2026-12-16T18:13:20Z
updated: 2026-12-16T18:22:54Z
closed: 2026-12-16T18:22:54Z
+++

Files with 4 SH bands (24 f_rest coefficients per channel) are reported and rendered as SH degree 3.

## Repro
1. `splat-transform LittlestTokyo-SH4-BDHTiVVs.sog out.ply` (Gaussian-Splat-Lite SOG v3, `shN.bands: 4`, centroids 1536 wide = 64 x 24).
2. Open `out.ply` in Radiance or the CLI.

## Expected
SH degree 4 is used, or at least degree 0-3 coefficients are read correctly.

## Actual
- Inspector shows `SH Degree 3`.
- The PLY has 72 `f_rest_*` (channel-major, 24 per channel). With `shCoefficientCount = 15`, `PLYDecodeShader.decode` reads G and B from `18 + 15*channel + coefficient`, which points into the red block. G/B view-dependent color is wrong.
- SOG v3 with `shN.bands: 4` is presumably affected the same way (not verified).

## Notes
- `evaluateSH` and the coefficient buffer layout only support degree <= 3.

---

## 206: SOG v3 opacity above 1 (wide-kernel splats) is clamped to a plain Gaussian

+++
status: closed
priority: low
kind: enhancement
labels: effort:l, area:sog, area:rendering
created: 2026-12-16T18:15:05Z
updated: 2026-12-16T18:38:17Z
closed: 2026-12-16T18:38:17Z
+++

Gaussian-Splat-Lite SOG v3 stores opacity as mass = (alpha/204)^2, range 0..1.5625. Mass <= 1 is ordinary opacity. Mass > 1 (alpha bytes 205-255) selects a wide kernel: Lite renders `1 - (1 - g)^power`, with `power` solved so the kernel mass matches. The result is an opaque flat core with a sharper edge.

MSGS clamps mass to 1 (`SOGDecodeShader.metal`, v3 alpha path) and renders a normal Gaussian. Splats that use the wide kernel look softer and thinner than in Lite.

## Caveats
- No known test file uses it. `LittlestTokyo-SH4-BDHTiVVs.sog` has no alpha bytes above 204, so this is not the cause of its fuzzy rendering (that is the v3 rotation layout).
- Unknown how common such files are. Lite's encoder emits them when the source mass is > 1 (`mass_to_opacity` in `rust/gaussian-splat-lib/src/opacity.rs`). Standard PLY sigmoid opacity can never exceed 1.
- Unverified whether other renderers (e.g. Spark 2) have a matching extension; this may be Lite-specific.
- Support touches every renderer, not only the decoder: `SparkSplat.color` stores alpha as a uchar (no room for > 1), and each renderer needs the per-splat kernel power plus Lite's support-radius and edge-fade handling (`src/rendering/webgl/shaders/splatVertex.glsl`, `splatFragment.glsl` in github.com/WilliamLiu-1997/Gaussian-Splat-Lite).
- The current clamp is documented in a code comment as intentional, so this is a missing feature, not a regression.

- `2026-12-16T18:38:17Z`: Pruned in backlog review.

---

## 207: SOG v3 rotations decoded from the wrong textures (pre-release layout)

+++
status: closed
priority: high
kind: bug
labels: effort:s, area:sog
created: 2026-12-16T18:16:32Z
updated: 2026-12-16T18:21:17Z
closed: 2026-12-16T18:21:17Z
+++

MSGS reads SOG v3 rotations from the alpha channels of `means_l`, `means_u` and `scales` (`SOGReaderGPU.swift:78`, `SOGDecodeShader.metal` v3 branch). That was the layout in the original v3 proposal (playcanvas/splat-transform#362). Before release it changed: splat-transform PR #379 (merged 2026-11-12) moved the same 24-bit exp-map rotation into the RGB of `quats.webp`, with alpha fixed at 255. Current writers use the new layout: splat-transform 3.13.x and Gaussian-Splat-Lite >= 1.9.0 (CHANGELOG lists it as breaking).

With a current v3 file all three alpha bytes are 255, so every splat decodes to the same rotation. Scenes render with uniform streaks in one direction instead of oriented splats.

## Repro
1. Open `LittlestTokyo-SH4-BDHTiVVs.sog` (Gaussian-Splat-Lite v1.11.1, `version: 3`, contains `quats.webp`) in Radiance or the CLI.
2. Compare with https://gaussian-splat-lite-preview.vercel.app/examples/#basic-viewer.

## Expected
Sharp render that matches the reference viewer.

## Actual
Fuzzy, streaked render. All splats share one orientation.

## Notes
- Both layouts declare `version: 3`, so files written with the old draft layout cannot be told apart by version.
- Reference implementation: splat-transform `src/lib/readers/read-sog.ts` and `src/lib/utils/quat-expmap.ts`. The proposal issue #362 still describes the old layout and is out of date.
- Homebrew `splat-transform` 3.11 also uses the old layout, so converting with it to PLY reproduces the same streaks. It is not a useful reference.

---
