import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewfinder/src/internal/cover_resize_image.dart';
import 'package:viewfinder/viewfinder.dart';

import 'app_support.dart';
import 'image_support.dart';

// Tests for `ViewfinderItem.pageFrameBuilder` (per-page widgets that
// slide with the page but do not zoom or pan) and the public thumbnail
// tile parts (`ViewfinderThumbnailTile`, `ViewfinderThumbnailImage`).

const _overlayKey = Key('overlay');
const _childSlotKey = Key('child-slot');

/// A frame with a full-page overlay above the page's viewer. The
/// overlay is hit-testable (a `ColoredBox`) unless [ignorePointer].
Widget _overlayFrame(
  BuildContext context,
  Widget child, {
  bool ignorePointer = false,
}) {
  Widget overlay = const ColoredBox(
    key: _overlayKey,
    color: Color(0x80000000),
    child: SizedBox.expand(),
  );
  if (ignorePointer) overlay = IgnorePointer(child: overlay);
  return Stack(
    fit: StackFit.expand,
    children: [
      KeyedSubtree(key: _childSlotKey, child: child),
      overlay,
    ],
  );
}

ViewfinderItem _childItem(
  int index, {
  ViewfinderPageFrameBuilder? pageFrameBuilder,
  GestureLongPressCallback? onLongPress,
}) => ViewfinderItem.child(
  contentKey: index,
  pageFrameBuilder: pageFrameBuilder,
  onLongPress: onLongPress,
  child: SizedBox.expand(key: ValueKey('content-$index')),
);

Widget _app(Widget child) => TestApp(
  home: TestScaffold(body: SizedBox(width: 400, height: 300, child: child)),
);

/// Page viewers: `ViewfinderImage` is built as one of its variant
/// subclasses, so match by type test rather than exact runtime type.
Finder _viewer() => find.byWidgetPredicate((w) => w is ViewfinderImage);

/// The image controller of the viewer matching [finder] (default: the
/// first page's).
ViewfinderImageController _imageController(
  WidgetTester tester, [
  Finder? finder,
]) => tester.widget<ViewfinderImage>(finder ?? _viewer().first).controller!;

Future<void> _doubleTap(WidgetTester tester, Offset at) async {
  await tester.tapAt(at);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tapAt(at);
  await tester.pumpAndSettle();
}

Future<void> _pinchOut(WidgetTester tester, Offset center) async {
  final a = await tester.startGesture(center - const Offset(20, 0));
  final b = await tester.startGesture(center + const Offset(20, 0), pointer: 2);
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await a.moveBy(const Offset(-10, 0));
    await b.moveBy(const Offset(10, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await a.up();
  await b.up();
  await tester.pumpAndSettle();
}

/// A frame whose "cover" button covers the photo and resets the page's
/// zoom through `Viewfinder.pageOf` — no state in the parent.
class _ResettingBarrier extends StatefulWidget {
  const _ResettingBarrier({required this.child});

  final Widget child;

  @override
  State<_ResettingBarrier> createState() => _ResettingBarrierState();
}

class _ResettingBarrierState extends State<_ResettingBarrier> {
  bool shown = false;

  void _show() {
    setState(() => shown = true);
    Viewfinder.pageOf(context).imageController.reset();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      AbsorbPointer(absorbing: shown, child: widget.child),
      if (!shown)
        Align(
          alignment: Alignment.topLeft,
          child: GestureDetector(
            key: const Key('cover'),
            behavior: HitTestBehavior.opaque,
            onTap: _show,
            child: const SizedBox.square(dimension: 40),
          ),
        ),
    ],
  );
}

/// A frame whose state ("revealed") survives rebuilds; tapping its
/// button reveals it.
class _RevealFrame extends StatefulWidget {
  const _RevealFrame({required this.child});

  final Widget child;

  @override
  State<_RevealFrame> createState() => _RevealFrameState();
}

class _RevealFrameState extends State<_RevealFrame> {
  bool revealed = false;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      if (!revealed)
        Center(
          child: GestureDetector(
            onTap: () => setState(() => revealed = true),
            child: const SizedBox(
              key: Key('reveal'),
              width: 80,
              height: 40,
              child: ColoredBox(color: Color(0xFFFFFFFF)),
            ),
          ),
        ),
    ],
  );
}

/// Inner provider for the cover-decode test: calls the decode callback
/// it is handed, so the test sees the target-size callback the wrapper
/// passes down.
@immutable
class _DecodeProbe extends ImageProvider<_DecodeProbe> {
  const _DecodeProbe(this.buffer, this.onDecode);

  final ui.ImmutableBuffer buffer;
  final void Function(ImageDecoderCallback decode) onDecode;

  @override
  Future<_DecodeProbe> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _DecodeProbe key,
    ImageDecoderCallback decode,
  ) {
    onDecode(decode);
    return OneFrameImageStreamCompleter(
      Future<ImageInfo>.value(ImageInfo(image: _probeImage.clone())),
    );
  }
}

late ui.Image _probeImage;

/// Provider whose key resolves asynchronously, or fails when [fail].
@immutable
class _AsyncKeyImage extends ImageProvider<String> {
  const _AsyncKeyImage(this.tag, {this.fail = false});

  final String tag;
  final bool fail;

  @override
  Future<String> obtainKey(ImageConfiguration configuration) => fail
      ? Future<String>.error(StateError('no key'))
      : Future<String>.value(tag);

  @override
  ImageStreamCompleter loadImage(String key, ImageDecoderCallback decode) =>
      throw UnimplementedError();
}

/// Provider that implements only the deprecated `loadBuffer`, decoding
/// [bytes] with the callback it is handed.
@immutable
class _BufferOnlyImage extends ImageProvider<_BufferOnlyImage> {
  const _BufferOnlyImage(this.bytes);

  final Uint8List bytes;

  @override
  Future<_BufferOnlyImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  // The deprecated entry point is the subject of the test.
  // ignore: deprecated_member_use
  ImageStreamCompleter loadBuffer(
    _BufferOnlyImage key,
    // ignore: deprecated_member_use
    DecoderBufferCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: ui.ImmutableBuffer.fromUint8List(bytes).then(decode),
    scale: 1,
  );
}

/// Provider whose load fails.
@immutable
class _FailingLoadImage extends ImageProvider<_FailingLoadImage> {
  const _FailingLoadImage();

  @override
  Future<_FailingLoadImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _FailingLoadImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    Future<ImageInfo>.error(StateError('load failed')),
  );
}

void main() {
  late ui.ImmutableBuffer buffer;

  setUpAll(() async {
    await prepareTestImage();
    _probeImage = await createTestImage(width: 1, height: 1);
    buffer = await ui.ImmutableBuffer.fromUint8List(Uint8List(4));
  });

  // -------------------------------------------------------------------
  // Layout
  // -------------------------------------------------------------------

  group('ViewfinderItem.pageFrameBuilder layout', () {
    testWidgets('frames only the pages whose item has one, with the '
        "page viewport's constraints", (tester) async {
      final constraints = <int, BoxConstraints>{};
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 3,
            itemBuilder: (_, i) => _childItem(
              i,
              pageFrameBuilder: i == 1
                  ? null
                  : (context, child) => LayoutBuilder(
                      builder: (context, c) {
                        constraints[i] = c;
                        return child;
                      },
                    ),
            ),
          ),
        ),
      );
      expect(constraints.keys, isNot(contains(1)));
      expect(constraints[0], BoxConstraints.tight(const Size(400, 300)));
      // The pager builds the next page ahead; it is unframed.
      expect(
        find.byKey(const ValueKey('content-1'), skipOffstage: false),
        findsOneWidget,
      );
    });

    testWidgets('pageSpacing stays outside the frame', (tester) async {
      BoxConstraints? constraints;
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 2,
            pageSpacing: 20,
            itemBuilder: (_, i) => _childItem(
              i,
              pageFrameBuilder: (context, child) => LayoutBuilder(
                builder: (context, c) {
                  if (i == 0) constraints = c;
                  return child;
                },
              ),
            ),
          ),
        ),
      );
      expect(constraints, BoxConstraints.tight(const Size(380, 300)));
    });

    testWidgets('zooming the page leaves the frame where it is', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 1,
            itemBuilder: (_, i) => _childItem(
              i,
              pageFrameBuilder: (context, child) =>
                  _overlayFrame(context, child, ignorePointer: true),
            ),
          ),
        ),
      );
      final overlayBefore = tester.getRect(find.byKey(_overlayKey));
      final contentBefore = tester.getRect(
        find.byKey(const ValueKey('content-0')),
      );

      _imageController(tester).animateToScale(3);
      await tester.pumpAndSettle();

      expect(tester.getRect(find.byKey(_overlayKey)), overlayBefore);
      final contentAfter = tester.getRect(
        find.byKey(const ValueKey('content-0')),
      );
      expect(contentAfter.width, closeTo(contentBefore.width * 3, 0.5));
    });

    testWidgets('the Hero sits inside the frame child, so only the photo '
        'flies', (tester) async {
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 1,
            itemBuilder: (_, _) => ViewfinderItem(
              image: memoryImage(),
              hero: const ViewfinderHero('photo'),
              pageFrameBuilder: _overlayFrame,
            ),
          ),
        ),
      );
      await settleImages(tester);
      expect(
        find.descendant(
          of: find.byKey(_childSlotKey),
          matching: find.byType(Hero),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(_overlayKey),
          matching: find.byType(Hero),
        ),
        findsNothing,
      );
    });

    testWidgets('a framed page flies its photo in on push and back on pop', (
      tester,
    ) async {
      final navigator = GlobalKey<NavigatorState>();
      const shuttle = Key('shuttle');
      await tester.pumpWidget(
        TestApp(
          navigatorKey: navigator,
          home: const Align(
            alignment: Alignment.topLeft,
            child: Hero(tag: 'photo', child: SizedBox.square(dimension: 40)),
          ),
        ),
      );
      unawaited(
        navigator.currentState!.push(
          TestPageRoute<void>(
            builder: (_) => Viewfinder(
              itemCount: 1,
              itemBuilder: (_, _) => ViewfinderItem(
                image: memoryImage(),
                hero: ViewfinderHero(
                  'photo',
                  flightShuttleBuilder: (_, _, _, _, _) =>
                      const SizedBox(key: shuttle),
                ),
                pageFrameBuilder: _overlayFrame,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(shuttle), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(_overlayKey), findsOneWidget);

      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(shuttle), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(Viewfinder), findsNothing);
    });
  });

  // -------------------------------------------------------------------
  // Gestures
  // -------------------------------------------------------------------

  group('ViewfinderItem.pageFrameBuilder gestures', () {
    Future<void> pumpGallery(
      WidgetTester tester, {
      required bool ignorePointer,
    }) => tester.pumpWidget(
      _app(
        Viewfinder(
          itemCount: 1,
          itemBuilder: (_, i) => _childItem(
            i,
            pageFrameBuilder: (context, child) =>
                _overlayFrame(context, child, ignorePointer: ignorePointer),
          ),
        ),
      ),
    );

    testWidgets('an opaque overlay blocks double-tap zoom', (tester) async {
      await pumpGallery(tester, ignorePointer: false);
      await _doubleTap(tester, tester.getCenter(find.byKey(_overlayKey)));
      expect(_imageController(tester).scaleState, ViewfinderScaleState.initial);
    });

    testWidgets('an IgnorePointer overlay lets double-tap zoom through', (
      tester,
    ) async {
      await pumpGallery(tester, ignorePointer: true);
      await _doubleTap(tester, tester.getCenter(find.byKey(_overlayKey)));
      expect(_imageController(tester).scaleState, ViewfinderScaleState.zoomed);
    });

    testWidgets('an opaque overlay blocks pinch zoom; IgnorePointer does '
        'not', (tester) async {
      await pumpGallery(tester, ignorePointer: false);
      await _pinchOut(tester, tester.getCenter(find.byKey(_overlayKey)));
      expect(_imageController(tester).scaleState, ViewfinderScaleState.initial);

      await pumpGallery(tester, ignorePointer: true);
      await _pinchOut(tester, tester.getCenter(find.byKey(_overlayKey)));
      expect(_imageController(tester).scaleState, ViewfinderScaleState.zoomed);
    });

    testWidgets("an opaque overlay blocks the item's onLongPress; "
        'IgnorePointer does not', (tester) async {
      var longPresses = 0;
      Future<void> pump({required bool ignorePointer}) => tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 1,
            itemBuilder: (_, i) => _childItem(
              i,
              onLongPress: () => longPresses++,
              pageFrameBuilder: (context, child) =>
                  _overlayFrame(context, child, ignorePointer: ignorePointer),
            ),
          ),
        ),
      );
      await pump(ignorePointer: false);
      await tester.longPressAt(tester.getCenter(find.byKey(_overlayKey)));
      await tester.pumpAndSettle();
      expect(longPresses, 0);

      await pump(ignorePointer: true);
      await tester.longPressAt(tester.getCenter(find.byKey(_overlayKey)));
      await tester.pumpAndSettle();
      expect(longPresses, 1);
    });

    testWidgets('a swipe that starts on an opaque overlay still changes '
        'page', (tester) async {
      final controller = ViewfinderController();
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 3,
            controller: controller,
            itemBuilder: (_, i) =>
                _childItem(i, pageFrameBuilder: _overlayFrame),
          ),
        ),
      );
      await tester.dragFrom(const Offset(300, 150), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 1);
    });

    testWidgets('drag-to-dismiss still works from an opaque overlay', (
      tester,
    ) async {
      var dismissed = 0;
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 1,
            dismiss: ViewfinderDismiss(
              onDismiss: () => dismissed++,
              threshold: 0.1,
            ),
            itemBuilder: (_, i) =>
                _childItem(i, pageFrameBuilder: _overlayFrame),
          ),
        ),
      );
      await tester.dragFrom(const Offset(200, 100), const Offset(0, 250));
      await tester.pumpAndSettle();
      expect(dismissed, 1);
    });

    testWidgets('over an opaque overlay a tap toggles the chrome at once, '
        'and a double-tap toggles it twice', (tester) async {
      final chrome = ViewfinderChromeController(autoHideAfter: null);
      addTearDown(chrome.dispose);
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 1,
            chromeController: chrome,
            itemBuilder: (_, i) =>
                _childItem(i, pageFrameBuilder: _overlayFrame),
          ),
        ),
      );
      final center = tester.getCenter(find.byKey(_overlayKey));
      expect(chrome.visible, isTrue);

      // No double-tap recognizer competes, so the tap needs no wait.
      await tester.tapAt(center);
      await tester.pump();
      expect(chrome.visible, isFalse);

      await _doubleTap(tester, center);
      expect(chrome.visible, isFalse, reason: 'toggled twice');
      expect(_imageController(tester).scaleState, ViewfinderScaleState.initial);
    });

    group('mouse wheel over an opaque overlay', () {
      Future<PageController> pumpWheelGallery(
        WidgetTester tester,
        ViewfinderController controller, {
        required ViewfinderMouseWheelBehavior behavior,
        bool ignorePointer = false,
      }) async {
        await tester.pumpWidget(
          _app(
            Viewfinder(
              itemCount: 3,
              controller: controller,
              mouseWheelBehavior: behavior,
              itemBuilder: (_, i) => _childItem(
                i,
                pageFrameBuilder: (context, child) =>
                    _overlayFrame(context, child, ignorePointer: ignorePointer),
              ),
            ),
          ),
        );
        return tester.widget<PageView>(find.byType(PageView)).controller!;
      }

      Future<void> scroll(WidgetTester tester, Offset delta) async {
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          pointer.hover(tester.getCenter(find.byKey(_overlayKey).first)),
        );
        await tester.sendEventToBinding(pointer.scroll(delta));
      }

      testWidgets('zoom mode: neither zooms nor scrolls the pager', (
        tester,
      ) async {
        final controller = ViewfinderController();
        final pager = await pumpWheelGallery(
          tester,
          controller,
          behavior: ViewfinderMouseWheelBehavior.zoom,
        );
        await scroll(tester, const Offset(120, -120));
        await tester.pump();
        expect(pager.page, 0);
        await tester.pumpAndSettle();
        expect(controller.currentIndex, 0);
        expect(
          _imageController(tester).scaleState,
          ViewfinderScaleState.initial,
        );
      });

      testWidgets('zoom mode: through an IgnorePointer overlay the wheel '
          'reaches the viewer, and the pager scrolls as without a frame', (
        tester,
      ) async {
        final controller = ViewfinderController();
        final pager = await pumpWheelGallery(
          tester,
          controller,
          behavior: ViewfinderMouseWheelBehavior.zoom,
          ignorePointer: true,
        );
        // A fitting photo does not take a horizontal scroll.
        await scroll(tester, const Offset(120, 0));
        await tester.pump();
        expect(pager.page, greaterThan(0));
        await tester.pumpAndSettle();
        // A vertical scroll zooms it.
        await scroll(tester, const Offset(0, -120));
        await tester.pumpAndSettle();
        expect(
          _imageController(tester).scaleState,
          ViewfinderScaleState.zoomed,
        );
      });

      testWidgets('paging mode: still turns the page', (tester) async {
        final controller = ViewfinderController();
        await pumpWheelGallery(
          tester,
          controller,
          behavior: ViewfinderMouseWheelBehavior.paging,
        );
        await scroll(tester, const Offset(120, 0));
        await tester.pumpAndSettle();
        expect(controller.currentIndex, 1);
      });
    });

    testWidgets("an overlay's own onTap wins over the chrome tap", (
      tester,
    ) async {
      final chrome = ViewfinderChromeController(autoHideAfter: null);
      addTearDown(chrome.dispose);
      var taps = 0;
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 1,
            chromeController: chrome,
            itemBuilder: (_, i) => _childItem(
              i,
              pageFrameBuilder: (context, child) => Stack(
                fit: StackFit.expand,
                children: [
                  child,
                  GestureDetector(
                    key: _overlayKey,
                    onTap: () => taps++,
                    child: const ColoredBox(color: Color(0x80000000)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(_overlayKey));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(chrome.visible, isTrue);
    });

    testWidgets("an opaque overlay blocks the item's onSecondaryTapUp; "
        'IgnorePointer does not', (tester) async {
      var secondaryTaps = 0;
      Future<void> rightClick({required bool ignorePointer}) async {
        await tester.pumpWidget(
          _app(
            Viewfinder(
              itemCount: 1,
              itemBuilder: (_, i) => ViewfinderItem.child(
                contentKey: i,
                onSecondaryTapUp: (_) => secondaryTaps++,
                pageFrameBuilder: (context, child) =>
                    _overlayFrame(context, child, ignorePointer: ignorePointer),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
        await tester.tapAt(
          tester.getCenter(find.byKey(_overlayKey)),
          buttons: kSecondaryMouseButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
      }

      await rightClick(ignorePointer: false);
      expect(secondaryTaps, 0);
      await rightClick(ignorePointer: true);
      expect(secondaryTaps, 1);
    });

    testWidgets('a page zoomed before a blocking overlay appears stays '
        'swipe-locked until its zoom is reset', (tester) async {
      final controller = ViewfinderController();
      final framed = ValueNotifier<bool>(false);
      addTearDown(framed.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<bool>(
            valueListenable: framed,
            builder: (context, isFramed, _) => Viewfinder(
              itemCount: 3,
              controller: controller,
              itemBuilder: (_, i) => _childItem(
                i,
                pageFrameBuilder: isFramed ? _overlayFrame : null,
              ),
            ),
          ),
        ),
      );
      _imageController(tester).animateToScale(3);
      await tester.pumpAndSettle();
      framed.value = true;
      await tester.pump();

      await tester.dragFrom(const Offset(300, 150), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 0);

      expect(controller.resetCurrentImage(), isTrue);
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(300, 150), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(controller.currentIndex, 1);
    });

    testWidgets('a photo that overflows at its initialScale stays locked '
        'under a blocking overlay; a fitting initialScale while blocked '
        'frees swiping and dismissing', (tester) async {
      final controller = ViewfinderController();
      var dismissed = 0;
      final fitWhileBlocked = ValueNotifier<bool>(false);
      addTearDown(fitWhileBlocked.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<bool>(
            valueListenable: fitWhileBlocked,
            builder: (context, fit, _) => Viewfinder(
              itemCount: 3,
              controller: controller,
              dismiss: ViewfinderDismiss(
                onDismiss: () {},
                // Declines, so the gallery stays for the swipe below.
                confirmDismiss: () async {
                  dismissed++;
                  return false;
                },
                threshold: 0.1,
              ),
              itemBuilder: (_, i) => ViewfinderItem.child(
                contentKey: i,
                initialScale: fit
                    ? const ViewfinderInitialScale.contain()
                    : const ViewfinderInitialScale.contain(2),
                pageFrameBuilder: _overlayFrame,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> swipe() async {
        await tester.dragFrom(const Offset(300, 150), const Offset(-300, 0));
        await tester.pumpAndSettle();
      }

      Future<void> pullDown() async {
        await tester.dragFrom(const Offset(200, 100), const Offset(0, 250));
        await tester.pumpAndSettle();
      }

      await swipe();
      await pullDown();
      expect(controller.currentIndex, 0);
      expect(dismissed, 0);
      // resetCurrentImage cannot help: the page is at its initial scale.
      expect(controller.resetCurrentImage(), isFalse);

      fitWhileBlocked.value = true;
      await tester.pumpAndSettle();
      await pullDown();
      expect(dismissed, 1);
      await swipe();
      expect(controller.currentIndex, 1);
    });
  });

  // -------------------------------------------------------------------
  // State
  // -------------------------------------------------------------------

  group('ViewfinderItem.pageFrameBuilder state', () {
    testWidgets('adding and removing the frame keeps the viewer and its '
        'zoom', (tester) async {
      final framed = ValueNotifier<bool>(false);
      addTearDown(framed.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<bool>(
            valueListenable: framed,
            builder: (context, isFramed, _) => Viewfinder(
              itemCount: 2,
              itemBuilder: (_, i) => _childItem(
                i,
                pageFrameBuilder: isFramed ? _overlayFrame : null,
              ),
            ),
          ),
        ),
      );
      final viewer = _viewer().first;
      final state = tester.state(viewer);
      _imageController(tester, viewer).animateToScale(3);
      await tester.pumpAndSettle();

      framed.value = true;
      await tester.pump();
      expect(find.byKey(_overlayKey), findsWidgets);
      expect(identical(tester.state(viewer), state), isTrue);
      expect(
        _imageController(tester, viewer).scaleState,
        ViewfinderScaleState.zoomed,
      );

      framed.value = false;
      await tester.pump();
      expect(find.byKey(_overlayKey), findsNothing);
      expect(identical(tester.state(viewer), state), isTrue);
      expect(
        _imageController(tester, viewer).scaleState,
        ViewfinderScaleState.zoomed,
      );
    });

    testWidgets('changing the frame keeps the viewer', (tester) async {
      final wide = ValueNotifier<bool>(false);
      addTearDown(wide.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<bool>(
            valueListenable: wide,
            builder: (context, isWide, _) => Viewfinder(
              itemCount: 1,
              itemBuilder: (_, i) => _childItem(
                i,
                pageFrameBuilder: (context, child) => isWide
                    ? Column(children: [Expanded(child: child)])
                    : Padding(padding: const .all(8), child: child),
              ),
            ),
          ),
        ),
      );
      final state = tester.state(_viewer());
      wide.value = true;
      await tester.pump();
      expect(identical(tester.state(_viewer()), state), isTrue);
    });

    testWidgets('the frame follows the content: a reordered slot gets a '
        'fresh frame', (tester) async {
      final order = ValueNotifier<List<int>>([0, 1]);
      addTearDown(order.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<List<int>>(
            valueListenable: order,
            builder: (context, slots, _) => Viewfinder(
              itemCount: 2,
              itemBuilder: (_, i) => _childItem(
                slots[i],
                pageFrameBuilder: (context, child) =>
                    _RevealFrame(child: child),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('reveal')).first);
      await tester.pump();
      final revealed = find.descendant(
        of: find.byKey(ViewfinderKeys.page(0)),
        matching: find.byKey(const Key('reveal')),
      );
      expect(revealed, findsNothing);

      // Same slot, other content.
      order.value = [1, 0];
      await tester.pump();
      expect(revealed, findsOneWidget);

      // Unchanged content keeps its frame state.
      await tester.tap(revealed);
      await tester.pump();
      order.value = [1, 0];
      await tester.pump();
      expect(revealed, findsNothing);
    });

    testWidgets('a resize of a ResizeImage item keeps the frame, as it keeps '
        'the zoom', (tester) async {
      final width = ValueNotifier<int>(100);
      addTearDown(width.dispose);
      final photo = memoryImage('photo');
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<int>(
            valueListenable: width,
            builder: (context, decodeWidth, _) => Viewfinder(
              itemCount: 1,
              itemBuilder: (_, _) => ViewfinderItem(
                image: ResizeImage(photo, width: decodeWidth),
                pageFrameBuilder: (context, child) =>
                    _RevealFrame(child: child),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('reveal')));
      await tester.pump();
      _imageController(tester).animateToScale(3);
      await tester.pumpAndSettle();

      // The screen rotated: the app sizes its decode anew.
      width.value = 200;
      await tester.pump();
      expect(_imageController(tester).scaleState, ViewfinderScaleState.zoomed);
      expect(find.byKey(const Key('reveal')), findsNothing);
    });

    testWidgets('an AnimatedSwitcher over the child (not around it) '
        'animates the overlay without disturbing the viewer', (tester) async {
      final shown = ValueNotifier<bool>(false);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<bool>(
            valueListenable: shown,
            builder: (context, isShown, _) => Viewfinder(
              itemCount: 1,
              itemBuilder: (_, i) => _childItem(
                i,
                pageFrameBuilder: (context, child) => Stack(
                  fit: StackFit.expand,
                  children: [
                    child,
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: isShown
                          ? const ColoredBox(
                              key: _overlayKey,
                              color: Color(0x80000000),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final state = tester.state(_viewer());
      shown.value = true;
      await tester.pump(const Duration(milliseconds: 100));
      shown.value = false;
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(identical(tester.state(_viewer()), state), isTrue);
    });

    testWidgets('a looping two-page gallery with frames swipes without '
        'key clashes', (tester) async {
      final controller = ViewfinderController();
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 2,
            loop: true,
            controller: controller,
            itemBuilder: (_, i) =>
                _childItem(i, pageFrameBuilder: _overlayFrame),
          ),
        ),
      );
      for (var i = 0; i < 3; i++) {
        await tester.dragFrom(const Offset(300, 150), const Offset(-300, 0));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      expect(controller.currentIndex, 1);
    });

    testWidgets('keepAlivePages: toggling the frame keeps the viewer, on '
        'screen and kept alive off screen', (tester) async {
      final controller = ViewfinderController();
      final framed = ValueNotifier<bool>(false);
      addTearDown(framed.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<bool>(
            valueListenable: framed,
            builder: (context, isFramed, _) => Viewfinder(
              itemCount: 3,
              controller: controller,
              keepAlivePages: true,
              itemBuilder: (_, i) => _childItem(
                i,
                pageFrameBuilder: isFramed ? _overlayFrame : null,
              ),
            ),
          ),
        ),
      );
      final viewer = find.descendant(
        of: find.byKey(ViewfinderKeys.page(0), skipOffstage: false),
        matching: find.byWidgetPredicate(
          (w) => w is ViewfinderImage,
          skipOffstage: false,
        ),
        skipOffstage: false,
      );
      final state = tester.state(viewer);
      framed.value = true;
      await tester.pump();
      framed.value = false;
      await tester.pump();
      expect(identical(tester.state(viewer), state), isTrue);

      // Page 0 is now kept alive off screen while its frame toggles.
      controller.jumpTo(2);
      await tester.pumpAndSettle();
      expect(find.byKey(ViewfinderKeys.page(0)), findsNothing);
      framed.value = true;
      await tester.pump();
      expect(identical(tester.state(viewer), state), isTrue);
      framed.value = false;
      await tester.pump();
      controller.jumpTo(0);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(identical(tester.state(viewer), state), isTrue);
    });
  });

  // -------------------------------------------------------------------
  // Forwarding
  // -------------------------------------------------------------------

  group('pageFrameBuilder forwarding', () {
    testWidgets('Viewfinder.images passes each page its index', (tester) async {
      final framed = <int>{};
      await tester.pumpWidget(
        _app(
          Viewfinder.images(
            [memoryImage('a'), memoryImage('b'), memoryImage('c')],
            pageFrameBuilder: (context, index, child) {
              framed.add(index);
              return child;
            },
          ),
        ),
      );
      await settleImages(tester);
      expect(framed, containsAll([0, 1]));
      expect(framed, isNot(contains(2)));
    });

    testWidgets('Viewfinder.single forwards its frame', (tester) async {
      await tester.pumpWidget(
        _app(
          Viewfinder.single(
            image: memoryImage(),
            pageFrameBuilder: _overlayFrame,
          ),
        ),
      );
      await settleImages(tester);
      expect(find.byKey(_overlayKey), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(_childSlotKey), matching: _viewer()),
        findsOneWidget,
      );
    });
  });

  // -------------------------------------------------------------------
  // Viewfinder.pageOf
  // -------------------------------------------------------------------

  group('Viewfinder.pageOf', () {
    Future<void> swipeLeft(WidgetTester tester) async {
      await tester.dragFrom(const Offset(300, 150), const Offset(-300, 0));
      await tester.pumpAndSettle();
    }

    testWidgets('a frame reads its index, whether it is current, and the '
        "page's own transform", (tester) async {
      final seen = <int, ViewfinderPageData>{};
      final controller = ViewfinderController();
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 3,
            controller: controller,
            itemBuilder: (_, i) => _childItem(
              i,
              pageFrameBuilder: (context, child) {
                final page = Viewfinder.pageOf(context);
                seen[page.index] = page;
                return child;
              },
            ),
          ),
        ),
      );
      expect(seen[0]!.isCurrent, isTrue);
      expect(seen[1]!.isCurrent, isFalse);
      expect(seen[0], isNot(seen[1]));
      expect(seen[0]!.hashCode, isNot(seen[1]!.hashCode));
      expect(seen[0]!.imageController, same(_imageController(tester)));

      controller.jumpTo(1);
      await tester.pump();
      expect(seen[0]!.isCurrent, isFalse);
      expect(seen[1]!.isCurrent, isTrue);
    });

    testWidgets('loop: two slots showing the same page have their own '
        'controllers, and one of them is current', (tester) async {
      final seen = <ViewfinderPageData>[];
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 2,
            loop: true,
            itemBuilder: (_, i) => _childItem(
              i,
              pageFrameBuilder: (context, child) {
                seen.add(Viewfinder.pageOf(context));
                return child;
              },
            ),
          ),
        ),
      );
      final ones = {
        for (final p in seen)
          if (p.index == 1) p.imageController,
      };
      expect(ones, hasLength(2));
      expect(seen.where((p) => p.isCurrent).map((p) => p.index).toSet(), {0});
    });

    testWidgets('a frame sees the new controller when the gallery replaces '
        "its page's", (tester) async {
      final seen = <ViewfinderImageController>[];
      Widget build({required bool loop}) => _app(
        Viewfinder(
          itemCount: 3,
          loop: loop,
          itemBuilder: (_, i) => _childItem(
            i,
            pageFrameBuilder: (context, child) {
              final page = Viewfinder.pageOf(context);
              if (page.isCurrent) seen.add(page.imageController);
              return child;
            },
          ),
        ),
      );
      await tester.pumpWidget(build(loop: false));
      final before = seen.last;
      await tester.pumpWidget(build(loop: true));
      await tester.pumpAndSettle();
      expect(seen.last, isNot(same(before)));
      expect(seen.last, same(_imageController(tester)));
    });

    testWidgets('a barrier frame resets the page the user zoomed, and the '
        'page swipes again', (tester) async {
      final controller = ViewfinderController();
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 3,
            controller: controller,
            itemBuilder: (_, i) => _childItem(
              i,
              pageFrameBuilder: (context, child) =>
                  _ResettingBarrier(child: child),
            ),
          ),
        ),
      );
      _imageController(tester).animateToScale(3);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(ViewfinderKeys.page(0)),
          matching: find.byKey(const Key('cover')),
        ),
      );
      await tester.pumpAndSettle();
      expect(_imageController(tester).scaleState, ViewfinderScaleState.initial);
      await swipeLeft(tester);
      expect(controller.currentIndex, 1);
    });

    testWidgets('a frame that drops child after a zoom leaves the page '
        'swipeable and reports the zoom gone', (tester) async {
      final controller = ViewfinderController();
      final states = <ViewfinderScaleState>[];
      final hidden = ValueNotifier<bool>(false);
      addTearDown(hidden.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<bool>(
            valueListenable: hidden,
            builder: (context, isHidden, _) => Viewfinder(
              itemCount: 3,
              controller: controller,
              onScaleStateChanged: (_, s) => states.add(s),
              itemBuilder: (_, i) => _childItem(
                i,
                pageFrameBuilder: (context, child) => isHidden
                    ? const ColoredBox(color: Color(0xFF000000))
                    : child,
              ),
            ),
          ),
        ),
      );
      _imageController(tester).animateToScale(3);
      await tester.pumpAndSettle();
      expect(states, [ViewfinderScaleState.zoomed]);
      hidden.value = true;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(states, [
        ViewfinderScaleState.zoomed,
        ViewfinderScaleState.initial,
      ]);
      await swipeLeft(tester);
      expect(controller.currentIndex, 1);
    });

    testWidgets('adding and removing a frame on a zoomed page reports no '
        'scale change', (tester) async {
      final states = <ViewfinderScaleState>[];
      final framed = ValueNotifier<bool>(false);
      addTearDown(framed.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<bool>(
            valueListenable: framed,
            builder: (context, isFramed, _) => Viewfinder(
              itemCount: 2,
              onScaleStateChanged: (_, s) => states.add(s),
              itemBuilder: (_, i) => _childItem(
                i,
                pageFrameBuilder: isFramed ? _overlayFrame : null,
              ),
            ),
          ),
        ),
      );
      _imageController(tester).animateToScale(3);
      await tester.pumpAndSettle();
      framed.value = true;
      await tester.pumpAndSettle();
      framed.value = false;
      await tester.pumpAndSettle();
      expect(states, [ViewfinderScaleState.zoomed]);
      expect(_imageController(tester).scaleState, ViewfinderScaleState.zoomed);
    });

    testWidgets('pageOf throws in itemBuilder and outside a page; '
        'maybePageOf is null there', (tester) async {
      ViewfinderPageData? fromOverlay;
      var checked = 0;
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 1,
            chromeOverlays: [
              Builder(
                builder: (context) {
                  fromOverlay = Viewfinder.maybePageOf(context);
                  return const SizedBox();
                },
              ),
            ],
            itemBuilder: (context, i) {
              expect(Viewfinder.maybePageOf(context), isNull);
              expect(
                () => Viewfinder.pageOf(context),
                throwsA(
                  isA<FlutterError>().having(
                    (e) => '$e',
                    'message',
                    contains('itemBuilder'),
                  ),
                ),
              );
              checked++;
              return _childItem(i);
            },
          ),
        ),
      );
      expect(fromOverlay, isNull);
      expect(checked, greaterThan(0));
    });

    testWidgets('child content reading its page builds during a Hero '
        'flight', (tester) async {
      final reads = <ViewfinderPageData>[];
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
                child: Builder(
                  builder: (context) {
                    reads.add(Viewfinder.pageOf(context));
                    return const SizedBox.expand();
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(reads.length, greaterThan(1));
      expect(reads.map((p) => p.index), everyElement(0));
    });
  });

  // -------------------------------------------------------------------
  // Thumbnail tile parts
  // -------------------------------------------------------------------

  group('Thumbnail tile parts', () {
    Finder tileOf(int index) => find.descendant(
      of: find.byKey(ViewfinderKeys.thumbnail(index)),
      matching: find.byType(ViewfinderThumbnailTile),
    );

    testWidgets('the default tile is a ViewfinderThumbnailTile around a '
        'ViewfinderThumbnailImage, filling the tile square', (tester) async {
      await tester.pumpWidget(
        _app(
          Viewfinder.images([
            memoryImage('a'),
            memoryImage('b'),
          ], thumbnails: const ViewfinderThumbnails()),
        ),
      );
      await settleImages(tester);
      expect(tester.getSize(tileOf(0)), const Size(56, 56));
      expect(
        tester.widget<ViewfinderThumbnailTile>(tileOf(0)).selected,
        isTrue,
      );
      expect(
        tester.widget<ViewfinderThumbnailTile>(tileOf(1)).selected,
        isFalse,
      );
      expect(
        find.descendant(
          of: tileOf(0),
          matching: find.byType(ViewfinderThumbnailImage),
        ),
        findsOneWidget,
      );
    });

    testWidgets("the default tile forwards the config's border and "
        'opacity', (tester) async {
      const border = Border.fromBorderSide(
        BorderSide(color: Color(0xFFFF0000), width: 3),
      );
      await tester.pumpWidget(
        _app(
          Viewfinder.images(
            [memoryImage('a'), memoryImage('b')],
            thumbnails: const ViewfinderThumbnails(
              selectedBorder: border,
              unselectedOpacity: 0.3,
            ),
          ),
        ),
      );
      await settleImages(tester);
      final tile = tester.widget<ViewfinderThumbnailTile>(tileOf(0));
      expect(tile.selectedBorder, border);
      expect(tile.unselectedOpacity, 0.3);
    });

    testWidgets("the default tile shows the item's thumbImage, or its image "
        'without one', (tester) async {
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 2,
            thumbnails: const ViewfinderThumbnails(),
            itemBuilder: (_, i) => ViewfinderItem(
              image: memoryImage('full-$i'),
              thumbImage: i == 0 ? memoryImage('thumb-0') : null,
            ),
          ),
        ),
      );
      await settleImages(tester);
      ImageProvider shownIn(int index) {
        final image = tester.widget<Image>(
          find.descendant(of: tileOf(index), matching: find.byType(Image)),
        );
        return (image.image as CoverResizeImage).imageProvider;
      }

      expect(shownIn(0), memoryImage('thumb-0'));
      expect(shownIn(1), memoryImage('full-1'));
    });

    testWidgets('a failed thumbImage shows the errorBuilder in the default '
        'tile, not the full image', (tester) async {
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 1,
            thumbnails: ViewfinderThumbnails(
              errorBuilder: (_, _, _) => const SizedBox(key: Key('error')),
            ),
            itemBuilder: (_, _) => ViewfinderItem(
              image: memoryImage('full'),
              thumbImage: const _FailingLoadImage(),
            ),
          ),
        ),
      );
      await settleImages(tester);
      expect(
        find.descendant(
          of: tileOf(0),
          matching: find.byKey(const Key('error')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tileOf(0), matching: find.byType(RawImage)),
        findsNothing,
      );
    });

    testWidgets('a child item keeps drawing its child in the default tile', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Viewfinder(
            itemCount: 2,
            thumbnails: const ViewfinderThumbnails(),
            itemBuilder: (_, i) => _childItem(i),
          ),
        ),
      );
      expect(
        find.descendant(
          of: tileOf(0),
          matching: find.byKey(const ValueKey('content-0')),
        ),
        findsOneWidget,
      );
      expect(find.byType(ViewfinderThumbnailImage), findsNothing);
    });

    testWidgets('ViewfinderThumbnailTile: opacity, foreground border on '
        'the selected tile, clip', (tester) async {
      Future<void> pump({required bool selected}) => tester.pumpWidget(
        Center(
          child: SizedBox.square(
            dimension: 56,
            child: ViewfinderThumbnailTile(
              selected: selected,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await pump(selected: true);
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        1.0,
      );
      final box = tester.widget<DecoratedBox>(find.byType(DecoratedBox));
      expect(box.position, DecorationPosition.foreground);
      expect(
        (box.decoration as BoxDecoration).border,
        const Border.fromBorderSide(
          BorderSide(color: Color(0xFFFFFFFF), width: 2),
        ),
      );
      expect(find.byType(ClipRect), findsOneWidget);

      await pump(selected: false);
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        0.55,
      );
      expect(
        (tester.widget<DecoratedBox>(find.byType(DecoratedBox)).decoration
                as BoxDecoration)
            .border,
        isNull,
      );
    });

    testWidgets('a .custom builder composing the parts keeps the border '
        'and opacity around a decorated image', (tester) async {
      await tester.pumpWidget(
        _app(
          Viewfinder.images(
            [memoryImage('a'), memoryImage('b')],
            thumbnails: ViewfinderThumbnails.custom(
              itemBuilder: (context, i, selected) => ViewfinderThumbnailTile(
                selected: selected,
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(sigmaX: 4, sigmaY: 4),
                  child: ViewfinderThumbnailImage(image: memoryImage('$i')),
                ),
              ),
            ),
          ),
        ),
      );
      await settleImages(tester);
      expect(tester.getSize(tileOf(0)), const Size(56, 56));
      expect(
        find.descendant(of: tileOf(0), matching: find.byType(ImageFiltered)),
        findsOneWidget,
      );
      final opacities = [0, 1].map(
        (i) => tester
            .widget<AnimatedOpacity>(
              find.descendant(
                of: tileOf(i),
                matching: find.byType(AnimatedOpacity),
              ),
            )
            .opacity,
      );
      expect(opacities, [1.0, 0.55]);
    });

    testWidgets('ViewfinderThumbnailImage covers its side in logical '
        'pixels, cover-preserving', (tester) async {
      final image = memoryImage('a');
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 2),
          child: Center(
            child: SizedBox.square(
              dimension: 50,
              child: ViewfinderThumbnailImage(image: image),
            ),
          ),
        ),
      );
      final widget = tester.widget<Image>(find.byType(Image));
      final provider = widget.image as CoverResizeImage;
      expect(provider.imageProvider, image);
      expect((provider.width, provider.height), (50, 50));
      expect(widget.fit, BoxFit.cover);
      expect(widget.gaplessPlayback, isTrue);
    });

    testWidgets('ViewfinderThumbnailImage decodes a 2:1 photo at 2:1, its '
        'short side covering the tile at the device pixel ratio', (
      tester,
    ) async {
      final png = await tester.runAsync(() async {
        final source = await createTestImage(width: 400, height: 200);
        final data = await source.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 2),
          child: Center(
            child: SizedBox.square(
              dimension: 50,
              child: ViewfinderThumbnailImage(image: MemoryImage(png!)),
            ),
          ),
        ),
      );
      ui.Image? decoded;
      for (var i = 0; i < 50 && decoded == null; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
        decoded = tester.widget<RawImage>(find.byType(RawImage)).image;
      }
      expect((decoded!.width, decoded.height), (200, 100));
    });

    testWidgets('ViewfinderThumbnailImage still resizes a zero-size tile', (
      tester,
    ) async {
      await tester.pumpWidget(
        Center(
          child: SizedBox.shrink(
            child: ViewfinderThumbnailImage(image: memoryImage('a')),
          ),
        ),
      );
      final provider =
          tester.widget<Image>(find.byType(Image)).image as CoverResizeImage;
      expect((provider.width, provider.height), (0, 0));
    });

    testWidgets('ViewfinderThumbnailImage decodes the photo inside a '
        'ResizeImage to cover the tile', (tester) async {
      final photo = memoryImage('a');
      await tester.pumpWidget(
        Center(
          child: SizedBox.square(
            dimension: 50,
            child: ViewfinderThumbnailImage(
              image: ResizeImage(photo, width: 1000),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final provider =
          tester.widget<Image>(find.byType(Image)).image as CoverResizeImage;
      expect(provider.imageProvider, photo);
    });

    testWidgets('ViewfinderThumbnailImage leaves an unbounded image '
        'undecoded-to-size', (tester) async {
      final image = memoryImage('a');
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: UnconstrainedBox(
            child: ViewfinderThumbnailImage(image: image),
          ),
        ),
      );
      expect(tester.widget<Image>(find.byType(Image)).image, image);
    });

    testWidgets('ViewfinderThumbnailImage: a failed load shows a 12 %-white '
        'placeholder by default, or the given errorBuilder', (tester) async {
      await tester.pumpWidget(
        const Center(
          child: SizedBox.square(
            dimension: 50,
            child: ViewfinderThumbnailImage(image: _FailingLoadImage()),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(Image),
          matching: find.byWidgetPredicate(
            (w) => w is ColoredBox && w.color == const Color(0x1FFFFFFF),
          ),
        ),
        findsOneWidget,
      );

      // A fresh provider: the failed one is evicted, but a new key keeps
      // the test independent of eviction timing.
      await tester.pumpWidget(
        Center(
          child: SizedBox.square(
            dimension: 40,
            child: ViewfinderThumbnailImage(
              image: const _FailingLoadImage(),
              errorBuilder: (_, _, _) => const SizedBox(key: Key('error')),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('error')), findsOneWidget);
    });
  });

  // -------------------------------------------------------------------
  // Cover-preserving decode
  // -------------------------------------------------------------------

  group('CoverResizeImage', () {
    Future<ui.TargetImageSizeCallback> targetSizeOf(
      WidgetTester tester,
      double size, {
      double? devicePixelRatio,
    }) async {
      ui.TargetImageSizeCallback? captured;
      final provider = CoverResizeImage(
        _DecodeProbe(buffer, (decode) => decode(buffer).ignore()),
        size: size,
      );
      final key = await provider.obtainKey(
        ImageConfiguration(devicePixelRatio: devicePixelRatio),
      );
      provider.loadImage(key, (buffer, {getTargetSize}) {
        captured = getTargetSize;
        return Completer<ui.Codec>().future;
      });
      // The wrapper hands the callback down synchronously.
      return captured!;
    }

    testWidgets('targets the smallest size that covers the square, keeping '
        'the aspect ratio', (tester) async {
      final target = await targetSizeOf(tester, 40);
      final landscape = target(400, 200);
      expect((landscape.width, landscape.height), (80, 40));
      final portrait = target(200, 400);
      expect((portrait.width, portrait.height), (40, 80));
      final square = target(1000, 1000);
      expect((square.width, square.height), (40, 40));
      // Rounds the long side up, so the cover fit never falls short.
      final odd = target(301, 200);
      expect((odd.width, odd.height), (61, 40));
    });

    test('covers a box that is not square', () {
      (int?, int?) target(int width, int height) {
        final size = CoverResizeImage.targetSize(
          width,
          height,
          width: 800,
          height: 1600,
        );
        return (size.width, size.height);
      }

      expect(target(4000, 3000), (2134, 1600));
      expect(target(3000, 4000), (1200, 1600));
      expect(target(2000, 8000), (800, 3200));
      expect(target(4000, 1600), (null, null));
    });

    testWidgets("takes its size in logical pixels, at the configuration's "
        'device pixel ratio', (tester) async {
      final target = await targetSizeOf(tester, 20, devicePixelRatio: 2);
      final landscape = target(400, 200);
      expect((landscape.width, landscape.height), (80, 40));
      // A fractional physical size rounds up.
      final fractional = await targetSizeOf(tester, 20.2, devicePixelRatio: 2);
      final square = fractional(1000, 1000);
      expect((square.width, square.height), (41, 41));
    });

    testWidgets('a zero size decodes at 1 px, not in full', (tester) async {
      final target = await targetSizeOf(tester, 0, devicePixelRatio: 3);
      final landscape = target(400, 200);
      expect((landscape.width, landscape.height), (2, 1));
    });

    testWidgets('never upscales', (tester) async {
      final target = await targetSizeOf(tester, 168);
      final small = target(100, 50);
      expect((small.width, small.height), (null, null));
      final oneSideSmall = target(400, 100);
      expect((oneSideSmall.width, oneSideSmall.height), (null, null));
    });

    testWidgets('decodes a provider that implements only loadBuffer, to '
        'the covering size', (tester) async {
      final info = await tester.runAsync(() async {
        final source = await createTestImage(width: 400, height: 200);
        final png = await source.toByteData(format: ui.ImageByteFormat.png);
        final completer = Completer<ImageInfo>();
        CoverResizeImage(_BufferOnlyImage(png!.buffer.asUint8List()), size: 40)
            .resolve(ImageConfiguration.empty)
            .addListener(
              ImageStreamListener(
                (info, _) => completer.complete(info),
                onError: completer.completeError,
              ),
            );
        return completer.future.timeout(const Duration(seconds: 5));
      });
      expect((info!.image.width, info.image.height), (80, 40));
    });

    test(
      'an asynchronously keyed provider still yields the resized key',
      () async {
        final key = await const CoverResizeImage(
          _AsyncKeyImage('a'),
          size: 10,
        ).obtainKey(ImageConfiguration.empty);
        expect(
          key,
          await const CoverResizeImage(
            _AsyncKeyImage('a'),
            size: 10,
          ).obtainKey(ImageConfiguration.empty),
        );
        expect(
          key,
          isNot(
            await const CoverResizeImage(
              _AsyncKeyImage('a'),
              size: 11,
            ).obtainKey(ImageConfiguration.empty),
          ),
        );
      },
    );

    test("a failing key future fails the wrapper's key", () {
      expect(
        const CoverResizeImage(
          _AsyncKeyImage('a', fail: true),
          size: 10,
        ).obtainKey(ImageConfiguration.empty),
        throwsStateError,
      );
    });

    testWidgets('a failed load is evicted from the image cache', (
      tester,
    ) async {
      const provider = CoverResizeImage(_FailingLoadImage(), size: 10);
      final key = await provider.obtainKey(ImageConfiguration.empty);
      Object? reported;
      provider
          .resolve(ImageConfiguration.empty)
          .addListener(
            ImageStreamListener((_, _) {}, onError: (e, _) => reported = e),
          );
      await tester.pump();
      await tester.pump();
      expect(reported, isA<StateError>());
      expect(
        PaintingBinding.instance.imageCache.statusForKey(key).untracked,
        isTrue,
      );
    });

    test('toString names the provider and the size', () {
      expect(
        CoverResizeImage(memoryImage('a'), size: 10).toString(),
        allOf(
          startsWith('CoverResizeImage('),
          endsWith('width: 10.0, height: 10.0)'),
        ),
      );
    });

    test('equality follows the provider and the size', () {
      final a = memoryImage('a');
      expect(CoverResizeImage(a, size: 10), CoverResizeImage(a, size: 10));
      expect(
        CoverResizeImage(a, size: 10).hashCode,
        CoverResizeImage(a, size: 10).hashCode,
      );
      expect(
        CoverResizeImage(a, size: 10),
        isNot(CoverResizeImage(a, size: 11)),
      );
      expect(
        CoverResizeImage(a, size: 10),
        isNot(CoverResizeImage(memoryImage('b'), size: 10)),
      );
    });
  });
}
