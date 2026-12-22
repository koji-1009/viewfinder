import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewfinder/src/internal/dismissible.dart';
import 'package:viewfinder/src/internal/hero_shuttle.dart';
import 'package:viewfinder/src/internal/matrix_utils.dart';
import 'package:viewfinder/src/internal/zoomable_viewport.dart';
import 'package:viewfinder/viewfinder.dart';

import 'app_support.dart';
import 'image_support.dart';

/// A page child whose State carries a mutable marker, for keep-alive
/// verification.
class _StatefulProbe extends StatefulWidget {
  const _StatefulProbe();

  @override
  State<_StatefulProbe> createState() => _StatefulProbeState();
}

class _StatefulProbeState extends State<_StatefulProbe> {
  int marker = 0;

  @override
  Widget build(BuildContext context) =>
      Text('marker:$marker', textDirection: TextDirection.ltr);
}

void main() {
  setUpAll(prepareTestImage);

  // -------------------------------------------------------------------
  // Long-press / secondary tap
  // -------------------------------------------------------------------

  testWidgets('ViewfinderImage: onLongPress and onLongPressStart fire', (
    tester,
  ) async {
    var longPressed = 0;
    Offset? startAt;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            onLongPress: () => longPressed++,
            onLongPressStart: (d) => startAt = d.localPosition,
          ),
        ),
      ),
    );
    await settleImages(tester);

    await tester.longPressAt(tester.getCenter(find.byType(ZoomableViewport)));
    await tester.pumpAndSettle();
    expect(longPressed, 1);
    expect(startAt, isNotNull);
  });

  testWidgets('ViewfinderImage: onSecondaryTapUp fires on right-click', (
    tester,
  ) async {
    TapUpDetails? details;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ViewfinderImage(
            image: memoryImage(),
            onSecondaryTapUp: (d) => details = d,
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(ZoomableViewport));
    final gesture = await tester.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(details, isNotNull);
  });

  testWidgets('Viewfinder.images: onLongPress receives the page index', (
    tester,
  ) async {
    final pressed = <int>[];
    final controller = ViewfinderController(initialIndex: 1);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder.images(
            [memoryImage('a'), memoryImage('b'), memoryImage('c')],
            controller: controller,
            onLongPress: pressed.add,
          ),
        ),
      ),
    );
    await settleImages(tester);

    await tester.longPressAt(
      tester.getCenter(find.byType(ZoomableViewport).first),
    );
    await tester.pumpAndSettle();
    expect(pressed, [1]);
  });

  // -------------------------------------------------------------------
  // onScaleStateChanged
  // -------------------------------------------------------------------

  testWidgets('Viewfinder.onScaleStateChanged fires on zoom transitions', (
    tester,
  ) async {
    final events = <(int, ViewfinderScaleState)>[];
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 2,
              onScaleStateChanged: (i, s) => events.add((i, s)),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(events, isEmpty);

    // Pinch in.
    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final a = await tester.startGesture(
      center - const Offset(20, 0),
      pointer: 1,
    );
    final b = await tester.startGesture(
      center + const Offset(20, 0),
      pointer: 2,
    );
    await tester.pump();
    await a.moveBy(const Offset(-60, 0));
    await b.moveBy(const Offset(60, 0));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(events, [(0, ViewfinderScaleState.zoomed)]);

    // Esc resets → back to initial.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(events.last, (0, ViewfinderScaleState.initial));
  });

  // -------------------------------------------------------------------
  // Page-change announcements
  // -------------------------------------------------------------------

  testWidgets('Viewfinder announces page changes to screen readers', (
    tester,
  ) async {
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

    controller.animateTo(1);
    await tester.pumpAndSettle();

    final announcements = tester.takeAnnouncements();
    expect(announcements, isNotEmpty);
    expect(announcements.last.message, 'Photo 2 of 3');
  });

  testWidgets('Viewfinder: pageAnnouncementBuilder customizes the message '
      'and announcePageChanges=false silences it', (tester) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            controller: controller,
            pageAnnouncementBuilder: (i, n) => '写真 ${i + 1} / $n',
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    controller.animateTo(2);
    await tester.pumpAndSettle();
    expect(tester.takeAnnouncements().last.message, '写真 3 / 3');

    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            announcePageChanges: false,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    final pv = tester.widget<PageView>(find.byType(PageView));
    pv.controller!.jumpToPage(1);
    await tester.pumpAndSettle();
    expect(tester.takeAnnouncements(), isEmpty);
  });

  // -------------------------------------------------------------------
  // Immersive system UI
  // -------------------------------------------------------------------

  testWidgets('immersiveSystemUi syncs SystemChrome with chrome '
      'visibility and restores on dispose', (tester) async {
    final modes = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
          modes.add(call.arguments as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final chrome = ViewfinderChromeController(autoHideAfter: null);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            immersiveSystemUi: true,
            chromeController: chrome,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    // Chrome starts visible → edge-to-edge.
    expect(modes.last, 'SystemUiMode.edgeToEdge');

    chrome.hide();
    await tester.pumpAndSettle();
    expect(modes.last, 'SystemUiMode.immersiveSticky');

    chrome.show();
    await tester.pumpAndSettle();
    expect(modes.last, 'SystemUiMode.edgeToEdge');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(modes.last, 'SystemUiMode.edgeToEdge');
    chrome.dispose();
  });

  // -------------------------------------------------------------------
  // keepAlivePages
  // -------------------------------------------------------------------

  testWidgets('keepAlivePages preserves a child page\'s State across '
      'far swipes; default does not', (tester) async {
    Future<ViewfinderController> pump({required bool keepAlive}) async {
      final controller = ViewfinderController();
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: Viewfinder(
                itemCount: 5,
                controller: controller,
                keepAlivePages: keepAlive,
                precacheAdjacent: 0,
                allowImplicitScrolling: false,
                itemBuilder: (_, i) => ViewfinderItem.child(
                  contentKey: 'probe-$i',
                  child: i == 0
                      ? const _StatefulProbe()
                      : Text('page $i', textDirection: TextDirection.ltr),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return controller;
    }

    // keepAlive: marker survives leaving and returning.
    var controller = await pump(keepAlive: true);
    tester.state<_StatefulProbeState>(find.byType(_StatefulProbe)).marker = 42;
    controller.jumpTo(3);
    await tester.pumpAndSettle();
    controller.jumpTo(0);
    await tester.pumpAndSettle();
    expect(
      tester.state<_StatefulProbeState>(find.byType(_StatefulProbe)).marker,
      42,
    );

    // Default: the page is disposed once it leaves the cache extent.
    await tester.pumpWidget(const SizedBox.shrink());
    controller = await pump(keepAlive: false);
    tester.state<_StatefulProbeState>(find.byType(_StatefulProbe)).marker = 42;
    controller.jumpTo(3);
    await tester.pumpAndSettle();
    controller.jumpTo(0);
    await tester.pumpAndSettle();
    expect(
      tester.state<_StatefulProbeState>(find.byType(_StatefulProbe)).marker,
      0,
    );
  });

  // -------------------------------------------------------------------
  // Mouse wheel behavior
  // -------------------------------------------------------------------

  testWidgets('mouseWheelBehavior.paging: pager-axis scroll turns pages', (
    tester,
  ) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 3,
              controller: controller,
              mouseWheelBehavior: ViewfinderMouseWheelBehavior.paging,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(center);
    await tester.sendEventToBinding(pointer.scroll(const Offset(120, 0)));
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);

    await tester.pump(const Duration(milliseconds: 250));
    await tester.sendEventToBinding(pointer.scroll(const Offset(-120, 0)));
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 0);
  });

  testWidgets('mouseWheelBehavior.paging: cross-axis scroll zooms the '
      'current page', (tester) async {
    final controller = ViewfinderController();
    final scaleEvents = <ViewfinderScaleState>[];
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 3,
              controller: controller,
              mouseWheelBehavior: ViewfinderMouseWheelBehavior.paging,
              onScaleStateChanged: (_, s) => scaleEvents.add(s),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(center);
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 0);
    expect(scaleEvents, [ViewfinderScaleState.zoomed]);
  });

  testWidgets('mouseWheelBehavior.paging: a trackpad scroll stream with '
      'momentum turns exactly one page', (tester) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 5,
              controller: controller,
              mouseWheelBehavior: ViewfinderMouseWheelBehavior.paging,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(center);
    // A swipe plus its momentum tail: many small deltas over ~400 ms,
    // far exceeding the page threshold in total.
    var at = Duration.zero;
    Future<void> scroll(double dx) async {
      await tester.sendEventToBinding(
        pointer.scroll(Offset(dx, 0), timeStamp: at),
      );
      await tester.pump(const Duration(milliseconds: 8));
      at += const Duration(milliseconds: 8);
    }

    for (var i = 0; i < 50; i++) {
      await scroll(24);
    }
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);

    // After the stream pauses, the next gesture pages again — the same
    // small deltas, so it is the pause that re-arms, not a jump.
    at += const Duration(milliseconds: 250);
    for (var i = 0; i < 3; i++) {
      await scroll(24);
    }
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 2);
  });

  testWidgets('mouseWheelBehavior.paging: a new swipe merged into the '
      'momentum tail pages again without a pause', (tester) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 5,
              controller: controller,
              mouseWheelBehavior: ViewfinderMouseWheelBehavior.paging,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(Viewfinder));
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(center);
    // One continuous stream, no pause: swipe (30,30 → page turn), a
    // decaying momentum tail, then a second deliberate swipe whose
    // magnitude jumps against the decay.
    const deltas = [30, 30, 20, 16, 12, 8, 6, 5, 4, 3, 40, 45, 50];
    for (final d in deltas) {
      await tester.sendEventToBinding(pointer.scroll(Offset(d * 1.0, 0)));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 2);
  });

  testWidgets('mouseWheelBehavior.paging: reverse flips the wheel to match '
      'the visual order', (tester) async {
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
              reverse: true,
              mouseWheelBehavior: ViewfinderMouseWheelBehavior.paging,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(Viewfinder));
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(center);
    // In a reversed gallery lower indices sit visually to the RIGHT,
    // so scrolling right goes to the previous logical page — the same
    // spatial convention as the arrow keys.
    await tester.sendEventToBinding(pointer.scroll(const Offset(120, 0)));
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 0);

    await tester.pump(const Duration(milliseconds: 250));
    await tester.sendEventToBinding(pointer.scroll(const Offset(-120, 0)));
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);
  });

  testWidgets('decodeSizeMultiplier: a viewport resize preserves the zoom', (
    tester,
  ) async {
    // Regression: the decode-size wrapper is a viewport-sized
    // ResizeImage, so a resize used to read as a content swap and
    // silently reset the user's pan/zoom.
    final scaleEvents = <ViewfinderScaleState>[];
    Widget host(Size size) => MediaQuery(
      data: MediaQueryData(size: size),
      child: TestApp(
        home: TestScaffold(
          body: Center(
            child: SizedBox.fromSize(
              size: size,
              child: Viewfinder(
                itemCount: 1,
                decodeSizeMultiplier: 2.0,
                onScaleStateChanged: (_, s) => scaleEvents.add(s),
                itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(host(const Size(400, 600)));
    await settleImages(tester);

    final center = tester.getCenter(find.byType(ZoomableViewport));
    await tester.tapAt(center);
    await tester.pump(kDoubleTapMinTime);
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(scaleEvents, [ViewfinderScaleState.zoomed]);

    // Rotate the device: the wrapper's dimensions change, the content
    // does not — the zoom must survive.
    await tester.pumpWidget(host(const Size(600, 400)));
    await settleImages(tester);
    expect(scaleEvents, [ViewfinderScaleState.zoomed]);
  });

  testWidgets('vertical pager: a tap followed by a vertical drag swipes '
      'the page instead of double-tap-drag zooming', (tester) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 3,
              controller: controller,
              pagerAxis: Axis.vertical,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    final p = await tester.startGesture(center);
    for (var i = 0; i < 8; i++) {
      await p.moveBy(const Offset(0, -40));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await p.up();
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);
  });

  testWidgets('a tap followed by a horizontal drag swipes the page '
      'instead of double-tap-drag zooming', (tester) async {
    final controller = ViewfinderController();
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

    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    // Within the double-tap window: down → horizontal drag. The DTD
    // recognizer must yield this to the pager.
    final p = await tester.startGesture(center);
    for (var i = 0; i < 8; i++) {
      await p.moveBy(const Offset(-40, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await p.up();
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);
  });

  // -------------------------------------------------------------------
  // decodeSizeMultiplier
  // -------------------------------------------------------------------

  testWidgets('decodeSizeMultiplier wraps the page provider in a '
      'ResizeImage targeting viewport × multiplier', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            decodeSizeMultiplier: 2.0,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final images = tester
        .widgetList<Image>(find.byType(Image))
        .where((w) => w.image is ResizeImage)
        .toList();
    expect(images, isNotEmpty);
    final resize = images.first.image as ResizeImage;
    // Logical pixels; the image configuration applies the device pixel
    // ratio.
    expect(resize.width, (800 * 2.0).round());
    expect(resize.height, (600 * 2.0).round());
    expect(resize.useLogicalSize, isTrue);
    expect(resize.policy, ResizeImagePolicy.fit);
  });

  // -------------------------------------------------------------------
  // dismissOnOverscroll
  // -------------------------------------------------------------------

  testWidgets('dismissOnOverscroll fires after pulling past the last '
      'page', (tester) async {
    var dismissed = 0;
    final controller = ViewfinderController(initialIndex: 1);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 2,
              controller: controller,
              dismissOnOverscroll: true,
              dismiss: ViewfinderDismiss(onDismiss: () => dismissed++),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(controller.currentIndex, 1);

    // Drag left far past the last page: clamping physics reports the
    // blocked distance as overscroll, which accumulates past the
    // 100-px trigger.
    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final p = await tester.startGesture(center);
    for (var i = 0; i < 8; i++) {
      await p.moveBy(const Offset(-40, 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await p.up();
    await tester.pumpAndSettle();
    expect(dismissed, 1);

    // An ordinary in-range swipe does not dismiss.
    final p2 = await tester.startGesture(center);
    for (var i = 0; i < 8; i++) {
      await p2.moveBy(const Offset(40, 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await p2.up();
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 0);
    expect(dismissed, 1);
  });

  testWidgets('dismissOnOverscroll ignores a nested scrollable running out '
      'of content', (tester) async {
    var dismissed = 0;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 3,
              dismissOnOverscroll: true,
              dismiss: ViewfinderDismiss(onDismiss: () => dismissed++),
              // A page whose child scrolls on the pager's own axis: its
              // overscroll bubbles through the gallery, but it is the
              // list running out of content, not the gallery running
              // out of pages.
              itemBuilder: (_, i) => ViewfinderItem.child(
                contentKey: 'page-$i',
                child: ListView(
                  scrollDirection: .horizontal,
                  children: const [
                    SizedBox(width: 300, height: 100),
                    SizedBox(width: 300, height: 100),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Drag well past the inner list's last item — far enough that the
    // blocked distance would clear the 100-px dismiss trigger.
    final p = await tester.startGesture(
      tester.getCenter(find.byType(ListView).first),
    );
    for (var i = 0; i < 12; i++) {
      await p.moveBy(const Offset(-40, 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await p.up();
    await tester.pumpAndSettle();
    expect(dismissed, 0);
  });

  // -------------------------------------------------------------------
  // onThresholdCrossed
  // -------------------------------------------------------------------

  testWidgets('ViewfinderDismiss.onThresholdCrossed fires once per '
      'crossing in each direction', (tester) async {
    final crossings = <bool>[];
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            dismiss: ViewfinderDismiss(
              onDismiss: () {},
              threshold: 0.2, // 120 px of the 600-px viewport
              onThresholdCrossed: crossings.add,
            ),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Drag past the threshold, then back above it, then release.
    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final g = await tester.startGesture(center);
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(crossings, [true]);
    for (var i = 0; i < 4; i++) {
      await g.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(crossings, [true, false]);
    await g.up();
    await tester.pumpAndSettle();
    expect(crossings, [true, false]);
  });

  // -------------------------------------------------------------------
  // Loop paging
  // -------------------------------------------------------------------

  testWidgets('loop: swiping past the last page wraps to the first and '
      'back', (tester) async {
    final log = <int>[];
    final controller = ViewfinderController(initialIndex: 2);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 3,
              loop: true,
              controller: controller,
              onPageChanged: log.add,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(controller.currentIndex, 2);
    expect(find.bySemanticsLabel('Photo gallery, 3 of 3'), findsOneWidget);

    Future<void> swipe(double dx) async {
      final center = tester.getCenter(find.byType(ZoomableViewport).first);
      final p = await tester.startGesture(center);
      for (var i = 0; i < 8; i++) {
        await p.moveBy(Offset(dx, 0));
        await tester.pump(const Duration(milliseconds: 8));
      }
      await p.up();
      await tester.pumpAndSettle();
    }

    // Forward off the end → wraps to 0.
    await swipe(-40);
    expect(controller.currentIndex, 0);
    expect(log, [0]);
    expect(find.bySemanticsLabel('Photo gallery, 1 of 3'), findsOneWidget);

    // Backward from 0 → wraps to 2.
    await swipe(40);
    expect(controller.currentIndex, 2);
    expect(log, [0, 2]);
  });

  testWidgets('loop: arrow keys wrap around the ends', (tester) async {
    final controller = ViewfinderController(initialIndex: 2);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            loop: true,
            controller: controller,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 2);
  });

  testWidgets('loop: animateTo travels the shortest way around', (
    tester,
  ) async {
    final log = <int>[];
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 4,
            loop: true,
            controller: controller,
            onPageChanged: log.add,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // 0 → 3 is one step backward around the loop, not three forward —
    // a single page change lands directly on 3.
    controller.animateTo(3);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 3);
    expect(log, [3]);
  });

  testWidgets('loop: itemCount < 2 behaves as a plain bounded pager', (
    tester,
  ) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            loop: true,
            controller: controller,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    expect(find.bySemanticsLabel('Photo gallery, 1 of 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // -------------------------------------------------------------------
  // Semantics & keys
  // -------------------------------------------------------------------

  testWidgets('thumbnail tiles expose button semantics and stable keys', (
    tester,
  ) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 3,
              controller: controller,
              thumbnails: const ViewfinderThumbnails(size: 40),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    expect(find.bySemanticsLabel('Thumbnail 2'), findsOneWidget);
    expect(find.byKey(ViewfinderKeys.thumbnail(2)), findsOneWidget);
    expect(find.byKey(ViewfinderKeys.page(0)), findsOneWidget);

    await tester.tap(find.byKey(ViewfinderKeys.thumbnail(2)));
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 2);
  });

  testWidgets('hero flights fly a viewer-fit shuttle by default', (
    tester,
  ) async {
    final image = memoryImage('hero-shuttle');
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Builder(
            builder: (context) => GestureDetector(
              onTap: () => Navigator.of(context).push(
                TestPageRoute<void>(
                  builder: (_) => Viewfinder.single(
                    image: image,
                    hero: const ViewfinderHero('shuttle-test'),
                  ),
                ),
              ),
              child: SizedBox(
                width: 100,
                height: 100,
                child: Hero(
                  tag: 'shuttle-test',
                  child: Image(image: image, fit: BoxFit.cover),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    await tester.tap(find.byType(GestureDetector).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100)); // mid-flight

    // The overlay shuttle renders the viewer's fit (contain), not the
    // cover-fit source thumbnail Flutter's default would fly.
    final shuttles = tester
        .widgetList<Image>(find.byType(Image))
        .where((w) => w.image == image && w.fit == BoxFit.contain);
    expect(shuttles, isNotEmpty);
    await tester.pumpAndSettle();
  });

  testWidgets('ViewfinderHero.thumbnailFit flies a cross-fit shuttle', (
    tester,
  ) async {
    final image = memoryImage('cross-fit');
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Builder(
            builder: (context) => GestureDetector(
              onTap: () => Navigator.of(context).push(
                TestPageRoute<void>(
                  builder: (_) => Viewfinder.single(
                    image: image,
                    hero: const ViewfinderHero(
                      'cross-fit-test',
                      thumbnailFit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
              child: SizedBox(
                width: 100,
                height: 100,
                child: Hero(
                  tag: 'cross-fit-test',
                  child: Image(image: image, fit: BoxFit.cover),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    await tester.tap(find.byType(GestureDetector).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100)); // mid-flight
    expect(find.byType(HeroCrossFitShuttle), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Pop flight uses it too and settles cleanly.
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(HeroCrossFitShuttle), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('page indicator respects the bottom safe-area inset', (
    tester,
  ) async {
    Future<Rect> pump({required bool safeArea}) async {
      await tester.pumpWidget(
        TestApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(800, 600),
              padding: EdgeInsets.only(bottom: 48),
            ),
            child: Viewfinder(
              itemCount: 3,
              indicator: ViewfinderPageIndicatorDots(safeArea: safeArea),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      );
      await settleImages(tester);
      return tester.getRect(find.bySemanticsLabel('Page 1 of 3'));
    }

    // 600 viewport − 48 inset − 16 indicator padding. Pin both bounds so
    // an indicator floating too high also fails, not just one too low.
    final inset = await pump(safeArea: true);
    expect(inset.bottom, closeTo(600 - 48 - 16, 1.0));

    final flush = await pump(safeArea: false);
    expect(flush.bottom, greaterThan(600.0 - 48));
  });

  // -------------------------------------------------------------------
  // Reduce motion
  // -------------------------------------------------------------------

  testWidgets('reduce-motion: double-tap zoom jumps without animating', (
    tester,
  ) async {
    final controller = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: TestScaffold(
            body: ViewfinderImage(
              image: memoryImage(),
              controller: controller,
              doubleTapScales: const [1.0, 2.5],
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(ZoomableViewport));
    await tester.tapAt(center);
    await tester.pump(kDoubleTapMinTime);
    await tester.tapAt(center);
    // One frame after the double-tap resolves: already at the target.
    await tester.pump(const Duration(milliseconds: 350));
    expect(controller.scale, closeTo(2.5, 0.001));
  });

  // -------------------------------------------------------------------
  // Per-item doubleTapScales override / empty ladder disables DTD
  // -------------------------------------------------------------------

  testWidgets('per-item doubleTapScales: [] disables double-tap zoom for '
      'that page only', (tester) async {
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

    final center = tester.getCenter(find.byType(ZoomableViewport));
    // Plain double-tap: no zoom.
    await tester.tapAt(center);
    await tester.pump(kDoubleTapMinTime);
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(controller.scale, closeTo(1.0, 0.001));

    // Double-tap-drag: with an empty ladder the DTD recognizer is not
    // registered either, so continuous zoom must not engage.
    await tester.tapAt(center);
    await tester.pump(kDoubleTapMinTime);
    final g = await tester.startGesture(center);
    await tester.pump();
    await g.moveBy(const Offset(0, -100));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(controller.scale, closeTo(1.0, 0.001));
  });

  testWidgets('Viewfinder: per-item doubleTapScales override reaches the '
      'page', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            doubleTapScales: const [1.0, 3.0],
            itemBuilder: (_, _) => ViewfinderItem(
              image: memoryImage(),
              doubleTapScales: const [1.0, 5.0],
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final image = tester.widget(
      find.byWidgetPredicate((w) => w is ViewfinderImage),
    ) as ViewfinderImage;
    expect(image.doubleTapScales, const [1.0, 5.0]);
  });

  // -------------------------------------------------------------------
  // Restoration
  // -------------------------------------------------------------------

  testWidgets('restorationId restores the page after state restoration', (
    tester,
  ) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        restorationScopeId: 'app',
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            controller: controller,
            restorationId: 'gallery',
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    controller.jumpTo(2);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 2);

    await tester.restartAndRestore();
    await settleImages(tester);
    expect(
      find.bySemanticsLabel('Photo gallery, 3 of 3'),
      findsOneWidget,
      reason: 'the PageView position should survive restoration',
    );
  });

  // -------------------------------------------------------------------
  // 1.0.0 regression fixes
  // -------------------------------------------------------------------

  testWidgets('cross-fit shuttle starts the pop flight at the viewer fit', (
    tester,
  ) async {
    final image = memoryImage('pop-fit');
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Builder(
            builder: (context) => GestureDetector(
              onTap: () => Navigator.of(context).push(
                TestPageRoute<void>(
                  builder: (_) => Viewfinder.single(
                    image: image,
                    hero: const ViewfinderHero(
                      'pop-fit-test',
                      thumbnailFit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
              child: SizedBox(
                width: 100,
                height: 100,
                child: Hero(
                  tag: 'pop-fit-test',
                  child: Image(image: image, fit: BoxFit.cover),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    await tester.tap(find.byType(GestureDetector).first);
    await tester.pumpAndSettle();

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20)); // flight start
    // The 1×1 square image in the ~800×600 flight box: contain ≈ 600
    // wide, cover ≈ 800. An inverted lerp would start at cover.
    final rect = tester.widget<Positioned>(
      find.descendant(
        of: find.byType(HeroCrossFitShuttle),
        matching: find.byType(Positioned),
      ),
    );
    expect(rect.width, lessThan(700));
    await tester.pumpAndSettle();
  });

  testWidgets('swapping the zoomed current page\'s provider does not throw', (
    tester,
  ) async {
    final image = ValueNotifier<ImageProvider>(memoryImage('swap-a'));
    addTearDown(image.dispose);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ValueListenableBuilder<ImageProvider>(
            valueListenable: image,
            builder: (context, provider, _) => Viewfinder(
              itemCount: 1,
              itemBuilder: (_, _) => ViewfinderItem(image: provider),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(
      find.byWidgetPredicate((w) => w is ViewfinderImage),
    );
    await tester.tapAt(center);
    await tester.pump(kDoubleTapMinTime);
    await tester.tapAt(center);
    await tester.pumpAndSettle();

    image.value = memoryImage('swap-b');
    await tester.pump();
    expect(tester.takeException(), isNull);
    await settleImages(tester);
  });

  testWidgets('turning loop on at runtime keeps the current page', (
    tester,
  ) async {
    final controller = ViewfinderController();
    final changes = <int>[];
    final loop = ValueNotifier<bool>(false);
    addTearDown(loop.dispose);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: loop,
            builder: (context, looping, _) => Viewfinder(
              itemCount: 10,
              loop: looping,
              controller: controller,
              onPageChanged: changes.add,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    controller.jumpTo(2);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 2);
    changes.clear();

    loop.value = true;
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 2);
    expect(changes, isEmpty);

    // The loop still works from the rebased position.
    controller.animateTo(1);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);
  });

  testWidgets('zoomed page re-clamps when maxScale narrows at runtime', (
    tester,
  ) async {
    final controller = ViewfinderImageController();
    final maxScale = ValueNotifier<double>(8);
    addTearDown(maxScale.dispose);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ValueListenableBuilder<double>(
            valueListenable: maxScale,
            builder: (context, max, _) => ViewfinderImage(
              image: memoryImage(),
              controller: controller,
              maxScale: max,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    controller.animateToScale(4.0);
    await tester.pumpAndSettle();
    expect(controller.scale, closeTo(4.0, 0.01));

    maxScale.value = 2;
    await tester.pumpAndSettle();
    expect(controller.scale, closeTo(2.0, 0.01));
  });

  testWidgets(
    'gapless provider swap keeps the main image visible over the thumb',
    (tester) async {
      final image = ValueNotifier<ImageProvider>(memoryImage('gapless-a'));
      addTearDown(image.dispose);
      await tester.pumpWidget(
        TestApp(
          home: TestScaffold(
            body: ValueListenableBuilder<ImageProvider>(
              valueListenable: image,
              builder: (context, provider, _) => ViewfinderImage(
                image: provider,
                thumbImage: memoryImage('gapless-thumb'),
              ),
            ),
          ),
        ),
      );
      await settleImages(tester);
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        1.0,
      );

      image.value = memoryImage('gapless-b');
      await tester.pump();
      // gaplessPlayback keeps painting the previous frame; the fade
      // must not drop to 0 and flash the thumb.
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        1.0,
      );
      await settleImages(tester);
    },
  );

  testWidgets('thumbnail strip centers the selected tile despite a leading '
      'padding', (tester) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 30,
            controller: controller,
            thumbnails: const ViewfinderThumbnails(
              padding: EdgeInsets.only(left: 40),
              safeArea: false,
            ),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    controller.jumpTo(15);
    await tester.pumpAndSettle();

    // The keyed tile includes its trailing 4-px spacing; with the
    // visual tile centered, the slot center sits spacing/2 right of
    // the viewport center.
    final center = tester.getCenter(find.byKey(ViewfinderKeys.thumbnail(15)));
    expect(center.dx, closeTo(402.0, 1.0));
  });

  testWidgets('Viewfinder.filterQuality reaches every page', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 1,
            filterQuality: FilterQuality.high,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.filterQuality, FilterQuality.high);
  });

  testWidgets('reverse: true mirrors the thumbnail strip to match the '
      'pager', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 3,
            reverse: true,
            thumbnails: const ViewfinderThumbnails(),
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Page 0 sits on the right in a reversed pager; tile 0 must too.
    final tile0 = tester.getCenter(find.byKey(ViewfinderKeys.thumbnail(0)));
    final tile2 = tester.getCenter(find.byKey(ViewfinderKeys.thumbnail(2)));
    expect(tile0.dx, greaterThan(tile2.dx));
  });

  // The RTL mirror must apply exactly once to each overlay: the
  // framework mirrors the dots Row and the thumbnail ListView the same
  // way it mirrors the PageView, and `reverse` flips on top of that.
  // (See `_effectiveReverse` for the convention.)

  /// Center of the active (larger) dot and of every dot.
  (Offset active, List<Offset> all) dotCenters(WidgetTester tester) {
    Offset? active;
    final all = <Offset>[];
    for (final e in find.byType(AnimatedContainer).evaluate()) {
      final box = e.renderObject! as RenderBox;
      final center = box.localToGlobal(box.size.center(Offset.zero));
      all.add(center);
      if (box.size.width > 9) active = center; // activeDotSize 10 vs 8
    }
    return (active!, all);
  }

  testWidgets('RTL mirrors the dots and the thumbnail strip to match the '
      'pager', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: Viewfinder(
              itemCount: 3,
              indicator: const ViewfinderPageIndicatorDots(),
              thumbnails: const ViewfinderThumbnails(),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Under RTL page 0 sits visually on the right; tile 0 and the
    // active dot (current page 0) must too.
    final tile0 = tester.getCenter(find.byKey(ViewfinderKeys.thumbnail(0)));
    final tile2 = tester.getCenter(find.byKey(ViewfinderKeys.thumbnail(2)));
    expect(tile0.dx, greaterThan(tile2.dx));
    final (active, all) = dotCenters(tester);
    expect(all, hasLength(3));
    expect(active.dx, all.map((c) => c.dx).reduce(math.max));
  });

  testWidgets('RTL + reverse: true composes the overlays back to LTR '
      'order', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: Viewfinder(
              itemCount: 3,
              reverse: true,
              indicator: const ViewfinderPageIndicatorDots(),
              thumbnails: const ViewfinderThumbnails(),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // reverse flips the RTL mirror back: page 0 sits visually on the
    // left, and so must tile 0 and the active dot.
    final tile0 = tester.getCenter(find.byKey(ViewfinderKeys.thumbnail(0)));
    final tile2 = tester.getCenter(find.byKey(ViewfinderKeys.thumbnail(2)));
    expect(tile0.dx, lessThan(tile2.dx));
    final (active, all) = dotCenters(tester);
    expect(all, hasLength(3));
    expect(active.dx, all.map((c) => c.dx).reduce(math.min));
  });

  testWidgets('chrome overlays clear the thumbnail strip including its '
      'safe-area band', (tester) async {
    const safeBottom = 48.0;
    const overlayKey = Key('chrome-bottom-bar');
    await tester.pumpWidget(
      TestApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 600),
            padding: EdgeInsets.only(bottom: safeBottom),
          ),
          child: Viewfinder(
            itemCount: 2,
            thumbnails: const ViewfinderThumbnails(),
            chromeOverlays: const [
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: SizedBox(key: overlayKey, height: 40),
              ),
            ],
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Strip occupies safe inset + crossExtent from the bottom; the
    // overlay's bottom edge must sit exactly on the tiles' top.
    const thumbs = ViewfinderThumbnails();
    final overlay = tester.getRect(find.byKey(overlayKey));
    expect(overlay.bottom, closeTo(600 - safeBottom - thumbs.crossExtent, 0.1));
  });

  testWidgets('contain/cover factors center the photo from the first '
      'frame', (tester) async {
    final contained = ViewfinderImageController();
    final covered = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Column(
            children: [
              SizedBox(
                width: 400,
                height: 400,
                child: ViewfinderImage(
                  image: memoryImage(),
                  controller: contained,
                  initialScale: const ViewfinderInitialScale.contain(0.9),
                ),
              ),
              SizedBox(
                width: 400,
                height: 200,
                child: ViewfinderImage(
                  image: memoryImage(),
                  controller: covered,
                  initialScale: const ViewfinderInitialScale.cover(1.25),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await settleImages(tester);

    // contain(0.9) in 400×400: the 360px content sits 20px in on both
    // axes, not anchored to the top-left.
    var m = contained.currentTransform.storage;
    expect(m[12], closeTo(20.0, 0.001));
    expect(m[13], closeTo(20.0, 0.001));
    // cover(1.25) in 400×200: a centered crop, not a top-left one.
    m = covered.currentTransform.storage;
    expect(m[12], closeTo(-50.0, 0.001));
    expect(m[13], closeTo(-25.0, 0.001));
  });

  testWidgets('back navigation unblocks after a zoom reset even when the '
      'swipe lock did not flip', (tester) async {
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Builder(
            builder: (context) => Center(
              child: GestureDetector(
                onTap: () => Navigator.of(context).push(
                  TestPageRoute<void>(
                    builder: (_) => TestScaffold(
                      body: Viewfinder(
                        itemCount: 3,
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
    await settleImages(tester);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Zoom in (double-tap), then pan flush to an edge so the swipe
    // lock releases while still zoomed.
    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    await tester.tapAt(center);
    await tester.pump(kDoubleTapMinTime);
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    final p = await tester.startGesture(center);
    for (var i = 0; i < 8; i++) {
      await p.moveBy(const Offset(60, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await p.up();
    await tester.pumpAndSettle();

    // First back: blocked, resets the zoom.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsNothing);

    // Second back: must pop.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('jumpToRotation rotates about the viewport center, '
      'preserving scale', (tester) async {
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
              rotateEnabled: true,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    controller.jumpToRotation(math.pi / 2);
    await tester.pump();
    expect(controller.rotation, closeTo(math.pi / 2, 1e-6));
    expect(controller.scale, closeTo(1.0, 1e-6));
    // The viewport center stays fixed.
    final m = controller.currentTransform.storage;
    expect(m[0] * 200 + m[4] * 200 + m[12], closeTo(200, 1e-6));
    expect(m[1] * 200 + m[5] * 200 + m[13], closeTo(200, 1e-6));
  });

  testWidgets('animateToRotation animates in angle space without scale '
      'wobble', (tester) async {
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

    controller.animateToRotation(math.pi / 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100)); // mid-flight
    // A Matrix4Tween would dip toward ~0.71× here; angle-space stays 1.
    expect(controller.scale, closeTo(1.0, 0.001));
    expect(controller.rotation, greaterThan(0.0));
    expect(controller.rotation, lessThan(math.pi / 2));
    await tester.pumpAndSettle();
    expect(controller.rotation, closeTo(math.pi / 2, 1e-3));
  });

  testWidgets('a held arrow key flips page after page', (tester) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 6,
              controller: controller,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // OS key repeat: ~50 ms ticks, far shorter than the 400 ms page
    // animation. Each repeat must advance from the in-flight target,
    // not re-target the page the lagging _currentIndex still reports.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 4);
  });

  testWidgets('an interrupted turn completing does not clear a newer '
      'same-target flight', (tester) async {
    final controller = ViewfinderController(initialIndex: 3);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 10,
              loop: true,
              controller: controller,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // A synchronous reversal burst: the 1st and 3rd flights share a
    // raw target, so a value-compared completion guard would let the
    // interrupted 1st flight clear the 3rd's in-flight target.
    controller.animateTo(4);
    controller.animateTo(3);
    controller.animateTo(4);
    await tester.pump(const Duration(milliseconds: 20));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 5);
  });

  testWidgets('flipping mouseWheelBehavior at runtime keeps the live zoom', (
    tester,
  ) async {
    final events = <ViewfinderScaleState>[];
    final behavior = ValueNotifier(ViewfinderMouseWheelBehavior.zoom);
    addTearDown(behavior.dispose);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ValueListenableBuilder<ViewfinderMouseWheelBehavior>(
            valueListenable: behavior,
            builder: (context, wheel, _) => SizedBox(
              width: 400,
              height: 400,
              child: Viewfinder(
                itemCount: 2,
                mouseWheelBehavior: wheel,
                onScaleStateChanged: (_, s) => events.add(s),
                itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
              ),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    await tester.tapAt(center);
    await tester.pump(kDoubleTapMinTime);
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(events, [ViewfinderScaleState.zoomed]);

    // The page element must survive the flip; recreating it would
    // reset the transform (and emit an `initial` transition).
    behavior.value = ViewfinderMouseWheelBehavior.paging;
    await tester.pumpAndSettle();
    expect(events, [ViewfinderScaleState.zoomed]);
  });

  testWidgets('rotation requested before the first layout pivots on the '
      'center once laid out', (tester) async {
    final controller = ViewfinderImageController();
    final collapsed = ValueNotifier<bool>(true);
    addTearDown(collapsed.dispose);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: collapsed,
            builder: (context, isCollapsed, _) => SizedBox(
              width: isCollapsed ? 0 : 400,
              height: isCollapsed ? 0 : 400,
              child: ViewfinderImage(
                image: memoryImage(),
                controller: controller,
                rotateEnabled: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Zero-sized viewport: no center to pivot on yet.
    controller.jumpToRotation(math.pi / 2);
    await tester.pump();

    collapsed.value = false;
    await settleImages(tester);
    expect(controller.rotation, closeTo(math.pi / 2, 1e-6));
    final m = controller.currentTransform.storage;
    expect(m[0] * 200 + m[4] * 200 + m[12], closeTo(200, 1e-6));
    expect(m[1] * 200 + m[5] * 200 + m[13], closeTo(200, 1e-6));
  });

  testWidgets('mutating the matrix after animateToTransform does not move '
      'the landing', (tester) async {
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

    final target = Matrix4.identity()..scaleByDouble(3, 3, 1, 1);
    controller.animateToTransform(target);
    target.translateByDouble(999, 999, 0, 1); // caller reuses its matrix
    await tester.pumpAndSettle();
    final m = controller.currentTransform.storage;
    expect(m[0], closeTo(3.0, 1e-9));
    expect(m[12], closeTo(0.0, 1e-9));
  });

  testWidgets('jumpToScale sets the scale instantly', (tester) async {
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

    controller.jumpToScale(2.0);
    await tester.pump();
    expect(controller.scale, closeTo(2.0, 1e-6));
    // Clamped to maxScale like animateToScale.
    controller.jumpToScale(99.0);
    await tester.pump();
    expect(controller.scale, closeTo(8.0, 1e-6));
  });

  testWidgets('animateToTransform lands exactly on a non-similarity '
      'target matrix', (tester) async {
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

    // Non-uniform scale: not decomposable as a similarity; the tween
    // must fall back to the entry lerp and still land on the target.
    final target = Matrix4.identity()..scaleByDouble(2.0, 1.0, 1, 1);
    controller.animateToTransform(target);
    await tester.pumpAndSettle();
    final m = controller.currentTransform.storage;
    expect(m[0], closeTo(2.0, 1e-9));
    expect(m[5], closeTo(1.0, 1e-9));
    expect(m[12], closeTo(0.0, 1e-9));
  });

  testWidgets('reset from a rotated state keeps the scale steady', (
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
              rotateEnabled: true,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    controller.jumpToRotation(math.pi / 2);
    await tester.pump();
    controller.reset();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100)); // mid-flight
    // A Matrix4Tween would dip toward ~0.71× here.
    expect(controller.scale, closeTo(1.0, 0.001));
    await tester.pumpAndSettle();
    expect(controller.rotation, closeTo(0.0, 1e-3));
    expect(controller.scale, closeTo(1.0, 1e-3));
  });

  testWidgets('a pinch with a horizontal first-finger drift zooms instead '
      'of swiping the page', (tester) async {
    final events = <ViewfinderScaleState>[];
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 3,
              controller: controller,
              onScaleStateChanged: (_, s) => events.add(s),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // First finger drifts along the pager axis (under its 18-px slop),
    // the second lands, then both spread. Without the two-finger claim
    // the pager's drag wins off the continuing drift, because the
    // scale recognizer's own acceptance tracks the finger AVERAGE
    // against the larger pan-slop.
    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final p1 = await tester.startGesture(center - const Offset(20, 0));
    await p1.moveBy(const Offset(12, 0));
    await tester.pump(const Duration(milliseconds: 30));
    final p2 = await tester.startGesture(center + const Offset(20, 0));
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await p1.moveBy(const Offset(-25, 0));
      await p2.moveBy(const Offset(25, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await p1.up();
    await p2.up();
    await tester.pumpAndSettle();

    expect(events, contains(ViewfinderScaleState.zoomed));
    expect(controller.currentIndex, 0);
  });

  testWidgets('a motionless two-finger touch fires no scale callbacks and '
      'keeps taps alive', (tester) async {
    var scaleStarts = 0;
    var taps = 0;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: ViewfinderImage(
              image: memoryImage(),
              onScaleStart: (_) => scaleStarts++,
              onTap: () => taps++,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(ZoomableViewport));
    final p1 = await tester.startGesture(center - const Offset(20, 0));
    final p2 = await tester.startGesture(center + const Offset(20, 0));
    await tester.pump(const Duration(milliseconds: 50));
    await p1.up();
    await p2.up();
    await tester.pumpAndSettle();
    expect(scaleStarts, 0);

    // A plain single tap still works afterwards. Let the double-tap
    // window from the two-finger release close first, and again after
    // the tap so it resolves as a single tap. (The motionless touch
    // itself may resolve as one tap — pre-existing arena behavior.)
    await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 50));
    final tapsBefore = taps;
    await tester.tapAt(center);
    await tester.pump(kDoubleTapTimeout);
    await tester.pump();
    expect(taps, tapsBefore + 1);
  });

  testWidgets('a pinch with a slight first-finger drift zooms instead of '
      'dragging the dismissible', (tester) async {
    final events = <ViewfinderScaleState>[];
    var dismissed = 0;
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 2,
              dismiss: ViewfinderDismiss(onDismiss: () => dismissed++),
              onScaleStateChanged: (_, s) => events.add(s),
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    // Android-style pinch: the first finger lands and drifts a little
    // before the second finger arrives, then both spread. The dismiss
    // recognizer must not claim the drift.
    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final p1 = await tester.startGesture(center - const Offset(20, 0));
    await p1.moveBy(const Offset(0, 12)); // below touch slop
    await tester.pump(const Duration(milliseconds: 30));
    final p2 = await tester.startGesture(center + const Offset(20, 0));
    await tester.pump();
    await p1.moveBy(const Offset(-50, -10));
    await p2.moveBy(const Offset(50, 10));
    await tester.pump();
    await p1.up();
    await p2.up();
    await tester.pumpAndSettle();

    expect(events, contains(ViewfinderScaleState.zoomed));
    expect(dismissed, 0);
    // The page was not left translated by a stolen drag.
    final dismissible = tester.widget<Transform>(
      find.descendant(
        of: find.byType(ViewfinderDismissible),
        matching: find.byType(Transform).first,
      ),
    );
    expect(dismissible.transform.getTranslation().y, closeTo(0, 0.5));
  });

  testWidgets('dismiss drag springs back when disabled mid-drag', (
    tester,
  ) async {
    final enabled = ValueNotifier<bool>(true);
    addTearDown(enabled.dispose);
    await tester.pumpWidget(
      TestApp(
        home: ValueListenableBuilder<bool>(
          valueListenable: enabled,
          builder: (context, isEnabled, _) => ViewfinderDismissible(
            config: ViewfinderDismiss(onDismiss: () {}),
            confirm: () async => true,
            isConfirming: () => false,
            enabled: isEnabled,
            child: const ColoredBox(color: Color(0xFF000000)),
          ),
        ),
      ),
    );

    final p = await tester.startGesture(const Offset(400, 300));
    for (var i = 0; i < 4; i++) {
      await p.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // Disabling tears down the recognizer without firing onEnd; the
    // widget must spring back on its own.
    enabled.value = false;
    await tester.pump();
    await p.up();
    await tester.pumpAndSettle();

    final transform = tester.widget<Transform>(
      find.descendant(
        of: find.byType(ViewfinderDismissible),
        matching: find.byType(Transform),
      ),
    );
    expect(transform.transform.getTranslation().y, closeTo(0, 0.5));
  });

  testWidgets('Viewfinder.images forwards onLongPressStart with the index', (
    tester,
  ) async {
    final pressed = <int>[];
    final controller = ViewfinderController(initialIndex: 1);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder.images(
            [memoryImage('a'), memoryImage('b'), memoryImage('c')],
            controller: controller,
            onLongPressStart: (i, details) => pressed.add(i),
          ),
        ),
      ),
    );
    await settleImages(tester);
    await tester.longPressAt(
      tester.getCenter(find.byType(ZoomableViewport).first),
    );
    await tester.pumpAndSettle();
    // The current page is index 1, so that — not a hard-coded 0 — is what
    // the gallery must forward.
    expect(pressed, [1]);
  });

  testWidgets('Viewfinder.images: onSecondaryTapUp receives the page index', (
    tester,
  ) async {
    final tapped = <int>[];
    final controller = ViewfinderController(initialIndex: 1);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder.images(
            [memoryImage('a'), memoryImage('b'), memoryImage('c')],
            controller: controller,
            onSecondaryTapUp: (i, _) => tapped.add(i),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final gesture = await tester.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tapped, [1]);
  });

  // -------------------------------------------------------------------
  // Matrix helpers
  // -------------------------------------------------------------------

  test('splitScrollDelta splits along/cross per axis', () {
    expect(splitScrollDelta(const Offset(3, 5), Axis.horizontal), (
      along: 3.0,
      cross: 5.0,
    ));
    expect(splitScrollDelta(const Offset(3, 5), Axis.vertical), (
      along: 5.0,
      cross: 3.0,
    ));
  });

  // -------------------------------------------------------------------
  // Hero cross-fit shuttle: per-fit painted rect
  // -------------------------------------------------------------------

  Widget wrapShuttle(Widget child) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: Center(child: SizedBox(width: 200, height: 100, child: child)),
    ),
  );

  testWidgets('cross-fit shuttle computes a painted rect for every BoxFit', (
    tester,
  ) async {
    Future<void> pumpFits(BoxFit thumbnailFit, BoxFit viewerFit) async {
      await tester.pumpWidget(
        wrapShuttle(
          HeroCrossFitShuttle(
            image: memoryImage('rectfor'),
            viewerFit: viewerFit,
            thumbnailFit: thumbnailFit,
            animation: const AlwaysStoppedAnimation<double>(0.5),
            direction: HeroFlightDirection.push,
            filterQuality: FilterQuality.low,
          ),
        ),
      );
      // The sync provider reports its size on the first listener tick, so a
      // single pump reflects it — no real-async settle needed.
      await tester.pump();
      expect(tester.takeException(), isNull);
      // Each fit must yield a well-formed painted rect — no NaN/∞ leaking
      // from a degenerate fit scale into the lerped flight rect.
      final rect = tester.getRect(find.byType(Image));
      expect(rect.isFinite, isTrue);
      expect(rect.isEmpty, isFalse);
    }

    // A push flight reads `thumbnailFit` and `viewerFit`, so two fits land
    // per pump — cover the cases the contain/cover flights miss.
    await pumpFits(BoxFit.fitWidth, BoxFit.fitHeight);
    await pumpFits(BoxFit.none, BoxFit.scaleDown);
    await pumpFits(BoxFit.fill, BoxFit.contain);
  });

  testWidgets('cross-fit shuttle paints the viewer fit until the image '
      'resolves its size', (tester) async {
    final image = DeferredImageProvider();
    await tester.pumpWidget(
      wrapShuttle(
        HeroCrossFitShuttle(
          image: image,
          viewerFit: BoxFit.fitWidth,
          thumbnailFit: BoxFit.cover,
          animation: const AlwaysStoppedAnimation<double>(0),
          direction: HeroFlightDirection.push,
          filterQuality: FilterQuality.low,
        ),
      ),
    );
    await tester.pump();

    // Pre-resolution: no intrinsic size yet, so the lerped rect can't be
    // built — fall back to the viewer's own fit.
    expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.fitWidth);

    await tester.runAsync(() async {
      image.resolveNow();
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();

    // Resolved: the lerped rect carries the fit scale, painted with `fill`.
    expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.fill);
  });

  // -------------------------------------------------------------------
  // Vertical thumbnail strip auto-scroll
  // -------------------------------------------------------------------

  for (final reverse in [false, true]) {
    testWidgets('vertical thumbnail strip scrolls the selected tile into '
        'view on first render (reverse: $reverse)', (tester) async {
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
                reverse: reverse,
                thumbnails: ViewfinderThumbnails.custom(
                  position: ViewfinderThumbnailPosition.left,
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

      // The selected tile scrolled into view; tile 0 sits off the far end.
      expect(find.text('t29'), findsOneWidget);
      expect(find.text('t0'), findsNothing);
    });
  }

  // -------------------------------------------------------------------
  // Chrome overlays clear a top / left / right thumbnail strip
  // -------------------------------------------------------------------

  for (final position in [
    ViewfinderThumbnailPosition.top,
    ViewfinderThumbnailPosition.left,
    ViewfinderThumbnailPosition.right,
  ]) {
    testWidgets('chrome overlays clear a ${position.name} thumbnail strip', (
      tester,
    ) async {
      const overlayKey = Key('chrome-overlay');
      final thumbs = ViewfinderThumbnails(position: position, safeArea: false);
      final overlay = switch (position) {
        ViewfinderThumbnailPosition.top => const Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SizedBox(key: overlayKey, height: 40),
        ),
        ViewfinderThumbnailPosition.left => const Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: SizedBox(key: overlayKey, width: 40),
        ),
        _ => const Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          child: SizedBox(key: overlayKey, width: 40),
        ),
      };
      await tester.pumpWidget(
        TestApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(800, 600)),
            child: Viewfinder(
              itemCount: 2,
              thumbnails: thumbs,
              chromeOverlays: [overlay],
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      );
      await settleImages(tester);

      final rect = tester.getRect(find.byKey(overlayKey));
      switch (position) {
        case ViewfinderThumbnailPosition.top:
          expect(rect.top, closeTo(thumbs.crossExtent, 0.1));
        case ViewfinderThumbnailPosition.left:
          expect(rect.left, closeTo(thumbs.crossExtent, 0.1));
        default:
          expect(rect.right, closeTo(800 - thumbs.crossExtent, 0.1));
      }
    });
  }

  // -------------------------------------------------------------------
  // System UI re-sync on a runtime immersiveSystemUi toggle
  // -------------------------------------------------------------------

  testWidgets('toggling immersiveSystemUi at runtime re-attaches the system '
      'UI sync', (tester) async {
    final modes = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
          modes.add(call.arguments as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final immersive = ValueNotifier<bool>(false);
    addTearDown(immersive.dispose);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: immersive,
            builder: (context, isImmersive, _) => Viewfinder(
              itemCount: 1,
              immersiveSystemUi: isImmersive,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
    modes.clear();

    immersive.value = true;
    await tester.pumpAndSettle();
    // Re-attaching drives exactly one fresh system-UI call; with no chrome
    // visible the gallery goes immersive — and takes no detour through
    // edge-to-edge on the way.
    expect(modes, ['SystemUiMode.immersiveSticky']);
  });

  // -------------------------------------------------------------------
  // Navigation issued before layout
  // -------------------------------------------------------------------

  testWidgets('a navigation issued before layout reports its page change '
      'at once', (tester) async {
    final controller = ViewfinderController();
    final changes = <int>[];
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Viewfinder(
            itemCount: 4,
            controller: controller,
            onPageChanged: changes.add,
            itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
          ),
        ),
      ),
      phase: EnginePhase.build,
    );
    // The pager applies the page at its layout and reports nothing for
    // it, so the gallery records the change itself.
    controller.jumpTo(2);
    expect(controller.currentIndex, 2);
    expect(changes, [2]);
    await settleImages(tester);
    expect(changes, [2]);
  });

  // -------------------------------------------------------------------
  // Wheel paging: direction reversal and inertia-cancel
  // -------------------------------------------------------------------

  testWidgets('mouseWheelBehavior.paging: a sub-threshold reversal resets the '
      'accumulator', (tester) async {
    final controller = ViewfinderController(initialIndex: 2);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 5,
              controller: controller,
              mouseWheelBehavior: ViewfinderMouseWheelBehavior.paging,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(ZoomableViewport).first);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(center);
    // 24 px one way then 24 px back: each is below the 60-px page
    // threshold, and the reversal zeroes the accumulator between them, so
    // the page holds.
    await tester.sendEventToBinding(pointer.scroll(const Offset(24, 0)));
    await tester.pump();
    await tester.sendEventToBinding(pointer.scroll(const Offset(-24, 0)));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 2);
  });

  testWidgets('mouseWheelBehavior.paging: wheel paging survives a '
      'scroll-inertia-cancel', (tester) async {
    final controller = ViewfinderController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: Viewfinder(
              itemCount: 5,
              controller: controller,
              mouseWheelBehavior: ViewfinderMouseWheelBehavior.paging,
              itemBuilder: (_, _) => ViewfinderItem(image: memoryImage()),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    final center = tester.getCenter(find.byType(Viewfinder));
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(center);
    await tester.sendEventToBinding(pointer.scroll(const Offset(120, 0)));
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 1);

    // The platform reports the momentum gesture ended (the user re-touched
    // the trackpad). The handler resets its wheel bookkeeping; a corrupt
    // reset would wedge later paging — so the next notch must still turn.
    await tester.sendEventToBinding(
      PointerScrollInertiaCancelEvent(position: center),
    );
    await tester.pump();
    await tester.sendEventToBinding(pointer.scroll(const Offset(120, 0)));
    await tester.pumpAndSettle();
    expect(controller.currentIndex, 2);
  });

  // -------------------------------------------------------------------
  // ViewfinderImage: external write, empty viewport, pre-layout scale
  // -------------------------------------------------------------------

  testWidgets('an external pinch cancels an in-flight programmatic zoom', (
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
              maxScale: 8,
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);

    controller.animateToScale(4.0);
    await tester.pump(); // ticker registers at the start value
    await tester.pump(const Duration(milliseconds: 50)); // mid-flight, zoomed
    final midScale = controller.scale;
    expect(midScale, greaterThan(1.0));
    expect(midScale, lessThan(4.0));

    // A live pinch writes the transform from outside the animation; the
    // in-flight tween must yield rather than fight it every frame.
    final center = tester.getCenter(find.byType(ZoomableViewport));
    final a = await tester.startGesture(
      center - const Offset(60, 0),
      pointer: 1,
    );
    final b = await tester.startGesture(
      center + const Offset(60, 0),
      pointer: 2,
    );
    await tester.pump();
    await a.moveBy(const Offset(30, 0)); // pinch inward → shrink
    await b.moveBy(const Offset(-30, 0));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pumpAndSettle();

    // The tween toward 4.0 was abandoned the instant the pinch wrote: had
    // it kept running it would have climbed past midScale toward 4.0, but
    // the shrinking pinch took over, so the settled scale sits below it.
    expect(controller.scale, lessThan(midScale));
  });

  testWidgets('controller reads report all-free while the viewport is empty', (
    tester,
  ) async {
    final controller = ViewfinderImageController();
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: Center(
            child: SizedBox(
              width: 0,
              height: 0,
              child: ViewfinderImage(
                image: memoryImage(),
                controller: controller,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // No laid-out viewport yet: every direction reads as free to swipe.
    expect(controller.contentFits, isTrue);
    expect(controller.canSwipeToward(AxisDirection.left), isTrue);
    expect(controller.canSwipeToward(AxisDirection.up), isTrue);
  });

  testWidgets('scale requested before the first layout applies once laid out', (
    tester,
  ) async {
    final controller = ViewfinderImageController();
    final collapsed = ValueNotifier<bool>(true);
    addTearDown(collapsed.dispose);
    await tester.pumpWidget(
      TestApp(
        home: TestScaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: collapsed,
            builder: (context, isCollapsed, _) => SizedBox(
              width: isCollapsed ? 0 : 400,
              height: isCollapsed ? 0 : 400,
              child: ViewfinderImage(
                image: memoryImage(),
                controller: controller,
                maxScale: 5,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Zero-sized viewport: no center to scale around, so the call defers.
    controller.jumpToScale(2.0);
    await tester.pump();

    collapsed.value = false;
    await settleImages(tester);
    expect(controller.scale, closeTo(2.0, 0.01));
  });
}
