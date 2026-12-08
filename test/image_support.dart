import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

// `dart:ui`'s real image codec is not wired up in `flutter test`, so
// any `MemoryImage` (or other byte-decoding provider) raises "Codec
// failed to produce an image" — both on the display path and on
// `precacheImage`. We sidestep the codec entirely by handing the
// framework a pre-baked `ui.Image` (created via `createTestImage`)
// through a synchronous `ImageProvider`.
late ui.Image _testImage;
late ui.Image _landscapeImage;
late ui.Image _portraitImage;

/// Call from `setUpAll` before any [memoryImage] resolves.
Future<void> prepareTestImage() async {
  _testImage = await createTestImage(width: 1, height: 1);
  _landscapeImage = await createTestImage(width: 4, height: 3);
  _portraitImage = await createTestImage(width: 3, height: 4);
}

enum _Shape { square, landscape, portrait }

ui.Image _imageOf(_Shape shape) => switch (shape) {
  _Shape.square => _testImage,
  _Shape.landscape => _landscapeImage,
  _Shape.portrait => _portraitImage,
};

@immutable
class _SyncImageProvider extends ImageProvider<_SyncImageProvider> {
  const _SyncImageProvider(this._tag, [this._shape = _Shape.square]);
  final Object _tag;
  final _Shape _shape;

  @override
  Future<_SyncImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _SyncImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(
      SynchronousFuture(ImageInfo(image: _imageOf(_shape).clone())),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _SyncImageProvider &&
      other._tag == _tag &&
      other._shape == _shape;

  @override
  int get hashCode => Object.hash(_tag, _shape);
}

/// Codec-free provider; equal tags compare equal (provider identity).
ImageProvider memoryImage([Object tag = 'default']) => _SyncImageProvider(tag);

/// Codec-free 4×3 provider; equal tags compare equal.
ImageProvider landscapeImage([Object tag = 'landscape']) =>
    _SyncImageProvider(tag, _Shape.landscape);

/// Codec-free 3×4 provider; equal tags compare equal.
ImageProvider portraitImage([Object tag = 'portrait']) =>
    _SyncImageProvider(tag, _Shape.portrait);

/// Codec-free provider whose stream stays pending until [resolveNow] is
/// called — lets a test observe the pre-resolution build (e.g. a Hero
/// shuttle's fallback fit before the intrinsic size is known).
class DeferredImageProvider extends ImageProvider<DeferredImageProvider> {
  DeferredImageProvider({this.landscape = false});

  /// Resolves to the 4×3 test image instead of the 1×1 one.
  final bool landscape;

  final _completer = Completer<ImageInfo>();

  /// Completes the pending stream with the shared test image.
  void resolveNow() => _completer.complete(
    ImageInfo(image: (landscape ? _landscapeImage : _testImage).clone()),
  );

  @override
  Future<DeferredImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    DeferredImageProvider key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_completer.future);
}

Future<void> settleImages(WidgetTester tester) async {
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pumpAndSettle();
}
