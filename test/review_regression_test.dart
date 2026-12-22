import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewfinder/src/internal/cover_resize_image.dart';
import 'package:viewfinder/viewfinder.dart';

import 'app_support.dart';
import 'pixel_support.dart';

// Defects the review of 1.4.0 found, in the gallery as a whole.

const _red = Color(0xFFFF0000);
const _blue = Color(0xFF0000FF);
const _black = Color(0xFF000000);
const _frame = Duration(milliseconds: 16);
const _photo = SolidImage(_blue, 80, 60);

ViewfinderItem _item(BuildContext _, int _) =>
    const ViewfinderItem(image: _photo);

ViewfinderImageController _imageController(WidgetTester tester) => tester
    .widget<ViewfinderImage>(
      find.byWidgetPredicate((w) => w is ViewfinderImage).first,
    )
    .controller!;

double _pagerPage(WidgetTester tester) =>
    tester.widget<PageView>(find.byType(PageView)).controller!.page!;

ViewfinderController _controller([int initialIndex = 0]) {
  final controller = ViewfinderController(initialIndex: initialIndex);
  addTearDown(controller.dispose);
  return controller;
}

Future<List<Object>> _reportedErrors(Future<void> Function() body) async {
  final errors = <Object>[];
  final previous = FlutterError.onError;
  FlutterError.onError = (details) => errors.add(details.exception);
  try {
    await body();
  } finally {
    FlutterError.onError = previous;
  }
  return errors;
}

class _Logged extends StatefulWidget {
  const _Logged(this.log);

  final List<String> log;

  @override
  State<_Logged> createState() => _LoggedState();
}

class _LoggedState extends State<_Logged> {
  @override
  void initState() {
    super.initState();
    widget.log.add('init');
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

/// An image whose pixels cannot be read, as on the web when it shows
/// through an HTML element. Flutter's own `Image`, which there does not
/// read them, still may.
class _HtmlInfo implements ImageInfo {
  _HtmlInfo(this._inner);

  final ImageInfo _inner;

  @override
  ui.Image get image {
    final caller = StackTrace.current.toString().split('\n')[1];
    if (!caller.contains('package:flutter/src/widgets/image.dart')) {
      throw UnsupportedError('html image');
    }
    return _inner.image;
  }

  @override
  ImageInfo clone() => _HtmlInfo(_inner.clone());

  @override
  void dispose() => _inner.dispose();

  @override
  double get scale => _inner.scale;

  @override
  String? get debugLabel => _inner.debugLabel;

  @override
  int get sizeBytes => _inner.sizeBytes;

  @override
  bool isCloneOf(ImageInfo other) =>
      other is _HtmlInfo && other._inner.isCloneOf(_inner);
}

class _RestorableGallery extends StatefulWidget {
  const _RestorableGallery();

  @override
  State<_RestorableGallery> createState() => _RestorableGalleryState();
}

class _RestorableGalleryState extends State<_RestorableGallery> {
  final controller = ViewfinderController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Viewfinder(
    itemCount: 4,
    controller: controller,
    restorationId: 'gallery',
    itemBuilder: _item,
  );
}

@pragma('vm:entry-point')
Route<void> _opaqueRoute(BuildContext context, Object? arguments) =>
    TestPageRoute<void>(builder: (_) => const SizedBox.expand());

void main() {
  group('Heroes', () {
    testWidgets('a photo that flew to another route is back after the gallery '
        'turned meanwhile', (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      final controller = _controller();
      await tester.pumpWidget(
        TestApp(
          navigatorKey: navigator,
          home: Viewfinder(
            itemCount: 3,
            controller: controller,
            itemBuilder: (_, i) =>
                ViewfinderItem(image: _photo, hero: ViewfinderHero('h$i')),
          ),
        ),
      );
      unawaited(
        navigator.currentState!.push(
          TestPageRoute<void>(
            builder: (_) => const Hero(
              tag: 'h0',
              child: ColoredBox(color: _red),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      controller.jumpTo(1);
      await tester.pumpAndSettle();
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      controller.jumpTo(0);
      await tester.pumpAndSettle();
      expect(paintedImages(tester), hasLength(1));
    });

    testWidgets("an app's shuttle may fly the gallery's own Hero child", (
      tester,
    ) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        TestApp(
          navigatorKey: navigator,
          home: Viewfinder.single(
            image: _photo,
            hero: ViewfinderHero(
              'p',
              flightShuttleBuilder: (_, _, direction, from, to) =>
                  ((direction == HeroFlightDirection.push ? from : to).widget
                          as Hero)
                      .child,
            ),
          ),
        ),
      );
      unawaited(
        navigator.currentState!.push(
          TestPageRoute<void>(
            builder: (_) => Hero(
              tag: 'p',
              flightShuttleBuilder: (_, _, _, from, _) =>
                  (from.widget as Hero).child,
              child: const ColoredBox(color: _red),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(paintedImages(tester), hasLength(1));
    });

    for (final thumbnailFit in [null, BoxFit.cover]) {
      Future<GlobalKey<NavigatorState>> open(
        WidgetTester tester, {
        required Widget tile,
        required ViewfinderItem item,
      }) async {
        final navigator = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          TestApp(
            navigatorKey: navigator,
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox.square(
                dimension: 200,
                child: Hero(tag: 'p', child: tile),
              ),
            ),
          ),
        );
        unawaited(
          navigator.currentState!.push(
            TestPageRoute<void>(
              builder: (_) =>
                  Viewfinder(itemCount: 1, itemBuilder: (_, _) => item),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        return navigator;
      }

      testWidgets('a flight does not run the builders of the page '
          '(thumbnailFit: $thumbnailFit)', (tester) async {
        final photo = CountedImage(_blue, 80, 60);
        final outside = <String>[];
        void check(BuildContext context, String name) {
          if (context.findAncestorWidgetOfExactType<Viewfinder>() == null) {
            outside.add(name);
          }
        }

        final navigator = await open(
          tester,
          tile: const ColoredBox(color: _red),
          item: ViewfinderItem(
            image: photo,
            hero: ViewfinderHero('p', thumbnailFit: thumbnailFit),
            loadingBuilder: (context, child, _) {
              check(context, 'loading');
              return child;
            },
            errorBuilder: (context, _, _) {
              check(context, 'error');
              return const SizedBox.shrink();
            },
          ),
        );
        photo.progress(1, 10);
        await tester.pump(_frame);
        photo.fail(0);
        await tester.pumpAndSettle();
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        expect(outside, isEmpty);
      });

      testWidgets('a photo without an errorBuilder that fails in flight is '
          'reported (thumbnailFit: $thumbnailFit)', (tester) async {
        final photo = PendingImage(_blue, 80, 60);
        final errors = await _reportedErrors(() async {
          await open(
            tester,
            tile: const ColoredBox(color: _red),
            item: ViewfinderItem(
              image: photo,
              hero: ViewfinderHero('p', thumbnailFit: thumbnailFit),
            ),
          );
          photo.fail();
          await tester.pumpAndSettle();
        });
        expect(errors, isNotEmpty);
      });
    }

    testWidgets('a thumb whose pixels cannot be read leaves the tile it is '
        'shared with alone', (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      final thumb = CountedImage(_red, 40, 40);
      var broken = 0;
      Widget tile() => Image(
        image: thumb,
        errorBuilder: (_, _, _) {
          broken++;
          return const SizedBox.shrink();
        },
      );
      await tester.pumpWidget(
        TestApp(
          navigatorKey: navigator,
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox.square(
              dimension: 200,
              child: Hero(tag: 'p', child: tile()),
            ),
          ),
        ),
      );
      final pixelsOwner = (await tester.runAsync(
        () => createTestImage(width: 4, height: 4, cache: false),
      ))!;
      thumb.loads.single.complete(_HtmlInfo(ImageInfo(image: pixelsOwner)));
      await tester.pumpAndSettle();
      unawaited(
        navigator.currentState!.push(
          TestPageRoute<void>(
            builder: (_) => Viewfinder.single(
              image: PendingImage(_blue, 80, 60),
              thumbImage: thumb,
              hero: const ViewfinderHero('p', thumbnailFit: BoxFit.cover),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(paintedImages(tester), isNotEmpty);
      await tester.pumpAndSettle();
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(broken, 0);
    });

    testWidgets('a Hero in a child flies from the page, not from its default '
        'thumbnail tile', (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        TestApp(
          navigatorKey: navigator,
          home: const ColoredBox(color: _black),
        ),
      );
      unawaited(
        navigator.currentState!.push(
          TestPageRoute<void>(
            builder: (_) => Viewfinder(
              itemCount: 1,
              thumbnails: const ViewfinderThumbnails(),
              itemBuilder: (_, i) => const ViewfinderItem.child(
                contentKey: 0,
                child: Hero(
                  tag: 'x',
                  child: ColoredBox(color: _red),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('Photos', () {
    for (final hero in [true, false]) {
      for (final handled in [true, false]) {
        testWidgets('a neighbour that failed loads again when the user turns '
            'to it (hero: $hero, errorBuilder: $handled)', (tester) async {
          final neighbour = CountedImage(_blue, 80, 60);
          final controller = _controller();
          await _reportedErrors(() async {
            await tester.pumpWidget(
              TestApp(
                home: Viewfinder(
                  itemCount: 2,
                  controller: controller,
                  itemBuilder: (_, i) => ViewfinderItem(
                    image: i == 0 ? _photo : neighbour,
                    hero: hero ? ViewfinderHero('h$i') : null,
                    errorBuilder: handled
                        ? (_, _, _) => const SizedBox(key: Key('error'))
                        : null,
                  ),
                ),
              ),
            );
            neighbour.fail(0);
            await tester.pumpAndSettle();
            controller.jumpTo(1);
            await tester.pumpAndSettle();
            expect(neighbour.loads, hasLength(2));
            neighbour.complete(1);
            await tester.pumpAndSettle();
          });
          expect(find.byKey(const Key('error')), findsNothing);
          expect(paintedImages(tester), hasLength(1));
        });
      }
    }

    testWidgets('a label that comes and goes keeps the state of a child page', (
      tester,
    ) async {
      final log = <String>[];
      for (final label in [null, 'Beach', null]) {
        await tester.pumpWidget(
          TestApp(
            home: Viewfinder(
              itemCount: 1,
              itemBuilder: (_, _) => ViewfinderItem.child(
                contentKey: 0,
                semanticLabel: label,
                child: _Logged(log),
              ),
            ),
          ),
        );
      }
      expect(log, ['init']);
    });

    testWidgets('zooming during a turn ends at the turn’s own angle', (
      tester,
    ) async {
      final controller = ViewfinderImageController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        TestApp(
          home: ViewfinderImage(image: _photo, controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      controller.animateToRotation(math.pi / 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      controller.animateToScale(2);
      await tester.pumpAndSettle();
      expect(controller.rotation, moreOrLessEquals(math.pi / 2));
      expect(controller.scale, moreOrLessEquals(2));

      controller.reset();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      controller.jumpToScale(3);
      expect(controller.rotation, moreOrLessEquals(0, epsilon: 1e-6));
    });

    testWidgets('a pinch with panning off glides around the point it began '
        'on', (tester) async {
      final controller = ViewfinderImageController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        TestApp(
          home: ViewfinderImage(
            image: _photo,
            controller: controller,
            panEnabled: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      controller.jumpToScale(3);
      const centre = Offset(400, 300);
      final a = await tester.startGesture(centre - const Offset(40, 0));
      final b = await tester.startGesture(
        centre + const Offset(40, 0),
        pointer: 2,
      );
      Offset underCentre() => MatrixUtils.transformPoint(
        Matrix4.inverted(controller.currentTransform),
        centre,
      );
      final before = underCentre();
      for (var i = 1; i <= 8; i++) {
        final t = Duration(milliseconds: 10 * i);
        await a.moveTo(centre + Offset(-40 + 14.0 * i, 0), timeStamp: t);
        await b.moveTo(centre + Offset(40 + 26.0 * i, 0), timeStamp: t);
        await tester.pump(const Duration(milliseconds: 10));
      }
      await a.up(timeStamp: const Duration(milliseconds: 81));
      await b.up(timeStamp: const Duration(milliseconds: 81));
      await tester.pumpAndSettle();
      expect(controller.scale, greaterThan(3));
      expect(underCentre(), within(distance: 1, from: before));
    });
  });

  group('thumbImage under a loadingBuilder that cross-fades', () {
    Widget viewer(
      ImageProvider image, {
      required int milliseconds,
      Object? Function(ImageChunkEvent? progress)? key,
      ImageProvider? thumb = const SolidImage(_blue, 40, 40),
    }) => rasterized(
      TestApp(
        home: ViewfinderImage(
          image: image,
          thumbImage: thumb,
          loadingBuilder: (_, child, progress) => AnimatedSwitcher(
            duration: Duration(milliseconds: milliseconds),
            child: key == null
                ? (progress == null ? child : const SizedBox.expand())
                : KeyedSubtree(key: ValueKey(key(progress)), child: child),
          ),
        ),
      ),
    );

    testWidgets('the photo does not flicker', (tester) async {
      final photo = PendingImage(_blue, 40, 40);
      await tester.pumpWidget(viewer(photo, milliseconds: 500));
      photo.progress(1, 10);
      await tester.pumpAndSettle();
      photo.complete();
      for (var i = 0; i < 40; i++) {
        await tester.pump(_frame);
        expect((await pixels(tester))(400, 300).b, greaterThan(0.95));
      }
      await tester.pumpAndSettle();
    });

    testWidgets('the thumb stays away once the old copy is gone', (
      tester,
    ) async {
      final photo = PendingImage(_blue, 160, 90);
      await tester.pumpWidget(
        viewer(
          photo,
          milliseconds: 500,
          key: (progress) => progress == null,
          thumb: const SolidImage(_red, 40, 40),
        ),
      );
      photo.progress(1, 10);
      await tester.pumpAndSettle();
      photo.complete();
      await tester.pumpAndSettle();
      expect((await pixels(tester))(400, 40), _black);
    });

    testWidgets('the thumb follows the fade the builder has now', (
      tester,
    ) async {
      Widget app(Animation<double> opacity) => rasterized(
        TestApp(
          home: ViewfinderImage(
            image: const SolidImage(_blue, 160, 90),
            thumbImage: const SolidImage(_red, 40, 40),
            loadingBuilder: (_, child, _) =>
                FadeTransition(opacity: opacity, child: child),
          ),
        ),
      );
      await tester.pumpWidget(app(const AlwaysStoppedAnimation(0.5)));
      await tester.pumpAndSettle();
      expect((await pixels(tester))(400, 40), _red);
      await tester.pumpWidget(app(kAlwaysCompleteAnimation));
      await tester.pumpAndSettle();
      expect((await pixels(tester))(400, 40), _black);
    });

    testWidgets('a thumb set after the photo loaded does not cover it', (
      tester,
    ) async {
      final photo = PendingImage(_blue, 160, 90);
      Widget app({required bool thumb}) => rasterized(
        TestApp(
          home: ViewfinderImage(
            image: photo,
            thumbImage: thumb ? const SolidImage(_red, 40, 40) : null,
          ),
        ),
      );
      await tester.pumpWidget(app(thumb: true));
      await tester.pump();
      await tester.pumpWidget(app(thumb: false));
      photo.complete();
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(thumb: true));
      expect((await pixels(tester))(400, 300), _blue);
      await tester.pumpAndSettle();
    });
  });

  group('decodeSizeMultiplier', () {
    Widget gallery(
      ImageProvider image, {
      Size box = const Size(400, 300),
      Size? window,
      ViewfinderInitialScale scale = const ViewfinderInitialScale.cover(),
      double multiplier = 2,
      ValueChanged<bool>? onLoading,
    }) {
      final app = TestApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: box,
            child: Viewfinder(
              itemCount: 1,
              decodeSizeMultiplier: multiplier,
              itemBuilder: (_, _) => ViewfinderItem(
                image: image,
                initialScale: scale,
                loadingBuilder: (_, child, progress) {
                  onLoading?.call(progress != null);
                  return child;
                },
                errorBuilder: (_, _, _) => const SizedBox(key: Key('error')),
              ),
            ),
          ),
        ),
      );
      return window == null
          ? app
          : MediaQuery(
              data: MediaQueryData(size: window),
              child: app,
            );
    }

    (double, double) target(WidgetTester tester) =>
        switch (tester.widget<Image>(find.byType(Image).first).image) {
          CoverResizeImage(:final width, :final height) => (width, height),
          ResizeImage(:final width, :final height) => (
            width!.toDouble(),
            height!.toDouble(),
          ),
          _ => (0, 0),
        };

    testWidgets("decodes for the gallery's own box, which moves within the "
        'window at the cost of one more load', (tester) async {
      await tester.pumpWidget(gallery(_photo));
      expect(target(tester), (800, 600));
      // An on-screen keyboard comes and goes.
      await tester.pumpWidget(gallery(_photo, box: const Size(400, 150)));
      await tester.pumpAndSettle();
      expect(target(tester), (800, 600));
      // The gallery grows to the whole window, bit by bit.
      final targets = <(double, double)>{};
      for (final width in [500.0, 600.0, 800.0]) {
        await tester.pumpWidget(gallery(_photo, box: Size(width, 600)));
        await tester.pumpAndSettle();
        targets.add(target(tester));
      }
      expect(targets, {(1600.0, 1200.0)});
    });

    testWidgets('decodes for the new box after the window changes', (
      tester,
    ) async {
      await tester.pumpWidget(
        gallery(
          _photo,
          box: const Size(400, 600),
          window: const Size(400, 600),
        ),
      );
      expect(target(tester), (800, 1200));
      await tester.pumpWidget(
        gallery(
          _photo,
          box: const Size(600, 400),
          window: const Size(600, 400),
        ),
      );
      await tester.pumpAndSettle();
      expect(target(tester), (1200, 800));
    });

    testWidgets("counts from the page as first shown: a scale's factor above "
        '1 adds to it', (tester) async {
      await tester.pumpWidget(
        gallery(_photo, scale: const ViewfinderInitialScale.cover(1.5)),
      );
      expect(target(tester), (1200, 900));
      await tester.pumpWidget(
        gallery(_photo, scale: const ViewfinderInitialScale.contain(0.5)),
      );
      await tester.pumpAndSettle();
      expect(target(tester), (800, 600));
    });

    for (final fails in [true, false]) {
      testWidgets('a photo that loads at another size stays on screen '
          '(the load fails: $fails)', (tester) async {
        final photo = CountedImage(_blue, 80, 60);
        final loading = <bool>[];
        await tester.pumpWidget(
          gallery(
            photo,
            scale: const ViewfinderInitialScale.contain(),
            onLoading: loading.add,
          ),
        );
        photo.complete(0);
        await tester.pumpAndSettle();
        loading.clear();
        await tester.pumpWidget(gallery(photo, onLoading: loading.add));
        await tester.pump();
        expect(photo.loads, hasLength(2));
        photo.progress(1, 10);
        await tester.pump();
        expect(paintedImages(tester), hasLength(1));
        if (fails) {
          photo.fail(1);
        } else {
          photo.complete(1);
        }
        await tester.pumpAndSettle();
        expect(paintedImages(tester), hasLength(1));
        expect(find.byKey(const Key('error')), findsNothing);
        expect(loading, isNot(contains(true)));
      });
    }

    testWidgets('a photo that fails at both sizes shows its error', (
      tester,
    ) async {
      final photo = CountedImage(_blue, 80, 60);
      await tester.pumpWidget(
        gallery(photo, scale: const ViewfinderInitialScale.contain()),
      );
      photo.complete(0);
      await tester.pumpAndSettle();
      await tester.pumpWidget(gallery(photo));
      PaintingBinding.instance.imageCache.clear();
      photo.fail(1);
      await tester.pump();
      await tester.pump();
      if (photo.loads.length > 2) photo.fail(2);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('error')), findsOneWidget);
    });
  });

  group('The page on screen is the page reported', () {
    testWidgets('after a jump back to the initial page of a restored gallery', (
      tester,
    ) async {
      final changes = <int>[];
      final controller = _controller();
      Widget app({required bool shown}) => TestApp(
        home: shown
            ? Viewfinder(
                key: const PageStorageKey('g'),
                itemCount: 4,
                controller: controller,
                onPageChanged: changes.add,
                itemBuilder: _item,
              )
            : const SizedBox.expand(),
      );
      await tester.pumpWidget(app(shown: true));
      controller.jumpTo(1);
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(shown: false));
      final fresh = _controller();
      await tester.pumpWidget(
        TestApp(
          home: Viewfinder(
            key: const PageStorageKey('g'),
            itemCount: 4,
            controller: fresh,
            onPageChanged: changes.add,
            itemBuilder: _item,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(fresh.currentIndex, 1);
      changes.clear();
      fresh.jumpTo(0);
      await tester.pumpAndSettle();
      expect(_pagerPage(tester), 0);
      expect(fresh.currentIndex, 0);
      expect(changes, [0]);
    });

    testWidgets('when the gallery was restored under another route', (
      tester,
    ) async {
      await tester.pumpWidget(
        const TestApp(restorationScopeId: 'app', home: _RestorableGallery()),
      );
      _RestorableGalleryState gallery() =>
          tester.state(find.byType(_RestorableGallery, skipOffstage: false));
      gallery().controller.jumpTo(2);
      await tester.pumpAndSettle();
      NavigatorState navigator() => tester.state(find.byType(Navigator).first);
      navigator().restorablePush(_opaqueRoute);
      await tester.pumpAndSettle();
      await tester.restartAndRestore();
      await tester.pumpAndSettle();
      navigator().pop();
      await tester.pumpAndSettle();
      expect(_pagerPage(tester), 2);
      expect(gallery().controller.currentIndex, 2);
    });

    testWidgets('when a looping gallery under a PageStorageKey changes its '
        'item count', (tester) async {
      final controller = _controller();
      Widget app(int itemCount) => TestApp(
        home: Viewfinder(
          key: const PageStorageKey('g'),
          loop: true,
          itemCount: itemCount,
          controller: controller,
          itemBuilder: _item,
        ),
      );
      await tester.pumpWidget(app(3));
      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1500);
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 1);
      await tester.pumpWidget(app(7));
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 1);
      expect(_pagerPage(tester) % 7, 1);
    });

    testWidgets('after a jump to an item the app has added', (tester) async {
      final controller = _controller(3);
      Widget app(int itemCount) => TestApp(
        home: Viewfinder(
          itemCount: itemCount,
          controller: controller,
          itemBuilder: _item,
        ),
      );
      await tester.pumpWidget(app(10));
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(50));
      controller.jumpTo(49);
      await tester.pumpAndSettle();
      expect(_pagerPage(tester), 49);
      expect(controller.currentIndex, 49);
    });

    testWidgets('when the item count shrinks during a turn', (tester) async {
      final controller = _controller();
      Widget app(int itemCount) => TestApp(
        home: Viewfinder(
          itemCount: itemCount,
          controller: controller,
          itemBuilder: _item,
        ),
      );
      await tester.pumpWidget(app(60));
      controller.animateTo(50);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.currentIndex, greaterThan(4));
      await tester.pumpWidget(app(4));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 3);
      expect(_pagerPage(tester), 3);
    });

    testWidgets('when options that wrap the pager change', (tester) async {
      final controller = _controller();
      final chrome = ViewfinderChromeController();
      addTearDown(chrome.dispose);
      Widget app({
        bool shortcuts = true,
        ViewfinderDismiss? dismiss,
        ViewfinderChromeController? chrome,
        int itemCount = 6,
      }) => TestApp(
        home: Viewfinder(
          itemCount: itemCount,
          controller: controller,
          enableKeyboardShortcuts: shortcuts,
          dismiss: dismiss,
          chromeController: chrome,
          itemBuilder: _item,
        ),
      );
      await tester.pumpWidget(app());
      controller.jumpTo(3);
      await tester.pumpAndSettle();
      _imageController(tester).jumpToScale(3);
      await tester.pumpAndSettle();
      for (final next in [
        app(shortcuts: false),
        app(dismiss: ViewfinderDismiss(onDismiss: () {})),
        app(
          dismiss: ViewfinderDismiss(
            onDismiss: () {},
            slideType: ViewfinderDismissSlideType.onlyImage,
          ),
        ),
        app(chrome: chrome),
      ]) {
        await tester.pumpWidget(next);
        await tester.pumpAndSettle();
        expect(_pagerPage(tester), 3);
        expect(controller.currentIndex, 3);
        expect(_imageController(tester).scale, 3);
      }
      // Together with a shrinking item count.
      await tester.pumpWidget(app(shortcuts: false, itemCount: 2));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(_pagerPage(tester), 1);
      expect(controller.currentIndex, 1);
    });
  });

  testWidgets('a turn redirected to the page it is passing precaches around '
      'that page', (tester) async {
    for (final animate in [true, false]) {
      final asked = <int>{};
      final photos = [for (var i = 0; i < 100; i++) CountedImage(_blue, 4, 3)];
      final controller = ViewfinderController();
      await tester.pumpWidget(
        TestApp(
          key: UniqueKey(),
          home: Viewfinder(
            itemCount: 100,
            controller: controller,
            precacheAdjacent: 3,
            itemBuilder: (_, i) => ViewfinderItem(image: photos[i]),
          ),
        ),
      );
      controller.animateTo(60);
      while (controller.currentIndex < 30) {
        await tester.pump(_frame);
      }
      final page = controller.currentIndex;
      if (animate) {
        controller.animateTo(page);
      } else {
        controller.jumpTo(page);
      }
      await tester.pumpAndSettle();
      expect(controller.currentIndex, page);
      for (var i = 0; i < 100; i++) {
        if (photos[i].loads.isNotEmpty) asked.add(i);
      }
      expect(asked, containsAll([for (var d = -3; d <= 3; d++) page + d]));
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });

  testWidgets('a looping gallery that changes its item count during a wheel '
      'turn still swipes', (tester) async {
    final controller = _controller();
    Widget app(int itemCount) => TestApp(
      home: Viewfinder(
        loop: true,
        itemCount: itemCount,
        controller: controller,
        mouseWheelBehavior: ViewfinderMouseWheelBehavior.paging,
        itemBuilder: _item,
      ),
    );
    await tester.pumpWidget(app(5));
    final mouse = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(const Offset(400, 300));
    await tester.sendEventToBinding(mouse.scroll(const Offset(100, 0)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(app(6));
    await tester.pumpAndSettle();
    final before = controller.currentIndex;
    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1500);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, before + 1);
  });

  group('dismissOnOverscroll with one photo', () {
    Future<int Function()> pumpGallery(
      WidgetTester tester, {
      ScrollPhysics? physics,
    }) async {
      var dismissed = 0;
      await tester.pumpWidget(
        TestApp(
          home: Viewfinder(
            itemCount: 1,
            scrollPhysics: physics,
            dismissOnOverscroll: true,
            dismiss: ViewfinderDismiss(onDismiss: () => dismissed++),
            itemBuilder: _item,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return () => dismissed;
    }

    testWidgets('a wiggle does not dismiss', (tester) async {
      final dismissed = await pumpGallery(tester);
      final finger = await tester.startGesture(const Offset(400, 300));
      for (final dx in [-1, 1, -1, 1]) {
        for (var i = 0; i < 8; i++) {
          await finger.moveBy(Offset(10.0 * dx, 0));
          await tester.pump(const Duration(milliseconds: 8));
        }
      }
      await finger.up();
      await tester.pumpAndSettle();
      expect(dismissed(), 0);
    });

    for (final physics in const [
      ClampingScrollPhysics(),
      BouncingScrollPhysics(),
    ]) {
      testWidgets('works with $physics', (tester) async {
        final dismissed = await pumpGallery(tester, physics: physics);
        final finger = await tester.startGesture(const Offset(700, 300));
        for (var i = 0; i < 60; i++) {
          await finger.moveBy(const Offset(-10, 0));
          await tester.pump(const Duration(milliseconds: 8));
        }
        await finger.up();
        await tester.pumpAndSettle();
        expect(dismissed(), 1);
      });
    }

    testWidgets('a trackpad pan over the zoomed photo does not dismiss', (
      tester,
    ) async {
      final dismissed = await pumpGallery(tester);
      for (final edge in [0.0, 800.0]) {
        _imageController(tester)
          ..jumpToInitial()
          ..jumpToScale(3, focal: Offset(edge, 300));
        await tester.pumpAndSettle();
        for (final dx in [-500.0, 500.0]) {
          final pad = await tester.createGesture(
            kind: PointerDeviceKind.trackpad,
          );
          await pad.panZoomStart(const Offset(400, 300));
          for (var i = 1; i <= 50; i++) {
            await pad.panZoomUpdate(
              const Offset(400, 300),
              pan: Offset(dx * i / 50, 0),
            );
            await tester.pump(const Duration(milliseconds: 8));
          }
          await pad.panZoomEnd();
          await tester.pumpAndSettle();
        }
      }
      expect(dismissed(), 0);
    });
  });

  group('Drag-to-dismiss', () {
    double top(WidgetTester tester) =>
        tester.getTopLeft(find.byType(PageView)).dy;

    /// Drags 400 px down and lifts once the last move is drawn.
    Future<void> drag(WidgetTester tester, {double dy = 400}) async {
      final finger = await tester.startGesture(const Offset(400, 100));
      for (var i = 0; i < 20; i++) {
        await finger.moveBy(Offset(0, dy / 20));
        await tester.pump(_frame);
      }
      await finger.up();
    }

    Widget gallery({
      required VoidCallback onDismiss,
      ViewfinderConfirmDismissCallback? confirm,
    }) => TestApp(
      home: Viewfinder(
        itemCount: 1,
        dismiss: ViewfinderDismiss(
          onDismiss: onDismiss,
          confirmDismiss: confirm,
        ),
        itemBuilder: _item,
      ),
    );

    testWidgets('springs back after an onDismiss that changes nothing', (
      tester,
    ) async {
      var dismissed = 0;
      await tester.pumpWidget(gallery(onDismiss: () => dismissed++));
      await tester.pumpAndSettle();
      await drag(tester);
      expect(dismissed, 1);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpAndSettle();
      expect(top(tester), 0);
    });

    testWidgets('springs back when confirmDismiss fails', (tester) async {
      final uncaught = <Object>[];
      await runZonedGuarded(() async {
        await tester.pumpWidget(
          gallery(
            onDismiss: () => fail('dismissed'),
            confirm: () async => throw StateError('offline'),
          ),
        );
        await tester.pumpAndSettle();
        await drag(tester);
        await tester.pumpAndSettle();
      }, (error, _) => uncaught.add(error));
      expect(top(tester), 0);
      expect([...uncaught, ?tester.takeException()], hasLength(1));
    });

    testWidgets('stays out during confirmDismiss, whatever a second drag '
        'does', (tester) async {
      final answer = Completer<bool>();
      await tester.pumpWidget(
        gallery(onDismiss: () {}, confirm: () => answer.future),
      );
      await tester.pumpAndSettle();
      await drag(tester);
      await tester.pumpAndSettle();
      final out = top(tester);
      expect(out, greaterThan(300));
      await drag(tester, dy: 200);
      await tester.pumpAndSettle();
      expect(top(tester), out);
      answer.complete(false);
      await tester.pumpAndSettle();
      expect(top(tester), 0);
    });
  });

  testWidgets('a scrubbing strip touched while it coasts after another page '
      'turn returns to the page', (tester) async {
    for (final wait in [0, 5, 10, 15, 20]) {
      final controller = ViewfinderController(initialIndex: 10);
      await tester.pumpWidget(
        TestApp(
          key: UniqueKey(),
          home: Viewfinder(
            itemCount: 60,
            controller: controller,
            thumbnails: const ViewfinderThumbnails(selectOnScroll: true),
            dismiss: ViewfinderDismiss(onDismiss: () {}),
            itemBuilder: _item,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final strip = find.byType(ViewfinderThumbnailStrip);
      final at = tester.getCenter(strip);
      await tester.flingFrom(at, const Offset(-90, 0), 1500);
      for (var i = 0; i < 4; i++) {
        await tester.pump(_frame);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      for (var i = 0; i < wait; i++) {
        await tester.pump(_frame);
      }
      final finger = await tester.startGesture(at);
      await tester.pump(_frame);
      await finger.up();
      await tester.pumpAndSettle();
      double offCentre() =>
          (tester
                      .getCenter(
                        find.byKey(
                          ViewfinderKeys.thumbnail(controller.currentIndex),
                        ),
                      )
                      .dx -
                  at.dx)
              .abs();
      expect(offCentre(), lessThan(5), reason: 'touched after $wait frames');

      // And a drag scrubs again.
      final before = controller.currentIndex;
      await tester.dragFrom(at, const Offset(-138, 0));
      await tester.pumpAndSettle();
      expect(controller.currentIndex, greaterThan(before));
      expect(offCentre(), lessThan(5));
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });
}
