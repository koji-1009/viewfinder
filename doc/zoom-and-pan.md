# Zoom, pan and image loading

## Initial scale

Two flavors, each accepting an optional multiplier:

```dart
const ViewfinderInitialScale.contain()      // fit-in-viewport (default)
const ViewfinderInitialScale.contain(0.8)   // 80% of fit, leaves margin
const ViewfinderInitialScale.cover()        // fill-viewport, crop overflow
const ViewfinderInitialScale.cover(1.2)     // 120% of fill
```

![A landscape photo in a portrait viewport at contain(), contain(0.8) and cover()](screenshots/initial_scale.png)

For an "always 2×" feel, use `contain(2.0)`.

## Zoom & pan

Knobs on `ViewfinderImage` that control how a single image responds to gestures. `Viewfinder` forwards the same knobs (`defaultInitialScale` / `minScale` / `maxScale` / `doubleTapScales` / `rotateEnabled` / `rubberBandPan` / `panBoundary` / `interactionEndFrictionCoefficient`) to every page.

All scale knobs are **relative to the initial scale** — `1.0` always means "exactly as first shown", whatever `initialScale` resolves to.

| Knob                                | Default                       | What it does                                                                                                                                                                                     |
| ----------------------------------- | ----------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `minScale` / `maxScale`             | `1.0` / `8.0`                 | Hard zoom bounds, relative to the initial scale. `minScale` must be `<= 1.0` and `maxScale >= 1.0` so the initial state stays in bounds.                                                         |
| `doubleTapScales`                   | `[1.0, 2.5, 5.0]`             | Cycle through these on each double-tap, relative to the initial scale. Pass `[]` to disable double-tap zoom (including double-tap-drag). Per-item override via `ViewfinderItem.doubleTapScales`. |
| `rubberBandPan`                     | `true`                        | When zoomed and panned past an edge, the displacement diminishes elastically and snaps back on release. Pass `false` for hard edge clamping.                                                     |
| `panBoundary`                       | `ViewfinderPanBoundary.image` | What stops a zoomed pan and where a page swipe takes over: the photo as painted (`.image`) or the viewport-sized canvas, letterbox included (`.viewport`). Image-backed viewers only.            |
| `rotateEnabled`                     | `false`                       | Two-finger rotation. Off by default to keep the photo upright, as photo viewers do. Programmatic rotation through the controller works either way.                                               |
| `interactionEndFrictionCoefficient` | `kViewfinderDefaultFlingDrag` | Friction for post-release fling on translation and scale. Lower = longer glide. Defaults to `0.0000135`.                                                                                         |
| `panEnabled` / `scaleEnabled`       | `true` / `true`               | Disable pan or scale individually. Useful for embedded read-only zoom.                                                                                                                           |
| `doubleTapDragZoom`                 | `true`                        | Double-tap-and-hold, then slide to zoom continuously (iOS Photos style).                                                                                                                         |
| `enableMouseWheelZoom`              | `true`                        | Wheel zooms around the pointer. Disable for viewers embedded in scrollable pages.                                                                                                                |
| `onScaleStart` / `onScaleEnd`       | —                             | Gesture lifecycle callbacks. Useful for haptics and analytics.                                                                                                                                   |
| `onScaleChanged`                    | —                             | Fires on every scale update with the current scale relative to the initial (1.0 = initial).                                                                                                      |
| `onTap` / `onTapUp` / `onTapDown`   | —                             | Tap callbacks; `onTap` waits for double-tap disambiguation.                                                                                                                                      |
| `onLongPress` / `onLongPressStart`  | —                             | Long-press hooks — the standard mobile entry point for save / share / context menus. `onLongPressStart` carries the press position.                                                              |
| `onSecondaryTapUp`                  | —                             | Mouse right-click with position — the desktop / web counterpart of `onLongPress`. Also available per-item and (index-aware) on `Viewfinder.images`.                                              |

## Image loading

| Knob                                    | Default    | What it does                                                                                         |
| --------------------------------------- | ---------- | ---------------------------------------------------------------------------------------------------- |
| `thumbImage` / `thumbCrossFadeDuration` | — / 200 ms | Low-res preview that cross-fades into the main image once the first frame lands.                     |
| `gaplessPlayback`                       | `true`     | Forwarded to `Image.gaplessPlayback`. Keeps the previous frame visible while a new provider decodes. |
| `loadingBuilder` / `errorBuilder`       | —          | Forwarded straight to `Image()`.                                                                     |
| `filterQuality`                         | `medium`   | Image filter quality.                                                                                |

In a gallery, the default thumbnail tile shows an item's `thumbImage` too: see [Thumbnail strip](gallery.md#thumbnail-strip).

For decode size, memory and network caching, see [Images and memory](images-and-memory.md).
