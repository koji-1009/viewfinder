/// @docImport 'package:viewfinder/src/thumbnail_bar.dart';
/// @docImport 'package:viewfinder/src/thumbnail_strip.dart';
/// @docImport 'package:viewfinder/src/thumbnail_tile.dart';
library;

import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/internal/colors.dart' as colors;
import 'package:viewfinder/src/internal/position_axis.dart';
import 'package:viewfinder/src/viewfinder.dart' show Viewfinder;

/// Where the thumbnail strip sits relative to the main viewer.
enum ViewfinderThumbnailPosition {
  /// Above the main viewer, horizontal strip.
  top,

  /// Below the main viewer, horizontal strip.
  bottom,

  /// Left of the main viewer, vertical strip.
  left,

  /// Right of the main viewer, vertical strip.
  right,
}

/// Signature for fully custom thumbnail builders.
typedef ViewfinderThumbnailItemBuilder = Widget Function(
  BuildContext context,
  int index,
  bool selected,
);

/// Builds the screen-reader label for a thumbnail tile. See
/// [ViewfinderThumbnails.semanticLabelBuilder].
typedef ViewfinderThumbnailSemanticLabelBuilder = String Function(
  int index,
  bool selected,
);

/// Configures the optional thumbnail strip shown alongside a [Viewfinder].
@immutable
class ViewfinderThumbnails {
  /// Creates a thumbnail strip config with library defaults
  /// (bottom, 56-pt tiles, white selected border).
  const ViewfinderThumbnails({
    this.position = .bottom,
    this.size = 56,
    this.spacing = 4,
    this.padding = const .all(8),
    this.safeArea = true,
    this.selectedBorder = const Border.fromBorderSide(
      BorderSide(color: colors.white, width: 2),
    ),
    this.unselectedOpacity = 0.55,
    this.backgroundColor = colors.black54,
    this.errorBuilder,
    this.itemBuilder,
    this.semanticLabelBuilder,
    this.selectOnScroll = false,
  });

  /// Convenience constructor for callers that always provide a custom
  /// [itemBuilder]. Identical to the default constructor but makes
  /// [itemBuilder] required at the call site.
  const ViewfinderThumbnails.custom({
    this.position = .bottom,
    this.size = 56,
    this.spacing = 4,
    this.padding = const .all(8),
    this.safeArea = true,
    this.backgroundColor = colors.black54,
    required ViewfinderThumbnailItemBuilder this.itemBuilder,
    this.semanticLabelBuilder,
    this.selectOnScroll = false,
  }) : selectedBorder = const Border.fromBorderSide(
         BorderSide(color: colors.white, width: 2),
       ),
       unselectedOpacity = 0.55,
       errorBuilder = null;

  /// Where the strip sits relative to the main viewer: the edge the
  /// `Viewfinder.thumbnails` shorthand anchors it to, and the edge a
  /// [ViewfinderThumbnailStrip] outside the bar slot lays out for. A
  /// strip inside a [ViewfinderBar] follows the bar's
  /// [ViewfinderBar.position] instead.
  final ViewfinderThumbnailPosition position;

  /// Tile edge length in logical pixels (square tiles).
  final double size;

  /// Gap between adjacent tiles in logical pixels.
  final double spacing;

  /// Internal content padding for the thumbnail strip. Combined with
  /// [safeArea] to produce the final inset. With [selectOnScroll], only
  /// its cross-axis sides apply.
  final EdgeInsets padding;

  /// When `true` (default), the outer edge of the strip respects the
  /// platform's safe-area inset — for example, a `.bottom` strip clears
  /// the iOS home indicator and a landscape notch on the sides. The
  /// [backgroundColor] still paints edge-to-edge through the inset.
  /// Set `false` to opt out and manage the inset yourself via [padding].
  final bool safeArea;

  /// Applied to the default tile only. Ignored when [itemBuilder] is
  /// provided — the builder owns the entire visual treatment.
  final Border selectedBorder;

  /// Applied to the default tile only. See [selectedBorder].
  final double unselectedOpacity;

  /// Background painted edge-to-edge behind the strip (including the
  /// safe-area inset when [safeArea] is true).
  final Color backgroundColor;

  /// Applied to the default tile only — fires when a thumbnail's
  /// [ImageProvider] fails to decode. Defaults to a neutral grey
  /// placeholder (a 12%-white `ColoredBox`) when null, which avoids
  /// the broken-image icon Flutter would otherwise render.
  /// Ignored when [itemBuilder] is provided — the builder owns the
  /// entire visual treatment, including error handling.
  final ImageErrorWidgetBuilder? errorBuilder;

  /// Optional fully custom tile builder. When provided, [selectedBorder]
  /// and [unselectedOpacity] are skipped — the builder receives the
  /// `selected` flag and renders the tile exactly as returned. To keep
  /// the default look around other content (a blurred photo, a badge),
  /// build the tile from [ViewfinderThumbnailTile] and
  /// [ViewfinderThumbnailImage], the parts the default tile is made of.
  final ViewfinderThumbnailItemBuilder? itemBuilder;

  /// Builds the screen-reader label for each tile. Defaults to
  /// `'Thumbnail ${index + 1}'` — supply your own for localization.
  /// Tiles are exposed as buttons with the selected state either way.
  final ViewfinderThumbnailSemanticLabelBuilder? semanticLabelBuilder;

  /// Turns the strip into a scrubber. When `true`, the strip snaps so a
  /// tile always sits at its centre, and the centred tile becomes the
  /// current page while the user drags, flings, or wheel-scrolls the
  /// strip — the first and last tiles can be centred too. Tapping a
  /// tile still selects it. Default `false`: the strip scrolls freely
  /// and only a tap changes the page.
  ///
  /// While scrubbing, the pager jumps (no animation) and
  /// `Viewfinder.onPageChanged` fires as the centred tile changes from
  /// frame to frame; a page skipped within one frame is not reported.
  /// Adjacent-page precaching and the screen-reader page announcement
  /// wait until the scrub ends. (With `Viewfinder.allowImplicitScrolling`
  /// on, the default, the pager still builds — and so decodes — the
  /// pages next to each one shown.)
  ///
  /// The main-axis sides of [padding] give way to the padding that lets
  /// the first and last tiles reach the centre; its cross-axis sides
  /// still apply.
  final bool selectOnScroll;

  /// True when [position] is top or bottom. Follows [position], so it
  /// describes the `Viewfinder.thumbnails` shorthand placement only.
  bool get isHorizontal => position.runsHorizontally;

  /// Strip thickness on its cross axis — tile [size] plus the padding
  /// stacked across the strip, for the [position] the
  /// `Viewfinder.thumbnails` shorthand uses. Excludes any safe-area
  /// inset.
  double get crossExtent =>
      size + (isHorizontal ? padding.vertical : padding.horizontal);

  /// Identity tuple backing [==] and [hashCode] — one field list
  /// instead of two parallel ones (records compare and hash
  /// structurally).
  Object get _props => (
    position,
    size,
    spacing,
    padding,
    safeArea,
    selectedBorder,
    unselectedOpacity,
    backgroundColor,
    errorBuilder,
    itemBuilder,
    semanticLabelBuilder,
    selectOnScroll,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ViewfinderThumbnails && other._props == _props;

  @override
  int get hashCode => _props.hashCode;
}
