import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/item.dart';
import 'package:viewfinder/src/thumbnails.dart';

/// What a gallery offers only its own widgets — the built-in thumbnail
/// strip. Not exported: the public API is `Viewfinder.of` and the
/// controllers.
@immutable
final class GalleryInternals {
  const GalleryInternals({
    required this.itemBuilder,
    required this.itemContext,
    required this.scrubTo,
    required this.endScrub,
  });

  /// The gallery's `Viewfinder.itemBuilder`.
  final ViewfinderItem Function(BuildContext context, int index) itemBuilder;

  /// The context the gallery calls [itemBuilder] with: its own.
  final BuildContext itemContext;

  /// The item the gallery shows at a logical index.
  ViewfinderItem itemAt(int index) => itemBuilder(itemContext, index);

  /// Shows a page at once while the user scrubs the strip; adjacent
  /// precaching and the page announcement wait for [endScrub]. Returns
  /// `false`, doing nothing, while the gallery is leaving the tree and
  /// once another navigation has ended the scrub — until [endScrub].
  final bool Function(int index) scrubTo;

  /// Ends the scrub: precaches around its page and announces it.
  final VoidCallback endScrub;

  Object get _props => (itemBuilder, itemContext, scrubTo, endScrub);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GalleryInternals && other._props == _props;

  @override
  int get hashCode => _props.hashCode;
}

/// Provides [GalleryInternals] below a gallery.
class GalleryInternalsScope extends InheritedWidget {
  const GalleryInternalsScope({
    super.key,
    required this.internals,
    required super.child,
  });

  final GalleryInternals internals;

  static GalleryInternals? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<GalleryInternalsScope>()
      ?.internals;

  @override
  bool updateShouldNotify(GalleryInternalsScope oldWidget) =>
      oldWidget.internals != internals;
}

/// Marks the bar slot, so a strip can tell whether it sits in it.
class BarSlotScope extends InheritedWidget {
  const BarSlotScope({super.key, required this.position, required super.child});

  /// The edge the slot is on.
  final ViewfinderThumbnailPosition position;

  /// The edge of the bar slot [context] is in, or null outside one.
  static ViewfinderThumbnailPosition? positionOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BarSlotScope>()?.position;

  @override
  bool updateShouldNotify(BarSlotScope oldWidget) =>
      oldWidget.position != position;
}
