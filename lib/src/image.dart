import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/hero.dart';
import 'package:viewfinder/src/initial_scale.dart';
import 'package:viewfinder/src/internal/captured_scope.dart';
import 'package:viewfinder/src/internal/colors.dart' as colors;
import 'package:viewfinder/src/internal/content_provider.dart';
import 'package:viewfinder/src/internal/hero_shuttle.dart';
import 'package:viewfinder/src/internal/matrix_utils.dart';
import 'package:viewfinder/src/internal/pager_scope.dart';
import 'package:viewfinder/src/internal/zoomable_viewport.dart';
import 'package:viewfinder/src/pan_boundary.dart';
import 'package:viewfinder/src/pan_gate.dart';

export 'package:viewfinder/src/internal/zoomable_viewport.dart'
    show kViewfinderDefaultFlingDrag;

/// Callback fired with the current transformation scale, expressed
/// relative to the initial scale (`1.0` = the [ViewfinderInitialScale]
/// baseline).
typedef ViewfinderScaleChanged = void Function(double scale);

/// Coalesced per-tick snapshot shared between the view state and
/// [ViewfinderImageController]: the scale state plus the four
/// directional swipe gates.
typedef _SwipeSignals = ({
  ViewfinderScaleState scale,
  bool fits,
  bool left,
  bool right,
  bool up,
  bool down,
});

/// A single zoomable, pannable viewer for images or arbitrary widgets.
///
/// Pinch zoom, pan, and double-tap zoom are delegated to
/// [InteractiveViewer] + a light custom double-tap handler. Suitable as a
/// standalone viewer or as a page inside `Viewfinder`.
///
/// Construct via the [ViewfinderImage.new] (image-backed) or
/// [ViewfinderImage.child] factories. The runtime type of an instance
/// is a package-internal subclass; `find.byType(ViewfinderImage)` in
/// widget tests will therefore not match — use
/// `find.byWidgetPredicate((w) => w is ViewfinderImage)`.
sealed class ViewfinderImage extends StatefulWidget {
  const ViewfinderImage._({
    super.key,
    this.initialScale = const .contain(),
    this.doubleTapScales = const [1.0, 2.5, 5.0],
    this.minScale = 1.0,
    this.maxScale = 8.0,
    this.backgroundColor = colors.black,
    this.hero,
    this.onScaleChanged,
    this.onScaleStart,
    this.onScaleEnd,
    this.onTap,
    this.onTapUp,
    this.onTapDown,
    this.onLongPress,
    this.onLongPressStart,
    this.onSecondaryTapUp,
    this.controller,
    this.panEnabled = true,
    this.scaleEnabled = true,
    this.rotateEnabled = false,
    this.panGate,
    this.interactionEndFrictionCoefficient = kViewfinderDefaultFlingDrag,
    this.semanticLabel,
    this.rubberBandPan = true,
    this.doubleTapDragZoom = true,
    this.enableMouseWheelZoom = true,
  }) : assert(minScale > 0),
       assert(maxScale >= minScale),
       assert(
         minScale <= 1.0,
         'minScale is relative to the initial scale (1.0 = the '
         'ViewfinderInitialScale baseline). A value above 1.0 would put '
         'the initial state below the minimum bound.',
       ),
       assert(
         maxScale >= 1.0,
         'maxScale is relative to the initial scale (1.0 = the '
         'ViewfinderInitialScale baseline). A value below 1.0 would put '
         'the initial state above the maximum bound.',
       ),
       assert(interactionEndFrictionCoefficient > 0);

  /// Displays an [ImageProvider]. The most common constructor.
  ///
  /// `panBoundary` decides what a zoomed pan stops at; see
  /// [ViewfinderPanBoundary].
  const factory ViewfinderImage({
    Key? key,
    required ImageProvider image,
    ImageProvider? thumbImage,
    ViewfinderInitialScale initialScale,
    List<double> doubleTapScales,
    double minScale,
    double maxScale,
    Color backgroundColor,
    ViewfinderHero? hero,
    FilterQuality filterQuality,
    ImageLoadingBuilder? loadingBuilder,
    ImageErrorWidgetBuilder? errorBuilder,
    ViewfinderScaleChanged? onScaleChanged,
    GestureScaleStartCallback? onScaleStart,
    GestureScaleEndCallback? onScaleEnd,
    GestureTapCallback? onTap,
    GestureTapUpCallback? onTapUp,
    GestureTapDownCallback? onTapDown,
    GestureLongPressCallback? onLongPress,
    GestureLongPressStartCallback? onLongPressStart,
    GestureTapUpCallback? onSecondaryTapUp,
    ViewfinderImageController? controller,
    bool panEnabled,
    bool scaleEnabled,
    bool rotateEnabled,
    ViewfinderPanGate? panGate,
    double interactionEndFrictionCoefficient,
    String? semanticLabel,
    Duration thumbCrossFadeDuration,
    Curve thumbCrossFadeCurve,
    bool gaplessPlayback,
    bool rubberBandPan,
    ViewfinderPanBoundary panBoundary,
    bool doubleTapDragZoom,
    bool enableMouseWheelZoom,
  }) = ViewfinderProviderImage;

  /// Displays an arbitrary [child] widget instead of an image.
  ///
  /// [contentKey] identifies the rendered content. When the parent
  /// rebuilds with a different [contentKey] the in-page pan/zoom is
  /// reset, so a re-ordered slot does not leak the previous photo's
  /// transform. The image-backed variant gets this for free from the
  /// `ImageProvider`'s `==`; for `.child` the rendered widget identity
  /// is unreliable (inline `Text(...)` etc. are fresh every rebuild),
  /// so the caller supplies a stable handle. For a single static
  /// `.child`, any constant works (e.g. `contentKey: 'main'`).
  ///
  /// The viewport bounds a zoomed pan, because the viewer cannot tell
  /// where [child] paints inside it, so there is no `panBoundary` (see
  /// [ViewfinderPanBoundary]).
  const factory ViewfinderImage.child({
    Key? key,
    required Widget child,
    required Object contentKey,
    ViewfinderInitialScale initialScale,
    List<double> doubleTapScales,
    double minScale,
    double maxScale,
    Color backgroundColor,
    ViewfinderHero? hero,
    ViewfinderScaleChanged? onScaleChanged,
    GestureScaleStartCallback? onScaleStart,
    GestureScaleEndCallback? onScaleEnd,
    GestureTapCallback? onTap,
    GestureTapUpCallback? onTapUp,
    GestureTapDownCallback? onTapDown,
    GestureLongPressCallback? onLongPress,
    GestureLongPressStartCallback? onLongPressStart,
    GestureTapUpCallback? onSecondaryTapUp,
    ViewfinderImageController? controller,
    bool panEnabled,
    bool scaleEnabled,
    bool rotateEnabled,
    ViewfinderPanGate? panGate,
    double interactionEndFrictionCoefficient,
    String? semanticLabel,
    bool rubberBandPan,
    bool doubleTapDragZoom,
    bool enableMouseWheelZoom,
  }) = ViewfinderChildImage;

  /// Initial scale applied before any user interaction.
  final ViewfinderInitialScale initialScale;

  /// Ladder of scales cycled by double-tap, relative to the initial
  /// scale (`1.0` = the [ViewfinderInitialScale] baseline). `[]`
  /// disables double-tap; a two-element list behaves as a toggle;
  /// three or more cycle.
  final List<double> doubleTapScales;

  /// Whether double-tap zoom is on at all. An empty [doubleTapScales]
  /// disables both flavors — the tap and the drag.
  bool get doubleTapEnabled => doubleTapScales.isNotEmpty;

  /// Smallest allowed scale, relative to the initial scale (`1.0` =
  /// the [ViewfinderInitialScale] baseline). Must be `<= 1.0` so the
  /// initial state itself stays within bounds.
  final double minScale;

  /// Largest allowed scale, relative to the initial scale (`1.0` =
  /// the [ViewfinderInitialScale] baseline). Must be `>= 1.0` so the
  /// initial state itself stays within bounds.
  final double maxScale;

  /// Color painted behind the image.
  final Color backgroundColor;

  /// Optional Hero animation config.
  final ViewfinderHero? hero;

  /// Per-frame scale callback. See [ViewfinderScaleChanged].
  final ViewfinderScaleChanged? onScaleChanged;

  /// Fired when a pinch / pan / rotate gesture begins. Useful for
  /// haptic feedback or analytics.
  final GestureScaleStartCallback? onScaleStart;

  /// Fired when a pinch / pan / rotate gesture ends. Useful for
  /// analytics or paired-haptic feedback.
  final GestureScaleEndCallback? onScaleEnd;

  /// Tap callbacks forwarded to the internal [GestureDetector] using
  /// Flutter's standard typedefs, so callers can listen for taps without
  /// stacking another [GestureDetector] on top.
  final GestureTapCallback? onTap;

  /// See [onTap].
  final GestureTapUpCallback? onTapUp;

  /// See [onTap].
  final GestureTapDownCallback? onTapDown;

  /// Fired on a long-press — the standard mobile entry point for
  /// save / share / context actions. Only registered when non-null,
  /// so the default gesture arena is unchanged otherwise.
  final GestureLongPressCallback? onLongPress;

  /// Like [onLongPress] but carries the press position, for anchoring
  /// a context menu.
  final GestureLongPressStartCallback? onLongPressStart;

  /// Fired on a secondary-button tap (mouse right-click) with the tap
  /// position — the desktop / web counterpart of [onLongPress].
  final GestureTapUpCallback? onSecondaryTapUp;

  /// Optional [ViewfinderImageController] for state-level observation
  /// and programmatic transform changes.
  final ViewfinderImageController? controller;

  /// Whether single-pointer panning is honored.
  final bool panEnabled;

  /// Whether pinch / wheel scaling is honored.
  final bool scaleEnabled;

  /// When true, two-finger rotation is honored. Default false to keep
  /// the photo upright, matching standard photo-viewer behavior.
  final bool rotateEnabled;

  /// Gate consulted once a single-pointer pan's dominant direction is
  /// known, with the direction of the finger motion. Lets an embedding
  /// integration release a drag to an ancestor scrollable (the gallery
  /// hands edge pans to its `PageView` this way) or claim it before
  /// ancestor recognizers accept. `null` behaves as
  /// [ViewfinderPanVerdict.compete].
  final ViewfinderPanGate? panGate;

  /// Post-release fling drag coefficient. Default
  /// [kViewfinderDefaultFlingDrag] = `0.0000135` is tuned for a smooth,
  /// gradual deceleration on a zoomed photo. It is the fraction of the
  /// velocity kept per second, so higher values glide longer (e.g.
  /// `0.015`, or `0.135` for a glide as long as an iOS scroll's).
  final double interactionEndFrictionCoefficient;

  /// Semantic label used by screen readers.
  final String? semanticLabel;

  /// When `true` (default), pulling a zoomed image past its boundary
  /// shows live elastic over-pan that diminishes with distance, then
  /// snaps back on release. When `false`, the image hard-clamps at the
  /// boundary with no elastic give.
  final bool rubberBandPan;

  /// When `true` (default), a double-tap followed by a vertical drag
  /// continuously zooms around the tap point (iOS Photos style). Has
  /// no effect when [doubleTapScales] is empty — an empty ladder
  /// disables both double-tap flavors.
  final bool doubleTapDragZoom;

  /// Whether scroll-style input — mouse wheel and trackpad two-finger
  /// scroll — zooms around the pointer. Disable when embedding the
  /// viewer in a scrollable page that should keep receiving scroll
  /// events. Pinch (touch, trackpad, or browser pinch) zooms
  /// regardless.
  final bool enableMouseWheelZoom;

  @override
  State<ViewfinderImage> createState() => _ViewfinderImageState();
}

/// `ImageProvider`-backed [ViewfinderImage] variant.
final class ViewfinderProviderImage extends ViewfinderImage {
  /// Creates a provider-backed [ViewfinderImage]. Most callers go
  /// through the [ViewfinderImage.new] factory instead.
  const ViewfinderProviderImage({
    super.key,
    required this.image,
    this.thumbImage,
    super.initialScale,
    super.doubleTapScales,
    super.minScale,
    super.maxScale,
    super.backgroundColor,
    super.hero,
    this.filterQuality = .medium,
    this.loadingBuilder,
    this.errorBuilder,
    super.onScaleChanged,
    super.onScaleStart,
    super.onScaleEnd,
    super.onTap,
    super.onTapUp,
    super.onTapDown,
    super.onLongPress,
    super.onLongPressStart,
    super.onSecondaryTapUp,
    super.controller,
    super.panEnabled,
    super.scaleEnabled,
    super.rotateEnabled,
    super.panGate,
    super.interactionEndFrictionCoefficient,
    super.semanticLabel,
    super.rubberBandPan,
    this.panBoundary = .image,
    super.doubleTapDragZoom,
    super.enableMouseWheelZoom,
    this.thumbCrossFadeDuration = const .new(milliseconds: 200),
    this.thumbCrossFadeCurve = Curves.easeOut,
    this.gaplessPlayback = true,
  }) : super._();

  /// Provider rendered as the main image.
  final ImageProvider image;

  /// Optional low-resolution image displayed while [image] is loading.
  /// As soon as the main image's first frame decodes, we cross-fade to
  /// it. Nothing is shown if both thumb and main fail to load — the
  /// usual [errorBuilder] still fires for the main image.
  final ImageProvider? thumbImage;

  /// Filter quality forwarded to the underlying [Image]. See
  /// [Image.filterQuality].
  final FilterQuality filterQuality;

  /// Loading builder forwarded to the underlying [Image]. See
  /// [Image.loadingBuilder].
  final ImageLoadingBuilder? loadingBuilder;

  /// Error builder forwarded to the underlying [Image]. See
  /// [Image.errorBuilder].
  final ImageErrorWidgetBuilder? errorBuilder;

  /// Cross-fade duration from [thumbImage] to [image].
  final Duration thumbCrossFadeDuration;

  /// Easing curve applied to the [thumbImage] -> [image] cross-fade.
  /// Defaults to [Curves.easeOut].
  final Curve thumbCrossFadeCurve;

  /// Forwarded to [Image.gaplessPlayback]. When `true` (default), keeps
  /// showing the previous frame while a new [image] decodes; when
  /// `false`, briefly shows nothing during the swap.
  final bool gaplessPlayback;

  /// What bounds a zoomed pan, and where a page swipe takes over: the
  /// photo as painted ([ViewfinderPanBoundary.image], default) or the
  /// viewport-sized canvas it is fitted into, letterbox included
  /// ([ViewfinderPanBoundary.viewport]). [ViewfinderImageController]'s
  /// `contentFits` and `canSwipeToward` measure the same bounds.
  final ViewfinderPanBoundary panBoundary;
}

/// Custom-widget [ViewfinderImage] variant.
final class ViewfinderChildImage extends ViewfinderImage {
  /// Creates a child-widget [ViewfinderImage]. Most callers go through
  /// the [ViewfinderImage.child] factory instead.
  const ViewfinderChildImage({
    super.key,
    required this.child,
    required this.contentKey,
    super.initialScale,
    super.doubleTapScales,
    super.minScale,
    super.maxScale,
    super.backgroundColor,
    super.hero,
    super.onScaleChanged,
    super.onScaleStart,
    super.onScaleEnd,
    super.onTap,
    super.onTapUp,
    super.onTapDown,
    super.onLongPress,
    super.onLongPressStart,
    super.onSecondaryTapUp,
    super.controller,
    super.panEnabled,
    super.scaleEnabled,
    super.rotateEnabled,
    super.panGate,
    super.interactionEndFrictionCoefficient,
    super.semanticLabel,
    super.rubberBandPan,
    super.doubleTapDragZoom,
    super.enableMouseWheelZoom,
  }) : super._();

  /// Widget rendered for this view.
  final Widget child;

  /// Stable identity for [child]; see [ViewfinderImage.child].
  final Object contentKey;
}

class _ViewfinderImageState extends State<ViewfinderImage> {
  late final ViewportController _transformation;
  Offset _lastTapLocalPos = Offset.zero;

  /// Carries the content's state when a Hero comes to wrap it, or goes:
  /// only a gallery's current page has one.
  final GlobalKey _contentKey = GlobalKey();

  static const Duration _kAnimationDuration = Duration(milliseconds: 220);

  @override
  void initState() {
    super.initState();
    _transformation = ViewportController(baseScale: _baseScale)
      ..addListener(_notifyScaleChange);
    // The swipe gates are derived against the viewport and the content's
    // rect in it too.
    _transformation.geometryListenable.addListener(_bumpController);
    widget.controller?._attach(this);
  }

  @override
  void didUpdateWidget(covariant ViewfinderImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._release(this);
      widget.controller?._attach(this);
    }
    _transformation.baseScale = _baseScale;
    // Reset on either an explicit initial-scale change or a content
    // swap. The latter handles the slot-reuse case in galleries: when
    // the parent rebuilds the same index with a different photo,
    // Element reuse keeps this State alive — without an explicit reset
    // the previous photo's pan/zoom would carry over to the new one.
    if (oldWidget.initialScale != widget.initialScale ||
        _isContentSwap(oldWidget, widget)) {
      jumpToInitial();
    } else if (oldWidget.minScale != widget.minScale ||
        oldWidget.maxScale != widget.maxScale) {
      // Narrowed bounds must apply to the live transform too; without
      // this the photo stays out of bounds until the next gesture.
      final clamped = relativeScale.clamp(widget.minScale, widget.maxScale);
      if (clamped != relativeScale) {
        scaleTo(clamped);
      }
    }
  }

  /// A resize changes only a [ResizeImage] wrapper (see
  /// [contentProvider]); it must not reset the user's pan/zoom.
  static bool _isContentSwap(ViewfinderImage a, ViewfinderImage b) =>
      switch ((a, b)) {
        (
          ViewfinderProviderImage(image: final ai),
          ViewfinderProviderImage(image: final bi),
        ) =>
          contentProvider(ai) != contentProvider(bi),
        (
          ViewfinderChildImage(contentKey: final ak),
          ViewfinderChildImage(contentKey: final bk),
        ) =>
          ak != bk,
        // Different runtime variants (provider <-> child) is a swap.
        _ => true,
      };

  @override
  void deactivate() {
    // Detach here (not in dispose) so a tree rearrangement that
    // mounts a new ViewfinderImage at the same controller before the
    // outgoing one is disposed does not leave both states attached
    // briefly. If the framework reactivates this State (a GlobalKey
    // move), [activate] re-attaches; otherwise [dispose] releases.
    widget.controller?._detach(this);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    widget.controller?._reattach(this);
  }

  @override
  void dispose() {
    widget.controller?._release(this);
    _transformation.dispose();
    super.dispose();
  }

  /// Initial-scale baseline. The public scale knobs
  /// ([ViewfinderImage.minScale], [ViewfinderImage.maxScale],
  /// [ViewfinderImage.doubleTapScales], the controller's `scale` /
  /// `animateToScale`) are all expressed relative to this; the
  /// transform matrix itself stores the absolute product.
  double get _baseScale => widget.initialScale.baseScale;

  double get _absMinScale => widget.minScale * _baseScale;

  double get _absMaxScale => widget.maxScale * _baseScale;

  Size get _viewportSize => _transformation.viewportSize;

  Offset get _viewportCenter => _viewportSize.center(Offset.zero);

  Matrix4 _initialMatrix() => _transformation.initialMatrix;

  bool get _reduceMotion =>
      MediaQuery.maybeDisableAnimationsOf(context) == true;

  void _notifyScaleChange() {
    widget.onScaleChanged?.call(relativeScale);
    _bumpController();
  }

  void _bumpController() => widget.controller?._bump(this);

  double get currentScale => xyScale(_transformation.value);

  /// Current scale relative to the initial baseline (1.0 = initial).
  double get relativeScale => currentScale / _baseScale;

  ViewfinderScaleState get scaleState {
    const eps = 0.01;
    return currentScale > _baseScale + eps ? .zoomed : .initial;
  }

  /// Field names are the direction of the finger motion of the
  /// would-be swipe: a finger moving right reveals what lies beyond
  /// the content's *left* edge, so `right` is true when no such room
  /// is left (that edge has met the viewport's, or the content fits).
  ///
  /// The bbox is the content's rect: the painted photo under
  /// [ViewfinderPanBoundary.image], the viewport otherwise.
  ///
  /// Always derived from the bbox — `scaleState` is rotation-blind
  /// (and an initial-scale factor above 1 overflows at its baseline),
  /// so it cannot stand in for "the content fits".
  _SwipeSignals _swipeSignals() {
    final scale = scaleState;
    if (_viewportSize.isEmpty) {
      return (
        scale: scale,
        fits: true,
        left: true,
        right: true,
        up: true,
        down: true,
      );
    }
    const epsilon = 0.5;
    final viewport = _viewportSize;
    final bbox = contentBbox(
      _transformation.value,
      _transformation.contentRect,
    );
    final fitsH = bbox.maxX - bbox.minX <= viewport.width + epsilon;
    final fitsV = bbox.maxY - bbox.minY <= viewport.height + epsilon;
    return (
      scale: scale,
      fits: fitsH && fitsV,
      right: fitsH || bbox.minX >= -epsilon,
      left: fitsH || bbox.maxX <= viewport.width + epsilon,
      down: fitsV || bbox.minY >= -epsilon,
      up: fitsV || bbox.maxY <= viewport.height + epsilon,
    );
  }

  void _animateTo(Matrix4 target) {
    // Clone defensively: the tween must not be shifted by a caller
    // mutating its matrix afterwards.
    final end = target.clone();
    // Honor the platform's reduce-motion setting: jump instead of
    // animating (double-tap zoom, reset, animateToScale/Transform).
    // Before the first layout nothing is on screen to animate yet.
    if (_reduceMotion || !_transformation.hasViewportSize) {
      jumpToTransform(end);
      return;
    }
    _transformation.animateWith(
      _SimilarityTween(
        // Clone the begin endpoint too, for the same reason.
        begin: _transformation.value.clone(),
        end: end,
        center: _viewportCenter,
      ),
      duration: _kAnimationDuration,
    );
  }

  void _handleDoubleTapDown(TapDownDetails d) =>
      _lastTapLocalPos = d.localPosition;

  /// Matrix landing on the absolute scale [clamped]: snaps onto the
  /// initial matrix when the target is the baseline (so a relative
  /// `1.0` always lands back exactly), otherwise scales around [focal].
  Matrix4 _matrixForAbsScale(double clamped, Offset focal) {
    if ((clamped - _baseScale).abs() < 0.001) return _initialMatrix();
    // From where the content is now, so what is under [focal] stays there
    // and a rotation is kept. A degenerate matrix (possible via
    // jumpToTransform) has nothing to keep.
    var current = _transformation.value;
    // A turn in flight is replaced by the zoom: take what is left of it
    // along, or the photo would rest at the angle of this moment.
    if (_transformation.runningTween case final tween?) {
      current = rotateAroundFocal(
        base: current,
        focal: focal,
        radians: rotationOf(tween.transform(1)) - rotationOf(current),
      );
    }
    final scale = xyScale(current);
    final target = scale.isFinite && scale > 0
        ? scaleAroundFocal(
            focal: focal,
            scale: clamped / scale,
          ).multiplied(current)
        : scaleAroundFocal(focal: focal, scale: clamped);
    // A focal near the content's edge, or outside the viewport, would
    // uncover what lies past it: land where a pan would settle instead.
    return clampToViewport(target, _viewportSize, _transformation.contentRect);
  }

  void _handleDoubleTap() {
    final base = _baseScale;
    // The ladder is expressed relative to the initial baseline; walk it
    // in absolute terms so `1.0` always lands back on the initial state.
    final target = nextDoubleTapScale(
      scales: [for (final s in widget.doubleTapScales) s * base],
      currentScale: currentScale,
    );
    final clamped = target.clamp(_absMinScale, _absMaxScale).toDouble();
    _animateTo(_matrixForAbsScale(clamped, _lastTapLocalPos));
  }

  void reset() => _animateTo(_initialMatrix());

  void jumpToInitial() => _transformation.jumpTo(_initialMatrix());

  void scaleTo(double scale, {Offset? focal, bool animate = true}) {
    Matrix4 target() {
      final clamped = (scale * _baseScale)
          .clamp(_absMinScale, _absMaxScale)
          .toDouble();
      return _matrixForAbsScale(clamped, focal ?? _viewportCenter);
    }

    // Before the first layout there is no center to scale around yet:
    // apply at the layout, as `PageController.jumpToPage` does.
    if (!_transformation.hasViewportSize) {
      _transformation.jumpAtLayout(target);
    } else if (animate) {
      _animateTo(target());
    } else {
      jumpToTransform(target());
    }
  }

  Matrix4 get currentTransform => _transformation.value.clone();

  // Clone: holding the caller's instance would let later mutations
  // change the transform without a notification.
  void jumpToTransform(Matrix4 target) =>
      _transformation.jumpTo(target.clone());

  void animateToTransform(Matrix4 target) => _animateTo(target);

  double get rotationAngle => rotationOf(_transformation.value);

  void rotateTo(double radians, {Offset? focal, bool animate = true}) {
    Matrix4 rotated(double delta) => rotateAroundFocal(
      base: _transformation.value.clone(),
      focal: focal ?? _viewportCenter,
      radians: delta,
    );

    // As [scaleTo]: the default focal needs the laid-out viewport.
    if (!_transformation.hasViewportSize) {
      _transformation.jumpAtLayout(() => rotated(radians - rotationAngle));
      return;
    }
    final delta = radians - rotationAngle;
    if (delta.abs() < 1e-9) return;
    if (!animate || _reduceMotion) {
      jumpToTransform(rotated(delta));
      return;
    }
    // Not via _animateTo: _SimilarityTween decomposes about the
    // viewport center, which would let an off-center [focal] drift
    // mid-turn — _RotationTween keeps it pinned every frame. The
    // literal delta is honored, so targets past ±π spin full turns.
    _transformation.animateWith(
      _RotationTween(
        base: _transformation.value.clone(),
        focal: focal ?? _viewportCenter,
        delta: delta,
      ),
      duration: _kAnimationDuration,
    );
  }

  @override
  Widget build(BuildContext context) => _ImageBody(
    owner: this,
    spec: widget,
    transformation: _transformation,
    onDoubleTapDown: widget.doubleTapEnabled ? _handleDoubleTapDown : null,
    onDoubleTap: widget.doubleTapEnabled ? _handleDoubleTap : null,
  );
}

/// Tween between two similarity transforms (uniform scale + rotation +
/// translation), interpolating each component in its own space about
/// [center] and taking the shortest angular path.
///
/// [Matrix4Tween] lerps raw matrix entries, which shrinks rotations
/// along the chord — a 90° difference dips to ~0.71× scale mid-flight.
/// For rotation-free endpoints the result is identical to the entry
/// lerp. Endpoints that are not similarities (skew or non-uniform
/// scale, possible via `jumpToTransform`) cannot be decomposed and
/// fall back to the entry lerp. Both paths land exactly on `end`.
class _SimilarityTween extends Animatable<Matrix4> {
  _SimilarityTween({
    required Matrix4 begin,
    required Matrix4 end,
    required this.center,
  }) : _beginRaw = begin,
       _endRaw = end,
       _componentwise = _isSimilarity(begin) && _isSimilarity(end),
       _begin = _decompose(begin, center),
       _end = _decompose(end, center) {
    var d = _end.angle - _begin.angle;
    if (d > math.pi) d -= 2 * math.pi;
    if (d < -math.pi) d += 2 * math.pi;
    _angleDelta = d;
  }

  final Offset center;
  final Matrix4 _beginRaw;
  final Matrix4 _endRaw;
  final bool _componentwise;
  final ({double scale, double angle, double tx, double ty}) _begin;
  final ({double scale, double angle, double tx, double ty}) _end;
  late final double _angleDelta;

  static bool _isSimilarity(Matrix4 m) {
    final s = m.storage;
    final a = s[0], b = s[1], c = s[4], d = s[5];
    final len0 = a * a + b * b;
    final len1 = c * c + d * d;
    final n = math.max(len0, len1);
    if (n == 0) return false;
    const eps = 1e-6;
    // Equal-length orthogonal columns with positive determinant:
    // uniform scale × rotation, no skew or reflection.
    return (len0 - len1).abs() <= eps * n &&
        (a * c + b * d).abs() <= eps * n &&
        a * d - b * c > 0;
  }

  static ({double scale, double angle, double tx, double ty}) _decompose(
    Matrix4 m,
    Offset c,
  ) {
    // Conjugate about the center so the rotation pivots there.
    final conj = Matrix4.identity()
      ..translateByDouble(-c.dx, -c.dy, 0, 1)
      ..multiply(m)
      ..translateByDouble(c.dx, c.dy, 0, 1);
    return (
      scale: xyScale(conj),
      angle: rotationOf(conj),
      tx: conj.storage[12],
      ty: conj.storage[13],
    );
  }

  @override
  Matrix4 transform(double t) {
    if (t <= 0.0) return _beginRaw.clone();
    if (t >= 1.0) return _endRaw.clone();
    if (!_componentwise) {
      final m = Matrix4.zero();
      for (var i = 0; i < 16; i++) {
        m.storage[i] =
            _beginRaw.storage[i] +
            (_endRaw.storage[i] - _beginRaw.storage[i]) * t;
      }
      return m;
    }
    final scale = _begin.scale + (_end.scale - _begin.scale) * t;
    final angle = _begin.angle + _angleDelta * t;
    final tx = _begin.tx + (_end.tx - _begin.tx) * t;
    final ty = _begin.ty + (_end.ty - _begin.ty) * t;
    final ca = math.cos(angle) * scale;
    final sa = math.sin(angle) * scale;
    return Matrix4.identity()
      ..translateByDouble(center.dx, center.dy, 0, 1)
      ..multiply(Matrix4(ca, sa, 0, 0, -sa, ca, 0, 0, 0, 0, 1, 0, tx, ty, 0, 1))
      ..translateByDouble(-center.dx, -center.dy, 0, 1);
  }
}

/// Animates a rotation in angle space on top of [base].
class _RotationTween extends Animatable<Matrix4> {
  _RotationTween({
    required this.base,
    required this.focal,
    required this.delta,
  });

  final Matrix4 base;
  final Offset focal;
  final double delta;

  @override
  Matrix4 transform(double t) =>
      rotateAroundFocal(base: base, focal: focal, radians: delta * t);
}

/// The viewer's content, keyed by [owner] so that it keeps its state.
///
/// A Hero flight may build the Hero's child a second time, in the
/// Navigator's overlay (an app's `flightShuttleBuilder` that returns it,
/// Flutter's own shuttle). That copy goes without the key, which only one
/// widget at a time may have.
class _KeptContent extends StatelessWidget {
  const _KeptContent({required this.owner, required this.child});

  final _ViewfinderImageState owner;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      identical(context.findAncestorStateOfType<_ViewfinderImageState>(), owner)
      ? KeyedSubtree(key: owner._contentKey, child: child)
      : child;
}

class _ImageBody extends StatelessWidget {
  const _ImageBody({
    required this.owner,
    required this.spec,
    required this.transformation,
    required this.onDoubleTapDown,
    required this.onDoubleTap,
  });

  final _ViewfinderImageState owner;
  final ViewfinderImage spec;
  final ViewportController transformation;

  /// Null with double-tap zoom off: registering a double-tap
  /// recognizer would hold every single tap for the double-tap window.
  final GestureTapDownCallback? onDoubleTapDown;
  final GestureTapCallback? onDoubleTap;

  /// Default flight shuttle for provider-backed viewers. Flutter's own
  /// default flies the destination hero's child, so a pop flight
  /// renders the app-side widget (typically a cover-fit thumbnail)
  /// stretched across the viewer's rect — a visible jump against the
  /// viewer's fit. Fly the viewer's rendering instead; with
  /// [ViewfinderHero.thumbnailFit] set, interpolate toward the
  /// thumbnail's fit so the other end lands exactly too.
  HeroFlightShuttleBuilder? _defaultShuttle(ViewfinderHero hero) {
    if (spec case final ViewfinderProviderImage spec) {
      // The flight builds in the Navigator's overlay, outside the route's
      // own scopes and themes, where the app's builders may not work: they
      // stay on the page. An error the page shows is not reported from
      // here either.
      final ImageErrorWidgetBuilder? errorBuilder = spec.errorBuilder == null
          ? null
          : (_, _, _) => const SizedBox.shrink();
      return (context, animation, direction, fromContext, toContext) {
        if (hero.thumbnailFit case final thumbnailFit?) {
          return HeroCrossFitShuttle(
            image: spec.image,
            thumb: spec.thumbImage,
            errorBuilder: errorBuilder,
            viewerFit: spec.initialScale.boxFit,
            thumbnailFit: thumbnailFit,
            animation: animation,
            direction: direction,
            filterQuality: spec.filterQuality,
          );
        }
        return _ImageWithOptionalThumb(
          image: spec.image,
          thumb: spec.thumbImage,
          boundsPan: false,
          boxFit: spec.initialScale.boxFit,
          filterQuality: spec.filterQuality,
          loadingBuilder: null,
          errorBuilder: errorBuilder,
          thumbCrossFadeDuration: spec.thumbCrossFadeDuration,
          thumbCrossFadeCurve: spec.thumbCrossFadeCurve,
          semanticLabel: null,
          gaplessPlayback: true,
        );
      };
    }
    return null;
  }

  /// Flutter's own default shuttle (`Hero`'s, which is private): the
  /// destination hero's child, its padding tweened between the two
  /// routes'.
  static Widget _flutterDefaultShuttle(
    BuildContext flightContext,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext fromContext,
    BuildContext toContext,
  ) {
    final toHero = toContext.widget as Hero;
    final to = MediaQuery.maybeOf(toContext);
    final from = MediaQuery.maybeOf(fromContext);
    if (to == null || from == null) return toHero.child;
    final tween = direction == HeroFlightDirection.push
        ? EdgeInsetsTween(begin: from.padding, end: to.padding)
        : EdgeInsetsTween(begin: to.padding, end: from.padding);
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) => MediaQuery(
        data: to.copyWith(padding: tween.evaluate(animation)),
        child: toHero.child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    var content = switch (spec) {
      ViewfinderProviderImage(
        :final image,
        :final thumbImage,
        :final filterQuality,
        :final loadingBuilder,
        :final errorBuilder,
        :final thumbCrossFadeDuration,
        :final thumbCrossFadeCurve,
        :final gaplessPlayback,
        :final panBoundary,
      ) =>
        _ImageWithOptionalThumb(
          image: image,
          thumb: thumbImage,
          boundsPan: panBoundary == .image,
          boxFit: spec.initialScale.boxFit,
          filterQuality: filterQuality,
          loadingBuilder: loadingBuilder,
          errorBuilder: errorBuilder,
          thumbCrossFadeDuration: thumbCrossFadeDuration,
          thumbCrossFadeCurve: thumbCrossFadeCurve,
          semanticLabel: spec.semanticLabel,
          gaplessPlayback: gaplessPlayback,
        ),
      // Also without a label: one that comes or goes must not mount the
      // child anew.
      ViewfinderChildImage(:final child, :final semanticLabel) => Semantics(
        container: semanticLabel != null,
        label: semanticLabel,
        child: child,
      ),
    };
    content = _KeptContent(owner: owner, child: content);

    if (spec.hero case final hero?) {
      assert(
        hero.thumbnailFit == null || spec is ViewfinderProviderImage,
        'ViewfinderHero.thumbnailFit only affects provider-backed pages; '
        'it has no effect on ViewfinderImage.child.',
      );
      final shuttle =
          hero.flightShuttleBuilder ??
          _defaultShuttle(hero) ??
          _flutterDefaultShuttle;
      content = Hero(
        tag: hero.tag,
        createRectTween: hero.createRectTween,
        // The shuttle builds in the Overlay, outside the gallery: give it
        // the scopes the gallery provides (`Viewfinder.of`), so content
        // that reads them builds mid-flight too.
        flightShuttleBuilder:
            (flightContext, animation, direction, fromContext, toContext) =>
                wrapInCapturedScopes(
                  context,
                  shuttle(
                    flightContext,
                    animation,
                    direction,
                    fromContext,
                    toContext,
                  ),
                ),
        placeholderBuilder: hero.placeholderBuilder,
        transitionOnUserGestures: hero.transitionOnUserGestures,
        child: content,
      );
    }

    return ColoredBox(
      color: spec.backgroundColor,
      child: GestureDetector(
        behavior: .opaque,
        onTap: spec.onTap,
        onTapUp: spec.onTapUp,
        onTapDown: spec.onTapDown,
        onLongPress: spec.onLongPress,
        onLongPressStart: spec.onLongPressStart,
        onSecondaryTapUp: spec.onSecondaryTapUp,
        onDoubleTapDown: onDoubleTapDown,
        onDoubleTap: onDoubleTap,
        child: ZoomableViewport(
          transformationController: transformation,
          // The public knobs are relative to the initial baseline; the
          // viewport clamps the absolute matrix scale.
          minScale: spec.minScale * spec.initialScale.baseScale,
          maxScale: spec.maxScale * spec.initialScale.baseScale,
          panEnabled: spec.panEnabled,
          scaleEnabled: spec.scaleEnabled,
          rotateEnabled: spec.rotateEnabled,
          interactionEndFrictionCoefficient:
              spec.interactionEndFrictionCoefficient,
          panGate: spec.panGate,
          rubberBandPan: spec.rubberBandPan,
          doubleTapDragZoom: spec.doubleTapDragZoom && spec.doubleTapEnabled,
          enableMouseWheelZoom: spec.enableMouseWheelZoom,
          onScaleStart: spec.onScaleStart,
          onScaleEnd: spec.onScaleEnd,
          child: content,
        ),
      ),
    );
  }
}

class _ImageWithOptionalThumb extends StatefulWidget {
  const _ImageWithOptionalThumb({
    required this.image,
    required this.thumb,
    required this.boundsPan,
    required this.boxFit,
    required this.filterQuality,
    required this.loadingBuilder,
    required this.errorBuilder,
    required this.thumbCrossFadeDuration,
    required this.thumbCrossFadeCurve,
    required this.semanticLabel,
    required this.gaplessPlayback,
  });

  final ImageProvider image;
  final ImageProvider? thumb;

  /// Whether what the images show bounds the viewport's pan
  /// ([ViewportImage]).
  final bool boundsPan;
  final BoxFit boxFit;
  final FilterQuality filterQuality;
  final ImageLoadingBuilder? loadingBuilder;
  final ImageErrorWidgetBuilder? errorBuilder;
  final Duration thumbCrossFadeDuration;
  final Curve thumbCrossFadeCurve;
  final String? semanticLabel;
  final bool gaplessPlayback;

  @override
  State<_ImageWithOptionalThumb> createState() =>
      _ImageWithOptionalThumbState();
}

class _ImageWithOptionalThumbState extends State<_ImageWithOptionalThumb> {
  /// The thumb's opacity: 0 while the photo, faded in, covers it. The
  /// thumb may have another shape, and must not show around the photo or
  /// through it. An animation, not state: the photo's fade reports from
  /// builds too.
  final _thumbOpacity = ProxyAnimation(kAlwaysCompleteAnimation);
  bool _covered = false;

  /// Whether the thumb showed while the photo loaded, so that the photo
  /// fades in — also when the loadingBuilder had its place until then.
  bool _awaited = false;

  /// The fade that covered the thumb last. Only it can uncover it: a
  /// loadingBuilder may hold two copies of the image for a while, an
  /// AnimatedSwitcher's old and new child.
  _MainImageFadeState? _cover;

  /// Whether [_ImageWithOptionalThumb.image] has shown a frame, or its
  /// error.
  bool _shown = false;
  bool _failed = false;

  /// Counts the times the photo was asked for anew, see
  /// [didChangeDependencies].
  int _attempt = 0;
  bool _isCurrent = true;

  /// The decode on screen while the same photo loads at another size.
  ImageProvider? _standIn;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final wasCurrent = _isCurrent;
    _isCurrent = PagerScope.maybeOf(context)?.isCurrent ?? true;
    if (!_isCurrent || wasCurrent || _standIn != null) return;
    // The user turned to a page whose photo failed while it was a
    // neighbour: ask for it again. Without an errorBuilder a failure goes
    // unseen here, and a photo that is still loading joins its own load.
    if (widget.errorBuilder == null ? !_shown : _failed) {
      _failed = false;
      _attempt++;
    }
  }

  @override
  void didUpdateWidget(covariant _ImageWithOptionalThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    // No thumb shows any more: the photo needs no fade over it.
    if (widget.thumb == null) _awaited = false;
    if (widget.image == oldWidget.image) return;
    if (contentProvider(widget.image) != contentProvider(oldWidget.image)) {
      _standIn = null;
    } else if (_shown && widget.gaplessPlayback) {
      _standIn = oldWidget.image;
    }
    _shown = false;
    _failed = false;
  }

  void _setCovered(_MainImageFadeState fade, bool covered) {
    if (!covered && _cover != null && !identical(_cover, fade)) return;
    _cover = covered ? fade : null;
    _covered = covered;
    if (covered) _awaited = false;
    _thumbOpacity.parent = covered
        ? kAlwaysDismissedAnimation
        : kAlwaysCompleteAnimation;
  }

  @override
  Widget build(BuildContext context) {
    final _ImageWithOptionalThumb(
      :image,
      :thumb,
      :boundsPan,
      :boxFit,
      :filterQuality,
      :loadingBuilder,
      :errorBuilder,
      :thumbCrossFadeDuration,
      :thumbCrossFadeCurve,
      :semanticLabel,
      :gaplessPlayback,
    ) = widget;
    Widget framed(Widget child, {required bool hasFrame}) {
      if (boundsPan) child = ViewportImage(child: child);
      if (thumb == null) return child;
      if (!hasFrame && !_covered) _awaited = true;
      return _MainImageFade(
        hasFrame: hasFrame,
        fadeIn: _awaited,
        gaplessPlayback: gaplessPlayback,
        duration: thumbCrossFadeDuration,
        curve: thumbCrossFadeCurve,
        onCovered: _setCovered,
        child: child,
      );
    }

    // Parent (`ZoomableViewport`) wraps us in a tight-sized `SizedBox`,
    // so `Image.fit` already lays out against the viewport — no
    // `LayoutBuilder` / explicit width/height needed here.
    Widget img = Image(
      key: ValueKey<int>(_attempt),
      image: image,
      fit: boxFit,
      filterQuality: filterQuality,
      // The photo on screen that loads at another size is not loading to
      // the app.
      loadingBuilder: loadingBuilder == null
          ? null
          : (context, child, progress) => loadingBuilder(
              context,
              child,
              _standIn == null ? progress : null,
            ),
      errorBuilder: errorBuilder == null
          ? null
          : (context, error, stackTrace) {
              _failed = true;
              var failed = errorBuilder(context, error, stackTrace);
              // An error widget in the photo's place has no extent to
              // bound the pan by: marked, it leaves that to the viewport,
              // not to the thumb underneath.
              if (boundsPan) failed = ViewportImage(child: failed);
              // Only the other size failed: the photo stays.
              if (_standIn case final standIn?) {
                return Image(
                  image: standIn,
                  fit: boxFit,
                  filterQuality: filterQuality,
                  errorBuilder: (_, _, _) => failed,
                  frameBuilder: (_, child, frame, _) =>
                      framed(child, hasFrame: frame != null),
                );
              }
              return failed;
            },
      gaplessPlayback: gaplessPlayback,
      frameBuilder: (context, child, frame, wasSyncLoaded) {
        if (frame != null) {
          _shown = true;
          _standIn = null;
        }
        return framed(child, hasFrame: frame != null);
      },
    );
    if (thumb case final t?) {
      img = Stack(
        fit: .expand,
        children: [
          FadeTransition(
            opacity: _thumbOpacity,
            child: Image(
              image: t,
              fit: boxFit,
              filterQuality: .low,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
              frameBuilder: boundsPan
                  ? (_, child, _, _) =>
                        ViewportImage(placeholder: true, child: child)
                  : null,
            ),
          ),
          img,
        ],
      );
    }
    if (semanticLabel case final label?) {
      img = Semantics(label: label, image: true, child: img);
    }
    return img;
  }
}

/// Thumb-to-main cross-fade for the main image.
///
/// An in-place provider swap resets the frame count to null even with
/// `gaplessPlayback: true` (which keeps painting the previous frame);
/// a plain `frame == null` opacity check would fade that still-valid
/// frame out and flash the thumb. Latch "has shown a frame" and keep
/// the image visible across gapless swaps.
class _MainImageFade extends StatefulWidget {
  const _MainImageFade({
    required this.hasFrame,
    required this.fadeIn,
    required this.gaplessPlayback,
    required this.duration,
    required this.curve,
    required this.onCovered,
    required this.child,
  });

  final bool hasFrame;

  /// Whether an image that has a frame at the first build fades in too.
  final bool fadeIn;
  final bool gaplessPlayback;
  final Duration duration;
  final Curve curve;

  /// Told `true` once the image has faded in, and `false` when it no
  /// longer shows.
  final void Function(_MainImageFadeState fade, bool covered) onCovered;
  final Widget child;

  @override
  State<_MainImageFade> createState() => _MainImageFadeState();
}

class _MainImageFadeState extends State<_MainImageFade> {
  late bool _revealed = widget.hasFrame && !widget.fadeIn;

  /// Whether the fade-in is over. An image loaded by its first build
  /// shows without one.
  late bool _covers = _revealed;

  /// The fades the loadingBuilder has around the image, such as an
  /// AnimatedSwitcher's: it covers the thumb only once they are over too.
  final Set<Animation<double>> _outerFades = {};

  void _followOuterFades() {
    final fades = <Animation<double>>{};
    context.visitAncestorElements((ancestor) {
      if (ancestor.widget case FadeTransition(:final opacity)) {
        fades.add(opacity);
      }
      return ancestor.widget is! _ImageWithOptionalThumb;
    });
    for (final gone in _outerFades.difference(fades)) {
      gone.removeListener(_report);
    }
    for (final added in fades.difference(_outerFades)) {
      added.addListener(_report);
    }
    _outerFades
      ..clear()
      ..addAll(fades);
  }

  void _report() => widget.onCovered(
    this,
    _covers && _outerFades.every((opacity) => opacity.value >= 1),
  );

  @override
  void initState() {
    super.initState();
    _followOuterFades();
    _report();
    if (widget.hasFrame && !_revealed) {
      // The fade starts from a transparent first build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _revealed = widget.hasFrame);
      }, debugLabel: 'ViewfinderImage.fadeIn');
    }
  }

  @override
  void didUpdateWidget(covariant _MainImageFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    _revealed = widget.hasFrame || (_revealed && widget.gaplessPlayback);
    if (!_revealed) _covers = false;
    _followOuterFades();
    _report();
  }

  // The loading or error widget took the image's place.
  @override
  void deactivate() {
    for (final fade in _outerFades) {
      fade.removeListener(_report);
    }
    _outerFades.clear();
    widget.onCovered(this, false);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _followOuterFades();
    _report();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _revealed ? 1.0 : 0.0,
      duration: widget.duration,
      curve: widget.curve,
      onEnd: () {
        _covers = _revealed;
        _report();
      },
      child: widget.child,
    );
  }
}

/// External control surface for a [ViewfinderImage].
///
/// Extends [ChangeNotifier] so callers can subscribe to *state-level*
/// changes (zoomed in/out, edge transitions). Notifications are coalesced
/// to fire only when [scaleState] or any [canSwipe] result transitions —
/// not on every transform frame. For per-frame scale callbacks, use
/// [ViewfinderImage.onScaleChanged].
///
/// Each controller drives a single [ViewfinderImage]. Passing the same
/// instance to multiple widgets is rejected by a debug assert; create a
/// fresh controller per viewer.
///
/// Scale and rotation commands issued before the viewer's first layout
/// apply at that layout, without animation — the viewport center they
/// pivot on doesn't exist yet.
class ViewfinderImageController extends ChangeNotifier {
  /// Creates a detached controller. Pass it to a [ViewfinderImage] to
  /// observe and drive that image's transform.
  ViewfinderImageController();

  _ViewfinderImageState? _state;
  _SwipeSignals? _lastSignal;

  @override
  void dispose() {
    // Let go of the viewer, as `ScrollController.dispose` lets go of its
    // positions: it no longer reports to this controller. Like
    // `removeListener`, its later [_detach] / [_release] are allowed.
    _state = null;
    _lastSignal = null;
    super.dispose();
  }

  /// The viewer commands go to.
  _ViewfinderImageState? get _target {
    assert(ChangeNotifier.debugAssertNotDisposed(this));
    return _state;
  }

  // Attaching and moving do not notify: neither changes what the
  // controller reports at the moment it happens. Real state changes
  // (transform, scaleState, canSwipe results) flow through [_bump] from
  // the transform-controller listener, and a viewer's end through
  // [_release].

  /// A viewer starts using this controller: in `initState`, or as a new
  /// controller in `didUpdateWidget`.
  void _attach(_ViewfinderImageState s) {
    _bind(s);
    _lastSignal = null;
  }

  /// The same viewer comes back after [_detach]: a GlobalKey moved it.
  /// It keeps its transform, so the last reading stays.
  void _reattach(_ViewfinderImageState s) => _bind(s);

  void _bind(_ViewfinderImageState s) {
    assert(ChangeNotifier.debugAssertNotDisposed(this));
    assert(
      _state == null || identical(_state, s),
      'A ViewfinderImageController was attached to multiple ViewfinderImage '
      'widgets at once. Each controller can drive only one viewer — create a '
      'separate controller per widget. (Debug-only check; release builds '
      'silently overwrite the previous binding, which produces incorrect '
      'reads through the controller.)',
    );
    _state = s;
  }

  /// The viewer left the tree; it may come back ([_reattach]) or end
  /// ([_release]).
  void _detach(_ViewfinderImageState s) {
    if (identical(_state, s)) _state = null;
  }

  /// The viewer stops using this controller: it was disposed, or it
  /// took another controller. Whatever a listener derived from its
  /// transform — the gallery's swipe lock and dismiss gate — no longer
  /// holds, unless another viewer has since attached.
  void _release(_ViewfinderImageState s) {
    _detach(s);
    // Nothing to retract after dispose: it cleared the last reading.
    if (_state != null || _lastSignal == null) return;
    _lastSignal = null;
    _notify();
  }

  /// Called by the bound viewer [s] whenever its transformation or
  /// viewport changes. Coalesces per-frame ticks into a single
  /// notification per state transition.
  void _bump(_ViewfinderImageState s) {
    if (!identical(_state, s)) return;
    final next = s._swipeSignals();
    if (next == _lastSignal) return;
    _lastSignal = next;
    _notify();
  }

  void _notify() {
    // A content swap notifies during build (didUpdateWidget →
    // jumpToInitial → synchronous transform notify), and a viewer is
    // disposed at the end of a frame; a listener that calls setState
    // would throw. Defer past the frame — by when the controller may be
    // disposed, and then has no listeners.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (hasListeners) notifyListeners();
      });
      return;
    }
    notifyListeners();
  }

  /// Current magnification relative to the initial scale
  /// (1.0 = initial, whatever the [ViewfinderInitialScale] baseline).
  double get scale => _state?.relativeScale ?? 1.0;

  /// Whether the user has zoomed in past the initial scale.
  ViewfinderScaleState get scaleState => _state?.scaleState ?? .initial;

  /// True when the content currently fits entirely within the viewport
  /// (no pan room on either axis); returns `true` while detached.
  /// `false` while zoomed past the viewport, rotated so the bounding
  /// box overflows, or at an initial-scale factor above 1. Under
  /// [ViewfinderPanBoundary.image] (the default for image-backed
  /// viewers) the content is the photo as painted, without its
  /// letterbox.
  bool get contentFits {
    final signal = _lastSignal ?? _state?._swipeSignals();
    return signal?.fits ?? true;
  }

  /// True when a page swipe along [axis] — in either direction — can
  /// reasonably take over; returns `true` while detached. For the
  /// direction-aware variant use [canSwipeToward].
  bool canSwipe(Axis axis) {
    return switch (axis) {
      .horizontal => canSwipeToward(.left) || canSwipeToward(.right),
      .vertical => canSwipeToward(.up) || canSwipeToward(.down),
    };
  }

  /// True when a page swipe whose finger motion points in [direction]
  /// can reasonably take over — i.e. the (rotated) content has no more
  /// screen-space room to pan that way; returns `true` while detached.
  ///
  /// [direction] is the direction of the *finger motion* (drag), not
  /// of the page navigation: a finger moving [AxisDirection.right]
  /// pulls the content right and is exhausted once the content's left
  /// edge meets the viewport's left.
  ///
  /// The content's edges are the painted photo's under
  /// [ViewfinderPanBoundary.image], the viewport-sized canvas's
  /// otherwise.
  bool canSwipeToward(AxisDirection direction) {
    final signal = _lastSignal ?? _state?._swipeSignals();
    if (signal == null) return true;
    return switch (direction) {
      .left => signal.left,
      .right => signal.right,
      .up => signal.up,
      .down => signal.down,
    };
  }

  /// Animate back to the initial transform.
  void reset() => _target?.reset();

  /// Jump back to the initial transform instantly, without animation.
  /// Intended for Hero-transition coherence: if the user is popping the
  /// route while zoomed, animation would leave the Hero source rect out
  /// of sync with the target; jumping avoids the glitch.
  void jumpToInitial() => _target?.jumpToInitial();

  /// Animate to a specific scale — relative to the initial baseline,
  /// like [scale] — optionally around a focal point (defaults to the
  /// viewport center): what is under it stays there, and a rotation is
  /// kept. `1.0` goes back to the initial transform, as [reset] does.
  /// The target lands where a pan would settle: a
  /// [focal] near the content's edge, or outside the viewport, does not
  /// uncover what lies past it — the letterbox, under
  /// [ViewfinderPanBoundary.image].
  void animateToScale(double scale, {Offset? focal}) =>
      _target?.scaleTo(scale, focal: focal);

  /// Like [animateToScale], without animation — for continuous
  /// controls such as a zoom slider.
  void jumpToScale(double scale, {Offset? focal}) =>
      _target?.scaleTo(scale, focal: focal, animate: false);

  /// Current rotation in radians (`0` = upright). Returns `0` when not
  /// attached.
  double get rotation => _state?.rotationAngle ?? 0.0;

  /// Rotate to an absolute angle of [radians] around [focal] (defaults
  /// to the viewport center), preserving scale and pan, without
  /// animation. Programmatic rotation works regardless of
  /// `rotateEnabled`, which gates only the gesture.
  void jumpToRotation(double radians, {Offset? focal}) =>
      _target?.rotateTo(radians, focal: focal, animate: false);

  /// Like [jumpToRotation], animated — in angle space, so the content
  /// keeps its scale throughout the turn.
  void animateToRotation(double radians, {Offset? focal}) =>
      _target?.rotateTo(radians, focal: focal);

  /// Current transform matrix. Returns the identity when not attached.
  Matrix4 get currentTransform =>
      _state?.currentTransform ?? Matrix4.identity();

  /// Set the transform matrix without animation. No-op when not attached.
  /// Bypasses the boundary clamp — caller is responsible for keeping the
  /// content visible.
  void jumpToTransform(Matrix4 target) => _target?.jumpToTransform(target);

  /// Animate to [target] using the same easing/duration as
  /// [animateToScale] / [reset]. No-op when not attached.
  void animateToTransform(Matrix4 target) =>
      _target?.animateToTransform(target);
}
