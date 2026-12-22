# Imperative control

## `ViewfinderController` — page navigation

```dart
final controller = ViewfinderController(initialIndex: 0);

controller.jumpTo(3);
controller.animateTo(3);
controller.currentIndex;          // int
controller.resetCurrentImage();   // returns true if a zoom was reset
```

`resetCurrentImage()` is the hook for two-stage back behavior — call it before your own `Navigator.pop` to reset zoom on the first press and pop on the second.

## `ViewfinderImageController` — per-image transform

```dart
final controller = ViewfinderImageController();

// Zoom. Scales are relative to the initial scale (1.0 = as first shown).
// What is under the focal point (default: the centre) stays there.
controller.animateToScale(3.0);
controller.animateToScale(2.0, focal: tapPosition);
controller.jumpToScale(2.0);          // instant — for slider-style control
controller.reset();
controller.scale;                     // double, 1.0 = initial

// Rotation (radians, 0 = upright). Works regardless of rotateEnabled,
// which gates only the gesture; scale and pan are preserved.
controller.jumpToRotation(math.pi / 2);
controller.animateToRotation(0, focal: tapPosition);
controller.rotation;                  // double

// Direct matrix control (absolute matrices).
final m = controller.currentTransform;
controller.jumpToTransform(m..translateByDouble(20, 0, 0, 1));
controller.animateToTransform(targetMatrix);

// Edge-state introspection.
controller.canSwipe(Axis.horizontal); // bool — at either edge of that axis
controller.canSwipe(Axis.vertical);   // bool
controller.canSwipeToward(AxisDirection.left); // direction-aware: no more room for a leftward drag
controller.scaleState;                // ViewfinderScaleState
```

`canSwipeToward` takes the direction of the _finger motion_: a finger moving right pulls the content right and is exhausted once the content's left edge meets the viewport's left. The check runs in screen space (the rotated content's AABB against the viewport), matching what a screen-axis pager needs; for an image-backed viewer the content is the photo as painted under the default `panBoundary` (`ViewfinderPanBoundary.image`), so a zoomed `contain` photo hands off at its own edge, not its letterbox's. The bundled gallery uses exactly this to hand off pans to the pager only in the direction the photo has run out of content.

Embedding a standalone `ViewfinderImage` in your own scrollable? `panGate` is the other half of the handoff: once a single-pointer pan's dominant direction is known, return a `ViewfinderPanVerdict` — `release` hands the drag to your pager, `claim` keeps a zoomed pan away from ancestor recognizers that would win at their smaller hit-slop, `compete` leaves normal arena rules in place.

```dart
ViewfinderImage(
  image: provider,
  controller: controller,
  panGate: (direction) {
    if (controller.scaleState == ViewfinderScaleState.initial) {
      return ViewfinderPanVerdict.release;       // pager owns unzoomed drags
    }
    return controller.canSwipeToward(direction)
        ? ViewfinderPanVerdict.release           // at the edge: hand off
        : ViewfinderPanVerdict.claim;            // zoomed pan stays inside
  },
)
```

## `ViewfinderChromeController` — chrome visibility

```dart
final chrome = ViewfinderChromeController(
  autoHideAfter: const Duration(seconds: 3),
  autoHideWhileZoomed: true,
);

Viewfinder(
  chromeController: chrome,
  thumbnails: const ViewfinderThumbnails(),
  indicator: const ViewfinderPageIndicatorAdaptive(),
  chromeOverlays: [
    Positioned(top: 0, left: 0, right: 0, child: myAppBar),
  ],
  // …
)
```

Tap the photo: toggle. Zoom in: auto-hide. Page change: auto-hide timer restarts. `chromeOverlays` fade in sync with thumbnails and indicator.
