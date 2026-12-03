import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/image.dart';
import 'package:viewfinder/src/initial_scale.dart';
import 'package:viewfinder/src/internal/colors.dart' as colors;
import 'package:viewfinder/src/internal/content_provider.dart';
import 'package:viewfinder/src/internal/matrix_utils.dart';
import 'package:viewfinder/src/internal/pager_scope.dart';
import 'package:viewfinder/src/item.dart';
import 'package:viewfinder/src/pan_gate.dart';

/// One page of a `Viewfinder` gallery.
///
/// Translates a [ViewfinderItem] (image-backed or child-backed) into a
/// matching [ViewfinderImage] / [ViewfinderImage.child], threading the
/// per-gallery defaults, the per-page transform [controller], the
/// edge-handoff [panGate], and (only for the currently visible page)
/// the per-item Hero, and wraps the viewer in the item's
/// [ViewfinderItem.pageFrameBuilder]. Internal — driven by
/// `Viewfinder.build`.
class ViewfinderPage extends StatefulWidget {
  const ViewfinderPage({
    super.key,
    required this.item,
    required this.isCurrent,
    required this.controller,
    required this.panGate,
    required this.defaultInitialScale,
    required this.doubleTapScales,
    required this.defaultMinScale,
    required this.defaultMaxScale,
    required this.rotateEnabled,
    required this.interactionEndFrictionCoefficient,
    required this.rubberBandPan,
    required this.pageSpacing,
    required this.pagerAxis,
    required this.filterQuality,
    this.onWheelDelta,
    this.wrapProvider,
  });

  final ViewfinderItem item;
  final bool isCurrent;
  final ViewfinderImageController controller;
  final ViewfinderPanGate panGate;
  final ViewfinderInitialScale defaultInitialScale;
  final List<double> doubleTapScales;
  final double defaultMinScale;
  final double defaultMaxScale;
  final bool rotateEnabled;
  final double interactionEndFrictionCoefficient;
  final bool rubberBandPan;
  final double pageSpacing;
  final Axis pagerAxis;
  final FilterQuality filterQuality;

  /// When non-null, pager-axis-dominant scroll-wheel events over this
  /// page are consumed and reported here (the gallery's wheel-paging
  /// mode); cross-axis scroll keeps zooming.
  final void Function(PointerScrollEvent event, double along)? onWheelDelta;

  /// Applied to an image-backed item's main provider before display —
  /// the gallery's decode-size policy. The thumb provider is left
  /// alone (it is already low-res).
  final ImageProvider Function(ImageProvider provider)? wrapProvider;

  @override
  State<ViewfinderPage> createState() => _ViewfinderPageState();
}

class _ViewfinderPageState extends State<ViewfinderPage> {
  // Carries the viewer across frame changes: when the item's frame
  // appears, disappears, changes shape, or is rebuilt for new content,
  // the framework moves the viewer subtree instead of disposing its
  // State (live zoom, loaded image).
  final GlobalKey _viewerKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final initialScale = item.initialScale ?? widget.defaultInitialScale;
    final effectiveMin = item.minScale ?? widget.defaultMinScale;
    final effectiveMax = item.maxScale ?? widget.defaultMaxScale;
    final effectiveDoubleTapScales =
        item.doubleTapScales ?? widget.doubleTapScales;
    // Only the currently-visible page carries a Hero. PageView pre-builds
    // neighbors (especially with allowImplicitScrolling), and if those
    // carried Heroes too, every adjacent-grid thumbnail would fly on pop.
    final hero = widget.isCurrent ? item.hero : null;

    Widget page = switch (item) {
      final ViewfinderImageItem item => ViewfinderImage(
        image: widget.wrapProvider?.call(item.image) ?? item.image,
        thumbImage: item.thumbImage,
        initialScale: initialScale,
        doubleTapScales: effectiveDoubleTapScales,
        hero: hero,
        loadingBuilder: item.loadingBuilder,
        errorBuilder: item.errorBuilder,
        minScale: effectiveMin,
        maxScale: effectiveMax,
        semanticLabel: item.semanticLabel,
        onLongPress: item.onLongPress,
        onLongPressStart: item.onLongPressStart,
        onSecondaryTapUp: item.onSecondaryTapUp,
        controller: widget.controller,
        panGate: widget.panGate,
        rotateEnabled: widget.rotateEnabled,
        interactionEndFrictionCoefficient:
            widget.interactionEndFrictionCoefficient,
        backgroundColor: colors.transparent,
        filterQuality: widget.filterQuality,
        thumbCrossFadeDuration: item.thumbCrossFadeDuration,
        thumbCrossFadeCurve: item.thumbCrossFadeCurve,
        gaplessPlayback: item.gaplessPlayback,
        rubberBandPan: widget.rubberBandPan,
      ),
      final ViewfinderChildItem item => ViewfinderImage.child(
        initialScale: initialScale,
        doubleTapScales: effectiveDoubleTapScales,
        hero: hero,
        minScale: effectiveMin,
        maxScale: effectiveMax,
        semanticLabel: item.semanticLabel,
        onLongPress: item.onLongPress,
        onLongPressStart: item.onLongPressStart,
        onSecondaryTapUp: item.onSecondaryTapUp,
        controller: widget.controller,
        panGate: widget.panGate,
        rotateEnabled: widget.rotateEnabled,
        interactionEndFrictionCoefficient:
            widget.interactionEndFrictionCoefficient,
        backgroundColor: colors.transparent,
        rubberBandPan: widget.rubberBandPan,
        contentKey: item.contentKey,
        child: item.child,
      ),
    };

    final viewer = KeyedSubtree(
      key: _viewerKey,
      child: _Viewer(child: page),
    );
    page = viewer;
    if (item.pageFrameBuilder case final frameBuilder?) {
      // The frame's own state follows the content, not the slot: a
      // slot that starts showing other content (re-order, swap-in) gets
      // a fresh frame — the same signal the viewer resets its pan/zoom
      // on (a resize, which changes only a ResizeImage wrapper, is not
      // other content).
      page = KeyedSubtree(
        key: ValueKey<Object>(switch (item) {
          ViewfinderImageItem(:final image) => (
            ViewfinderImageItem,
            contentProvider(image),
          ),
          ViewfinderChildItem(:final contentKey) => (
            ViewfinderChildItem,
            contentKey,
          ),
        }),
        child: Builder(builder: (context) => frameBuilder(context, viewer)),
      );
    }

    // Wheel-paging mode: scroll dominant along the pager axis turns
    // pages; cross-axis scroll falls to the viewer's zoom (the deeper
    // ZoomableViewport skips pager-axis-dominant events, so the two
    // split the resolver cleanly). Registered from this leaf-side
    // Listener, so it wins over the enclosing scrollable's own wheel
    // handling. The Listener mounts unconditionally — gating it on the
    // mode would change the element tree on a runtime
    // mouseWheelBehavior flip and recreate the page, dropping its
    // live zoom.
    page = Listener(
      onPointerSignal: (event) {
        if (event is! PointerScrollEvent) return;
        final onWheel = widget.onWheelDelta;
        if (onWheel == null) return;
        final (:along, :cross) = splitScrollDelta(
          event.scrollDelta,
          widget.pagerAxis,
        );
        if (along.abs() <= cross.abs()) return;
        GestureBinding.instance.pointerSignalResolver.register(event, (_) {
          onWheel(event, along);
        });
      },
      child: page,
    );

    // Zoom mode: a scroll over a part of the frame the viewer is not hit
    // under (a blocking overlay, a caption beside the photo) is consumed
    // here, so the pager does not scroll under it — over the photo the
    // wheel zooms instead. A scroll the viewer was hit by is left to it.
    // Mounted in both modes for the same reason as the Listener above.
    page = _FrameScrollBarrier(
      enabled: widget.onWheelDelta == null,
      child: page,
    );

    page = PagerScope(
      axis: widget.pagerAxis,
      wheelPaging: widget.onWheelDelta != null,
      child: page,
    );

    // Spacing goes on the pager's own axis — horizontal gaps between
    // horizontally-paged pages, vertical gaps for a vertical pager.
    final pageSpacing = widget.pageSpacing;
    return pageSpacing > 0
        ? Padding(
            padding: widget.pagerAxis == .horizontal
                ? .symmetric(horizontal: pageSpacing / 2)
                : .symmetric(vertical: pageSpacing / 2),
            child: page,
          )
        : page;
  }
}

/// Marks the page's viewer in the hit-test path, for
/// [_FrameScrollBarrier].
class _Viewer extends SingleChildRenderObjectWidget {
  const _Viewer({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderViewer();
}

class _RenderViewer extends RenderProxyBox {}

/// Consumes a scroll-wheel event that hits the page's frame but not
/// its viewer, while [enabled].
class _FrameScrollBarrier extends SingleChildRenderObjectWidget {
  const _FrameScrollBarrier({required this.enabled, required super.child});

  final bool enabled;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFrameScrollBarrier(enabled: enabled);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFrameScrollBarrier renderObject,
  ) {
    renderObject.enabled = enabled;
  }
}

class _RenderFrameScrollBarrier extends RenderProxyBox {
  _RenderFrameScrollBarrier({required this.enabled});

  bool enabled;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    final start = result.path.length;
    if (!hitTestChildren(result, position: position)) return false;
    // The entries after `start` are this box's descendants that were hit.
    final viewerHit = result.path
        .skip(start)
        .any((entry) => entry.target is _RenderViewer);
    result.add(_FrameHitTestEntry(this, position, viewerHit: viewerHit));
    return true;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (!enabled || event is! PointerScrollEvent) return;
    if (entry case _FrameHitTestEntry(viewerHit: false)) {
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {});
    }
  }
}

/// A [_RenderFrameScrollBarrier]'s entry: whether the event that hit it
/// also hit the viewer.
class _FrameHitTestEntry extends BoxHitTestEntry {
  _FrameHitTestEntry(
    super.target,
    super.localPosition, {
    required this.viewerHit,
  });

  final bool viewerHit;
}
