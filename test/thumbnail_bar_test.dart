import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderCustomMultiChildLayoutBox;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewfinder/src/internal/gallery_internals.dart';
import 'package:viewfinder/viewfinder.dart';

import 'app_support.dart';

// Tests for the replaceable thumbnail bar (`Viewfinder.thumbnailBar`),
// the gallery state widgets read (`Viewfinder.of`), the strip's internal
// scrub calls, the public `ViewfinderThumbnailStrip`, and
// `ViewfinderThumbnails.selectOnScroll`.

late ui.Image _image;

/// Codec-free provider that logs every key request — `precacheImage`
/// and an `Image` widget both start with `obtainKey`, so the log shows
/// which pages were resolved.
@immutable
class _RecordingImage extends ImageProvider<_RecordingImage> {
  const _RecordingImage(this.tag, this.log);

  final int tag;
  final List<int> log;

  @override
  Future<_RecordingImage> obtainKey(ImageConfiguration configuration) {
    log.add(tag);
    return SynchronousFuture(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _RecordingImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    SynchronousFuture(ImageInfo(image: _image.clone())),
  );

  @override
  bool operator ==(Object other) =>
      other is _RecordingImage && other.tag == tag;

  @override
  int get hashCode => tag.hashCode;
}

ViewfinderItem _childItem(BuildContext context, int index) =>
    ViewfinderItem.child(
      contentKey: index,
      semanticLabel: 'p$index',
      child: const SizedBox.expand(),
    );

/// Tile extent of the default config: size 56 + spacing 4.
const double _extent = 60;

/// The strip's own Scrollable position.
ScrollPosition _stripPosition(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(
        of: find.byType(ViewfinderThumbnailStrip),
        matching: find.byType(Scrollable),
      ),
    )
    .position;

/// Centre of tile [index]'s visual square (the default tile's
/// AnimatedOpacity), excluding the spacing its slot carries.
Offset _tileCenter(WidgetTester tester, int index) => tester.getCenter(
  find.descendant(
    of: find.byKey(ViewfinderKeys.thumbnail(index)),
    matching: find.byType(AnimatedOpacity),
  ),
);

/// Drags slowly enough that the release carries no fling velocity.
Future<TestGesture> _slowDrag(
  WidgetTester tester,
  Offset start,
  Offset delta, {
  bool release = true,
}) async {
  final gesture = await tester.startGesture(start);
  // Beat the touch slop first so the whole delta moves the content.
  final slop = delta / delta.distance * (kTouchSlop + 1);
  await gesture.moveBy(slop);
  await tester.pump(const Duration(milliseconds: 16));
  const steps = 10;
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(delta / steps.toDouble());
    await tester.pump(const Duration(milliseconds: 16));
  }
  if (release) {
    // A still pointer for longer than the velocity tracker's horizon.
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.moveBy(Offset.zero);
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
  }
  return gesture;
}

Widget _app(Widget child) => TestApp(home: TestScaffold(body: child));

void main() {
  setUpAll(() async {
    _image = await createTestImage(width: 1, height: 1);
  });

  // -------------------------------------------------------------------
  // The bar slot
  // -------------------------------------------------------------------

  group('Viewfinder.thumbnailBar', () {
    for (final position in ViewfinderThumbnailPosition.values) {
      testWidgets('places the bar on the ${position.name} edge over a '
          'full-bleed pager', (tester) async {
        const barKey = Key('bar');
        final horizontal =
            position == ViewfinderThumbnailPosition.top ||
            position == ViewfinderThumbnailPosition.bottom;
        await tester.pumpWidget(
          _app(
            Viewfinder(
              itemCount: 3,
              thumbnailBar: ViewfinderBar(
                position: position,
                child: horizontal
                    ? const SizedBox(key: barKey, height: 50)
                    : const SizedBox(key: barKey, width: 50),
              ),
              itemBuilder: _childItem,
            ),
          ),
        );
        final bar = tester.getRect(find.byKey(barKey));
        final viewer = tester.getRect(find.byType(PageView));
        expect(viewer.size, tester.getSize(find.byType(Viewfinder)));
        switch (position) {
          case ViewfinderThumbnailPosition.bottom:
            expect(bar, Rect.fromLTRB(0, viewer.bottom - 50, 800, 600));
          case ViewfinderThumbnailPosition.top:
            expect(bar, const Rect.fromLTRB(0, 0, 800, 50));
          case ViewfinderThumbnailPosition.left:
            expect(bar, const Rect.fromLTRB(0, 0, 50, 600));
          case ViewfinderThumbnailPosition.right:
            expect(bar, const Rect.fromLTRB(750, 0, 800, 600));
        }
      });
    }

    testWidgets('a custom bar reads the gallery state with Viewfinder.of '
        'and rebuilds on a page change', (tester) async {
      final seen = <ViewfinderGalleryData>[];
      final controller = ViewfinderController();
      final chrome = ViewfinderChromeController();
      addTearDown(chrome.dispose);
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 4,
            controller: controller,
            chromeController: chrome,
            reverse: true,
            loop: true,
            pagerAxis: Axis.vertical,
            thumbnailBar: ViewfinderBar(
              position: ViewfinderThumbnailPosition.top,
              child: _Probe((context) => seen.add(Viewfinder.of(context))),
            ),
            itemBuilder: _childItem,
          ),
        ),
      );
      final first = seen.last;
      expect(first.controller, same(controller));
      expect(first.chromeController, same(chrome));
      expect(first.itemCount, 4);
      expect(first.currentIndex, 0);
      expect(first.loop, isTrue);
      expect(first.reverse, isTrue);
      expect(first.pagerAxis, Axis.vertical);
      expect(first.barPosition, ViewfinderThumbnailPosition.top);

      final builds = seen.length;
      controller.jumpTo(2);
      await tester.pump();
      expect(seen.length, builds + 1);
      expect(seen.last.currentIndex, 2);
    });

    testWidgets('a custom bar turns the page with the controller it reads', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 4,
            thumbnailBar: ViewfinderBar(
              child: Builder(
                builder: (context) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Viewfinder.of(context).controller.animateTo(2),
                  child: const SizedBox(key: Key('bar'), height: 40),
                ),
              ),
            ),
            itemBuilder: _childItem,
          ),
        ),
      );
      tester.takeAnnouncements();
      await tester.tap(
        find
            .ancestor(
              of: find.byKey(const Key('bar')),
              matching: find.byType(GestureDetector),
            )
            .first,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final page = tester.widget<PageView>(find.byType(PageView)).controller!;
      expect(page.page, inExclusiveRange(0.0, 2.0));
      await tester.pumpAndSettle();
      expect(page.page, 2.0);
      // Announced like any navigation (an animated turn announces each
      // page it crosses).
      expect(tester.takeAnnouncements().last.message, 'Photo 3 of 4');
    });

    testWidgets('chromeOverlays and page content read the same state; '
        'the controller is the gallery\'s own when none is given', (
      tester,
    ) async {
      final overlay = <ViewfinderGalleryData>[];
      final content = <ViewfinderGalleryData>[];
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 3,
            chromeOverlays: [
              _Probe((context) => overlay.add(Viewfinder.of(context))),
            ],
            itemBuilder: (context, i) => ViewfinderItem.child(
              contentKey: i,
              child: _Probe((context) => content.add(Viewfinder.of(context))),
            ),
          ),
        ),
      );
      expect(overlay.last, content.last);
      expect(overlay.last.hashCode, content.last.hashCode);
      expect(overlay.last.chromeController, isNull);
      expect(overlay.last.barPosition, isNull);
      overlay.last.controller.jumpTo(1);
      await tester.pump();
      expect(overlay.last.currentIndex, 1);
    });

    testWidgets('a zoom does not rebuild what reads the gallery state', (
      tester,
    ) async {
      var builds = 0;
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 2,
            chromeOverlays: [
              _Probe((context) {
                Viewfinder.of(context);
                builds++;
              }),
            ],
            itemBuilder: _childItem,
          ),
        ),
      );
      final before = builds;
      tester
          .widget<ViewfinderImage>(
            find.byWidgetPredicate((w) => w is ViewfinderImage).first,
          )
          .controller!
          .animateToScale(3);
      await tester.pumpAndSettle();
      expect(builds, before);
    });

    testWidgets('Viewfinder.of throws outside a gallery and in itemBuilder; '
        'maybeOf is null there', (tester) async {
      ViewfinderGalleryData? outside;
      var checked = 0;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              outside = Viewfinder.maybeOf(context);
              return Viewfinder(
                itemCount: 1,
                itemBuilder: (context, i) {
                  expect(Viewfinder.maybeOf(context), isNull);
                  expect(
                    () => Viewfinder.of(context),
                    throwsA(
                      isA<FlutterError>().having(
                        (e) => '$e',
                        'message',
                        contains('itemBuilder'),
                      ),
                    ),
                  );
                  checked++;
                  return _childItem(context, i);
                },
              );
            },
          ),
        ),
      );
      expect(outside, isNull);
      expect(checked, greaterThan(0));
    });

    testWidgets('page content reading the gallery state builds during a '
        'Hero flight', (tester) async {
      final reads = <ViewfinderGalleryData?>[];
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        TestApp(
          navigatorKey: navigator,
          home: const Center(
            child: Hero(tag: 'h', child: SizedBox(width: 40, height: 40)),
          ),
        ),
      );
      unawaited(
        navigator.currentState!.push(
          PageRouteBuilder<void>(
            pageBuilder: (context, _, _) => Viewfinder(
              itemCount: 1,
              itemBuilder: (context, i) => ViewfinderItem.child(
                contentKey: i,
                hero: const ViewfinderHero('h'),
                child: _Probe((context) => reads.add(Viewfinder.of(context))),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // The shuttle built the content too: more than the page's builds.
      expect(reads.length, greaterThan(1));
      expect(reads, everyElement(isNotNull));
    });

    testWidgets('controller calls from a widget disposed with the gallery '
        'are ignored', (tester) async {
      final controller = ViewfinderController();
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 3,
            controller: controller,
            chromeOverlays: [
              _OnDispose(() {
                controller.jumpTo(2);
                controller.animateTo(1);
              }),
            ],
            itemBuilder: _childItem,
          ),
        ),
      );
      await tester.pumpWidget(_app(const SizedBox()));
      expect(tester.takeException(), isNull);
    });

    /// A 10-px overlay hugging [position]'s edge, wrapped in [wrap].
    Widget edgeOverlay(
      ViewfinderThumbnailPosition position, {
      Widget Function(Widget child) wrap = _identity,
    }) {
      const overlayKey = Key('overlay');
      return switch (position) {
        ViewfinderThumbnailPosition.bottom => Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: wrap(const SizedBox(key: overlayKey, height: 10)),
        ),
        ViewfinderThumbnailPosition.top => Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: wrap(const SizedBox(key: overlayKey, height: 10)),
        ),
        ViewfinderThumbnailPosition.left => Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: wrap(const SizedBox(key: overlayKey, width: 10)),
        ),
        ViewfinderThumbnailPosition.right => Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          child: wrap(const SizedBox(key: overlayKey, width: 10)),
        ),
      };
    }

    /// Distance from the overlay to [position]'s edge of the 800×600
    /// gallery.
    double gapToEdge(Rect overlay, ViewfinderThumbnailPosition position) =>
        switch (position) {
          ViewfinderThumbnailPosition.bottom => 600 - overlay.bottom,
          ViewfinderThumbnailPosition.top => overlay.top,
          ViewfinderThumbnailPosition.left => overlay.left,
          ViewfinderThumbnailPosition.right => 800 - overlay.right,
        };

    Widget bar(ViewfinderThumbnailPosition position, double thickness) =>
        position == ViewfinderThumbnailPosition.top ||
            position == ViewfinderThumbnailPosition.bottom
        ? SizedBox(height: thickness)
        : SizedBox(width: thickness);

    for (final position in ViewfinderThumbnailPosition.values) {
      testWidgets('overlays clear a 70-px custom bar on the ${position.name} '
          'edge without a declared extent', (tester) async {
        await tester.pumpWidget(
          _app(
            Viewfinder(
              itemCount: 2,
              thumbnailBar: ViewfinderBar(
                position: position,
                child: bar(position, 70),
              ),
              chromeOverlays: [edgeOverlay(position)],
              itemBuilder: _childItem,
            ),
          ),
        );
        final overlay = tester.getRect(find.byKey(const Key('overlay')));
        expect(gapToEdge(overlay, position), 70);
      });
    }

    for (final position in ViewfinderThumbnailPosition.values) {
      for (final (thickness, expectedGap) in [
        // 48-px inset, 20-px bar: 28 px of the inset stay uncovered.
        (20.0, 20.0 + 28),
        // A bar thicker than the inset covers it entirely.
        (90.0, 90.0),
      ]) {
        testWidgets('${position.name}: an overlay SafeArea clears only the '
            'inset a ${thickness.toInt()}-px bar leaves uncovered', (
          tester,
        ) async {
          const inset = EdgeInsets.all(48);
          await tester.pumpWidget(
            TestApp(
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(800, 600),
                  padding: inset,
                  viewPadding: inset,
                ),
                child: Viewfinder(
                  itemCount: 2,
                  thumbnailBar: ViewfinderBar(
                    position: position,
                    child: bar(position, thickness),
                  ),
                  chromeOverlays: [
                    edgeOverlay(
                      position,
                      wrap: (child) => SafeArea(child: child),
                    ),
                  ],
                  itemBuilder: _childItem,
                ),
              ),
            ),
          );
          final overlay = tester.getRect(find.byKey(const Key('overlay')));
          expect(gapToEdge(overlay, position), expectedGap);
        });
      }
    }

    testWidgets('the overlay inset follows the bar when the gallery grows by '
        'as much as the bar in the same frame', (tester) async {
      // The overlays keep the same size: their inset follows the bar's
      // thickness, not their own size.
      const inset = EdgeInsets.only(bottom: 60);
      final barHeight = ValueNotifier<double>(20);
      final galleryHeight = ValueNotifier<double>(300);
      addTearDown(barHeight.dispose);
      addTearDown(galleryHeight.dispose);
      final insets = <double>[];
      final gallery = Viewfinder(
        itemCount: 2,
        thumbnailBar: ViewfinderBar(
          child: ValueListenableBuilder<double>(
            valueListenable: barHeight,
            builder: (context, height, _) => SizedBox(height: height),
          ),
        ),
        chromeOverlays: [
          Builder(
            builder: (context) {
              insets.add(MediaQuery.paddingOf(context).bottom);
              return const SizedBox.expand(key: Key('overlay'));
            },
          ),
        ],
        itemBuilder: _childItem,
      );

      /// The constraints the gallery lays its overlay slot out with.
      BoxConstraints slotConstraints() {
        var node = tester.renderObject(find.byKey(const Key('overlay')));
        while (node.parent is! RenderCustomMultiChildLayoutBox) {
          node = node.parent!;
        }
        return (node as RenderBox).constraints;
      }

      await tester.pumpWidget(
        TestApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(800, 600),
              padding: inset,
              viewPadding: inset,
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: ValueListenableBuilder<double>(
                valueListenable: galleryHeight,
                // The same gallery widget each time: only its size changes.
                child: gallery,
                builder: (context, height, gallery) =>
                    SizedBox(height: height, child: gallery),
              ),
            ),
          ),
        ),
      );
      expect(insets.last, 40);
      final thin = slotConstraints();
      barHeight.value = 30;
      galleryHeight.value = 310;
      await tester.pump();
      expect(insets.last, 30);
      // Same size, different thickness: unequal constraints.
      expect(slotConstraints(), isNot(thin));
      barHeight.value = 20;
      galleryHeight.value = 300;
      await tester.pump();
      expect(insets.last, 40);
      expect(slotConstraints(), thin);
      expect(slotConstraints().hashCode, thin.hashCode);
    });

    testWidgets('a custom bar shrinking to zero thickness and back keeps '
        "the overlays' state", (tester) async {
      final thickness = ValueNotifier<double>(50);
      addTearDown(thickness.dispose);
      final log = <String>[];
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<double>(
            valueListenable: thickness,
            builder: (context, height, _) => Viewfinder(
              itemCount: 2,
              thumbnailBar: ViewfinderBar(child: SizedBox(height: height)),
              chromeOverlays: [_LifecycleProbe(log)],
              itemBuilder: _childItem,
            ),
          ),
        ),
      );
      thickness.value = 0;
      await tester.pump();
      await tester.pump();
      thickness.value = 50;
      await tester.pump();
      await tester.pump();
      expect(log, ['init']);
    });

    testWidgets('hidden chrome fades a custom bar out and stops its taps', (
      tester,
    ) async {
      var taps = 0;
      final chrome = ViewfinderChromeController(initialVisible: false);
      addTearDown(chrome.dispose);
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 2,
            chromeController: chrome,
            thumbnailBar: ViewfinderBar(
              child: GestureDetector(
                onTap: () => taps++,
                child: const SizedBox(key: Key('bar'), height: 50),
              ),
            ),
            itemBuilder: _childItem,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final opacity = tester.widget<AnimatedOpacity>(
        find.ancestor(
          of: find.byKey(const Key('bar')),
          matching: find.byType(AnimatedOpacity),
        ),
      );
      expect(opacity.opacity, 0.0);
      await tester.tap(find.byKey(const Key('bar')), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 500));
      expect(taps, 0);
    });

    testWidgets("turning the strip on and off keeps the overlays' state", (
      tester,
    ) async {
      final log = <String>[];
      Widget build({required bool withBar}) => _app(
        Viewfinder(
          itemCount: 2,
          thumbnails: withBar ? const ViewfinderThumbnails() : null,
          chromeOverlays: [_LifecycleProbe(log)],
          itemBuilder: _childItem,
        ),
      );
      await tester.pumpWidget(build(withBar: false));
      await tester.pumpWidget(build(withBar: true));
      await tester.pump();
      await tester.pumpWidget(build(withBar: false));
      await tester.pump();
      expect(log, ['init']);
    });

    test('thumbnails and thumbnailBar are mutually exclusive', () {
      expect(
        () => Viewfinder(
          itemCount: 1,
          thumbnails: const ViewfinderThumbnails(),
          thumbnailBar: const ViewfinderBar(child: SizedBox()),
          itemBuilder: _childItem,
        ),
        throwsAssertionError,
      );
    });

    testWidgets('turning the bar on keeps the current page', (tester) async {
      final controller = ViewfinderController();
      Widget build({required bool withBar}) => _app(
        Viewfinder(
          itemCount: 6,
          controller: controller,
          thumbnails: withBar ? const ViewfinderThumbnails() : null,
          chromeOverlays: withBar
              ? const [Positioned(top: 0, child: SizedBox(height: 10))]
              : const [],
          itemBuilder: _childItem,
        ),
      );
      await tester.pumpWidget(build(withBar: false));
      controller.jumpTo(3);
      await tester.pumpAndSettle();
      final pageView = find.byType(PageView);
      final pagerState = tester.state(pageView);

      await tester.pumpWidget(build(withBar: true));
      await tester.pumpAndSettle();
      expect(identical(tester.state(pageView), pagerState), isTrue);
      expect(controller.currentIndex, 3);
      expect(
        tester.getCenter(find.byKey(ViewfinderKeys.page(3))).dx,
        closeTo(400, 0.1),
      );

      await tester.pumpWidget(build(withBar: false));
      await tester.pumpAndSettle();
      expect(identical(tester.state(pageView), pagerState), isTrue);
      expect(controller.currentIndex, 3);
    });
  });

  test('ViewfinderBar equality', () {
    // Not const, so each ViewfinderBar below is a distinct instance.
    final child = _OnDispose(() {});
    final child2 = _OnDispose(() {});
    expect(ViewfinderBar(child: child), ViewfinderBar(child: child));
    expect(
      ViewfinderBar(child: child).hashCode,
      ViewfinderBar(child: child).hashCode,
    );
    expect(
      ViewfinderBar(child: child),
      isNot(
        ViewfinderBar(position: ViewfinderThumbnailPosition.top, child: child),
      ),
    );
    expect(ViewfinderBar(child: child), isNot(ViewfinderBar(child: child2)));
  });

  test('ViewfinderThumbnails equality covers selectOnScroll', () {
    expect(
      const ViewfinderThumbnails(selectOnScroll: true),
      isNot(const ViewfinderThumbnails()),
    );
    expect(
      const ViewfinderThumbnails(selectOnScroll: true),
      const ViewfinderThumbnails(selectOnScroll: true),
    );
  });

  test('ViewfinderThumbnails geometry follows the shorthand position', () {
    const config = ViewfinderThumbnails(
      position: ViewfinderThumbnailPosition.left,
      padding: EdgeInsets.fromLTRB(1, 2, 3, 4),
    );
    expect(config.isHorizontal, isFalse);
    expect(config.crossExtent, 56 + 1 + 3);
    expect(const ViewfinderThumbnails().isHorizontal, isTrue);
  });

  // -------------------------------------------------------------------
  // The gallery's internal scrub calls (the built-in strip's)
  // -------------------------------------------------------------------

  group('scrub', () {
    const barSlot = Key('bar-slot');

    /// The gallery's internal calls, read from the bar slot.
    GalleryInternals internalsOf(WidgetTester tester) => tester
        .element(find.byKey(barSlot))
        .getInheritedWidgetOfExactType<GalleryInternalsScope>()!
        .internals;

    late List<int> resolved;
    late List<int> changes;
    late ViewfinderController controller;

    Widget gallery({
      bool loop = false,
      int itemCount = 10,
      ViewfinderChromeController? chrome,
      Widget Function(GalleryInternals internals)? bar,
      Key? key,
      Widget Function(Widget gallery)? wrap,
      ViewfinderMouseWheelBehavior mouseWheelBehavior =
          ViewfinderMouseWheelBehavior.zoom,
    }) => _app(
      (wrap ?? (g) => g)(
        Viewfinder(
          key: key,
          itemCount: itemCount,
          controller: controller,
          loop: loop,
          chromeController: chrome,
          mouseWheelBehavior: mouseWheelBehavior,
          // Only the current page is built, so every other resolve in
          // the log is a precache.
          allowImplicitScrolling: false,
          onPageChanged: changes.add,
          thumbnailBar: ViewfinderBar(
            child: Builder(
              key: barSlot,
              builder: (context) =>
                  bar?.call(GalleryInternalsScope.maybeOf(context)!) ??
                  const SizedBox(height: 40),
            ),
          ),
          itemBuilder: (context, i) =>
              ViewfinderItem(image: _RecordingImage(i, resolved)),
        ),
      ),
    );

    setUp(() {
      resolved = [];
      changes = [];
      controller = ViewfinderController();
    });

    testWidgets('the internals stay equal while the items do, and change '
        'with the item builder', (tester) async {
      await tester.pumpWidget(gallery());
      final before = internalsOf(tester);
      // The gallery rebuilds for a page change; its items do not change.
      controller.jumpTo(1);
      await tester.pump();
      final after = internalsOf(tester);
      expect(after, isNot(same(before)));
      expect(after, before);
      expect(after.hashCode, before.hashCode);
      // A new widget brings a new item builder.
      await tester.pumpWidget(gallery());
      expect(internalsOf(tester), isNot(before));
    });

    testWidgets('a scrub jumps without animating and reports the page', (
      tester,
    ) async {
      await tester.pumpWidget(gallery());
      internalsOf(tester).beginScrub().jumpTo(4);
      await tester.pump();
      expect(controller.currentIndex, 4);
      expect(changes, [4]);
      expect(
        tester.getCenter(find.byKey(ViewfinderKeys.page(4))).dx,
        closeTo(400, 0.1),
      );
    });

    testWidgets('a gallery moved to a new parent (GlobalKey) still takes '
        'scrubs and controller calls', (tester) async {
      final key = GlobalKey();
      await tester.pumpWidget(gallery(key: key));
      // A different parent widget type: the framework deactivates the
      // gallery's element and reactivates it under the new parent.
      await tester.pumpWidget(
        gallery(
          key: key,
          wrap: (g) => ColoredBox(color: const Color(0x00000000), child: g),
        ),
      );
      final scrub = internalsOf(tester).beginScrub()..jumpTo(4);
      await tester.pump();
      expect(controller.currentIndex, 4);
      scrub.end();
      await tester.pump();
      controller.jumpTo(2);
      await tester.pump();
      expect(controller.currentIndex, 2);
    });

    testWidgets('precache and the announcement wait for the end of the '
        'scrub', (tester) async {
      await tester.pumpWidget(gallery());
      tester.takeAnnouncements();
      resolved.clear();

      final scrub = internalsOf(tester).beginScrub()..jumpTo(3);
      await tester.pump();
      scrub.jumpTo(5);
      await tester.pump();
      expect(resolved, containsAll([3, 5]));
      expect(resolved, isNot(contains(4)));
      expect(resolved, isNot(contains(6)));
      expect(tester.takeAnnouncements(), isEmpty);

      scrub.end();
      await tester.pump();
      expect(resolved, containsAll([4, 6]));
      final announcements = tester.takeAnnouncements();
      expect(announcements, hasLength(1));
      expect(announcements.single.message, 'Photo 6 of 10');
    });

    testWidgets('the end of a scrub stays silent when the scrub returns to '
        'its start', (tester) async {
      await tester.pumpWidget(gallery());
      tester.takeAnnouncements();
      final scrub = internalsOf(tester).beginScrub()..jumpTo(3);
      await tester.pump();
      scrub.jumpTo(0);
      await tester.pump();
      scrub.end();
      await tester.pump();
      expect(tester.takeAnnouncements(), isEmpty);
    });

    testWidgets('a navigation that is not a scrub ends a scrub the bar '
        'never ended', (tester) async {
      await tester.pumpWidget(gallery());
      final scrub = internalsOf(tester).beginScrub()..jumpTo(3);
      await tester.pump();
      resolved.clear();
      controller.jumpTo(6);
      expect(scrub.isActive, isFalse);
      await tester.pump();
      expect(resolved, containsAll([5, 7]));
    });

    testWidgets('a scrub ended by another navigation does nothing more; a '
        'new scrub acts', (tester) async {
      await tester.pumpWidget(gallery());
      final scrub = internalsOf(tester).beginScrub()..jumpTo(3);
      await tester.pump();
      controller.jumpTo(6);
      // Before the strip rebuilds with the new page.
      scrub.jumpTo(4);
      await tester.pump();
      scrub.jumpTo(4);
      await tester.pump();
      expect(controller.currentIndex, 6);
      tester.takeAnnouncements();
      scrub.end();
      await tester.pump();
      // The navigation that ended the scrub already announced its page.
      expect(tester.takeAnnouncements(), isEmpty);
      final next = internalsOf(tester).beginScrub()..jumpTo(4);
      expect(next.isActive, isTrue);
      await tester.pump();
      expect(controller.currentIndex, 4);
    });

    testWidgets('a newer scrub replaces the one in progress', (tester) async {
      await tester.pumpWidget(gallery());
      final first = internalsOf(tester).beginScrub();
      final second = internalsOf(tester).beginScrub();
      expect(first.isActive, isFalse);
      expect(second.isActive, isTrue);
      first.jumpTo(3);
      await tester.pump();
      expect(controller.currentIndex, 0);
    });

    for (final (name, navigate)
        in <(String, Future<void> Function(WidgetTester))>[
          (
            'an arrow key',
            (tester) => tester.sendKeyEvent(LogicalKeyboardKey.arrowRight),
          ),
          ('controller.animateTo', (tester) async => controller.animateTo(4)),
          (
            'wheel paging',
            (tester) async {
              final pointer = TestPointer(1, PointerDeviceKind.mouse);
              await tester.sendEventToBinding(
                pointer.hover(tester.getCenter(find.byType(PageView))),
              );
              await tester.sendEventToBinding(
                pointer.scroll(const Offset(120, 0)),
              );
            },
          ),
        ]) {
      testWidgets('$name ends a scrub', (tester) async {
        await tester.pumpWidget(
          gallery(mouseWheelBehavior: ViewfinderMouseWheelBehavior.paging),
        );
        final scrub = internalsOf(tester).beginScrub()..jumpTo(3);
        await tester.pump();
        resolved.clear();
        await navigate(tester);
        await tester.pumpAndSettle();
        expect(controller.currentIndex, 4);
        expect(resolved, containsAll([3, 5]));
        expect(scrub.isActive, isFalse);
      });
    }

    testWidgets('the end of a scrub precaches and announces at once, '
        'without waiting for a frame', (tester) async {
      await tester.pumpWidget(gallery());
      final scrub = internalsOf(tester).beginScrub()..jumpTo(3);
      await tester.pumpAndSettle();
      tester.takeAnnouncements();
      resolved.clear();
      scrub.end();
      expect(resolved, containsAll([2, 4]));
      expect(tester.takeAnnouncements().single.message, 'Photo 4 of 10');
    });

    testWidgets('a scrub to the current page stops a page turn in flight', (
      tester,
    ) async {
      await tester.pumpWidget(gallery());
      controller.animateTo(8);
      internalsOf(tester).beginScrub().jumpTo(0);
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 0);
    });

    testWidgets('a gallery leaving the tree ends its scrub and detaches its '
        'controller', (tester) async {
      final key = GlobalKey();
      await tester.pumpWidget(gallery(key: key));
      final scrub = internalsOf(tester).beginScrub();
      // Reparenting deactivates the gallery for the rest of this build.
      await tester.pumpWidget(
        gallery(
          key: key,
          wrap: (g) => ColoredBox(
            color: const Color(0x00000000),
            child: Builder(
              builder: (context) {
                // Runs while the gallery is deactivated: neither call
                // touches the inactive element.
                expect(scrub.isActive, isFalse);
                scrub.jumpTo(4);
                controller.jumpTo(4);
                return g;
              },
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(controller.currentIndex, 0);
    });

    testWidgets('a swipe on the pager ends a scrub the bar never ended', (
      tester,
    ) async {
      await tester.pumpWidget(gallery());
      final scrub = internalsOf(tester).beginScrub()..jumpTo(3);
      await tester.pump();
      resolved.clear();
      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 4);
      expect(resolved, containsAll([3, 5]));
      expect(scrub.isActive, isFalse);
    });

    testWidgets('a bar ending its scrub while the gallery unmounts does '
        'not throw', (tester) async {
      await tester.pumpWidget(gallery(bar: (g) => _EndScrubOnDispose(g)));
      await tester.tap(find.byKey(const Key('scrub')));
      await tester.pump();
      expect(controller.currentIndex, 3);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('loop: a scrub travels the short way round', (tester) async {
      await tester.pumpWidget(gallery(loop: true, itemCount: 6));
      final page = tester.widget<PageView>(find.byType(PageView)).controller!;
      final start = page.page!;
      internalsOf(tester).beginScrub().jumpTo(5);
      await tester.pump();
      expect(page.page, start - 1);
      expect(controller.currentIndex, 5);
    });

    testWidgets('a scrub keeps the chrome up while it lasts', (tester) async {
      final chrome = ViewfinderChromeController(
        autoHideAfter: const Duration(seconds: 1),
      );
      addTearDown(chrome.dispose);
      await tester.pumpWidget(gallery(chrome: chrome));
      final scrub = internalsOf(tester).beginScrub();
      for (var i = 0; i < 5; i++) {
        scrub.jumpTo(1);
        await tester.pump(const Duration(milliseconds: 600));
      }
      expect(chrome.visible, isTrue);
      scrub.end();
      await tester.pump(const Duration(milliseconds: 1100));
      expect(chrome.visible, isFalse);
    });
  });

  // -------------------------------------------------------------------
  // ViewfinderThumbnailStrip
  // -------------------------------------------------------------------

  testWidgets('a free strip keeps where the user scrolled it when its '
      'scrollable makes a new position', (tester) async {
    final ratio = ValueNotifier<double>(1);
    addTearDown(ratio.dispose);
    await tester.pumpWidget(
      ValueListenableBuilder<double>(
        valueListenable: ratio,
        child: _app(
          const Viewfinder(
            itemCount: 30,
            thumbnails: ViewfinderThumbnails(safeArea: false),
            itemBuilder: _childItem,
          ),
        ),
        builder: (context, dpr, child) => MediaQuery(
          data: MediaQueryData(
            size: const Size(800, 600),
            devicePixelRatio: dpr,
          ),
          child: child!,
        ),
      ),
    );
    await tester.drag(
      find.byType(ViewfinderThumbnailStrip),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
    final scrolled = _stripPosition(tester);
    expect(scrolled.pixels, greaterThan(0));
    // The Scrollable depends on the device pixel ratio: a new one makes
    // it create a new position.
    ratio.value = 2;
    await tester.pump();
    expect(_stripPosition(tester), isNot(same(scrolled)));
    expect(_stripPosition(tester).pixels, scrolled.pixels);
  });

  testWidgets('a strip in a left bar lays out vertically whatever its config '
      'position says', (tester) async {
    await tester.pumpWidget(
      _app(
        const Viewfinder(
          itemCount: 4,
          thumbnailBar: ViewfinderBar(
            position: ViewfinderThumbnailPosition.left,
            child: ViewfinderThumbnailStrip(),
          ),
          itemBuilder: _childItem,
        ),
      ),
    );
    final t0 = _tileCenter(tester, 0);
    final t1 = _tileCenter(tester, 1);
    expect(t1.dx, t0.dx);
    expect(t1.dy - t0.dy, _extent);
    expect(t0.dx, lessThan(100));
  });

  testWidgets('a strip outside the bar slot follows its config position, '
      'next to a custom bar on another edge', (tester) async {
    await tester.pumpWidget(
      _app(
        const Viewfinder(
          itemCount: 4,
          thumbnailBar: ViewfinderBar(
            position: ViewfinderThumbnailPosition.left,
            child: SizedBox(width: 30),
          ),
          chromeOverlays: [
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ViewfinderThumbnailStrip(),
            ),
          ],
          itemBuilder: _childItem,
        ),
      ),
    );
    final t0 = _tileCenter(tester, 0);
    final t1 = _tileCenter(tester, 1);
    expect(t1.dy, t0.dy);
    expect(t1.dx - t0.dx, _extent);
    expect(t0.dy, greaterThan(500));
  });

  testWidgets('a strip outside the bar slot follows a change of its config '
      'position', (tester) async {
    Widget build(ViewfinderThumbnailPosition position) => _app(
      Viewfinder(
        itemCount: 4,
        chromeOverlays: [
          Positioned.fill(
            child: Align(
              alignment: Alignment.topLeft,
              child: ViewfinderThumbnailStrip(
                config: ViewfinderThumbnails(position: position),
              ),
            ),
          ),
        ],
        itemBuilder: _childItem,
      ),
    );
    await tester.pumpWidget(build(ViewfinderThumbnailPosition.bottom));
    expect(_tileCenter(tester, 1).dx - _tileCenter(tester, 0).dx, _extent);
    await tester.pumpWidget(build(ViewfinderThumbnailPosition.left));
    await tester.pumpAndSettle();
    expect(_tileCenter(tester, 1).dy - _tileCenter(tester, 0).dy, _extent);
    expect(_tileCenter(tester, 1).dx, _tileCenter(tester, 0).dx);
  });

  testWidgets('a scrubbing strip in chromeOverlays announces once while the '
      'app rebuilds the gallery on every page change', (tester) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => Viewfinder(
            itemCount: 20,
            controller: controller,
            onPageChanged: (_) => setState(() {}),
            chromeOverlays: const [
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ViewfinderThumbnailStrip(
                  config: ViewfinderThumbnails(
                    selectOnScroll: true,
                    safeArea: false,
                  ),
                ),
              ),
            ],
            itemBuilder: _childItem,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.takeAnnouncements();
    final strip = tester.getCenter(find.byType(ViewfinderThumbnailStrip));
    await _slowDrag(tester, strip, const Offset(-3 * _extent, 0));
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 3);
    expect(
      [for (final a in tester.takeAnnouncements()) a.message],
      ['Photo 4 of 20'],
    );
  });

  group('spacing sits on the trailing side in scroll order', () {
    for (final (name, rtl, reverse, padding) in [
      ('LTR', false, false, const EdgeInsets.all(8)),
      ('reverse', false, true, const EdgeInsets.all(8)),
      ('RTL', true, false, const EdgeInsets.all(8)),
      ('RTL + reverse', true, true, const EdgeInsets.all(8)),
      ('RTL, asymmetric padding', true, false, const EdgeInsets.only(left: 40)),
      (
        'reverse, asymmetric padding',
        false,
        true,
        const EdgeInsets.only(left: 40),
      ),
    ]) {
      testWidgets('$name: the selected tile is centred exactly', (
        tester,
      ) async {
        final controller = ViewfinderController();
        await tester.pumpWidget(
          _app(
            Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: Viewfinder(
                itemCount: 30,
                controller: controller,
                reverse: reverse,
                thumbnails: ViewfinderThumbnails(
                  padding: padding,
                  safeArea: false,
                ),
                itemBuilder: _childItem,
              ),
            ),
          ),
        );
        controller.jumpTo(15);
        await tester.pumpAndSettle();
        expect(_tileCenter(tester, 15).dx, closeTo(400, 0.01));
      });
    }
  });

  // -------------------------------------------------------------------
  // selectOnScroll
  // -------------------------------------------------------------------

  group('selectOnScroll', () {
    late ViewfinderController controller;
    late List<int> changes;

    Widget gallery({
      bool rtl = false,
      bool reverse = false,
      ViewfinderThumbnails thumbnails = const ViewfinderThumbnails(
        selectOnScroll: true,
        safeArea: false,
      ),
      int itemCount = 20,
      ScrollBehavior? scrollBehavior,
    }) {
      Widget viewer = Viewfinder(
        itemCount: itemCount,
        controller: controller,
        reverse: reverse,
        onPageChanged: changes.add,
        thumbnails: thumbnails,
        itemBuilder: _childItem,
      );
      if (scrollBehavior != null) {
        viewer = ScrollConfiguration(behavior: scrollBehavior, child: viewer);
      }
      return _app(
        Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: viewer,
        ),
      );
    }

    Offset stripCenter(WidgetTester tester) =>
        tester.getCenter(find.byType(ViewfinderThumbnailStrip));

    setUp(() {
      controller = ViewfinderController();
      changes = [];
    });

    testWidgets('the first tile starts centred', (tester) async {
      await tester.pumpWidget(gallery());
      await tester.pumpAndSettle();
      expect(_stripPosition(tester).pixels, 0);
      expect(_tileCenter(tester, 0).dx, closeTo(400, 0.01));
    });

    testWidgets('the last tile can be centred', (tester) async {
      await tester.pumpWidget(gallery());
      controller.jumpTo(19);
      await tester.pumpAndSettle();
      expect(_stripPosition(tester).pixels, closeTo(19 * _extent, 0.5));
      expect(_tileCenter(tester, 19).dx, closeTo(400, 0.5));
    });

    testWidgets('the current tile is centred in the first frame', (
      tester,
    ) async {
      controller = ViewfinderController(initialIndex: 10);
      await tester.pumpWidget(gallery());
      expect(_stripPosition(tester).pixels, closeTo(10 * _extent, 0.5));
    });

    testWidgets('a strip first laid out with no length centres the current '
        'tile once it has one', (tester) async {
      controller = ViewfinderController(initialIndex: 10);
      final width = ValueNotifier<double>(0);
      addTearDown(width.dispose);
      await tester.pumpWidget(
        ValueListenableBuilder<double>(
          valueListenable: width,
          child: gallery(),
          builder: (context, w, child) => Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: w, child: child),
          ),
        ),
      );
      width.value = 800;
      await tester.pump();
      expect(_tileCenter(tester, 10).dx, closeTo(400, 0.5));
    });

    testWidgets('with animations disabled the strip jumps to a new page', (
      tester,
    ) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 600),
            disableAnimations: true,
          ),
          child: gallery(),
        ),
      );
      controller.jumpTo(10);
      await tester.pump();
      expect(_stripPosition(tester).pixels, closeTo(10 * _extent, 0.5));
    });

    testWidgets('the strip follows a controller swapped into the gallery', (
      tester,
    ) async {
      await tester.pumpWidget(gallery());
      controller = ViewfinderController();
      await tester.pumpWidget(gallery());
      controller.jumpTo(7);
      await tester.pumpAndSettle();
      expect(_stripPosition(tester).pixels, closeTo(7 * _extent, 0.5));
    });

    testWidgets('the strip calls itemBuilder with each tile its own context', (
      tester,
    ) async {
      final inStrip = <bool>[];
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 3,
            thumbnails: const ViewfinderThumbnails(),
            itemBuilder: (context, i) {
              inStrip.add(
                context
                        .findAncestorWidgetOfExactType<
                          ViewfinderThumbnailStrip
                        >() !=
                    null,
              );
              return _childItem(context, i);
            },
          ),
        ),
      );
      // The pages get the gallery's own context, the tiles their own.
      expect(inStrip, containsAll([true, false]));
    });

    testWidgets('dragging by n tiles selects page n and centres its tile', (
      tester,
    ) async {
      await tester.pumpWidget(gallery());
      await tester.pumpAndSettle();
      await _slowDrag(
        tester,
        stripCenter(tester),
        const Offset(-3 * _extent, 0),
      );
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 3);
      expect(_stripPosition(tester).pixels, closeTo(3 * _extent, 0.5));
      expect(_tileCenter(tester, 3).dx, closeTo(400, 0.5));
    });

    testWidgets('a drag that never moves the strip ends its session, so the '
        'strip follows the next page change', (tester) async {
      await tester.pumpWidget(gallery());
      await tester.pumpAndSettle();
      // Past the slop, then released where the drag started.
      final gesture = await tester.startGesture(stripCenter(tester));
      await gesture.moveBy(const Offset(-(kTouchSlop + 1), 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 0);
      controller.jumpTo(10);
      await tester.pumpAndSettle();
      expect(_tileCenter(tester, 10).dx, closeTo(400, 0.5));
    });

    testWidgets('the page follows the finger before it lifts', (tester) async {
      await tester.pumpWidget(gallery());
      await tester.pumpAndSettle();
      final gesture = await _slowDrag(
        tester,
        stripCenter(tester),
        const Offset(-2 * _extent, 0),
        release: false,
      );
      expect(controller.currentIndex, 2);
      expect(changes, [1, 2]);
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('a fling settles on a tile and selects it', (tester) async {
      await tester.pumpWidget(gallery());
      await tester.pumpAndSettle();
      await tester.fling(
        find.byType(ViewfinderThumbnailStrip),
        const Offset(-300, 0),
        1500,
      );
      await tester.pumpAndSettle();
      final pixels = _stripPosition(tester).pixels;
      final index = (pixels / _extent).round();
      expect(index, greaterThan(0));
      expect(pixels, closeTo(index * _extent, 0.5));
      expect(controller.currentIndex, index);
    });

    testWidgets('under app physics that never coast, a fling snaps to the '
        'tile nearest the release point', (tester) async {
      await tester.pumpWidget(
        gallery(scrollBehavior: const _NoCoastBehavior()),
      );
      await tester.pumpAndSettle();
      // A 300-px fling (its events carry timestamps, so the release has
      // velocity). Without coasting the strip rests where the finger
      // left it, less the touch slop, then snaps: 282 px → tile 5.
      await tester.fling(
        find.byType(ViewfinderThumbnailStrip),
        const Offset(-300, 0),
        3000,
      );
      await tester.pumpAndSettle();
      expect(_stripPosition(tester).pixels, closeTo(5 * _extent, 0.5));
      expect(controller.currentIndex, 5);
    });

    testWidgets('a mouse wheel scroll snaps and selects', (tester) async {
      await tester.pumpWidget(gallery());
      await tester.pumpAndSettle();
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(stripCenter(tester)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(130, 0)));
      await tester.pumpAndSettle();
      expect(_stripPosition(tester).pixels, closeTo(2 * _extent, 0.5));
      expect(controller.currentIndex, 2);
    });

    testWidgets('swiping the pager re-centres the strip without an extra '
        'selection', (tester) async {
      await tester.pumpWidget(gallery());
      await tester.pumpAndSettle();
      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
      await tester.pumpAndSettle();
      expect(changes, [1]);
      expect(controller.currentIndex, 1);
      expect(_stripPosition(tester).pixels, closeTo(_extent, 0.5));
    });

    testWidgets('tapping a tile still animates the pager there', (
      tester,
    ) async {
      await tester.pumpWidget(gallery());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ViewfinderKeys.thumbnail(2)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final page = tester.widget<PageView>(find.byType(PageView)).controller!;
      expect(page.page, inExclusiveRange(0.0, 2.0));
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 2);
      expect(_stripPosition(tester).pixels, closeTo(2 * _extent, 0.5));
    });

    for (final (name, rtl, reverse, position, drag) in [
      (
        'reverse',
        false,
        true,
        ViewfinderThumbnailPosition.bottom,
        const Offset(3 * _extent, 0),
      ),
      (
        'RTL',
        true,
        false,
        ViewfinderThumbnailPosition.bottom,
        const Offset(3 * _extent, 0),
      ),
      (
        'vertical (left)',
        false,
        false,
        ViewfinderThumbnailPosition.left,
        const Offset(0, -3 * _extent),
      ),
      (
        'vertical (left), reverse',
        false,
        true,
        ViewfinderThumbnailPosition.left,
        const Offset(0, 3 * _extent),
      ),
    ]) {
      testWidgets('$name: the tile under the centre becomes current', (
        tester,
      ) async {
        await tester.pumpWidget(
          gallery(
            rtl: rtl,
            reverse: reverse,
            thumbnails: ViewfinderThumbnails(
              position: position,
              selectOnScroll: true,
              safeArea: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _slowDrag(tester, stripCenter(tester), drag);
        await tester.pumpAndSettle();
        expect(controller.currentIndex, 3);
        final center = _tileCenter(tester, 3);
        final strip = stripCenter(tester);
        if (position == ViewfinderThumbnailPosition.left) {
          expect(center.dy, closeTo(strip.dy, 0.5));
        } else {
          expect(center.dx, closeTo(strip.dx, 0.5));
        }
      });
    }

    testWidgets('without the flag the strip neither snaps nor selects', (
      tester,
    ) async {
      await tester.pumpWidget(
        gallery(thumbnails: const ViewfinderThumbnails(safeArea: false)),
      );
      await tester.pumpAndSettle();
      await _slowDrag(tester, stripCenter(tester), const Offset(-130, 0));
      await tester.pumpAndSettle();
      expect(_stripPosition(tester).pixels, closeTo(130, 0.5));
      expect(controller.currentIndex, 0);
      expect(changes, isEmpty);
    });

    testWidgets('snap points follow a tile size change', (tester) async {
      await tester.pumpWidget(gallery());
      await tester.pumpWidget(
        gallery(
          thumbnails: const ViewfinderThumbnails(
            size: 76,
            selectOnScroll: true,
            safeArea: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _slowDrag(tester, stripCenter(tester), const Offset(-160, 0));
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 2);
      expect(_stripPosition(tester).pixels, closeTo(160, 0.5));
    });

    testWidgets('a page change made mid-scrub wins over the release', (
      tester,
    ) async {
      await tester.pumpWidget(gallery());
      await tester.pumpAndSettle();
      final gesture = await _slowDrag(
        tester,
        stripCenter(tester),
        const Offset(-2 * _extent, 0),
        release: false,
      );
      expect(controller.currentIndex, 2);
      controller.jumpTo(10);
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 10);
      expect(_stripPosition(tester).pixels, closeTo(10 * _extent, 0.5));
    });

    testWidgets('a page change made while the finger keeps moving wins', (
      tester,
    ) async {
      await tester.pumpWidget(gallery());
      await tester.pumpAndSettle();
      final gesture = await _slowDrag(
        tester,
        stripCenter(tester),
        const Offset(-2 * _extent, 0),
        release: false,
      );
      expect(controller.currentIndex, 2);
      controller.jumpTo(10);
      // The next pointer move reaches the strip before the gallery
      // rebuilds it with the new page.
      await gesture.moveBy(const Offset(-4, 0));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.moveBy(Offset.zero);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 10);
      expect(_stripPosition(tester).pixels, closeTo(10 * _extent, 0.5));
    });

    testWidgets('a page change made while the strip coasts wins', (
      tester,
    ) async {
      await tester.pumpWidget(gallery(itemCount: 60));
      await tester.pumpAndSettle();
      await tester.fling(
        find.byType(ViewfinderThumbnailStrip),
        const Offset(-300, 0),
        3000,
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(_stripPosition(tester).activity, isA<BallisticScrollActivity>());
      controller.jumpTo(40);
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 40);
      expect(_stripPosition(tester).pixels, closeTo(40 * _extent, 0.5));
    });

    testWidgets('a swipe on the pager while the strip coasts wins', (
      tester,
    ) async {
      await tester.pumpWidget(gallery(itemCount: 60));
      await tester.pumpAndSettle();
      await tester.fling(
        find.byType(ViewfinderThumbnailStrip),
        const Offset(-300, 0),
        3000,
      );
      await tester.pump(const Duration(milliseconds: 50));
      final gesture = await tester.startGesture(const Offset(400, 200));
      await gesture.moveBy(const Offset(-(kTouchSlop + 1), 0));
      // The pager's drag has started; the strip keeps coasting.
      final before = controller.currentIndex;
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(-50, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.currentIndex, before + 1);
      expect(
        _stripPosition(tester).pixels,
        closeTo((before + 1) * _extent, 0.5),
      );
    });

    testWidgets('a rebuild before the first scroll update keeps the drag', (
      tester,
    ) async {
      final rebuilds = ValueNotifier<int>(0);
      addTearDown(rebuilds.dispose);
      await tester.pumpWidget(
        ValueListenableBuilder<int>(
          valueListenable: rebuilds,
          builder: (context, _, _) => gallery(),
        ),
      );
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(stripCenter(tester));
      await gesture.moveBy(const Offset(-(kTouchSlop + 1), 0));
      rebuilds.value++;
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(-3 * _extent / 10, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.moveBy(Offset.zero);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 3);
    });

    group('a config rebuilt inline (closures make it unequal every build)', () {
      late ValueNotifier<int> rebuilds;

      setUp(() => rebuilds = ValueNotifier<int>(0));
      tearDown(() => rebuilds.dispose());

      Widget inlineGallery({ValueChanged<int>? onPageChanged}) => _app(
        ValueListenableBuilder<int>(
          valueListenable: rebuilds,
          builder: (context, _, _) => Viewfinder(
            itemCount: 60,
            controller: controller,
            onPageChanged: onPageChanged,
            thumbnails: ViewfinderThumbnails(
              safeArea: false,
              semanticLabelBuilder: (index, selected) => 'T$index',
            ),
            itemBuilder: _childItem,
          ),
        ),
      );

      testWidgets('leaves a free strip where the user scrolled it', (
        tester,
      ) async {
        await tester.pumpWidget(inlineGallery());
        await tester.pumpAndSettle();
        await _slowDrag(tester, stripCenter(tester), const Offset(-300, 0));
        await tester.pumpAndSettle();
        expect(_stripPosition(tester).pixels, closeTo(300, 0.5));
        rebuilds.value++;
        await tester.pumpAndSettle();
        expect(_stripPosition(tester).pixels, closeTo(300, 0.5));
      });

      testWidgets('still animates the strip to a new page', (tester) async {
        await tester.pumpWidget(
          inlineGallery(onPageChanged: (_) => rebuilds.value++),
        );
        await tester.pumpAndSettle();
        controller.jumpTo(15);
        await tester.pump();
        await tester.pump();
        // Padding 8, then tile 15's centre on the 800-px screen's centre.
        const settled = 8 + 15 * _extent + 28 - 400;
        expect(_stripPosition(tester).pixels, lessThan(settled));
        await tester.pumpAndSettle();
        expect(_stripPosition(tester).pixels, closeTo(settled, 0.5));
      });
    });

    testWidgets('turning selectOnScroll off mid-drag leaves the strip '
        'following the page', (tester) async {
      final scrub = ValueNotifier<bool>(true);
      addTearDown(scrub.dispose);
      await tester.pumpWidget(
        ValueListenableBuilder<bool>(
          valueListenable: scrub,
          builder: (context, selectOnScroll, _) => gallery(
            itemCount: 60,
            thumbnails: ViewfinderThumbnails(
              selectOnScroll: selectOnScroll,
              safeArea: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final gesture = await _slowDrag(
        tester,
        stripCenter(tester),
        const Offset(-2 * _extent, 0),
        release: false,
      );
      scrub.value = false;
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      controller.jumpTo(15);
      await tester.pumpAndSettle();
      // Free strip: padding 8, tile 15 centred on the 800-px screen.
      expect(
        _stripPosition(tester).pixels,
        closeTo(8 + 15 * _extent - 372, 0.5),
      );
      expect(_tileCenter(tester, 15).dx, closeTo(400, 0.5));
    });

    testWidgets('a screen reader bringing a tile into view does not select '
        'it', (tester) async {
      await tester.pumpWidget(gallery());
      await tester.pumpAndSettle();
      // Tile 8 is built in the strip's cache, past its right end.
      final tile = find.byKey(ViewfinderKeys.thumbnail(8), skipOffstage: false);
      expect(tester.getRect(tile).left, greaterThan(800));
      tester.renderObject(tile).showOnScreen();
      await tester.pumpAndSettle();
      expect(_stripPosition(tester).pixels, greaterThan(0));
      expect(controller.currentIndex, 0);
      expect(changes, isEmpty);
    });

    testWidgets('wheel scrubbing announces each page it stops on once', (
      tester,
    ) async {
      await tester.pumpWidget(gallery());
      await tester.pumpAndSettle();
      tester.takeAnnouncements();
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(stripCenter(tester)));
      for (var i = 0; i < 6; i++) {
        await tester.sendEventToBinding(pointer.scroll(const Offset(50, 0)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      final messages = [for (final a in tester.takeAnnouncements()) a.message];
      expect(messages, isNotEmpty);
      for (var i = 1; i < messages.length; i++) {
        expect(messages[i], isNot(messages[i - 1]), reason: '$messages');
      }
      expect(messages.last, 'Photo ${controller.currentIndex + 1} of 20');
    });

    testWidgets('removing the strip mid-scrub still precaches and announces '
        'the page', (tester) async {
      final resolved = <int>[];
      Widget build({required bool withStrip}) => _app(
        Viewfinder(
          itemCount: 20,
          controller: controller,
          allowImplicitScrolling: false,
          thumbnails: withStrip
              ? const ViewfinderThumbnails(
                  selectOnScroll: true,
                  safeArea: false,
                )
              : null,
          itemBuilder: (context, i) =>
              ViewfinderItem(image: _RecordingImage(i, resolved)),
        ),
      );
      await tester.pumpWidget(build(withStrip: true));
      await tester.pumpAndSettle();
      tester.takeAnnouncements();
      final gesture = await _slowDrag(
        tester,
        stripCenter(tester),
        const Offset(-2 * _extent, 0),
        release: false,
      );
      expect(controller.currentIndex, 2);
      resolved.clear();
      await tester.pumpWidget(build(withStrip: false));
      await tester.pump();
      expect(resolved, containsAll([1, 3]));
      expect(
        [for (final a in tester.takeAnnouncements()) a.message],
        ['Photo 3 of 20'],
      );
      await gesture.up();
    });

    testWidgets('unmounting the gallery mid-drag does not throw', (
      tester,
    ) async {
      await tester.pumpWidget(gallery());
      await tester.pumpAndSettle();
      final gesture = await _slowDrag(
        tester,
        stripCenter(tester),
        const Offset(-2 * _extent, 0),
        release: false,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
      await gesture.up();
    });
  });
}

/// App-level scroll behaviour whose physics never coast after a release.
class _NoCoastBehavior extends ScrollBehavior {
  const _NoCoastBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const _NoCoastPhysics();
}

class _NoCoastPhysics extends ClampingScrollPhysics {
  const _NoCoastPhysics({super.parent});

  @override
  _NoCoastPhysics applyTo(ScrollPhysics? ancestor) =>
      _NoCoastPhysics(parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) => null;
}

Widget _identity(Widget child) => child;

/// Logs its State's lifecycle.
class _LifecycleProbe extends StatefulWidget {
  const _LifecycleProbe(this.log);

  final List<String> log;

  @override
  State<_LifecycleProbe> createState() => _LifecycleProbeState();
}

class _LifecycleProbeState extends State<_LifecycleProbe> {
  @override
  void initState() {
    super.initState();
    widget.log.add('init');
  }

  @override
  void dispose() {
    widget.log.add('dispose');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// A bar that starts a scrub to page 3 when tapped, and ends its scrub
/// when it is disposed, as the strip does.
class _EndScrubOnDispose extends StatefulWidget {
  const _EndScrubOnDispose(this.internals);

  final GalleryInternals internals;

  @override
  State<_EndScrubOnDispose> createState() => _EndScrubOnDisposeState();
}

class _EndScrubOnDisposeState extends State<_EndScrubOnDispose> {
  GalleryScrub? _scrub;

  @override
  void dispose() {
    _scrub?.end();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: const Key('scrub'),
    behavior: HitTestBehavior.opaque,
    onTap: () => _scrub = widget.internals.beginScrub()..jumpTo(3),
    child: const SizedBox(height: 40),
  );
}

/// Calls [onBuild] with its context on every build.
class _Probe extends StatelessWidget {
  const _Probe(this.onBuild);

  final void Function(BuildContext context) onBuild;

  @override
  Widget build(BuildContext context) {
    onBuild(context);
    return const SizedBox.expand();
  }
}

/// Runs [onDispose] when it is disposed.
class _OnDispose extends StatefulWidget {
  const _OnDispose(this.onDispose);

  final VoidCallback onDispose;

  @override
  State<_OnDispose> createState() => _OnDisposeState();
}

class _OnDisposeState extends State<_OnDispose> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
