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
class GalleryLayout extends StatelessWidget {
  const GalleryLayout({
    super.key,
    required this.position,
    required this.pager,
    this.overlays,
    this.bar,
    required this.onPagerLayout,
  });

  /// Called with the pager's size right before it is laid out.
  final ValueChanged<Size> onPagerLayout;
  final ViewfinderThumbnailPosition position;
  final Widget pager;
  final Widget? overlays;
  final Widget? bar;

  @override
  Widget build(BuildContext context) {
    final overlays = this.overlays;
    final bar = this.bar;
    return CustomMultiChildLayout(
      delegate: _GalleryLayoutDelegate(
        position: position,
        onPagerLayout: onPagerLayout,
      ),
      children: [
        LayoutId(id: _Slot.pager, child: pager),
        if (overlays != null)
          LayoutId(
            id: _Slot.overlays,
            // The delegate hands the bar's thickness down with the
            // constraints, so this rebuilds whenever it changes.
            child: LayoutBuilder(
              builder: (context, constraints) => _withEdgeInsetReduced(
                context,
                position,
                (constraints as _OverlayConstraints).covered,
                overlays,
              ),
            ),
          ),
        if (bar != null) LayoutId(id: _Slot.bar, child: bar),
      ],
    );
  }
}

enum _Slot { pager, overlays, bar }

/// The overlay slot's constraints: tight to what the bar leaves, and the
/// bar's thickness ([covered]) on its edge, so the slot's
/// [LayoutBuilder] receives the thickness with its layout.
class _OverlayConstraints extends BoxConstraints {
  _OverlayConstraints(super.size, {required this.covered}) : super.tight();

  final double covered;

  @override
  bool operator ==(Object other) =>
      super == other &&
      other is _OverlayConstraints &&
      other.covered == covered;

  @override
  int get hashCode => Object.hash(super.hashCode, covered);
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
  _GalleryLayoutDelegate({required this.position, required this.onPagerLayout});

  final ValueChanged<Size> onPagerLayout;
  final ViewfinderThumbnailPosition position;

  bool get _horizontal => position.runsHorizontally;

  @override
  void performLayout(Size size) {
    onPagerLayout(size);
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
    if (hasChild(_Slot.overlays)) {
      final inner = switch (position) {
        .bottom => Size(size.width, size.height - extent),
        .top => Size(size.width, size.height - extent),
        .left => Size(size.width - extent, size.height),
        .right => Size(size.width - extent, size.height),
      };
      layoutChild(_Slot.overlays, _OverlayConstraints(inner, covered: extent));
      positionChild(_Slot.overlays, switch (position) {
        .top => Offset(0, extent),
        .left => Offset(extent, 0),
        .bottom || .right => Offset.zero,
      });
    }
  }

  @override
  bool shouldRelayout(_GalleryLayoutDelegate oldDelegate) =>
      oldDelegate.position != position;
}
