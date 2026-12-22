import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

// Single-colour images of any size, and what is on screen, for tests that
// look at the painted result.

ui.Image _solid(int width, int height, Color color) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = color,
  );
  final picture = recorder.endRecording();
  final image = picture.toImageSync(width, height);
  picture.dispose();
  return image;
}

/// An image that loads synchronously. Equal arguments compare equal.
@immutable
class SolidImage extends ImageProvider<SolidImage> {
  const SolidImage(this.color, this.width, this.height);

  final Color color;
  final int width;
  final int height;

  @override
  Future<SolidImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(SolidImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(
        SynchronousFuture(ImageInfo(image: _solid(width, height, color))),
      );

  @override
  bool operator ==(Object other) =>
      other is SolidImage &&
      other.color == color &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(color, width, height);
}

/// An image that stays pending until [complete] or [fail], and can report
/// download progress, as `NetworkImage` does.
class PendingImage extends ImageProvider<PendingImage> {
  PendingImage(this.color, this.width, this.height);

  final Color color;
  final int width;
  final int height;
  final _image = Completer<ImageInfo>();
  final _chunks = StreamController<ImageChunkEvent>.broadcast(sync: true);

  void progress(int loaded, int total) => _chunks.add(
    ImageChunkEvent(cumulativeBytesLoaded: loaded, expectedTotalBytes: total),
  );

  void complete() =>
      _image.complete(ImageInfo(image: _solid(width, height, color)));

  void fail() => _image.completeError(StateError('load failed'));

  @override
  Future<PendingImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    PendingImage key,
    ImageDecoderCallback decode,
  ) => _ProgressCompleter(_image.future, _chunks.stream);
}

/// An image whose every load is answered by hand, in [loads] order.
class CountedImage extends ImageProvider<CountedImage> {
  CountedImage(this.color, this.width, this.height);

  final Color color;
  final int width;
  final int height;
  final List<Completer<ImageInfo>> loads = [];
  final _chunks = StreamController<ImageChunkEvent>.broadcast(sync: true);

  void progress(int loaded, int total) => _chunks.add(
    ImageChunkEvent(cumulativeBytesLoaded: loaded, expectedTotalBytes: total),
  );

  void complete(int load) =>
      loads[load].complete(ImageInfo(image: _solid(width, height, color)));

  /// Also drops the load from the image cache, as `NetworkImage` does.
  void fail(int load) {
    PaintingBinding.instance.imageCache.evict(this);
    loads[load].completeError(StateError('load failed'));
  }

  @override
  Future<CountedImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    CountedImage key,
    ImageDecoderCallback decode,
  ) {
    final load = Completer<ImageInfo>();
    loads.add(load);
    return _ProgressCompleter(load.future, _chunks.stream);
  }
}

class _ProgressCompleter extends OneFrameImageStreamCompleter {
  _ProgressCompleter(super.image, Stream<ImageChunkEvent> chunks) {
    chunks.listen(reportImageChunkEvent);
  }
}

const _rasterKey = Key('raster');

/// Wraps an app so that [pixels] can read what is on screen.
Widget rasterized(Widget app) => RepaintBoundary(key: _rasterKey, child: app);

/// The colours on screen, by position.
Future<Color Function(double x, double y)> pixels(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_rasterKey),
  );
  late ByteData data;
  late int width;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    data = (await image.toByteData())!;
    width = image.width;
    image.dispose();
  });
  Color at(double x, double y) {
    final o = (y.floor() * width + x.floor()) * 4;
    return Color.fromARGB(
      data.getUint8(o + 3),
      data.getUint8(o),
      data.getUint8(o + 1),
      data.getUint8(o + 2),
    );
  }

  return at;
}

/// The images on stage that hold a decoded frame.
Iterable<RawImage> paintedImages(WidgetTester tester) => tester
    .widgetList<RawImage>(find.byType(RawImage))
    .where((image) => image.image != null);
