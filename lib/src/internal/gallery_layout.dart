import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/internal/position_axis.dart';
import 'package:viewfinder/src/thumbnails.dart';

/// Lays out the gallery's layers: the full-bleed [pager], the
/// [overlays] (page indicator and chrome overlays), and the thumbnail
/// [bar] on [position]'s edge, painted in that order.
///
/// The bar decides its own thickness; the overlays are laid out in what
/// the bar leaves, and the safe-area inset on the bar's edge is reduced
/// by the bar's thickness for them, so an overlay applying its own
/// `SafeArea` clears only the part of the inset the bar does not cover.
///
/// Always mounted, with the pager in a stable slot, so adding or
/// removing the bar or the overlays never recreates the pager.
/// Internal — `Viewfinder` uses this to keep its build method
/// declarative.
class GalleryLayout extends StatefulWidget {
  const GalleryLayout({
    super.key,
    required this.position,
    required this.pager,
    this.overlays,
    this.bar,
  });

  final ViewfinderThumbnailPosition position;
  final Widget pager;
  final Widget? overlays;
  final Widget? bar;

  @override
  State<GalleryLayout> createState() => _GalleryLayoutState();
}

enum _Slot { pager, overlays, bar }

/// The bar's measured thickness, written by the layout delegate before
/// the overlay slot is laid out and read by that slot's
/// [LayoutBuilder] during the same layout pass.
class _BarExtent {
  double value = 0;
}

class _GalleryLayoutState extends State<GalleryLayout> {
  final _barExtent = _BarExtent();

  @override
  Widget build(BuildContext context) {
    final overlays = widget.overlays;
    final bar = widget.bar;
    final position = widget.position;
    return CustomMultiChildLayout(
      delegate: _GalleryLayoutDelegate(
        position: position,
        barExtent: _barExtent,
        hasBar: bar != null,
      ),
      children: [
        LayoutId(id: _Slot.pager, child: widget.pager),
        if (overlays != null)
          LayoutId(
            id: _Slot.overlays,
            // Rebuilt whenever its constraints change, which they do
            // whenever the bar's thickness does.
            child: LayoutBuilder(
              builder: (context, constraints) => _withEdgeInsetReduced(
                context,
                position,
                bar == null ? 0 : _barExtent.value,
                overlays,
              ),
            ),
          ),
        if (bar != null) LayoutId(id: _Slot.bar, child: bar),
      ],
    );
  }
}

/// [child] with the padding and view padding on [position]'s edge
/// reduced by [covered] (never below zero).
///
/// The [MediaQuery] stays in the tree when nothing is covered, so a bar
/// growing from or shrinking to zero thickness (or turning on and off)
/// keeps the overlays' state.
Widget _withEdgeInsetReduced(
  BuildContext context,
  ViewfinderThumbnailPosition position,
  double covered,
  Widget child,
) {
  final data = MediaQuery.maybeOf(context);
  if (data == null) return child;
  if (covered <= 0) return MediaQuery(data: data, child: child);
  EdgeInsets reduce(EdgeInsets insets) => switch (position) {
    .bottom => insets.copyWith(bottom: math.max(0, insets.bottom - covered)),
    .top => insets.copyWith(top: math.max(0, insets.top - covered)),
    .left => insets.copyWith(left: math.max(0, insets.left - covered)),
    .right => insets.copyWith(right: math.max(0, insets.right - covered)),
  };
  return MediaQuery(
    data: data.copyWith(
      padding: reduce(data.padding),
      viewPadding: reduce(data.viewPadding),
    ),
    child: child,
  );
}

class _GalleryLayoutDelegate extends MultiChildLayoutDelegate {
  _GalleryLayoutDelegate({
    required this.position,
    required this.barExtent,
    required this.hasBar,
  });

  final ViewfinderThumbnailPosition position;
  final _BarExtent barExtent;
  final bool hasBar;

  bool get _horizontal => position.runsHorizontally;

  @override
  void performLayout(Size size) {
    layoutChild(_Slot.pager, BoxConstraints.tight(size));
    positionChild(_Slot.pager, Offset.zero);

    var extent = 0.0;
    if (hasChild(_Slot.bar)) {
      // Full length along the edge, its own thickness across it.
      final barSize = layoutChild(
        _Slot.bar,
        _horizontal
            ? BoxConstraints(
                minWidth: size.width,
                maxWidth: size.width,
                maxHeight: size.height,
              )
            : BoxConstraints(
                minHeight: size.height,
                maxHeight: size.height,
                maxWidth: size.width,
              ),
      );
      extent = _horizontal ? barSize.height : barSize.width;
      positionChild(_Slot.bar, switch (position) {
        .bottom => Offset(0, size.height - extent),
        .top => Offset.zero,
        .left => Offset.zero,
        .right => Offset(size.width - extent, 0),
      });
    }
    barExtent.value = extent;

    if (hasChild(_Slot.overlays)) {
      final inner = switch (position) {
        .bottom => Size(size.width, size.height - extent),
        .top => Size(size.width, size.height - extent),
        .left => Size(size.width - extent, size.height),
        .right => Size(size.width - extent, size.height),
      };
      layoutChild(_Slot.overlays, BoxConstraints.tight(inner));
      positionChild(_Slot.overlays, switch (position) {
        .top => Offset(0, extent),
        .left => Offset(extent, 0),
        .bottom || .right => Offset.zero,
      });
    }
  }

  @override
  bool shouldRelayout(_GalleryLayoutDelegate oldDelegate) =>
      oldDelegate.position != position || oldDelegate.hasBar != hasBar;
}
