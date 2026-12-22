import 'dart:async';
import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewfinder/src/internal/dismissible.dart';
import 'package:viewfinder/src/internal/page_indicator_overlay.dart';
import 'package:viewfinder/src/internal/zoomable_viewport.dart';
import 'package:viewfinder/viewfinder.dart';

import 'app_support.dart';
import 'image_support.dart';

ViewfinderItem _childItemBuilder(BuildContext _, int _) =>
    const ViewfinderItem.child(
      contentKey: 'custom-gallery-child',
      child: Center(
        child: Text('custom-gallery-child', textDirection: TextDirection.ltr),
      ),
    );

void main() {
  setUpAll(prepareTestImage);

  group('ViewfinderInitialScale', () {
    test('contain: contain fit and base 1.0', () {
      const s = ViewfinderInitialScale.contain();
      expect(s.boxFit, BoxFit.contain);
      expect(s.baseScale, 1.0);
    });

    test('cover: cover fit and base 1.0', () {
      const s = ViewfinderInitialScale.cover();
      expect(s.boxFit, BoxFit.cover);
      expect(s.baseScale, 1.0);
    });

    test('contain(factor): scales the contain fit', () {
      const s = ViewfinderInitialScale.contain(0.8);
      expect(s.boxFit, BoxFit.contain);
      expect(s.baseScale, 0.8);
    });

    test('cover(factor): scales the cover fit', () {
      const s = ViewfinderInitialScale.cover(1.5);
      expect(s.boxFit, BoxFit.cover);
      expect(s.baseScale, 1.5);
    });

    test('contain and cover with same factor are not equal', () {
      const a = ViewfinderInitialScale.contain(1.5);
      const b = ViewfinderInitialScale.cover(1.5);
      expect(a, isNot(equals(b)));
    });

    test('cover(x) instances with same factor compare equal', () {
      // ignore: prefer_const_constructors
      final a = ViewfinderInitialScale.cover(1.5);
      // ignore: prefer_const_constructors
      final b = ViewfinderInitialScale.cover(1.5);
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('contain(x) instances with same factor compare equal', () {
      // Use `final` (non-canonicalized) so the field-by-field == branch
      // and the hashCode getter run rather than the const-pool identity
      // short-circuit.
      // ignore: prefer_const_constructors
      final a = ViewfinderInitialScale.contain(1.5);
      // ignore: prefer_const_constructors
      final b = ViewfinderInitialScale.contain(1.5);
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('factor must be positive', () {
      expect(
        () => ViewfinderInitialScale.contain(0),
        throwsA(isA<AssertionError>()),
      );
      expect(
        () => ViewfinderInitialScale.cover(-1),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  group('Config equality', () {
    // Use `final` (non-canonicalized) so `identical(this, other)` is
    // false and the field-by-field branch of `==` actually runs.
    void onDismiss() {}
    test('ViewfinderHero', () {
      // ignore: prefer_const_constructors
      final a = ViewfinderHero('photo-1');
      // ignore: prefer_const_constructors
      final b = ViewfinderHero('photo-1');
      // ignore: prefer_const_constructors
      final c = ViewfinderHero('photo-2');
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });

    test('ViewfinderDismiss', () {
      final a = ViewfinderDismiss(onDismiss: onDismiss);
      final b = ViewfinderDismiss(onDismiss: onDismiss);
      final c = ViewfinderDismiss(onDismiss: onDismiss, threshold: 0.5);
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });

    test('ViewfinderThumbnails', () {
      // ignore: prefer_const_constructors
      final a = ViewfinderThumbnails();
      // ignore: prefer_const_constructors
      final b = ViewfinderThumbnails();
      // ignore: prefer_const_constructors
      final c = ViewfinderThumbnails(size: 80);
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });

    test('ViewfinderPageIndicatorDots', () {
      // ignore: prefer_const_constructors
      final a = ViewfinderPageIndicatorDots();
      // ignore: prefer_const_constructors
      final b = ViewfinderPageIndicatorDots();
      // ignore: prefer_const_constructors
      final c = ViewfinderPageIndicatorDots(dotSize: 12);
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });

    test('ViewfinderPageIndicatorLabel', () {
      // ignore: prefer_const_constructors
      final a = ViewfinderPageIndicatorLabel();
      // ignore: prefer_const_constructors
      final b = ViewfinderPageIndicatorLabel();
      // ignore: prefer_const_constructors
      final c = ViewfinderPageIndicatorLabel(padding: EdgeInsets.zero);
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });

    test('ViewfinderPageIndicatorAdaptive', () {
      // ignore: prefer_const_constructors
      final a = ViewfinderPageIndicatorAdaptive();
      // ignore: prefer_const_constructors
      final b = ViewfinderPageIndicatorAdaptive();
      // ignore: prefer_const_constructors
      final c = ViewfinderPageIndicatorAdaptive(maxDots: 6);
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });

  testWidgets(
    'ViewfinderImage.contain(factor) initialScale applies the multiplier '
    'to the matrix while controller.scale stays relative (1.0 = initial)',
    (tester) async {
      final controller = ViewfinderImageController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ViewfinderImage(
              image: memoryImage(),
              controller: controller,
              initialScale: const ViewfinderInitialScale.contain(2.0),
              maxScale: 10,
            ),
          ),
        ),
      );
      await settleImages(tester);
      // The matrix carries the absolute multiplier...
      final m = controller.currentTransform.storage;
      expect(m[0], closeTo(2.0, 0.001));
      // ...while the public scale is relative to the initial baseline.
      expect(controller.scale, closeTo(1.0, 0.001));
      expect(controller.scaleState, ViewfinderScaleState.initial);
    },
  );

  testWidgets('ViewfinderImageController.scale reports the X/Y scale, not '
      'getMaxScaleOnAxis (which Z=1 would mask when shrunk)', (tester) async {
    final controller = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            controller: controller,
            minScale: 0.25,
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Pinch-shrink. Without the fix, controller.scale would still
    // return 1.0 (Matrix4.getMaxScaleOnAxis sees the Z=1 column and
    // hides the X/Y shrink), and the lower clamp would never fire.
    final viewer = find.byType(ZoomableViewport);
    final center = tester.getCenter(viewer);
    final a = await tester.startGesture(
      center - const Offset(150, 0),
      pointer: 1,
    );
    final b = await tester.startGesture(
      center + const Offset(150, 0),
      pointer: 2,
    );
    await tester.pump();
    await a.moveBy(const Offset(120, 0));
    await b.moveBy(const Offset(-120, 0));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pumpAndSettle();

    expect(controller.scale, lessThan(0.6));
    expect(controller.scale, greaterThanOrEqualTo(0.25));
  });

  testWidgets('Viewfinder with child items renders the child', (tester) async {
    await tester.pumpWidget(
      const TestApp(
        home: TestScaffold(
          body: Viewfinder(itemCount: 1, itemBuilder: _childItemBuilder),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('custom-gallery-child'), findsOneWidget);
  });

  testWidgets('Viewfinder blocks pop while zoomed (Android back behavior)', (
    tester,
  ) async {
    final galleryController = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: Builder(
          builder: (outer) => TestScaffold(
            body: Center(
              child: GestureDetector(
                onTap: () => Navigator.of(outer).push(
                  TestPageRoute<void>(
                    builder: (_) => TestScaffold(
                      body: Viewfinder(
                        itemCount: 1,
                        controller: galleryController,
                        itemBuilder: (_, _) =>
                            ViewfinderItem(image: memoryImage()),
                      ),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await settleImages(tester);

    // Zoom in.
    final viewer = find.byType(ZoomableViewport);
    final center = tester.getCenter(viewer);
    final g1 = await tester.startGesture(center);
    await g1.up();
    await tester.pump(const Duration(milliseconds: 50));
    final g2 = await tester.startGesture(center);
    await g2.up();
    await tester.pumpAndSettle();

    // Try to pop via Navigator. Because scale > 1, PopScope should
    // swallow the pop and reset the zoom instead.
    final navState = tester.state<NavigatorState>(find.byType(Navigator).last);
    navState.maybePop();
    await tester.pumpAndSettle();
    // The button in the pushed route should still be unreachable (we
    // didn't pop), but the zoom should now be reset.
    expect(
      galleryController.resetCurrentImage(),
      isFalse,
      reason: 'zoom should have been reset to initial after blocked pop',
    );

    // Now that scale is back to 1, pop should proceed.
    navState.maybePop();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('ViewfinderImage: swapping controller detaches old, '
      'attaches new', (tester) async {
    final a = ViewfinderImageController();
    final b = ViewfinderImageController();
    final active = ValueNotifier(a);
    addTearDown(active.dispose);
    await tester.pumpWidget(
      TestApp(
        home: ValueListenableBuilder<ViewfinderImageController>(
          valueListenable: active,
          builder: (_, controller, _) => TestScaffold(
            body: ViewfinderImage(image: memoryImage(), controller: controller),
          ),
        ),
      ),
    );
    await settleImages(tester);
    a.animateToScale(2);
    await tester.pumpAndSettle();
    expect(a.scale, greaterThan(1.01));

    active.value = b;
    await tester.pumpAndSettle();
    // The old controller detached: it no longer observes the viewer, so it
    // reports the detached default rather than its last (zoomed) reading.
    expect(a.scale, closeTo(1.0, 0.001));
    // ...and commands through it are inert — driving the detached `a` must
    // not move the viewer, which still holds the 2.0 zoom b adopted.
    a.animateToScale(5);
    await tester.pumpAndSettle();
    expect(b.scale, closeTo(2.0, 0.001));
    // The new controller drives the viewer.
    b.animateToScale(3);
    await tester.pumpAndSettle();
    expect(b.scale, greaterThan(2.5));
  });

  testWidgets('ViewfinderImage: swapping initialScale resets transform', (
    tester,
  ) async {
    final controller = ViewfinderImageController();
    final scale = ValueNotifier<ViewfinderInitialScale>(
      const ViewfinderInitialScale.contain(),
    );
    addTearDown(scale.dispose);
    await tester.pumpWidget(
      TestApp(
        home: ValueListenableBuilder<ViewfinderInitialScale>(
          valueListenable: scale,
          builder: (_, initialScale, _) => TestScaffold(
            body: ViewfinderImage(
              image: memoryImage(),
              controller: controller,
              initialScale: initialScale,
              maxScale: 10,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(controller.scale, closeTo(1.0, 0.001));
    expect(controller.currentTransform.storage[0], closeTo(1.0, 0.001));

    scale.value = const ViewfinderInitialScale.contain(2.5);
    await tester.pumpAndSettle();
    // The transform snaps to the new baseline; the relative scale
    // reads 1.0 again because the baseline itself moved.
    expect(controller.scale, closeTo(1.0, 0.001));
    expect(controller.currentTransform.storage[0], closeTo(2.5, 0.001));
  });

  testWidgets(
    'ViewfinderImage: swapping in a different ImageProvider resets the '
    'transform (slot reuse must not leak the previous photo zoom)',
    (tester) async {
      // Distinct providers (different tags) → equality returns false,
      // mirroring real-world swap-in.
      final controller = ViewfinderImageController();
      final current = ValueNotifier<ImageProvider>(memoryImage('a'));
      addTearDown(current.dispose);
      await tester.pumpWidget(
        TestApp(
          home: ValueListenableBuilder<ImageProvider>(
            valueListenable: current,
            builder: (_, image, _) => TestScaffold(
              body: ViewfinderImage(image: image, controller: controller),
            ),
          ),
        ),
      );
      await settleImages(tester);

      controller.animateToScale(3.0);
      await tester.pumpAndSettle();
      expect(controller.scaleState, ViewfinderScaleState.zoomed);

      current.value = memoryImage('b');
      await tester.pump();
      // Transform reset is synchronous via didUpdateWidget.
      expect(controller.scaleState, ViewfinderScaleState.initial);
      expect(controller.scale, closeTo(1.0, 0.001));
    },
  );

  testWidgets(
    'ViewfinderImage.child: stable contentKey preserves the transform '
    'across rebuilds even when child is a fresh instance each frame',
    (tester) async {
      // With required contentKey, the gallery decides identity from
      // the key, not from the child reference. A fresh Text() per
      // rebuild with the same contentKey must keep the user's zoom.
      final controller = ViewfinderImageController();
      final rebuilds = ValueNotifier<int>(0);
      addTearDown(rebuilds.dispose);
      await tester.pumpWidget(
        TestApp(
          home: ValueListenableBuilder<int>(
            valueListenable: rebuilds,
            // ignore: prefer_const_constructors
            builder: (_, _, _) => TestScaffold(
              body: ViewfinderImage.child(
                controller: controller,
                contentKey: 'main',
                // ignore: prefer_const_constructors
                child: Text('arbitrary', textDirection: TextDirection.ltr),
              ),
            ),
          ),
        ),
      );
      await settleImages(tester);

      controller.animateToScale(3.0);
      await tester.pumpAndSettle();
      expect(controller.scaleState, ViewfinderScaleState.zoomed);

      rebuilds.value++;
      await tester.pump();
      expect(controller.scaleState, ViewfinderScaleState.zoomed);
    },
  );

  testWidgets(
    'ViewfinderImage.child: changing contentKey resets the transform',
    (tester) async {
      final controller = ViewfinderImageController();
      final key = ValueNotifier<Object>('photo-1');
      addTearDown(key.dispose);
      await tester.pumpWidget(
        TestApp(
          home: ValueListenableBuilder<Object>(
            valueListenable: key,
            builder: (_, contentKey, _) => TestScaffold(
              body: ViewfinderImage.child(
                controller: controller,
                contentKey: contentKey,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      await settleImages(tester);

      controller.animateToScale(3.0);
      await tester.pumpAndSettle();
      expect(controller.scaleState, ViewfinderScaleState.zoomed);

      key.value = 'photo-2';
      await tester.pump();
      expect(controller.scaleState, ViewfinderScaleState.initial);
    },
  );

  testWidgets(
    'ViewfinderImage: re-rendering with the equal ImageProvider keeps '
    'the user transform (no spurious reset on pure rebuild)',
    (tester) async {
      // Equal provider value on both renders → didUpdateWidget must
      // not touch the transform.
      final controller = ViewfinderImageController();
      var rebuilds = 0;
      final rebuild = ValueNotifier<int>(0);
      addTearDown(rebuild.dispose);
      await tester.pumpWidget(
        TestApp(
          home: ValueListenableBuilder<int>(
            valueListenable: rebuild,
            builder: (_, _, _) {
              rebuilds++;
              return TestScaffold(
                body: ViewfinderImage(
                  image: memoryImage('rebuild'),
                  controller: controller,
                ),
              );
            },
          ),
        ),
      );
      await settleImages(tester);
      expect(rebuilds, 1);

      controller.animateToScale(3.0);
      await tester.pumpAndSettle();
      expect(controller.scaleState, ViewfinderScaleState.zoomed);

      rebuild.value++; // trigger an idempotent rebuild
      await tester.pump();
      expect(rebuilds, greaterThan(1));
      // Same image bytes → no swap → user zoom preserved.
      expect(controller.scaleState, ViewfinderScaleState.zoomed);
    },
  );

  testWidgets('ViewfinderImage: semanticLabel wraps the Image in Semantics', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            semanticLabel: 'my photo caption',
          ),
        ),
      ),
    );
    await settleImages(tester);
    final sem = tester.widgetList<Semantics>(find.byType(Semantics));
    expect(
      sem.any(
        (s) =>
            s.properties.label == 'my photo caption' &&
            s.properties.image == true,
      ),
      isTrue,
    );
  });

  testWidgets('Viewfinder: all thumbnail positions lay out correctly', (
    tester,
  ) async {
    for (final pos in ViewfinderThumbnailPosition.values) {
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder(
              itemCount: 2,
              thumbnails: ViewfinderThumbnails(size: 32, position: pos),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      );
      await settleImages(tester);
      expect(
        find.byType(ViewfinderThumbnailStrip),
        findsOneWidget,
        reason: 'position=$pos should build a ThumbnailBar',
      );
      // The strip overlays the full-bleed viewer on its edge.
      final barRect = tester.getRect(find.byType(ViewfinderThumbnailStrip));
      final viewer = tester.getRect(find.byType(PageView));
      expect(viewer.size, tester.getSize(find.byType(Viewfinder)));
      switch (pos) {
        case ViewfinderThumbnailPosition.bottom:
          expect(barRect.bottom, viewer.bottom);
        case ViewfinderThumbnailPosition.top:
          expect(barRect.top, viewer.top);
        case ViewfinderThumbnailPosition.left:
          expect(barRect.left, viewer.left);
        case ViewfinderThumbnailPosition.right:
          expect(barRect.right, viewer.right);
      }
    }
  });

  testWidgets('Viewfinder: didUpdateWidget handles controller swap', (
    tester,
  ) async {
    final a = ViewfinderController();
    final b = ViewfinderController();
    final active = ValueNotifier(a);
    addTearDown(active.dispose);
    await tester.pumpWidget(
      TestApp(
        home: ValueListenableBuilder<ViewfinderController>(
          valueListenable: active,
          builder: (_, controller, _) => TestScaffold(
            body: Viewfinder(
              itemCount: 2,
              controller: controller,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    active.value = b;
    await tester.pumpAndSettle();
    // After swap, new controller should drive the gallery.
    b.animateTo(1);
    await tester.pumpAndSettle();
    expect(b.currentIndex, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Viewfinder itemCount change disposes stale image controllers', (
    tester,
  ) async {
    // Build with 3 items, swap to 1. No crash; remaining controllers stay.
    final count = ValueNotifier<int>(3);
    addTearDown(count.dispose);
    await tester.pumpWidget(
      TestApp(
        home: ValueListenableBuilder<int>(
          valueListenable: count,
          builder: (_, itemCount, _) => TestScaffold(
            body: Viewfinder(
              itemCount: itemCount,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    count.value = 1;
    await tester.pumpAndSettle();
    // Shrinking itemCount should dispose out-of-range controllers
    // without throwing.
    expect(tester.takeException(), isNull);
  });

  group('nextDoubleTapScale', () {
    test('cycle walks forward and wraps', () {
      const scales = [1.0, 2.0, 5.0];
      expect(nextDoubleTapScale(scales: scales, currentScale: 1.0), 2.0);
      expect(nextDoubleTapScale(scales: scales, currentScale: 2.0), 5.0);
      expect(nextDoubleTapScale(scales: scales, currentScale: 5.0), 1.0);
    });

    test('two entries behave as a toggle', () {
      const scales = [1.0, 3.0];
      expect(nextDoubleTapScale(scales: scales, currentScale: 1.0), 3.0);
      expect(nextDoubleTapScale(scales: scales, currentScale: 3.0), 1.0);
    });

    test('empty list returns currentScale unchanged', () {
      expect(nextDoubleTapScale(scales: const [], currentScale: 2.5), 2.5);
    });
  });

  testWidgets('ViewfinderImage: controller drives zoom and reset', (
    tester,
  ) async {
    final controller = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            controller: controller,
            doubleTapScales: const [1.0, 2.0],
          ),
        ),
      ),
    );
    await settleImages(tester);

    expect(find.byType(ZoomableViewport), findsOneWidget);
    expect(controller.scaleState, ViewfinderScaleState.initial);

    controller.animateToScale(2.5);
    await tester.pumpAndSettle();
    expect(controller.scaleState, ViewfinderScaleState.zoomed);
    expect(controller.scale, greaterThan(1.01));

    controller.reset();
    await tester.pumpAndSettle();
    expect(controller.scaleState, ViewfinderScaleState.initial);
  });

  testWidgets('ViewfinderImage.child renders arbitrary widget', (tester) async {
    await tester.pumpWidget(
      const TestApp(
        home: TestScaffold(
          body: ViewfinderImage.child(
            contentKey: 'custom-child',
            child: Text('custom-child', textDirection: .ltr),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('custom-child'), findsOneWidget);
    expect(find.byType(ZoomableViewport), findsOneWidget);
  });

  testWidgets('ViewfinderImageController.animateToScale back to 1.0 '
      'uses the reset-to-identity branch', (tester) async {
    final controller = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            controller: controller,
            maxScale: 10,
          ),
        ),
      ),
    );
    await settleImages(tester);
    controller.animateToScale(3);
    await tester.pumpAndSettle();
    expect(controller.scale, closeTo(3.0, 0.01));
    // Explicitly animate back to the base scale.
    controller.animateToScale(1);
    await tester.pumpAndSettle();
    expect(controller.scale, closeTo(1.0, 0.01));
  });

  testWidgets('ViewfinderImage: double-tap-cycle back to initial '
      'uses the reset-to-identity branch', (tester) async {
    final controller = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            controller: controller,
            doubleTapScales: const [1.0, 2.0],
          ),
        ),
      ),
    );
    await settleImages(tester);
    final viewer = find.byType(ZoomableViewport);
    final center = tester.getCenter(viewer);
    // First double-tap: 1 → 2.
    final a = await tester.startGesture(center);
    await a.up();
    await tester.pump(const Duration(milliseconds: 50));
    final b = await tester.startGesture(center);
    await b.up();
    await tester.pumpAndSettle();
    expect(controller.scale, greaterThan(1.5));
    // Second double-tap: 2 → 1 (initialMatrix branch).
    final c = await tester.startGesture(center);
    await c.up();
    await tester.pump(const Duration(milliseconds: 50));
    final d = await tester.startGesture(center);
    await d.up();
    await tester.pumpAndSettle();
    expect(controller.scale, closeTo(1.0, 0.01));
  });

  testWidgets('ViewfinderImage with empty doubleTapScales ignores double-tap', (
    tester,
  ) async {
    final controller = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            controller: controller,
            doubleTapScales: const [],
          ),
        ),
      ),
    );
    await settleImages(tester);

    final viewer = find.byType(ZoomableViewport);
    final center = tester.getCenter(viewer);
    final g1 = await tester.startGesture(center);
    await g1.up();
    await tester.pump(const Duration(milliseconds: 50));
    final g2 = await tester.startGesture(center);
    await g2.up();
    await tester.pumpAndSettle();

    expect(controller.scale, closeTo(1.0, 0.001));
  });

  testWidgets('ViewfinderImage: an empty doubleTapScales ladder answers a '
      'tap without the double-tap delay', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            doubleTapScales: const [],
            onTap: () => taps++,
          ),
        ),
      ),
    );
    await settleImages(tester);

    final g = await tester.startGesture(
      tester.getCenter(find.byType(ZoomableViewport)),
    );
    await g.up();
    // One frame only — no waiting out the double-tap window. With the
    // ladder empty there is no double-tap recognizer to hold the arena.
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('Viewfinder paginates and syncs controller', (tester) async {
    final controller = ViewfinderController();
    final pageChanges = <int>[];

    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 4,
            controller: controller,
            precacheAdjacent: 1,
            onPageChanged: pageChanges.add,
            thumbnails: const ViewfinderThumbnails(size: 40),
            indicator: const ViewfinderPageIndicatorAdaptive(),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    expect(find.byWidgetPredicate((w) => w is ViewfinderImage), findsOneWidget);
    expect(find.byType(ViewfinderThumbnailStrip), findsOneWidget);

    controller.animateTo(3);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 3);
    expect(pageChanges.last, 3);
  });

  testWidgets(
    'Viewfinder: navigating away from a zoomed page resets its transform',
    (tester) async {
      final ctrl = ViewfinderController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder(
              itemCount: 3,
              controller: ctrl,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      );
      await settleImages(tester);

      // Zoom page 0 via double-tap.
      final viewer = find.byType(ZoomableViewport);
      final center = tester.getCenter(viewer);
      final g1 = await tester.startGesture(center);
      await g1.up();
      await tester.pump(const Duration(milliseconds: 50));
      final g2 = await tester.startGesture(center);
      await g2.up();
      await tester.pumpAndSettle();

      // Navigate to page 1, then back to page 0.
      ctrl.animateTo(1);
      await tester.pumpAndSettle();
      ctrl.animateTo(0);
      await tester.pumpAndSettle();

      // resetCurrentImage returns true only if a reset actually happened
      // (i.e., the page was still zoomed on entry). After navigating away
      // and back, page 0 must already be at initial scale.
      expect(
        ctrl.resetCurrentImage(),
        isFalse,
        reason: 'previous page should be at initial scale on return',
      );
    },
  );

  testWidgets(
    'Viewfinder: the page left behind keeps its zoom through the slide and '
    'only resets once the pager settles',
    (tester) async {
      final ctrl = ViewfinderController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder(
              itemCount: 3,
              controller: ctrl,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      );
      await settleImages(tester);

      // True while any page renders a zoomed (>1.5×) transform — the
      // outgoing page's own transform stays in the tree as it slides off.
      bool anyZoomed() => tester
          .widgetList<ZoomableViewport>(find.byType(ZoomableViewport))
          .any(
            (v) => v.transformationController.value.getMaxScaleOnAxis() > 1.5,
          );

      // Zoom page 0 via double-tap.
      final center = tester.getCenter(find.byType(ZoomableViewport));
      final g1 = await tester.startGesture(center);
      await g1.up();
      await tester.pump(const Duration(milliseconds: 50));
      final g2 = await tester.startGesture(center);
      await g2.up();
      await tester.pumpAndSettle();
      expect(anyZoomed(), isTrue);

      // Turn the page but stop partway: onPageChanged has fired (the index
      // is past the 400ms transition's midpoint) yet the pager is still
      // moving, so the outgoing page must still carry its zoom.
      ctrl.animateTo(1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(ctrl.currentIndex, 1);
      expect(
        anyZoomed(),
        isTrue,
        reason: 'the left page keeps its zoom while it slides off screen',
      );

      // Let the pager come to rest → scroll-end → the off-screen page
      // resets, with no on-screen scale jump.
      await tester.pumpAndSettle();
      expect(
        anyZoomed(),
        isFalse,
        reason: 'the reset runs once the pager settles',
      );
    },
  );

  testWidgets('Viewfinder: reverse forwards to PageView.reverse', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            reverse: true,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    final pv = tester.widget<PageView>(find.byType(PageView));
    expect(pv.reverse, isTrue);
  });

  testWidgets(
    'ViewfinderImage.gaplessPlayback default forwards true to underlying Image',
    (tester) async {
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(body: ViewfinderImage(image: memoryImage())),
        ),
      );
      await settleImages(tester);
      final img = tester.widget<Image>(find.byType(Image).first);
      expect(img.gaplessPlayback, isTrue);
    },
  );

  testWidgets('ViewfinderImage.gaplessPlayback false flows through', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(image: memoryImage(), gaplessPlayback: false),
        ),
      ),
    );
    await settleImages(tester);
    final img = tester.widget<Image>(find.byType(Image).first);
    expect(img.gaplessPlayback, isFalse);
  });

  testWidgets(
    'Viewfinder: ViewfinderImageItem.gaplessPlayback reaches per-page Image',
    (tester) async {
      // Gallery code path is separate from standalone ViewfinderImage —
      // `_ViewfinderPage.build` has to thread the field through.
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder(
              itemCount: 1,
              itemBuilder: (_, _) =>
                  ViewfinderItem(image: memoryImage(), gaplessPlayback: false),
            ),
          ),
        ),
      );
      await settleImages(tester);
      final img = tester.widget<Image>(find.byType(Image).first);
      expect(img.gaplessPlayback, isFalse);
    },
  );

  testWidgets(
    'Viewfinder: ViewfinderImageItem thumbCrossFade* reach the per-page '
    'AnimatedOpacity',
    (tester) async {
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder(
              itemCount: 1,
              itemBuilder: (_, _) => ViewfinderItem(
                image: memoryImage(),
                thumbImage: memoryImage(),
                thumbCrossFadeDuration: const Duration(milliseconds: 75),
                thumbCrossFadeCurve: Curves.linear,
              ),
            ),
          ),
        ),
      );
      await settleImages(tester);
      final faded = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity),
      );
      expect(faded.duration, const Duration(milliseconds: 75));
      expect(faded.curve, Curves.linear);
    },
  );

  testWidgets('ViewfinderImage onScaleStart / onScaleEnd fire on pinch', (
    tester,
  ) async {
    var startCount = 0;
    var endCount = 0;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: ViewfinderImage(
              image: memoryImage(),
              onScaleStart: (_) => startCount++,
              onScaleEnd: (_) => endCount++,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Simulate a single-pointer pan — fires the same scale recognizer.
    final center = tester.getCenter(find.byType(ZoomableViewport));
    final g = await tester.startGesture(center);
    await g.moveBy(const Offset(20, 0));
    await g.up();
    await tester.pumpAndSettle();

    expect(startCount, 1);
    expect(endCount, 1);
  });

  testWidgets(
    'ViewfinderImage.rubberBandPan: false hard-clamps pan past the edge',
    (tester) async {
      final c = ViewfinderImageController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: ViewfinderImage(
                image: memoryImage(),
                controller: c,
                rubberBandPan: false,
              ),
            ),
          ),
        ),
      );
      await settleImages(tester);

      // Zoom 3× so there is over-pan room.
      c.animateToScale(3.0);
      await tester.pumpAndSettle();

      final viewer = find.byType(ZoomableViewport);
      final center = tester.getCenter(viewer);

      // Drag hard left mid-gesture. Without rubber-band, the live
      // matrix's tx must not drop below the strict left clamp
      // (= viewport.width - scale * viewport.width = 400 - 3*400 = -800).
      final p = await tester.startGesture(center);
      for (var i = 0; i < 30; i++) {
        await p.moveBy(const Offset(-100, 0));
        await tester.pump();
        final tx = c.currentTransform.storage[12];
        // 0.5 epsilon matches the in-code clamp tolerance.
        expect(
          tx,
          greaterThanOrEqualTo(-800 - 0.5),
          reason: 'rubberBandPan: false must not allow elastic over-pan',
        );
      }
      await p.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'ViewfinderImageController.jumpToTransform sets the matrix instantly',
    (tester) async {
      final c = ViewfinderImageController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ViewfinderImage(image: memoryImage(), controller: c),
          ),
        ),
      );
      await settleImages(tester);

      final target = Matrix4.identity()..scaleByDouble(2.0, 2.0, 1, 1);
      c.jumpToTransform(target);
      await tester.pump();
      expect(c.currentTransform, equals(target));
      expect(c.scale, closeTo(2.0, 1e-6));
    },
  );

  testWidgets(
    'ViewfinderImageController.animateToTransform converges to target',
    (tester) async {
      final c = ViewfinderImageController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ViewfinderImage(image: memoryImage(), controller: c),
          ),
        ),
      );
      await settleImages(tester);

      final target = Matrix4.identity()..scaleByDouble(3.0, 3.0, 1, 1);
      c.animateToTransform(target);
      await tester.pumpAndSettle();
      expect(c.scale, closeTo(3.0, 1e-2));
    },
  );

  testWidgets(
    'Viewfinder.allowEdgeHandoff: false still allows unzoomed swipe',
    (tester) async {
      final ctrl = ViewfinderController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder(
              itemCount: 3,
              controller: ctrl,
              allowEdgeHandoff: false,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      );
      await settleImages(tester);

      // No zoom. Fling the pager — should swipe normally, because the
      // handoff knob only governs the zoomed-edge gesture path.
      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
      await tester.pumpAndSettle();
      expect(ctrl.currentIndex, 1);
    },
  );

  testWidgets(
    'Viewfinder.allowEdgeHandoff: false keeps swipe locked while zoomed',
    (tester) async {
      final ctrl = ViewfinderController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder(
              itemCount: 3,
              controller: ctrl,
              allowEdgeHandoff: false,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      );
      await settleImages(tester);

      // Zoom page 0 via double-tap.
      final viewer = find.byType(ZoomableViewport);
      final center = tester.getCenter(viewer);
      final g1 = await tester.startGesture(center);
      await g1.up();
      await tester.pump(const Duration(milliseconds: 50));
      final g2 = await tester.startGesture(center);
      await g2.up();
      await tester.pumpAndSettle();

      // Pan all the way left (would normally trigger handoff to PageView
      // at the edge). With handoff off, image consumes everything; pager
      // stays put.
      final g3 = await tester.startGesture(center);
      for (var i = 0; i < 30; i++) {
        await g3.moveBy(const Offset(-50, 0));
        await tester.pump();
      }
      await g3.up();
      await tester.pumpAndSettle();

      expect(ctrl.currentIndex, 0);
    },
  );

  testWidgets('ViewfinderThumbnails: tapping a thumbnail jumps the page', (
    tester,
  ) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            controller: controller,
            thumbnails: const ViewfinderThumbnails(size: 64),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    // Tap the second thumbnail by finding the Nth Image widget inside
    // the thumbnail bar.
    final bar = find.byType(ViewfinderThumbnailStrip);
    final thumbs = find.descendant(of: bar, matching: find.byType(Image));
    await tester.tap(thumbs.at(1), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);
  });

  testWidgets(
    'ViewfinderThumbnails: default tile uses neutral grey placeholder '
    'on decode failure when no errorBuilder is provided',
    (tester) async {
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder(
              itemCount: 1,
              thumbnails: const ViewfinderThumbnails(size: 64),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      );
      await settleImages(tester);
      final thumb = tester.widget<Image>(
        find
            .descendant(
              of: find.byType(ViewfinderThumbnailStrip),
              matching: find.byType(Image),
            )
            .first,
      );
      final fallback = thumb.errorBuilder!(
        tester.element(find.byType(ViewfinderThumbnailStrip)),
        Exception('boom'),
        StackTrace.current,
      );
      expect(fallback, isA<ColoredBox>());
    },
  );

  testWidgets('ViewfinderThumbnails: default tile forwards a caller-supplied '
      'errorBuilder', (tester) async {
    const placeholderKey = ValueKey('user-error-placeholder');
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            thumbnails: ViewfinderThumbnails(
              size: 64,
              errorBuilder: (_, _, _) =>
                  const SizedBox.shrink(key: placeholderKey),
            ),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    final thumb = tester.widget<Image>(
      find
          .descendant(
            of: find.byType(ViewfinderThumbnailStrip),
            matching: find.byType(Image),
          )
          .first,
    );
    final widget = thumb.errorBuilder!(
      tester.element(find.byType(ViewfinderThumbnailStrip)),
      Exception('boom'),
      StackTrace.current,
    );
    expect(widget, isA<SizedBox>());
    expect((widget as SizedBox).key, placeholderKey);
  });

  testWidgets('ViewfinderThumbnails: default builder handles child-type '
      'items (no image)', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 2,
            thumbnails: const ViewfinderThumbnails(size: 40),
            itemBuilder: (_, i) => ViewfinderItem.child(
              contentKey: 'C$i',
              child: Text('C$i', textDirection: TextDirection.ltr),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    // Each child item's thumb should render the child inside a SizedBox.
    expect(
      find.descendant(
        of: find.byType(ViewfinderThumbnailStrip),
        matching: find.text('C0'),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'ViewfinderThumbnails: safeArea=true applies correct edges per position',
    (tester) async {
      for (final pos in ViewfinderThumbnailPosition.values) {
        await tester.pumpWidget(
          TestApp(
            home: MediaQuery(
              data: const MediaQueryData(
                padding: EdgeInsets.fromLTRB(10, 20, 10, 30),
              ),
              child: TestScaffold(
                body: Viewfinder(
                  itemCount: 2,
                  thumbnails: ViewfinderThumbnails(size: 32, position: pos),
                  itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
                ),
              ),
            ),
          ),
        );
        await settleImages(tester);

        final safeArea = tester.widget<SafeArea>(
          find.descendant(
            of: find.byType(ViewfinderThumbnailStrip),
            matching: find.byType(SafeArea),
          ),
        );
        final isHorizontal =
            pos == ViewfinderThumbnailPosition.top ||
            pos == ViewfinderThumbnailPosition.bottom;
        expect(
          safeArea.top,
          pos == ViewfinderThumbnailPosition.top || !isHorizontal,
          reason: 'pos=$pos top flag',
        );
        expect(
          safeArea.bottom,
          pos == ViewfinderThumbnailPosition.bottom || !isHorizontal,
          reason: 'pos=$pos bottom flag',
        );
        expect(
          safeArea.left,
          pos == ViewfinderThumbnailPosition.left || isHorizontal,
          reason: 'pos=$pos left flag',
        );
        expect(
          safeArea.right,
          pos == ViewfinderThumbnailPosition.right || isHorizontal,
          reason: 'pos=$pos right flag',
        );
      }
    },
  );

  testWidgets('ViewfinderThumbnails: safeArea=false skips the SafeArea wrap', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        home: MediaQuery(
          data: const MediaQueryData(padding: EdgeInsets.only(bottom: 30)),
          child: TestScaffold(
            body: Viewfinder(
              itemCount: 2,
              thumbnails: const ViewfinderThumbnails(size: 32, safeArea: false),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    expect(
      find.descendant(
        of: find.byType(ViewfinderThumbnailStrip),
        matching: find.byType(SafeArea),
      ),
      findsNothing,
    );
  });

  testWidgets('ViewfinderThumbnails: custom builder output is rendered without '
      'default border/opacity chrome', (tester) async {
    // Sentinel widget the builder returns. If the default chrome
    // (AnimatedOpacity + bordered Container) were still wrapping custom
    // output, we would see its internals in the subtree.
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 2,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            thumbnails: ViewfinderThumbnails.custom(
              size: 48,
              itemBuilder: (context, i, selected) => Container(
                key: ValueKey('custom-$i'),
                color: selected
                    ? const Color(0xFFF44336)
                    : const Color(0xFF9E9E9E),
                child: Text('$i'),
              ),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // The default chrome uses AnimatedOpacity per tile; custom builders
    // get none.
    expect(
      find.descendant(
        of: find.byType(ViewfinderThumbnailStrip),
        matching: find.byType(AnimatedOpacity),
      ),
      findsNothing,
    );
    // The builder returned Containers keyed by index — both present.
    expect(find.byKey(const ValueKey('custom-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('custom-1')), findsOneWidget);
  });

  testWidgets('ViewfinderThumbnails.custom builder is used', (tester) async {
    final built = <int>[];
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 2,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            thumbnails: ViewfinderThumbnails.custom(
              size: 48,
              itemBuilder: (context, i, selected) {
                built.add(i);
                return Container(
                  alignment: Alignment.center,
                  color: selected
                      ? const Color(0xFFF44336)
                      : const Color(0xFF9E9E9E),
                  child: Text('$i'),
                );
              },
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(built, containsAll([0, 1]));
    expect(find.text('0'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('ViewfinderDismiss: direction=up accepts upward delta only', (
    tester,
  ) async {
    var dismissed = 0;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            dismiss: ViewfinderDismiss(
              onDismiss: () => dismissed++,
              direction: ViewfinderDismissDirection.up,
              threshold: 0.1,
            ),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    final center = tester.getCenter(find.byType(Viewfinder));
    await tester.dragFrom(center, const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(dismissed, 0);
    await tester.dragFrom(center, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(dismissed, 1);
  });

  testWidgets('ViewfinderDismiss: direction=down rejects upward delta', (
    tester,
  ) async {
    var dismissed = 0;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            dismiss: ViewfinderDismiss(
              onDismiss: () => dismissed++,
              direction: ViewfinderDismissDirection.down,
              threshold: 0.1,
              fadeBackground: false,
            ),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    final center = tester.getCenter(find.byType(Viewfinder));
    // Upward drag is ignored when direction = down.
    await tester.dragFrom(center, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(dismissed, 0);
    // Downward drag past threshold dismisses.
    await tester.dragFrom(center, const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(dismissed, 1);
  });

  testWidgets('ViewfinderDismiss: drag below threshold animates back', (
    tester,
  ) async {
    var dismissed = 0;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            dismiss: ViewfinderDismiss(
              onDismiss: () => dismissed++,
              threshold: 0.8, // high threshold
            ),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    final center = tester.getCenter(find.byType(Viewfinder));
    // Small drag well below 80% threshold — should animate back.
    await tester.dragFrom(center, const Offset(0, 50));
    await tester.pumpAndSettle();
    expect(dismissed, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'ViewfinderDismiss: onProgress receives normalized drag progress',
    (tester) async {
      final progressLog = <double>[];
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder(
              itemCount: 1,
              dismiss: ViewfinderDismiss(
                onDismiss: () {},
                threshold: 0.9,
                onProgress: progressLog.add,
              ),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      );
      await settleImages(tester);

      final gallery = find.byType(Viewfinder);
      // Drive a drag below the dismiss threshold so the spring-back
      // path runs and we observe both ascending and descending progress.
      await tester.dragFrom(tester.getCenter(gallery), const Offset(0, 200));
      await tester.pumpAndSettle();

      expect(progressLog, isNotEmpty);
      // All values are in [0, 1].
      expect(progressLog.every((p) => p >= 0.0 && p <= 1.0), isTrue);
      // Saw ascending progress during the drag, then spring-back to ~0.
      final peak = progressLog.reduce((a, b) => a > b ? a : b);
      expect(peak, greaterThan(0.0));
      expect(progressLog.last, lessThan(0.05));
    },
  );

  testWidgets(
    'ViewfinderDismiss: vertical drag past threshold fires onDismiss',
    (tester) async {
      var dismissed = 0;
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder(
              itemCount: 1,
              dismiss: ViewfinderDismiss(
                onDismiss: () => dismissed++,
                threshold: 0.1,
              ),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      );
      await settleImages(tester);

      final gallery = find.byType(Viewfinder);
      final center = tester.getCenter(gallery);
      await tester.dragFrom(center, const Offset(0, 500));
      await tester.pumpAndSettle();
      expect(dismissed, 1);
    },
  );

  testWidgets('ViewfinderController.jumpTo does not animate', (tester) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 5,
            controller: controller,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    controller.jumpTo(3);
    await tester.pump(); // one frame is enough for jump (no animation)
    expect(controller.currentIndex, 3);
  });

  testWidgets('Viewfinder: pageSpacing > 0 pads each page', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 2,
            pageSpacing: 40,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    // Find a Padding that's a descendant of PageView with exactly
    // horizontal: pageSpacing/2 insets.
    final padding = tester.widgetList<Padding>(
      find.descendant(
        of: find.byType(PageView),
        matching: find.byType(Padding),
      ),
    );
    expect(
      padding.any(
        (p) => p.padding == const EdgeInsets.symmetric(horizontal: 20),
      ),
      isTrue,
      reason: 'pageSpacing=40 should produce symmetric(horizontal: 20)',
    );
  });

  testWidgets('Viewfinder: PageUp/PageDown keys navigate', (tester) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            controller: controller,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(controller.currentIndex, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 0);
  });

  testWidgets('Viewfinder: arrow keys move pages, Esc fires onDismiss', (
    tester,
  ) async {
    final controller = ViewfinderController();
    var dismissed = 0;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            controller: controller,
            dismiss: ViewfinderDismiss(onDismiss: () => dismissed++),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    expect(controller.currentIndex, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 2);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(dismissed, 1);
  });

  testWidgets('Viewfinder: Esc resets zoom first, dismisses on second press', (
    tester,
  ) async {
    final galleryController = ViewfinderController();
    var dismissed = 0;

    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 2,
            controller: galleryController,
            dismiss: ViewfinderDismiss(onDismiss: () => dismissed++),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Zoom in by simulating a double-tap at the center.
    final viewer = find.byType(ZoomableViewport);
    final center = tester.getCenter(viewer);
    final g1 = await tester.startGesture(center);
    await g1.up();
    await tester.pump(const Duration(milliseconds: 50));
    final g2 = await tester.startGesture(center);
    await g2.up();
    await tester.pumpAndSettle();

    // Esc #1 should reset zoom, NOT dismiss.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(dismissed, 0);
    expect(
      galleryController.resetCurrentImage(),
      isFalse,
      reason: 'already reset',
    );

    // Esc #2 should now dismiss.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(dismissed, 1);
  });

  testWidgets('ViewfinderController.resetCurrentImage returns true only '
      'while zoomed', (tester) async {
    final galleryController = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 2,
            controller: galleryController,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Not zoomed → returns false.
    expect(galleryController.resetCurrentImage(), isFalse);

    // Zoom in via gesture.
    final viewer = find.byType(ZoomableViewport);
    final center = tester.getCenter(viewer);
    final g1 = await tester.startGesture(center);
    await g1.up();
    await tester.pump(const Duration(milliseconds: 50));
    final g2 = await tester.startGesture(center);
    await g2.up();
    await tester.pumpAndSettle();

    // Now zoomed → returns true.
    expect(galleryController.resetCurrentImage(), isTrue);
    await tester.pumpAndSettle();

    // After reset, returns false again.
    expect(galleryController.resetCurrentImage(), isFalse);
  });

  testWidgets('Viewfinder: keyboard shortcuts can be disabled', (tester) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            controller: controller,
            enableKeyboardShortcuts: false,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 0);
  });

  testWidgets(
    'ViewfinderImageController.canSwipe(horizontal) tracks zoom and edge state',
    (tester) async {
      final imageController = ViewfinderImageController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ViewfinderImage(
              image: memoryImage(),
              controller: imageController,
            ),
          ),
        ),
      );
      await settleImages(tester);

      // At initial scale: free to swipe.
      expect(imageController.canSwipe(Axis.horizontal), isTrue);

      // Center-anchored zoom: content overflows both sides, user is
      // neither at left nor right edge — PageView should be locked.
      imageController.animateToScale(3.0);
      await tester.pumpAndSettle();
      expect(imageController.scaleState, ViewfinderScaleState.zoomed);
      expect(
        imageController.canSwipe(Axis.horizontal),
        isFalse,
        reason: 'zoomed and centered: off both horizontal edges',
      );

      // Reset returns to initial — swipe allowed again.
      imageController.reset();
      await tester.pumpAndSettle();
      expect(imageController.canSwipe(Axis.horizontal), isTrue);
    },
  );

  testWidgets(
    'ViewfinderImageController.canSwipe(vertical) mirrors horizontal on the Y axis',
    (tester) async {
      final imageController = ViewfinderImageController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ViewfinderImage(
              image: memoryImage(),
              controller: imageController,
            ),
          ),
        ),
      );
      await settleImages(tester);

      expect(imageController.canSwipe(Axis.vertical), isTrue);

      imageController.animateToScale(3.0);
      await tester.pumpAndSettle();
      expect(
        imageController.canSwipe(Axis.vertical),
        isFalse,
        reason: 'zoomed and centered: off both vertical edges',
      );

      imageController.reset();
      await tester.pumpAndSettle();
      expect(imageController.canSwipe(Axis.vertical), isTrue);
    },
  );

  testWidgets('Viewfinder: vertical pager + zoomed page locks the pager '
      'when the image is off both vertical edges', (tester) async {
    // Regression: the gallery used to consult the horizontal canSwipe
    // signal regardless of pagerAxis, so a vertical pager would unlock
    // the pager on horizontal-edge state (wrong axis) and lock it on
    // vertical-edge state in the wrong direction. Verify the lock
    // now follows pagerAxis.
    final galleryController = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            controller: galleryController,
            pagerAxis: Axis.vertical,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Reach into the active ViewfinderImage's controller via the
    // PageView's currently-built page. The state tree exposes it via
    // the GestureDetector → ZoomableViewport hierarchy, but the
    // simplest hook is to drive the zoom through a real gesture.
    final viewer = find.byType(ZoomableViewport).first;
    final center = tester.getCenter(viewer);
    // Pinch out to ~3x.
    final p1 = await tester.startGesture(
      center - const Offset(20, 0),
      pointer: 1,
    );
    final p2 = await tester.startGesture(
      center + const Offset(20, 0),
      pointer: 2,
    );
    await tester.pump();
    await p1.moveTo(center - const Offset(120, 0));
    await p2.moveTo(center + const Offset(120, 0));
    await tester.pump();
    await p1.up();
    await p2.up();
    await tester.pumpAndSettle();
    // Sanity: didn't accidentally page-swipe via the pinch.
    expect(galleryController.currentIndex, 0);

    // Now try to swipe vertically as if to advance pages. The image
    // is zoomed and centered (off both vertical edges) so the pager
    // should be locked — index stays at 0.
    await tester.fling(
      find.byType(PageView),
      const Offset(0, -300),
      800,
      deviceKind: PointerDeviceKind.touch,
    );
    await tester.pumpAndSettle();
    expect(
      galleryController.currentIndex,
      0,
      reason:
          'zoomed off vertical edges: vertical pager swipe must stay locked',
    );
  });

  testWidgets('ViewfinderImage: PointerCancel during drag does not crash', (
    tester,
  ) async {
    final controller = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            controller: controller,
            doubleTapScales: const [1.0, 3.0],
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Zoom via controller so we can pan-test without racing double-tap.
    controller.animateToScale(3.0);
    await tester.pumpAndSettle();

    final viewer = find.byType(ZoomableViewport);
    final center = tester.getCenter(viewer);
    final g = await tester.startGesture(center);
    await g.moveBy(const Offset(20, 0));
    await g.cancel();
    await tester.pumpAndSettle();

    // No crash, controller still in a sane state.
    expect(controller.scale, greaterThan(1.01));
  });

  testWidgets('Viewfinder: popping the route snaps transform before Hero '
      'captures source rect', (tester) async {
    final galleryController = ViewfinderController();

    await tester.pumpWidget(
      TestApp(
        home: Builder(
          builder: (outer) => TestScaffold(
            body: Center(
              child: GestureDetector(
                onTap: () => Navigator.of(outer).push(
                  TestPageRoute<void>(
                    builder: (_) => TestScaffold(
                      body: Viewfinder(
                        itemCount: 1,
                        controller: galleryController,
                        itemBuilder: (_, _) => ViewfinderItem(
                          image: memoryImage(),
                          hero: const ViewfinderHero('photo'),
                        ),
                      ),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await settleImages(tester);

    // Grab the internal image controller via resetCurrentImage semantics.
    // Zoom in, then pop; assert gallery controller no longer reports zoom
    // (i.e., jumpToInitial ran before Hero flight).
    final viewer = find.byType(ZoomableViewport);
    final center = tester.getCenter(viewer);
    final g1 = await tester.startGesture(center);
    await g1.up();
    await tester.pump(const Duration(milliseconds: 50));
    final g2 = await tester.startGesture(center);
    await g2.up();
    await tester.pumpAndSettle();

    expect(
      galleryController.resetCurrentImage(),
      isTrue,
      reason: 'should be zoomed prior to pop',
    );
    await tester.pumpAndSettle();

    // Zoom again, then pop without resetting manually. PopScope hook
    // must snap the transform synchronously.
    final g3 = await tester.startGesture(center);
    await g3.up();
    await tester.pump(const Duration(milliseconds: 50));
    final g4 = await tester.startGesture(center);
    await g4.up();
    await tester.pumpAndSettle();
    expect(galleryController.resetCurrentImage(), isTrue);
    await tester.pumpAndSettle();

    // Re-zoom, then pop via Navigator.pop: PopScope must fire
    // jumpToInitial before Hero flight begins.
    final g5 = await tester.startGesture(center);
    await g5.up();
    await tester.pump(const Duration(milliseconds: 50));
    final g6 = await tester.startGesture(center);
    await g6.up();
    await tester.pumpAndSettle();

    // Snap: dispatch pop. Run one pump (not pumpAndSettle) so the Hero
    // flight is in progress. PopScope should have already snapped the
    // transformation.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).last);
    navigator.pop();
    await tester.pump();

    // Gallery is being torn down; by the time the Hero flight is one
    // frame in, the per-page controllers should have been asked to
    // jumpToInitial. The gallery controller itself may still report the
    // previous page index, but resetCurrentImage() should return false
    // because jumpToInitial zeroed the state.
    expect(
      galleryController.resetCurrentImage(),
      isFalse,
      reason: 'jumpToInitial must have run before the first Hero frame',
    );

    await tester.pumpAndSettle();
  });

  testWidgets('Viewfinder: only the current page carries a Hero tag', (
    tester,
  ) async {
    // PageView pre-builds neighbors — if every built page wore a Hero,
    // multiple thumbnails would fly on pop. Assert exactly one Hero
    // exists in the gallery subtree, tagged with the current index.
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 5,
            controller: ViewfinderController(initialIndex: 2),
            itemBuilder: (_, i) => ViewfinderItem(
              image: memoryImage(),
              hero: ViewfinderHero('photo-$i'),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // The neighbours are built, off stage.
    final built = find.byWidgetPredicate(
      (w) => w is ViewfinderImage,
      skipOffstage: false,
    );
    expect(built, findsNWidgets(3));
    final heroFinder = find.byType(Hero, skipOffstage: false);
    final heroes = tester.widgetList<Hero>(heroFinder).toList();
    expect(heroes, hasLength(1));
    expect(heroes.single.tag, 'photo-2');

    // Swipe to page 3; the Hero should follow, still exactly one.
    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();
    await settleImages(tester);

    final afterSwipe = tester.widgetList<Hero>(heroFinder).toList();
    expect(afterSwipe, hasLength(1));
    expect(afterSwipe.single.tag, 'photo-3');
  });

  testWidgets('ViewfinderHero forwards attributes to the Hero widget', (
    tester,
  ) async {
    RectTween rectTween(Rect? begin, Rect? end) =>
        RectTween(begin: begin, end: end);
    const shuttleContent = SizedBox.shrink(key: Key('shuttle'));
    Widget shuttle(
      BuildContext _,
      Animation<double> _,
      HeroFlightDirection _,
      BuildContext _,
      BuildContext _,
    ) => shuttleContent;
    Widget placeholder(BuildContext _, Size _, Widget child) => child;

    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            hero: ViewfinderHero(
              'tag',
              createRectTween: rectTween,
              flightShuttleBuilder: shuttle,
              placeholderBuilder: placeholder,
              transitionOnUserGestures: true,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final hero = tester.widget<Hero>(find.byType(Hero));
    expect(hero.tag, 'tag');
    expect(hero.createRectTween, same(rectTween));
    // Wrapped so the shuttle gets the gallery's scopes; outside a gallery
    // there are none, and the app's shuttle comes back as built.
    final heroContext = tester.element(find.byType(Hero));
    expect(
      hero.flightShuttleBuilder!(
        heroContext,
        kAlwaysCompleteAnimation,
        HeroFlightDirection.push,
        heroContext,
        heroContext,
      ),
      same(shuttleContent),
    );
    expect(hero.placeholderBuilder, same(placeholder));
    expect(hero.transitionOnUserGestures, isTrue);
  });

  testWidgets("a child page's default shuttle flies the destination hero's "
      'child, as Flutter\'s default does', (tester) async {
    await tester.pumpWidget(
      const TestApp(
        home: TestScaffold(
          body: ViewfinderImage.child(
            contentKey: 0,
            hero: ViewfinderHero('tag'),
            child: SizedBox.expand(),
          ),
        ),
      ),
    );
    final heroContext = tester.element(find.byType(Hero));
    final hero = heroContext.widget as Hero;
    // A side without a MediaQuery: the child as is.
    expect(
      hero.flightShuttleBuilder!(
        heroContext,
        kAlwaysCompleteAnimation,
        HeroFlightDirection.push,
        tester.binding.rootElement!,
        heroContext,
      ),
      same(hero.child),
    );
    // Both sides have one: the padding tweens, in either direction.
    for (final direction in HeroFlightDirection.values) {
      expect(
        hero.flightShuttleBuilder!(
          heroContext,
          kAlwaysCompleteAnimation,
          direction,
          heroContext,
          heroContext,
        ),
        isA<AnimatedBuilder>(),
      );
    }
  });

  testWidgets('ViewfinderImage onTapUp / onTapDown carry tap details', (
    tester,
  ) async {
    TapUpDetails? up;
    TapDownDetails? down;

    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            onTapUp: (d) => up = d,
            onTapDown: (d) => down = d,
          ),
        ),
      ),
    );
    await settleImages(tester);

    final tapPoint = tester.getCenter(
      find.byWidgetPredicate((w) => w is ViewfinderImage),
    );
    await tester.tapAt(tapPoint);
    await tester.pump(const Duration(milliseconds: 350));

    expect(down, isNotNull);
    expect(up, isNotNull);
    expect(down!.globalPosition, tapPoint);
    expect(up!.globalPosition, tapPoint);
  });

  group('ViewfinderChromeController', () {
    test('starts visible, toggle flips it, hide cancels timer', () {
      final c = ViewfinderChromeController(autoHideAfter: null);
      expect(c.visible, isTrue);
      c.toggle();
      expect(c.visible, isFalse);
      c.toggle();
      expect(c.visible, isTrue);
      c.hide();
      expect(c.visible, isFalse);
      c.dispose();
    });

    test('autoHideAfter fires and hides', () {
      fakeAsync((async) {
        final c = ViewfinderChromeController(
          autoHideAfter: const Duration(seconds: 1),
        );
        expect(c.visible, isTrue);
        async.elapse(const Duration(milliseconds: 999));
        expect(c.visible, isTrue);
        async.elapse(const Duration(milliseconds: 2));
        expect(c.visible, isFalse);
        c.dispose();
      });
    });

    test('bumpAutoHide resets the timer', () {
      fakeAsync((async) {
        final c = ViewfinderChromeController(
          autoHideAfter: const Duration(seconds: 1),
        );
        async.elapse(const Duration(milliseconds: 500));
        c.bumpAutoHide();
        async.elapse(const Duration(milliseconds: 700));
        expect(
          c.visible,
          isTrue,
          reason: 'bump should have reset the timer at t=500',
        );
        async.elapse(const Duration(milliseconds: 400));
        expect(c.visible, isFalse);
        c.dispose();
      });
    });

    test('dispose cancels pending timer without crashing', () {
      fakeAsync((async) {
        final c = ViewfinderChromeController(
          autoHideAfter: const Duration(seconds: 1),
        );
        c.dispose();
        async.elapse(const Duration(seconds: 2));
        // No exceptions from the timer firing after dispose.
      });
    });
  });

  testWidgets('Viewfinder: chrome controller toggles IgnorePointer and '
      'AnimatedOpacity around the indicator', (tester) async {
    final chrome = ViewfinderChromeController(autoHideAfter: null);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            chromeController: chrome,
            indicator: const ViewfinderPageIndicatorAdaptive(),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Find the IgnorePointer that wraps the overlay stack holding the
    // indicator, via tree ancestry.
    IgnorePointer overlayIgnorePointer() {
      final indicator = find.byType(ViewfinderPageIndicatorOverlay);
      final ignorePointer = find.ancestor(
        of: indicator,
        matching: find.byType(IgnorePointer),
      );
      return tester.widget<IgnorePointer>(ignorePointer.first);
    }

    AnimatedOpacity overlayOpacity() {
      final indicator = find.byType(ViewfinderPageIndicatorOverlay);
      final fader = find.ancestor(
        of: indicator,
        matching: find.byType(AnimatedOpacity),
      );
      return tester.widget<AnimatedOpacity>(fader.first);
    }

    // Visible initially.
    expect(overlayIgnorePointer().ignoring, isFalse);
    expect(overlayOpacity().opacity, 1.0);

    chrome.hide();
    await tester.pump();
    expect(overlayIgnorePointer().ignoring, isTrue);
    expect(overlayOpacity().opacity, 0.0);

    chrome.show();
    await tester.pump();
    expect(overlayIgnorePointer().ignoring, isFalse);
    expect(overlayOpacity().opacity, 1.0);
  });

  testWidgets('Viewfinder: chrome auto-hides while zoomed', (tester) async {
    final chrome = ViewfinderChromeController(autoHideAfter: null);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            chromeController: chrome,
            thumbnails: const ViewfinderThumbnails(size: 40),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(chrome.visible, isTrue);

    final viewer = find.byType(ZoomableViewport);
    final center = tester.getCenter(viewer);
    final g1 = await tester.startGesture(center);
    await g1.up();
    await tester.pump(const Duration(milliseconds: 50));
    final g2 = await tester.startGesture(center);
    await g2.up();
    await tester.pumpAndSettle();

    expect(chrome.visible, isFalse, reason: 'chrome should hide when zoomed');
  });

  testWidgets('ViewfinderImage: thumbImage stacks thumb + main with '
      'frameBuilder-driven cross-fade', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            thumbImage: memoryImage(),
            thumbCrossFadeDuration: const Duration(milliseconds: 50),
            thumbCrossFadeCurve: Curves.linear,
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Two Image widgets: the thumb, and the main stacked over it. The
    // main's frameBuilder drives the cross-fade.
    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(images.length, 2);
    final [thumb, main] = images;

    // Mount the frameBuilder output for the pre-frame (frame=null,
    // opacity 0) and post-frame (frame=0, opacity 1) cases to assert
    // the cross-fade contract.
    final ctx = tester.element(
      find.byWidgetPredicate((w) => w is ViewfinderImage),
    );
    final beforeFirstFrame = main.frameBuilder!(
      ctx,
      const SizedBox(),
      null,
      false,
    );
    final afterFirstFrame = main.frameBuilder!(ctx, const SizedBox(), 0, true);
    // The thumb's errorBuilder collapses to nothing — if the thumb
    // can't decode, the main image (stacked on top) carries the page.
    expect(
      thumb.errorBuilder!(ctx, Exception('boom'), StackTrace.current),
      isA<SizedBox>(),
    );

    await tester.pumpWidget(
      TestApp(home: Column(children: [beforeFirstFrame, afterFirstFrame])),
    );
    final fades = tester
        .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
        .toList();
    expect(fades, hasLength(2));
    expect(fades[0].opacity, 0.0);
    expect(fades[0].duration, const Duration(milliseconds: 50));
    expect(fades[0].curve, Curves.linear);
    expect(fades[1].opacity, 1.0);
    expect(fades[1].curve, Curves.linear);
  });

  testWidgets('ViewfinderImage without thumbImage has no second Image '
      'widget', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(body: ViewfinderImage(image: memoryImage())),
      ),
    );
    await settleImages(tester);
    expect(tester.widgetList<Image>(find.byType(Image)).length, 1);
  });

  testWidgets('Viewfinder: slideType onlyImage wraps only the pager '
      'with Dismissible (thumbnails stay put)', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 2,
            thumbnails: const ViewfinderThumbnails(size: 40),
            dismiss: ViewfinderDismiss(
              onDismiss: () {},
              slideType: ViewfinderDismissSlideType.onlyImage,
            ),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Dismissible wraps the pager (inside the Column), not the outer
    // body. Find the ThumbnailBar and the Dismissible, assert the bar
    // is NOT an ancestor of the Dismissible.
    final dismissibleFinder = find.byType(ViewfinderDismissible);
    final thumbBarFinder = find.byType(ViewfinderThumbnailStrip);
    expect(dismissibleFinder, findsOneWidget);
    expect(thumbBarFinder, findsOneWidget);
    // The thumbnail bar should NOT be inside the dismissible — that's
    // the whole point of onlyImage mode.
    expect(
      find.descendant(of: dismissibleFinder, matching: thumbBarFinder),
      findsNothing,
    );
  });

  testWidgets('Viewfinder: slideType wholePage (default) wraps thumbnails '
      'too', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 2,
            thumbnails: const ViewfinderThumbnails(size: 40),
            dismiss: ViewfinderDismiss(onDismiss: () {}),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final dismissibleFinder = find.byType(ViewfinderDismissible);
    final thumbBarFinder = find.byType(ViewfinderThumbnailStrip);
    // In wholePage mode, the thumbnail bar IS inside the dismissible.
    expect(
      find.descendant(of: dismissibleFinder, matching: thumbBarFinder),
      findsOneWidget,
    );
  });

  testWidgets('Viewfinder: zoomed pan past the edge hits the canPan '
      'at-boundary branch', (tester) async {
    // itemCount=1 so any targetIndex from the at-boundary branch is
    // out-of-bounds → gate returns true (pan stays inside). Exercises
    // both the targetIndex computation and the bounds check.
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 1,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    final center = tester.getCenter(find.byType(ZoomableViewport));

    // Pinch hard to zoom deeply (content extent >> viewport).
    final a = await tester.startGesture(
      center - const Offset(5, 0),
      pointer: 1,
    );
    final b = await tester.startGesture(
      center + const Offset(5, 0),
      pointer: 2,
    );
    await tester.pump();
    await a.moveBy(const Offset(-250, 0));
    await b.moveBy(const Offset(250, 0));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pumpAndSettle();

    // Aggressive left pan that clamps against the right edge, then
    // continues — later events hit canPan with atBoundary=true and
    // reach the targetIndex / out-of-bounds branch.
    final p = await tester.startGesture(center);
    for (var i = 0; i < 20; i++) {
      await p.moveBy(const Offset(-200, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await p.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Viewfinder: real pinch inside gallery exercises the '
      'canPan gate for the current page', (tester) async {
    final galleryController = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 3,
              controller: galleryController,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(ZoomableViewport));
    // Two-finger pinch to zoom in.
    final a = await tester.startGesture(
      center - const Offset(20, 0),
      pointer: 1,
    );
    final b = await tester.startGesture(
      center + const Offset(20, 0),
      pointer: 2,
    );
    await tester.pump();
    await a.moveBy(const Offset(-120, 0));
    await b.moveBy(const Offset(120, 0));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pumpAndSettle();

    // Now zoomed — try a horizontal single-finger pan. The canPan gate
    // runs for the current page.
    final p = await tester.startGesture(center);
    await p.moveBy(const Offset(-40, 0));
    await p.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Viewfinder: tap area with chromeController toggles chrome', (
    tester,
  ) async {
    final chrome = ViewfinderChromeController(autoHideAfter: null);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            chromeController: chrome,
            indicator: const ViewfinderPageIndicatorAdaptive(),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(chrome.visible, isTrue);

    // Tap the gallery area. Because ViewfinderImage's GestureDetector
    // has onDoubleTap, the outer tap recognizer waits ~300ms for
    // disambiguation. Pump past the window.
    final center = tester.getCenter(find.byType(ZoomableViewport));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(chrome.visible, isFalse);
  });

  testWidgets('ViewfinderPageIndicator renders numeric fallback', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 20,
            indicator: const ViewfinderPageIndicatorAdaptive(maxDots: 5),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(find.text('1 / 20'), findsOneWidget);
  });

  testWidgets('PageIndicator Dots: renders dots even past 12 items, no label', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 30,
            indicator: const ViewfinderPageIndicatorDots(),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    // No numeric label.
    expect(find.text('1 / 30'), findsNothing);
    // One dot (AnimatedContainer) per item, all rendered.
    final overlay = find.byType(ViewfinderPageIndicatorOverlay);
    expect(
      find.descendant(of: overlay, matching: find.byType(AnimatedContainer)),
      findsNWidgets(30),
    );
  });

  testWidgets('PageIndicator Dots: dotsBuilder replaces the rendered row', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 30,
            indicator: ViewfinderPageIndicatorDots(
              dotsBuilder: (context, currentIndex, itemCount, reverse) =>
                  Text('$currentIndex/$itemCount/$reverse'),
            ),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    expect(find.text('0/30/false'), findsOneWidget);
    // The default dots are gone entirely — the builder owns the row.
    final overlay = find.byType(ViewfinderPageIndicatorOverlay);
    expect(
      find.descendant(of: overlay, matching: find.byType(AnimatedContainer)),
      findsNothing,
    );
    // The semantics wrapper still describes the position (the custom
    // row's own text merges into the same node).
    expect(find.bySemanticsLabel(RegExp('Page 1 of 30')), findsOneWidget);
  });

  testWidgets('PageIndicator Label: renders default "i / N" pill', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            indicator: const ViewfinderPageIndicatorLabel(),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('PageIndicator Label: custom labelBuilder receives indices', (
    tester,
  ) async {
    final controller = ViewfinderController(initialIndex: 2);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 7,
            controller: controller,
            indicator: ViewfinderPageIndicatorLabel(
              labelBuilder: (_, current, total) => Text(
                'page=${current + 1} of $total',
                textDirection: TextDirection.ltr,
              ),
            ),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(find.text('page=3 of 7'), findsOneWidget);
    // Default pill must NOT render alongside the custom label.
    expect(find.text('3 / 7'), findsNothing);
  });

  testWidgets('PageIndicator Adaptive: dots at/below threshold', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 4,
            indicator: const ViewfinderPageIndicatorAdaptive(maxDots: 5),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(find.text('1 / 4'), findsNothing);
    final overlay = find.byType(ViewfinderPageIndicatorOverlay);
    expect(
      find.descendant(of: overlay, matching: find.byType(AnimatedContainer)),
      findsNWidgets(4),
    );
  });

  testWidgets(
    'PageIndicator Adaptive: custom labelBuilder used past threshold',
    (tester) async {
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder(
              itemCount: 10,
              indicator: ViewfinderPageIndicatorAdaptive(
                maxDots: 5,
                label: ViewfinderPageIndicatorLabel(
                  labelBuilder: (_, current, total) => Text(
                    'idx=$current/$total',
                    textDirection: TextDirection.ltr,
                  ),
                ),
              ),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      );
      await settleImages(tester);
      expect(find.text('idx=0/10'), findsOneWidget);
    },
  );

  testWidgets(
    'PageIndicator Adaptive: itemCount=0 renders nothing (no assert)',
    (tester) async {
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder(
              itemCount: 0,
              indicator: const ViewfinderPageIndicatorAdaptive(),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // The overlay short-circuits to SizedBox.shrink for empty galleries.
      final overlay = find.byType(ViewfinderPageIndicatorOverlay);
      expect(
        find.descendant(of: overlay, matching: find.byType(AnimatedContainer)),
        findsNothing,
      );
      expect(find.text('1 / 0'), findsNothing);
    },
  );

  test('PageIndicator Adaptive: rejects negative maxDots at construction', () {
    expect(
      () => ViewfinderPageIndicatorAdaptive(maxDots: -1),
      throwsA(isA<AssertionError>()),
    );
    // Defaults match — should construct (const) without asserting.
    expect(() => const ViewfinderPageIndicatorAdaptive(), returnsNormally);
  });

  testWidgets(
    'PageIndicator Adaptive: debug assert flags inner alignment/padding '
    'customization (release silently ignores)',
    (tester) async {
      Future<void> pumpWith(ViewfinderPageIndicator indicator) async {
        await tester.pumpWidget(
          TestApp(
            home: TestScaffold(
              body: Viewfinder(
                itemCount: 3,
                indicator: indicator,
                itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
              ),
            ),
          ),
        );
      }

      await pumpWith(
        const ViewfinderPageIndicatorAdaptive(
          dots: ViewfinderPageIndicatorDots(alignment: Alignment.topCenter),
        ),
      );
      expect(tester.takeException(), isA<AssertionError>());

      await pumpWith(
        const ViewfinderPageIndicatorAdaptive(
          label: ViewfinderPageIndicatorLabel(padding: EdgeInsets.zero),
        ),
      );
      expect(tester.takeException(), isA<AssertionError>());
    },
  );

  testWidgets('Viewfinder: out-of-range initialIndex clamps to last page', (
    tester,
  ) async {
    final controller = ViewfinderController(initialIndex: 99);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            controller: controller,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    // Internal state used the clamped index when building PageView, so
    // the gallery is on the last actual page.
    expect(find.byType(PageView), findsOneWidget);
    // The semantic label reflects the clamped index, not 100 / 3.
    expect(find.bySemanticsLabel('Photo gallery, 3 of 3'), findsOneWidget);
  });

  testWidgets('Viewfinder: shrinking itemCount past currentIndex re-clamps', (
    tester,
  ) async {
    final controller = ViewfinderController(initialIndex: 4);
    Widget build(int count) => TestApp(
      home: TestScaffold(
        body: Viewfinder(
          itemCount: count,
          controller: controller,
          itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
        ),
      ),
    );
    await tester.pumpWidget(build(5));
    await settleImages(tester);
    expect(controller.currentIndex, 4);

    // Shrink — now the previously-last page is gone.
    await tester.pumpWidget(build(2));
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);
    expect(find.bySemanticsLabel('Photo gallery, 2 of 2'), findsOneWidget);
  });

  testWidgets('Viewfinder: a shrinking itemCount re-clamps in place instead of '
      'notifying from the build phase', (tester) async {
    final controller = ViewfinderController(initialIndex: 4);
    final count = ValueNotifier<int>(5);
    final rebuilds = ValueNotifier<int>(0);
    addTearDown(count.dispose);
    addTearDown(rebuilds.dispose);
    var notifications = 0;
    int? readByDescendant;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ListenableBuilder(
            listenable: Listenable.merge([count, rebuilds]),
            builder: (context, _) => Viewfinder(
              itemCount: count.value,
              controller: controller,
              // Built in the same frame, after `didUpdateWidget`:
              // it must never see an index past the new range.
              chromeOverlays: [
                Builder(
                  builder: (context) {
                    readByDescendant = controller.currentIndex;
                    return const SizedBox.shrink();
                  },
                ),
              ],
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    // The ordinary app pattern: a controller listener rebuilding an
    // ancestor. Notifying from `didUpdateWidget` would mark it dirty
    // mid-build.
    controller.addListener(() {
      notifications++;
      rebuilds.value++;
    });
    await settleImages(tester);

    count.value = 2;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(controller.currentIndex, 1);
    expect(readByDescendant, 1);
    expect(notifications, 0);
  });

  testWidgets(
    'Viewfinder: itemCount=0 reports an empty-gallery semantic label',
    (tester) async {
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder(
              itemCount: 0,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Photo gallery, empty'), findsOneWidget);
    },
  );

  testWidgets('Viewfinder: itemCount=0 builds without crashing', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 0,
            thumbnails: const ViewfinderThumbnails(size: 40),
            indicator: const ViewfinderPageIndicatorAdaptive(),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(PageView), findsOneWidget);
  });

  testWidgets('Viewfinder: zoomed at left edge with no previous page '
      'keeps the gesture inside (canPan returns true)', (tester) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 2,
              controller: controller,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(ZoomableViewport));

    // Step 1: pinch to ~3× so the content overflows the viewport.
    final a = await tester.startGesture(
      center - const Offset(20, 0),
      pointer: 1,
    );
    final b = await tester.startGesture(
      center + const Offset(20, 0),
      pointer: 2,
    );
    await tester.pump();
    await a.moveBy(const Offset(-40, 0));
    await b.moveBy(const Offset(40, 0));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pumpAndSettle();

    // Step 2: anchor the content's left edge against the viewport's
    // left by panning rightward and releasing. After release the
    // image controller reports canSwipe(horizontal)=true.
    final anchor = await tester.startGesture(center);
    for (var i = 0; i < 30; i++) {
      await anchor.moveBy(const Offset(30, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await anchor.up();
    await tester.pumpAndSettle();

    // Step 3: start a new pan gesture; canPan is consulted at slop
    // crossing with state=zoomed AND atBoundary=true. Sign=+1
    // (finger right) → targetIndex = 0 + (-1) = -1 (out of bounds)
    // → returns true (stay inside). Page must not advance.
    final p = await tester.startGesture(center);
    await p.moveBy(const Offset(80, 0));
    await tester.pump();
    await p.up();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(controller.currentIndex, 0);
  });

  testWidgets('ZoomableViewport: fast release at initial scale '
      'goes through the no-fling snap-back branch without crashing', (
    tester,
  ) async {
    final controller = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: ViewfinderImage(
              image: memoryImage(),
              controller: controller,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Fast horizontal swipe with no preceding zoom — release with
    // velocity but scale == 1.0, so the fling guard rejects and the
    // snap-back path runs (no-op for content that fits the viewport).
    await tester.fling(
      find.byType(ZoomableViewport),
      const Offset(200, 0),
      1500,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The no-op snap-back leaves the content at its initial transform —
    // the rejected fling neither zoomed nor shifted it.
    expect(controller.scale, closeTo(1.0, 0.01));
    expect(controller.currentTransform.storage[12], closeTo(0.0, 0.01));
  });

  testWidgets('ZoomableViewport: starting a new gesture during fling '
      'cancels the running animation cleanly', (tester) async {
    final imageController = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: ViewfinderImage(
              image: memoryImage(),
              controller: imageController,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    imageController.animateToScale(4.0);
    await tester.pumpAndSettle();

    final center = tester.getCenter(find.byType(ZoomableViewport));

    // Fling: high-velocity release while zoomed > 1.01 enters the
    // FrictionSimulation-driven fling path.
    await tester.fling(
      find.byType(ZoomableViewport),
      const Offset(120, 0),
      2000,
    );
    // Pump just one frame so the fling is in flight but not done.
    await tester.pump(const Duration(milliseconds: 50));

    // Second gesture interrupts the fling (hits _stopFling()).
    final p = await tester.startGesture(center);
    await p.moveBy(const Offset(-20, 0));
    await tester.pump();
    await p.up();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('ZoomableViewport: starting a new gesture during snap-back '
      'cancels the running animation cleanly', (tester) async {
    final imageController = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: ViewfinderImage(
              image: memoryImage(),
              controller: imageController,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    imageController.animateToScale(4.0);
    await tester.pumpAndSettle();

    final center = tester.getCenter(find.byType(ZoomableViewport));

    // First gesture: pull into elastic over-pan and release. Snap-back
    // animation begins.
    final p1 = await tester.startGesture(center);
    for (var i = 0; i < 30; i++) {
      await p1.moveBy(const Offset(30, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await p1.up();
    // Pump just one frame so the snap-back animation is in flight but
    // not done.
    await tester.pump(const Duration(milliseconds: 50));

    // Second gesture interrupts the snap-back.
    final p2 = await tester.startGesture(center);
    await p2.moveBy(const Offset(-20, 0));
    await tester.pump();
    await p2.up();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('ZoomableViewport: rubber-band over-pan while dragging, '
      'snap-back to strict clamp on release', (tester) async {
    final imageController = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: ViewfinderImage(
              image: memoryImage(),
              controller: imageController,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    Matrix4 currentMatrix() => tester
        .widget<ZoomableViewport>(find.byType(ZoomableViewport))
        .transformationController
        .value;

    // Zoom in programmatically so the content is well past the viewport.
    imageController.animateToScale(4.0);
    await tester.pumpAndSettle();
    expect(currentMatrix().getMaxScaleOnAxis(), closeTo(4.0, 0.01));

    // Drive a hard rightward single-pointer pan that pushes the
    // content's left edge past the viewport's left edge — the
    // rubber-band region. Stop short of release so we sample the
    // live elastic translation.
    final center = tester.getCenter(find.byType(ZoomableViewport));
    final p = await tester.startGesture(center);
    for (var i = 0; i < 30; i++) {
      await p.moveBy(const Offset(30, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final midTx = currentMatrix().storage[12];

    await p.up();
    await tester.pumpAndSettle();
    final endTx = currentMatrix().storage[12];

    // Strict-clamp position when over-panned past the left edge is
    // tx == 0 (content's left aligns with viewport's left).
    expect(endTx, closeTo(0.0, 0.5));
    // Mid-gesture sat in elastic over-pan — further right than the
    // strict-clamp position the snap-back pulled us to.
    expect(midTx, greaterThan(endTx + 10));
  });

  testWidgets('Viewfinder: default swipeDragDevices includes mouse, '
      'so mouse-drag swipes the PageView', (tester) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            controller: controller,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // The ScrollConfiguration the gallery installs should expose
    // every PointerDeviceKind to its descendant Scrollable.
    final pageView = find.byType(PageView);
    final scrollContext = tester.element(pageView);
    final dragDevices = ScrollConfiguration.of(scrollContext).dragDevices;
    expect(dragDevices, containsAll(kViewfinderDefaultSwipeDragDevices));

    // And functionally: a mouse fling does scroll the pager.
    await tester.fling(
      pageView,
      const Offset(-400, 0),
      1000,
      deviceKind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);
  });

  testWidgets('Viewfinder: restricting swipeDragDevices to touch '
      'blocks mouse-drag page changes', (tester) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            controller: controller,
            swipeDragDevices: const {PointerDeviceKind.touch},
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final pageView = find.byType(PageView);
    await tester.fling(
      pageView,
      const Offset(-400, 0),
      1000,
      deviceKind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 0);

    // Touch fling still swipes.
    await tester.fling(
      pageView,
      const Offset(-400, 0),
      1000,
      deviceKind: PointerDeviceKind.touch,
    );
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);
  });

  testWidgets('Viewfinder.images: builds N pages from the provider list', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder.images(List.generate(3, (_) => memoryImage())),
        ),
      ),
    );
    await settleImages(tester);
    expect(find.bySemanticsLabel('Photo gallery, 1 of 3'), findsOneWidget);
  });

  testWidgets(
    'Viewfinder.images: thumbImage and semanticLabel callbacks are invoked',
    (tester) async {
      final thumbCalls = <int>[];
      final labelCalls = <int>[];
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder.images(
              List.generate(2, (_) => memoryImage()),
              thumbImage: (i) {
                thumbCalls.add(i);
                return memoryImage();
              },
              semanticLabel: (i) {
                labelCalls.add(i);
                return 'photo $i';
              },
            ),
          ),
        ),
      );
      await settleImages(tester);
      // Both callbacks fire with the page index while the gallery's
      // itemBuilder runs. Page 0 is current; page 1 is pre-built by
      // PageView. Use containsAll so we don't depend on call order or
      // the exact viewport-cache strategy.
      expect(thumbCalls, containsAll([0, 1]));
      expect(labelCalls, containsAll([0, 1]));
    },
  );

  testWidgets('Viewfinder.images: hero callback wires per-page Hero', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder.images(
            List.generate(3, (_) => memoryImage()),
            controller: ViewfinderController(initialIndex: 1),
            hero: (i) => ViewfinderHero('photo-$i'),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Only the current page wears a Hero (page 1, index 1).
    final heroes = tester
        .widgetList<Hero>(find.byType(Hero, skipOffstage: false))
        .toList();
    expect(heroes, hasLength(1));
    expect(heroes.single.tag, 'photo-1');
  });

  testWidgets('Viewfinder.images: forwards dismiss to the gallery', (
    tester,
  ) async {
    var dismissed = 0;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder.images(
            [memoryImage()],
            dismiss: ViewfinderDismiss(
              onDismiss: () => dismissed++,
              threshold: 0.1,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(Viewfinder));
    await tester.dragFrom(center, const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(dismissed, 1);
  });

  testWidgets(
    'Viewfinder.images: thumbCrossFade* / gaplessPlayback are forwarded to '
    'each ViewfinderItem',
    (tester) async {
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder.images(
              [memoryImage()],
              thumbImage: (_) => memoryImage(),
              thumbCrossFadeDuration: const Duration(milliseconds: 75),
              thumbCrossFadeCurve: Curves.linear,
              gaplessPlayback: false,
            ),
          ),
        ),
      );
      await settleImages(tester);
      final main = tester.widgetList<Image>(find.byType(Image)).last;
      expect(main.gaplessPlayback, isFalse);
      final faded = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity),
      );
      expect(faded.duration, const Duration(milliseconds: 75));
      expect(faded.curve, Curves.linear);
    },
  );

  testWidgets(
    'Viewfinder.single: thumbCrossFade* / gaplessPlayback are forwarded to '
    'the lone ViewfinderItem',
    (tester) async {
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder.single(
              image: memoryImage(),
              thumbImage: memoryImage(),
              thumbCrossFadeDuration: const Duration(milliseconds: 75),
              thumbCrossFadeCurve: Curves.linear,
              gaplessPlayback: false,
            ),
          ),
        ),
      );
      await settleImages(tester);
      final main = tester.widgetList<Image>(find.byType(Image)).last;
      expect(main.gaplessPlayback, isFalse);
      final faded = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity),
      );
      expect(faded.duration, const Duration(milliseconds: 75));
      expect(faded.curve, Curves.linear);
    },
  );

  testWidgets(
    'Viewfinder.images: reverse / allowEdgeHandoff / rubberBandPan are '
    'forwarded to the underlying Viewfinder',
    (tester) async {
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Viewfinder.images(
              [memoryImage(), memoryImage(), memoryImage()],
              reverse: true,
              allowEdgeHandoff: false,
              rubberBandPan: false,
            ),
          ),
        ),
      );
      await settleImages(tester);
      final inner = tester.widget<Viewfinder>(find.byType(Viewfinder));
      expect(inner.reverse, isTrue);
      expect(inner.allowEdgeHandoff, isFalse);
      expect(inner.rubberBandPan, isFalse);
      // PageView.reverse confirms the option actually reaches the pager.
      final pv = tester.widget<PageView>(find.byType(PageView));
      expect(pv.reverse, isTrue);
    },
  );

  test('Viewfinder: pagerAxis: vertical with non-null dismiss is rejected '
      'by debug assert', () {
    expect(
      () => Viewfinder(
        itemCount: 1,
        pagerAxis: Axis.vertical,
        dismiss: ViewfinderDismiss(onDismiss: () {}),
        itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
      ),
      throwsA(isA<AssertionError>()),
    );
    // Sanity: vertical without dismiss is fine.
    expect(
      () => Viewfinder(
        itemCount: 1,
        pagerAxis: Axis.vertical,
        itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
      ),
      returnsNormally,
    );
    // Sanity: horizontal with dismiss is fine.
    expect(
      () => Viewfinder(
        itemCount: 1,
        dismiss: ViewfinderDismiss(onDismiss: () {}),
        itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
      ),
      returnsNormally,
    );
  });

  testWidgets(
    'ViewfinderImageController.canSwipe(horizontal) tracks the rotated '
    'AABB, not raw translation',
    (tester) async {
      // Regression for the pre-0.2.0 implementation that consulted
      // m.storage[12]/[13] directly and so misreported edge state when
      // `rotateEnabled: true`. The clamp also uses the AABB, so the
      // edge gate stays in sync with it.
      final imageController = ViewfinderImageController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: ViewfinderImage(
                image: memoryImage(),
                controller: imageController,
                rotateEnabled: true,
              ),
            ),
          ),
        ),
      );
      await settleImages(tester);

      // 3× scale plus 30° rotation around the viewport center: the
      // rotated AABB overflows on both sides → the user is at neither
      // horizontal edge → no handoff yet.
      final m = Matrix4.identity()
        ..translateByDouble(200.0, 200.0, 0, 1)
        ..rotateZ(0.5236)
        ..scaleByDouble(3.0, 3.0, 1, 1)
        ..translateByDouble(-200.0, -200.0, 0, 1);
      imageController.jumpToTransform(m);
      await tester.pumpAndSettle();

      expect(imageController.scaleState, ViewfinderScaleState.zoomed);
      expect(imageController.canSwipe(Axis.horizontal), isFalse);
    },
  );

  testWidgets(
    'ViewfinderImageController.canSwipe(vertical) tracks the rotated AABB',
    (tester) async {
      final imageController = ViewfinderImageController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: ViewfinderImage(
                image: memoryImage(),
                controller: imageController,
                rotateEnabled: true,
              ),
            ),
          ),
        ),
      );
      await settleImages(tester);

      final m = Matrix4.identity()
        ..translateByDouble(200.0, 200.0, 0, 1)
        ..rotateZ(0.5236)
        ..scaleByDouble(3.0, 3.0, 1, 1)
        ..translateByDouble(-200.0, -200.0, 0, 1);
      imageController.jumpToTransform(m);
      await tester.pumpAndSettle();

      expect(imageController.scaleState, ViewfinderScaleState.zoomed);
      expect(imageController.canSwipe(Axis.vertical), isFalse);
    },
  );

  testWidgets('canSwipe reports both axes blocked at 180° centered', (
    tester,
  ) async {
    // At 180° centered scale 2 the rotated AABB overflows the
    // viewport on every side — no edge reached, no handoff.
    final imageController = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: ViewfinderImage(
              image: memoryImage(),
              controller: imageController,
              rotateEnabled: true,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final m = Matrix4.identity()
      ..translateByDouble(200.0, 200.0, 0, 1)
      ..rotateZ(3.1416)
      ..scaleByDouble(2.0, 2.0, 1, 1)
      ..translateByDouble(-200.0, -200.0, 0, 1);
    imageController.jumpToTransform(m);
    await tester.pumpAndSettle();

    expect(imageController.scaleState, ViewfinderScaleState.zoomed);
    expect(imageController.canSwipe(Axis.horizontal), isFalse);
    expect(imageController.canSwipe(Axis.vertical), isFalse);
  });

  testWidgets('canSwipe surrenders all gates on a singular jumpToTransform '
      'matrix instead of throwing', (tester) async {
    // jumpToTransform bypasses the boundary clamp by design, so a
    // pathological caller-supplied matrix can be degenerate (e.g.,
    // scale 0). The transform listener fires on every set; the gates
    // must return safe defaults instead of throwing. (A zero scale
    // reads as the initial scale state, whose early return surrenders
    // every gate.)
    final imageController = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: ViewfinderImage(
              image: memoryImage(),
              controller: imageController,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // All-zeros 4x4: rank 0, determinant 0. Singular.
    imageController.jumpToTransform(Matrix4.zero());
    await tester.pumpAndSettle();

    // No throw, and the gates default open.
    expect(imageController.canSwipe(Axis.horizontal), isTrue);
    expect(imageController.canSwipe(Axis.vertical), isTrue);
  });

  testWidgets(
    'ViewfinderImageController: attaching to multiple ViewfinderImage '
    'widgets at once trips a debug assert',
    (tester) async {
      // 1 controller = 1 view. Sharing across widgets would silently
      // overwrite the binding (release) or produce incorrect reads
      // (because per-state fields like scaleState would resolve to
      // whichever widget attached last).
      final shared = ViewfinderImageController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Column(
              children: [
                Expanded(
                  child: ViewfinderImage(
                    image: memoryImage(),
                    controller: shared,
                  ),
                ),
                Expanded(
                  child: ViewfinderImage(
                    image: memoryImage(),
                    controller: shared,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      // The second ViewfinderImage's initState calls _attach while the
      // first is still attached → debug assert fires.
      expect(tester.takeException(), isA<AssertionError>());
    },
  );

  testWidgets('ViewfinderImage: deactivate detaches and activate re-attaches '
      'the controller across a GlobalKey-driven tree move', (tester) async {
    // GlobalKey moves trigger deactivate (old slot) then activate
    // (new slot) on the same State instance — without re-attaching
    // in activate, the controller would be left detached.
    final key = GlobalKey();
    final controller = ViewfinderImageController();
    final inA = ValueNotifier<bool>(true);
    addTearDown(inA.dispose);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: inA,
            builder: (_, slotA, _) {
              final viewer = ViewfinderImage(
                key: key,
                image: memoryImage(),
                controller: controller,
              );
              return Column(
                children: [
                  Expanded(child: slotA ? viewer : const SizedBox.expand()),
                  Expanded(child: slotA ? const SizedBox.expand() : viewer),
                ],
              );
            },
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Initial bind: controller drives the viewer.
    controller.animateToScale(3.0);
    await tester.pumpAndSettle();
    expect(controller.scaleState, ViewfinderScaleState.zoomed);

    // Move to slot B — same State, deactivate then activate.
    inA.value = false;
    await tester.pumpAndSettle();

    // After the move, the controller is still bound and reads the
    // (preserved) zoom state from the same State instance.
    expect(controller.scaleState, ViewfinderScaleState.zoomed);
    controller.reset();
    await tester.pumpAndSettle();
    expect(controller.scaleState, ViewfinderScaleState.initial);
  });

  testWidgets('Viewfinder.single: shows exactly one page', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(body: Viewfinder.single(image: memoryImage())),
      ),
    );
    await settleImages(tester);
    // Exactly one page is built for the single image — no more.
    expect(find.byType(ZoomableViewport), findsOneWidget);
  });

  testWidgets('Viewfinder.single: dismiss fires onDismiss on vertical drag', (
    tester,
  ) async {
    var dismissed = 0;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder.single(
            image: memoryImage(),
            dismiss: ViewfinderDismiss(
              onDismiss: () => dismissed++,
              threshold: 0.1,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(Viewfinder));
    await tester.dragFrom(center, const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(dismissed, 1);
  });

  group('ViewfinderDismiss.confirmDismiss', () {
    late List<double> progress;
    late int dismissed;
    late Completer<bool?> answer;

    // Built inside the test body: a Completer made in setUp lives outside
    // the test's fake-async zone, so completing it would not flush on pump.
    Widget gallery({bool overscroll = false, int itemCount = 1}) {
      progress = [];
      dismissed = 0;
      answer = Completer<bool?>();
      return TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: itemCount,
            dismissOnOverscroll: overscroll,
            scrollPhysics: overscroll ? const BouncingScrollPhysics() : null,
            dismiss: ViewfinderDismiss(
              threshold: 0.1,
              onDismiss: () => dismissed++,
              confirmDismiss: () => answer.future,
              onProgress: progress.add,
            ),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      );
    }

    Future<void> dragOut(WidgetTester tester) async {
      await tester.pumpWidget(gallery());
      await settleImages(tester);
      final center = tester.getCenter(find.byType(Viewfinder));
      await tester.dragFrom(center, const Offset(0, 200));
      await tester.pumpAndSettle();
    }

    testWidgets('keeps the gallery dragged out while it is pending', (
      tester,
    ) async {
      await dragOut(tester);
      expect(dismissed, 0);
      expect(progress.last, greaterThan(0.1));
    });

    testWidgets('true dismisses', (tester) async {
      await dragOut(tester);
      answer.complete(true);
      await tester.pumpAndSettle();
      expect(dismissed, 1);
    });

    for (final declined in [false, null]) {
      testWidgets('$declined springs the gallery back to rest', (tester) async {
        await dragOut(tester);
        answer.complete(declined);
        await tester.pumpAndSettle();
        expect(dismissed, 0);
        expect(progress.last, 0.0);
      });
    }

    testWidgets('a gallery that leaves while it is pending does not '
        'dismiss', (tester) async {
      await dragOut(tester);
      await tester.pumpWidget(const TestApp(home: SizedBox.shrink()));
      answer.complete(true);
      await tester.pump();
      expect(dismissed, 0);
    });

    testWidgets('decides Escape too', (tester) async {
      await tester.pumpWidget(gallery());
      await settleImages(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(dismissed, 0);
      answer.complete(true);
      await tester.pump();
      expect(dismissed, 1);
    });

    testWidgets('a declined Escape does not dismiss', (tester) async {
      await tester.pumpWidget(gallery());
      await settleImages(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      answer.complete(false);
      await tester.pump();
      expect(dismissed, 0);
    });

    testWidgets('a gallery that leaves before Escape is decided does not '
        'dismiss', (tester) async {
      await tester.pumpWidget(gallery());
      await settleImages(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpWidget(const TestApp(home: SizedBox.shrink()));
      answer.complete(true);
      await tester.pump();
      expect(dismissed, 0);
    });

    testWidgets('decides an overscroll dismissal too', (tester) async {
      await tester.pumpWidget(gallery(overscroll: true, itemCount: 2));
      await settleImages(tester);
      await tester.drag(find.byType(PageView), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(dismissed, 0);
      answer.complete(true);
      await tester.pump();
      expect(dismissed, 1);
    });
  });

  testWidgets('ViewfinderDismiss: a dismissal whose callback does not '
      'navigate springs back to rest', (tester) async {
    var dismissed = 0;
    final progress = <double>[];
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            dismiss: ViewfinderDismiss(
              threshold: 0.1,
              onDismiss: () => dismissed++,
              onProgress: progress.add,
            ),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(Viewfinder));
    await tester.dragFrom(center, const Offset(0, 200));
    await tester.pumpAndSettle();

    expect(dismissed, 1);
    // The callback neither popped nor pushed; the gallery returns to
    // rest instead of staying dragged out.
    expect(progress.last, 0.0);
  });

  testWidgets('ViewfinderDismiss: a dismissal that navigates keeps the '
      'dragged-out state for the exit visuals', (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    final progress = <double>[];
    await tester.pumpWidget(
      TestApp(
        navigatorKey: navKey,
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            dismiss: ViewfinderDismiss(
              threshold: 0.1,
              onDismiss: () => navKey.currentState!.push(
                PageRouteBuilder<void>(
                  opaque: false,
                  pageBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
              onProgress: progress.add,
            ),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(Viewfinder));
    await tester.dragFrom(center, const Offset(0, 200));
    await tester.pumpAndSettle();

    // A route was pushed on top; the dragged-out state stays to feed
    // the exit visuals.
    expect(progress.last, greaterThan(0.1));
  });

  // -------------------------------------------------------------------
  // Directional edge handoff
  // -------------------------------------------------------------------

  // Pinches the current page to a deep zoom and anchors its content
  // against the viewport's left edge.
  Future<void> zoomAndAnchorLeft(WidgetTester tester) async {
    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final a = await tester.startGesture(
      center - const Offset(5, 0),
      pointer: 1,
    );
    final b = await tester.startGesture(
      center + const Offset(5, 0),
      pointer: 2,
    );
    await tester.pump();
    await a.moveBy(const Offset(-150, 0));
    await b.moveBy(const Offset(150, 0));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pumpAndSettle();

    // Pan rightward until the content's left edge clamps to the
    // viewport's left. The pinch lands at the 8.0 maxScale (content
    // 3200 px wide, initially centered → left edge ~1400 px out), so
    // pan well past that; the rubber band eats the excess.
    final anchor = await tester.startGesture(center);
    for (var i = 0; i < 40; i++) {
      await anchor.moveBy(const Offset(80, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await anchor.up();
    await tester.pumpAndSettle();
  }

  testWidgets('Viewfinder: zoomed at the LEFT edge, dragging LEFT pans the '
      'image instead of swiping to the next page (directional handoff)', (
    tester,
  ) async {
    final controller = ViewfinderController(initialIndex: 1);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 3,
              controller: controller,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(controller.currentIndex, 1);

    await zoomAndAnchorLeft(tester);
    expect(controller.currentIndex, 1);

    // Drag LEFT at the left edge: hidden content lies to the right, so
    // the pan must stay inside the page. Before the directional check,
    // "at either edge" handed the gesture to the pager and this swipe
    // advanced to page 2.
    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final p = await tester.startGesture(center);
    await p.moveBy(const Offset(-80, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await p.up();
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);

    // Keep dragging left until the content's RIGHT edge is exhausted…
    final p2 = await tester.startGesture(center);
    for (var i = 0; i < 30; i++) {
      await p2.moveBy(const Offset(-200, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await p2.up();
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);

    // …now a leftward drag is at its own directional edge → hand off
    // to the pager, which advances to the next page. Drag past half
    // the 400-px page so the release settles on the neighbor (test
    // gestures carry no timestamps, so there is no fling velocity).
    final p3 = await tester.startGesture(center);
    for (var i = 0; i < 8; i++) {
      await p3.moveBy(const Offset(-40, 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await p3.up();
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 2);
  });

  testWidgets('Viewfinder: zoomed at the left edge, dragging RIGHT hands '
      'off to the previous page', (tester) async {
    final controller = ViewfinderController(initialIndex: 1);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 3,
              controller: controller,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    await zoomAndAnchorLeft(tester);
    expect(controller.currentIndex, 1);

    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final p = await tester.startGesture(center);
    for (var i = 0; i < 8; i++) {
      await p.moveBy(const Offset(40, 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await p.up();
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 0);
  });

  testWidgets('Viewfinder: reverse=true flips the handoff target page', (
    tester,
  ) async {
    final controller = ViewfinderController(initialIndex: 1);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 3,
              reverse: true,
              controller: controller,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    await zoomAndAnchorLeft(tester);
    expect(controller.currentIndex, 1);

    // In a reversed gallery page 2 sits visually to the LEFT of page 1,
    // so a rightward drag at the left edge navigates to index 2 — the
    // non-reversed mapping would (incorrectly) try index 0.
    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final p = await tester.startGesture(center);
    for (var i = 0; i < 8; i++) {
      await p.moveBy(const Offset(40, 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await p.up();
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 2);
  });

  testWidgets('Viewfinder: a 2→1 finger transition still engages the '
      'directional gate for the remaining finger', (tester) async {
    final controller = ViewfinderController(initialIndex: 1);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 3,
              controller: controller,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    await zoomAndAnchorLeft(tester);
    expect(controller.currentIndex, 1);

    // Finger A down, finger B taps down+up without moving (no arena
    // acceptance), then A drags left at the left edge. The stale
    // tracking of B used to skip the gate entirely, letting the pager
    // steal the drag and advance the page.
    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final fingerA = await tester.startGesture(center, pointer: 7);
    final fingerB = await tester.startGesture(
      center + const Offset(40, 0),
      pointer: 8,
    );
    await tester.pump();
    await fingerB.up();
    await tester.pump();
    await fingerA.moveBy(const Offset(-80, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await fingerA.up();
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);
  });

  testWidgets('Viewfinder: vertical drag on a zoomed page pans the image, '
      'not the drag-to-dismiss wrapper', (tester) async {
    var dismissed = 0;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 1,
              dismiss: ViewfinderDismiss(
                onDismiss: () => dismissed++,
                threshold: 0.1,
              ),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Zoom in deeply, then anchor against the left edge so the pager
    // axis reports "at an edge" (the dismiss wrapper used to stay
    // enabled in exactly this state).
    await zoomAndAnchorLeft(tester);

    // Drag in realistic small steps: the first 30-px move crosses the
    // dismiss wrapper's hit-slop (18 px) before the scale recognizer's
    // own pan-slop (36 px), so without the zoomed claim the wrapper
    // would win this arena.
    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final p = await tester.startGesture(center);
    for (var i = 0; i < 4; i++) {
      await p.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await p.up();
    await tester.pumpAndSettle();
    expect(dismissed, 0);

    // After resetting the zoom the same drag dismisses again.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final p2 = await tester.startGesture(center);
    for (var i = 0; i < 4; i++) {
      await p2.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await p2.up();
    await tester.pumpAndSettle();
    expect(dismissed, 1);
  });

  // -------------------------------------------------------------------
  // canSwipeToward
  // -------------------------------------------------------------------

  testWidgets('ViewfinderImageController.canSwipeToward distinguishes the '
      'two edges of an axis', (tester) async {
    final controller = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(image: memoryImage(), controller: controller),
        ),
      ),
    );
    await settleImages(tester);

    // Scale 3 with origin pinned at (0,0): content spans 0..3w, so the
    // left edge is flush (no room to the left) while plenty of content
    // hides past the right edge.
    controller.jumpToTransform(Matrix4.identity()..scaleByDouble(3, 3, 1, 1));
    await tester.pump();

    expect(controller.canSwipeToward(AxisDirection.right), isTrue);
    expect(controller.canSwipeToward(AxisDirection.left), isFalse);
    expect(controller.canSwipeToward(AxisDirection.down), isTrue);
    expect(controller.canSwipeToward(AxisDirection.up), isFalse);
    // The axis-level query ORs the two directions.
    expect(controller.canSwipe(Axis.horizontal), isTrue);
    expect(controller.canSwipe(Axis.vertical), isTrue);
  });

  // -------------------------------------------------------------------
  // Relative scale semantics
  // -------------------------------------------------------------------

  testWidgets('ViewfinderImage: doubleTapScales are relative to the '
      'initial baseline', (tester) async {
    final controller = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            controller: controller,
            initialScale: const ViewfinderInitialScale.contain(2.0),
            doubleTapScales: const [1.0, 2.5],
            maxScale: 10,
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(controller.scale, closeTo(1.0, 0.001));

    final center = tester.getCenter(find.byType(ZoomableViewport));
    await tester.tapAt(center);
    await tester.pump(kDoubleTapMinTime);
    await tester.tapAt(center);
    await tester.pumpAndSettle();

    // Relative 2.5 → absolute 5.0 on a 2.0 baseline.
    expect(controller.scale, closeTo(2.5, 0.01));
    expect(controller.currentTransform.storage[0], closeTo(5.0, 0.01));
  });

  testWidgets('ViewfinderImage: pinch shrink clamps at minScale relative '
      'to a sub-1.0 initial baseline', (tester) async {
    final controller = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            controller: controller,
            initialScale: const ViewfinderInitialScale.contain(0.8),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(controller.currentTransform.storage[0], closeTo(0.8, 0.001));

    // Aggressive pinch-shrink: the absolute floor is minScale(1.0) ×
    // baseline(0.8) = 0.8 — the initial state itself, which the old
    // absolute clamp (floor 1.0) made unreachable after any gesture.
    final viewer = find.byType(ZoomableViewport);
    final center = tester.getCenter(viewer);
    final a = await tester.startGesture(
      center - const Offset(150, 0),
      pointer: 1,
    );
    final b = await tester.startGesture(
      center + const Offset(150, 0),
      pointer: 2,
    );
    await tester.pump();
    await a.moveBy(const Offset(140, 0));
    await b.moveBy(const Offset(-140, 0));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pumpAndSettle();

    expect(controller.currentTransform.storage[0], closeTo(0.8, 0.01));
    expect(controller.scale, closeTo(1.0, 0.01));
  });

  test('ViewfinderImage: minScale above 1.0 is rejected at construction', () {
    expect(
      () => ViewfinderImage(image: memoryImage(), minScale: 2.0),
      throwsAssertionError,
    );
  });

  test('Viewfinder: maxScale below 1.0 is rejected at construction', () {
    expect(
      () => Viewfinder(
        itemCount: 1,
        maxScale: 0.5,
        itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
      ),
      throwsAssertionError,
    );
  });

  // -------------------------------------------------------------------
  // Controller index synchronization
  // -------------------------------------------------------------------

  testWidgets('ViewfinderController.currentIndex reflects the clamped '
      'index after an out-of-range initialIndex', (tester) async {
    final controller = ViewfinderController(initialIndex: 99);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            controller: controller,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(controller.currentIndex, 2);
  });

  testWidgets('Viewfinder: a swapped-in controller adopts the gallery\'s '
      'current page', (tester) async {
    final a = ViewfinderController();
    final b = ViewfinderController();
    final active = ValueNotifier(a);
    addTearDown(active.dispose);
    await tester.pumpWidget(
      TestApp(
        home: ValueListenableBuilder<ViewfinderController>(
          valueListenable: active,
          builder: (_, controller, _) => TestScaffold(
            body: Viewfinder(
              itemCount: 3,
              controller: controller,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    a.jumpTo(2);
    await tester.pumpAndSettle();
    expect(a.currentIndex, 2);

    active.value = b;
    await tester.pumpAndSettle();
    expect(b.currentIndex, 2);
  });

  // -------------------------------------------------------------------
  // pageSpacing on a vertical pager
  // -------------------------------------------------------------------

  testWidgets('Viewfinder: pageSpacing pads along the pager axis for a '
      'vertical pager', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 2,
            pagerAxis: Axis.vertical,
            pageSpacing: 10,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final padding = tester.widgetList<Padding>(
      find.ancestor(
        of: find.byWidgetPredicate((w) => w is ViewfinderImage),
        matching: find.byType(Padding),
      ),
    );
    expect(
      padding.any((p) => p.padding == const EdgeInsets.symmetric(vertical: 5)),
      isTrue,
    );
  });

  // -------------------------------------------------------------------
  // Thumbnail strip initial scroll
  // -------------------------------------------------------------------

  testWidgets('ViewfinderThumbnails: opening at a non-zero index scrolls '
      'the selected tile into view on first render', (tester) async {
    final controller = ViewfinderController(initialIndex: 29);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 30,
              controller: controller,
              thumbnails: ViewfinderThumbnails.custom(
                size: 40,
                itemBuilder: (_, i, _) => Text('t$i'),
              ),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // The last tile is only buildable when the strip scrolled to it;
    // tile 0 must have been scrolled (and disposed) out of view.
    expect(find.text('t29'), findsOneWidget);
    expect(find.text('t0'), findsNothing);
  });

  // -------------------------------------------------------------------
  // Dismiss threshold denominator
  // -------------------------------------------------------------------

  testWidgets('ViewfinderDismiss: threshold and onProgress divide by the '
      'viewport height, not the shrunken onlyImage box', (tester) async {
    var dismissed = 0;
    final progress = <double>[];
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 2,
            thumbnails: const ViewfinderThumbnails(size: 100),
            dismiss: ViewfinderDismiss(
              onDismiss: () => dismissed++,
              slideType: ViewfinderDismissSlideType.onlyImage,
              onProgress: progress.add,
            ),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Viewport height 600; pager box is shrunk by the 116-px thumbnail
    // bar. A 134-px offset is 0.223 of the viewport (below the 0.25
    // threshold) but 0.277 of the shrunken box (above it) — the old
    // denominator dismissed here. First cross the 18-px touch slop
    // (consumed by DragStartBehavior.start), then move the precise
    // offset.
    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final g = await tester.startGesture(center);
    await g.moveBy(const Offset(0, 19));
    await tester.pump(const Duration(milliseconds: 16));
    await g.moveBy(const Offset(0, 134));
    await tester.pump(const Duration(milliseconds: 16));
    await g.up();
    await tester.pumpAndSettle();

    expect(dismissed, 0);
    expect(progress, isNotEmpty);
    expect(progress.reduce((a, b) => a > b ? a : b), closeTo(0.223, 0.03));
  });

  // -------------------------------------------------------------------
  // Keyboard: spatial arrows
  // -------------------------------------------------------------------

  testWidgets('Viewfinder: under RTL, arrow keys follow the visual page '
      'order', (tester) async {
    final controller = ViewfinderController(initialIndex: 1);
    await tester.pumpWidget(
      TestApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: TestScaffold(
            body: Viewfinder(
              itemCount: 3,
              controller: controller,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // RTL lays page 2 visually to the left of page 1.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 2);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);
  });

  testWidgets('Viewfinder: vertical pager binds Up/Down arrows', (
    tester,
  ) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            pagerAxis: Axis.vertical,
            controller: controller,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 0);
  });

  testWidgets('contentFits / canSwipe report the overflowing bbox of a '
      'rotation at the initial scale', (tester) async {
    // Regression: the swipe signals used to short-circuit on
    // scaleState == initial, which is rotation-blind — a photo rotated
    // at its initial scale overflowed the viewport yet reported every
    // direction free, so the pager stole the pans to its hidden parts.
    final imageController = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              height: 400,
              // The 1×1 photo still fits this 200×400 box when rotated;
              // the canvas does not.
              child: ViewfinderImage(
                image: memoryImage(),
                controller: imageController,
                panBoundary: ViewfinderPanBoundary.viewport,
              ),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(imageController.contentFits, isTrue);

    imageController.jumpToRotation(math.pi / 2);
    await tester.pumpAndSettle();

    // Still at the initial scale, but the rotated bbox (400×200 in a
    // 200×400 box) overflows horizontally.
    expect(imageController.scaleState, ViewfinderScaleState.initial);
    expect(imageController.contentFits, isFalse);
    expect(imageController.canSwipe(Axis.horizontal), isFalse);
  });

  testWidgets('Viewfinder: a contain(1.5) page owns pager-axis pans at its '
      'initial state, then hands off at the edge', (tester) async {
    // Regression: the pan gate used to key on scaleState == zoomed, so
    // a page whose content overflows at its baseline (initial-scale
    // factor above 1) released every pan to the pager — the
    // overflowing content was unreachable.
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 2,
              controller: controller,
              defaultInitialScale: const ViewfinderInitialScale.contain(1.5),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // The drag pans the overflowing content instead of turning the page.
    await tester.drag(find.byType(Viewfinder), const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 0);
    final transform = tester
        .widget<ZoomableViewport>(find.byType(ZoomableViewport).first)
        .transformationController
        .value;
    expect(transform.storage[12], lessThan(-150.0));

    // At the edge the next drag hands off to the pager as usual.
    await tester.drag(find.byType(Viewfinder), const Offset(-250, 0));
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);
  });

  testWidgets('ViewfinderController.jumpTo before the first layout applies '
      'right after it', (tester) async {
    // Regression: _goTo used to silently drop a navigation issued
    // while the PageView had no clients (attached, pre-first-layout).
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 4,
            controller: controller,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
      phase: EnginePhase.build,
    );
    controller.jumpTo(2);
    await settleImages(tester);
    expect(controller.currentIndex, 2);
  });

  testWidgets('a pinch after a singular jumpToTransform keeps the matrix '
      'finite', (tester) async {
    // Regression: the gesture scale clamp divided by the start
    // matrix's scale, so a zero-scale start poisoned the transform
    // with NaN that no later clamp could recover from.
    final imageController = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: ViewfinderImage(
              image: memoryImage(),
              controller: imageController,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    imageController.jumpToTransform(Matrix4.zero());
    await tester.pumpAndSettle();

    final center = tester.getCenter(
      find.byWidgetPredicate((w) => w is ViewfinderImage),
    );
    final p1 = await tester.startGesture(
      center - const Offset(40, 0),
      pointer: 1,
    );
    final p2 = await tester.startGesture(
      center + const Offset(40, 0),
      pointer: 2,
    );
    await tester.pump();
    await p1.moveTo(center - const Offset(100, 0));
    await p2.moveTo(center + const Offset(100, 0));
    await tester.pump();
    await p1.up();
    await p2.up();
    await tester.pumpAndSettle();

    final m = imageController.currentTransform;
    expect(m.storage.every((v) => v.isFinite), isTrue);
  });

  testWidgets('ViewfinderDismiss: a new drag during the spring-back takes '
      'over instead of being decayed to zero', (tester) async {
    // Regression: the spring-back animation kept running under a new
    // drag, decaying the live offset each tick and zeroing it at
    // completion while the finger was still down.
    final progress = <double>[];
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            dismiss: ViewfinderDismiss(
              onDismiss: () {},
              onProgress: progress.add,
            ),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(Viewfinder));
    // First moves stay at 20 px (over the drag slop of 18, under the
    // scale recognizer's pan slop of 36) so the dismiss drag wins the
    // arena the way real incremental finger input does.
    // Drag below the threshold and release → spring-back starts.
    final g1 = await tester.startGesture(center);
    await g1.moveBy(const Offset(0, 20));
    await g1.moveBy(const Offset(0, 50));
    await g1.moveBy(const Offset(0, 50));
    await tester.pump();
    await g1.up();
    // Mid spring-back (180 ms), grab again and keep dragging.
    await tester.pump(const Duration(milliseconds: 90));
    final g2 = await tester.startGesture(center);
    await g2.moveBy(const Offset(0, 20));
    await g2.moveBy(const Offset(0, 60));
    await tester.pump();
    // Hold past the original spring window: the offset must survive.
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(progress.last, greaterThan(0.05));

    await g2.up();
    await tester.pumpAndSettle();
  });
}
