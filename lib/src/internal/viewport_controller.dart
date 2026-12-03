import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/internal/matrix_utils.dart';

/// The transform of a `ZoomableViewport`, together with what it depends
/// on — the viewport's laid-out size and the running animation — the way
/// a [ScrollPosition] holds the pixels with the viewport dimension and
/// the scroll activity.
///
/// - The viewport applies its size during layout ([applyViewportSize]):
///   a transform still at the initial one is re-centred, an untouched
///   one is re-clamped, and commands that need the size apply — all
///   silently, as [ScrollPosition.correctPixels] does, since the
///   viewport paints the new transform in the same frame. Listeners
///   hear of it after the frame.
/// - One animation at a time ([animateWith], [animateSimulation]) runs
///   on the ticker of the attached viewport; [jumpTo] and a gesture's
///   start ([beginInteraction]) stop it.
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

  /// Notifies, after the frame that laid it out, when [viewportSize]
  /// changes — what is derived from the transform against the viewport
  /// (the swipe gates) changes with it.
  ValueListenable<Size> get viewportListenable => _viewportNotifier;
  final ValueNotifier<Size> _viewportNotifier = ValueNotifier(Size.zero);

  final List<Matrix4 Function()> _pendingLayout = [];

  /// Jumps to [target] at the layout that gives the viewport a size —
  /// for a command that pivots on the viewport, issued before it has
  /// one, as `PageController.jumpToPage` applies before the first
  /// layout.
  void jumpAtLayout(Matrix4 Function() target) {
    assert(!hasViewportSize);
    _pendingLayout.add(target);
  }

  /// Applies the viewport's laid-out [size]. Called by the viewport
  /// during layout.
  void applyViewportSize(Size size) {
    if (size == _viewportSize) return;
    final old = _viewportSize;
    final wasInitial = _matrix == _initialFor(old, baseScale);
    _viewportSize = size;
    if (wasInitial) {
      // First layout, device rotation, split screen: the untouched
      // content follows the new geometry.
      _correct(initialMatrix);
    } else if (!old.isEmpty && !_interacting && !isAnimating) {
      // A matrix clamped against the old viewport would leave a gap at
      // an edge until the next gesture. A live gesture or animation
      // clamps against the new size on its next frame anyway.
      _correct(clampToViewport(_matrix, size));
    }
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
      _viewportNotifier.value = _viewportSize;
    }, debugLabel: 'ViewportController.layoutNotification');
  }

  // ---------------- interaction and animation ---------------- //

  AnimationController? _animation;
  Matrix4 Function(double)? _frame;
  bool _interacting = false;

  /// Hands this controller the ticker of the viewport that shows it.
  void attach(TickerProvider vsync) {
    assert(_animation == null, 'A ViewportController drives one viewport.');
    _animation = AnimationController.unbounded(vsync: vsync)
      ..addListener(_tick);
  }

  /// The viewport stops showing this controller.
  void detach() {
    _animation?.dispose();
    _animation = null;
    _frame = null;
    _interacting = false;
  }

  void _tick() {
    if (_frame case final frame?) value = frame(_animation!.value);
  }

  /// Whether an animation is driving the transform.
  bool get isAnimating => _animation?.isAnimating ?? false;

  /// Stops the running animation, if any.
  void stop() {
    _animation?.stop();
    _frame = null;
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
  /// viewport's ticker.
  ///
  /// The returned future completes when the animation finishes, and not
  /// when it is stopped.
  TickerFuture animateWith(
    Animatable<Matrix4> animatable, {
    required Duration duration,
    Curve curve = Curves.easeOutCubic,
  }) {
    final animation = _animation!;
    stop();
    _pendingLayout.clear();
    animation.value = 0;
    _frame = animatable.chain(CurveTween(curve: curve)).transform;
    return animation.animateTo(1.0, duration: duration);
  }

  /// Animates by [frame] at the position of [simulation].
  ///
  /// The returned future completes when the simulation is done, and not
  /// when it is stopped.
  TickerFuture animateSimulation(
    Simulation simulation,
    Matrix4 Function(double x) frame,
  ) {
    final animation = _animation!;
    _pendingLayout.clear();
    _frame = frame;
    return animation.animateWith(simulation);
  }

  @override
  void dispose() {
    _viewportNotifier.dispose();
    super.dispose();
  }
}
