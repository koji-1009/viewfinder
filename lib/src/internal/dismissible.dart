import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/dismiss.dart';

/// Vertical drag that yields to a pinch: a second pointer arriving
/// before acceptance rejects the gesture, handing both pointers to
/// the scale recognizer. The stock recognizer tracks every pointer
/// and would win the arena off the first finger's drift (its
/// touch-slop is half the scale recognizer's pan-slop), making
/// pinches land as dismiss drags.
class _SingleTouchVerticalDragRecognizer extends VerticalDragGestureRecognizer {
  _SingleTouchVerticalDragRecognizer({super.debugOwner});

  int _pointers = 0;
  bool _accepted = false;

  @override
  void acceptGesture(int pointer) {
    _accepted = true;
    super.acceptGesture(pointer);
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _pointers++;
    if (_pointers > 1 && !_accepted) {
      resolve(GestureDisposition.rejected);
      return;
    }
    super.addAllowedPointer(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointers = 0;
    _accepted = false;
    super.didStopTrackingLastPointer(pointer);
  }
}

/// Wraps [child] with a drag-to-dismiss gesture. [enabled] should be false
/// while the child is zoomed so pans belong to the viewer, not the wrapper.
///
/// Internal — driven by `Viewfinder` based on its public
/// [ViewfinderDismiss] config.
class ViewfinderDismissible extends StatefulWidget {
  const ViewfinderDismissible({
    super.key,
    required this.config,
    required this.confirm,
    required this.isConfirming,
    required this.enabled,
    required this.child,
  });

  final ViewfinderDismiss config;

  /// Asks [ViewfinderDismiss.confirmDismiss] in its place. The gallery's,
  /// so that the app is asked once at a time however the user dismisses.
  final Future<bool> Function() confirm;

  /// Whether [confirm] still waits for the app's answer. A drag that
  /// starts meanwhile is ignored, as `Dismissible` does.
  final ValueGetter<bool> isConfirming;
  final bool enabled;
  final Widget child;

  @override
  State<ViewfinderDismissible> createState() => _ViewfinderDismissibleState();
}

class _ViewfinderDismissibleState extends State<ViewfinderDismissible>
    with SingleTickerProviderStateMixin {
  double _dragOffset = 0;
  double _lastReportedProgress = 0.0;
  bool _pastThreshold = false;
  late final AnimationController _release;
  // The offset the running spring-back started from.
  double _releaseFrom = 0;

  @override
  void initState() {
    super.initState();
    _release =
        AnimationController(
          vsync: this,
          duration: const .new(milliseconds: 180),
        )..addListener(() {
          setState(
            () => _dragOffset =
                _releaseFrom *
                (1 - Curves.easeOutCubic.transform(_release.value)),
          );
          _reportProgress();
        });
  }

  /// Springs the content back to rest from where it is now.
  void _springBack() {
    _releaseFrom = _dragOffset;
    _release.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant ViewfinderDismissible oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Disabling mid-drag tears down the recognizer without firing
    // onEnd; spring back so the gallery doesn't stay translated.
    if (!widget.enabled &&
        oldWidget.enabled &&
        _dragOffset != 0 &&
        !_release.isAnimating) {
      _springBack();
    }
  }

  @override
  void dispose() {
    _release.dispose();
    super.dispose();
  }

  bool _acceptsDelta(double dy) => switch (widget.config.direction) {
    .vertical => true,
    .down => dy > 0 || _dragOffset > 0,
    .up => dy < 0 || _dragOffset < 0,
  };

  /// Normalized drag progress in `[0, 1]`. The denominator is the
  /// viewport height: the trigger threshold,
  /// [ViewfinderDismiss.onProgress], and the visual fade/translate
  /// must all divide by the same extent regardless of how the wrapper
  /// is framed, so the documented "fraction of viewport height"
  /// contract holds for both `slideType`s.
  double _dragProgress() {
    final size = MediaQuery.sizeOf(context).height;
    return size <= 0 ? 0.0 : (_dragOffset.abs() / size).clamp(0.0, 1.0);
  }

  void _reportProgress() {
    final progress = _dragProgress();
    // Edge-triggered threshold signal (haptics hook) — fires once per
    // crossing in each direction, including during spring-back.
    final past = progress >= widget.config.threshold;
    if (past != _pastThreshold) {
      _pastThreshold = past;
      widget.config.onThresholdCrossed?.call(past);
    }
    final cb = widget.config.onProgress;
    if (cb == null) return;
    if ((progress - _lastReportedProgress).abs() < 1e-4) return;
    _lastReportedProgress = progress;
    cb(progress);
  }

  bool _dragUnderway = false;

  void _handleDragStart(DragStartDetails _) {
    _dragUnderway = !widget.isConfirming();
    if (!_dragUnderway) return;
    // A new grab takes over from a running spring-back; left running,
    // its listener would decay the live drag each tick and zero it at
    // completion, snapping the content back under the finger.
    _release.stop();
  }

  void _handleDragUpdate(DragUpdateDetails d) {
    if (!_dragUnderway || !_acceptsDelta(d.delta.dy)) return;
    // One event can go back past the start of a one-way drag.
    final next = _dragOffset + d.delta.dy;
    setState(
      () => _dragOffset = switch (widget.config.direction) {
        .vertical => next,
        .down => math.max(0, next),
        .up => math.min(0, next),
      },
    );
    _reportProgress();
  }

  Future<void> _handleDragEnd(DragEndDetails _) async {
    if (!_dragUnderway) return;
    _dragUnderway = false;
    if (_dragProgress() < widget.config.threshold) {
      _springBack();
      return;
    }
    // Re-arm the threshold signal: when the gallery stays, the next drag
    // must be able to fire it again.
    _pastThreshold = false;
    // As `Dismissible.confirmDismiss`: the content stays dragged out
    // while the app decides, and springs back when it declines — or when
    // its answer is an error, which goes on from here.
    final config = widget.config;
    if (config.confirmDismiss != null) {
      var confirmed = false;
      try {
        confirmed = await widget.confirm();
      } finally {
        if (!confirmed && mounted) _springBackIfOut();
      }
      if (!confirmed || !mounted) return;
    }
    config.onDismiss();
    // When the callback navigated (popped the route, or pushed a route
    // on top), the dragged-out state feeds the exit visuals. When the
    // gallery is still the current route, it stays on screen: return
    // it to rest so it is not left displaced. A callback that changed
    // nothing on screen requested no frame to look after.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        if (ModalRoute.isCurrentOf(context) ?? true) _springBackIfOut();
      }, debugLabel: 'ViewfinderDismissible.springBackIfStayed')
      ..ensureVisualUpdate();
  }

  void _springBackIfOut() {
    if (_dragOffset != 0 && !_release.isAnimating) _springBack();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _dragProgress();

    final bg = widget.config.fadeBackground
        ? widget.config.backgroundColor.withValues(
            alpha: 1.0 - progress.clamp(0.0, 0.7),
          )
        : widget.config.backgroundColor;

    return ColoredBox(
      color: bg,
      child: RawGestureDetector(
        behavior: .opaque,
        gestures: <Type, GestureRecognizerFactory>{
          if (widget.enabled)
            _SingleTouchVerticalDragRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  _SingleTouchVerticalDragRecognizer
                >(() => _SingleTouchVerticalDragRecognizer(debugOwner: this), (
                  r,
                ) {
                  r
                    ..onStart = _handleDragStart
                    ..onUpdate = _handleDragUpdate
                    ..onEnd = _handleDragEnd;
                }),
        },
        // Cheap despite animating per drag frame: a compositing
        // RenderOpacity is its own repaint boundary, so alpha changes
        // update the cached layer without re-rasterizing the gallery
        // subtree, and the translation above it only moves that layer.
        child: Transform.translate(
          offset: Offset(0, _dragOffset),
          child: Opacity(
            opacity: (1.0 - progress * 0.3).clamp(0.3, 1.0),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
