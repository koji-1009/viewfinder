import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/item.dart';
import 'package:viewfinder/src/thumbnails.dart';

/// What a gallery offers only its own widgets — the built-in thumbnail
/// strip. Not exported: the public API is `Viewfinder.of` and the
/// controllers.
@immutable
final class GalleryInternals {
  const GalleryInternals({
    required this.gallery,
    required this.itemBuilder,
    required this.beginScrub,
  });

  /// The gallery widget these come from. The app rebuilding the gallery
  /// makes a new one, and then the items may be other ones even when
  /// [itemBuilder] is the same function (a method tear-off).
  final Widget gallery;

  /// The gallery's `Viewfinder.itemBuilder`. The strip calls it with
  /// each tile's own context.
  final ViewfinderItem Function(BuildContext context, int index) itemBuilder;

  /// Starts a scrub: the user scrolls the strip, and the gallery shows
  /// the page under its centre at once. See [GalleryScrub].
  final GalleryScrub Function() beginScrub;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GalleryInternals &&
          identical(other.gallery, gallery) &&
          other.itemBuilder == itemBuilder &&
          other.beginScrub == beginScrub;

  @override
  int get hashCode =>
      Object.hash(identityHashCode(gallery), itemBuilder, beginScrub);
}

/// A scrub in progress, from [GalleryInternals.beginScrub], as a
/// `Drag` is for a scroll position: the gallery ends it when it
/// navigates some other way, starts a newer scrub, or leaves the tree,
/// and from then on it does nothing.
abstract interface class GalleryScrub {
  /// Whether the scrub still acts on the gallery.
  bool get isActive;

  /// Shows the page at [index] at once. Adjacent precaching and the page
  /// announcement wait for [end].
  void jumpTo(int index);

  /// Ends the scrub: precaches around its page and announces it.
  void end();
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
