import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewfinder/src/image.dart' show ViewfinderProviderImage;
import 'package:viewfinder/src/internal/matrix_utils.dart';
import 'package:viewfinder/src/internal/zoomable_viewport.dart';
import 'package:viewfinder/viewfinder.dart';

import 'app_support.dart';
import 'image_support.dart';

// Reference geometry: a 4×3 photo `contain`-fitted in a 400×800 viewport
// paints at (0, 250, 400, 300). `jumpToScale(2)` about the centre gives
// tx -200 / ty -400: the photo spans x -200..600 (overflows) and
// y 100..700 (fits, centred). A 3×4 one paints 400 wide and 533⅓ tall.
const Size _portraitView = Size(400, 800);
const Rect _viewRect = Rect.fromLTWH(0, 0, 400, 800);
const Rect _photoRect = Rect.fromLTWH(0, 250, 400, 300);
const Rect _tallRect = Rect.fromLTRB(0, 400 - 800 / 3, 400, 400 + 800 / 3);

void _setView(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _viewer({
  Key? key,
  required ImageProvider image,
  ImageProvider? thumbImage,
  ViewfinderImageController? controller,
  ViewfinderPanBoundary panBoundary = ViewfinderPanBoundary.image,
  ViewfinderInitialScale initialScale = const ViewfinderInitialScale.contain(),
  ImageErrorWidgetBuilder? errorBuilder,
  ImageLoadingBuilder? loadingBuilder,
  bool gaplessPlayback = true,
  double minScale = 1,
  ViewfinderHero? hero,
}) => ViewfinderImage(
  key: key,
  image: image,
  thumbImage: thumbImage,
  controller: controller,
  panBoundary: panBoundary,
  initialScale: initialScale,
  minScale: minScale,
  errorBuilder: errorBuilder,
  loadingBuilder: loadingBuilder,
  gaplessPlayback: gaplessPlayback,
  hero: hero,
);

/// A viewer whose provider follows [image], for swap tests.
Widget _swappable(
  ValueNotifier<ImageProvider> image,
  ViewfinderImageController controller, {
  bool gaplessPlayback = true,
}) => TestApp(
  home: ValueListenableBuilder<ImageProvider>(
    valueListenable: image,
    builder: (_, provider, _) => _viewer(
      image: provider,
      controller: controller,
      gaplessPlayback: gaplessPlayback,
    ),
  ),
);

double _tx(ViewfinderImageController c) => c.currentTransform.storage[12];
double _ty(ViewfinderImageController c) => c.currentTransform.storage[13];

Future<void> _doubleTapAt(WidgetTester tester, Offset position) async {
  await tester.tapAt(position);
  await tester.pump(kDoubleTapMinTime);
  await tester.tapAt(position);
  await tester.pumpAndSettle();
}

ViewportController _pageController(WidgetTester tester) => tester
    .widget<ZoomableViewport>(find.byType(ZoomableViewport))
    .transformationController;

/// The transform of the (only) page viewer on screen.
Matrix4 _pageTransform(WidgetTester tester) => _pageController(tester).value;

/// The rect that bounds the pan of the (only) page viewer on screen.
Rect _bound(WidgetTester tester) => _pageController(tester).contentRect;

Future<void> _resolve(WidgetTester tester, DeferredImageProvider image) =>
    tester.runAsync(() async {
      image.resolveNow();
      await Future<void>.delayed(Duration.zero);
    });

class _FailingImageProvider extends ImageProvider<_FailingImageProvider> {
  @override
  Future<_FailingImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _FailingImageProvider key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    Future<ImageInfo>.error(StateError('no photo')),
  );
}

class _PushedCompleter extends ImageStreamCompleter {
  void frame(ui.Image image) => setImage(ImageInfo(image: image));

  void chunk() => reportImageChunkEvent(
    const ImageChunkEvent(cumulativeBytesLoaded: 1, expectedTotalBytes: 2),
  );
}

/// A provider whose frames, chunks and errors the test pushes.
class _PushedImageProvider extends ImageProvider<_PushedImageProvider> {
  final completer = _PushedCompleter();

  @override
  Future<_PushedImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _PushedImageProvider key,
    ImageDecoderCallback decode,
  ) => completer;
}

void main() {
  setUpAll(prepareTestImage);

  group('geometry', () {
    test('paintedContentRect inscribes the fitted image, centred', () {
      expect(
        paintedContentRect(BoxFit.contain, const Size(4, 3), _portraitView),
        _photoRect,
      );
      expect(
        paintedContentRect(
          BoxFit.contain,
          const Size(3, 4),
          const Size(800, 400),
        ),
        const Rect.fromLTWH(250, 0, 300, 400),
      );
      // Cover overflows and is clipped to the box.
      expect(
        paintedContentRect(BoxFit.cover, const Size(4, 3), _portraitView),
        _viewRect,
      );
    });

    test('contentBbox is the bbox of the four transformed corners', () {
      final m = Matrix4.identity()
        ..translateByDouble(30, -20, 0, 1)
        ..rotateZ(0.3)
        ..scaleByDouble(1.7, 1.7, 1, 1);
      for (final rect in [_viewRect, _photoRect]) {
        final corners = [
          rect.topLeft,
          rect.topRight,
          rect.bottomLeft,
          rect.bottomRight,
        ].map((p) => MatrixUtils.transformPoint(m, p)).toList();
        final bbox = contentBbox(m, rect);
        expect(
          bbox.minX,
          closeTo(corners.map((p) => p.dx).reduce(math.min), 1e-9),
        );
        expect(
          bbox.maxX,
          closeTo(corners.map((p) => p.dx).reduce(math.max), 1e-9),
        );
        expect(
          bbox.minY,
          closeTo(corners.map((p) => p.dy).reduce(math.min), 1e-9),
        );
        expect(
          bbox.maxY,
          closeTo(corners.map((p) => p.dy).reduce(math.max), 1e-9),
        );
      }

      final quarter = rotateAroundFocal(
        base: Matrix4.identity(),
        focal: const Offset(200, 400),
        radians: math.pi / 2,
      );
      final bbox = contentBbox(quarter, _photoRect);
      expect(bbox.minX, closeTo(50, 1e-9));
      expect(bbox.maxX, closeTo(350, 1e-9));
      expect(bbox.minY, closeTo(200, 1e-9));
      expect(bbox.maxY, closeTo(600, 1e-9));
    });

    test('clampToViewport bounds the photo, or the whole viewport', () {
      final identity = Matrix4.identity();
      expect(
        clampToViewport(identity, _portraitView, _photoRect),
        same(identity),
      );
      final zoomed = scaleAroundFocal(focal: const Offset(200, 400), scale: 2);
      expect(clampToViewport(zoomed, _portraitView, _photoRect), same(zoomed));

      final pulled = zoomed.clone()..storage[13] += 150;
      final strict = clampToViewport(pulled, _portraitView, _photoRect);
      expect(strict.storage[13], closeTo(-400, 1e-9));
      expect(strict.storage[12], closeTo(-200, 1e-9));
      expect(clampToViewport(pulled, _portraitView, _viewRect), same(pulled));
      final elastic = clampToViewport(
        pulled,
        _portraitView,
        _photoRect,
        elastic: true,
      );
      expect(elastic.storage[13], greaterThan(-400));
      expect(elastic.storage[13], lessThan(-250));

      // A quarter turn of a photo filling a 400×300 viewport overflows
      // vertically and fits horizontally, centred: already in bounds.
      final turned = rotateAroundFocal(
        base: Matrix4.identity(),
        focal: const Offset(200, 150),
        radians: math.pi / 2,
      );
      expect(
        clampToViewport(
          turned,
          const Size(400, 300),
          Offset.zero & const Size(400, 300),
        ),
        same(turned),
      );
    });

    test('a pan clamped to a photo is in bounds for the viewport too', () {
      // Loosening the bound — the photo's image going away — moves
      // nothing: the photo's rect is centred in the viewport.
      final random = math.Random(7);
      for (var i = 0; i < 2000; i++) {
        final viewport = Size(
          100 + random.nextDouble() * 900,
          100 + random.nextDouble() * 900,
        );
        final photo = paintedContentRect(
          BoxFit.contain,
          Size(1 + random.nextDouble() * 4000, 1 + random.nextDouble() * 4000),
          viewport,
        );
        final scale = 0.2 + random.nextDouble() * 8;
        final m = Matrix4.identity()
          ..translateByDouble(
            (random.nextDouble() - 0.5) * 3000,
            (random.nextDouble() - 0.5) * 3000,
            0,
            1,
          )
          ..rotateZ(random.nextBool() ? 0 : random.nextDouble() * 2 * math.pi)
          ..scaleByDouble(scale, scale, 1, 1);
        final clamped = clampToViewport(m, viewport, photo);
        final loosened = clampToViewport(
          clamped,
          viewport,
          Offset.zero & viewport,
        );
        expect(loosened.storage[12], closeTo(clamped.storage[12], 1e-6));
        expect(loosened.storage[13], closeTo(clamped.storage[13], 1e-6));
      }
    });

    Matrix4 at(double scale, double tx, double ty) => Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);

    test('unclampFromViewport returns a matrix within the bounds as it is', () {
      final m = at(2, -200, -400);
      expect(unclampFromViewport(m, _portraitView, _photoRect), same(m));
    });

    test('unclampFromViewport is the inverse of the elastic clamp', () {
      for (final raw in [
        // Off the centre of the axis the photo fits.
        at(2, -200, -460),
        // Its left edge pulled past the viewport's.
        at(2, 90, -400),
        // Its right edge pulled past, and off the centre the other way.
        at(2, -530, -320),
      ]) {
        final shown = clampToViewport(
          raw,
          _portraitView,
          _photoRect,
          elastic: true,
        );
        expect(shown, isNot(raw));
        final pulled = unclampFromViewport(shown, _portraitView, _photoRect);
        expect(pulled.storage[12], closeTo(raw.storage[12], 1e-6));
        expect(pulled.storage[13], closeTo(raw.storage[13], 1e-6));
        // Clamped again, it stays where it is shown.
        final again = clampToViewport(
          pulled,
          _portraitView,
          _photoRect,
          elastic: true,
        );
        expect(again.storage[12], closeTo(shown.storage[12], 1e-6));
        expect(again.storage[13], closeTo(shown.storage[13], 1e-6));
      }
    });

    test('unclampFromViewport reads what lies further out than the band '
        'stretches as a finite pull', () {
      // Placed two viewports below the centre: no pull shows that much.
      final placed = at(2, -200, 1200);
      final pulled = unclampFromViewport(placed, _portraitView, _photoRect);
      expect(pulled.storage[12], -200);
      expect(pulled.storage[13].isFinite, isTrue);
      expect(pulled.storage[13], greaterThan(placed.storage[13]));
    });
  });

  group('ViewportImage', () {
    late ui.Image landscape;
    late ui.Image portrait;
    setUpAll(() async {
      landscape = await createTestImage(width: 4, height: 3);
      portrait = await createTestImage(width: 3, height: 4);
    });

    Widget host(ViewportController controller, Widget child) => Directionality(
      textDirection: TextDirection.ltr,
      child: ZoomableViewport(
        transformationController: controller,
        child: child,
      ),
    );

    Widget frame(ui.Image? image, {BoxFit? fit = BoxFit.contain}) =>
        RawImage(image: image, fit: fit);

    /// [top] over a placeholder that paints the portrait frame.
    Widget overPlaceholder(Widget top) => Stack(
      fit: StackFit.expand,
      children: [
        ViewportImage(placeholder: true, child: frame(portrait)),
        top,
      ],
    );

    testWidgets('bounds the pan by the frame its child paints', (tester) async {
      _setView(tester, _portraitView);
      final controller = ViewportController();
      addTearDown(controller.dispose);
      Future<Rect> boundOf(Widget child) async {
        await tester.pumpWidget(host(controller, child));
        return controller.contentRect;
      }

      expect(await boundOf(ViewportImage(child: frame(landscape))), _photoRect);
      // Under the Semantics an Image wraps its RawImage in.
      expect(
        await boundOf(
          ViewportImage(
            child: Semantics(image: true, label: '', child: frame(landscape)),
          ),
        ),
        _photoRect,
      );
      // In logical pixels, as it is painted.
      expect(
        await boundOf(
          ViewportImage(
            child: RawImage(image: landscape, scale: 2, fit: BoxFit.none),
          ),
        ),
        const Rect.fromLTWH(199, 399.25, 2, 1.5),
      );
      expect(
        await boundOf(
          ViewportImage(child: frame(landscape, fit: BoxFit.cover)),
        ),
        _viewRect,
      );
      // No frame yet: it paints nothing.
      expect(await boundOf(ViewportImage(child: frame(null))), _viewRect);
    });

    testWidgets('a placeholder bounds the pan only while no other image '
        'shows anything', (tester) async {
      _setView(tester, _portraitView);
      final controller = ViewportController();
      addTearDown(controller.dispose);
      Future<Rect> boundOf(Widget child) async {
        await tester.pumpWidget(host(controller, child));
        return controller.contentRect;
      }

      expect(
        await boundOf(overPlaceholder(ViewportImage(child: frame(null)))),
        _tallRect,
      );
      expect(
        await boundOf(overPlaceholder(ViewportImage(child: frame(landscape)))),
        _photoRect,
      );
      // Something without a frame to measure — an error widget, an HTML
      // element on the web — is not the placeholder's shape.
      expect(
        await boundOf(
          overPlaceholder(const ViewportImage(child: SizedBox.expand())),
        ),
        _viewRect,
      );
      // Nor is a fit left to the painter's default guessed.
      expect(
        await boundOf(
          overPlaceholder(ViewportImage(child: frame(landscape, fit: null))),
        ),
        _viewRect,
      );
      // Whichever attached first.
      expect(
        await boundOf(
          Stack(
            fit: StackFit.expand,
            children: [
              ViewportImage(child: frame(landscape)),
              ViewportImage(placeholder: true, child: frame(portrait)),
            ],
          ),
        ),
        _photoRect,
      );
      // An image that turns into a placeholder.
      expect(
        await boundOf(
          Stack(
            fit: StackFit.expand,
            children: [
              ViewportImage(placeholder: true, child: frame(landscape)),
              ViewportImage(placeholder: true, child: frame(portrait)),
            ],
          ),
        ),
        _photoRect,
      );
      expect(
        await boundOf(
          Stack(
            fit: StackFit.expand,
            children: [
              ViewportImage(placeholder: true, child: frame(landscape)),
              ViewportImage(child: frame(portrait)),
            ],
          ),
        ),
        _tallRect,
      );
    });

    testWidgets('a frame arriving after a zoom re-clamps silently, heard '
        'once after the frame; an equal frame tells nothing', (tester) async {
      _setView(tester, _portraitView);
      final controller = ViewportController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        host(controller, ViewportImage(child: frame(null))),
      );
      controller.value = Matrix4.identity()
        ..translateByDouble(-200, -250, 0, 1)
        ..scaleByDouble(2, 2, 1, 1);
      var moved = 0;
      controller.addListener(() => moved++);
      var geometry = 0;
      controller.geometryListenable.addListener(() => geometry++);

      await tester.pumpWidget(
        host(controller, ViewportImage(child: frame(landscape))),
      );
      expect(controller.value.storage[13], closeTo(-400, 1e-9));
      expect(controller.contentRect, _photoRect);
      expect(moved, 1);
      expect(geometry, 1);

      // The next frame of an animated image.
      final next = await tester.runAsync(
        () => createTestImage(width: 4, height: 3),
      );
      await tester.pumpWidget(
        host(controller, ViewportImage(child: frame(next))),
      );
      expect(moved, 1);
      expect(geometry, 1);
    });

    testWidgets('a frame arriving mid-gesture waits for the release', (
      tester,
    ) async {
      _setView(tester, _portraitView);
      final controller = ViewportController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        host(controller, ViewportImage(child: frame(null))),
      );
      controller.value = scaleAroundFocal(
        focal: const Offset(200, 400),
        scale: 2,
      );
      await tester.pump();

      final gesture = await tester.startGesture(const Offset(200, 400));
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 60));
      await tester.pump();
      final ty = controller.value.storage[13];

      await tester.pumpWidget(
        host(controller, ViewportImage(child: frame(landscape))),
      );
      expect(controller.value.storage[13], ty);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.value.storage[13], closeTo(-400, 0.5));
    });

    testWidgets('bounds the viewport it is under, as it moves in and out', (
      tester,
    ) async {
      _setView(tester, _portraitView);
      final controller = ViewportController();
      addTearDown(controller.dispose);
      final image = ViewportImage(key: GlobalKey(), child: frame(landscape));
      Widget tree(Widget inside, [Widget? outside]) => Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ZoomableViewport(
              transformationController: controller,
              child: inside,
            ),
            ?outside,
          ],
        ),
      );

      await tester.pumpWidget(tree(image));
      expect(controller.contentRect, _photoRect);
      // Deeper under the same viewport.
      await tester.pumpWidget(
        tree(Padding(padding: EdgeInsets.zero, child: image)),
      );
      expect(controller.contentRect, _photoRect);
      // Out from under it, as a Hero shuttle flies it.
      await tester.pumpWidget(tree(const SizedBox.expand(), image));
      expect(tester.takeException(), isNull);
      expect(controller.contentRect, _viewRect);
      await tester.pumpWidget(tree(image));
      expect(controller.contentRect, _photoRect);
      // Gone, and gone with its viewport.
      await tester.pumpWidget(tree(const SizedBox.expand()));
      expect(controller.contentRect, _viewRect);
      await tester.pumpWidget(tree(image));
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });

    testWidgets('an image a layout builder below the viewport adds bounds in '
        'that frame; one it removes, in the next', (tester) async {
      _setView(tester, _portraitView);
      final controller = ViewportController();
      addTearDown(controller.dispose);
      final shown = ValueNotifier(false);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        host(
          controller,
          LayoutBuilder(
            builder: (_, _) => ValueListenableBuilder<bool>(
              valueListenable: shown,
              builder: (_, shown, _) => shown
                  ? ViewportImage(child: frame(landscape))
                  : const SizedBox.expand(),
            ),
          ),
        ),
      );
      expect(controller.contentRect, _viewRect);

      // The layout builder lays out on its own: the viewport is not laid
      // out, and cannot be marked for it.
      shown.value = true;
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(controller.contentRect, _photoRect);

      shown.value = false;
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(controller.contentRect, _photoRect);
      await tester.pump();
      expect(controller.contentRect, _viewRect);
    });

    testWidgets('an image a layout builder below the viewport swaps as the '
        'viewport resizes', (tester) async {
      _setView(tester, _portraitView);
      final controller = ViewportController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        host(
          controller,
          LayoutBuilder(
            builder: (_, constraints) => constraints.maxWidth > 500
                ? ViewportImage(child: frame(portrait))
                : Padding(
                    padding: EdgeInsets.zero,
                    child: ViewportImage(child: frame(landscape)),
                  ),
          ),
        ),
      );
      expect(controller.contentRect, _photoRect);

      _setView(tester, const Size(800, 400));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(controller.contentRect, const Rect.fromLTWH(250, 0, 300, 400));
    });
  });

  group('ViewfinderImage.panBoundary', () {
    testWidgets('image (default): the letterbox never pans into view', (
      tester,
    ) async {
      _setView(tester, _portraitView);
      final c = ViewfinderImageController();
      await tester.pumpWidget(
        TestApp(
          home: _viewer(image: landscapeImage(), controller: c),
        ),
      );
      // A decoded photo bounds the pan from the frame that first shows it.
      expect(_bound(tester), _photoRect);
      await settleImages(tester);
      expect(tester.takeException(), isNull);

      c.jumpToScale(2);
      await tester.pump();
      expect(c.contentFits, isFalse);
      expect(c.canSwipeToward(AxisDirection.up), isTrue);
      expect(c.canSwipeToward(AxisDirection.down), isTrue);
      expect(c.canSwipeToward(AxisDirection.left), isFalse);
      expect(c.canSwipeToward(AxisDirection.right), isFalse);

      await tester.drag(find.byType(ZoomableViewport), const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(_ty(c), closeTo(-400, 0.5));

      await tester.drag(find.byType(ZoomableViewport), const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect(_tx(c), inInclusiveRange(-400.5, -250));
    });

    testWidgets('viewport: the canvas bounds the pan, as before', (
      tester,
    ) async {
      _setView(tester, _portraitView);
      final c = ViewfinderImageController();
      await tester.pumpWidget(
        TestApp(
          home: _viewer(
            image: landscapeImage(),
            thumbImage: portraitImage(),
            controller: c,
            panBoundary: ViewfinderPanBoundary.viewport,
          ),
        ),
      );
      await settleImages(tester);
      expect(_bound(tester), _viewRect);

      c.jumpToScale(2);
      await tester.pump();
      expect(c.canSwipeToward(AxisDirection.up), isFalse);
      expect(c.canSwipeToward(AxisDirection.down), isFalse);

      await tester.drag(find.byType(ZoomableViewport), const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(_ty(c), greaterThan(-300));
    });

    for (final mode in ViewfinderPanBoundary.values) {
      testWidgets('gallery hands a swipe over at the ${mode.name} edge', (
        tester,
      ) async {
        _setView(tester, const Size(800, 400));
        final vc = ViewfinderController();
        addTearDown(vc.dispose);
        await tester.pumpWidget(
          TestApp(
            home: Viewfinder(
              itemCount: 2,
              controller: vc,
              panBoundary: mode,
              itemBuilder: (_, _) => ViewfinderItem(image: portraitImage()),
            ),
          ),
        );
        await settleImages(tester);

        // 2.5×: the portrait photo spans x 25..775 and fits horizontally;
        // the canvas spans -600..1400.
        await _doubleTapAt(tester, const Offset(400, 200));
        await tester.fling(
          find.byType(Viewfinder),
          const Offset(-300, 0),
          1000,
        );
        await tester.pumpAndSettle();
        expect(vc.currentIndex, mode == ViewfinderPanBoundary.image ? 1 : 0);
      });
    }

    testWidgets('the photo arriving after a zoom re-clamps the pan', (
      tester,
    ) async {
      _setView(tester, _portraitView);
      final c = ViewfinderImageController();
      final image = DeferredImageProvider(landscape: true);
      await tester.pumpWidget(
        TestApp(
          home: _viewer(image: image, controller: c),
        ),
      );
      await tester.pump();
      c.jumpToScale(2);
      await tester.pump();
      await tester.drag(find.byType(ZoomableViewport), const Offset(0, 200));
      await tester.pumpAndSettle();
      // Nothing painted yet: the viewport bounds the pan.
      expect(_ty(c), greaterThan(-300));
      expect(c.canSwipeToward(AxisDirection.down), isFalse);

      var notified = 0;
      c.addListener(() => notified++);
      await _resolve(tester, image);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_ty(c), closeTo(-400, 0.5));
      expect(_tx(c), closeTo(-200, 0.5));
      expect(c.canSwipeToward(AxisDirection.down), isTrue);
      expect(notified, greaterThan(0));
    });

    testWidgets('the thumb bounds the pan until the photo has a frame', (
      tester,
    ) async {
      _setView(tester, _portraitView);
      final c = ViewfinderImageController();
      final image = DeferredImageProvider(landscape: true);
      await tester.pumpWidget(
        TestApp(
          home: _viewer(
            image: image,
            thumbImage: portraitImage(),
            controller: c,
          ),
        ),
      );
      expect(_bound(tester), _tallRect);
      c.jumpToScale(2);
      await tester.pump();
      // The portrait thumb at 2× spans y -133..933: no room to swipe.
      expect(c.canSwipeToward(AxisDirection.up), isFalse);

      await _resolve(tester, image);
      await tester.pump();
      expect(_bound(tester), _photoRect);
      expect(c.canSwipeToward(AxisDirection.up), isTrue);
      expect(_ty(c), closeTo(-400, 0.5));
    });

    testWidgets('a thumb removed while the photo loads no longer bounds', (
      tester,
    ) async {
      _setView(tester, _portraitView);
      final thumb = ValueNotifier<ImageProvider?>(portraitImage());
      addTearDown(thumb.dispose);
      await tester.pumpWidget(
        TestApp(
          home: ValueListenableBuilder<ImageProvider?>(
            valueListenable: thumb,
            builder: (_, thumb, _) =>
                _viewer(image: DeferredImageProvider(), thumbImage: thumb),
          ),
        ),
      );
      expect(_bound(tester), _tallRect);
      thumb.value = null;
      await tester.pump();
      expect(_bound(tester), _viewRect);
    });

    for (final gapless in [true, false]) {
      testWidgets('a swap to a loading photo '
          '${gapless ? 'keeps' : 'drops'} the previous bound', (tester) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        final current = ValueNotifier<ImageProvider>(landscapeImage('a'));
        addTearDown(current.dispose);
        await tester.pumpWidget(
          _swappable(current, c, gaplessPlayback: gapless),
        );
        await settleImages(tester);

        current.value = DeferredImageProvider();
        await tester.pump();
        expect(_bound(tester), gapless ? _photoRect : _viewRect);
        c.jumpToScale(2);
        await tester.pump();
        expect(c.canSwipeToward(AxisDirection.up), gapless);
      });
    }

    testWidgets('a swap to a decoded photo of another shape takes its bound', (
      tester,
    ) async {
      _setView(tester, _portraitView);
      final c = ViewfinderImageController();
      final current = ValueNotifier<ImageProvider>(landscapeImage('a'));
      addTearDown(current.dispose);
      await tester.pumpWidget(_swappable(current, c));
      await settleImages(tester);
      c.jumpToScale(2);
      await tester.pump();
      expect(c.canSwipeToward(AxisDirection.up), isTrue);

      current.value = portraitImage('b');
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_bound(tester), _tallRect);
      c.jumpToScale(2);
      await tester.pump();
      expect(c.canSwipeToward(AxisDirection.up), isFalse);
    });

    testWidgets('switching the initial scale to cover moves the bound to '
        'the cover rect', (tester) async {
      _setView(tester, _portraitView);
      final c = ViewfinderImageController();
      final scale = ValueNotifier<ViewfinderInitialScale>(
        const ViewfinderInitialScale.contain(),
      );
      addTearDown(scale.dispose);
      await tester.pumpWidget(
        TestApp(
          home: ValueListenableBuilder<ViewfinderInitialScale>(
            valueListenable: scale,
            builder: (_, initialScale, _) => _viewer(
              image: landscapeImage(),
              controller: c,
              initialScale: initialScale,
            ),
          ),
        ),
      );
      await settleImages(tester);
      c.jumpToScale(2);
      await tester.pump();
      expect(c.canSwipeToward(AxisDirection.up), isTrue);

      scale.value = const ViewfinderInitialScale.cover();
      await tester.pump();
      c.jumpToScale(2);
      await tester.pump();
      // The cover rect is the whole viewport: no room was left vertically.
      expect(c.canSwipeToward(AxisDirection.up), isFalse);
    });

    for (final thumb in [false, true]) {
      testWidgets('an error widget in the photo\'s place falls back to the '
          'viewport${thumb ? ", not the thumb's shape" : ''}', (tester) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        await tester.pumpWidget(
          TestApp(
            home: _viewer(
              image: _FailingImageProvider(),
              thumbImage: thumb ? landscapeImage() : null,
              controller: c,
              errorBuilder: (_, _, _) => const SizedBox.expand(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(_bound(tester), _viewRect);

        c.jumpToScale(2);
        await tester.pump();
        expect(c.canSwipeToward(AxisDirection.up), isFalse);
      });
    }

    testWidgets('a failed load nothing is shown for leaves the thumb '
        'bounding', (tester) async {
      _setView(tester, _portraitView);
      await tester.pumpWidget(
        TestApp(
          home: _viewer(
            image: _FailingImageProvider(),
            thumbImage: landscapeImage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // No errorBuilder: the error is the app's to hear.
      expect(tester.takeException(), isStateError);
      expect(_bound(tester), _photoRect);
    });

    testWidgets('an error after a frame falls back to the viewport, until '
        'the Image paints the frame again', (tester) async {
      _setView(tester, _portraitView);
      final image = _PushedImageProvider();
      await tester.pumpWidget(
        TestApp(
          home: _viewer(
            image: image,
            errorBuilder: (_, _, _) => const SizedBox.expand(),
            loadingBuilder: (_, child, _) => child,
          ),
        ),
      );
      final frame = await tester.runAsync(
        () => createTestImage(width: 4, height: 3),
      );
      image.completer.frame(frame!);
      await tester.pump();
      expect(_bound(tester), _photoRect);

      image.completer.reportError(exception: StateError('later'));
      await tester.pump();
      expect(_bound(tester), _viewRect);

      // More data makes an Image forget its error.
      image.completer.chunk();
      await tester.pump();
      expect(_bound(tester), _photoRect);
    });

    testWidgets('a loadingBuilder showing something else leaves the thumb '
        'bounding; one showing the photo, the photo', (tester) async {
      _setView(tester, _portraitView);
      final shown = ValueNotifier(false);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        TestApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: shown,
            builder: (_, shown, _) => _viewer(
              image: landscapeImage(),
              thumbImage: portraitImage(),
              loadingBuilder: (_, child, _) =>
                  shown ? child : const SizedBox.expand(),
            ),
          ),
        ),
      );
      expect(_bound(tester), _tallRect);
      shown.value = true;
      await tester.pump();
      expect(_bound(tester), _photoRect);
      // The photo's image going away is applied by the next frame.
      shown.value = false;
      await tester.pump();
      await tester.pump();
      expect(_bound(tester), _tallRect);
    });

    testWidgets('a loadingBuilder that builds the photo during layout', (
      tester,
    ) async {
      _setView(tester, _portraitView);
      final image = DeferredImageProvider(landscape: true);
      await tester.pumpWidget(
        TestApp(
          home: _viewer(
            image: image,
            thumbImage: portraitImage(),
            loadingBuilder: (_, child, _) =>
                LayoutBuilder(builder: (_, _) => child),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(_bound(tester), _tallRect);

      await _resolve(tester, image);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_bound(tester), _photoRect);

      _setView(tester, const Size(800, 400));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        _bound(tester),
        const Rect.fromLTRB(400 - 800 / 3, 0, 400 + 800 / 3, 400),
      );
    });

    testWidgets('a viewer built during layout follows its photo and a '
        'resize', (tester) async {
      _setView(tester, _portraitView);
      final image = DeferredImageProvider(landscape: true);
      await tester.pumpWidget(
        TestApp(
          home: LayoutBuilder(
            builder: (_, _) =>
                _viewer(image: image, thumbImage: portraitImage()),
          ),
        ),
      );
      expect(_bound(tester), _tallRect);
      await _resolve(tester, image);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_bound(tester), _photoRect);

      _setView(tester, const Size(800, 400));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        _bound(tester),
        const Rect.fromLTRB(400 - 800 / 3, 0, 400 + 800 / 3, 400),
      );
    });

    testWidgets('a viewer moved in the tree keeps its bound', (tester) async {
      _setView(tester, _portraitView);
      final viewer = _viewer(
        key: GlobalKey(),
        image: landscapeImage(),
        thumbImage: portraitImage(),
      );
      await tester.pumpWidget(TestApp(home: viewer));
      expect(_bound(tester), _photoRect);
      await tester.pumpWidget(
        TestApp(
          home: Padding(padding: EdgeInsets.zero, child: viewer),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(_bound(tester), _photoRect);
    });

    testWidgets('cover pages pan the same under both boundaries', (
      tester,
    ) async {
      _setView(tester, _portraitView);
      final settled = <double>[];
      for (final mode in ViewfinderPanBoundary.values) {
        await tester.pumpWidget(const SizedBox());
        final c = ViewfinderImageController();
        await tester.pumpWidget(
          TestApp(
            home: _viewer(
              image: landscapeImage(),
              controller: c,
              panBoundary: mode,
              initialScale: const ViewfinderInitialScale.cover(),
            ),
          ),
        );
        await settleImages(tester);
        c.jumpToScale(2);
        await tester.pump();
        await tester.drag(find.byType(ZoomableViewport), const Offset(0, 200));
        await tester.pumpAndSettle();
        settled.add(_ty(c));
      }
      expect(settled[0], closeTo(settled[1], 0.01));
      expect(settled[0], greaterThan(-300));
    });

    testWidgets('.child viewers pan within the viewport', (tester) async {
      _setView(tester, _portraitView);
      final c = ViewfinderImageController();
      await tester.pumpWidget(
        TestApp(
          home: ViewfinderImage.child(
            contentKey: 'card',
            controller: c,
            child: const SizedBox.expand(),
          ),
        ),
      );
      c.jumpToScale(2);
      await tester.pump();
      await tester.drag(find.byType(ZoomableViewport), const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(_ty(c), greaterThan(-300));

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        TestApp(
          home: Viewfinder(
            itemCount: 1,
            itemBuilder: (_, _) => const ViewfinderItem.child(
              contentKey: 'card',
              child: SizedBox.expand(),
            ),
          ),
        ),
      );
      await _doubleTapAt(tester, const Offset(200, 400));
      await tester.drag(find.byType(ZoomableViewport), const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(_pageTransform(tester).storage[13], greaterThan(-550));
    });

    testWidgets('Viewfinder, .images and .single forward panBoundary', (
      tester,
    ) async {
      _setView(tester, _portraitView);
      ViewfinderPanBoundary pageBoundary() => tester
          .widget<ViewfinderProviderImage>(find.byType(ViewfinderProviderImage))
          .panBoundary;

      final galleries = <(Widget, ViewfinderPanBoundary)>[
        (
          Viewfinder(
            itemCount: 1,
            itemBuilder: (_, _) => ViewfinderItem(image: landscapeImage()),
          ),
          ViewfinderPanBoundary.image,
        ),
        (
          Viewfinder(
            itemCount: 1,
            panBoundary: ViewfinderPanBoundary.viewport,
            itemBuilder: (_, _) => ViewfinderItem(image: landscapeImage()),
          ),
          ViewfinderPanBoundary.viewport,
        ),
        (
          Viewfinder.images([
            landscapeImage(),
          ], panBoundary: ViewfinderPanBoundary.viewport),
          ViewfinderPanBoundary.viewport,
        ),
        (
          Viewfinder.single(
            image: landscapeImage(),
            panBoundary: ViewfinderPanBoundary.viewport,
          ),
          ViewfinderPanBoundary.viewport,
        ),
      ];
      for (final (gallery, expected) in galleries) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(TestApp(home: gallery));
        expect(pageBoundary(), expected);
      }
    });

    for (final mode in ViewfinderPanBoundary.values) {
      testWidgets('a double-tap in the letterbox under ${mode.name}', (
        tester,
      ) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        await tester.pumpWidget(
          TestApp(
            home: _viewer(
              image: landscapeImage(),
              controller: c,
              panBoundary: mode,
            ),
          ),
        );
        await settleImages(tester);

        await _doubleTapAt(tester, const Offset(200, 100));
        expect(c.scale, closeTo(2.5, 0.01));
        if (mode == ViewfinderPanBoundary.image) {
          expect(_tx(c), closeTo(-300, 0.5));
          expect(_ty(c), closeTo(-600, 0.5));
        } else {
          expect(_ty(c), closeTo(-150, 0.5));
        }
      });

      testWidgets('jumpToScale with a letterbox focal under ${mode.name}', (
        tester,
      ) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        await tester.pumpWidget(
          TestApp(
            home: _viewer(
              image: landscapeImage(),
              controller: c,
              panBoundary: mode,
            ),
          ),
        );
        await settleImages(tester);

        c.jumpToScale(2, focal: const Offset(200, 100));
        await tester.pump();
        if (mode == ViewfinderPanBoundary.image) {
          expect(_ty(c), closeTo(-400, 0.5));
          expect(_tx(c), closeTo(-200, 0.5));
        } else {
          expect(_ty(c), closeTo(-100, 0.5));
        }
      });
    }

    testWidgets('switching the boundary at runtime moves the bound', (
      tester,
    ) async {
      _setView(tester, _portraitView);
      final c = ViewfinderImageController();
      final mode = ValueNotifier(ViewfinderPanBoundary.image);
      addTearDown(mode.dispose);
      await tester.pumpWidget(
        TestApp(
          home: ValueListenableBuilder<ViewfinderPanBoundary>(
            valueListenable: mode,
            builder: (_, panBoundary, _) => _viewer(
              image: landscapeImage(),
              thumbImage: portraitImage(),
              controller: c,
              panBoundary: panBoundary,
            ),
          ),
        ),
      );
      await settleImages(tester);
      c.jumpToScale(2);
      await tester.pump();
      final zoomed = c.currentTransform.clone();

      // The images going away is applied by the next frame, and moves
      // nothing: the viewport's bound is the looser one.
      mode.value = ViewfinderPanBoundary.viewport;
      await tester.pump();
      await tester.pump();
      expect(_bound(tester), _viewRect);
      expect(c.canSwipeToward(AxisDirection.up), isFalse);
      expect(c.currentTransform, zoomed);

      mode.value = ViewfinderPanBoundary.image;
      await tester.pump();
      expect(_bound(tester), _photoRect);
      expect(c.canSwipeToward(AxisDirection.up), isTrue);
    });

    testWidgets('a cover page lands a scale target the same under both '
        'boundaries', (tester) async {
      _setView(tester, _portraitView);
      final landed = <Matrix4>[];
      for (final mode in ViewfinderPanBoundary.values) {
        await tester.pumpWidget(const SizedBox());
        final c = ViewfinderImageController();
        await tester.pumpWidget(
          TestApp(
            home: _viewer(
              image: landscapeImage(),
              controller: c,
              panBoundary: mode,
              initialScale: const ViewfinderInitialScale.cover(),
              minScale: 0.5,
            ),
          ),
        );
        await settleImages(tester);
        c.jumpToScale(0.5, focal: const Offset(50, 100));
        await tester.pump();
        landed.add(c.currentTransform.clone());
      }
      expect(landed[0], landed[1]);
    });

    testWidgets('a quarter turn of a photo filling its box overflows the '
        'other way', (tester) async {
      _setView(tester, const Size(400, 300));
      final c = ViewfinderImageController();
      await tester.pumpWidget(
        TestApp(
          home: _viewer(image: landscapeImage(), controller: c),
        ),
      );
      await settleImages(tester);

      c.jumpToRotation(math.pi / 2);
      await tester.pumpAndSettle();
      expect(c.scaleState, ViewfinderScaleState.initial);
      expect(c.contentFits, isFalse);
      expect(c.canSwipe(Axis.vertical), isFalse);
      expect(c.canSwipe(Axis.horizontal), isTrue);
    });

    testWidgets('a ResizeImage-wrapped page (decodeSizeMultiplier) is '
        'bounded by its photo', (tester) async {
      _setView(tester, _portraitView);
      await tester.pumpWidget(
        TestApp(
          home: Viewfinder(
            itemCount: 1,
            decodeSizeMultiplier: 2,
            itemBuilder: (_, _) => ViewfinderItem(image: landscapeImage()),
          ),
        ),
      );
      await settleImages(tester);

      await _doubleTapAt(tester, const Offset(200, 400));
      await tester.drag(find.byType(ZoomableViewport), const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(_pageTransform(tester).storage[13], closeTo(-600, 0.5));
    });

    group('in a Hero flight', () {
      Future<void> pushAndPop(
        WidgetTester tester, {
        HeroFlightShuttleBuilder? shuttle,
      }) async {
        _setView(tester, _portraitView);
        final navigator = GlobalKey<NavigatorState>();
        final c = ViewfinderImageController();
        await tester.pumpWidget(
          TestApp(
            navigatorKey: navigator,
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 100,
                height: 100,
                child: Hero(
                  tag: 'photo',
                  child: Image(image: landscapeImage(), fit: BoxFit.cover),
                ),
              ),
            ),
          ),
        );
        unawaited(
          navigator.currentState!.push(
            TestPageRoute<void>(
              builder: (_) => _viewer(
                image: landscapeImage(),
                thumbImage: portraitImage(),
                controller: c,
                hero: ViewfinderHero('photo', flightShuttleBuilder: shuttle),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // Landed: the viewer's images are back under its viewport.
        expect(_bound(tester), _photoRect);
        c.jumpToScale(2);
        await tester.pump();
        expect(c.canSwipeToward(AxisDirection.up), isTrue);
        c.jumpToInitial();
        await tester.pump();

        navigator.currentState!.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      testWidgets('the viewer lands bounded by its photo', (tester) async {
        await pushAndPop(tester);
      });

      testWidgets('a shuttle that flies the viewer\'s images, under no '
          'viewport', (tester) async {
        var flown = 0;
        await pushAndPop(
          tester,
          shuttle: (_, _, direction, from, to) {
            flown++;
            final viewer = direction == HeroFlightDirection.push ? to : from;
            return (viewer.widget as Hero).child;
          },
        );
        expect(flown, greaterThan(0));
      });
    });
  });

  group('settling into the bounds', () {
    Widget child(ViewfinderImageController c, {double maxScale = 8}) => TestApp(
      home: ViewfinderImage.child(
        contentKey: 'card',
        controller: c,
        maxScale: maxScale,
        child: const SizedBox.expand(),
      ),
    );

    /// Pulls a 2x viewer 600px down from (200, 100) and lets go: an
    /// over-pan past the top edge, on its way back.
    Future<void> overPanAndRelease(WidgetTester tester) async {
      final gesture = await tester.startGesture(const Offset(200, 100));
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 560));
      await tester.pump();
      await gesture.up();
      await tester.pump();
    }

    /// A double tap at [position], its zoom left running.
    Future<void> doubleTapAt(WidgetTester tester, Offset position) async {
      await tester.tapAt(position);
      await tester.pump(kDoubleTapMinTime);
      await tester.tapAt(position);
    }

    group('bounds that change under an animation', () {
      testWidgets('a snap-back the photo arrives under settles on the photo', (
        tester,
      ) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        final image = DeferredImageProvider(landscape: true);
        await tester.pumpWidget(
          TestApp(
            home: _viewer(image: image, controller: c),
          ),
        );
        await tester.pump();
        c.jumpToScale(2);
        await tester.pump();
        await overPanAndRelease(tester);
        await tester.pump(const Duration(milliseconds: 100));
        expect(_pageController(tester).isAnimating, isTrue);

        await _resolve(tester, image);
        await tester.pump();
        expect(_bound(tester), _photoRect);
        await tester.pumpAndSettle();
        expect(_tx(c), closeTo(-200, 0.5));
        expect(_ty(c), closeTo(-400, 0.5));
      });

      testWidgets('a double-tap zoom on a thumb of another shape settles on '
          'the photo', (tester) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        final image = DeferredImageProvider(landscape: true);
        await tester.pumpWidget(
          TestApp(
            home: _viewer(
              image: image,
              thumbImage: memoryImage('thumb'),
              controller: c,
            ),
          ),
        );
        await tester.pump();
        await doubleTapAt(tester, const Offset(200, 150));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        await _resolve(tester, image);
        await tester.pump();
        await tester.pumpAndSettle();
        expect(c.scale, closeTo(2.5, 0.001));
        expect(_tx(c), closeTo(-300, 0.5));
        // 750px of photo in 800px of viewport: centred, y 25..775.
        expect(_ty(c), closeTo(-600, 0.5));
      });

      testWidgets('the photo arriving on the first frame of a zoom', (
        tester,
      ) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        final image = DeferredImageProvider(landscape: true);
        await tester.pumpWidget(
          TestApp(
            home: _viewer(
              image: image,
              thumbImage: memoryImage('thumb'),
              controller: c,
            ),
          ),
        );
        await tester.pump();
        await doubleTapAt(tester, const Offset(200, 150));
        await _resolve(tester, image);
        await tester.pump();
        expect(c.scale, closeTo(1, 0.001));
        await tester.pumpAndSettle();
        expect(_ty(c), closeTo(-600, 0.5));
      });

      testWidgets('a free placement lands the same animated or not', (
        tester,
      ) async {
        _setView(tester, _portraitView);
        final placed = Matrix4.identity()
          ..translateByDouble(-200, -100, 0, 1)
          ..scaleByDouble(2, 2, 1, 1);
        final landed = <double>[];
        for (final animate in [false, true]) {
          await tester.pumpWidget(const SizedBox());
          final c = ViewfinderImageController();
          final image = DeferredImageProvider(landscape: true);
          await tester.pumpWidget(
            TestApp(
              home: _viewer(image: image, controller: c),
            ),
          );
          await tester.pump();
          if (animate) {
            c.animateToTransform(placed);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
          } else {
            c.jumpToTransform(placed);
            await tester.pump();
          }
          await _resolve(tester, image);
          await tester.pump();
          await tester.pumpAndSettle();
          landed.add(_ty(c));
        }
        expect(landed[0], closeTo(-400, 0.5));
        expect(landed[1], closeTo(-400, 0.5));
      });

      testWidgets('a free placement lands where it was aimed when the bounds '
          'hold', (tester) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        await tester.pumpWidget(
          TestApp(
            home: _viewer(image: landscapeImage(), controller: c),
          ),
        );
        await settleImages(tester);
        c.animateToTransform(
          Matrix4.identity()
            ..translateByDouble(-200, -100, 0, 1)
            ..scaleByDouble(2, 2, 1, 1),
        );
        await tester.pumpAndSettle();
        expect(_ty(c), closeTo(-100, 0.5));
      });

      testWidgets('a zoom the viewport resizes under settles in the new one', (
        tester,
      ) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        await tester.pumpWidget(child(c));
        c.animateToScale(2, focal: const Offset(400, 800));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        _setView(tester, const Size(800, 400));
        await tester.pump();
        await tester.pumpAndSettle();
        // 1600x800 of content in 800x400: y -400..400.
        expect(_tx(c), closeTo(-400, 0.5));
        expect(_ty(c), closeTo(-400, 0.5));
      });
    });

    group('a gesture that lets go', () {
      testWidgets('a double-tap-drag the photo arrives under settles on it', (
        tester,
      ) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        final image = DeferredImageProvider(landscape: true);
        await tester.pumpWidget(
          TestApp(
            home: _viewer(image: image, controller: c),
          ),
        );
        await tester.pump();
        await tester.tapAt(const Offset(200, 100));
        await tester.pump(kDoubleTapMinTime);
        final gesture = await tester.startGesture(const Offset(200, 100));
        await gesture.moveBy(const Offset(0, -30));
        await tester.pump();
        await gesture.moveBy(const Offset(0, -120));
        await tester.pump();
        expect(c.scale, closeTo(2, 0.001));

        await _resolve(tester, image);
        await tester.pump();
        // The finger holds it where it is.
        expect(_ty(c), closeTo(-100, 0.5));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(_ty(c), closeTo(-400, 0.5));
      });

      testWidgets('a double-tap-drag begun on an over-pan settles it', (
        tester,
      ) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        await tester.pumpWidget(child(c));
        c.jumpToScale(2);
        await tester.pump();
        await overPanAndRelease(tester);

        // Sideways: the scale does not change, the snap-back is stopped.
        await tester.tapAt(const Offset(200, 400));
        await tester.pump(kDoubleTapMinTime);
        final gesture = await tester.startGesture(const Offset(200, 400));
        await gesture.moveBy(const Offset(30, 0));
        await tester.pump();
        expect(_pageController(tester).isAnimating, isFalse);
        expect(_ty(c), greaterThan(20));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(_ty(c), closeTo(0, 0.5));
      });

      testWidgets('a wheel event that changes nothing leaves a snap-back '
          'running', (tester) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        await tester.pumpWidget(child(c, maxScale: 2));
        c.jumpToScale(2);
        await tester.pump();
        await overPanAndRelease(tester);
        await tester.pump(const Duration(milliseconds: 40));

        // Zooming in at the largest scale.
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        pointer.hover(const Offset(200, 400));
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -50)));
        await tester.pump();
        expect(_pageController(tester).isAnimating, isTrue);
        await tester.pumpAndSettle();
        expect(_ty(c), closeTo(0, 0.5));
      });
    });

    group('a fling let go out of bounds', () {
      testWidgets('a diagonal fling springs the axis the photo fits back as '
          'the other glides', (tester) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        await tester.pumpWidget(
          TestApp(
            home: _viewer(image: landscapeImage(), controller: c),
          ),
        );
        await settleImages(tester);
        c.jumpToScale(2);
        await tester.pump();

        await tester.fling(
          find.byType(ZoomableViewport),
          const Offset(-100, -100),
          1500,
        );
        // Let go off the centre, by the give of the pull.
        final released = _ty(c);
        expect(released, lessThan(-420));
        await tester.pump();
        // The fling takes over where the finger left it.
        expect(_ty(c), closeTo(released, 0.01));
        final x0 = _tx(c);
        await tester.pump(const Duration(milliseconds: 50));
        expect(_tx(c), lessThan(x0));
        expect(_ty(c), greaterThan(released + 10));
        await tester.pump(const Duration(milliseconds: 200));
        // Centred again, while the glide goes on.
        expect(_ty(c), closeTo(-400, 0.5));
        expect(_pageController(tester).isAnimating, isTrue);
        final x1 = _tx(c);
        await tester.pump(const Duration(milliseconds: 50));
        expect(_tx(c), lessThan(x1));
        await tester.pumpAndSettle();
        expect(_ty(c), closeTo(-400, 0.5));
      });

      testWidgets('a fling let go past an edge springs back from there', (
        tester,
      ) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        await tester.pumpWidget(child(c));
        // 2x with the content's top edge on the viewport's: ty = 0.
        c.jumpToScale(2, focal: const Offset(200, 0));
        await tester.pump();

        await tester.fling(
          find.byType(ZoomableViewport),
          const Offset(0, 200),
          2000,
        );
        final released = _ty(c);
        expect(released, greaterThan(50));
        await tester.pump();
        expect(_ty(c), closeTo(released, 0.01));
        var last = released;
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(_ty(c), lessThan(last));
          last = _ty(c);
        }
        await tester.pump(const Duration(milliseconds: 100));
        expect(_ty(c), closeTo(0, 0.5));
        await tester.pumpAndSettle();
        expect(_ty(c), closeTo(0, 0.5));
      });
    });

    group('taking hold of content that shows a give', () {
      testWidgets('a second stroke holds a photo springing back to its '
          'centre where it is', (tester) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        await tester.pumpWidget(
          TestApp(
            home: _viewer(image: landscapeImage(), controller: c),
          ),
        );
        await settleImages(tester);
        c.jumpToScale(2);
        await tester.pump();

        final first = await tester.startGesture(const Offset(300, 500));
        await first.moveBy(const Offset(-40, -40));
        await tester.pump();
        await first.moveBy(const Offset(-60, -60));
        await tester.pump();
        await first.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        final held = _ty(c);
        expect(held, lessThan(-410));

        // Sideways: the hand adds nothing along the axis the photo fits.
        final second = await tester.startGesture(const Offset(300, 500));
        await second.moveBy(const Offset(-40, 0));
        await tester.pump();
        expect(_ty(c), closeTo(held, 0.01));
        // It still gives as a band does.
        await second.moveBy(const Offset(0, -100));
        await tester.pump();
        expect(_ty(c), lessThan(held - 20));
        expect(_ty(c), greaterThan(held - 100));
        await second.up();
        await tester.pumpAndSettle();
        expect(_ty(c), closeTo(-400, 0.5));
      });

      testWidgets('a second stroke holds an over-pan past an edge where it '
          'is', (tester) async {
        _setView(tester, _portraitView);
        final c = ViewfinderImageController();
        await tester.pumpWidget(child(c));
        c.jumpToScale(2);
        await tester.pump();
        await overPanAndRelease(tester);
        await tester.pump(const Duration(milliseconds: 40));
        final held = _ty(c);
        expect(held, greaterThan(20));

        final second = await tester.startGesture(const Offset(200, 400));
        await second.moveBy(const Offset(-40, 0));
        await tester.pump();
        expect(_ty(c), closeTo(held, 0.01));
        await second.up();
        await tester.pumpAndSettle();
        expect(_ty(c), closeTo(0, 0.5));
      });
    });

    group('a scale target', () {
      Future<ViewfinderImageController> viewer(
        WidgetTester tester, {
        required Size view,
        ViewfinderPanBoundary boundary = ViewfinderPanBoundary.image,
        ViewfinderInitialScale initialScale =
            const ViewfinderInitialScale.contain(),
        double minScale = 1,
        bool asChild = false,
      }) async {
        _setView(tester, view);
        await tester.pumpWidget(const SizedBox());
        final c = ViewfinderImageController();
        await tester.pumpWidget(
          TestApp(
            home: asChild
                ? ViewfinderImage.child(
                    contentKey: 'card',
                    controller: c,
                    minScale: minScale,
                    child: const SizedBox.expand(),
                  )
                : _viewer(
                    image: landscapeImage(),
                    controller: c,
                    panBoundary: boundary,
                    initialScale: initialScale,
                    minScale: minScale,
                  ),
          ),
        );
        await settleImages(tester);
        return c;
      }

      testWidgets('with a focal outside the viewport lands in bounds, '
          'letterbox or not', (tester) async {
        const focal = Offset(-100, 0);
        for (final build in [
          () => viewer(tester, view: _portraitView),
          // The photo fills the viewport: no letterbox.
          () => viewer(tester, view: const Size(400, 300)),
          () => viewer(
            tester,
            view: _portraitView,
            initialScale: const ViewfinderInitialScale.cover(),
          ),
          () => viewer(
            tester,
            view: _portraitView,
            boundary: ViewfinderPanBoundary.viewport,
          ),
          () => viewer(tester, view: _portraitView, asChild: true),
        ]) {
          final c = await build();
          c.jumpToScale(2, focal: focal);
          await tester.pump();
          expect(_tx(c), closeTo(0, 0.5));
        }
      });

      testWidgets('below the fit lands centred, letterbox or not', (
        tester,
      ) async {
        const focal = Offset(50, 100);
        for (final (build, centre) in [
          (() => viewer(tester, view: _portraitView, minScale: 0.5), 200.0),
          (
            () => viewer(tester, view: const Size(400, 300), minScale: 0.5),
            75.0,
          ),
          (
            () => viewer(
              tester,
              view: _portraitView,
              boundary: ViewfinderPanBoundary.viewport,
              minScale: 0.5,
            ),
            200.0,
          ),
        ]) {
          final c = await build();
          c.jumpToScale(0.5, focal: focal);
          await tester.pump();
          expect(_tx(c), closeTo(100, 0.5));
          expect(_ty(c), closeTo(centre, 0.5));
        }
      });
    });
  });
}
