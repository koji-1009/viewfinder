/// @docImport 'package:viewfinder/src/thumbnail_strip.dart';
/// @docImport 'package:viewfinder/src/viewfinder.dart';
library;

import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/item.dart';
import 'package:viewfinder/src/thumbnails.dart';

/// Builds the widget shown in a [ViewfinderBar] slot.
typedef ViewfinderBarBuilder = Widget Function(
  BuildContext context,
  ViewfinderGalleryHandle gallery,
);

/// Puts a widget of your own where the thumbnail strip goes — the
/// [Viewfinder.thumbnailBar] slot.
///
/// The widget [builder] returns sits on [position]'s edge, over the
/// full-bleed pager. It gets the full length of that edge and decides
/// its own thickness; the gallery measures it and keeps the page
/// indicator and `chromeOverlays` clear of it. It fades with the
/// gallery's chrome like the built-in strip. The widget handles its own
/// background and safe-area inset.
///
/// [ViewfinderThumbnailStrip] is the built-in strip as a widget, for
/// composing it with something else in the slot.
@immutable
class ViewfinderBar {
  /// Creates a bar slot config.
  const ViewfinderBar({this.position = .bottom, required this.builder});

  /// The edge of the gallery the bar sits on.
  final ViewfinderThumbnailPosition position;

  /// Builds the bar from the gallery's current state.
  final ViewfinderBarBuilder builder;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ViewfinderBar &&
          other.position == position &&
          other.builder == builder;

  @override
  int get hashCode => Object.hash(position, builder);
}

/// What a [ViewfinderBar] is given to talk to its gallery: a snapshot
/// of the gallery's state taken when the bar is built, and the calls
/// that move it.
///
/// A new handle is passed on every build, so compare one build's
/// [currentIndex] with the next to see a page change.
@immutable
final class ViewfinderGalleryHandle {
  /// Creates a handle. The gallery creates one per build; construct
  /// your own to test a bar outside a gallery.
  const ViewfinderGalleryHandle({
    required this.itemCount,
    required this.currentIndex,
    required this.position,
    required this.reverse,
    required this._itemAt,
    required this._onGoTo,
    required this._onScrubTo,
    required this._onEndScrub,
  });

  /// Number of pages in the gallery.
  final int itemCount;

  /// Index of the page shown when this handle was built.
  final int currentIndex;

  /// The edge the bar sits on.
  final ViewfinderThumbnailPosition position;

  /// The gallery's `reverse` flag, as given. A horizontal bar built
  /// from a list already follows the ambient [Directionality], exactly
  /// as the pager does; pass this flag to the list's own `reverse` to
  /// match the pager's order.
  final bool reverse;

  final ViewfinderItem Function(int index) _itemAt;
  final Future<void> Function(int index, {required bool animate}) _onGoTo;
  final bool Function(int index) _onScrubTo;
  final VoidCallback _onEndScrub;

  /// The item the gallery shows at [index], as its `itemBuilder` built
  /// it. Its per-page settings — [ViewfinderItem.semanticLabel] for a
  /// tile's label, [ViewfinderItem.hero] — are readable here; the image
  /// or widget it shows is not public, so a bar that draws thumbnails
  /// takes them from the app's own data, the data its `itemBuilder`
  /// builds items from.
  ViewfinderItem itemAt(int index) => _itemAt(index);

  /// Turns the gallery to [index], animated unless [animate] is
  /// `false` — what a tap on a thumbnail does. The same as
  /// [ViewfinderController.animateTo] / [ViewfinderController.jumpTo].
  /// Ends a scrub in progress.
  Future<void> goTo(int index, {bool animate = true}) =>
      _onGoTo(index, animate: animate);

  /// Shows [index] at once while the user scrubs through the bar.
  ///
  /// The pager jumps without animating and `onPageChanged` fires, but
  /// adjacent-page precaching and the screen-reader announcement wait
  /// for [endScrub]. (With `Viewfinder.allowImplicitScrolling` on, the
  /// default, the pager still builds — and so decodes — the pages next
  /// to each one shown.) Call it on every scroll update of the scrub,
  /// even when the index has not changed: it also keeps the chrome's
  /// auto-hide timer from fading the bar out under the finger.
  ///
  /// Returns `false`, and does nothing, while the gallery is leaving
  /// the tree, and once a navigation that is not a scrub has ended the
  /// scrub (see [endScrub]): the page that navigation turned to wins.
  /// The bar should stop following its gesture, call [endScrub] when
  /// the gesture ends, and show the current page again.
  bool scrubTo(int index) => _onScrubTo(index);

  /// Ends a scrub begun with [scrubTo]: precaches around the page the
  /// scrub stopped on and announces it.
  ///
  /// A navigation that is not a scrub — [goTo], the controller, a key,
  /// a swipe on the pager — also ends it, and [scrubTo] then refuses
  /// every call until the bar calls [endScrub] for the gesture it was
  /// following. Call [endScrub] at the end of every scrub gesture.
  void endScrub() => _onEndScrub();
}
