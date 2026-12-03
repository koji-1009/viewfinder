import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Decodes [imageProvider] at the smallest size that still covers a
/// [size] × [size] square, keeping the source's aspect ratio, and never
/// above the source's own size.
///
/// `ResizeImage` has no such policy: `exact` squashes a non-square photo
/// into the square before a cover fit crops it, and `fit` decodes its
/// short side below the square. This keeps the photo's proportions so
/// the cover fit crops it undistorted and sharp.
@immutable
class CoverResizeImage extends ImageProvider<CoverResizeImageKey> {
  /// Creates a provider decoding [imageProvider] to cover a square of
  /// [size] logical pixels.
  const CoverResizeImage(this.imageProvider, {required this.size})
    : assert(size >= 0);

  /// The provider decoded.
  final ImageProvider imageProvider;

  /// Edge of the square to cover, in logical pixels. The image
  /// configuration's device pixel ratio turns it into physical pixels,
  /// as `ResizeImage.useLogicalSize` does; a square that rounds to
  /// nothing still decodes small (1 px), not in full.
  final double size;

  /// The decode size for a [width] × [height] source: its short side
  /// becomes [size] physical pixels and its long side follows, rounded
  /// up so the cover fit never falls short. A source whose short side is
  /// already at or below [size] decodes at its own size.
  static ui.TargetImageSize targetSize(int width, int height, int size) {
    if (width <= size || height <= size) return const ui.TargetImageSize();
    // Integer ceiling division keeps the long side exact for exact
    // ratios (400 × 200 → 80 × 40) where floating point would round up.
    return width >= height
        ? ui.TargetImageSize(
            width: (width * size + height - 1) ~/ height,
            height: size,
          )
        : ui.TargetImageSize(
            width: size,
            height: (height * size + width - 1) ~/ width,
          );
  }

  @override
  Future<CoverResizeImageKey> obtainKey(ImageConfiguration configuration) {
    final physical = math.max(
      1,
      (size * (configuration.devicePixelRatio ?? 1.0)).ceil(),
    );
    // Complete synchronously when the wrapped provider does, as
    // `ResizeImage` does, so a cached image shows in the first frame.
    Completer<CoverResizeImageKey>? completer;
    SynchronousFuture<CoverResizeImageKey>? result;
    imageProvider.obtainKey(configuration).then(
      (key) {
        final resized = CoverResizeImageKey._(key, physical);
        if (completer == null) {
          result = SynchronousFuture(resized);
        } else {
          completer.complete(resized);
        }
      },
      // A failed key future reports asynchronously (a
      // SynchronousFuture cannot fail), so the completer exists.
      onError: (Object error, StackTrace stackTrace) =>
          completer!.completeError(error, stackTrace),
    );
    if (result case final result?) return result;
    completer = Completer<CoverResizeImageKey>();
    return completer.future;
  }

  @override
  ImageStreamCompleter loadImage(
    CoverResizeImageKey key,
    ImageDecoderCallback decode,
  ) {
    Future<ui.Codec> decodeCover(
      ui.ImmutableBuffer buffer, {
      ui.TargetImageSizeCallback? getTargetSize,
    }) {
      assert(
        getTargetSize == null,
        'CoverResizeImage cannot wrap a provider that applies its own '
        'getTargetSize.',
      );
      return decode(
        buffer,
        getTargetSize: (width, height) => targetSize(width, height, key._size),
      );
    }

    return _track(imageProvider.loadImage(key._providerKey, decodeCover), key);
  }

  // A provider that implements only the deprecated `loadBuffer` makes
  // `loadImage` above return the framework's placeholder, and the
  // framework then falls back to this method — as it does through
  // `ResizeImage`, which the default thumbnail tile used before.
  @override
  @Deprecated(
    'Implement loadImage for image loading. '
    'This feature was deprecated after v3.7.0-1.4.pre.',
  )
  ImageStreamCompleter loadBuffer(
    CoverResizeImageKey key,
    // ignore: deprecated_member_use
    DecoderBufferCallback decode,
  ) {
    Future<ui.Codec> decodeCover(
      ui.ImmutableBuffer buffer, {
      int? cacheWidth,
      int? cacheHeight,
      bool? allowUpscaling,
    }) {
      assert(
        cacheWidth == null && cacheHeight == null && allowUpscaling == null,
        'CoverResizeImage cannot wrap a provider that applies its own '
        'cacheWidth, cacheHeight, or allowUpscaling.',
      );
      // [decode] takes a fixed size, but the covering size depends on
      // the source's; decode through the size callback instead, which
      // is what [decode] itself does underneath.
      return PaintingBinding.instance.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) => targetSize(width, height, key._size),
      );
    }

    return _track(
      // ignore: deprecated_member_use
      imageProvider.loadBuffer(key._providerKey, decodeCover),
      key,
    );
  }

  ImageStreamCompleter _track(
    ImageStreamCompleter completer,
    CoverResizeImageKey key,
  ) {
    if (!kReleaseMode) {
      completer.debugLabel =
          '${completer.debugLabel} - CoverResized(${key._size})';
    }
    completer.addEphemeralErrorListener((_, _) {
      // As `ResizeImage` does: give the cache a chance to track the key
      // before evicting the failed load.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
    });
    return completer;
  }

  @override
  bool operator ==(Object other) =>
      other is CoverResizeImage &&
      other.imageProvider == imageProvider &&
      other.size == size;

  @override
  int get hashCode => Object.hash(imageProvider, size);

  @override
  String toString() =>
      '${objectRuntimeType(this, 'CoverResizeImage')}'
      '($imageProvider, size: $size)';
}

/// Cache key of a [CoverResizeImage]: the wrapped provider's key and the
/// covered size in physical pixels.
@immutable
class CoverResizeImageKey {
  const CoverResizeImageKey._(this._providerKey, this._size);

  final Object _providerKey;
  final int _size;

  @override
  bool operator ==(Object other) =>
      other is CoverResizeImageKey &&
      other._providerKey == _providerKey &&
      other._size == _size;

  @override
  int get hashCode => Object.hash(_providerKey, _size);
}
