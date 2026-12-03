import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Decodes [imageProvider] at the smallest size that still covers a
/// [size] × [size] square, keeping the source's aspect ratio, and never
/// above the source's own size.
///
/// `ResizeImage(width: size, height: size)` would squash a non-square
/// photo into the square before a cover fit crops it; this keeps the
/// photo's proportions so the cover fit crops it undistorted.
@immutable
class CoverResizeImage extends ImageProvider<CoverResizeImageKey> {
  /// Creates a provider decoding [imageProvider] to cover a [size]-pixel
  /// square.
  const CoverResizeImage(this.imageProvider, {required this.size})
    : assert(size > 0);

  /// The provider decoded.
  final ImageProvider imageProvider;

  /// Edge of the square to cover, in physical pixels.
  final int size;

  /// The decode size for a [width] × [height] source: its short side
  /// becomes [size] and its long side follows, rounded up so the cover
  /// fit never falls short. A source whose short side is already at or
  /// below [size] decodes at its own size.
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
    // Complete synchronously when the wrapped provider does, as
    // `ResizeImage` does, so a cached image shows in the first frame.
    Completer<CoverResizeImageKey>? completer;
    SynchronousFuture<CoverResizeImageKey>? result;
    imageProvider.obtainKey(configuration).then(
      (key) {
        final resized = CoverResizeImageKey._(key, size);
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

    final completer = imageProvider.loadImage(key._providerKey, decodeCover);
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
/// covered size.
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
