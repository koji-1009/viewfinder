import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Decodes [imageProvider] at the smallest size that still covers a
/// [width] × [height] box, keeping the source's aspect ratio, and never
/// above the source's own size.
///
/// `ResizeImage` has no such policy: `exact` squashes a photo of another
/// shape into the box before a cover fit crops it, and `fit` decodes one
/// of its sides below the box. This keeps the photo's proportions so
/// the cover fit crops it undistorted and sharp.
@immutable
class CoverResizeImage extends ImageProvider<CoverResizeImageKey> {
  /// Creates a provider decoding [imageProvider] to cover a square of
  /// [size] logical pixels.
  const CoverResizeImage(this.imageProvider, {required double size})
    : assert(size >= 0),
      width = size,
      height = size;

  /// Creates a provider decoding [imageProvider] to cover a box of
  /// [width] × [height] logical pixels.
  const CoverResizeImage.box(
    this.imageProvider, {
    required this.width,
    required this.height,
  }) : assert(width >= 0),
       assert(height >= 0);

  /// The provider decoded.
  final ImageProvider imageProvider;

  /// Width of the box to cover, in logical pixels. The image
  /// configuration's device pixel ratio turns it into physical pixels,
  /// as `ResizeImage.useLogicalSize` does; a side that rounds to
  /// nothing still decodes small (1 px), not in full.
  final double width;

  /// Height of the box to cover. See [width].
  final double height;

  /// The decode size for a [sourceWidth] × [sourceHeight] source: one
  /// side becomes the box's, in physical pixels, and the other follows,
  /// rounded up so the cover fit never falls short. A source that has a
  /// side already at or below the box's decodes at its own size.
  static ui.TargetImageSize targetSize(
    int sourceWidth,
    int sourceHeight, {
    required int width,
    required int height,
  }) {
    if (sourceWidth <= width || sourceHeight <= height) {
      return const ui.TargetImageSize();
    }
    // Integer ceiling division keeps the other side exact for exact
    // ratios (400 × 200 → 80 × 40) where floating point would round up.
    return sourceWidth * height >= sourceHeight * width
        ? ui.TargetImageSize(
            width: (sourceWidth * height + sourceHeight - 1) ~/ sourceHeight,
            height: height,
          )
        : ui.TargetImageSize(
            width: width,
            height: (sourceHeight * width + sourceWidth - 1) ~/ sourceWidth,
          );
  }

  @override
  Future<CoverResizeImageKey> obtainKey(ImageConfiguration configuration) {
    final ratio = configuration.devicePixelRatio ?? 1.0;
    final physicalWidth = math.max(1, (width * ratio).ceil());
    final physicalHeight = math.max(1, (height * ratio).ceil());
    // Complete synchronously when the wrapped provider does, as
    // `ResizeImage` does, so a cached image shows in the first frame.
    Completer<CoverResizeImageKey>? completer;
    SynchronousFuture<CoverResizeImageKey>? result;
    imageProvider.obtainKey(configuration).then(
      (key) {
        final resized = CoverResizeImageKey._(
          key,
          physicalWidth,
          physicalHeight,
        );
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
      return decode(buffer, getTargetSize: key._targetSize);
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
        getTargetSize: key._targetSize,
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
          '${completer.debugLabel} - '
          'CoverResized(${key._width}×${key._height})';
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
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(imageProvider, width, height);

  @override
  String toString() =>
      '${objectRuntimeType(this, 'CoverResizeImage')}'
      '($imageProvider, width: $width, height: $height)';
}

/// Cache key of a [CoverResizeImage]: the wrapped provider's key and the
/// covered box in physical pixels.
@immutable
class CoverResizeImageKey {
  const CoverResizeImageKey._(this._providerKey, this._width, this._height);

  final Object _providerKey;
  final int _width;
  final int _height;

  ui.TargetImageSize _targetSize(int sourceWidth, int sourceHeight) =>
      CoverResizeImage.targetSize(
        sourceWidth,
        sourceHeight,
        width: _width,
        height: _height,
      );

  @override
  bool operator ==(Object other) =>
      other is CoverResizeImageKey &&
      other._providerKey == _providerKey &&
      other._width == _width &&
      other._height == _height;

  @override
  int get hashCode => Object.hash(_providerKey, _width, _height);
}
