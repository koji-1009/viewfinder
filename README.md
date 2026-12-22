# viewfinder

[![pub package](https://img.shields.io/pub/v/viewfinder.svg)](https://pub.dev/packages/viewfinder)
[![GitHub license](https://img.shields.io/github/license/koji-1009/viewfinder)](https://github.com/koji-1009/viewfinder/blob/main/LICENSE)
[![CI](https://github.com/koji-1009/viewfinder/actions/workflows/analyze.yml/badge.svg)](https://github.com/koji-1009/viewfinder/actions/workflows/analyze.yml)
[![codecov](https://codecov.io/gh/koji-1009/viewfinder/graph/badge.svg)](https://codecov.io/gh/koji-1009/viewfinder)

A photo viewer for Flutter. Pinch / double-tap / rotation zoom, an arena-aware gesture layer that hands off edge pans to a parent `PageView`, drag-to-dismiss, loop paging, a synchronized thumbnail strip, a page indicator, keyboard shortcuts, screen-reader announcements, and a chrome controller for tap-to-toggle UX.

Accepts any `ImageProvider` (`NetworkImage`, `AssetImage`, `FileImage`, `MemoryImage`, …) and feeds it straight to `Image()`. No runtime dependencies beyond the Flutter SDK.

## Live demo

[https://koji-1009.github.io/viewfinder/](https://koji-1009.github.io/viewfinder/)

A hosted build of the example app — try the gallery, single-photo viewer, vertical pager, embedded zoom, rotation, and content-warning scenarios in the browser. The gallery's settings sheet (tune icon) flips the gallery's knobs live.


<p align="center">
  <img src="doc/screenshots/zoom.webp" alt="Pinch and double-tap zoom" width="280">
  &nbsp;&nbsp;
  <img src="doc/screenshots/swipe.webp" alt="Swipe between pages with thumbnail sync" width="280">
</p>

## Highlights

* **Native-feel gestures** — pinch, pan, fling on translation and scale, double-tap ladder, double-tap-and-drag continuous zoom (iOS Photos style), opt-in two-finger rotation, rubber-band over-pan with snap-back on release, long-press / right-click hooks for save-and-share menus.
* **Built for every input** — touch, stylus, trackpad, mouse, mouse wheel (zoom or page-turn), hardware keyboard. Mouse-drag swipes pages on web and desktop out of the box.
* **Widgets layer only** — imports nothing from Material, so it drops into Material, Cupertino, and plain-widgets apps alike (and is ready for the Flutter 3.44 material/SDK split).
* **Plays well with parents** — an arena-aware gesture layer hands edge pans back to a parent `PageView` so a zoomed photo can swipe to the next page without lifting the finger, on either axis — and only in the direction the photo has actually run out of content.
* **Gallery affordances included** — `Viewfinder.images([...])` covers the common case; thumbnail strip overlaying the full-bleed viewer (4 positions or fully custom), page indicator (dots / label / adaptive), drag-to-dismiss with overscroll-to-dismiss, loop paging, tap-to-toggle chrome controller with optional immersive system UI. All opt-in.
* **Accessible by default** — page changes are announced to screen readers, thumbnails and indicators carry semantics, the platform reduce-motion setting is honored, and RTL locales get correctly mirrored paging and arrow keys.
* **Robust pop / back-button** — pop while zoomed snaps every page back to its initial transform first, so any Hero flight starts from a sensible source rect; the first back / Esc on a zoomed photo resets the zoom, the second pops.
* **No runtime dependencies** beyond the Flutter SDK.

## Quick start

### Gallery from a list

```dart
Viewfinder.images(
  photos, // List<ImageProvider>
  dismiss: ViewfinderDismiss(onDismiss: () => Navigator.pop(context)),
)
```

### Single photo, full-screen

```dart
Viewfinder.single(
  image: const NetworkImage('https://example.com/photo.jpg'),
  dismiss: ViewfinderDismiss(onDismiss: () => Navigator.pop(context)),
  maxScale: 10,
)
```

### Custom per-page (gallery builder)

```dart
Viewfinder(
  itemCount: photos.length,
  precacheAdjacent: 2,
  thumbnails: const ViewfinderThumbnails(size: 64),
  indicator: const ViewfinderPageIndicatorAdaptive(),
  dismiss: ViewfinderDismiss(onDismiss: () => Navigator.pop(context)),
  itemBuilder: (context, index) => ViewfinderItem(
    image: photos[index],
    thumbImage: photosLowRes[index], // optional: shown while loading, and in the strip
    semanticLabel: 'Vacation photo ${index + 1}',
  ),
)
```

### Embedded zoomable image

For a single zoomable image _inside_ another scrollable layout (no chrome, no dismiss), use `ViewfinderImage` directly:

```dart
ViewfinderImage(
  image: const NetworkImage('https://example.com/photo.jpg'),
  initialScale: const ViewfinderInitialScale.contain(),
  doubleTapScales: const [1, 2.5, 5],
  maxScale: 8.0,
)
```

For non-image content, `ViewfinderImage.child(child: …, contentKey: …)` zooms any widget. The required `contentKey` is any `Object` whose `==` identifies the rendered content; for a single static `.child`, a constant string works (`contentKey: 'main'`).

## Documentation

| Guide                                                       | Covers                                                                                         |
| ----------------------------------------------------------- | ---------------------------------------------------------------------------------------------- |
| [Zoom, pan and image loading](doc/zoom-and-pan.md)          | Initial scale (`contain` / `cover`), zoom and pan knobs, progressive loading                   |
| [Gallery](doc/gallery.md)                                   | Paging knobs, drag-to-dismiss, thumbnail strip and `thumbnailBar`, page frames, page indicator |
| [Imperative control](doc/controllers.md)                    | `ViewfinderController`, `ViewfinderImageController`, `ViewfinderChromeController`, `panGate`   |
| [Hero](doc/hero.md)                                         | Hero flights in and out of the viewer, route advice                                            |
| [Inputs and accessibility](doc/inputs-and-accessibility.md) | Mouse, wheel, trackpad and keyboard; announcements, semantics, reduce motion, RTL              |
| [Images and memory](doc/images-and-memory.md)               | Decode size, network byte caching, video and other non-image pages                             |
| [Web URL sync and testing](doc/web-and-testing.md)          | Browser back and deep links; keys for widget tests                                             |

## License

MIT.
