# Changelog

## Unreleased

### API additions

* `Viewfinder.of(context)` / `Viewfinder.maybeOf(context)` — the gallery's state (`ViewfinderGalleryData`: its controller and chrome controller, page count, current page, `loop`, `reverse`, pager axis, bar edge) for any widget the gallery builds: a page, `chromeOverlays`, the bar. Page content reading it builds during a Hero flight too.
* `Viewfinder.thumbnailBar` takes a `ViewfinderBar`: a widget of your own in the thumbnail strip's slot. The bar decides its own thickness; the indicator and `chromeOverlays` stay clear of it, and it fades with the chrome.
* `ViewfinderThumbnailStrip` — the built-in strip as a public widget, for composing it inside a `ViewfinderBar` or placing it in `chromeOverlays`.
* `ViewfinderThumbnails.selectOnScroll` — scrub through the gallery with the strip: it snaps a tile to its centre and the centred tile becomes the current page while the user drags, flings, or wheel-scrolls it.
* `ViewfinderItem.pageFrameBuilder` wraps a page's viewer in widgets that slide with the page but do not zoom or pan with the photo — a content-warning barrier, a caption, a badge. Adding, removing or reshaping the frame keeps the viewer's zoom and loaded image. Forwarded by `Viewfinder.images` (with the page index) and `Viewfinder.single`.
* `Viewfinder.pageOf(context)` / `Viewfinder.maybePageOf(context)` — the state of the page around a frame or a `.child` page's content (`ViewfinderPageData`: its index, whether it is the current page, its `ViewfinderImageController`), so a frame can reset its own page's zoom.
* `ViewfinderThumbnailTile` and `ViewfinderThumbnailImage` — the default thumbnail tile's frame (opacity, selection border, clip) and image, as public widgets, so a `ViewfinderThumbnails.custom` builder can keep the default look around other content.
* `ViewfinderDismiss.confirmDismiss` decides whether a dismissal goes through, as `Dismissible.confirmDismiss` does: `onDismiss` runs when it completes with `true`; on `false` or `null` a dragged gallery springs back. It decides drag, Escape and `dismissOnOverscroll` dismissals alike.

### Behaviour changes

* A drag dismissal whose `onDismiss` keeps the gallery on screen now leaves it dragged out, as `Dismissible` leaves its child until `onDismissed` removes it. The gallery used to guess after the frame whether the callback had navigated and spring back if not. To keep the gallery — a confirmation dialog, a route that cannot pop — use `confirmDismiss`.
* `ViewfinderImageController` scale and rotation commands issued before the viewer's first layout apply at that layout, without animation, as `PageController.jumpToPage` does before the first layout. They used to run, animated, one frame later.
* The commands of a disposed `ViewfinderImageController` or `ViewfinderChromeController` now fail a debug assertion, as a disposed `ChangeNotifier` does, instead of doing nothing.
* `ViewfinderImage.onScaleChanged` for the re-centring at a new viewport size (the first layout, a rotation) fires after the frame instead of during layout.

### Bug fixes

* Under `reverse: true` or an RTL `Directionality`, the thumbnail strip centred the selected tile off by the tile spacing, and with asymmetric `padding` under RTL it used the wrong side's inset. The spacing now trails each tile in scroll order and the leading inset follows the scroll direction; the default LTR layout is unchanged.
* Turning `thumbnails` (or the page indicator / `chromeOverlays`) on or off at runtime no longer recreates the pager, which jumped back to the first page while `ViewfinderController.currentIndex` kept the old one. Turning `thumbnails` on or off no longer recreates the `chromeOverlays` either, which lost their state.
* `ViewfinderController.jumpTo` / `animateTo` called while the gallery leaves the tree (from a descendant's `dispose`, say) no longer throw; they do nothing.
* With `ViewfinderThumbnails(safeArea: false)`, `chromeOverlays` no longer keep the bar edge's safe-area inset in their `MediaQuery`: the inset is reduced by the bar's thickness, so an overlay's own `SafeArea` clears only the part of the inset the bar leaves uncovered.
* The default thumbnail tile decoded every photo into a square (`ResizeImage` with both sides set), squashing non-square photos before the cover fit cropped them. It now decodes at the smallest size that covers the tile with the photo's own aspect ratio.
* An item whose `image` is a `ResizeImage` no longer trips a debug assertion in the default thumbnail tile (a `ResizeImage` cannot wrap another); the tile decodes the photo inside it at the tile's size.

### Other

* Requires Flutter 3.50 and Dart 3.14 or later.
* The test suite no longer imports `package:flutter/material.dart`; it runs on widgets-layer stand-ins for `MaterialApp`, `Scaffold` and `MaterialPageRoute`.
* Stricter lint rules (`strict-inference`, `no_raw_types`, `always_use_package_imports`, `directives_ordering`, `prefer_final_locals` and others); the library now uses `package:` imports throughout. No behaviour change.

## 1.1.0

### API additions

* `ViewfinderPageIndicatorDots.dotsBuilder` — renders the indicator row yourself, the escape hatch `ViewfinderPageIndicatorLabel.labelBuilder` already gave the label variant.

### Bug fixes

* `dismissOnOverscroll` no longer fires when a scrollable _inside_ a page runs out of content on the pager's axis — only the gallery's own pager can trigger it.
* Shrinking `itemCount` past the current page no longer notifies `ViewfinderController` listeners from inside `didUpdateWidget`, where a listener calling `setState` throws; the re-clamped index is written in place instead.
* An empty `doubleTapScales` ladder no longer registers a double-tap recognizer, so taps — including the gallery's tap-to-toggle chrome — answer on release instead of after the double-tap window.

## 1.0.2

* A zoomed page no longer flashes back to its initial scale while it slides away: the reset now waits until the pager settles, off screen.

## 1.0.1

* Trim the package description to pub.dev's 180-character limit.

## 1.0.0

First stable release; the public API is now covered by semantic versioning. Includes the unpublished 0.4.0 changes.

The library imports only `package:flutter/widgets.dart` — no Material dependency, ready for the Flutter 3.44 material/SDK split.

### Breaking changes

* `minScale` / `maxScale` / `doubleTapScales`, `ViewfinderImageController.scale` / `animateToScale`, and `onScaleChanged` are relative to the initial scale (`1.0` = initial). Raw-matrix APIs stay absolute. Out-of-range bounds are rejected at construction, including per-item overrides.
* `SwipeEdgeMode` is removed. `canSwipe` / `canSwipeToward` answer the swipe-handoff question in screen space, the frame a pager scrolls in.
* `ViewfinderImage.canPan` / `claimPan` are replaced by a single `panGate` returning `ViewfinderPanVerdict` (`release` / `compete` / `claim`). The `ZoomableCanPan` / `ZoomableClaimPan` typedefs are gone.
* An empty `doubleTapScales` also disables double-tap-drag zoom.

### Bug fixes

* Edge handoff is direction-aware: a zoomed photo flush against one edge pans toward its hidden side instead of swiping pages, and such pans are no longer stolen by the pager or dismiss recognizers. Drag-to-dismiss is disabled while zoomed.
* Content that overflows the viewport at its initial state (a `contain` / `cover` factor above 1, or rotation) owns pager-axis pans and can fling, instead of being unreachable behind page swipes; edge hand-off still applies.
* Drag-to-dismiss yields to pinches: a second finger landing before the drag is accepted hands both pointers to the zoom.
* Two moving fingers claim the gesture immediately, so the pager's drag can no longer steal a pinch off the first finger's drift.
* `reset()` / `animateToTransform` from a rotated state no longer dip in scale mid-animation.
* `contain(factor)` / `cover(factor)` center the photo instead of anchoring it to the top-left.
* The two-stage Android back / Esc no longer stays blocked after a zoom whose pan released the swipe lock.
* The thumbnail strip overlays the full-bleed viewer instead of reserving layout space — hiding the chrome reveals the whole photo; bottom/top indicators and chrome overlays are inset past the strip automatically.
* `reverse: true` and RTL layouts hand off to the correct neighbor page; the dots indicator and the thumbnail strip mirror their visual order to match.
* Lifting one finger of a two-finger gesture keeps edge handoff for the remaining finger.
* Programmatic transform writes stop an in-flight fling/snap-back; starting a gesture stops a double-tap animation.
* The transform re-clamps when the viewport resizes and when `minScale` / `maxScale` narrow at runtime.
* Swapping the current page's provider while zoomed no longer throws during build.
* Turning `loop` on at runtime keeps the current page.
* Provider-backed heroes fly a viewer-fit shuttle by default, so a pop flight no longer flickers against a differently-fitted source thumbnail.
* `gaplessPlayback` with a `thumbImage` no longer flashes the thumb on a provider swap.
* Page indicators keep clear of system intrusions (`ViewfinderPageIndicator.safeArea`, default `true`).
* The thumbnail strip scrolls the selected tile to center on first render, including the strip's leading padding.
* Disabling dismiss mid-drag springs back instead of leaving the page displaced; the dismiss threshold signal re-arms when `onDismiss` keeps the widget mounted, and a dismissal whose callback doesn't navigate away springs back instead of leaving the gallery dragged out.
* `ViewfinderController.currentIndex` is clamped after an out-of-range `initialIndex`; a swapped-in controller adopts the current page.
* `pageSpacing` pads along the pager axis on vertical pagers.
* Dismiss `threshold` / `onProgress` divide by the viewport height in `slideType: onlyImage`, matching the visuals.
* Browser pinch zoom (`PointerScaleEvent`) is handled; trackpad two-finger scroll follows the wheel-zoom setting, so `mouseWheelBehavior: paging` pages on trackpads too.
* `mouseWheelBehavior: paging` splits scrolling by axis: along the pager turns one page per scroll gesture (the momentum tail no longer stutters the transition or skips pages), across it zooms. The paging direction tracks `reverse` / RTL like the arrow keys.
* A tap followed by a horizontal drag swipes the page; double-tap-drag zoom claims only vertically dominant drags.

### API additions

* `loop: true` — wrap-around paging; `jumpTo` / `animateTo` travel the shortest direction.
* `ViewfinderHero.thumbnailFit` — the default shuttle interpolates between the thumbnail's fit and the viewer's over the flight, landing exactly on the thumbnail's crop.
* `Viewfinder.filterQuality` — sampling quality for every page.
* `onLongPress` / `onLongPressStart` / `onSecondaryTapUp` on `ViewfinderImage` and `ViewfinderItem`; forwarded by `Viewfinder.images` (index-aware) and `Viewfinder.single`. `Viewfinder.single` also forwards `rubberBandPan`.
* `Viewfinder.onScaleStateChanged` — coalesced initial ⇄ zoomed transitions of the current page.
* `ViewfinderImageController.canSwipeToward(AxisDirection)`; `ViewfinderImageController.contentFits` — whether the content currently fits the viewport.
* `ViewfinderImageController.rotation` / `jumpToRotation` / `animateToRotation` — programmatic rotation about a focal point, preserving scale and pan; the animation runs in angle space.
* `ViewfinderImageController.jumpToScale` — instant counterpart of `animateToScale`, for slider-style control.
* Screen-reader page announcements (`announcePageChanges`, `pageAnnouncementBuilder`); semantics on thumbnail tiles and the dots indicator (`semanticLabelBuilder`).
* Reduce-motion support: animations jump when `MediaQuery.disableAnimations` is set.
* `mouseWheelBehavior` (`.zoom` / `.paging`); `ViewfinderImage.enableMouseWheelZoom` and `doubleTapDragZoom` are public.
* `decodeSizeMultiplier` — decode pages and their precache at viewport × N physical pixels.
* `dismissOnOverscroll` — overscrolling past the first/last page dismisses.
* `ViewfinderDismiss.onThresholdCrossed` — edge-triggered threshold signal for haptics.
* `keepAlivePages`, `restorationId`, `immersiveSystemUi`.
* Per-item `doubleTapScales` override.
* `ViewfinderKeys` — stable `page(i)` / `thumbnail(i)` keys for widget tests.
* Up/Down arrow keys navigate vertical pagers.

## 0.3.2

### Bug fixes

* `mounted` guard on the thumbnail bar's post-frame scroll callback.

## 0.3.1

### API additions

* `ViewfinderThumbnails.errorBuilder` — custom placeholder for thumbnail tiles whose provider fails to decode (default tile only; `itemBuilder` owns its own error handling).

## 0.3.0

### Breaking changes

* `ViewfinderImageController.canSwipeHorizontally` / `canSwipeVertically` getters are replaced by `canSwipe(Axis axis)`. Migration: `c.canSwipeHorizontally` → `c.canSwipe(Axis.horizontal)`.

### API additions

* `SwipeEdgeMode` — frame-of-reference selector for `canSwipe` under rotation (removed again in 1.0.0).

## 0.2.1

### API additions

* `thumbCrossFadeCurve` on `ViewfinderImage` / `ViewfinderItem` (default `Curves.easeOut`).
* `Viewfinder.images` / `Viewfinder.single` forward `thumbCrossFadeDuration`, `thumbCrossFadeCurve`, and `gaplessPlayback`.

## 0.2.0

### Breaking changes

* Removed `ViewfinderInitialScale.value(scale)` — identical to `contain(scale)`; use that instead.
* `ViewfinderImage.child` / `ViewfinderItem.child` require a `contentKey` so the gallery can reset the in-page transform on a content swap. Any constant works for a single static child.

### Bug fixes

* `canSwipeHorizontally` / `canSwipeVertically` report the correct edge state under rotation.
* Built `ViewfinderItem`s are no longer cached by index; dynamic galleries (re-order, swap-in) rebuild lazily.
* The in-page transform resets when the content identity changes (provider `==` / `contentKey`), instead of leaking to the new content.

### API additions

* `Viewfinder.images` forwards `reverse`, `allowEdgeHandoff`, and `rubberBandPan`.

### Validation

* `pagerAxis: Axis.vertical` with a non-null `dismiss` is rejected (both consume vertical drags).
* Attaching one `ViewfinderImageController` to multiple viewers trips a debug assert.

## 0.1.0

* Initial release.
* `Viewfinder` gallery (`PageView`-backed, horizontal or vertical) and `ViewfinderImage` / `.child` single viewer.
* Pinch, pan, double-tap ladder, double-tap-drag continuous zoom, opt-in two-finger rotation; post-release fling on pan and scale; rubber-band elastic edges.
* `ViewfinderInitialScale.contain([factor])` / `.cover([factor])`.
* Edge pans yield to the parent scrollable; mouse/trackpad drags swipe pages on web/desktop (`swipeDragDevices`).
* `ViewfinderItem.thumbImage` low-res preview cross-fade.
* `ViewfinderThumbnails` (4 positions, `.custom()`); sealed `ViewfinderPageIndicator` with `Dots` / `Label` / `Adaptive` variants.
* `ViewfinderDismiss` drag-to-dismiss (`wholePage` / `onlyImage`, `onProgress`).
* `ViewfinderChromeController` — tap-to-toggle, auto-hide.
* Keyboard navigation, two-stage Escape / Android back, `PopScope`-based Hero coherence on pop.
* Mouse wheel + trackpad pinch zoom; `precacheAdjacent`; semantics labels; `reverse`; `allowEdgeHandoff`; `rubberBandPan`; `onScaleStart` / `onScaleEnd`; `gaplessPlayback`; `currentTransform` / `jumpToTransform` / `animateToTransform`.
