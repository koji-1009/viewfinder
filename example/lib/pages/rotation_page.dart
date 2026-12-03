import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:viewfinder/viewfinder.dart';
import 'package:viewfinder_example/shared.dart';

final RouteBase rotationRoute = GoRoute(
  path: 'rotation',
  builder: (_, _) => const RotationPage(),
);

/// Scenario 5 — the rotation playground.
///
/// `rotateEnabled: true` turns on two-finger rotation, which needs a
/// real touchscreen — mouse and web-trackpad input has no rotate
/// gesture. The slider covers those devices via
/// [ViewfinderImageController.jumpToRotation], and a reset button
/// snaps the photo back to upright.
class RotationPage extends StatefulWidget {
  const RotationPage({super.key});

  static const routePath = '/rotation';

  @override
  State<RotationPage> createState() => _RotationPageState();
}

class _RotationPageState extends State<RotationPage> {
  final _controller = ViewfinderImageController();
  double _degrees = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _applyRotation(double degrees) {
    setState(() => _degrees = degrees);
    _controller.jumpToRotation(degrees * math.pi / 180);
  }

  void _reset() {
    setState(() => _degrees = 0);
    _controller.reset();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rotation playground'),
        actions: [
          IconButton(
            tooltip: 'Reset transform',
            icon: const Icon(Icons.restart_alt),
            onPressed: _reset,
          ),
        ],
      ),
      body: Column(
        children: [
          const DemoHint(
            icon: Icons.rotate_right_outlined,
            message:
                'rotateEnabled is on. Two-finger rotation needs a '
                'touchscreen — mouse and web trackpads have no rotate '
                'gesture — so the slider drives '
                'ViewfinderImageController.jumpToRotation. Boundary '
                "clamping follows the rotated photo's bounding box, so it "
                'never pans fully off-screen.',
          ),
          const Padding(
            padding: .fromLTRB(16, 16, 16, 0),
            child: InputHints(
              hints: [
                (
                  icon: Icons.touch_app_outlined,
                  label: 'Two-finger rotate (touch)',
                ),
                (icon: Icons.tune, label: 'Slider on any device'),
                (icon: Icons.restart_alt, label: 'Reset to upright'),
              ],
            ),
          ),
          Padding(
            padding: const .fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                const Icon(Icons.rotate_90_degrees_ccw_outlined, size: 20),
                Expanded(
                  child: Slider(
                    value: _degrees,
                    min: -180,
                    max: 180,
                    divisions: 72,
                    label: '${_degrees.round()}°',
                    onChanged: _applyRotation,
                  ),
                ),
                SizedBox(
                  width: 44,
                  child: Text('${_degrees.round()}°', textAlign: .end),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const .all(16),
              child: ClipRRect(
                borderRadius: .circular(16),
                child: ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: ViewfinderImage(
                    controller: _controller,
                    image: DemoPhotos.images[5],
                    rotateEnabled: true,
                    initialScale: const .contain(0.9),
                    doubleTapScales: const [1, 2.5, 5],
                    maxScale: 8,
                    semanticLabel: 'Rotatable demo photo',
                    // Keep the slider and label in sync with the
                    // two-finger rotate gesture. The wrap guard treats
                    // ±180° as the same angle — the matrix read-back
                    // flips sign there, which would flick the thumb
                    // end-to-end while dragging at the boundary.
                    onScaleChanged: (_) {
                      final degrees = _controller.rotation * 180 / math.pi;
                      final diff = (degrees - _degrees).abs();
                      if (diff > 0.5 && diff < 359.5) {
                        setState(() => _degrees = degrees);
                      }
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
