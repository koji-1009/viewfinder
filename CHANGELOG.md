# Changelog

## Unreleased

### Behaviour changes

* The default thumbnail tile shows an item's `thumbImage` when it has one, instead of loading the full `image` for the strip. A `thumbImage` smaller than the tile looks soft there; for the earlier look, build a `ViewfinderThumbnails.custom` tile from `ViewfinderThumbnailTile` and `ViewfinderThumbnailImage` with the full image.
* A double-tap, `animateToScale` and `jumpToScale` zoom from where the photo is: what is under the finger or the `focal` stays there, and a rotation is kept. They used to start over from the photo's unpanned, upright position. Without a `focal`, the centre of the view stays, not the centre of the photo.
* The default thumbnail tile of a `.child` item only shows the child: taps select the tile, and the child's focus and semantics stay out of the strip.
* Escape reaches the app when the gallery has no use for it (no `dismiss`, and the page is not zoomed), so it closes a dialog that holds the gallery.
* With `decodeSizeMultiplier`, a page at a `cover` scale decodes to cover the gallery × the multiplier, so it is as sharp as the multiplier promises. It used to decode to fit in it, and could look soft before any zoom. Such a page takes more memory when the photo and the gallery differ in shape, up to the photo's own size; so does a page whose initial scale has a factor above 1, which now counts too. Lower the multiplier to compensate.
* `decodeSizeMultiplier` counts from the gallery's own size, not from the window's: a gallery smaller than the window decodes smaller photos.
* A photo that failed to load as a neighbour is asked for again when the user turns to its page. Only items with a `hero` did so.

### Bug fixes

* `thumbImage` no longer stays visible around, or through, the loaded photo when the two differ in shape or the photo is transparent.
* The cross-fade from `thumbImage` also runs with a `loadingBuilder` that replaces its child.
* A Hero flight shows the `thumbImage` while the photo loads, and no longer reports the error of a photo that has an `errorBuilder`.
* A page whose item has a `hero` keeps its state when it becomes, or stops being, the current page, so `keepAlivePages` works for it.
* `ViewfinderController.animateTo` and a tap on a thumbnail precache around the page they turn to, not around every page they pass.
* A neighbour page that fails to precache is no longer reported to `FlutterError.onError` when its item has an `errorBuilder`.
* An item whose `image` is a `ResizeImage` no longer fails in debug builds with `decodeSizeMultiplier` set.
* With `decodeSizeMultiplier`, a photo stays on screen while it loads at another size (the device rotates, the `initialScale` changes), and when that load fails. The `loadingBuilder` or `errorBuilder` used to replace it.
* On the web, a Hero flight with `thumbnailFit` no longer breaks other widgets that show the same image through an HTML element.
* A `ViewfinderThumbnailStrip` in a const `ViewfinderBar` or overlay follows changed items when `itemBuilder` is the same function.
* The default thumbnail tile of a `.child` item no longer duplicates the tag of a `Hero` in the child.
* With `selectOnScroll`, touching the strip while it coasts after another page turn no longer leaves it on the wrong tile, nor stops it from turning pages.
* The chrome no longer hides while the user scrolls the thumbnail strip.
* Changing `enableKeyboardShortcuts`, `dismiss` or `chromeController` on an open gallery keeps its page, zoom and state. The initial page used to come back, with the controller still on the old one.
* After `itemCount` grew, a turn to one of the new pages no longer stops at, or reports, the old last page.
* A looping gallery under a `PageStorageKey` keeps its page when `itemCount` changes, and one with wheel paging still swipes when that happens during a wheel turn.
* The gallery follows the page its pager restores (`restorationId`, `PageStorageKey`): the controller, the indicator and the swipe lock used to stay on the initial page. `onPageChanged` fires for it.
* With a `PageStorageKey` on the gallery, the thumbnail strip no longer overwrites the saved page.
* `dismissOnOverscroll` works for a gallery of one page, `Viewfinder.single` included.
* A second dismissal while `confirmDismiss` still decides no longer asks again, nor calls `onDismiss` twice.
* A dragged gallery always springs back when `onDismiss` leaves it on screen, and when `confirmDismiss` fails. It could stay dragged out.
* A drag-to-dismiss limited to `.up` or `.down` no longer passes its start when one pointer event moves further back than the drag so far.
* `panEnabled: false` and `scaleEnabled: false` also stop the fling on release.
* `semanticLabel` applies to `.child` pages.
* The documentation of `interactionEndFrictionCoefficient` had its direction backwards: higher values glide longer.

## 1.3.0

### API additions

* `panBoundary` on `ViewfinderImage` and `Viewfinder` takes a `ViewfinderPanBoundary`: what stops a zoomed pan and where a page swipe takes over — the photo as painted (`.image`, the default) or the viewport-sized canvas around it, letterbox included (`.viewport`). `Viewfinder.images` and `Viewfinder.single` forward it.

### Behaviour changes

* A zoomed photo pans only as far as its own edges: the letterbox of a `contain` fit stays out of view, and a page swipe takes over at the photo's edge. `ViewfinderImageController.contentFits`, `canSwipe` and `canSwipeToward` measure the photo too. Pass `panBoundary: ViewfinderPanBoundary.viewport` for the earlier behaviour.
* A double-tap, `animateToScale` and `jumpToScale` land where a pan would settle: a `focal` near the edge or outside the viewport no longer uncovers what lies past the content.

### Bug fixes

* Content no longer rests out of bounds after a double-tap-drag, a wheel event or an animation the viewport resized under, and no longer jumps when a fling starts or a finger takes hold of it on its way back. A pan fling glides only along the axes the content overflows.

## 1.2.0

Requires Flutter 3.50 and Dart 3.14 or later.

### API additions

* `ViewfinderDismiss.confirmDismiss` decides whether a dismissal goes through before `onDismiss` runs — ask with a dialog, for example: `onDismiss` runs when it completes with `true`; on `false` or `null` the gallery stays and a dragged gallery springs back. It covers drag, Escape and `dismissOnOverscroll` dismissals alike. Without it, every dismissal goes through, as before.
* `Viewfinder.thumbnailBar` takes a `ViewfinderBar`: a widget of your own in the thumbnail strip's slot. The bar decides its own thickness; the indicator and `chromeOverlays` stay clear of it, and it fades with the chrome.
* `ViewfinderThumbnailStrip` — the built-in strip as a widget, to combine with other widgets inside a `ViewfinderBar` or to place in `chromeOverlays`.
* `ViewfinderThumbnails.selectOnScroll` turns the strip into a scrubber: the strip snaps a tile to its centre, and the centred tile becomes the current page while the user drags, flings or wheel-scrolls it.
* `ViewfinderThumbnailTile` and `ViewfinderThumbnailImage` — the parts of the default thumbnail tile, so a `ViewfinderThumbnails.custom` builder can keep the default look around other content, such as a blurred photo.
* `ViewfinderItem.pageFrameBuilder` wraps a page's viewer in widgets that slide with the page but do not zoom or pan with the photo — a content-warning barrier, a caption, a badge. Adding, removing or reshaping the frame keeps the page's zoom and loaded image. `Viewfinder.images` and `Viewfinder.single` forward it.
* `Viewfinder.of(context)` / `Viewfinder.maybeOf(context)` give any widget the gallery builds — a page, a page frame, `chromeOverlays`, the bar — the gallery's state (`ViewfinderGalleryData`): its controllers, page count, current page, `loop`, `reverse`, pager axis and bar edge.
* `Viewfinder.pageOf(context)` / `Viewfinder.maybePageOf(context)` give a page frame or a `.child` page's content its page (`ViewfinderPageData`): the index, whether it is the current page, and its `ViewfinderImageController`, so a frame can reset its page's zoom.

### Behaviour changes

* `ViewfinderImageController` scale and rotation commands issued before the viewer is laid out now apply at its first layout, without animation, as `PageController.jumpToPage` does. They used to run animated one frame later.
* Calling a disposed `ViewfinderImageController` or `ViewfinderChromeController` now fails a debug assertion, as any disposed `ChangeNotifier` does. It used to do nothing.
* `ViewfinderImage.onScaleChanged` for the re-centring at a new viewport size (the first layout, a device rotation) fires after the frame instead of during layout.

### Bug fixes

* Under `reverse: true` or RTL, the thumbnail strip centred the selected tile off by the tile spacing, and with uneven `padding` under RTL it used the wrong side's inset.
* Turning `thumbnails`, the page indicator or `chromeOverlays` on or off at runtime no longer sends the pager back to the first page, and turning `thumbnails` on or off no longer resets the state of `chromeOverlays`.
* `ViewfinderController.jumpTo` / `animateTo` called while the gallery leaves the tree (from a descendant's `dispose`, for example) no longer throw.
* With `ViewfinderThumbnails(safeArea: false)`, a `SafeArea` inside `chromeOverlays` no longer leaves room for the part of the inset the strip already covers.
* The default thumbnail tile no longer squashes non-square photos: it decodes at the photo's own aspect ratio before cropping to the tile.
* An item whose `image` is a `ResizeImage` no longer trips a debug assertion in the default thumbnail tile.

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
