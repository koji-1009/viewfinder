import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/hero.dart';
import 'package:viewfinder/src/initial_scale.dart';
import 'package:viewfinder/src/viewfinder.dart' show Viewfinder;

/// Wraps one gallery page's viewer: see [ViewfinderItem.pageFrameBuilder].
///
/// Place [child] exactly once in the returned tree.
typedef ViewfinderPageFrameBuilder = Widget Function(
  BuildContext context,
  Widget child,
);

/// Describes a single page of a [Viewfinder] gallery.
///
/// Construct via [ViewfinderItem.new] (image-backed) or
/// [ViewfinderItem.child] (custom widget).
@immutable
sealed class ViewfinderItem {
  const ViewfinderItem._({
    this.hero,
    this.initialScale,
    this.minScale,
    this.maxScale,
    this.doubleTapScales,
    this.semanticLabel,
    this.onLongPress,
    this.onLongPressStart,
    this.onSecondaryTapUp,
    this.pageFrameBuilder,
  }) : assert(
         minScale == null || (minScale > 0 && minScale <= 1.0),
         'minScale is relative to the initial scale '
         '(1.0 = the initialScale baseline).',
       ),
       assert(
         maxScale == null || maxScale >= 1.0,
         'maxScale is relative to the initial scale '
         '(1.0 = the initialScale baseline).',
       ),
       assert(minScale == null || maxScale == null || maxScale >= minScale);

  /// `ImageProvider`-backed page. The provider is fed straight to
  /// `Image(provider)`; wrap with `ResizeImage` yourself if you want to
  /// cap decode size for memory.
  const factory ViewfinderItem({
    required ImageProvider image,
    ImageProvider? thumbImage,
    ViewfinderHero? hero,
    ImageLoadingBuilder? loadingBuilder,
    ImageErrorWidgetBuilder? errorBuilder,
    ViewfinderInitialScale? initialScale,
    double? minScale,
    double? maxScale,
    List<double>? doubleTapScales,
    String? semanticLabel,
    GestureLongPressCallback? onLongPress,
    GestureLongPressStartCallback? onLongPressStart,
    GestureTapUpCallback? onSecondaryTapUp,
    Duration thumbCrossFadeDuration,
    Curve thumbCrossFadeCurve,
    bool gaplessPlayback,
    ViewfinderPageFrameBuilder? pageFrameBuilder,
  }) = ViewfinderImageItem;

  /// Custom-widget page. The [child] is wrapped with the same zoom +
  /// pan gestures as an image-backed page.
  ///
  /// [contentKey] identifies the rendered content for the gallery's
  /// per-page transform reset logic. When the parent rebuilds the same
  /// slot with a different [contentKey] (e.g. a re-order or swap-in),
  /// the previous photo's pan/zoom is dropped instead of leaking to
  /// the new content. For the image-backed variant the provider's `==`
  /// supplies this signal automatically; for `.child` the [child]
  /// widget identity is unreliable (inline `Text(...)` etc. are fresh
  /// every rebuild), so the caller hands the gallery a stable handle.
  const factory ViewfinderItem.child({
    required Widget child,
    required Object contentKey,
    ViewfinderHero? hero,
    ViewfinderInitialScale? initialScale,
    double? minScale,
    double? maxScale,
    List<double>? doubleTapScales,
    String? semanticLabel,
    GestureLongPressCallback? onLongPress,
    GestureLongPressStartCallback? onLongPressStart,
    GestureTapUpCallback? onSecondaryTapUp,
    ViewfinderPageFrameBuilder? pageFrameBuilder,
  }) = ViewfinderChildItem;

  /// Per-item Hero configuration. Null opts out.
  final ViewfinderHero? hero;

  /// Per-item override of the gallery's `defaultInitialScale`.
  final ViewfinderInitialScale? initialScale;

  /// Per-item override of the gallery's `minScale`.
  final double? minScale;

  /// Per-item override of the gallery's `maxScale`.
  final double? maxScale;

  /// Per-item override of the gallery's `doubleTapScales`. Pass `[]`
  /// to disable double-tap zoom (both flavors) for this page only —
  /// useful for pages whose child handles its own taps, e.g. a video
  /// player where a double-tap should seek instead of zoom.
  final List<double>? doubleTapScales;

  /// Semantic label for screen readers.
  final String? semanticLabel;

  /// Per-item long-press callback — the standard mobile entry point
  /// for save / share / context actions.
  final GestureLongPressCallback? onLongPress;

  /// Like [onLongPress], with the press position for anchoring a
  /// context menu.
  final GestureLongPressStartCallback? onLongPressStart;

  /// Secondary-button (mouse right-click) tap with position — the
  /// desktop / web counterpart of [onLongPress].
  final GestureTapUpCallback? onSecondaryTapUp;

  /// Wraps this page's viewer in widgets that belong to the page but
  /// not to the photo — a content-warning barrier, a caption, a badge,
  /// an upload status. The frame sits inside the pager (it slides with
  /// the page) and outside the zoom/pan transform (it does not scale or
  /// pan). `child` is the page's viewer; place it exactly once in the
  /// returned tree. A frame that leaves `child` out disposes the viewer:
  /// its zoom is gone when it comes back.
  ///
  /// The frame reads its page with `Viewfinder.pageOf` (index, whether
  /// it is the current page, its transform) and the gallery with
  /// `Viewfinder.of`.
  ///
  /// - The frame receives the page's viewport constraints, the same the
  ///   viewer gets; `Viewfinder.pageSpacing` stays outside it.
  /// - Adding, removing, or reshaping the frame keeps the viewer's
  ///   state (zoom, loaded image). The frame's own state follows the
  ///   content: when a slot starts showing other content (a different
  ///   [ViewfinderItem.new] `image`, or a different
  ///   [ViewfinderItem.child] `contentKey`), the frame is built afresh;
  ///   a resize that changes only a `ResizeImage` around the same
  ///   photo keeps it. Like any page state, it lasts as long as the
  ///   page is built: a page that leaves the pager's cache starts over
  ///   (unless `Viewfinder.keepAlivePages`), and each loop slot showing
  ///   the same item has its own.
  /// - The zoomed photo is not clipped to `child`'s rect: it paints over
  ///   frame widgets painted before `child`, beside or above it. Put
  ///   `child` first in a `Stack`, or wrap it in `ClipRect` when the
  ///   frame lays out widgets next to it (a caption above the photo).
  /// - Widgets that keep an old and a new child mounted together, such
  ///   as `AnimatedSwitcher` and `AnimatedCrossFade`, must animate only
  ///   the overlay — `Stack(children: [child, AnimatedSwitcher(child:
  ///   barrier)])` — never switch a subtree that contains `child`.
  /// - The [hero] stays inside the viewer: only the photo flies, without
  ///   the frame. The default thumbnail tile does not show the frame
  ///   either; to hide a photo in the strip too, decorate its tile with
  ///   `ViewfinderThumbnailTile` and `ViewfinderThumbnailImage` in a
  ///   `ViewfinderThumbnails.custom` builder.
  ///
  /// Gestures: any hit-testable widget the frame paints over `child`
  /// (an opaque box, but also `Text` or an `Image`) receives pointer
  /// events before the viewer, so inside its rect it blocks this page's
  /// own gestures — pinch and pan zoom, double-tap and double-tap-drag
  /// zoom, mouse-wheel zoom, [onLongPress], [onLongPressStart], and
  /// [onSecondaryTapUp]. Wrap such a widget in `IgnorePointer` to let
  /// those gestures through, or wrap `child` in `AbsorbPointer` to block
  /// them over the whole photo. Gestures the gallery handles above the
  /// page keep working over it: swiping between pages, the chrome tap,
  /// drag-to-dismiss, and wheel paging; in the default wheel-zoom mode
  /// the wheel does nothing there. Over a blocking widget:
  /// - no double-tap recognizer competes, so a tap toggles the chrome at
  ///   once and a double-tap toggles it twice; an `onTap` of the widget
  ///   itself wins over the chrome tap;
  /// - a photo that overflows the page — zoomed in, or shown at an
  ///   [initialScale] that does not fit (a `cover` scale, a `contain`
  ///   factor above 1) — keeps the page swipe-locked and drag-to-dismiss
  ///   off, because the pan that would reach its edge no longer reaches
  ///   the viewer. A frame that shows a blocking widget over a page the
  ///   user zoomed resets it itself:
  ///   `Viewfinder.pageOf(context).imageController.reset()`. A photo
  ///   that overflows at its [initialScale] stays locked at that scale;
  ///   while a blocking widget covers it, give the item an
  ///   [initialScale] that fits, such as
  ///   `ViewfinderInitialScale.contain()`: a changed [initialScale]
  ///   snaps the page back to it;
  /// - the photo's [semanticLabel] is still read; wrap the photo in
  ///   `ExcludeSemantics` when the frame hides it.
  ///
  /// Each mounted page carries one keyed wrapper around its viewer so
  /// the viewer can move in and out of the frame; the cost is
  /// negligible.
  final ViewfinderPageFrameBuilder? pageFrameBuilder;
}

/// `ImageProvider`-backed [ViewfinderItem] variant.
final class ViewfinderImageItem extends ViewfinderItem {
  /// Creates an image-backed item. [image] is the only required field;
  /// every other parameter is optional and forwards to the gallery.
  const ViewfinderImageItem({
    required this.image,
    this.thumbImage,
    super.hero,
    this.loadingBuilder,
    this.errorBuilder,
    super.initialScale,
    super.minScale,
    super.maxScale,
    super.doubleTapScales,
    super.semanticLabel,
    super.onLongPress,
    super.onLongPressStart,
    super.onSecondaryTapUp,
    this.thumbCrossFadeDuration = const .new(milliseconds: 200),
    this.thumbCrossFadeCurve = Curves.easeOut,
    this.gaplessPlayback = true,
    super.pageFrameBuilder,
  }) : super._();

  /// The provider rendered as the main image.
  final ImageProvider image;

  /// Low-resolution image shown while [image] is still loading.
  /// Cross-faded to the main image as soon as the first frame decodes.
  ///
  /// The default tile of the thumbnail strip shows it too, in place of
  /// [image], so the strip does not load the full photo. If it fails to
  /// load, the tile shows `ViewfinderThumbnails.errorBuilder`; it does
  /// not fall back to [image].
  final ImageProvider? thumbImage;

  /// Builder rendered while [image] is loading. See [Image.loadingBuilder].
  final ImageLoadingBuilder? loadingBuilder;

  /// Builder rendered when [image] fails to load. See [Image.errorBuilder].
  final ImageErrorWidgetBuilder? errorBuilder;

  /// Cross-fade duration from [thumbImage] to [image].
  final Duration thumbCrossFadeDuration;

  /// Easing curve applied to the [thumbImage] -> [image] cross-fade.
  /// Defaults to [Curves.easeOut].
  final Curve thumbCrossFadeCurve;

  /// Forwarded to [Image.gaplessPlayback]. When `true` (default), keeps
  /// showing the previous frame while [image] decodes.
  final bool gaplessPlayback;
}

/// Custom-widget [ViewfinderItem] variant.
final class ViewfinderChildItem extends ViewfinderItem {
  /// Creates a child-widget item. [child] is rendered with the same
  /// zoom + pan + dismiss machinery as image-backed pages.
  const ViewfinderChildItem({
    required this.child,
    required this.contentKey,
    super.hero,
    super.initialScale,
    super.minScale,
    super.maxScale,
    super.doubleTapScales,
    super.semanticLabel,
    super.onLongPress,
    super.onLongPressStart,
    super.onSecondaryTapUp,
    super.pageFrameBuilder,
  }) : super._();

  /// The widget rendered for this page.
  final Widget child;

  /// Stable identity for [child]. The gallery compares this between
  /// rebuilds (`==`) to decide whether the same slot is showing the
  /// same content; a value change resets the in-page pan/zoom so a
  /// re-ordered slot does not display the previous photo's transform.
  /// See [ViewfinderItem.child] for the rationale.
  final Object contentKey;
}
