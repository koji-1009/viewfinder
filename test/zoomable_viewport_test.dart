import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewfinder/src/internal/zoomable_viewport.dart';
import 'package:viewfinder/src/pan_gate.dart';

import 'app_support.dart';

double _xyScaleOf(Matrix4 m) {
  final s = m.storage;
  return math.sqrt(s[0] * s[0] + s[1] * s[1] + s[2] * s[2]);
}

void main() {
  group('ZoomableViewport pinch-to-zoom via scale gestures', () {
    testWidgets('two-finger pinch scales around focal point', (tester) async {
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final viewport = find.byType(ZoomableViewport);
      final center = tester.getCenter(viewport);

      // Two-finger pinch outward.
      final pointer1Start = center - const Offset(40, 0);
      final pointer2Start = center + const Offset(40, 0);
      final p1 = await tester.startGesture(pointer1Start, pointer: 1);
      final p2 = await tester.startGesture(pointer2Start, pointer: 2);
      await tester.pump();

      await p1.moveTo(center - const Offset(120, 0));
      await p2.moveTo(center + const Offset(120, 0));
      await tester.pump();

      await p1.up();
      await p2.up();
      await tester.pumpAndSettle();

      expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.5));
      // Anchored on the focal point (here the viewport centre): the
      // content under the focal must not drift as it scales.
      final mapped = MatrixUtils.transformPoint(controller.value, center);
      expect(mapped.dx, closeTo(center.dx, 1.0));
      expect(mapped.dy, closeTo(center.dy, 1.0));
    });

    testWidgets('release with velocity starts a fling that moves '
        'translation beyond the last drag point', (tester) async {
      final controller = TransformationController(
        Matrix4.identity()..scaleByDouble(3, 3, 1, 1),
      );
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              child: SizedBox.expand(
                child: Container(color: const Color(0xFFF44336)),
              ),
            ),
          ),
        ),
      );

      // fling() produces a proper velocity via VelocityTracker.
      // 1500 px/s well exceeds kMinFlingVelocity (50) so fling kicks in.
      await tester.fling(
        find.byType(ZoomableViewport),
        const Offset(-300, 0),
        1500,
      );
      // First pump registers the animation ticker (elapsed = 0).
      await tester.pump();
      final txAtFirstTick = controller.value.storage[12];
      // Second pump advances the simulation by 50ms.
      await tester.pump(const Duration(milliseconds: 50));
      final txMidFling = controller.value.storage[12];
      expect(
        txMidFling,
        lessThan(txAtFirstTick),
        reason: 'fling should continue the leftward motion after release',
      );
      await tester.pumpAndSettle();
    });

    testWidgets('FlingRunner matrixAt grows scale over time when seeded with '
        'scaleVelocity (unit test on the fling math)', (tester) async {
      // Direct test on the internal runner. The widget test framework
      // does not feed Flutter's pinch VelocityTracker enough samples
      // for ScaleEndDetails.scaleVelocity to be non-zero, so the
      // end-to-end "real pinch" path can't exercise scale fling. This
      // test instead verifies the math: given a non-zero scale
      // velocity at release, FrictionSimulation drives the matrix's
      // scale upward over time, anchored to the focal point.
      final start = Matrix4.identity()..scaleByDouble(2, 2, 1, 1);
      final runner = FlingRunner(
        startMatrix: start,
        position: Offset.zero,
        velocity: Offset.zero,
        drag: kViewfinderDefaultFlingDrag,
        startScale: 2.0,
        scaleVelocity: 50.0,
        focal: const Offset(200, 200),
        minScale: 1.0,
        maxScale: 8.0,
      );

      final m0 = runner.matrixAt(0);
      final m100 = runner.matrixAt(0.1);
      final m500 = runner.matrixAt(0.5);

      expect(_xyScaleOf(m0), closeTo(2.0, 0.001));
      expect(_xyScaleOf(m100), greaterThan(_xyScaleOf(m0)));
      expect(_xyScaleOf(m500), greaterThan(_xyScaleOf(m100)));
    });

    testWidgets('FlingRunner clamps the simulated scale to maxScale', (
      tester,
    ) async {
      final start = Matrix4.identity()..scaleByDouble(2.8, 2.8, 1, 1);
      final runner = FlingRunner(
        startMatrix: start,
        position: Offset.zero,
        velocity: Offset.zero,
        drag: kViewfinderDefaultFlingDrag,
        startScale: 2.8,
        scaleVelocity: 100.0,
        focal: const Offset(200, 200),
        minScale: 1.0,
        maxScale: 3.0,
      );
      final m1000 = runner.matrixAt(1.0);
      expect(_xyScaleOf(m1000), lessThanOrEqualTo(3.0 + 0.01));
    });

    testWidgets(
      'FlingRunner with zero scaleVelocity preserves the start scale',
      (tester) async {
        final start = Matrix4.identity()..scaleByDouble(3, 3, 1, 1);
        final runner = FlingRunner(
          startMatrix: start,
          position: Offset.zero,
          velocity: Offset.zero,
          drag: kViewfinderDefaultFlingDrag,
          startScale: 3.0,
          scaleVelocity: 0.0,
          focal: const Offset(200, 200),
          minScale: 1.0,
          maxScale: 8.0,
        );
        final m500 = runner.matrixAt(0.5);
        expect(_xyScaleOf(m500), closeTo(3.0, 0.001));
      },
    );

    testWidgets('pinch past maxScale clamps the matrix scale', (tester) async {
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              minScale: 1,
              maxScale: 3,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      // Two fingers starting close together, spreading outward > 5x.
      final a = await tester.startGesture(
        center - const Offset(10, 0),
        pointer: 1,
      );
      final b = await tester.startGesture(
        center + const Offset(10, 0),
        pointer: 2,
      );
      await tester.pump();
      await a.moveBy(const Offset(-300, 0));
      await b.moveBy(const Offset(300, 0));
      await tester.pump();
      await a.up();
      await b.up();
      await tester.pumpAndSettle();

      // Scale was clamped to maxScale (= 3), not left at ~30.
      expect(controller.value.getMaxScaleOnAxis(), closeTo(3.0, 0.01));
    });

    testWidgets('pinch shrink past minScale clamps the matrix scale', (
      tester,
    ) async {
      // Regression: the prior implementation clamped on
      // Matrix4.getMaxScaleOnAxis() which is dominated by the Z column
      // (always 1.0 in our 2D matrices) and so silently failed to
      // enforce the lower scale bound — pinch-shrink could drive
      // the X/Y scale below 1.
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      // Two fingers starting wide, pinching together — would shrink
      // X/Y to ~0.13 without the clamp.
      final a = await tester.startGesture(
        center - const Offset(150, 0),
        pointer: 1,
      );
      final b = await tester.startGesture(
        center + const Offset(150, 0),
        pointer: 2,
      );
      await tester.pump();
      await a.moveBy(const Offset(130, 0));
      await b.moveBy(const Offset(-130, 0));
      await tester.pump();
      await a.up();
      await b.up();
      await tester.pumpAndSettle();

      // Read the actual X-column length so the assertion catches a
      // regression where Z=1 hides the X/Y shrink.
      final m = controller.value;
      final xColLen = math.sqrt(
        m.storage[0] * m.storage[0] +
            m.storage[1] * m.storage[1] +
            m.storage[2] * m.storage[2],
      );
      expect(xColLen, closeTo(1.0, 0.01));
    });

    testWidgets('new gesture mid-fling stops the fling cleanly', (
      tester,
    ) async {
      final controller = TransformationController(
        Matrix4.identity()..scaleByDouble(3, 3, 1, 1),
      );
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );
      await tester.fling(
        find.byType(ZoomableViewport),
        const Offset(-300, 0),
        1500,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      // Interrupt with a new gesture mid-fling.
      final p = await tester.startGesture(
        tester.getCenter(find.byType(ZoomableViewport)),
      );
      await p.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('rotation is ignored when rotateEnabled is false', (
      tester,
    ) async {
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              child: Container(color: const Color(0xFF4CAF50)),
            ),
          ),
        ),
      );

      // Simulate two pointers rotating. Because rotateEnabled is
      // false, the ScaleGestureRecognizer's rotation component is
      // discarded.
      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p1 = await tester.startGesture(
        center + const Offset(0, -40),
        pointer: 1,
      );
      final p2 = await tester.startGesture(
        center + const Offset(0, 40),
        pointer: 2,
      );
      await tester.pump();
      await p1.moveBy(const Offset(40, 0));
      await p2.moveBy(const Offset(-40, 0));
      await tester.pump();
      await p1.up();
      await p2.up();
      await tester.pumpAndSettle();

      // Row 0 column 1 of rotation-free matrix should be 0.
      expect(controller.value.storage[1].abs(), lessThan(0.01));
    });

    testWidgets('rotation is applied when rotateEnabled is true', (
      tester,
    ) async {
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              rotateEnabled: true,
              child: Container(color: const Color(0xFF4CAF50)),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p1 = await tester.startGesture(
        center + const Offset(0, -40),
        pointer: 1,
      );
      final p2 = await tester.startGesture(
        center + const Offset(0, 40),
        pointer: 2,
      );
      await tester.pump();
      await p1.moveBy(const Offset(40, 0));
      await p2.moveBy(const Offset(-40, 0));
      await tester.pump();
      await p1.up();
      await p2.up();
      await tester.pumpAndSettle();

      // With rotation applied the off-diagonal should be non-zero.
      expect(controller.value.storage[1].abs(), greaterThan(0.05));
    });
  });

  group('ZoomableViewport mouse wheel', () {
    testWidgets('scroll wheel zooms around pointer', (tester) async {
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      final testPointer = TestPointer(1, PointerDeviceKind.mouse);
      testPointer.hover(center);
      await tester.sendEventToBinding(
        testPointer.scroll(const Offset(0, -100)),
      );
      await tester.pumpAndSettle();
      expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.1));
    });

    testWidgets('wheel event is ignored when scaleEnabled is false', (
      tester,
    ) async {
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              scaleEnabled: false,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );
      final center = tester.getCenter(find.byType(ZoomableViewport));
      final testPointer = TestPointer(1, PointerDeviceKind.mouse);
      testPointer.hover(center);
      await tester.sendEventToBinding(
        testPointer.scroll(const Offset(0, -100)),
      );
      await tester.pumpAndSettle();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(1.0, 0.001));
    });

    testWidgets('enableMouseWheelZoom=false leaves wheel alone', (
      tester,
    ) async {
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              enableMouseWheelZoom: false,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      final testPointer = TestPointer(1, PointerDeviceKind.mouse);
      testPointer.hover(center);
      await tester.sendEventToBinding(
        testPointer.scroll(const Offset(0, -100)),
      );
      await tester.pumpAndSettle();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(1.0, 0.001));
    });

    testWidgets('browser pinch (PointerScaleEvent) zooms even with '
        'enableMouseWheelZoom=false', (tester) async {
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              enableMouseWheelZoom: false,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      final testPointer = TestPointer(1, PointerDeviceKind.mouse);
      testPointer.hover(center);
      await tester.sendEventToBinding(testPointer.scale(2.0));
      await tester.pumpAndSettle();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(2.0, 0.01));
    });

    testWidgets('trackpad two-finger scroll zooms only while '
        'enableMouseWheelZoom is on', (tester) async {
      Future<double> scaleAfterTrackpadScroll({required bool wheel}) async {
        final controller = TransformationController();
        await tester.pumpWidget(
          TestApp(
            home: TestScaffold(
              body: ZoomableViewport(
                transformationController: controller,
                enableMouseWheelZoom: wheel,
                child: Container(color: const Color(0xFF2196F3)),
              ),
            ),
          ),
        );
        final center = tester.getCenter(find.byType(ZoomableViewport));
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.trackpad,
        );
        await gesture.panZoomStart(center);
        await tester.pump();
        await gesture.panZoomUpdate(center, pan: const Offset(0, -120));
        await tester.pump();
        await gesture.panZoomEnd();
        await tester.pumpAndSettle();
        return _xyScaleOf(controller.value);
      }

      expect(await scaleAfterTrackpadScroll(wheel: true), greaterThan(1.1));
      expect(await scaleAfterTrackpadScroll(wheel: false), closeTo(1.0, 0.001));
    });
  });

  group('ZoomableViewport double-tap-drag', () {
    testWidgets('double-tap then upward drag zooms in (iOS Photos '
        'convention)', (tester) async {
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              minScale: 0.5,
              maxScale: 10,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      // First tap.
      final first = await tester.startGesture(center);
      await first.up();
      await tester.pump(const Duration(milliseconds: 60));
      // Second tap then drag UP — Apple Photos convention: up = zoom in.
      final second = await tester.startGesture(center);
      await second.moveBy(const Offset(0, -80));
      await tester.pump(const Duration(milliseconds: 16));
      await second.up();
      await tester.pumpAndSettle();

      expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.1));
    });

    testWidgets('second pointer arriving mid-drag yields to scale '
        'recognizer (pinch priority)', (tester) async {
      // After a double-tap puts DTD into dragging, if the user lands a
      // second finger to pinch, DTD should yield so ScaleGestureRecognizer
      // can claim both pointers and produce a proper pinch — not be
      // stuck in single-finger drag.
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              minScale: 0.5,
              maxScale: 10,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      // Two taps → mid-drag.
      final t1 = await tester.startGesture(center);
      await t1.up();
      await tester.pump(const Duration(milliseconds: 60));
      final dragFinger = await tester.startGesture(center, pointer: 10);
      await dragFinger.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 16));
      final scaleAfterDrag = controller.value.getMaxScaleOnAxis();
      expect(scaleAfterDrag, greaterThan(1.0));

      // Second finger lands — DTD must yield.
      final secondFinger = await tester.startGesture(
        center + const Offset(60, 0),
        pointer: 11,
      );
      // Pinch outward.
      await dragFinger.moveBy(const Offset(-40, 0));
      await secondFinger.moveBy(const Offset(40, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await dragFinger.up();
      await secondFinger.up();
      await tester.pumpAndSettle();

      // DTD yielded and the scale recognizer claimed both pointers,
      // carrying the pinch through to a real zoom — not collapsing back to
      // the identity transform (which getMaxScaleOnAxis would mask as 1.0).
      expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.0));
    });

    testWidgets('second tap released without drag still allows plain '
        'double-tap to reach an outer GestureDetector', (tester) async {
      // The critical case: the recognizer must yield arena cleanly so
      // GestureDetector.onDoubleTap wrapping the viewport still fires
      // when the user taps twice without moving.
      final controller = TransformationController();
      var doubleTaps = 0;
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: () => doubleTaps++,
              child: ZoomableViewport(
                transformationController: controller,
                child: Container(color: const Color(0xFF2196F3)),
              ),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      final first = await tester.startGesture(center);
      await first.up();
      await tester.pump(const Duration(milliseconds: 60));
      final second = await tester.startGesture(center);
      await second.up();
      await tester.pumpAndSettle();
      expect(doubleTaps, 1);
    });
  });

  group('ZoomableViewport arena-aware edge yield', () {
    testWidgets('release verdict on a downward drag yields it', (tester) async {
      final controller = TransformationController(
        Matrix4.identity()..scaleByDouble(2, 2, 1, 1),
      );
      final saw = <AxisDirection>[];
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              panGate: (direction) {
                saw.add(direction);
                return ViewfinderPanVerdict.release;
              },
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );
      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p = await tester.startGesture(center);
      await p.moveBy(const Offset(0, 50));
      await p.up();
      await tester.pumpAndSettle();
      expect(saw, contains(AxisDirection.down));
      expect(controller.value.storage[13], 0.0);
    });

    testWidgets('compete verdict pans the image (baseline)', (tester) async {
      final controller = TransformationController(
        Matrix4.identity()..scaleByDouble(2, 2, 1, 1),
      );
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              panGate: (_) => ViewfinderPanVerdict.compete,
              doubleTapDragZoom: false, // isolate from DTD arena effects
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p = await tester.startGesture(center);
      // Drag over several frames so the scale recognizer exceeds its
      // kPanSlop acceptance threshold cleanly.
      for (var i = 0; i < 4; i++) {
        await p.moveBy(const Offset(-30, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await p.up();
      await tester.pumpAndSettle();

      // When pan is allowed, translation shifts.
      expect(controller.value.storage[12], lessThan(0));
    });

    testWidgets('an upward drag consults the gate with AxisDirection.up', (
      tester,
    ) async {
      final controller = TransformationController(
        Matrix4.identity()..scaleByDouble(2, 2, 1, 1),
      );
      final saw = <AxisDirection>[];
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              panGate: (direction) {
                saw.add(direction);
                return ViewfinderPanVerdict.compete;
              },
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p = await tester.startGesture(center);
      await p.moveBy(const Offset(0, -60));
      await p.up();
      await tester.pumpAndSettle();

      expect(saw, contains(AxisDirection.up));
    });

    testWidgets('release verdict on a leftward drag yields the gesture — '
        'image does not pan, leaving the pointer for an ancestor', (
      tester,
    ) async {
      final controller = TransformationController(
        Matrix4.identity()..scaleByDouble(2, 2, 1, 1),
      );
      final saw = <AxisDirection>[];
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              panGate: (direction) {
                saw.add(direction);
                return ViewfinderPanVerdict.release;
              },
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p = await tester.startGesture(center);
      await p.moveBy(const Offset(-60, 0));
      await p.up();
      await tester.pumpAndSettle();

      // The gate was consulted with the finger-motion direction.
      expect(saw, contains(AxisDirection.left));
      // Image did NOT pan — the gesture was yielded.
      expect(controller.value.storage[12], 0.0);
    });

    testWidgets('DTD: a tap beyond the double-tap window does not trigger '
        'double-tap-drag zoom', (tester) async {
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );
      final center = tester.getCenter(find.byType(ZoomableViewport));

      // First tap at timeStamp 0.
      final t1 = await tester.createGesture();
      await t1.down(center);
      await t1.up(timeStamp: const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 500));

      // Second tap 500ms later — past the double-tap window. DTD should
      // treat this as a fresh tap1, not a second tap. Subsequent drift
      // then rejects DTD (drift > touchSlop in tap1), so the scale
      // recognizer claims the pan.
      final t2 = await tester.createGesture();
      await t2.down(center, timeStamp: const Duration(milliseconds: 510));
      await t2.moveBy(
        const Offset(0, -40),
        timeStamp: const Duration(milliseconds: 525),
      );
      await t2.up(timeStamp: const Duration(milliseconds: 540));
      await tester.pumpAndSettle();

      // No double-tap-drag zoom happened.
      expect(controller.value.getMaxScaleOnAxis(), closeTo(1.0, 0.01));
    });

    testWidgets('DTD: tap1 drift beyond touchSlop rejects so scale '
        'recognizer can claim the pan', (tester) async {
      final controller = TransformationController(
        Matrix4.identity()..scaleByDouble(2, 2, 1, 1),
      );
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );
      // Single-finger drag without double tap — DTD is in tap1Down, should
      // reject on drift so scale recognizer handles the pan.
      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p = await tester.startGesture(center);
      for (var i = 1; i <= 4; i++) {
        await p.moveBy(const Offset(-25, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await p.up();
      await tester.pumpAndSettle();
      expect(
        controller.value.storage[12],
        lessThan(0),
        reason: 'scale recognizer should have handled the pan',
      );
    });

    testWidgets('DTD: additional move events after drag starts call '
        'onDragUpdate repeatedly', (tester) async {
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              minScale: 0.5,
              maxScale: 10,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );
      final center = tester.getCenter(find.byType(ZoomableViewport));
      final t1 = await tester.startGesture(center);
      await t1.up();
      await tester.pump(const Duration(milliseconds: 50));
      final p = await tester.startGesture(center);
      await p.moveBy(const Offset(0, -30));
      final scaleAfterFirst = controller.value.getMaxScaleOnAxis();
      await p.moveBy(const Offset(0, -30));
      await tester.pump();
      final scaleAfterSecond = controller.value.getMaxScaleOnAxis();
      await p.up();
      await tester.pumpAndSettle();
      expect(scaleAfterSecond, greaterThan(scaleAfterFirst));
    });

    testWidgets('DTD: PointerCancel during continuous-zoom drag resets', (
      tester,
    ) async {
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              minScale: 0.5,
              maxScale: 10,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );
      final center = tester.getCenter(find.byType(ZoomableViewport));
      final t1 = await tester.startGesture(center);
      await t1.up();
      await tester.pump(const Duration(milliseconds: 60));
      final p = await tester.startGesture(center);
      await p.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 16));
      await p.cancel();
      await tester.pumpAndSettle();
      // No crash; controller state sensible.
      expect(tester.takeException(), isNull);
    });

    testWidgets('PointerCancel during pinch resets recognizer state', (
      tester,
    ) async {
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p = await tester.startGesture(center);
      await p.moveBy(const Offset(10, 10));
      await p.cancel();
      await tester.pumpAndSettle();
      // No crash; identity transform preserved.
      expect(controller.value.getMaxScaleOnAxis(), closeTo(1.0, 0.001));
    });
  });

  group('ZoomableViewport boundary clamp', () {
    testWidgets('aggressive pan upward clamps to bottom edge and '
        'fires onEdgeHit(Axis.vertical, +1)', (tester) async {
      final controller = TransformationController(
        Matrix4.identity()..scaleByDouble(2, 2, 1, 1),
      );
      final edgeHits = <(Axis, int)>[];
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: ZoomableViewport(
                transformationController: controller,
                onEdgeHit: (axis, sign) => edgeHits.add((axis, sign)),
                child: Container(color: const Color(0xFF2196F3)),
              ),
            ),
          ),
        ),
      );
      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p = await tester.startGesture(center);
      for (var i = 0; i < 10; i++) {
        await p.moveBy(const Offset(0, -100));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await p.up();
      await tester.pumpAndSettle();
      expect(edgeHits.any((e) => e == (Axis.vertical, 1)), isTrue);
    });

    testWidgets('aggressive pan left clamps and fires onEdgeHit'
        '(Axis.horizontal, +1)', (tester) async {
      final controller = TransformationController(
        Matrix4.identity()..scaleByDouble(2, 2, 1, 1),
      );
      final edgeHits = <(Axis, int)>[];
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: ZoomableViewport(
                transformationController: controller,
                onEdgeHit: (axis, sign) => edgeHits.add((axis, sign)),
                child: Container(color: const Color(0xFF2196F3)),
              ),
            ),
          ),
        ),
      );
      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p = await tester.startGesture(center);
      for (var i = 0; i < 10; i++) {
        await p.moveBy(const Offset(-100, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await p.up();
      await tester.pumpAndSettle();
      expect(edgeHits.any((e) => e == (Axis.horizontal, 1)), isTrue);
    });

    testWidgets('vertical pan of a zoomed image clamps to edge and '
        'fires onEdgeHit(Axis.vertical, …)', (tester) async {
      final controller = TransformationController(
        Matrix4.identity()..scaleByDouble(2, 2, 1, 1),
      );
      final verticalEdgeHits = <int>[];
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: ZoomableViewport(
                transformationController: controller,
                onEdgeHit: (axis, sign) {
                  if (axis == Axis.vertical) verticalEdgeHits.add(sign);
                },
                child: Container(color: const Color(0xFF4CAF50)),
              ),
            ),
          ),
        ),
      );
      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p = await tester.startGesture(center);
      for (var i = 0; i < 10; i++) {
        await p.moveBy(const Offset(0, 100));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await p.up();
      await tester.pumpAndSettle();
      // Downward drag exhausts the bottom edge → sign −1.
      expect(verticalEdgeHits, contains(-1));
    });

    testWidgets('aggressive pan right of a zoomed image clamps to edge '
        'and fires onEdgeHit(Axis.horizontal, -1)', (tester) async {
      final controller = TransformationController(
        Matrix4.identity()..scaleByDouble(2, 2, 1, 1),
      );
      final edgeHits = <(Axis, int)>[];
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: ZoomableViewport(
                transformationController: controller,
                onEdgeHit: (axis, sign) => edgeHits.add((axis, sign)),
                child: Container(color: const Color(0xFF2196F3)),
              ),
            ),
          ),
        ),
      );
      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p = await tester.startGesture(center);
      // Drag content to the right aggressively.
      for (var i = 0; i < 10; i++) {
        await p.moveBy(const Offset(100, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await p.up();
      await tester.pumpAndSettle();
      expect(
        edgeHits,
        contains((Axis.horizontal, -1)),
        reason: 'rightward drag should clamp the left edge → sign −1',
      );
    });

    testWidgets('zoomed content cannot be panned past left edge', (
      tester,
    ) async {
      final controller = TransformationController(
        Matrix4.identity()..scaleByDouble(2, 2, 1, 1),
      );
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: ZoomableViewport(
                transformationController: controller,
                child: Container(color: const Color(0xFF2196F3)),
              ),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p = await tester.startGesture(center);
      // Drag the content aggressively to the right (should reveal left
      // part of the image). Clamp should prevent going past origin.
      await p.moveBy(const Offset(9999, 0));
      await p.up();
      await tester.pumpAndSettle();

      final tx = controller.value.storage[12];
      expect(
        tx,
        lessThanOrEqualTo(0.5),
        reason: 'translation.x cannot exceed right-edge bound',
      );
    });
  });

  group('FlingTimeDriver', () {
    // A simulation at rest (zero velocity, zero position) is immediately done;
    // a simulation with high velocity and low drag is not.
    FrictionSimulation atRest() => FrictionSimulation(0.1, 0, 0);
    FrictionSimulation moving() => FrictionSimulation(0.001, 0, 1000);

    test('x(time) returns the time argument unchanged', () {
      final d = FlingTimeDriver(atRest(), atRest(), atRest());
      expect(d.x(0), 0);
      expect(d.x(0.5), 0.5);
      expect(d.x(1.7), 1.7);
    });

    test('dx(time) is constant 1.0', () {
      final d = FlingTimeDriver(atRest(), atRest(), atRest());
      expect(d.dx(0), 1.0);
      expect(d.dx(100), 1.0);
    });

    test('isDone is true only when all three sub-simulations are done', () {
      // All three at rest -> done.
      expect(FlingTimeDriver(atRest(), atRest(), atRest()).isDone(0), isTrue);
      // Any single sub-simulation still moving -> not done. Verifies the
      // AND combination (an OR-typo would pass the all-rest case but
      // fail these).
      expect(FlingTimeDriver(moving(), atRest(), atRest()).isDone(0), isFalse);
      expect(FlingTimeDriver(atRest(), moving(), atRest()).isDone(0), isFalse);
      expect(FlingTimeDriver(atRest(), atRest(), moving()).isDone(0), isFalse);
    });
  });

  group('DoubleTapDragRecognizer', () {
    test('debugDescription is "doubleTapDrag"', () {
      final r = DoubleTapDragRecognizer();
      expect(r.debugDescription, 'doubleTapDrag');
      r.dispose();
    });

    testWidgets('emits onDragStart/Update/End on double-tap-and-drag', (
      tester,
    ) async {
      final r = DoubleTapDragRecognizer();
      Offset? startAt;
      final updates = <Offset>[];
      var endCount = 0;
      r.onDragStart = (p) => startAt = p;
      r.onDragUpdate = updates.add;
      r.onDragEnd = () => endCount++;

      // First tap: down then up.
      const at = Offset(100, 100);
      r.addPointer(
        const PointerDownEvent(
          pointer: 1,
          position: at,
          kind: PointerDeviceKind.touch,
        ),
      );
      GestureBinding.instance.gestureArena.close(1);
      GestureBinding.instance.gestureArena.sweep(1);
      await tester.pump();
      r.handleEvent(
        const PointerUpEvent(
          pointer: 1,
          position: at,
          kind: PointerDeviceKind.touch,
        ),
      );

      // Second tap: down within the double-tap window, then drag.
      const at2 = Offset(102, 101);
      r.addPointer(
        const PointerDownEvent(
          pointer: 2,
          position: at2,
          timeStamp: Duration(milliseconds: 100),
          kind: PointerDeviceKind.touch,
        ),
      );
      GestureBinding.instance.gestureArena.close(2);
      GestureBinding.instance.gestureArena.sweep(2);
      await tester.pump();
      // Move past touch slop to enter dragging.
      r.handleEvent(
        PointerMoveEvent(
          pointer: 2,
          position: at2 + const Offset(0, 40),
          delta: const Offset(0, 40),
          kind: PointerDeviceKind.touch,
        ),
      );
      r.handleEvent(
        PointerUpEvent(
          pointer: 2,
          position: at2 + const Offset(0, 40),
          kind: PointerDeviceKind.touch,
        ),
      );

      // onDragStart receives the second tap's down position, not the
      // move position — verifies the recognizer captured the focal at
      // tap2Down, not at the slop-crossing PointerMove.
      expect(startAt, equals(at2));
      expect(updates, isNotEmpty);
      expect(endCount, 1);
      r.dispose();
    });

    testWidgets('second tap released without drag → no onDragStart', (
      tester,
    ) async {
      final r = DoubleTapDragRecognizer();
      var startCount = 0;
      r.onDragStart = (_) => startCount++;

      const at = Offset(100, 100);
      r.addPointer(
        const PointerDownEvent(
          pointer: 1,
          position: at,
          kind: PointerDeviceKind.touch,
        ),
      );
      GestureBinding.instance.gestureArena.close(1);
      GestureBinding.instance.gestureArena.sweep(1);
      await tester.pump();
      r.handleEvent(
        const PointerUpEvent(
          pointer: 1,
          position: at,
          kind: PointerDeviceKind.touch,
        ),
      );
      r.addPointer(
        const PointerDownEvent(
          pointer: 2,
          position: at,
          timeStamp: Duration(milliseconds: 100),
          kind: PointerDeviceKind.touch,
        ),
      );
      GestureBinding.instance.gestureArena.close(2);
      GestureBinding.instance.gestureArena.sweep(2);
      await tester.pump();
      // Release without moving past slop.
      r.handleEvent(
        const PointerUpEvent(
          pointer: 2,
          position: at,
          kind: PointerDeviceKind.touch,
        ),
      );

      expect(startCount, 0);
      r.dispose();
    });
  });

  group('ZoomableViewport external transform writes', () {
    testWidgets('a programmatic write during a fling stops the fling', (
      tester,
    ) async {
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              maxScale: 20,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));

      // Zoom in so a pan fling has room to glide.
      final a = await tester.startGesture(
        center - const Offset(10, 0),
        pointer: 1,
      );
      final b = await tester.startGesture(
        center + const Offset(10, 0),
        pointer: 2,
      );
      await tester.pump();
      await a.moveBy(const Offset(-150, 0));
      await b.moveBy(const Offset(150, 0));
      await tester.pump();
      await a.up();
      await b.up();
      await tester.pumpAndSettle();

      // Fast single-finger drag and release → fling.
      final p = await tester.startGesture(center);
      for (var i = 0; i < 5; i++) {
        await p.moveBy(const Offset(-30, 0));
        await tester.pump(const Duration(milliseconds: 8));
      }
      await p.up();
      // Let the fling start ticking.
      await tester.pump(const Duration(milliseconds: 32));

      // External takeover mid-fling: e.g. the viewer's `jumpToInitial`
      // on a page change or an Esc reset.
      controller.value = Matrix4.identity();
      await tester.pump(const Duration(milliseconds: 32));
      await tester.pump(const Duration(milliseconds: 200));

      // The fling must not keep writing over the external value.
      expect(controller.value, equals(Matrix4.identity()));
      await tester.pumpAndSettle();
      expect(controller.value, equals(Matrix4.identity()));
    });

    testWidgets('viewport resize re-clamps a zoomed, edge-anchored '
        'transform', (tester) async {
      final controller = TransformationController();
      Size box = const Size(400, 400);
      late StateSetter setBox;
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (_, setState) {
                  setBox = setState;
                  return SizedBox.fromSize(
                    size: box,
                    child: ZoomableViewport(
                      transformationController: controller,
                      child: Container(color: const Color(0xFF2196F3)),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      // Zoom to 2× anchored at the origin: content spans 0..800 in a
      // 400-px viewport — flush at the left/top, overflowing right/
      // bottom.
      controller.value = Matrix4.identity()..scaleByDouble(2, 2, 1, 1);
      await tester.pump();

      // Pan so the content's RIGHT edge is flush instead: tx = -400.
      controller.value = Matrix4.identity()
        ..translateByDouble(-400, 0, 0, 1)
        ..scaleByDouble(2, 2, 1, 1);
      await tester.pump();

      // Shrink the viewport. The old matrix leaves a 100-px gap on the
      // right (content 0..600-100 → 500... gap); the resize re-clamp
      // must nudge it back so the content still covers the viewport.
      setBox(() => box = const Size(300, 300));
      await tester.pump();
      await tester.pump(); // post-frame re-clamp lands here
      await tester.pumpAndSettle();

      // Content (now 600×600 logical) must fully cover the 300-px
      // viewport: left edge at or beyond 0, right edge at or beyond
      // 300 — no gap. The pre-fix matrix left maxX at 200.
      final m = controller.value;
      final scale = _xyScaleOf(m);
      final minX = m.storage[12];
      final maxX = minX + 300 * scale;
      expect(minX, lessThanOrEqualTo(0.5));
      expect(maxX, greaterThanOrEqualTo(300 - 0.5));
    });
  });

  group('ZoomableViewport claim verdict', () {
    testWidgets('claim verdict wins the arena at hit-slop, panning '
        'before the scale recognizer\'s own pan-slop', (tester) async {
      final controller = TransformationController(
        Matrix4.identity()..scaleByDouble(3, 3, 1, 1),
      );
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              panGate: (_) => ViewfinderPanVerdict.claim,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final before = controller.value.storage[12];
      // 24 px: past the 18-px hit-slop, short of the ~36-px pan-slop.
      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p = await tester.startGesture(center);
      await p.moveBy(const Offset(-24, 0));
      await tester.pump();
      final during = controller.value.storage[12];
      await p.up();
      await tester.pumpAndSettle();

      expect(during, isNot(equals(before)));
    });

    testWidgets('without a gate the same 24-px drag is not yet '
        'accepted (baseline)', (tester) async {
      final controller = TransformationController(
        Matrix4.identity()..scaleByDouble(3, 3, 1, 1),
      );
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final before = controller.value.storage[12];
      final center = tester.getCenter(find.byType(ZoomableViewport));
      final p = await tester.startGesture(center);
      await p.moveBy(const Offset(-24, 0));
      await tester.pump();
      final during = controller.value.storage[12];
      await p.up();
      await tester.pumpAndSettle();

      expect(during, equals(before));
    });
  });

  group('elastic clamp continuity at the fit scale', () {
    testWidgets('a two-finger parallel drag at the fit scale follows the '
        'fingers elastically instead of snapping to center', (tester) async {
      // Regression: the fits branch of the translation clamp used to
      // hard-center while the overflow branch rubber-banded. Real
      // fingers jitter d.scale across 1.0, so a two-finger drag
      // flickered between centered and dragged on alternating frames.
      final controller = TransformationController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ZoomableViewport(
              transformationController: controller,
              child: Container(color: const Color(0xFF2196F3)),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ZoomableViewport));
      // Two fingers move 100 px right with their spacing slightly
      // shrunk (80 → 76 px): the pinch scale clamps back to 1.0 — the
      // case that used to snap the content back to center.
      final p1 = await tester.startGesture(
        center - const Offset(40, 0),
        pointer: 1,
      );
      final p2 = await tester.startGesture(
        center + const Offset(40, 0),
        pointer: 2,
      );
      await tester.pump();
      await p1.moveTo(center + const Offset(62, 0));
      await p2.moveTo(center + const Offset(138, 0));
      await tester.pump();

      // Mid-gesture the content follows the fingers with elastic give.
      expect(controller.value.storage[12], greaterThan(20.0));

      await p1.up();
      await p2.up();
      await tester.pumpAndSettle();
      // And springs back to the centered position on release.
      expect(controller.value.storage[12], closeTo(0.0, 0.5));
    });
  });
}
