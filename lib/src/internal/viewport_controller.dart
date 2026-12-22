import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/internal/matrix_utils.dart';

/// How long a transform left out of bounds takes to settle back inside
/// them ([ViewportController.settle]).
const Duration kViewportSettleDuration = Duration(milliseconds: 220);

/// The transform of a `ZoomableViewport`, together with what it depends
/// on — the viewport's laid-out size, the rect the content is painted in,
/// and the running animation — the way a [ScrollPosition] holds the
/// pixels with the viewport dimension and the scroll activity.
///
/// - The viewport applies its size and the content's rect during layout
///   ([applyGeometry]): a transform still at the initial one is
///   re-centred, an untouched one is re-clamped, and commands that need
///   the size apply — all silently, as [ScrollPosition.correctPixels]
///   does, since the viewport paints the new transform in the same
///   frame. Listeners hear of it after the frame.
/// - One animation at a time ([animateWith], [animateSimulation]) runs
///   on the ticker of the attached viewport; [jumpTo] and a gesture's
///   start ([beginInteraction]) stop it. One that may land out of bounds
///   — a glide, or a tween the bounds changed under — [settle]s where it
///   lands.
class ViewportController extends TransformationController {
  ViewportController({this.baseScale = 1.0})
    : _matrix = _initialFor(Size.zero, baseScale);

  Matrix4 _matrix;

  @override
  Matrix4 get value => _matrix;

  @override
  set value(Matrix4 newValue) {
    if (_matrix == newValue) return;
    _matrix = newValue;
    notifyListeners();
  }

  /// Corrects the transform without notifying, during layout; listeners
  /// hear of it after the frame.
  void _correct(Matrix4 m) {
    if (_matrix == m) return;
    _matrix = m;
    _correctedDuringLayout = true;
  }

  bool _correctedDuringLayout = false;

  // ---------------- initial transform ---------------- //

  /// The scale of the initial transform, which centres the content
  /// scaled by it in the viewport.
  double baseScale;

  static Matrix4 _initialFor(Size viewport, double baseScale) {
    if ((baseScale - 1.0).abs() < 0.001) return Matrix4.identity();
    // Centre the scaled content — scaling about the origin would anchor
    // contain(<1) to the top-left and crop cover(>1) toward it.
    return scaleAroundFocal(
      focal: viewport.center(Offset.zero),
      scale: baseScale,
    );
  }

  /// The initial transform for the current viewport.
  Matrix4 get initialMatrix => _initialFor(_viewportSize, baseScale);

  // ---------------- viewport ---------------- //

  /// The viewport's size, as of its last layout.
  Size get viewportSize => _viewportSize;
  Size _viewportSize = Size.zero;

  /// Whether the viewport has been laid out at a non-empty size.
  bool get hasViewportSize => !_viewportSize.isEmpty;

  /// The rect the content is painted in, in the untransformed viewport's
  /// coordinates, as the viewport last applied it: the whole viewport, or
  /// where the image it is bounded by is painted inside it. Pans are
  /// bounded by it; the swipe gates measure it.
  Rect get contentRect => _contentRect;
  Rect _contentRect = Rect.zero;

  /// Notifies, after the frame that applied them, when [viewportSize] or
  /// [contentRect] changes — the swipe gates derive from both.
  ValueListenable<({Size viewport, Rect content})> get geometryListenable =>
      _geometryNotifier;
  final ValueNotifier<({Size viewport, Rect content})> _geometryNotifier =
      ValueNotifier((viewport: Size.zero, content: Rect.zero));

  final List<Matrix4 Function()> _pendingLayout = [];

  /// Jumps to [target] at the layout that gives the viewport a size —
  /// for a command that pivots on the viewport, issued before it has
  /// one, as `PageController.jumpToPage` applies before the first
  /// layout.
  void jumpAtLayout(Matrix4 Function() target) {
    assert(!hasViewportSize);
    _pendingLayout.add(target);
  }

  /// Applies the viewport's laid-out size and the rect its content is
  /// painted in, as a scroll viewport applies its viewport and content
  /// dimensions. Called by the viewport during layout.
  void applyGeometry(Size viewport, Rect content) {
    if (viewport == _viewportSize && content == _contentRect) return;
    final old = _viewportSize;
    final wasInitial = _matrix == _initialFor(old, baseScale);
    _viewportSize = viewport;
    _contentRect = content;
    if (wasInitial) {
      // First layout, device rotation, split screen: the untouched
      // content follows the new geometry.
      _correct(initialMatrix);
    } else if (!old.isEmpty && !_interacting && !isAnimating) {
      // Bounds changed (a new viewport, or the photo's size arrived
      // after a zoom): a matrix clamped against the old ones would leave
      // a gap at an edge, or the letterbox in view. A gesture settles
      // into the new bounds when it lets go, and a fling clamps against
      // them on its next frame.
      _correct(clampToViewport(_matrix, viewport, content));
    }
    // A tween lands where it was aimed, and settles into the new bounds
    // then.
    if (isAnimating) _settleOnLanding = true;
    if (hasViewportSize) {
      for (final target in _pendingLayout) {
        _correct(target());
      }
      _pendingLayout.clear();
    }
    _scheduleLayoutNotification();
  }

  bool _layoutNotificationScheduled = false;

  void _scheduleLayoutNotification() {
    if (_layoutNotificationScheduled) return;
    _layoutNotificationScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _layoutNotificationScheduled = false;
      // The viewport detaches before the owner disposes this controller.
      if (_animation == null) return;
      if (_correctedDuringLayout) {
        _correctedDuringLayout = false;
        notifyListeners();
      }
      _geometryNotifier.value = (
        viewport: _viewportSize,
        content: _contentRect,
      );
    }, debugLabel: 'ViewportController.layoutNotification');
  }

  // ---------------- interaction and animation ---------------- //

  AnimationController? _animation;
  Matrix4 Function(double)? _frame;
  bool _interacting = false;

  /// Whether the running animation may land out of bounds — a fling that
  /// glided past an edge, a tween the bounds changed under — and so
  /// settles when it does.
  bool _settleOnLanding = false;

  /// Hands this controller the ticker of the viewport that shows it.
  void attach(TickerProvider vsync) {
    assert(_animation == null, 'A ViewportController drives one viewport.');
    _animation = AnimationController.unbounded(vsync: vsync)
      ..addListener(_tick)
      ..addStatusListener(_onAnimationStatus);
  }

  void _onAnimationStatus(AnimationStatus status) {
    if (!status.isCompleted || !_settleOnLanding) return;
    _settleOnLanding = false;
    settle();
  }

  /// The viewport stops showing this controller.
  void detach() {
    _animation?.dispose();
    _animation = null;
    _frame = null;
    _interacting = false;
    _settleOnLanding = false;
  }

  void _tick() {
    if (_frame case final frame?) value = frame(_animation!.value);
  }

  /// Whether an animation is driving the transform.
  bool get isAnimating => _animation?.isAnimating ?? false;

  Animatable<Matrix4>? _tween;

  /// The tween driving the transform, if any; a fling is none.
  Animatable<Matrix4>? get runningTween => isAnimating ? _tween : null;

  /// Stops the running animation, if any.
  void stop() {
    _animation?.stop();
    _frame = null;
    _tween = null;
    _settleOnLanding = false;
  }

  /// Brings a transform left out of the bounds back inside them — a
  /// rubber-band over-pan let go, a fling that glided past an edge, a
  /// tween the bounds changed under: it animates to where the strict
  /// clamp puts it, or jumps there when not [animate] (reduced motion).
  void settle({bool animate = true}) {
    final clamped = clampToViewport(_matrix, _viewportSize, _contentRect);
    final dx = (clamped.storage[12] - _matrix.storage[12]).abs();
    final dy = (clamped.storage[13] - _matrix.storage[13]).abs();
    if (dx < 0.5 && dy < 0.5) return;
    final scale = xyScale(_matrix);
    if (!animate || !scale.isFinite || scale <= 0) {
      // A degenerate matrix (possible via jumpToTransform) jumps by
      // necessity — Matrix4Tween decomposes its endpoints, and a
      // singular one decomposes to NaN.
      jumpTo(clamped);
      return;
    }
    animateWith(
      Matrix4Tween(begin: _matrix.clone(), end: clamped),
      duration: kViewportSettleDuration,
    );
  }

  /// Sets the transform, ending any animation and any command still
  /// waiting for the layout.
  void jumpTo(Matrix4 target) {
    stop();
    _pendingLayout.clear();
    value = target;
  }

  /// A gesture takes over the transform, as `InteractiveViewer` stops
  /// its animations when a scale gesture starts.
  void beginInteraction() {
    stop();
    _interacting = true;
  }

  /// The gesture let go of the transform.
  void endInteraction() => _interacting = false;

  /// Animates through [animatable] over [duration], on the attached
  /// viewport's ticker. It lands where it was aimed — and, if the bounds
  /// changed under it, [settle]s into the new ones from there.
  void animateWith(
    Animatable<Matrix4> animatable, {
    required Duration duration,
    Curve curve = Curves.easeOutCubic,
  }) {
    final animation = _animation!;
    stop();
    _pendingLayout.clear();
    animation.value = 0;
    _frame = animatable.chain(CurveTween(curve: curve)).transform;
    _tween = animatable;
    animation.animateTo(1.0, duration: duration);
  }

  /// Animates by [frame] at the position of [simulation], and [settle]s
  /// where it comes to rest: a glide may end past an edge.
  void animateSimulation(
    Simulation simulation,
    Matrix4 Function(double x) frame,
  ) {
    final animation = _animation!;
    _pendingLayout.clear();
    _frame = frame;
    _tween = null;
    _settleOnLanding = true;
    animation.animateWith(simulation);
  }

  @override
  void dispose() {
    _geometryNotifier.dispose();
    super.dispose();
  }
}
