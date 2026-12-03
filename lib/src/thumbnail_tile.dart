/// @docImport 'package:viewfinder/src/thumbnail_strip.dart';
/// @docImport 'package:viewfinder/src/thumbnails.dart';
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/internal/colors.dart' as colors;
import 'package:viewfinder/src/internal/content_provider.dart';
import 'package:viewfinder/src/internal/cover_resize_image.dart';
import 'package:viewfinder/src/internal/thumbnail_defaults.dart';

/// The default thumbnail tile's frame: the unselected opacity (animated
/// over 150 ms), the selection border painted over the content, and a
/// clip to the tile.
///
/// The default [ViewfinderThumbnailStrip] tile is this widget around a
/// [ViewfinderThumbnailImage]. Use the two in a
/// [ViewfinderThumbnails.custom] builder to keep the default look while
/// changing the content — for example, blurring a photo that a page
/// frame hides:
///
/// ```dart
/// ViewfinderThumbnails.custom(
///   itemBuilder: (context, index, selected) => ViewfinderThumbnailTile(
///     selected: selected,
///     child: ImageFiltered(
///       imageFilter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
///       child: ViewfinderThumbnailImage(image: photos[index]),
///     ),
///   ),
/// )
/// ```
///
/// The tile fills the constraints it is given; inside the strip each
/// tile is a tight [ViewfinderThumbnails.size] square.
class ViewfinderThumbnailTile extends StatelessWidget {
  /// Creates a thumbnail tile frame. [selectedBorder] and
  /// [unselectedOpacity] default to the [ViewfinderThumbnails] defaults.
  const ViewfinderThumbnailTile({
    super.key,
    required this.selected,
    required this.child,
    this.selectedBorder = defaultSelectedBorder,
    this.unselectedOpacity = defaultUnselectedOpacity,
  });

  /// Whether the tile shows the current page: full opacity and
  /// [selectedBorder].
  final bool selected;

  /// The tile's content, clipped to the tile.
  final Widget child;

  /// Painted over [child] while [selected].
  final Border selectedBorder;

  /// Opacity of the whole tile while not [selected].
  final double unselectedOpacity;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    duration: const .new(milliseconds: 150),
    opacity: selected ? 1.0 : unselectedOpacity,
    child: DecoratedBox(
      // Foreground, so the selection border stays visible over a
      // cover-fit image.
      position: .foreground,
      decoration: BoxDecoration(border: selected ? selectedBorder : null),
      // A small source decodes below the tile size (the decode never
      // upscales), so the cover fit can paint past the tile.
      child: ClipRect(child: child),
    ),
  );
}

/// The default thumbnail tile's image: [image] decoded at the size the
/// tile needs, cover-fit, with a neutral placeholder on error.
///
/// The decode covers a square of the larger finite side of its
/// constraints × the device pixel ratio, keeping the photo's aspect
/// ratio, so a large photo does not decode at full resolution for a
/// 56-pixel tile. It never exceeds the photo's own size: a photo whose
/// short side is already that small (or smaller) decodes as it is.
/// Without a finite side (unbounded both ways) the image decodes at its
/// own size. A [ResizeImage] around [image] is looked through: the tile
/// decodes the photo inside it at the tile's size.
///
/// It sizes the decode from its constraints with a [LayoutBuilder], so
/// it cannot report intrinsic dimensions: do not place it where an
/// ancestor asks for them, such as inside `IntrinsicHeight`.
///
/// See [ViewfinderThumbnailTile] for composing it into a custom tile.
class ViewfinderThumbnailImage extends StatelessWidget {
  /// Creates a thumbnail image for [image].
  const ViewfinderThumbnailImage({
    super.key,
    required this.image,
    this.errorBuilder,
  });

  /// The photo shown.
  final ImageProvider image;

  /// Builds the widget shown when [image] fails to load. Defaults to a
  /// neutral placeholder (a 12 %-white `ColoredBox`), which avoids the
  /// broken-image icon Flutter would otherwise draw.
  final ImageErrorWidgetBuilder? errorBuilder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final bounded =
          constraints.hasBoundedWidth || constraints.hasBoundedHeight;
      final side = math.max(
        constraints.hasBoundedWidth ? constraints.maxWidth : 0.0,
        constraints.hasBoundedHeight ? constraints.maxHeight : 0.0,
      );
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
      final provider = bounded
          // The tile decodes its own size; a ResizeImage around the
          // photo sizes it for the page, so decode the photo inside. A
          // zero-size tile still decodes small (1 px), not in full.
          ? CoverResizeImage(
              contentProvider(image),
              size: math.max(1, (side * dpr).ceil()),
            )
          : image;
      return Image(
        image: provider,
        fit: .cover,
        gaplessPlayback: true,
        errorBuilder:
            errorBuilder ??
            (_, _, _) => const ColoredBox(color: colors.white12),
      );
    },
  );
}
