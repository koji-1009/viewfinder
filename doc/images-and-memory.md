# Images and memory

## Decode size and memory

By default the library does **not** wrap your `ImageProvider` with `ResizeImage`. The provider you pass is the provider that decodes — at the source's native resolution. For a zoom-capable photo viewer that's usually what you want, because zoom past 1× immediately runs out of pixels otherwise.

When memory matters more than maximum zoom quality, set `decodeSizeMultiplier` on the gallery: every image-backed page (and its adjacent-page precache, with matching cache keys) decodes at the gallery's size × N (× the device pixel ratio) instead. An initial scale's factor above 1 multiplies it further:

```dart
Viewfinder(
  decodeSizeMultiplier: 2.0, // 2× viewport: sharp up to ~2× zoom
  // …
)
```

The photo decodes at the largest size that fits in that target; a page at a `cover` scale, which overflows the viewport, decodes at the smallest size that covers it, and so takes more memory when the photo and the viewport differ in shape. Upscaling is never forced, so small sources keep decoding at their native size. For full manual control — or for a standalone `ViewfinderImage` — wrap the provider yourself:

```dart
ViewfinderItem(
  image: ResizeImage(
    NetworkImage(url),
    width: targetWidth,
    height: targetHeight,
    policy: ResizeImagePolicy.fit,
    useLogicalSize: true,
  ),
)
```

With `useLogicalSize: true`, `width` / `height` are logical pixels and the image's device pixel ratio turns them into the decode size, as `decodeSizeMultiplier` does; without it they are physical pixels. With `decodeSizeMultiplier` set, the gallery's size replaces an item's own `ResizeImage`.

Other levers for very large galleries: `precacheAdjacent: 0` disables warm-up decodes entirely, and `allowImplicitScrolling: false` stops `PageView` from keeping neighbor pages built. The defaults (`1` / `true`) hold up to three decoded full-size neighbors alive around the current page — multiply that by your source resolution to estimate peak decode memory.

A note on orientation: the provider is handed to `Image()` untouched, so EXIF orientation is applied (or not) by the codec exactly as it would be in any other Flutter `Image`. A sideways `FileImage` of a phone photo is an EXIF question, not a viewer one.

## Network images: pair with a byte-caching provider

`NetworkImage` has no persistent HTTP cache. Each distinct `ImageProvider` cache key triggers a fresh HTTP GET on remount.

Pair viewfinder with an `ImageProvider` that caches bytes on disk so a single HTTP fetch serves every later decode — for example [`taro`](https://pub.dev/packages/taro):

```dart
ViewfinderItem(
  image: TaroImage('https://example.com/photo.jpg'),
)
```

The provider must be a pure `ImageProvider` that delegates to the `ImageDecoderCallback` passed to `loadImage`, so any `ResizeImage` you put on top of it can still flow `getTargetSize` through to the codec.

The layers compose cleanly:

| Layer         | Job                          | Provided by                  |
| ------------- | ---------------------------- | ---------------------------- |
| Decode size   | Decode at the requested size | your `ResizeImage` (or none) |
| Decoded frame | Reuse across same cache key  | Flutter `imageCache`         |
| Bytes / HTTP  | Reuse across decode sizes    | your byte-caching provider   |

## Video and other non-image pages

`ViewfinderItem.child` gives any widget the same zoom / pan / dismiss machinery as a photo. For a page that handles its own taps — a video player whose single tap toggles play/pause and whose double-tap seeks — disable the viewer's double-tap zoom for that page only and let the child's own gesture detectors win the arena (they sit deeper, so they do):

```dart
ViewfinderItem.child(
  contentKey: video.id,
  doubleTapScales: const [], // double-tap (and double-tap-drag) zoom off for this page
  child: MyVideoPlayer(video),
)
```

Pinch-zoom still works on the page; drags inside the child's own controls (a scrub bar, for instance) stay with the child because its recognizers accept at the same slop as the pager's but sit closer to the pointer. Pair with `keepAlivePages: true` so playback position survives swiping away and back.
