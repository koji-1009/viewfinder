import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewfinder/src/internal/cover_resize_image.dart';
import 'package:viewfinder/viewfinder.dart';

import 'app_support.dart';
import 'pixel_support.dart';

// Behaviour that was wrong up to 1.3.0 and is right from 1.4.0 on.

const _red = Color(0xFFFF0000);
const _green = Color(0xFF00FF00);
const _blue = Color(0xFF0000FF);
const _black = Color(0xFF000000);

Finder _viewers() => find.byWidgetPredicate((w) => w is ViewfinderImage);

ViewfinderItem _photo(BuildContext _, int _) =>
    const ViewfinderItem(image: SolidImage(_blue, 80, 60));

/// Records what is reported to [FlutterError.onError] while [body] runs.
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

/// A page whose State logs its life, and that takes taps.
class _Page extends StatefulWidget {
  const _Page(this.index, this.log);

  final int index;
  final List<String> log;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  @override
  void initState() {
    super.initState();
    widget.log.add('init ${widget.index}');
  }

  @override
  void dispose() {
    widget.log.add('dispose ${widget.index}');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => widget.log.add('tap ${widget.index}'),
    child: const SizedBox.expand(),
  );
}

/// Never finishes loading; logs which photo was asked for.
@immutable
class _LoggedPhoto extends ImageProvider<_LoggedPhoto> {
  const _LoggedPhoto(this.index, this.log);

  final int index;
  final List<int> log;

  @override
  Future<_LoggedPhoto> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _LoggedPhoto key,
    ImageDecoderCallback decode,
  ) {
    log.add(index);
    return OneFrameImageStreamCompleter(Completer<ImageInfo>().future);
  }

  @override
  bool operator ==(Object other) =>
      other is _LoggedPhoto &&
      other.index == index &&
      identical(other.log, log);

  @override
  int get hashCode => Object.hash(index, identityHashCode(log));
}

/// A gallery whose itemBuilder is a method and whose bar is const.
class _SwappableGallery extends StatefulWidget {
  const _SwappableGallery();

  @override
  State<_SwappableGallery> createState() => _SwappableGalleryState();
}

class _SwappableGalleryState extends State<_SwappableGallery> {
  ImageProvider? thumb;

  void setThumb(ImageProvider value) => setState(() => thumb = value);

  ViewfinderItem _item(BuildContext context, int index) =>
      ViewfinderItem(image: const SolidImage(_blue, 40, 40), thumbImage: thumb);

  @override
  Widget build(BuildContext context) => Viewfinder(
    itemCount: 2,
    itemBuilder: _item,
    thumbnailBar: const ViewfinderBar(child: ViewfinderThumbnailStrip()),
  );
}

/// A screen that owns its gallery controller, as an app's does.
class _RestorableScreen extends StatefulWidget {
  const _RestorableScreen({required this.loop});

  final bool loop;

  @override
  State<_RestorableScreen> createState() => _RestorableScreenState();
}

class _RestorableScreenState extends State<_RestorableScreen> {
  final controller = ViewfinderController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Viewfinder(
    itemCount: 3,
    loop: widget.loop,
    controller: controller,
    restorationId: 'gallery',
    indicator: const ViewfinderPageIndicatorLabel(),
    itemBuilder: _photo,
  );
}

void main() {
  group('Zooming from where the content is', () {
    Future<ViewfinderImageController> pumpViewer(WidgetTester tester) async {
      final controller = ViewfinderImageController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        TestApp(
          home: ViewfinderImage(
            image: const SolidImage(_green, 80, 60),
            controller: controller,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return controller;
    }

    Future<void> doubleTap(WidgetTester tester, Offset at) async {
      await tester.tapAt(at);
      await tester.pump(kDoubleTapMinTime);
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      // Out of the double-tap window, so that taps do not chain.
      await tester.pump(const Duration(seconds: 1));
    }

    Offset sceneAt(ViewfinderImageController c, Offset at) =>
        MatrixUtils.transformPoint(Matrix4.inverted(c.currentTransform), at);

    testWidgets('a second double-tap keeps what is under the finger', (
      tester,
    ) async {
      final c = await pumpViewer(tester);
      await doubleTap(tester, const Offset(200, 150));
      expect(c.scale, moreOrLessEquals(2.5));
      const at = Offset(600, 300);
      final scene = sceneAt(c, at);
      await doubleTap(tester, at);
      expect(c.scale, moreOrLessEquals(5));
      expect(
        MatrixUtils.transformPoint(c.currentTransform, scene),
        within(distance: 0.5, from: at),
      );
    });

    testWidgets('jumpToScale keeps the pan, and the rotation', (tester) async {
      final c = await pumpViewer(tester);
      c.jumpToScale(3, focal: const Offset(200, 150));
      const centre = Offset(400, 300);
      final scene = sceneAt(c, centre);
      c.jumpToScale(3.05);
      expect(
        MatrixUtils.transformPoint(c.currentTransform, scene),
        within(distance: 0.5, from: centre),
      );
      c.jumpToRotation(math.pi / 2);
      c.jumpToScale(2);
      expect(c.rotation, moreOrLessEquals(math.pi / 2));
      expect(c.scale, moreOrLessEquals(2));
      await tester.pumpAndSettle();
    });

    testWidgets('jumpToScale recovers from a transform without a scale', (
      tester,
    ) async {
      final c = await pumpViewer(tester);
      c
        ..jumpToTransform(Matrix4.zero())
        ..jumpToScale(2);
      const centre = Offset(400, 300);
      expect(c.scale, moreOrLessEquals(2));
      expect(
        MatrixUtils.transformPoint(c.currentTransform, centre),
        within(distance: 0.5, from: centre),
      );
      await tester.pumpAndSettle();
    });
  });

  group('thumbImage under the photo', () {
    // In the 800 × 600 view the photo covers y 75–525, the thumb x 100–700.
    const thumb = SolidImage(_red, 40, 40);

    Widget viewer(
      ImageProvider image, {
      ImageLoadingBuilder? loadingBuilder,
      ImageErrorWidgetBuilder? errorBuilder,
    }) => rasterized(
      TestApp(
        home: ViewfinderImage(
          image: image,
          thumbImage: thumb,
          loadingBuilder: loadingBuilder,
          errorBuilder: errorBuilder,
        ),
      ),
    );

    testWidgets('goes once the photo has faded in, and is back when another '
        'photo fails', (tester) async {
      final photo = PendingImage(_blue, 160, 90);
      await tester.pumpWidget(viewer(photo));
      await tester.pump();
      expect((await pixels(tester))(400, 40), _red);
      photo.complete();
      await tester.pumpAndSettle();
      var at = await pixels(tester);
      expect(at(400, 300), _blue);
      expect(at(400, 40), _black);

      final failing = PendingImage(_blue, 160, 90);
      await tester.pumpWidget(
        viewer(failing, errorBuilder: (_, _, _) => const SizedBox.shrink()),
      );
      failing.fail();
      await tester.pumpAndSettle();
      at = await pixels(tester);
      expect(at(400, 300), _red);
    });

    testWidgets('never shows around a photo loaded at the first build', (
      tester,
    ) async {
      await tester.pumpWidget(viewer(const SolidImage(_blue, 160, 90)));
      final at = await pixels(tester);
      expect(at(400, 300), _blue);
      expect(at(400, 40), _black);
    });

    testWidgets('cross-fades with a loadingBuilder that replaces its child', (
      tester,
    ) async {
      final photo = PendingImage(_blue, 160, 90);
      await tester.pumpWidget(
        viewer(
          photo,
          loadingBuilder: (_, child, progress) =>
              progress == null ? child : const SizedBox.shrink(),
        ),
      );
      photo.progress(10, 100);
      await tester.pump();
      expect((await pixels(tester))(400, 300), _red);
      photo.complete();
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final fading = (await pixels(tester))(400, 300);
      expect(fading.r, greaterThan(0));
      expect(fading.b, greaterThan(0));
      await tester.pumpAndSettle();
      expect((await pixels(tester))(400, 300), _blue);
    });
  });

  group('Hero flights', () {
    for (final thumbnailFit in [null, BoxFit.cover]) {
      Future<GlobalKey<NavigatorState>> push(
        WidgetTester tester,
        ImageProvider photo, {
        ImageProvider thumb = const SolidImage(_red, 40, 40),
      }) async {
        final navigator = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          TestApp(
            navigatorKey: navigator,
            home: const Align(
              alignment: Alignment.topLeft,
              child: SizedBox.square(
                dimension: 200,
                child: Hero(
                  tag: 'p',
                  child: ColoredBox(color: _red),
                ),
              ),
            ),
          ),
        );
        unawaited(
          navigator.currentState!.push(
            PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => Viewfinder.single(
                image: photo,
                thumbImage: thumb,
                hero: ViewfinderHero('p', thumbnailFit: thumbnailFit),
                errorBuilder: (_, _, _) => const SizedBox(key: Key('error')),
              ),
            ),
          ),
        );
        await tester.pump();
        return navigator;
      }

      testWidgets('fly the thumb while the photo loads '
          '(thumbnailFit: $thumbnailFit)', (tester) async {
        final navigator = await push(tester, PendingImage(_blue, 80, 60));
        await tester.pump(const Duration(milliseconds: 100));
        expect(paintedImages(tester), isNotEmpty);
        await tester.pumpAndSettle();
        navigator.currentState!.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(paintedImages(tester), isNotEmpty);
        await tester.pumpAndSettle();
      });

      testWidgets('report nothing for a failed photo with an errorBuilder, '
          'and leave the builder to the page (thumbnailFit: $thumbnailFit)', (
        tester,
      ) async {
        final errors = await _reportedErrors(() async {
          final photo = PendingImage(_blue, 80, 60);
          await push(tester, photo);
          await tester.pump(const Duration(milliseconds: 50));
          photo.fail();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(find.byKey(const Key('error')), findsNothing);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('error')), findsOneWidget);
        });
        expect(errors, isEmpty);
      });

      testWidgets('show and report nothing for a failed thumb '
          '(thumbnailFit: $thumbnailFit)', (tester) async {
        final errors = await _reportedErrors(() async {
          final thumb = PendingImage(_red, 40, 40);
          await push(tester, PendingImage(_blue, 80, 60), thumb: thumb);
          await tester.pump(const Duration(milliseconds: 50));
          thumb.fail();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(paintedImages(tester), isEmpty);
          expect(find.byKey(const Key('error')), findsNothing);
          await tester.pumpAndSettle();
        });
        expect(errors, isEmpty);
      });
    }

    testWidgets('a page with a hero keeps its State across swipes', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(
        TestApp(
          home: Viewfinder(
            itemCount: 3,
            keepAlivePages: true,
            itemBuilder: (_, i) => ViewfinderItem.child(
              contentKey: i,
              hero: ViewfinderHero('h$i'),
              child: _Page(i, log),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final dx in [-400.0, 400.0]) {
        await tester.fling(find.byType(PageView), Offset(dx, 0), 1500);
        await tester.pumpAndSettle();
      }
      expect(log.where((entry) => entry.startsWith('dispose')), isEmpty);
    });
  });

  group('Page turns', () {
    Future<(ViewfinderController, List<int>)> pumpGallery(
      WidgetTester tester, {
      int precacheAdjacent = 1,
    }) async {
      final controller = ViewfinderController();
      addTearDown(controller.dispose);
      final log = <int>[];
      await tester.pumpWidget(
        TestApp(
          home: Viewfinder(
            itemCount: 100,
            controller: controller,
            precacheAdjacent: precacheAdjacent,
            // Only the precaching loads neighbours.
            allowImplicitScrolling: false,
            itemBuilder: (_, i) => ViewfinderItem(image: _LoggedPhoto(i, log)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      log.clear();
      return (controller, log);
    }

    testWidgets('an animated turn to a far page precaches around that page, '
        'not around those it passes', (tester) async {
      final (controller, log) = await pumpGallery(tester);
      controller.animateTo(60);
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      expect(controller.currentIndex, 60);
      expect(log, containsAll([59, 60, 61]));
      expect(log.length, lessThan(10));
    });

    testWidgets('a turn caught on the way precaches around the page it '
        'rests on', (tester) async {
      final (controller, log) = await pumpGallery(tester);
      controller.animateTo(60);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final finger = await tester.startGesture(const Offset(400, 300));
      await tester.pump();
      await finger.moveBy(const Offset(30, 0));
      await finger.up();
      await tester.pumpAndSettle();
      final page = controller.currentIndex;
      expect(page, inExclusiveRange(0, 60));
      expect(log, containsAll([page - 1, page, page + 1]));
    });
  });

  group('Neighbour pages', () {
    for (final handled in [true, false]) {
      testWidgets('a failed precache is reported only without an errorBuilder '
          '(errorBuilder: $handled)', (tester) async {
        final neighbour = PendingImage(_blue, 80, 60);
        final errors = await _reportedErrors(() async {
          await tester.pumpWidget(
            TestApp(
              home: Viewfinder(
                itemCount: 2,
                allowImplicitScrolling: false,
                itemBuilder: (_, i) => ViewfinderItem(
                  image: i == 0 ? const SolidImage(_blue, 80, 60) : neighbour,
                  errorBuilder: handled
                      ? (_, _, _) => const SizedBox.shrink()
                      : null,
                ),
              ),
            ),
          );
          neighbour.fail();
          await tester.pumpAndSettle();
        });
        expect(errors, handled ? isEmpty : isNotEmpty);
      });
    }

    testWidgets('decodeSizeMultiplier decodes a cover page to cover the '
        'viewport, with one load for precache and page, and a resize keeps '
        'the zoom', (tester) async {
      final log = <int>[];
      Widget app(Size size) => MediaQuery(
        data: MediaQueryData(size: size),
        child: Center(
          child: SizedBox.fromSize(
            size: size,
            child: TestApp(
              home: Viewfinder(
                itemCount: 2,
                decodeSizeMultiplier: 2,
                itemBuilder: (_, i) => ViewfinderItem(
                  image: _LoggedPhoto(i, log),
                  // One cover page from the item, one from the default.
                  initialScale: i == 0
                      ? const ViewfinderInitialScale.cover()
                      : null,
                ),
                defaultInitialScale: const ViewfinderInitialScale.cover(1.2),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(app(const Size(400, 600)));
      await tester.pumpAndSettle();
      expect(log, unorderedEquals([0, 1]));
      final shown =
          tester.widget<Image>(find.byType(Image).first).image
              as CoverResizeImage;
      expect((shown.width, shown.height), (800, 1200));

      final image = tester.widget<ViewfinderImage>(_viewers().first).controller!
        ..jumpToScale(3);
      await tester.pumpWidget(app(const Size(600, 400)));
      await tester.pumpAndSettle();
      expect(image.scale, moreOrLessEquals(3));
    });

    testWidgets('decodeSizeMultiplier replaces the ResizeImage of an item', (
      tester,
    ) async {
      const photo = SolidImage(_blue, 80, 60);
      await tester.pumpWidget(
        TestApp(
          home: Viewfinder(
            itemCount: 1,
            decodeSizeMultiplier: 2,
            itemBuilder: (_, _) =>
                const ViewfinderItem(image: ResizeImage(photo, width: 1000)),
          ),
        ),
      );
      final shown = tester.widget<Image>(find.byType(Image)).image;
      expect((shown as ResizeImage).imageProvider, photo);
      expect(shown.width, 1600);
    });
  });

  group('Thumbnail strip', () {
    testWidgets('a const strip follows changed items of an itemBuilder that '
        'is a method', (tester) async {
      await tester.pumpWidget(
        rasterized(const TestApp(home: _SwappableGallery())),
      );
      await tester.pumpAndSettle();
      final centre = tester.getCenter(find.byKey(ViewfinderKeys.thumbnail(0)));
      expect((await pixels(tester))(centre.dx, centre.dy), _blue);
      tester
          .state<_SwappableGalleryState>(find.byType(_SwappableGallery))
          .setThumb(const SolidImage(_green, 60, 60));
      await tester.pumpAndSettle();
      expect((await pixels(tester))(centre.dx, centre.dy), _green);
    });

    testWidgets('a tap on the default tile of a child that takes taps turns '
        'the page', (tester) async {
      final controller = ViewfinderController();
      addTearDown(controller.dispose);
      final log = <String>[];
      await tester.pumpWidget(
        TestApp(
          home: Viewfinder(
            itemCount: 4,
            controller: controller,
            thumbnails: const ViewfinderThumbnails(),
            itemBuilder: (_, i) =>
                ViewfinderItem.child(contentKey: i, child: _Page(i, log)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ViewfinderKeys.thumbnail(2)));
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 2);
      expect(log, isNot(contains('tap 2')));
    });

    testWidgets('the chrome stays while the user browses it', (tester) async {
      final chrome = ViewfinderChromeController(
        autoHideAfter: const Duration(seconds: 3),
      );
      addTearDown(chrome.dispose);
      await tester.pumpWidget(
        TestApp(
          home: Viewfinder(
            itemCount: 60,
            chromeController: chrome,
            thumbnails: const ViewfinderThumbnails(),
            itemBuilder: _photo,
          ),
        ),
      );
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(ViewfinderThumbnailStrip)),
      );
      for (var tenth = 1; tenth <= 50; tenth++) {
        await finger.moveBy(Offset(tenth % 20 < 10 ? -12 : 12, 0));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(chrome.visible, isTrue);
      await finger.up();
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 4));
      expect(chrome.visible, isFalse);
      await tester.pumpAndSettle();
    });

    testWidgets('leaves the page a PageStorageKey keeps alone', (tester) async {
      final controller = ViewfinderController();
      addTearDown(controller.dispose);
      Widget app({required bool shown}) => TestApp(
        home: shown
            ? Viewfinder(
                key: const PageStorageKey('gallery'),
                itemCount: 100,
                controller: controller,
                thumbnails: const ViewfinderThumbnails(),
                itemBuilder: _photo,
              )
            : const SizedBox.expand(),
      );
      await tester.pumpWidget(app(shown: true));
      controller.jumpTo(50);
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(shown: false));
      await tester.pumpWidget(app(shown: true));
      await tester.pumpAndSettle();
      final pager = tester.widget<PageView>(find.byType(PageView));
      expect(pager.controller!.page, 50);
    });
  });

  for (final loop in [false, true]) {
    testWidgets('the gallery adopts the page its pager restored '
        '(loop: $loop)', (tester) async {
      _RestorableScreenState screen() =>
          tester.state(find.byType(_RestorableScreen));
      await tester.pumpWidget(
        TestApp(
          restorationScopeId: 'app',
          home: _RestorableScreen(loop: loop),
        ),
      );
      screen().controller.jumpTo(2);
      await tester.pumpAndSettle();
      await tester.restartAndRestore();
      await tester.pumpAndSettle();
      expect(screen().controller.currentIndex, 2);
      expect(find.text('3 / 3'), findsOneWidget);
    });
  }

  group('Dismissal', () {
    testWidgets('dismissOnOverscroll works with a single page', (tester) async {
      var dismissed = 0;
      await tester.pumpWidget(
        TestApp(
          home: Viewfinder.single(
            image: const SolidImage(_blue, 80, 60),
            dismissOnOverscroll: true,
            dismiss: ViewfinderDismiss(onDismiss: () => dismissed++),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final finger = await tester.startGesture(const Offset(600, 300));
      for (var i = 0; i < 10; i++) {
        await finger.moveBy(const Offset(-40, 0));
        await tester.pump(const Duration(milliseconds: 8));
      }
      await finger.up();
      await tester.pumpAndSettle();
      expect(dismissed, 1);
    });

    testWidgets('a second dismissal while confirmDismiss decides is '
        'declined', (tester) async {
      final answer = Completer<bool>();
      var asked = 0;
      var dismissed = 0;
      await tester.pumpWidget(
        TestApp(
          home: Viewfinder(
            itemCount: 1,
            dismiss: ViewfinderDismiss(
              confirmDismiss: () {
                asked++;
                return answer.future;
              },
              onDismiss: () => dismissed++,
            ),
            itemBuilder: _photo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.drag(find.byType(PageView), const Offset(0, 400));
      await tester.pumpAndSettle();
      answer.complete(true);
      await tester.pumpAndSettle();
      expect(asked, 1);
      expect(dismissed, 1);
    });

    testWidgets('a one-way drag does not go past its start', (tester) async {
      var dismissed = 0;
      await tester.pumpWidget(
        TestApp(
          home: Viewfinder(
            itemCount: 1,
            dismiss: ViewfinderDismiss(
              direction: ViewfinderDismissDirection.down,
              onDismiss: () => dismissed++,
            ),
            itemBuilder: _photo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final finger = await tester.startGesture(const Offset(400, 300));
      for (var i = 0; i < 3; i++) {
        await finger.moveBy(const Offset(0, 20));
        await tester.pump();
      }
      await finger.moveBy(const Offset(0, -400));
      await tester.pump();
      expect(tester.getTopLeft(find.byType(PageView)).dy, 0);
      await finger.up();
      await tester.pumpAndSettle();
      expect(dismissed, 0);
    });

    testWidgets('Escape goes to the app when the gallery has no use for it', (
      tester,
    ) async {
      var app = 0;
      await tester.pumpWidget(
        TestApp(
          home: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () => app++,
            },
            child: const Viewfinder(itemCount: 1, itemBuilder: _photo),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final image = tester.widget<ViewfinderImage>(_viewers()).controller!
        ..jumpToScale(3);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(image.scale, 1);
      expect(app, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(app, 1);
    });
  });

  group('Switched-off gestures do not fling on release', () {
    Future<ViewfinderImageController> pumpViewer(
      WidgetTester tester, {
      bool panEnabled = true,
      bool scaleEnabled = true,
    }) async {
      final controller = ViewfinderImageController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        TestApp(
          home: ViewfinderImage(
            image: const SolidImage(_blue, 80, 60),
            controller: controller,
            panEnabled: panEnabled,
            scaleEnabled: scaleEnabled,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return controller;
    }

    testWidgets('panEnabled: false', (tester) async {
      final c = await pumpViewer(tester, panEnabled: false);
      c.jumpToScale(3);
      final before = c.currentTransform;
      await tester.flingFrom(
        const Offset(400, 300),
        const Offset(-100, 0),
        1500,
      );
      await tester.pumpAndSettle();
      expect(c.currentTransform, before);
    });

    testWidgets('scaleEnabled: false', (tester) async {
      final c = await pumpViewer(tester, scaleEnabled: false);
      const centre = Offset(400, 300);
      final a = await tester.startGesture(
        centre - const Offset(40, 0),
        pointer: 1,
      );
      final b = await tester.startGesture(
        centre + const Offset(40, 0),
        pointer: 2,
      );
      for (var i = 1; i <= 8; i++) {
        final t = Duration(milliseconds: 10 * i);
        await a.moveTo(centre - Offset(40 + 6.0 * i, 0), timeStamp: t);
        await b.moveTo(centre + Offset(40 + 6.0 * i, 0), timeStamp: t);
        await tester.pump(const Duration(milliseconds: 10));
      }
      await a.up(timeStamp: const Duration(milliseconds: 81));
      await b.up(timeStamp: const Duration(milliseconds: 81));
      await tester.pumpAndSettle();
      expect(c.scale, 1);
    });
  });

  testWidgets('semanticLabel names a child page', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      TestApp(
        home: Viewfinder(
          itemCount: 1,
          itemBuilder: (_, _) => const ViewfinderItem.child(
            contentKey: 1,
            semanticLabel: 'a clip',
            child: SizedBox.expand(),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('a clip'), findsOneWidget);
    semantics.dispose();
  });
}
