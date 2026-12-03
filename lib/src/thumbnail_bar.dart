/// @docImport 'package:viewfinder/src/thumbnail_strip.dart';
/// @docImport 'package:viewfinder/src/viewfinder.dart';
library;

import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/thumbnails.dart';

/// Puts a widget of your own where the thumbnail strip goes — the
/// [Viewfinder.thumbnailBar] slot.
///
/// [child] sits on [position]'s edge, over the full-bleed pager. It gets
/// the full length of that edge and decides its own thickness; the
/// gallery measures it and keeps the page indicator and
/// `chromeOverlays` clear of it. It fades with the gallery's chrome like
/// the built-in strip. The widget handles its own background and
/// safe-area inset.
///
/// The bar reads the gallery's state with [Viewfinder.of] — the page
/// count, the current page, the controller that turns the page — like
/// anything else built inside the gallery:
///
/// ```dart
/// class PageCounter extends StatelessWidget {
///   const PageCounter({super.key});
///
///   @override
///   Widget build(BuildContext context) {
///     final gallery = Viewfinder.of(context);
///     return GestureDetector(
///       onTap: () => gallery.controller.animateTo(0),
///       child: Text('${gallery.currentIndex + 1} / ${gallery.itemCount}'),
///     );
///   }
/// }
/// ```
///
/// [ViewfinderThumbnailStrip] is the built-in strip as a widget, for
/// composing it with something else in the slot.
@immutable
class ViewfinderBar {
  /// Creates a bar slot config.
  const ViewfinderBar({this.position = .bottom, required this.child});

  /// The edge of the gallery the bar sits on.
  final ViewfinderThumbnailPosition position;

  /// The bar.
  final Widget child;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ViewfinderBar &&
          other.position == position &&
          other.child == child;

  @override
  int get hashCode => Object.hash(position, child);
}
