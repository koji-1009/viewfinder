# Gallery

## Gallery & paging

Knobs on `Viewfinder` that control how pages flow.

| Knob                      | Default                              | What it does                                                                                                                                                                                                              |
| ------------------------- | ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `pagerAxis`               | `Axis.horizontal`                    | Page direction. Vertical galleries also work, with the edge-handoff axis flipped accordingly (and Up/Down arrow keys bound).                                                                                              |
| `reverse`                 | `false`                              | Forwarded to `PageView.reverse`. Note a horizontal pager already mirrors under RTL `Directionality`; `reverse` flips whatever the base direction is.                                                                      |
| `loop`                    | `false`                              | Wrap-around paging: swiping past the last page lands on the first and vice versa. `jumpTo` / `animateTo` travel the shortest way around. Needs ≥ 2 items.                                                                 |
| `pageSpacing`             | `0`                                  | Pixels between pages, along the pager axis.                                                                                                                                                                               |
| `precacheAdjacent`        | `1`                                  | Warm the `imageCache` for ±N pages around the current one. Image-backed items only (`.child` pages are skipped); cache keys match what `Image()` resolves at paint.                                                       |
| `allowEdgeHandoff`        | `true`                               | When zoomed and panned to the edge, yields to the parent `PageView` so the user can swipe to the next page without lifting — only in the direction the photo has no content left. `false` clamps inside the current page. |
| `swipeDragDevices`        | `kViewfinderDefaultSwipeDragDevices` | Pointer kinds allowed to swipe the underlying `PageView`. Default includes mouse / trackpad / touch / stylus. Pass a narrower set to opt out.                                                                             |
| `enableKeyboardShortcuts` | `true`                               | Arrow keys (visual order — RTL/`reverse`-aware), PageUp/Down (logical order), Esc (two-stage). Disable to take over the keyboard.                                                                                         |
| `allowImplicitScrolling`  | `true`                               | Forwarded to `PageView.allowImplicitScrolling` for accessible focus traversal.                                                                                                                                            |
| `mouseWheelBehavior`      | `.zoom`                              | `.zoom` zooms around the pointer; `.paging` splits scrolling by axis — along the pager turns pages (one per gesture), across it zooms. During the ~400 ms turn animation the pager ignores drags.                         |
| `onScaleStateChanged`     | —                                    | Fires when the current page transitions initial ⇄ zoomed — the hook for app chrome that reacts to zoom. Coalesced, not per-frame.                                                                                         |
| `keepAlivePages`          | `false`                              | Keep off-screen pages' `State` alive (e.g. a `.child` page's video position). The pan/zoom transform still resets on page leave.                                                                                          |
| `restorationId`           | —                                    | Forwarded to `PageView.restorationId`; the page position survives state restoration.                                                                                                                                      |
| `immersiveSystemUi`       | `false`                              | Manage system status/navigation bars: follows chrome visibility with a `chromeController`, plain immersive otherwise; restores edge-to-edge on unmount.                                                                   |
| `decodeSizeMultiplier`    | `null`                               | Decode every image-backed page at the gallery's size × N physical pixels instead of native resolution. See [Decode size and memory](images-and-memory.md#decode-size-and-memory).                                              |
| `dismissOnOverscroll`     | `false`                              | Pulling ~100 px past the first/last page fires `dismiss.onDismiss` — the "swipe out of the gallery" gesture. Requires `dismiss`; incompatible with `loop`.                                                                |
| `announcePageChanges`     | `true`                               | Announce page changes to screen readers. Localize via `pageAnnouncementBuilder`.                                                                                                                                          |

## Drag-to-dismiss

`ViewfinderDismiss(onDismiss: …)`. Auto-disabled while zoomed. Background fades with drag.

`onDismiss` owns leaving the gallery (popping the route). When it navigates away, the gallery stays dragged out to feed the exit visuals; when it does not, the gallery springs back to rest. To decide before `onDismiss` runs — ask with a dialog, say — return the answer from `confirmDismiss`; on `false` the gallery springs back and `onDismiss` does not run.

```dart
ViewfinderDismiss(
  onDismiss: () => Navigator.pop(context),
  // `true` from the dialog leaves; `false` or a dismissed dialog stays.
  confirmDismiss: () => showDialog<bool>(
    context: context,
    builder: (_) => const LeaveDialog(),
  ),
)
```

> Drag-to-dismiss reads vertical drags, so pairing it with `pagerAxis: Axis.vertical` would put both into the same gesture arena. The combination is rejected at construction time (debug assert). Pick one — horizontal pager + dismiss, or vertical pager without dismiss.

| Knob                 | Default      | What it does                                                                                                                        |
| -------------------- | ------------ | ----------------------------------------------------------------------------------------------------------------------------------- |
| `confirmDismiss`     | —            | Decides each dismissal (drag, Escape, `dismissOnOverscroll`): `onDismiss` runs on `true`; on `false` / `null` the gallery stays.    |
| `direction`          | `.vertical`  | `.vertical` accepts both, or restrict to `.up` / `.down`.                                                                           |
| `threshold`          | `0.25`       | Fraction of viewport height past which release triggers dismissal.                                                                  |
| `slideType`          | `.wholePage` | `wholePage` slides thumbnails too; `onlyImage` keeps thumbnails / indicator / overlays anchored.                                    |
| `fadeBackground`     | `true`       | Fade the background color in step with the drag.                                                                                    |
| `onProgress`         | —            | Reports normalized drag progress (incl. spring-back). Useful for fading external chrome in sync.                                    |
| `onThresholdCrossed` | —            | Edge-triggered: `true` when the drag crosses `threshold`, `false` when it recedes. The natural hook for a haptic "far enough" tick. |

For the complementary "swipe past the last page to leave" gesture, see `dismissOnOverscroll` in [Gallery & paging](#gallery--paging).

## Thumbnail strip

`thumbnails: ViewfinderThumbnails(...)` overlays a strip on one edge of the full-bleed viewer, keeps the selected tile centred, and turns the page on a tap. `ViewfinderThumbnails.custom(itemBuilder: ...)` draws the tiles yourself.

![The thumbnail strip at the bottom, on the left, and in a thumbnailBar under a page counter](screenshots/thumbnails.png)

`selectOnScroll: true` turns the strip into a scrubber: it snaps so a tile always sits at its centre, and the centred tile becomes the current page while the user drags, flings, or wheel-scrolls the strip. The pager jumps without animating and `onPageChanged` fires as the centred tile changes from frame to frame (a page skipped within one frame is not reported). Adjacent-page precaching and the screen-reader announcement wait until the scrub ends; with `allowImplicitScrolling` on (the default) the pager still builds, and so decodes, the pages next to each one shown. The strip's main-axis `padding` gives way to the padding that lets the first and last tiles reach the centre.

```dart
Viewfinder.images(
  photos,
  thumbnails: const ViewfinderThumbnails(selectOnScroll: true),
)
```

`thumbnailBar: ViewfinderBar(child: ...)` puts a widget of your own in the strip's slot. The bar decides its own thickness; the indicator and `chromeOverlays` stay clear of it, and it fades with the chrome. `ViewfinderThumbnailStrip` is the built-in strip as a widget, to combine with other widgets in the slot (or to place in `chromeOverlays`):

```dart
Viewfinder(
  itemCount: photos.length,
  itemBuilder: (context, i) => ViewfinderItem(image: photos[i]),
  thumbnailBar: const ViewfinderBar(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [PageCounter(), ViewfinderThumbnailStrip()],
    ),
  ),
)
```

The default tile shows the item's `thumbImage` when it has one, and its `image` otherwise, so with a `thumbImage` the strip does not load the full photo. A `thumbImage` smaller than the tile looks soft there; to show the full photo instead, build a `.custom` tile around `ViewfinderThumbnailImage(image: photos[i])`. For a `.child` item the tile shows the child itself, laid out at the tile's size and without its gestures; give a child that needs a page's size, or that calls `Viewfinder.pageOf`, a `.custom` tile.

The default tile is `ViewfinderThumbnailTile` (unselected opacity, selection border, clip) around `ViewfinderThumbnailImage` (decoded for the tile's size, cover fit). Build a `.custom` tile from them to keep the default look around other content:

```dart
ViewfinderThumbnails.custom(
  itemBuilder: (context, i, selected) => ViewfinderThumbnailTile(
    selected: selected,
    child: ImageFiltered(
      imageFilter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
      child: ViewfinderThumbnailImage(image: photos[i]),
    ),
  ),
)
```

### Gallery state from context

Anything the gallery builds — a page, a `pageFrameBuilder`, `chromeOverlays`, the bar — reads the gallery's state with `Viewfinder.of(context)` and rebuilds when it changes: the page count, the current page, `loop`, `reverse`, the pager axis, the bar's edge, the gallery's `ViewfinderController` (the app's, or the gallery's own) and its `chromeController`. A bar or overlay of your own turns the page through that controller, as the app would — the turn precaches the pages around the new one and announces it to screen readers — and calls `chromeController?.bumpAutoHide()` while the user handles it so the chrome stays up:

```dart
class PageCounter extends StatelessWidget {
  const PageCounter({super.key});

  @override
  Widget build(BuildContext context) {
    final gallery = Viewfinder.of(context);
    return GestureDetector(
      onTap: () => gallery.controller.animateTo(0),
      child: Text('${gallery.currentIndex + 1} / ${gallery.itemCount}'),
    );
  }
}
```

For the pages, `itemBuilder` gets the gallery's own `context`, outside it: read the state in the widgets the item shows. Scrubbing with jumps of your own announces every page the bar crosses; turn `announcePageChanges` off while it lasts if that is too chatty.

## Page frames

`pageFrameBuilder` on a `ViewfinderItem` wraps that page's viewer in widgets that slide with the page but do not zoom or pan with the photo — a content-warning barrier, a caption, a badge. `child` is the viewer; place it exactly once (leaving it out disposes the viewer and its zoom). Adding, removing or reshaping the frame keeps the viewer's zoom and loaded image, and the frame's own state is rebuilt when the slot starts showing other content.

![A blurred content-warning barrier with a blurred thumbnail, and a caption that stays put over a zoomed photo](screenshots/page_frames.png)

```dart
ViewfinderItem(
  image: photo.image,
  hero: null, // the Hero flies the photo without the frame
  pageFrameBuilder: photo.sensitive
      ? (context, child) => Stack(
          fit: StackFit.expand,
          children: [
            // AbsorbPointer: no zooming into, or long-pressing, the
            // hidden photo. Swiping and drag-to-dismiss still work.
            AbsorbPointer(
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: ExcludeSemantics(child: child),
              ),
            ),
            Center(child: RevealButton(photo)),
          ],
        )
      : null,
)
```

Anything hit-testable the frame paints over `child` blocks the page's own gestures (pinch, double-tap zoom, long-press) inside its rect; wrap it in `IgnorePointer` to let them through. The zoomed photo is not clipped to `child`: wrap `child` in `ClipRect` when the frame lays out widgets beside it, such as a caption above the photo. Swiping, the chrome tap and drag-to-dismiss keep working over it — as long as the photo fits the page: a photo that overflows (zoomed in, or an `initialScale` such as `cover`) keeps the page swipe-locked, and a blocking frame stops the pan that would unlock it. A frame that starts blocking a page the user zoomed resets it itself — `Viewfinder.pageOf(context).imageController.reset()` — so the reveal state stays in the frame; for a photo that overflows at its `initialScale`, give the item a fitting one (`ViewfinderInitialScale.contain()`) while the frame hides it. `Viewfinder.pageOf(context)` also gives the frame its page index and whether it is the current page; `Viewfinder.of(context)` gives the gallery's state. Animate only the overlay (`Stack([child, AnimatedSwitcher(child: barrier)])`), never a subtree that contains `child`. `Viewfinder.images` and `Viewfinder.single` forward `pageFrameBuilder` too.

## Page indicator

Sealed `ViewfinderPageIndicator`, three variants:

* `ViewfinderPageIndicatorDots` — one dot per page. Exposes a "Page i of N" label to screen readers (`semanticLabelBuilder` to localize). Pass `dotsBuilder` to render the row yourself.
* `ViewfinderPageIndicatorLabel` — single text label, default `"i / N"`. Pass `labelBuilder` for full control.
* `ViewfinderPageIndicatorAdaptive` — dots up to `maxDots`, then falls back to the label. The most common pick.

![The dots indicator on a six-page gallery and the label indicator on a fourteen-page gallery](screenshots/page_indicator.png)

All variants take `alignment`, `padding`, and `safeArea` (default `true` — a bottom-aligned indicator stays above the home indicator / browser chrome).

The default dot row grows with the page count and does not shrink to fit — dots stay legible instead. For a gallery large enough to outrun the available width, either use `ViewfinderPageIndicatorAdaptive` (label past `maxDots`) or render a compact indicator of your own through `dotsBuilder`.
