import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/internal/matrix_utils.dart';
import 'package:viewfinder/src/internal/pager_scope.dart';
import 'package:viewfinder/src/internal/viewport_controller.dart';
import 'package:viewfinder/src/pan_gate.dart';

export 'package:viewfinder/src/internal/viewport_controller.dart';

/// Default friction coefficient for post-release fling.
///
/// `0.0000135` is tuned for a smooth, gradual deceleration on a zoomed
/// photo — expressed as the fraction of the initial velocity retained
/// per second, so smaller means more aggressive deceleration.
///
/// Exposed through [ZoomableViewport.interactionEndFrictionCoefficient].
/// Callers that prefer a longer glide can override with a higher value
/// (e.g. `0.015`, or `0.135` for a glide as long as an iOS scroll's).
const double kViewfinderDefaultFlingDrag = 0.0000135;

/// Continuous double-tap-drag zoom sensitivity: pixels of vertical drag
/// that correspond to 1× scale change.
const double _kDoubleTapDragPixelsPerUnit = 150.0;

/// Minimum pinch scale velocity (factor / second) required to start a
/// scale fling on release. Below this the scale snaps to where the user
/// released. Symmetric with [kMinFlingVelocity] (50 px/sec) for pan.
const double _kMinScaleFlingVelocity = 0.3;

/// What scroll-style input (mouse wheel, trackpad two-finger scroll)
/// means for a viewport. Resolved once from the widget's
/// [ZoomableViewport.enableMouseWheelZoom] knob and the enclosing
/// gallery's wheel-paging mode, so every read site consults a single
/// unambiguous value instead of re-combining the two.
enum _ScrollZoomPolicy {
  /// Scroll-style input never zooms; it bubbles to enclosing
  /// scrollables.
  off,

  /// Scroll on either axis zooms around the pointer.
  anyAxis,

  /// Only cross-axis scroll zooms; pager-axis scroll belongs to the
  /// gallery's wheel paging.
  crossAxisOnly,
}

/// The zoom-and-pan surface that backs the photo viewer.
///
/// - Focal-preserving pinch/pan/rotate via a custom
///   [_ArenaAwareScaleRecognizer] that yields horizontal drags back to
///   the gesture arena (so a parent [PageView] can take over) when the
///   image is already against the relevant edge.
/// - Double-tap-drag continuous zoom (iOS Photos style) via
///   [DoubleTapDragRecognizer].
/// - Rotated-bbox-aware translation clamping, against the viewport or
///   the image painted in it ([ViewportImage]).
/// - Post-release fling driven by Flutter's [FrictionSimulation].
///
/// The [transformationController] holds the transform, the laid-out
/// viewport size, the rect the content is painted in and the running
/// animation; this widget drives it from gestures and paints its
/// transform.
class ZoomableViewport extends StatefulWidget {
  const ZoomableViewport({
    super.key,
    required this.child,
    required this.transformationController,
    this.minScale = 1.0,
    this.maxScale = 8.0,
    this.panEnabled = true,
    this.scaleEnabled = true,
    this.rotateEnabled = false,
    this.panGate,
    this.doubleTapDragZoom = true,
    this.interactionEndFrictionCoefficient = kViewfinderDefaultFlingDrag,
    this.enableMouseWheelZoom = true,
    this.rubberBandPan = true,
    this.onScaleStart,
    this.onScaleEnd,
  }) : assert(interactionEndFrictionCoefficient > 0);

  final Widget child;
  final ViewportController transformationController;
  final double minScale;
  final double maxScale;
  final bool panEnabled;
  final bool scaleEnabled;
  final bool rotateEnabled;

  /// Consulted once a single-pointer pan's dominant direction is
  /// known. `null` behaves as [ViewfinderPanVerdict.compete].
  final ViewfinderPanGate? panGate;

  /// When true, a double-tap followed by a vertical drag (without
  /// releasing) continuously scales around the first tap location —
  /// the standard iOS Photos "magic tap" gesture.
  final bool doubleTapDragZoom;

  /// Drag coefficient passed to [FrictionSimulation] for the
  /// post-release fling animation. Higher values glide longer. See
  /// [kViewfinderDefaultFlingDrag] for the default.
  final double interactionEndFrictionCoefficient;

  /// Whether scroll-style input — mouse wheel and trackpad two-finger
  /// scroll — zooms around the pointer location. Defaults to `true`
  /// because the enclosing gallery is typically a full-screen photo
  /// viewer; callers embedding [ZoomableViewport] in a scrollable page
  /// can disable it to let scrolling bubble. Pinch (touch, trackpad,
  /// or browser pinch) zooms regardless.
  final bool enableMouseWheelZoom;

  /// When `true` (default), pulling a zoomed image past its boundary
  /// shows live elastic over-pan that diminishes with distance, then
  /// snaps back on release. When `false`, the image hard-clamps at the
  /// boundary with no elastic give.
  final bool rubberBandPan;

  /// Fired when a pinch / pan / rotate gesture begins.
  final GestureScaleStartCallback? onScaleStart;

  /// Fired when a pinch / pan / rotate gesture ends. Carries the
  /// release velocity (used internally to drive the fling simulation).
  final GestureScaleEndCallback? onScaleEnd;

  @override
  State<ZoomableViewport> createState() => _ZoomableViewportState();
}

class _ZoomableViewportState extends State<ZoomableViewport>
    with TickerProviderStateMixin {
  // Gesture-start snapshot for scale/pan/rotate.
  Matrix4 _startMatrix = Matrix4.identity();
  Offset _startFocalViewport = Offset.zero;
  // Most recent focal during the live gesture. Captured because
  // ScaleEndDetails carries velocity but not the final focal — and the
  // post-release scale fling needs to know what to anchor scaling to.
  Offset _lastGestureFocal = Offset.zero;
  bool _inGesture = false;

  // Double-tap-drag snapshot.
  Matrix4? _dtdStartMatrix;
  Offset _dtdFocal = Offset.zero;
  Offset _dtdStartDragPoint = Offset.zero;

  ViewportController get _controller => widget.transformationController;

  Size get _viewport => _controller.viewportSize;

  // From the enclosing gallery page's PagerScope, if any.
  Axis? _pagerAxis;
  bool _wheelPaging = false;

  _ScrollZoomPolicy get _scrollZoomPolicy {
    if (!widget.enableMouseWheelZoom) return .off;
    return _wheelPaging && _pagerAxis != null ? .crossAxisOnly : .anyAxis;
  }

  @override
  void initState() {
    super.initState();
    _controller.attach(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = PagerScope.maybeOf(context);
    _pagerAxis = scope?.axis;
    _wheelPaging = scope?.wheelPaging ?? false;
  }

  @override
  void didUpdateWidget(covariant ZoomableViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transformationController != widget.transformationController) {
      oldWidget.transformationController.detach();
      _controller.attach(this);
      _inGesture = false;
      _dtdStartMatrix = null;
    }
  }

  @override
  void dispose() {
    _controller.detach();
    super.dispose();
  }

  /// Whether the platform asks for reduced motion; decorative
  /// animations (fling glide, rubber-band snap-back) jump instead.
  bool get _reduceMotion =>
      mounted && MediaQuery.maybeDisableAnimationsOf(context) == true;

  /// A gesture let go without a fling: whatever it left out of bounds —
  /// a rubber-band over-pan, bounds that changed under it — settles.
  void _settle() => _controller.settle(animate: !_reduceMotion);

  // ---------------- pinch / pan / rotate ---------------- //

  void _onScaleStart(ScaleStartDetails d) {
    _controller.beginInteraction();
    // The hand takes hold of the content where it is: a give it shows —
    // an over-pan on its way back — is the pull the hand goes on from.
    final held = _controller.value;
    _startMatrix =
        (widget.rubberBandPan
                ? unclampFromViewport(held, _viewport, _controller.contentRect)
                : held)
            .clone();
    _startFocalViewport = d.localFocalPoint;
    _lastGestureFocal = d.localFocalPoint;
    _inGesture = true;
    widget.onScaleStart?.call(d);
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (!_inGesture) return;

    final focalCurrent = d.localFocalPoint;
    _lastGestureFocal = focalCurrent;
    final scale = widget.scaleEnabled ? d.scale : 1.0;
    final rotation = widget.rotateEnabled ? d.rotation : 0.0;

    // Delta = T(focalCurrent) · R(rotation) · S(scale) · T(-focalStart)
    //
    // Pinning the scene point the user grabbed at gesture start to the
    // live focal position, while applying cumulative scale/rotation
    // around that same grabbed point.
    Matrix4 buildDelta(double effectiveScale) {
      final tx = widget.panEnabled ? focalCurrent.dx : _startFocalViewport.dx;
      final ty = widget.panEnabled ? focalCurrent.dy : _startFocalViewport.dy;
      return Matrix4.identity()
        ..translateByDouble(tx, ty, 0, 1)
        ..rotateZ(rotation)
        ..scaleByDouble(effectiveScale, effectiveScale, 1, 1)
        ..translateByDouble(
          -_startFocalViewport.dx,
          -_startFocalViewport.dy,
          0,
          1,
        );
    }

    // xyScale(delta · start) == effectiveScale × xyScale(start):
    // rotation preserves column norms and the focal translations leave
    // the linear block untouched — so the scale clamp can run on the
    // factor before the matrix is built.
    final startScale = xyScale(_startMatrix);
    // A degenerate start matrix (zero or non-finite scale, possible
    // via jumpToTransform, which bypasses validation) has no sane
    // gesture response; bail rather than divide into a NaN matrix.
    if (!startScale.isFinite || startScale <= 0) return;
    final target = (scale * startScale).clamp(widget.minScale, widget.maxScale);
    final next = buildDelta(target / startScale).multiplied(_startMatrix);

    _controller.value = _clampMatrix(next, elastic: widget.rubberBandPan);
  }

  void _onScaleEnd(ScaleEndDetails d) {
    _inGesture = false;
    _controller.endInteraction();
    widget.onScaleEnd?.call(d);
    // What the gesture could not do, its release does not go on doing.
    final v = widget.panEnabled ? d.velocity.pixelsPerSecond : Offset.zero;
    final scaleV = widget.scaleEnabled ? d.scaleVelocity : 0.0;
    final m = _controller.value;

    // What the release leaves past the bounds — the elastic give of a
    // pull past an edge, or off the centre of an axis the content fits —
    // springs back from the release on, whatever else glides.
    final rest = _clampMatrix(m);
    final give = Offset(
      m.storage[12] - rest.storage[12],
      m.storage[13] - rest.storage[13],
    );

    // Pan fling only along an axis the content overflows and is within
    // the bounds of: along one it fits there is no pan room, and past an
    // edge it is already on its way back. Measured on the bbox (not a
    // scale threshold) so initial-scale factors above 1, rotation and a
    // letterboxed photo gate correctly.
    final bbox = contentBbox(m, _controller.contentRect);
    final overflowsX = bbox.maxX - bbox.minX > _viewport.width + 0.5;
    final overflowsY = bbox.maxY - bbox.minY > _viewport.height + 0.5;
    final panVelocity = Offset(
      overflowsX && give.dx.abs() < 0.5 ? v.dx : 0,
      overflowsY && give.dy.abs() < 0.5 ? v.dy : 0,
    );
    final hasPanFling = panVelocity.distance >= kMinFlingVelocity;
    // Scale fling: any time the user released with meaningful pinch
    // velocity, regardless of current scale (including when starting
    // exactly at minScale).
    final hasScaleFling = scaleV.abs() >= _kMinScaleFlingVelocity;

    if ((!hasPanFling && !hasScaleFling) || _reduceMotion) {
      _settle();
      return;
    }

    _startFling(
      from: rest,
      give: give,
      velocity: hasPanFling ? panVelocity : Offset.zero,
      scaleVelocity: hasScaleFling ? scaleV : 0.0,
    );
  }

  /// Glides on from [from], a matrix inside the bounds, while [give] —
  /// how far past them the gesture let go — springs back.
  void _startFling({
    required Matrix4 from,
    required Offset give,
    required Offset velocity,
    required double scaleVelocity,
  }) {
    final start = from.clone();
    final runner = FlingRunner(
      startMatrix: start,
      position: Offset(start.storage[12], start.storage[13]),
      velocity: velocity,
      drag: widget.interactionEndFrictionCoefficient,
      startScale: xyScale(start),
      scaleVelocity: scaleVelocity,
      // With panning off the gesture zoomed around the point it began on.
      focal: widget.panEnabled ? _lastGestureFocal : _startFocalViewport,
      minScale: widget.minScale,
      maxScale: widget.maxScale,
      give: give,
    );
    // Allow elastic over-pan during the fling: past an edge the
    // displayed translation approaches the viewport-dim asymptote with
    // the rubber-band function rather than snapping flat against the
    // edge. Once the simulation is done, the controller settles whatever
    // over-pan remains; a fling that is stopped does not.
    _controller.animateSimulation(runner, (t) {
      final give = runner.giveAt(t);
      // The glide is clamped from inside the bounds: the give already
      // shown is not stretched a second time.
      return _clampMatrix(runner.matrixAt(t), elastic: widget.rubberBandPan)
        ..storage[12] += give.dx
        ..storage[13] += give.dy;
    });
  }

  /// Matrix for zooming [start] by [factor] around [focal], with the
  /// resulting scale clamped to the widget bounds and the translation
  /// clamp applied. Returns null when the change is negligible or
  /// [start] is degenerate (zero or non-finite scale).
  Matrix4? _focalZoom({
    required Matrix4 start,
    required Offset focal,
    required double factor,
  }) {
    final currentScale = xyScale(start);
    if (!currentScale.isFinite || currentScale <= 0) return null;
    final targetScale = (currentScale * factor).clamp(
      widget.minScale,
      widget.maxScale,
    );
    if ((targetScale - currentScale).abs() < 1e-6) return null;
    final delta = scaleAroundFocal(
      focal: focal,
      scale: targetScale / currentScale,
    );
    return _clampMatrix(delta.multiplied(start));
  }

  // ---------------- double-tap-drag ---------------- //

  void _onDoubleTapDragStart(Offset localPosition) {
    _controller.beginInteraction();
    _dtdStartMatrix = _controller.value.clone();
    _dtdFocal = localPosition;
    _dtdStartDragPoint = localPosition;
  }

  void _onDoubleTapDragUpdate(Offset localPosition) {
    final start = _dtdStartMatrix;
    if (start == null) return;
    final dy = localPosition.dy - _dtdStartDragPoint.dy;
    // Up = zoom in, down = zoom out (iOS Photos convention).
    final factor = math.pow(2.0, -dy / _kDoubleTapDragPixelsPerUnit).toDouble();
    final next = _focalZoom(start: start, focal: _dtdFocal, factor: factor);
    if (next != null) _controller.value = next;
  }

  void _onDoubleTapDragEnd() {
    _dtdStartMatrix = null;
    _controller.endInteraction();
    _settle();
  }

  // ---------------- mouse wheel ---------------- //

  /// Pixels of scroll wheel deltaY that correspond to a 1× scale change.
  /// Chosen so typical mouse wheels zoom in/out at a comfortable pace.
  static const double _kMouseWheelPixelsPerUnit = 200.0;

  void _onPointerSignal(PointerSignalEvent event) {
    if (!widget.scaleEnabled) return;
    // Browser pinch (web trackpads / ctrl+wheel) arrives as a scale
    // signal, not a PanZoom gesture — a deliberate zoom, so it is not
    // gated by the wheel knob.
    final double factor;
    switch (event) {
      case PointerScaleEvent(:final scale):
        factor = scale;
      case PointerScrollEvent(:final scrollDelta)
          when _scrollZoomPolicy != .off:
        final double zoomDelta;
        if (_scrollZoomPolicy == .crossAxisOnly) {
          final (:along, :cross) = splitScrollDelta(scrollDelta, _pagerAxis!);
          // Pager-axis-dominant scroll belongs to the pager.
          if (along.abs() > cross.abs()) return;
          zoomDelta = cross;
        } else {
          zoomDelta = scrollDelta.dy;
        }
        factor = math
            .pow(2.0, -zoomDelta / _kMouseWheelPixelsPerUnit)
            .toDouble();
      default:
        return;
    }

    final next = _focalZoom(
      start: _controller.value,
      focal: event.localPosition,
      factor: factor,
    );
    // An event that changes nothing leaves a running animation to land.
    if (next == null) return;
    _controller.jumpTo(next);
    // Consume so scrollables above us don't also handle it.
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {});
  }

  Matrix4 _clampMatrix(Matrix4 m, {bool elastic = false}) =>
      clampToViewport(m, _viewport, _controller.contentRect, elastic: elastic);

  // ---------------- gestures plumbing ---------------- //

  ViewfinderPanVerdict _verdictAt(AxisDirection direction) =>
      widget.panGate?.call(direction) ?? ViewfinderPanVerdict.compete;

  Map<Type, GestureRecognizerFactory> _buildGestures() {
    // Registration order is also arena priority. Put double-tap-drag
    // FIRST so that, when a user has double-tapped and begun dragging,
    // it wins the pointer over the single-pointer pan path of
    // ScaleGestureRecognizer. The order also lets DTD reject itself on
    // a second pointer before the scale recognizer's two-finger claim
    // sees that pointer's events.
    return <Type, GestureRecognizerFactory>{
      if (widget.doubleTapDragZoom && widget.scaleEnabled)
        DoubleTapDragRecognizer:
            GestureRecognizerFactoryWithHandlers<DoubleTapDragRecognizer>(
              () => DoubleTapDragRecognizer(debugOwner: this),
              (r) {
                r
                  ..yieldAxis = _pagerAxis
                  ..onDragStart = _onDoubleTapDragStart
                  ..onDragUpdate = _onDoubleTapDragUpdate
                  ..onDragEnd = _onDoubleTapDragEnd;
              },
            ),
      _ArenaAwareScaleRecognizer:
          GestureRecognizerFactoryWithHandlers<_ArenaAwareScaleRecognizer>(
            () => _ArenaAwareScaleRecognizer(
              debugOwner: this,
              verdictAt: _verdictAt,
            ),
            (r) {
              r
                // Trackpad two-finger scroll zooms only under the
                // any-axis policy: it is scroll-style input, and the
                // recognizer's flag cannot split by axis the way the
                // wheel path does. Pinch zooms regardless.
                ..trackpadScrollCausesScale = _scrollZoomPolicy == .anyAxis
                ..onStart = _onScaleStart
                ..onUpdate = _onScaleUpdate
                ..onEnd = _onScaleEnd;
            },
          ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: widget.scaleEnabled ? _onPointerSignal : null,
      child: RawGestureDetector(
        gestures: _buildGestures(),
        behavior: .opaque,
        child: _ViewportTransform(controller: _controller, child: widget.child),
      ),
    );
  }
}

/// Fills the incoming constraints, applies that size — and the rect the
/// topmost [ViewportImage] below paints in — to [controller] during
/// layout, and paints and hit-tests [child] through the controller's
/// transform — read at paint time, so a correction the controller made
/// during this layout shows in this frame.
class _ViewportTransform extends SingleChildRenderObjectWidget {
  const _ViewportTransform({required this.controller, super.child});

  final ViewportController controller;

  @override
  _RenderViewportTransform createRenderObject(BuildContext context) =>
      _RenderViewportTransform(controller);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderViewportTransform renderObject,
  ) {
    renderObject.controller = controller;
  }
}

class _RenderViewportTransform extends RenderTransform {
  _RenderViewportTransform(this._controller)
    : super(transform: _controller.value);

  /// The [ViewportImage]s attached below; each adds and removes itself as
  /// it attaches and detaches.
  final Set<_RenderViewportImage> _images = {};

  /// The rect the content is painted in, in a viewport of [viewport]:
  /// where the image on top paints its frame, or the whole viewport while
  /// none paints one or what is on top cannot be measured.
  Rect _contentRect(Size viewport) {
    _Painted? top;
    for (final image in _images) {
      final painted = image._painted;
      if (painted == null) continue;
      if (!image._placeholder) {
        top = painted;
        break;
      }
      top ??= painted;
    }
    return switch (top) {
      (frame: (:final size, :final fit)) when !viewport.isEmpty =>
        paintedContentRect(fit, size, viewport),
      _ => Offset.zero & viewport,
    };
  }

  void _applyGeometry(Size viewport) {
    _controller.applyGeometry(viewport, _contentRect(viewport));
    _syncTransform();
  }

  /// Whether this is laying its child out; it applies the images below
  /// once that is done.
  bool _layingOutChild = false;

  /// An image below was laid out: it attached, or paints something else.
  void _imageLaidOut() {
    // Laid out on its own, the viewport's size is that of its last layout.
    if (!_layingOutChild) _applyGeometry(_controller.viewportSize);
  }

  bool _relayoutScheduled = false;

  /// An image below detached. A layout builder below this viewport may
  /// have removed it, during a layout that cannot mark this viewport, so
  /// the next frame lays it out.
  void _imageDetached() {
    if (_relayoutScheduled) return;
    _relayoutScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _relayoutScheduled = false;
      if (attached) markNeedsLayout();
    }, debugLabel: 'ZoomableViewport.imageDetached');
  }

  ViewportController _controller;
  set controller(ViewportController value) {
    if (identical(value, _controller)) return;
    if (attached) _controller.removeListener(_syncTransform);
    _controller = value;
    if (attached) _controller.addListener(_syncTransform);
    markNeedsLayout();
  }

  void _syncTransform() => transform = _controller.value;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _controller.addListener(_syncTransform);
  }

  @override
  void detach() {
    _controller.removeListener(_syncTransform);
    super.detach();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    _layingOutChild = true;
    child?.layout(BoxConstraints.tight(size));
    _layingOutChild = false;
    _applyGeometry(size);
  }
}

/// What a [ViewportImage]'s child paints over the viewport: a decoded
/// frame — its size in logical pixels, as `paintImage` measures it, and
/// its fit — or, with no frame, something whose extent cannot be told.
typedef _Painted = ({({Size size, BoxFit fit})? frame});

/// Marks [child] — the frame an [Image] hands its `frameBuilder` — as an
/// image the enclosing [ZoomableViewport] bounds a pan by: the pan stops
/// at the edges of the topmost one painting a frame, as it is painted.
/// Where none is (loading, an error widget in its place, a frame without
/// pixels to measure as a web image shown through an HTML element), the
/// viewport bounds the pan.
class ViewportImage extends SingleChildRenderObjectWidget {
  const ViewportImage({
    super.key,
    this.placeholder = false,
    required Widget super.child,
  });

  /// Whether this image only stands in underneath another: it bounds the
  /// pan while no other image of the viewport shows anything.
  final bool placeholder;

  /// What [child] paints: a frame, read from the [RawImage] an [Image]
  /// built for it; null for an [Image] with no frame yet, which paints
  /// nothing; no frame for anything else.
  static _Painted? _paintedBy(Widget? child) => switch (child) {
    Semantics(:final child?) => _paintedBy(child),
    RawImage(image: null) => null,
    RawImage(:final image?, :final scale, :final fit?) => (
      frame: (size: Size(image.width / scale, image.height / scale), fit: fit),
    ),
    _ => (frame: null),
  };

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _RenderViewportImage(placeholder, _paintedBy(child));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderViewportImage)
      ..placeholder = placeholder
      ..painted = _paintedBy(child);
  }
}

class _RenderViewportImage extends RenderProxyBox {
  _RenderViewportImage(this._placeholder, this._painted);

  bool _placeholder;
  set placeholder(bool value) {
    if (value == _placeholder) return;
    _placeholder = value;
    if (_viewport != null) markNeedsLayout();
  }

  _Painted? _painted;
  set painted(_Painted? value) {
    if (value == _painted) return;
    _painted = value;
    if (_viewport != null) markNeedsLayout();
  }

  /// The viewport this image is attached under, if any: a Hero shuttle
  /// flies it in the overlay, under none.
  _RenderViewportTransform? _viewport;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    for (var node = parent; node != null; node = node.parent) {
      if (node is _RenderViewportTransform) {
        _viewport = node.._images.add(this);
        markNeedsLayout();
        return;
      }
    }
  }

  @override
  void detach() {
    _viewport
      ?.._images.remove(this)
      .._imageDetached();
    _viewport = null;
    super.detach();
  }

  // What this image paints changes no layout of its own. It is marked for
  // layout to tell the viewport during layout, where the viewport applies
  // its geometry — whether a build or a layout builder's rebuild, above
  // or below the viewport, changed this image.
  @override
  void performLayout() {
    super.performLayout();
    _viewport?._imageLaidOut();
  }
}

// ---------------------------------------------------------------------------
// Arena-aware scale recognizer.
//
// Behaves like [ScaleGestureRecognizer] but, once a single pointer's
// dominant direction is resolvable, applies the [verdictAt] gate:
// release → stop tracking so the next arena candidate (e.g. a parent
// PageView) wins; claim → accept immediately at hit-slop, before
// ancestor drag recognizers; compete → normal arena rules.
// ---------------------------------------------------------------------------

class _ArenaAwareScaleRecognizer extends ScaleGestureRecognizer {
  // trackpadScrollCausesScale is set by the owning state, mirroring
  // its wheel-zoom knob.
  _ArenaAwareScaleRecognizer({super.debugOwner, required this.verdictAt});

  final ViewfinderPanGate verdictAt;

  final Map<int, _TrackedPointer> _tracked = <int, _TrackedPointer>{};
  bool _resolved = false;
  // Set once the arena has been won (either by the base recognizer's
  // own movement acceptance or by the eager claim below). An accepted
  // gesture can no longer be yielded — rejecting a pointer whose arena
  // is already closed would just kill the drag without handing it to
  // anyone — so the gate must not re-engage, e.g. for the remaining
  // finger after a two-finger pinch lifts down to one.
  bool _accepted = false;

  @override
  void acceptGesture(int pointer) {
    _accepted = true;
    super.acceptGesture(pointer);
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _tracked[event.pointer] = _TrackedPointer(
      startPosition: event.localPosition,
      kind: event.kind,
    );
    super.addAllowedPointer(event);
  }

  /// Movement that confirms two fingers as a pinch/pan. Well under an
  /// ancestor drag's kTouchSlop (18) — without the eager claim the
  /// pager would win the arena off finger 1's drift, because the scale
  /// recognizer's own acceptance waits for the focal point (the finger
  /// average) to cross the larger pan-slop.
  static const double _kTwoFingerClaimSlop = 6.0;

  @override
  void handleEvent(PointerEvent event) {
    if (!_resolved &&
        !_accepted &&
        event is PointerMoveEvent &&
        _tracked.length == 1 &&
        _gateYieldedPointer(event)) {
      // The pointer was handed to the arena; don't forward the event.
      return;
    }
    // Two fingers on the content are never a page swipe; claim as soon
    // as the gesture demonstrably moves. Not on the second pointer's
    // down: a motionless two-finger touch must not fire
    // onScaleStart/onScaleEnd or steal taps.
    if (!_accepted && _tracked.length >= 2 && event is PointerMoveEvent) {
      final tp = _tracked[event.pointer];
      if (tp != null &&
          (event.localPosition - tp.startPosition).distance >
              _kTwoFingerClaimSlop) {
        resolve(GestureDisposition.accepted);
      }
    }
    super.handleEvent(event);
  }

  /// Runs the direction gate once the single tracked pointer crosses
  /// hit-slop. Returns `true` when the pointer was yielded to the
  /// arena (the caller must stop processing the event).
  bool _gateYieldedPointer(PointerMoveEvent event) {
    final tp = _tracked[event.pointer];
    if (tp == null) return false;
    final delta = event.localPosition - tp.startPosition;
    final slop = computeHitSlop(tp.kind, gestureSettings);
    if (delta.distance <= slop) return false;
    // Flutter's own convention: strict axis dominance (no weighting);
    // an exact diagonal has no dominant direction — leave the gate
    // armed for the next move instead of latching unresolved.
    final dominant = switch (delta) {
      _ when delta.dx.abs() > delta.dy.abs() =>
        delta.dx >= 0 ? AxisDirection.right : AxisDirection.left,
      _ when delta.dy.abs() > delta.dx.abs() =>
        delta.dy >= 0 ? AxisDirection.down : AxisDirection.up,
      _ => null,
    };
    if (dominant == null) return false;
    _resolved = true;
    switch (verdictAt(dominant)) {
      case ViewfinderPanVerdict.release:
        resolvePointer(event.pointer, .rejected);
        stopTrackingPointer(event.pointer);
        _tracked.remove(event.pointer);
        return true;
      case ViewfinderPanVerdict.claim:
        resolve(.accepted);
      case ViewfinderPanVerdict.compete:
        break;
    }
    return false;
  }

  @override
  void rejectGesture(int pointer) {
    _tracked.remove(pointer);
    super.rejectGesture(pointer);
  }

  @override
  void stopTrackingPointer(int pointer) {
    // The base ScaleGestureRecognizer stops tracking a pointer when it
    // goes up mid-gesture (e.g. one finger of a pinch lifting while the
    // other stays down) — without this hook the lifted pointer's entry
    // would leak in [_tracked], so the `length == 1` gate above would
    // never re-engage for the remaining finger.
    _tracked.remove(pointer);
    super.stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _tracked.clear();
    _resolved = false;
    _accepted = false;
    super.didStopTrackingLastPointer(pointer);
  }
}

class _TrackedPointer {
  _TrackedPointer({required this.startPosition, required this.kind});
  final Offset startPosition;
  final PointerDeviceKind kind;
}

// ---------------------------------------------------------------------------
// Double-tap-drag recognizer.
//
// State machine: idle → tap1Down → tap1Up (within double-tap window) →
// tap2Down (within double-tap window) → dragging.  Once dragging, every
// pointer move is forwarded to [onDragUpdate] until release.
//
// Semantics match iOS Photos: double-tap and hold, then slide the finger
// up or down to zoom continuously.
// ---------------------------------------------------------------------------

typedef DoubleTapDragStart = void Function(Offset localPosition);
typedef DoubleTapDragUpdate = void Function(Offset localPosition);
typedef DoubleTapDragEnd = void Function();

@visibleForTesting
class DoubleTapDragRecognizer extends OneSequenceGestureRecognizer {
  DoubleTapDragRecognizer({super.debugOwner});

  DoubleTapDragStart? onDragStart;
  DoubleTapDragUpdate? onDragUpdate;
  DoubleTapDragEnd? onDragEnd;

  /// Axis a surrounding pager scrolls on; a drag dominant along it is
  /// yielded as a page swipe instead of becoming a zoom drag. Null
  /// (standalone viewer) keeps every direction.
  Axis? yieldAxis;

  _State _state = _State.idle;
  Offset? _firstTapPosition;
  Duration? _firstTapUpTimestamp;
  Offset? _secondTapStart;
  int? _activePointer;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_state == _State.idle) {
      _state = _State.tap1Down;
      _firstTapPosition = event.localPosition;
      _activePointer = event.pointer;
      startTrackingPointer(event.pointer, event.transform);
    } else if (_state == _State.tap1Up) {
      // Use the pointer event's own timeStamp so we're not subject to
      // system clock skew or fake-async in tests.
      final elapsed = event.timeStamp - _firstTapUpTimestamp!;
      final drift = (event.localPosition - _firstTapPosition!).distance;
      if (elapsed <= kDoubleTapTimeout && drift <= kDoubleTapSlop) {
        // Don't accept yet — wait to see if the user starts dragging.
        // If they release without moving, resolve rejected so the
        // surrounding GestureDetector.onDoubleTap can win instead.
        _state = _State.tap2Down;
        _secondTapStart = event.localPosition;
        _activePointer = event.pointer;
        startTrackingPointer(event.pointer, event.transform);
      } else {
        _reset();
        _state = _State.tap1Down;
        _firstTapPosition = event.localPosition;
        _activePointer = event.pointer;
        startTrackingPointer(event.pointer, event.transform);
      }
    } else if (_state == _State.tap2Down || _state == _State.dragging) {
      // A second pointer arrived mid-tap2 or mid-drag. That means the
      // user is actually trying to pinch, not single-finger-drag after
      // a double tap. Yield immediately so ScaleGestureRecognizer can
      // claim both pointers.
      resolve(.rejected);
      _reset();
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _activePointer) return;

    switch (event) {
      case final PointerMoveEvent move:
        _handleMove(move);
      case final PointerUpEvent up:
        _handleUp(up);
      case PointerCancelEvent():
        if (_state == _State.dragging) onDragEnd?.call();
        resolve(.rejected);
        stopTrackingPointer(event.pointer);
      default:
        break;
    }
  }

  void _handleMove(PointerMoveEvent event) {
    if (_state == _State.dragging) {
      onDragUpdate?.call(event.localPosition);
    } else if (_state == _State.tap2Down && _secondTapStart != null) {
      final delta = event.localPosition - _secondTapStart!;
      if (delta.distance > kTouchSlop) {
        // A pager-axis-dominant motion is a page swipe that merely
        // followed a tap (chrome toggle) within the double-tap window
        // — yield it. The zoom drag itself stays vertical by
        // convention regardless of the pager axis.
        final dominant = delta.dx.abs() > delta.dy.abs()
            ? Axis.horizontal
            : Axis.vertical;
        if (dominant == yieldAxis) {
          resolve(.rejected);
          stopTrackingPointer(event.pointer);
          _reset();
          return;
        }
        _state = _State.dragging;
        resolve(.accepted);
        onDragStart?.call(_secondTapStart!);
        onDragUpdate?.call(event.localPosition);
      }
    } else if (_state == _State.tap1Down && _firstTapPosition != null) {
      final drift = (event.localPosition - _firstTapPosition!).distance;
      // If the user moved more than a touch-slop during tap 1, this
      // is a pan, not a tap. Yield so the scale recognizer can claim.
      if (drift > kTouchSlop) {
        resolve(.rejected);
        stopTrackingPointer(event.pointer);
      }
    }
  }

  void _handleUp(PointerUpEvent event) {
    if (_state == _State.tap1Down) {
      _state = _State.tap1Up;
      _firstTapUpTimestamp = event.timeStamp;
      // Yield pointer 1's arena so ambient Tap/DoubleTap recognizers
      // can fire for a plain single tap. DTD's own state survives
      // across the gap, ready to claim a possible second tap (which
      // starts its own arena).
      resolve(.rejected);
      stopTrackingPointer(event.pointer);
    } else if (_state == _State.tap2Down) {
      // Second tap released without drag → this is a plain double-tap.
      // Back out so the parent GestureDetector's onDoubleTap can win.
      resolve(.rejected);
      stopTrackingPointer(event.pointer);
    } else if (_state == _State.dragging) {
      onDragEnd?.call();
      stopTrackingPointer(event.pointer);
    }
  }

  void _reset() {
    _state = _State.idle;
    _firstTapPosition = null;
    _firstTapUpTimestamp = null;
    _secondTapStart = null;
    _activePointer = null;
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    // [tap1Up] is intentionally preserved across the inter-tap gap — no
    // pointer is tracked while we wait for the second tap. All other
    // states are "done" when the last pointer stops.
    if (_state != _State.tap1Up) _reset();
  }

  @override
  String get debugDescription => 'doubleTapDrag';

  @override
  void rejectGesture(int pointer) {
    // Arena rejection: another recognizer won this pointer.
    // Preserve the "between taps" state so a still-pending second tap
    // can still upgrade us; otherwise clear local state.
    if (_state == _State.dragging) onDragEnd?.call();
    if (_state != _State.tap1Up) _reset();
    super.rejectGesture(pointer);
  }
}

enum _State { idle, tap1Down, tap1Up, tap2Down, dragging }

// ---------------------------------------------------------------------------
// Fling: Flutter FrictionSimulations for X, Y and scale, and the spring
// back of what the gesture let go past the bounds. The runner is itself
// the Simulation the controller animates with: its position is the
// elapsed time, which [FlingRunner.matrixAt] and [FlingRunner.giveAt] map
// to the matrix, and it is done once all of them come to rest.
// ---------------------------------------------------------------------------

@visibleForTesting
class FlingRunner extends Simulation {
  FlingRunner({
    required this.startMatrix,
    required Offset position,
    required Offset velocity,
    required double drag,
    required this.startScale,
    required double scaleVelocity,
    required this.focal,
    required this.minScale,
    required this.maxScale,
    this.give = Offset.zero,
  }) : simX = FrictionSimulation(drag, position.dx, velocity.dx),
       simY = FrictionSimulation(drag, position.dy, velocity.dy),
       simScale = FrictionSimulation(drag, startScale, scaleVelocity);

  final Matrix4 startMatrix;
  final FrictionSimulation simX;
  final FrictionSimulation simY;
  final FrictionSimulation simScale;
  final double startScale;
  final double minScale;
  final double maxScale;
  final Offset focal;

  /// How far past the bounds the gesture let the content go, on top of
  /// [startMatrix]: it springs back as [ViewportController.settle] would
  /// take it, while the rest glides.
  final Offset give;

  static final double _settleSeconds =
      kViewportSettleDuration.inMicroseconds / Duration.microsecondsPerSecond;

  @override
  double x(double time) => time;

  @override
  double dx(double time) => 1.0;

  @override
  bool isDone(double time) =>
      simX.isDone(time) &&
      simY.isDone(time) &&
      simScale.isDone(time) &&
      (give == Offset.zero || time >= _settleSeconds);

  /// What is left of [give] at [t].
  Offset giveAt(double t) =>
      give *
      (1 - Curves.easeOutCubic.transform(math.min(t / _settleSeconds, 1)));

  Matrix4 matrixAt(double t) {
    // Scale change since release, applied as a delta around the focal
    // point captured at release.
    final scaleNow = simScale.x(t).clamp(minScale, maxScale);
    final scaleFactor = scaleNow / startScale;
    final delta = scaleAroundFocal(focal: focal, scale: scaleFactor);
    final m = delta.multiplied(startMatrix);

    // Pan displacement from gesture-end to t, layered on top of the
    // scaled matrix's translation.
    m.storage[12] += simX.x(t) - simX.x(0);
    m.storage[13] += simY.x(t) - simY.x(0);

    return m;
  }
}
