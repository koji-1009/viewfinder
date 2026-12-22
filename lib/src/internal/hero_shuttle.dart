import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Hero flight shuttle that interpolates the image's painted rect
/// between the launcher thumbnail's [BoxFit] and the viewer's, so the
/// flight lands on each end's own rendering. Built by
/// `ViewfinderImage`'s default shuttle when
/// `ViewfinderHero.thumbnailFit` is set.
///
/// While [image] has not loaded, [thumb], when given, flies in its
/// place, on its own rect.
class HeroCrossFitShuttle extends StatelessWidget {
  const HeroCrossFitShuttle({
    super.key,
    required this.image,
    this.thumb,
    this.errorBuilder,
    required this.viewerFit,
    required this.thumbnailFit,
    required this.animation,
    required this.direction,
    required this.filterQuality,
  });

  final ImageProvider image;
  final ImageProvider? thumb;
  final ImageErrorWidgetBuilder? errorBuilder;
  final BoxFit viewerFit;
  final BoxFit thumbnailFit;

  /// The raw route animation: runs 0→1 on push and 1→0 on pop (the
  /// framework only reverses its internal position proxy, not the
  /// animation handed to the shuttle builder).
  final Animation<double> animation;

  final HeroFlightDirection direction;
  final FilterQuality filterQuality;

  @override
  Widget build(BuildContext context) {
    final thumb = this.thumb;
    return _CrossFitImage(
      image: image,
      errorBuilder: errorBuilder,
      shuttle: this,
      placeholder: thumb == null
          ? null
          : _CrossFitImage(
              image: thumb,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
              shuttle: this,
              placeholder: null,
            ),
    );
  }
}

/// One image of a [HeroCrossFitShuttle], at the viewer fit until its
/// provider reports its intrinsic size.
class _CrossFitImage extends StatefulWidget {
  const _CrossFitImage({
    required this.image,
    required this.errorBuilder,
    required this.shuttle,
    required this.placeholder,
  });

  final ImageProvider image;
  final ImageErrorWidgetBuilder? errorBuilder;
  final HeroCrossFitShuttle shuttle;

  /// Shown under the image until its size is known.
  final Widget? placeholder;

  @override
  State<_CrossFitImage> createState() => _CrossFitImageState();
}

class _CrossFitImageState extends State<_CrossFitImage> {
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    (info, _) {
      if (mounted && _imageSize == null && !_unmeasurable) {
        setState(() {
          try {
            _imageSize = Size(
              info.image.width.toDouble(),
              info.image.height.toDouble(),
            );
            // Nothing else tells such an image apart.
            // ignore: avoid_catching_errors
          } on UnsupportedError {
            _unmeasurable = true;
          }
        });
      }
      info.dispose();
    },
    // No onError: it would count as handling the error, and an error
    // that the Image below has no errorBuilder for must be reported.
  );
  Size? _imageSize;

  /// Whether the image loaded but has no pixels to measure: on the web it
  /// may show through an HTML element.
  bool _unmeasurable = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key != _stream?.key) {
      _stream?.removeListener(_listener);
      // A new key can decode at different dimensions; drop the old size.
      _imageSize = null;
      _unmeasurable = false;
      _stream = stream..addListener(_listener);
    }
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  /// The image's centered painted rect for [fit] — computed from the
  /// uniform fit scale rather than [applyBoxFit], whose cover result
  /// crops the source instead of overflowing the destination.
  Rect _rectFor(BoxFit fit, Size imageSize, Size box) {
    final containScale = math.min(
      box.width / imageSize.width,
      box.height / imageSize.height,
    );
    final scale = switch (fit) {
      .contain => containScale,
      .cover => math.max(
        box.width / imageSize.width,
        box.height / imageSize.height,
      ),
      .fitWidth => box.width / imageSize.width,
      .fitHeight => box.height / imageSize.height,
      .none => 1.0,
      .scaleDown => math.min(1.0, containScale),
      // Aspect-breaking by definition; the rect is the box.
      .fill => null,
    };
    if (scale == null) return Offset.zero & box;
    return Alignment.center.inscribe(imageSize * scale, Offset.zero & box);
  }

  @override
  Widget build(BuildContext context) {
    final imageSize = _imageSize;
    final shuttle = widget.shuttle;
    // Stable widget identity: the flight rect resizes every frame, so
    // the LayoutBuilder below re-runs per frame — keep the Image (and
    // its element) out of that loop.
    final child = RepaintBoundary(
      child: Image(
        image: widget.image,
        // The lerped rect carries the uniform fit scale, so fill
        // renders it without distortion.
        fit: imageSize == null ? shuttle.viewerFit : BoxFit.fill,
        filterQuality: shuttle.filterQuality,
        errorBuilder: widget.errorBuilder,
        gaplessPlayback: true,
      ),
    );
    if (imageSize == null || imageSize.isEmpty) {
      final placeholder = widget.placeholder;
      if (placeholder == null || _unmeasurable) return child;
      return Stack(fit: StackFit.expand, children: [placeholder, child]);
    }
    final (fromFit, toFit) = shuttle.direction == HeroFlightDirection.push
        ? (shuttle.thumbnailFit, shuttle.viewerFit)
        : (shuttle.viewerFit, shuttle.thumbnailFit);
    return LayoutBuilder(
      builder: (context, constraints) {
        final box = constraints.biggest;
        if (box.isEmpty) return const SizedBox.shrink();
        final fromRect = _rectFor(fromFit, imageSize, box);
        final toRect = _rectFor(toFit, imageSize, box);
        return AnimatedBuilder(
          animation: shuttle.animation,
          builder: (context, child) {
            // The raw animation runs toward 0 on pop; normalize t so 0
            // is always the `from` end.
            final v = shuttle.animation.value;
            final t = shuttle.direction == HeroFlightDirection.push
                ? v
                : 1.0 - v;
            return Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned.fromRect(
                  rect: Rect.lerp(fromRect, toRect, t)!,
                  child: child!,
                ),
              ],
            );
          },
          child: child,
        );
      },
    );
  }
}
