import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/chrome.dart';
import 'package:viewfinder/src/dismiss.dart';
import 'package:viewfinder/src/hero.dart';
import 'package:viewfinder/src/image.dart';
import 'package:viewfinder/src/initial_scale.dart';
import 'package:viewfinder/src/internal/captured_scope.dart';
import 'package:viewfinder/src/internal/chrome_fade.dart';
import 'package:viewfinder/src/internal/colors.dart' as colors;
import 'package:viewfinder/src/internal/content_provider.dart';
import 'package:viewfinder/src/internal/cover_resize_image.dart';
import 'package:viewfinder/src/internal/dismissible.dart';
import 'package:viewfinder/src/internal/gallery_internals.dart';
import 'package:viewfinder/src/internal/gallery_layout.dart';
import 'package:viewfinder/src/internal/keep_alive_page.dart';
import 'package:viewfinder/src/internal/matrix_utils.dart';
import 'package:viewfinder/src/internal/page_indicator_overlay.dart';
import 'package:viewfinder/src/internal/viewfinder_page.dart';
import 'package:viewfinder/src/item.dart';
import 'package:viewfinder/src/keys.dart';
import 'package:viewfinder/src/page_indicator.dart';
import 'package:viewfinder/src/pan_boundary.dart';
import 'package:viewfinder/src/pan_gate.dart';
import 'package:viewfinder/src/thumbnail_bar.dart';
import 'package:viewfinder/src/thumbnail_strip.dart';
import 'package:viewfinder/src/thumbnails.dart';

/// A swipeable gallery of zoomable photos — the main public widget.
///
/// Built on [PageView.builder] + [ViewfinderImage]. Every affordance —
/// thumbnails, page indicator, drag-to-dismiss, adjacent-page precache —
/// is opt-in via a dedicated config object.
class Viewfinder extends StatefulWidget {
  /// Creates a swipeable photo gallery. [itemCount] and [itemBuilder]
  /// are required; every other parameter is opt-in.
  const Viewfinder({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.controller,
    this.thumbnails,
    this.thumbnailBar,
    this.indicator,
    this.dismiss,
    this.defaultInitialScale = const .contain(),
    this.minScale = 1.0,
    this.maxScale = 8.0,
    this.doubleTapScales = const [1.0, 2.5, 5.0],
    this.backgroundColor = colors.black,
    this.onPageChanged,
    this.pageSpacing = 0,
    this.precacheAdjacent = 1,
    this.allowImplicitScrolling = true,
    this.scrollPhysics,
    this.enableKeyboardShortcuts = true,
    this.autofocus = true,
    this.rotateEnabled = false,
    this.interactionEndFrictionCoefficient = kViewfinderDefaultFlingDrag,
    this.chromeController,
    this.chromeOverlays = const <Widget>[],
    this.chromeFadeDuration = const .new(milliseconds: 220),
    this.pagerAxis = .horizontal,
    this.swipeDragDevices = kViewfinderDefaultSwipeDragDevices,
    this.reverse = false,
    this.allowEdgeHandoff = true,
    this.rubberBandPan = true,
    this.panBoundary = .image,
    this.onScaleStateChanged,
    this.announcePageChanges = true,
    this.pageAnnouncementBuilder,
    this.restorationId,
    this.immersiveSystemUi = false,
    this.keepAlivePages = false,
    this.mouseWheelBehavior = .zoom,
    this.decodeSizeMultiplier,
    this.dismissOnOverscroll = false,
    this.loop = false,
    this.filterQuality = .medium,
  }) : assert(itemCount >= 0),
       assert(minScale > 0),
       assert(maxScale >= minScale),
       assert(
         minScale <= 1.0,
         'minScale is relative to the initial scale (1.0 = the '
         'defaultInitialScale baseline). A value above 1.0 would put '
         'the initial state below the minimum bound.',
       ),
       assert(
         maxScale >= 1.0,
         'maxScale is relative to the initial scale (1.0 = the '
         'defaultInitialScale baseline). A value below 1.0 would put '
         'the initial state above the maximum bound.',
       ),
       assert(precacheAdjacent >= 0),
       assert(
         pagerAxis != Axis.vertical || dismiss == null,
         'Axis.vertical pagerAxis conflicts with ViewfinderDismiss: both '
         'consume vertical drags. Pick one (use a horizontal pager, or '
         'drop dismiss when running a vertical pager).',
       ),
       assert(decodeSizeMultiplier == null || decodeSizeMultiplier > 0),
       assert(
         !dismissOnOverscroll || dismiss != null,
         'dismissOnOverscroll fires the dismiss callback — supply a '
         'ViewfinderDismiss config to use it.',
       ),
       assert(
         !(loop && dismissOnOverscroll),
         'A looping gallery has no first/last page to overscroll past; '
         'dismissOnOverscroll can never fire with loop: true.',
       ),
       assert(
         thumbnails == null || thumbnailBar == null,
         'thumbnails and thumbnailBar fill the same slot; pass one. To '
         'combine the built-in strip with other widgets, build a '
         'ViewfinderThumbnailStrip inside the thumbnailBar builder.',
       );

  /// Quick gallery from a flat list of [ImageProvider]s.
  ///
  /// Equivalent to passing `itemCount: images.length` and an
  /// `itemBuilder` that wraps each provider in a [ViewfinderItem]. The
  /// per-item callbacks ([loadingBuilder], [errorBuilder], [hero],
  /// [semanticLabel], [thumbImage], [onLongPress], [onLongPressStart],
  /// [onSecondaryTapUp], [pageFrameBuilder] — see
  /// [ViewfinderItem.pageFrameBuilder]) and the image-display knobs
  /// ([gaplessPlayback], [thumbCrossFadeDuration], [thumbCrossFadeCurve])
  /// apply to every page; for per-page overrides on `initialScale` /
  /// `minScale` / `maxScale` etc., use the main constructor with a
  /// custom `itemBuilder`.
  factory Viewfinder.images(
    List<ImageProvider> images, {
    Key? key,
    ViewfinderController? controller,
    ViewfinderThumbnails? thumbnails,
    ViewfinderBar? thumbnailBar,
    ViewfinderPageIndicator? indicator,
    ViewfinderDismiss? dismiss,
    ViewfinderInitialScale defaultInitialScale = const .contain(),
    double minScale = 1.0,
    double maxScale = 8.0,
    List<double> doubleTapScales = const [1.0, 2.5, 5.0],
    Color backgroundColor = colors.black,
    ValueChanged<int>? onPageChanged,
    double pageSpacing = 0,
    int precacheAdjacent = 1,
    bool allowImplicitScrolling = true,
    ScrollPhysics? scrollPhysics,
    bool enableKeyboardShortcuts = true,
    bool autofocus = true,
    bool rotateEnabled = false,
    double interactionEndFrictionCoefficient = kViewfinderDefaultFlingDrag,
    ViewfinderChromeController? chromeController,
    List<Widget> chromeOverlays = const <Widget>[],
    Duration chromeFadeDuration = const .new(milliseconds: 220),
    Axis pagerAxis = .horizontal,
    Set<PointerDeviceKind> swipeDragDevices =
        kViewfinderDefaultSwipeDragDevices,
    bool reverse = false,
    bool allowEdgeHandoff = true,
    bool rubberBandPan = true,
    ViewfinderPanBoundary panBoundary = .image,
    ViewfinderScaleStateChanged? onScaleStateChanged,
    bool announcePageChanges = true,
    ViewfinderPageAnnouncementBuilder? pageAnnouncementBuilder,
    String? restorationId,
    bool immersiveSystemUi = false,
    bool keepAlivePages = false,
    ViewfinderMouseWheelBehavior mouseWheelBehavior = .zoom,
    double? decodeSizeMultiplier,
    bool dismissOnOverscroll = false,
    bool loop = false,
    ImageLoadingBuilder? loadingBuilder,
    ImageErrorWidgetBuilder? errorBuilder,
    ViewfinderHero Function(int index)? hero,
    String Function(int index)? semanticLabel,
    ImageProvider Function(int index)? thumbImage,
    void Function(int index)? onLongPress,
    void Function(int index, LongPressStartDetails details)? onLongPressStart,
    void Function(int index, TapUpDetails details)? onSecondaryTapUp,
    Widget Function(BuildContext context, int index, Widget child)?
    pageFrameBuilder,
    Duration thumbCrossFadeDuration = const .new(milliseconds: 200),
    Curve thumbCrossFadeCurve = Curves.easeOut,
    bool gaplessPlayback = true,
    FilterQuality filterQuality = .medium,
  }) {
    return Viewfinder(
      key: key,
      itemCount: images.length,
      itemBuilder: (context, i) => ViewfinderItem(
        image: images[i],
        thumbImage: thumbImage?.call(i),
        hero: hero?.call(i),
        loadingBuilder: loadingBuilder,
        errorBuilder: errorBuilder,
        semanticLabel: semanticLabel?.call(i),
        onLongPress: onLongPress == null ? null : () => onLongPress(i),
        onLongPressStart: onLongPressStart == null
            ? null
            : (details) => onLongPressStart(i, details),
        onSecondaryTapUp: onSecondaryTapUp == null
            ? null
            : (details) => onSecondaryTapUp(i, details),
        pageFrameBuilder: pageFrameBuilder == null
            ? null
            : (context, child) => pageFrameBuilder(context, i, child),
        thumbCrossFadeDuration: thumbCrossFadeDuration,
        thumbCrossFadeCurve: thumbCrossFadeCurve,
        gaplessPlayback: gaplessPlayback,
      ),
      controller: controller,
      thumbnails: thumbnails,
      thumbnailBar: thumbnailBar,
      indicator: indicator,
      dismiss: dismiss,
      defaultInitialScale: defaultInitialScale,
      minScale: minScale,
      maxScale: maxScale,
      doubleTapScales: doubleTapScales,
      backgroundColor: backgroundColor,
      onPageChanged: onPageChanged,
      pageSpacing: pageSpacing,
      precacheAdjacent: precacheAdjacent,
      allowImplicitScrolling: allowImplicitScrolling,
      scrollPhysics: scrollPhysics,
      enableKeyboardShortcuts: enableKeyboardShortcuts,
      autofocus: autofocus,
      rotateEnabled: rotateEnabled,
      interactionEndFrictionCoefficient: interactionEndFrictionCoefficient,
      chromeController: chromeController,
      chromeOverlays: chromeOverlays,
      chromeFadeDuration: chromeFadeDuration,
      pagerAxis: pagerAxis,
      swipeDragDevices: swipeDragDevices,
      reverse: reverse,
      allowEdgeHandoff: allowEdgeHandoff,
      rubberBandPan: rubberBandPan,
      panBoundary: panBoundary,
      onScaleStateChanged: onScaleStateChanged,
      announcePageChanges: announcePageChanges,
      pageAnnouncementBuilder: pageAnnouncementBuilder,
      restorationId: restorationId,
      immersiveSystemUi: immersiveSystemUi,
      keepAlivePages: keepAlivePages,
      mouseWheelBehavior: mouseWheelBehavior,
      decodeSizeMultiplier: decodeSizeMultiplier,
      dismissOnOverscroll: dismissOnOverscroll,
      loop: loop,
      filterQuality: filterQuality,
    );
  }

  /// Quick single-image viewer with optional drag-to-dismiss and chrome.
  ///
  /// Equivalent to a 1-item gallery. Strips out the gallery-only knobs
  /// (`thumbnails`, `indicator`, `pagerAxis`, paging-related options)
  /// since they have no effect with a single page; everything that still
  /// matters — `dismiss`, `chromeController`, `chromeOverlays`,
  /// `controller`, scale knobs — is forwarded.
  factory Viewfinder.single({
    Key? key,
    required ImageProvider image,
    ImageProvider? thumbImage,
    ViewfinderHero? hero,
    String? semanticLabel,
    GestureLongPressCallback? onLongPress,
    GestureLongPressStartCallback? onLongPressStart,
    GestureTapUpCallback? onSecondaryTapUp,
    ViewfinderPageFrameBuilder? pageFrameBuilder,
    ImageLoadingBuilder? loadingBuilder,
    ImageErrorWidgetBuilder? errorBuilder,
    ViewfinderController? controller,
    ViewfinderDismiss? dismiss,
    ViewfinderInitialScale defaultInitialScale = const .contain(),
    double minScale = 1.0,
    double maxScale = 8.0,
    List<double> doubleTapScales = const [1.0, 2.5, 5.0],
    Color backgroundColor = colors.black,
    bool enableKeyboardShortcuts = true,
    bool autofocus = true,
    bool rotateEnabled = false,
    double interactionEndFrictionCoefficient = kViewfinderDefaultFlingDrag,
    ViewfinderChromeController? chromeController,
    List<Widget> chromeOverlays = const <Widget>[],
    Duration chromeFadeDuration = const .new(milliseconds: 220),
    Duration thumbCrossFadeDuration = const .new(milliseconds: 200),
    Curve thumbCrossFadeCurve = Curves.easeOut,
    bool gaplessPlayback = true,
    bool rubberBandPan = true,
    ViewfinderPanBoundary panBoundary = .image,
    ViewfinderScaleStateChanged? onScaleStateChanged,
    bool immersiveSystemUi = false,
    ViewfinderMouseWheelBehavior mouseWheelBehavior = .zoom,
    double? decodeSizeMultiplier,
    bool dismissOnOverscroll = false,
    FilterQuality filterQuality = .medium,
  }) {
    return Viewfinder(
      key: key,
      itemCount: 1,
      itemBuilder: (context, _) => ViewfinderItem(
        image: image,
        thumbImage: thumbImage,
        hero: hero,
        semanticLabel: semanticLabel,
        onLongPress: onLongPress,
        onLongPressStart: onLongPressStart,
        onSecondaryTapUp: onSecondaryTapUp,
        pageFrameBuilder: pageFrameBuilder,
        loadingBuilder: loadingBuilder,
        errorBuilder: errorBuilder,
        thumbCrossFadeDuration: thumbCrossFadeDuration,
        thumbCrossFadeCurve: thumbCrossFadeCurve,
        gaplessPlayback: gaplessPlayback,
      ),
      controller: controller,
      dismiss: dismiss,
      defaultInitialScale: defaultInitialScale,
      minScale: minScale,
      maxScale: maxScale,
      doubleTapScales: doubleTapScales,
      backgroundColor: backgroundColor,
      enableKeyboardShortcuts: enableKeyboardShortcuts,
      autofocus: autofocus,
      rotateEnabled: rotateEnabled,
      interactionEndFrictionCoefficient: interactionEndFrictionCoefficient,
      chromeController: chromeController,
      chromeOverlays: chromeOverlays,
      chromeFadeDuration: chromeFadeDuration,
      rubberBandPan: rubberBandPan,
      panBoundary: panBoundary,
      onScaleStateChanged: onScaleStateChanged,
      immersiveSystemUi: immersiveSystemUi,
      mouseWheelBehavior: mouseWheelBehavior,
      decodeSizeMultiplier: decodeSizeMultiplier,
      dismissOnOverscroll: dismissOnOverscroll,
      filterQuality: filterQuality,
    );
  }

  /// Number of pages in the gallery.
  final int itemCount;

  /// Builds the [ViewfinderItem] shown at the given page index.
  ///
  /// `context` is where the item is used: the gallery's own for its
  /// pages and their precaching, a tile's for the built-in thumbnail
  /// strip.
  final ViewfinderItem Function(BuildContext context, int index) itemBuilder;

  /// Optional [ViewfinderController] for programmatic page changes
  /// (`jumpTo` / `animateTo`) and zoom reset.
  final ViewfinderController? controller;

  /// Optional thumbnail strip — see [ViewfinderThumbnails]. Shorthand
  /// for a [thumbnailBar] holding a [ViewfinderThumbnailStrip] at
  /// [ViewfinderThumbnails.position].
  final ViewfinderThumbnails? thumbnails;

  /// Optional widget of your own in the thumbnail strip's slot — see
  /// [ViewfinderBar]. It reads the gallery's state with [Viewfinder.of].
  /// Mutually exclusive with [thumbnails].
  final ViewfinderBar? thumbnailBar;

  /// Optional page indicator — see [ViewfinderPageIndicator].
  final ViewfinderPageIndicator? indicator;

  /// Optional drag-to-dismiss configuration.
  final ViewfinderDismiss? dismiss;

  /// Initial scale applied to every page unless overridden by the item's
  /// own [ViewfinderItem.initialScale].
  final ViewfinderInitialScale defaultInitialScale;

  /// Smallest allowed scale (relative to the initial-scale baseline;
  /// must be `<= 1.0` so the initial state stays within bounds).
  final double minScale;

  /// Largest allowed scale (relative to the initial-scale baseline;
  /// must be `>= 1.0` so the initial state stays within bounds).
  final double maxScale;

  /// Ladder of scales cycled by double-tap, relative to the
  /// initial-scale baseline. `[]` disables double-tap; a two-element
  /// list behaves as a toggle; three or more cycle.
  final List<double> doubleTapScales;

  /// Color painted behind every page.
  final Color backgroundColor;

  /// Fired with the new index whenever the displayed page changes.
  final ValueChanged<int>? onPageChanged;

  /// Spacing in logical pixels between adjacent pages within the pager.
  final double pageSpacing;

  /// Number of pages to `precacheImage` on each side of the current page.
  /// Setting to 0 disables precaching.
  final int precacheAdjacent;

  /// Forwarded to [PageView.allowImplicitScrolling].
  final bool allowImplicitScrolling;

  /// Optional custom physics. When null, a standard `PageScrollPhysics`
  /// is used — and swapped out for [NeverScrollableScrollPhysics] while
  /// any page is zoomed.
  final ScrollPhysics? scrollPhysics;

  /// When true, hardware keyboards can drive the gallery:
  /// - Left / Right arrows: the page visually to the left / right
  ///   (follows [reverse] and, for horizontal pagers, the ambient
  ///   [Directionality]). Up / Down arrows do the same for a
  ///   vertical [pagerAxis].
  /// - PageUp / PageDown: previous / next page in logical order.
  /// - Escape: two-stage — the first press resets the current page's
  ///   zoom (if zoomed); the next fires the configured
  ///   `dismiss.onDismiss` (if any).
  ///
  /// Useful primarily on desktop and web.
  final bool enableKeyboardShortcuts;

  /// Whether the gallery should grab focus automatically so keyboard
  /// shortcuts work without the user tapping first.
  final bool autofocus;

  /// When true, a two-finger rotation gesture rotates the photo in
  /// place (`Matrix4.rotateZ`). Boundary clamping continues to apply
  /// against the rotated content's axis-aligned bounding box, so the
  /// photo cannot be panned fully off-screen even at odd rotations.
  /// Default `false` because most photo-viewer UX expects upright
  /// photos.
  final bool rotateEnabled;

  /// Drag coefficient for the post-release fling animation on each
  /// page. Same role and default as on [ViewfinderImage].
  final double interactionEndFrictionCoefficient;

  /// Optional [ViewfinderChromeController] that drives visibility of
  /// thumbnails, the page indicator, and [chromeOverlays]. When `null`,
  /// the gallery keeps chrome visible unconditionally.
  final ViewfinderChromeController? chromeController;

  /// Extra widgets (AppBar, caption, close button, …) whose visibility
  /// is tied to [chromeController]. They're painted over the pager in
  /// a [Stack], each respecting its own [Positioned]ing.
  final List<Widget> chromeOverlays;

  /// Cross-fade duration when [chromeController] toggles visibility.
  final Duration chromeFadeDuration;

  /// Axis on which the gallery's [PageView] scrolls. Passed to the
  /// underlying `PageView.scrollDirection` and also consulted by the
  /// image's boundary-yield logic so zoom→swipe hand-off works on the
  /// correct axis.
  ///
  /// `Axis.vertical` competes with [ViewfinderDismiss] (which also reads
  /// vertical drags) in the gesture arena. Combining them produces
  /// non-deterministic gesture pickup; use one or the other.
  final Axis pagerAxis;

  /// Pointer kinds that can drag the underlying [PageView] to switch
  /// pages. Defaults to [kViewfinderDefaultSwipeDragDevices], which
  /// includes every kind — so on Flutter web/desktop a mouse drag
  /// swipes between pages, matching native photo-viewer expectations.
  /// Flutter's default `ScrollBehavior` excludes mouse from drag
  /// devices, hence the override.
  ///
  /// Pass a narrower set to restrict — for example, drop
  /// [PointerDeviceKind.mouse] if the gallery is embedded in a layout
  /// where mouse-drag should select surrounding text instead.
  final Set<PointerDeviceKind> swipeDragDevices;

  /// Reverses the order pages are shown in. Forwarded to
  /// [PageView.reverse].
  ///
  /// Note that a horizontal [PageView] already follows the ambient
  /// [Directionality] — under [TextDirection.rtl] pages lay out
  /// right-to-left without this flag. [reverse] flips whatever that
  /// base direction is; the gallery's edge-handoff and arrow-key
  /// mappings track the combination.
  final bool reverse;

  /// When `true` (default), a zoomed image's pan against its boundary
  /// yields the gesture so the parent [PageView] takes over (zoom-to-
  /// next-page handoff). When `false`, the image consumes all pan
  /// gestures while zoomed; the user must reset zoom before swiping
  /// to the next page.
  final bool allowEdgeHandoff;

  /// When `true` (default), every page allows live elastic over-pan
  /// at its edges that snaps back on release. When `false`, every
  /// page hard-clamps with no elastic give. Forwarded to each
  /// page's [ViewfinderImage.rubberBandPan].
  final bool rubberBandPan;

  /// What bounds a zoomed pan on every image-backed page, and where a
  /// page swipe takes over: the photo as painted
  /// ([ViewfinderPanBoundary.image], default) or the viewport-sized
  /// canvas around it, letterbox included
  /// ([ViewfinderPanBoundary.viewport]). `.child` pages always pan within
  /// the viewport.
  final ViewfinderPanBoundary panBoundary;

  /// Fired when the current page's [ViewfinderScaleState] transitions
  /// (initial ⇄ zoomed) — the hook for app chrome that reacts to zoom,
  /// e.g. hiding an AppBar or disabling a share button. Also fires on
  /// a page change when the new page's state differs from the last
  /// reported one. Coalesced: not a per-frame scale stream.
  final ViewfinderScaleStateChanged? onScaleStateChanged;

  /// When `true` (default), page changes are announced to screen
  /// readers via [SemanticsService.sendAnnouncement] — the container
  /// label update alone is not reliably spoken by TalkBack / VoiceOver
  /// on swipe. Customize (or localize) the message with
  /// [pageAnnouncementBuilder].
  final bool announcePageChanges;

  /// Builds the screen-reader announcement for a page change. Receives
  /// the new index and [itemCount]; defaults to
  /// `'Photo ${index + 1} of $itemCount'`.
  final ViewfinderPageAnnouncementBuilder? pageAnnouncementBuilder;

  /// Restoration ID forwarded to the underlying [PageView], preserving
  /// the page position across state restoration (e.g. Android process
  /// death).
  final String? restorationId;

  /// When `true`, the gallery manages the system UI overlays for a
  /// full-screen viewing experience: with a [chromeController], the
  /// status/navigation bars follow chrome visibility
  /// ([SystemUiMode.edgeToEdge] while visible,
  /// [SystemUiMode.immersiveSticky] while hidden); without one, the
  /// gallery enters immersive mode on mount. On unmount
  /// [SystemUiMode.edgeToEdge] is restored. Default `false`.
  final bool immersiveSystemUi;

  /// When `true`, pages that scroll out of view keep their [State]
  /// alive (e.g. a `.child` page's video position or scroll offset).
  /// The pan/zoom transform is still reset when leaving a page —
  /// that's the photo-viewer convention. Default `false`: pages are
  /// disposed as [PageView] normally would.
  final bool keepAlivePages;

  /// What the mouse scroll wheel does over a page. Defaults to
  /// [ViewfinderMouseWheelBehavior.zoom].
  final ViewfinderMouseWheelBehavior mouseWheelBehavior;

  /// When non-null, every image-backed page's photo decodes for the
  /// gallery's size × this multiplier (in physical pixels), capping
  /// decode memory for large sources: at the largest size that fits in
  /// it, or, under a `cover` initial scale, the smallest that covers it.
  /// An initial scale's factor above 1 multiplies it further.
  /// `1.0` decodes at viewport size — cheapest, but zooming past 1×
  /// runs out of pixels; `2.0`–`3.0` keeps zoom headroom. The photo
  /// never decodes above its own size. Adjacent-page
  /// precaching uses the same target so cache keys match. `null`
  /// (default) decodes at the source's native resolution.
  final double? decodeSizeMultiplier;

  /// When `true`, overscrolling past the first or last page by
  /// ~100 logical pixels fires [ViewfinderDismiss.onDismiss] — the
  /// "swipe out of the gallery" gesture. Requires [dismiss].
  /// Default `false`.
  final bool dismissOnOverscroll;

  /// When `true`, the gallery wraps around: swiping past the last
  /// page lands on the first and vice versa. [ViewfinderController]
  /// indices, [onPageChanged], the indicator, and thumbnails all keep
  /// reporting logical indices (`0..itemCount-1`); `jumpTo` /
  /// `animateTo` travel the shortest direction around the loop.
  /// Ignored when [itemCount] < 2. Default `false`.
  final bool loop;

  /// Sampling quality for every image-backed page. Default
  /// [FilterQuality.medium].
  final FilterQuality filterQuality;

  @override
  State<Viewfinder> createState() => _ViewfinderState();

  /// The state of the [Viewfinder] around [context]: for the widgets the
  /// gallery builds — its pages and their frames, [chromeOverlays], the
  /// bar in [thumbnailBar], the page indicator. A widget that calls it
  /// rebuilds when the state changes, the current page included.
  ///
  /// For the pages, [itemBuilder] gets the gallery's own `context`,
  /// outside it: read the state in the widgets the item shows instead.
  ///
  /// Throws when [context] is not inside a [Viewfinder]; see [maybeOf].
  static ViewfinderGalleryData of(BuildContext context) {
    final data = maybeOf(context);
    if (data == null) {
      throw FlutterError.fromParts([
        ErrorSummary(
          'Viewfinder.of() called with a context that does not contain a '
          'Viewfinder.',
        ),
        ErrorHint(
          'Call it from a widget the gallery builds: a page, a '
          'pageFrameBuilder, a chromeOverlay, or the thumbnailBar. For the '
          "pages, itemBuilder gets the gallery's own context, outside it.",
        ),
        context.describeElement('The context used was'),
      ]);
    }
    return data;
  }

  /// The state of the [Viewfinder] around [context], or `null` outside
  /// one. See [of].
  static ViewfinderGalleryData? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GalleryScope>()?.data;

  /// The state of the gallery page around [context]: for the widgets a
  /// page builds — its [ViewfinderItem.pageFrameBuilder] and, for a
  /// [ViewfinderItem.child], its content. A widget that calls it rebuilds
  /// when the state changes.
  ///
  /// A frame that hides the photo resets the page's zoom with it, so its
  /// own state decides:
  ///
  /// ```dart
  /// Viewfinder.pageOf(context).imageController.reset();
  /// ```
  ///
  /// Throws when [context] is not inside a page; see [maybePageOf].
  static ViewfinderPageData pageOf(BuildContext context) {
    final data = maybePageOf(context);
    if (data == null) {
      throw FlutterError.fromParts([
        ErrorSummary(
          'Viewfinder.pageOf() called with a context that is not inside a '
          'Viewfinder page.',
        ),
        ErrorHint(
          'Call it from a pageFrameBuilder or from the content of a '
          'ViewfinderItem.child. The context itemBuilder receives is the '
          "gallery's own, outside every page.",
        ),
        context.describeElement('The context used was'),
      ]);
    }
    return data;
  }

  /// The state of the gallery page around [context], or `null` outside
  /// one. See [pageOf].
  static ViewfinderPageData? maybePageOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PageScope>()?.data;
}

/// The state of one page of a [Viewfinder], for the widgets it builds.
/// Read it with [Viewfinder.pageOf].
@immutable
final class ViewfinderPageData {
  const ViewfinderPageData._({
    required this.index,
    required this.isCurrent,
    required this.imageController,
  });

  /// The page's logical index (`0..itemCount-1`, under
  /// [Viewfinder.loop] too).
  final int index;

  /// Whether this is the current page. It turns over at the middle of a
  /// swipe, when [Viewfinder.onPageChanged] fires, not when the pager
  /// comes to rest.
  final bool isCurrent;

  /// The page's transform: its scale state, `reset`, `jumpToInitial`,
  /// `animateToScale`, and the rest of [ViewfinderImageController].
  ///
  /// The gallery replaces a page's controller when [Viewfinder.loop] or
  /// [Viewfinder.itemCount] changes, and under [Viewfinder.loop] as far
  /// pages leave the window it keeps. Read it from [Viewfinder.pageOf]
  /// when you use it rather than keeping one; a widget that listens to
  /// it re-subscribes in `didChangeDependencies`.
  final ViewfinderImageController imageController;

  Object get _props => (index, isCurrent, imageController);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ViewfinderPageData && other._props == _props;

  @override
  int get hashCode => _props.hashCode;
}

/// Provides [ViewfinderPageData] around one page — to a Hero shuttle
/// too, which builds the page's content outside it.
class _PageScope extends CapturedScope {
  const _PageScope({required this.data, required super.child});

  final ViewfinderPageData data;

  @override
  bool updateShouldNotify(_PageScope oldWidget) => oldWidget.data != data;

  @override
  Widget rewrap(Widget child) => _PageScope(data: data, child: child);
}

/// The state of a [Viewfinder], for the widgets it builds. Read it with
/// [Viewfinder.of].
///
/// A custom bar or overlay turns the page with [controller] — the same
/// calls an app makes, which precache the pages around the new one and
/// announce it to screen readers — and keeps the chrome on screen while
/// the user handles it with [chromeController].
@immutable
final class ViewfinderGalleryData {
  const ViewfinderGalleryData._({
    required this.controller,
    required this.chromeController,
    required this.itemCount,
    required this.currentIndex,
    required this.loop,
    required this.reverse,
    required this.pagerAxis,
    required this.barPosition,
  });

  /// The gallery's controller: [Viewfinder.controller], or the one the
  /// gallery made when none was given. Turns the page (`jumpTo`,
  /// `animateTo`), resets the zoom (`resetCurrentImage`), and notifies
  /// on page changes.
  final ViewfinderController controller;

  /// [Viewfinder.chromeController], or `null` when the gallery has none
  /// (its chrome then stays visible). A bar the user is dragging calls
  /// [ViewfinderChromeController.bumpAutoHide] so it does not fade out
  /// under the finger.
  final ViewfinderChromeController? chromeController;

  /// Number of pages.
  final int itemCount;

  /// Logical index of the current page.
  final int currentIndex;

  /// Whether the gallery wraps around: [Viewfinder.loop] with at least
  /// two pages.
  final bool loop;

  /// [Viewfinder.reverse], as given. A horizontal list already follows
  /// the ambient [Directionality], exactly as the pager does; pass this
  /// flag to the list's own `reverse` to match the pager's order.
  final bool reverse;

  /// [Viewfinder.pagerAxis].
  final Axis pagerAxis;

  /// The edge of the bar slot ([Viewfinder.thumbnailBar], or the strip
  /// of [Viewfinder.thumbnails]), or `null` when the gallery has none.
  final ViewfinderThumbnailPosition? barPosition;

  Object get _props => (
    controller,
    chromeController,
    itemCount,
    currentIndex,
    loop,
    reverse,
    pagerAxis,
    barPosition,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ViewfinderGalleryData && other._props == _props;

  @override
  int get hashCode => _props.hashCode;
}

/// Provides [ViewfinderGalleryData] below a gallery — to a Hero shuttle
/// too, which builds a page's content outside it.
class _GalleryScope extends CapturedScope {
  const _GalleryScope({required this.data, required super.child});

  final ViewfinderGalleryData data;

  @override
  bool updateShouldNotify(_GalleryScope oldWidget) => oldWidget.data != data;

  @override
  Widget rewrap(Widget child) => _GalleryScope(data: data, child: child);
}

/// Default value for [Viewfinder.swipeDragDevices]: every pointer kind.
const Set<PointerDeviceKind> kViewfinderDefaultSwipeDragDevices =
    <PointerDeviceKind>{
      PointerDeviceKind.touch,
      PointerDeviceKind.mouse,
      PointerDeviceKind.stylus,
      PointerDeviceKind.invertedStylus,
      PointerDeviceKind.trackpad,
      PointerDeviceKind.unknown,
    };

/// What scroll-style input — mouse wheel and trackpad two-finger
/// scroll — does over a [Viewfinder] page.
enum ViewfinderMouseWheelBehavior {
  /// Scrolling zooms the photo around the pointer (default).
  zoom,

  /// Scrolling along the pager axis navigates pages (toward the
  /// visually next page on down/right, tracking `reverse` / RTL —
  /// the same spatial convention as the arrow keys); scrolling across
  /// it zooms. One scroll gesture turns one page. Pinch, double-tap,
  /// and double-tap-drag still zoom.
  paging,
}

/// Callback signature for [Viewfinder.onScaleStateChanged]: the current
/// page's index and its new [ViewfinderScaleState].
typedef ViewfinderScaleStateChanged = void Function(
  int index,
  ViewfinderScaleState state,
);

/// Builds the message announced to screen readers when the page
/// changes. See [Viewfinder.pageAnnouncementBuilder].
typedef ViewfinderPageAnnouncementBuilder = String Function(
  int index,
  int itemCount,
);

/// Accumulated overscroll past the first/last page that triggers
/// [ViewfinderDismiss.onDismiss] when
/// [Viewfinder.dismissOnOverscroll] is enabled.
const double _kOverscrollDismissExtent = 100.0;

class _ViewfinderState extends State<Viewfinder> {
  late ViewfinderController _controller;
  late PageController _pageController;
  bool _ownsController = false;
  // Logical index (0..itemCount-1) — what controllers, callbacks, the
  // indicator, and thumbnails see.
  int _currentIndex = 0;
  // The PageView's own page. Equal to [_currentIndex] except in loop
  // mode, where the pager runs on an unbounded index that maps to
  // logical pages modulo itemCount.
  int _currentRawIndex = 0;
  // Raw indices of pages left behind by [_onPageChanged] whose zoom
  // reset waits until the pager settles — see [_resetSettledPages].
  final Set<int> _pendingPageReset = {};
  // Raw-index-keyed: each PageView slot owns a distinct controller, so
  // the single-state-attached invariant of `ViewfinderImageController`
  // is preserved even when two slots happen to render the same content
  // (possible in loop mode with small galleries). The "transform
  // follows the photo" guarantee on re-order is handled separately by
  // `ViewfinderImage`'s own content-swap reset.
  final Map<int, ViewfinderImageController> _imageControllers = {};
  ViewfinderScaleState _lastReportedScaleState = .initial;
  // Overscroll-to-dismiss bookkeeping (see _handlePagerNotification).
  double _overscrollAccum = 0;
  bool _overscrollDismissed = false;
  // Wheel-paging bookkeeping (see _onWheelPageDelta).
  double _wheelAccum = 0;
  bool _wheelLocked = false;
  bool _wheelSettling = false;
  double _wheelLockedSign = 0;
  double _wheelLastAbsDelta = 0;
  Duration? _wheelLastEventAt;
  // The chrome controller the system-UI sync is currently listening to.
  ViewfinderChromeController? _systemUiChrome;
  // The bar's scrub in progress (see _beginScrub): while there is one,
  // page changes skip adjacent precaching and the page announcement.
  _GalleryScrub? _scrub;

  /// Carries the pager along when a wrapper above it comes or goes
  /// (keyboard shortcuts, dismissal, the chrome's tap): a new pager would
  /// start on the initial page.
  final GlobalKey _pagerKey = GlobalKey();

  /// How many raw pages the looping pager starts in from 0 — large
  /// enough that swiping backward never reaches the hard 0 boundary
  /// in practice.
  static const int _kLoopBaseCycles = 10000;

  bool get _loopEnabled => widget.loop && widget.itemCount >= 2;

  int _logicalFor(int raw) =>
      widget.itemCount == 0 ? 0 : raw % widget.itemCount;

  ViewfinderChromeController? get _chrome => widget.chromeController;

  void _syncChromeWithZoom() {
    final chrome = _chrome;
    if (chrome == null) return;
    if (!chrome.autoHideWhileZoomed) return;
    final zoomed = _imageControllers[_currentRawIndex]?.scaleState == .zoomed;
    if (zoomed && chrome.visible) {
      chrome.hide();
    }
  }

  // ---------------- system UI (immersive mode) ---------------- //

  void _attachSystemUi() {
    if (!widget.immersiveSystemUi) return;
    final chrome = _chrome;
    if (chrome != null) {
      _systemUiChrome = chrome;
      chrome.addListener(_syncSystemUiWithChrome);
    }
    _syncSystemUiWithChrome();
  }

  void _detachSystemUi({required bool restore}) {
    _systemUiChrome?.removeListener(_syncSystemUiWithChrome);
    _systemUiChrome = null;
    if (restore) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  void _syncSystemUiWithChrome() {
    // Without a chrome controller the gallery is permanently immersive
    // while mounted; with one, system bars follow chrome visibility.
    final visible = _chrome?.visible ?? false;
    SystemChrome.setEnabledSystemUIMode(
      visible ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
    );
  }

  ViewfinderImageController _imageControllerFor(int index) {
    return _imageControllers.putIfAbsent(index, () {
      final c = ViewfinderImageController();
      c.addListener(() => _onImageControllerUpdate(index, c));
      return c;
    });
  }

  void _onImageControllerUpdate(int rawIndex, ViewfinderImageController c) {
    // A retired controller (see [_retire]) has no say any more.
    if (rawIndex != _currentRawIndex ||
        !identical(_imageControllers[rawIndex], c)) {
      return;
    }
    // The swipe lock, the dismiss gate, and PopScope.canPop are
    // derived in build from this controller; _bump coalesces to state
    // transitions, so this is not a per-frame rebuild.
    setState(() {});
    _emitScaleState(_currentIndex, c.scaleState);
    _syncChromeWithZoom();
  }

  void _emitScaleState(int logicalIndex, ViewfinderScaleState state) {
    if (state == _lastReportedScaleState) return;
    _lastReportedScaleState = state;
    widget.onScaleStateChanged?.call(logicalIndex, state);
  }

  /// Reset the current image's zoom if it's zoomed in. Returns true when
  /// a reset was performed — useful for intercepting custom back-button
  /// navigation.
  bool resetCurrentImage() {
    final c = _imageControllers[_currentRawIndex];
    if (c != null && c.scaleState == .zoomed) {
      c.reset();
      return true;
    }
    return false;
  }

  /// Instantly (no animation) snap every page's transform back to its
  /// initial state. Called on pop so Hero transitions don't fly from a
  /// zoomed source rect.
  void _jumpAllImagesToInitial() {
    for (final c in _imageControllers.values) {
      c.jumpToInitial();
    }
  }

  /// Snaps every page queued by [_onPageChanged] back to its initial
  /// transform, skipping the one now on screen. Run at scroll-end so the
  /// zoom unwinds off screen instead of flashing while the page slides
  /// away.
  void _resetSettledPages() {
    if (_pendingPageReset.isEmpty) return;
    for (final raw in _pendingPageReset) {
      if (raw != _currentRawIndex) _imageControllers[raw]?.jumpToInitial();
    }
    _pendingPageReset.clear();
  }

  int _clampIndex(int index) {
    final n = widget.itemCount;
    if (n == 0) return 0;
    // A looping gallery wraps out-of-range indices instead of clamping.
    if (_loopEnabled) return ((index % n) + n) % n;
    return index.clamp(0, n - 1);
  }

  /// The raw PageView page that shows [logical] when (re)basing the
  /// pager — loop mode starts deep inside the unbounded index space.
  int _rawBaseFor(int logical) =>
      _loopEnabled ? widget.itemCount * _kLoopBaseCycles + logical : logical;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? ViewfinderController();
    _ownsController = widget.controller == null;
    _currentIndex = _clampIndex(_controller.currentIndex);
    // PageView.onPageChanged does not fire for the initial page, so an
    // out-of-range initialIndex would otherwise keep reading back
    // unclamped through `controller.currentIndex`.
    _controller._adoptIndex(_currentIndex);
    _currentRawIndex = _rawBaseFor(_currentIndex);
    _pageController = PageController(initialPage: _currentRawIndex);
    _controller._attach(this);
    _attachSystemUi();
    // The pager may start on a page it restored itself (restorationId, a
    // PageStorageKey), and reports no page change for it.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _adoptRestoredPage(),
      debugLabel: 'Viewfinder.adoptRestoredPage',
    );
  }

  bool _restoredPageAdopted = false;

  void _adoptRestoredPage() {
    if (_restoredPageAdopted || !mounted || !_pageController.hasClients) return;
    final position = _pageController.position;
    // Not laid out yet: a route covers the gallery. The pager's first
    // metrics notification comes back here.
    if (!position.hasViewportDimension || !position.hasContentDimensions) {
      return;
    }
    _restoredPageAdopted = true;
    final restored = _pageController.page!.round();
    if (restored != _currentRawIndex) _onPageChanged(restored);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _windowSize = MediaQuery.sizeOf(context);
    _precacheAround(_currentIndex);
  }

  @override
  void didUpdateWidget(covariant Viewfinder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _swapController(oldWidget);
    }
    if (oldWidget.itemCount != widget.itemCount ||
        oldWidget.loop != widget.loop) {
      _reconcileItemSpace(oldWidget);
    }
    if (oldWidget.immersiveSystemUi != widget.immersiveSystemUi ||
        oldWidget.chromeController != widget.chromeController) {
      _detachSystemUi(
        restore: oldWidget.immersiveSystemUi && !widget.immersiveSystemUi,
      );
      _attachSystemUi();
    }
  }

  @override
  void activate() {
    super.activate();
    _controller._attach(this);
  }

  @override
  void deactivate() {
    // Leaving the tree: navigation from a descendant (a bar, a page
    // frame, a widget's dispose) must not reach ancestors (precacheImage,
    // View.of) now. The controller detaches, as in dispose, and the
    // bar's scrub ends; a GlobalKey move re-attaches in activate.
    _controller._detach(this);
    _scrub = null;
    super.deactivate();
  }

  void _swapController(Viewfinder oldWidget) {
    oldWidget.controller?._detach(this);
    if (_ownsController) _controller.dispose();
    _controller = widget.controller ?? ViewfinderController();
    _ownsController = widget.controller == null;
    _controller._attach(this);
    // A swap is not a navigation request: without this, the new
    // controller would keep reporting its construction-time index
    // until the next user-driven page change.
    _controller._adoptIndex(_currentIndex);
  }

  /// Reconciles state after [Viewfinder.itemCount] or [Viewfinder.loop]
  /// changed.
  void _reconcileItemSpace(Viewfinder oldWidget) {
    final wasLoop = oldWidget.loop && oldWidget.itemCount >= 2;
    if (!wasLoop && !_loopEnabled) {
      _reclampBoundedItemCount();
    } else {
      _rebaseLoopMapping();
    }
  }

  /// Plain (non-looping) itemCount change.
  void _reclampBoundedItemCount() {
    // Dispose per-slot controllers that fell off the right edge.
    _disposeImageControllersWhere((raw) => raw >= widget.itemCount);
    // The current page may have fallen off the right edge (itemCount
    // shrank) or the gallery may now be empty. Re-clamp so the
    // semantic label, scroll position, and PageView builder stay in
    // a consistent state.
    final clamped = _clampIndex(_currentIndex);
    if (clamped != _currentIndex) {
      _currentIndex = clamped;
      _currentRawIndex = clamped;
      // Before the jump: it fires `onPageChanged` synchronously, and
      // with every index already clamped that callback finds nothing
      // to report, so no application code runs from this build.
      _controller._adoptIndex(clamped);
      if (_pageController.hasClients) {
        _pageController.jumpToPage(clamped);
      }
    }
    // An in-flight target may now lie beyond the shrunk range; the
    // next relative turn must not base itself on it.
    _navTargetRaw = null;
    _relayoutPager();
  }

  /// Has the pager take in the new count at this frame's layout. Flutter
  /// lays its sliver out again only when a built page changed or the old
  /// end was in reach; otherwise the scroll position keeps the old
  /// extent, and a turn past it stops at, or reports, the old last page.
  void _relayoutPager() {
    if (!_pageController.hasClients) return;
    void visit(RenderObject object) {
      if (object is RenderSliverMultiBoxAdaptor) {
        object.markNeedsLayout();
      } else {
        object.visitChildren(visit);
      }
    }

    _pageController.position.context.notificationContext
        ?.findRenderObject()
        ?.visitChildren(visit);
  }

  /// The raw↔logical mapping changed (loop toggled, or the modulus
  /// under a looping pager). Rebase: drop every per-slot controller
  /// (raw keys from the old mapping are meaningless now) and start the
  /// pager over on a fresh raw base for the preserved logical page.
  void _rebaseLoopMapping() {
    _disposeImageControllersWhere((_) => true);
    // The old pager's scroll does not end for this gallery any more.
    _wheelSettling = false;
    // The rebase changes the raw index space; a target from the old
    // space would mis-base the next relative page turn.
    _navTargetRaw = null;
    _currentIndex = _clampIndex(_currentIndex);
    _controller._adoptIndex(_currentIndex);
    _currentRawIndex = _rawBaseFor(_currentIndex);
    // A new index space is a new scroll position: the pager, keyed by
    // its controller, rebuilds on a fresh one that starts on the new
    // base at its layout ([PageController.initialPage]) — against the
    // new (un)bounded extents, where a jump now would clamp against the
    // old ones. The old controller is disposed while the pager still
    // holds it; the pager lets go of it when it rebuilds.
    _pageController.dispose();
    _pageController = PageController(initialPage: _currentRawIndex);
    // Under a PageStorageKey on the gallery the pager would read back a
    // page of the old index space; its slot is the gallery's own.
    PageStorage.maybeOf(context)
        ?.writeState(context, _currentRawIndex.toDouble());
  }

  @override
  void dispose() {
    if (widget.immersiveSystemUi) {
      _detachSystemUi(restore: true);
    }
    for (final c in _imageControllers.values) {
      c.dispose();
    }
    _imageControllers.clear();
    _controller._detach(this);
    if (_ownsController) _controller.dispose();
    _pageController.dispose();
    super.dispose();
  }

  // Pages are not cached: the user-supplied closure is typically a
  // fresh allocation per rebuild, so caching the first result would
  // pin the gallery to stale content if the underlying list changes
  // (re-order, swap-in) while `itemCount` stays the same. Calling
  // through is cheap because the builder returns a config object.
  ViewfinderItem _itemAt(int index) => widget.itemBuilder(context, index);

  Size _windowSize = Size.zero;

  /// The box photos decode for, and the window it was measured in. Null
  /// until the first layout.
  ({Size box, Size window})? _decodeBox;

  /// Keeps [_decodeBox] to the pager's size. Every new box decodes the
  /// photos again, so it does not follow a size that only moves within
  /// the window (an on-screen keyboard, an animated panel): a smaller one
  /// leaves it alone, and one that outgrows it moves it to the window's
  /// size, once.
  void _onPagerLayout(Size size) {
    if (size.isEmpty) return;
    final last = _decodeBox;
    final Size box;
    if (last == null || last.window != _windowSize) {
      box = size;
    } else if (size.width > last.box.width || size.height > last.box.height) {
      box = Size(
        math.max(size.width, _windowSize.width),
        math.max(size.height, _windowSize.height),
      );
    } else {
      return;
    }
    _decodeBox = (box: box, window: _windowSize);
    if (box == last?.box || widget.decodeSizeMultiplier == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The pager builds its first pages in its own layout, with the box
      // known; later ones are built already.
      if (last != null) setState(() {});
      _precacheAround(_currentIndex);
    }, debugLabel: 'Viewfinder.decodeBox');
  }

  /// Wraps [provider] to decode at a size for the gallery's box ×
  /// [Viewfinder.decodeSizeMultiplier] when the knob is set. The same
  /// wrapping runs for display and precache so cache keys match.
  ///
  /// The multiplier counts from the page as first shown, so a scale
  /// factor above 1 adds to it.
  ///
  /// Under a cover [initialScale] the photo overflows the viewport, so
  /// it decodes to cover that target rather than to fit in it.
  ImageProvider _decodeWrapped(
    ImageProvider provider,
    ViewfinderInitialScale initialScale,
  ) {
    final multiplier = widget.decodeSizeMultiplier;
    if (multiplier == null) return provider;
    final size = _decodeBox?.box ?? _windowSize;
    if (size.isEmpty) return provider;
    final m = multiplier * math.max(1, initialScale.baseScale);
    // A resizing provider cannot wrap another one.
    final photo = contentProvider(provider);
    // Logical pixels, here and below: the image configuration's device
    // pixel ratio turns them into the decode size.
    if (initialScale.boxFit == .cover) {
      return CoverResizeImage.box(
        photo,
        width: size.width * m,
        height: size.height * m,
      );
    }
    // A dimension rounding to 0 would hit the engine's target-size
    // assert; clamp to 1.
    return ResizeImage(
      photo,
      width: math.max(1, (size.width * m).round()),
      height: math.max(1, (size.height * m).round()),
      policy: .fit,
      useLogicalSize: true,
    );
  }

  void _precacheAround(int index) {
    if (widget.precacheAdjacent == 0) return;
    // The first layout gives the size to decode for, and precaches then.
    if (widget.decodeSizeMultiplier != null && _decodeBox == null) return;
    for (var delta = 1; delta <= widget.precacheAdjacent; delta++) {
      for (final i in [index - delta, index + delta]) {
        var effective = i;
        if (_loopEnabled) {
          effective = _clampIndex(i);
        } else if (i < 0 || i >= widget.itemCount) {
          continue;
        }
        if (_itemAt(effective) case ViewfinderImageItem(
          :final image,
          :final errorBuilder,
          :final initialScale,
        )) {
          precacheImage(
            _decodeWrapped(image, initialScale ?? widget.defaultInitialScale),
            context,
            // The page shows its own error widget: as with an [Image] that
            // has an errorBuilder, nothing is reported.
            onError: errorBuilder == null ? null : (_, _) {},
          );
        }
      }
    }
  }

  void _announcePage(int logical) {
    if (!widget.announcePageChanges || widget.itemCount == 0) return;
    SemanticsService.sendAnnouncement(
      View.of(context),
      widget.pageAnnouncementBuilder?.call(logical, widget.itemCount) ??
          'Photo ${logical + 1} of ${widget.itemCount}',
      Directionality.of(context),
    );
  }

  /// Loop mode visits an unbounded raw-index space; controllers for
  /// slots far outside the live window would otherwise accumulate for
  /// the whole session. Pages beyond the PageView's cache extent are
  /// already unmounted (and detached), so pruning is safe.
  void _pruneLoopControllers() {
    if (!_loopEnabled) return;
    final keep = widget.precacheAdjacent + 3;
    _disposeImageControllersWhere(
      (raw) => (raw - _currentRawIndex).abs() > keep,
    );
  }

  void _disposeImageControllersWhere(bool Function(int raw) test) {
    _imageControllers.removeWhere((raw, c) {
      if (!test(raw)) return false;
      _retire(c);
      return true;
    });
  }

  /// Disposes [c] after the frame: a pager that moves in this build (see
  /// [_pagerKey]) first brings back the pages that still hold it.
  void _retire(ViewfinderImageController c) =>
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => c.dispose(),
        debugLabel: 'Viewfinder.retireImageController',
      );

  void _onPageChanged(int rawIndex) {
    final previousRaw = _currentRawIndex;
    final logical = _logicalFor(rawIndex);
    // A raw-only move (the loop-rebase jump) is not a page change to
    // the app.
    final logicalChanged = logical != _currentIndex;
    setState(() {
      _currentRawIndex = rawIndex;
      _currentIndex = logical;
    });
    // The page we just left keeps its own TransformationController
    // alive (PageView retains adjacent pages). If the user had zoomed
    // it, a later swipe back would reveal the stale zoom, so restore its
    // initial scale — matching the photo-viewer convention of presenting
    // every page at its initial scale. Defer the reset to scroll-end
    // (see [_resetSettledPages]): onPageChanged fires while the outgoing
    // page is still sliding off screen, so resetting it in place flashes
    // a visible scale jump mid-slide. By the time the pager settles the
    // page has slid off screen, so the zoom unwinds unseen.
    if (previousRaw != rawIndex) {
      _pendingPageReset.add(previousRaw);
    }
    _controller._setIndex(logical);
    if (logicalChanged) {
      widget.onPageChanged?.call(logical);
      // A scrub announces the page it stops on, once (see _settleScrub).
      if (_scrub == null) _announcePage(logical);
    }
    _emitScaleState(
      logical,
      _imageControllers[rawIndex]?.scaleState ?? .initial,
    );
    // A fast scrub, or an animated turn to a far page, crosses many
    // pages; precaching around each would decode images nobody stops on.
    // _settleScrub precaches instead, and the turn does on its target.
    final passing = _navTargetRaw != null && _navTargetRaw != rawIndex;
    _precacheSkipped = passing;
    if (_scrub == null && !passing) _precacheAround(logical);
    _pruneLoopControllers();
    _chrome?.bumpAutoHide();
  }

  /// Raw target of the in-flight programmatic page turn, or null at
  /// rest. `_currentIndex` only advances once an animation crosses the
  /// page midpoint, so a relative turn issued mid-flight (held arrow
  /// key, wheel momentum, rapid `animateTo`) must advance from the
  /// issued target, not the lagging current page. The generation
  /// guards the clear: raw targets recur (a direction reversal lands
  /// on the same page), so an interrupted flight comparing values
  /// could clear a newer flight's target mid-air.
  int? _navTargetRaw;
  int _navGen = 0;

  /// Whether a turn only passed the current page, with nothing precached
  /// around it.
  bool _precacheSkipped = false;

  /// Base for computing a relative page turn: the in-flight target if
  /// one exists, the settled current page otherwise.
  int get _navBaseIndex =>
      _navTargetRaw == null ? _currentIndex : _logicalFor(_navTargetRaw!);

  /// See [GalleryInternals.beginScrub]. A new scrub replaces the one in
  /// progress, which stops acting.
  GalleryScrub _beginScrub() => _scrub = _GalleryScrub(this);

  /// Shows [index] at once for the scrub in progress.
  void _scrubJump(int index) {
    _chrome?.bumpAutoHide();
    // Jump even to the current page while a page turn is in flight: the
    // scrub's page wins over the turn's target.
    if (_clampIndex(index) != _currentIndex || _navTargetRaw != null) {
      unawaited(_goTo(index, animate: false, scrub: true));
    }
  }

  /// The scrub that started on [startIndex] has ended: precache around
  /// the page it stopped on, and announce that page.
  void _settleScrub(int startIndex) {
    _precacheAround(_currentIndex);
    if (_currentIndex != startIndex) _announcePage(_currentIndex);
  }

  /// The bar slot's content: [Viewfinder.thumbnailBar], or the built-in
  /// strip for [Viewfinder.thumbnails].
  ViewfinderBar? get _resolvedBar {
    if (widget.thumbnailBar case final bar?) return bar;
    if (widget.thumbnails case final thumbs?) {
      return ViewfinderBar(
        position: thumbs.position,
        child: ViewfinderThumbnailStrip(config: thumbs),
      );
    }
    return null;
  }

  /// Turns to logical [index]. [scrub] marks the jumps a bar makes
  /// while the user scrubs; any other navigation ends the scrub, so a
  /// scroll update the bar sends before it rebuilds — the finger still
  /// moving, the strip still coasting — cannot turn the page back. The
  /// navigation precaches and announces its own page.
  Future<void> _goTo(int index, {bool animate = true, bool scrub = false}) {
    if (!scrub) _scrub = null;
    final int targetRaw;
    if (_loopEnabled) {
      // Wrap the target and travel the shortest way around the loop —
      // measured from the in-flight target when there is one.
      final n = widget.itemCount;
      final targetLogical = _clampIndex(index);
      var delta = targetLogical - _navBaseIndex;
      if (delta > n / 2) delta -= n;
      if (delta < -n / 2) delta += n;
      targetRaw = (_navTargetRaw ?? _currentRawIndex) + delta;
    } else {
      targetRaw = _clampIndex(index);
    }
    // The pager is built with the gallery, so it is attached here, as
    // [PageController.jumpToPage] asserts.
    if (!_pageController.position.hasViewportDimension) {
      // Before the pager's first layout the page applies at that
      // layout, without animation, as [PageController.jumpToPage] does
      // then — and the pager reports no page change for it, so record
      // the change here.
      _navTargetRaw = null;
      _pageController.jumpToPage(targetRaw);
      if (targetRaw != _currentRawIndex) _onPageChanged(targetRaw);
      return Future<void>.value();
    }
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) == true;
    if (animate && !reduceMotion) {
      _navTargetRaw = targetRaw;
      final gen = ++_navGen;
      // easeOutCubic front-loads the motion like a finger fling; 400 ms
      // matches the tail of a PageScrollPhysics swipe settle (a flat
      // 280 ms read as an abrupt jump next to real swipes).
      return _pageController
          .animateToPage(
            targetRaw,
            duration: const .new(milliseconds: 400),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
            // A newer turn may have re-targeted; only the latest
            // flight's completion clears the base.
            if (gen == _navGen) {
              _navTargetRaw = null;
              // The turn ended on a page it only passed: a finger caught
              // the pager, or a jump, a turn to that page or a changed
              // item count replaced the turn.
              if (_precacheSkipped && _scrub == null && mounted) {
                _precacheSkipped = false;
                _precacheAround(_currentIndex);
              }
            }
          });
    }
    _navTargetRaw = null;
    _pageController.jumpToPage(targetRaw);
    return Future<void>.value();
  }

  /// Accumulated scroll distance that turns one page. A discrete wheel
  /// notch (~100 px) crosses it immediately; a trackpad stream takes a
  /// short two-finger swipe.
  static const double _kWheelPageThreshold = 60.0;

  /// Pause in the scroll stream after which wheel paging re-arms.
  static const Duration _kWheelCooldown = Duration(milliseconds: 200);

  /// Minimum delta magnitude for the new-gesture jump detection, so
  /// late-tail jitter (single-digit deltas) cannot re-trigger.
  static const double _kWheelNewGestureFloor = 10.0;

  /// A swallowed delta this many times larger than the last one reads
  /// as a new swipe: momentum decays monotonically, so a genuine
  /// increase already implies a new gesture — the factor is the noise
  /// margin against irregular event batching.
  static const double _kWheelNewGestureJumpFactor = 2.0;

  /// Wheel-paging handler ([ViewfinderMouseWheelBehavior.paging]):
  /// wheel input is spatial like the arrow keys — positive deltas
  /// (scroll down / right) go to the visually next page, tracking
  /// reverse / RTL.
  ///
  /// One scroll gesture turns one page: deltas accumulate toward a
  /// threshold (so a discrete wheel notch turns immediately while a
  /// trackpad stream takes a short swipe), and once a page turns,
  /// further deltas — the trackpad's momentum tail — are swallowed.
  /// A new swipe started mid-momentum merges into the same stream
  /// with no pause, so a swallowed delta that flips direction or
  /// jumps against the tail's decay re-arms immediately; otherwise
  /// the lock lasts until the stream pauses for [_kWheelCooldown].
  ///
  /// Called through the pointer-signal resolver, once per event, from
  /// the per-page listeners and, while the transition animation makes
  /// those unreachable, from the outer listener.
  void _onWheelPageDelta(PointerScrollEvent event, double delta) {
    if (delta == 0) return;
    // The pause is measured on the events' own timestamps, as
    // VelocityTracker reads the stream: a stream that resumes after
    // the cooldown starts over.
    if (_wheelPausedBefore(event.timeStamp)) {
      _wheelLocked = false;
      _wheelAccum = 0;
    }
    _wheelLastEventAt = event.timeStamp;
    if (_wheelLocked) {
      final a = delta.abs();
      final newGesture =
          delta.sign != _wheelLockedSign ||
          (a > _kWheelNewGestureFloor &&
              a > _wheelLastAbsDelta * _kWheelNewGestureJumpFactor);
      if (!newGesture) {
        _wheelLastAbsDelta = a;
        return;
      }
      _wheelLocked = false;
      _wheelAccum = 0;
    }
    if (_wheelAccum != 0 && _wheelAccum.sign != delta.sign) {
      _wheelAccum = 0;
    }
    _wheelAccum += delta;
    if (_wheelAccum.abs() < _kWheelPageThreshold) return;
    _wheelAccum = 0;
    _wheelLocked = true;
    _wheelLockedSign = delta.sign;
    _wheelLastAbsDelta = delta.abs();
    final visualStep = _effectiveReverse ? -1 : 1;
    _goTo(_navBaseIndex + (delta > 0 ? visualStep : -visualStep));
    // While the transition animates, the Scrollable's children are not
    // hit-testable and the momentum tail would reach the PageView's
    // own wheel handler and raw-scroll the settling pager — flip to
    // NeverScrollableScrollPhysics for exactly that window, until the
    // pager's scroll ends (see [_handlePagerNotification]). A turn that
    // did not move the pager (a jump, or the last page) has no window.
    final settling = _pageController.position.isScrollingNotifier.value;
    if (settling != _wheelSettling) {
      setState(() => _wheelSettling = settling);
    }
  }

  /// Whether the wheel stream paused for [_kWheelCooldown] before an
  /// event at [timeStamp].
  bool _wheelPausedBefore(Duration timeStamp) => switch (_wheelLastEventAt) {
    final last? => timeStamp - last >= _kWheelCooldown,
    null => false,
  };

  /// Backs the observation-only [Listener] around the pager (paging
  /// mode): while the page transition makes the per-page listeners
  /// unreachable, this keeps [_onWheelPageDelta] fed.
  void _observeWheelSignal(PointerSignalEvent event) {
    // Native platforms report the end of momentum authoritatively when
    // the user touches the trackpad again; re-arm at once.
    if (event is PointerScrollInertiaCancelEvent) {
      _wheelLocked = false;
      _wheelAccum = 0;
      return;
    }
    if (event is! PointerScrollEvent) return;
    final locked = _wheelLocked && !_wheelPausedBefore(event.timeStamp);
    if (!locked && !_wheelSettling) return;
    final (:along, :cross) = splitScrollDelta(
      event.scrollDelta,
      widget.pagerAxis,
    );
    if (along.abs() <= cross.abs()) return;
    // Through the resolver, like the per-page listeners: it runs one
    // callback per event, the first registered — a reachable page's,
    // which is deeper and sees the event first.
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => _onWheelPageDelta(event, along),
    );
  }

  /// Distance the scroll position currently sits beyond its extents
  /// (the bouncing-physics flavor of overscroll). Zero while in range.
  static double _overscrollOf(ScrollMetrics m) {
    if (m.pixels < m.minScrollExtent) return m.minScrollExtent - m.pixels;
    if (m.pixels > m.maxScrollExtent) return m.pixels - m.maxScrollExtent;
    return 0;
  }

  /// The pager's own scroll notifications — `depth == 0` keeps out any
  /// scrollable inside a page (a `.child` page's list), whose content
  /// running out is not the gallery running out of pages.
  bool _handlePagerNotification(ScrollNotification n) {
    if (n.depth != 0) return false;
    switch (n) {
      // A user drag on the pager ends a scrub a bar never ended.
      case ScrollStartNotification(dragDetails: _?):
        _scrub = null;
      // Reset pages left behind by a completed transition once the
      // pager comes to rest, rather than in [_onPageChanged]: by
      // scroll-end the outgoing page has slid off screen, so the zoom
      // unwinds unseen instead of flashing mid-slide. A wheel turn's
      // settling window ends here too — after the last of several
      // chained turns, which end no scroll in between.
      case ScrollEndNotification(:final metrics):
        // The PageView reports a page only when it differs from the last
        // one it knows of, which after a restore is the initial page: a
        // jump back to that goes unreported. Not a page the item count
        // has just cut off, whose replacement is on its way.
        if (metrics case PageMetrics(:final page?)) {
          final shown = page.round();
          if (shown != _currentRawIndex &&
              (_loopEnabled || shown < widget.itemCount)) {
            _onPageChanged(shown);
          }
        }
        _resetSettledPages();
        if (_wheelSettling) setState(() => _wheelSettling = false);
      default:
        break;
    }
    if (widget.dismissOnOverscroll) _trackOverscroll(n);
    return false;
  }

  /// Overscroll-to-dismiss: accumulate how far the pager was pulled
  /// past its first/last page within one scroll activity and fire the
  /// dismiss callback once past [_kOverscrollDismissExtent]. Handles
  /// both clamping physics (OverscrollNotification) and bouncing
  /// physics (pixels beyond the extents).
  void _trackOverscroll(ScrollNotification n) {
    if (n.metrics.axis != widget.pagerAxis) return;
    switch (n) {
      case ScrollStartNotification() || ScrollEndNotification():
        _overscrollAccum = 0;
        _overscrollDismissed = false;
      case final OverscrollNotification o:
        // Signed: a pager of one page overscrolls both ways, and moving
        // back takes the pull back.
        _overscrollAccum += o.overscroll;
      case final ScrollUpdateNotification u:
        final over = _overscrollOf(u.metrics);
        if (over > _overscrollAccum.abs()) _overscrollAccum = over;
      default:
        break;
    }
    if (!_overscrollDismissed &&
        _overscrollAccum.abs() >= _kOverscrollDismissExtent) {
      _overscrollDismissed = true;
      unawaited(_dismiss());
    }
  }

  void _handleEscape() {
    // Two-stage Esc: first collapse any zoom so the Hero transition
    // from here back out stays coherent. Only then dismiss.
    if (resetCurrentImage()) return;
    unawaited(_dismiss());
  }

  /// Dismisses the gallery, once [ViewfinderDismiss.confirmDismiss], when
  /// given, agrees.
  Future<void> _dismiss() async {
    final dismiss = widget.dismiss;
    if (dismiss == null) return;
    if (dismiss.confirmDismiss != null) {
      if (!await _confirmDismiss() || !mounted) return;
    }
    dismiss.onDismiss();
  }

  bool _confirming = false;

  /// Asks [ViewfinderDismiss.confirmDismiss]. A second dismissal while
  /// the app still decides on the first is declined.
  Future<bool> _confirmDismiss() async {
    final confirm = widget.dismiss?.confirmDismiss;
    if (confirm == null) return true;
    if (_confirming) return false;
    _confirming = true;
    try {
      return await confirm() ?? false;
    } finally {
      _confirming = false;
    }
  }

  /// Whether the pager's visual order is flipped relative to logical
  /// indices. [Viewfinder.reverse] flips it explicitly; a horizontal
  /// [PageView] additionally lays out right-to-left under an RTL
  /// [Directionality], so the two XOR.
  ///
  /// Convention for direction consumers — there is exactly one place
  /// the RTL mirror may be applied, never two:
  /// - Layout widgets (the [PageView], the dots indicator's `Row`, the
  ///   thumbnail `ListView`) receive the raw [Viewfinder.reverse]: the
  ///   framework already mirrors them under RTL, so handing them this
  ///   XOR would mirror twice.
  /// - Non-layout logic with no framework mirroring (arrow keys, edge
  ///   handoff, wheel paging) uses this getter.
  bool get _effectiveReverse {
    final rtl =
        widget.pagerAxis == .horizontal &&
        Directionality.of(context) == TextDirection.rtl;
    return widget.reverse != rtl;
  }

  /// Index of the page a drag toward [direction] navigates to. May be
  /// out of range — callers bounds-check.
  int _dragTargetIndex(AxisDirection direction) {
    final positive = !axisDirectionIsReversed(direction);
    return _currentIndex + (positive != _effectiveReverse ? -1 : 1);
  }

  /// Pan gate for a page. Releases pager-axis drags the parent
  /// [PageView] should take over; claims zoomed pans that ancestor
  /// drag recognizers (pager, dismiss) would otherwise win at their
  /// smaller hit-slop. Pinches bypass the gate inside the recognizer.
  ViewfinderPanVerdict _panVerdictForPage(
    int rawIndex,
    ViewfinderImageController c,
    AxisDirection direction,
  ) {
    // The image owns pans while its content overflows the viewport —
    // zoomed past the baseline, an initial-scale factor above 1, or
    // rotated at the initial scale. `scaleState` alone is blind to
    // the latter two, which would leave overflowing content
    // unreachable: every pan would go to the pager (or dismiss).
    final engaged = !c.contentFits;
    // Pans a page keeps for itself: claim while engaged (ancestors
    // accept at hit-slop, before the scale recognizer's pan-slop);
    // compete otherwise so taps/swipes/dismiss resolve normally.
    final keep = engaged
        ? ViewfinderPanVerdict.claim
        : ViewfinderPanVerdict.compete;
    // Only gate the axis the PageView scrolls on; the other axis is
    // always the image's own.
    if (axisDirectionToAxis(direction) != widget.pagerAxis) return keep;
    // Adjacent pre-built pages keep their own pan.
    if (rawIndex != _currentRawIndex) return keep;
    // Content fits: the pager owns pager-axis drags — unconditional,
    // regardless of the handoff setting. (Touch would resolve the same
    // way via arena timing; the mouse pan-slop of 4 px would not.)
    if (!engaged) return .release;
    // Engaged: handoff disabled means the image consumes all pan even
    // at the edge — user must reset zoom before swiping.
    if (!widget.allowEdgeHandoff) return .claim;
    // Engaged: release to the PageView only when the content has no
    // more room in the drag's own direction AND a page exists in the
    // drag's navigation direction (a looping pager always has one).
    if (c.canSwipeToward(direction)) {
      if (_loopEnabled) return .release;
      final targetIndex = _dragTargetIndex(direction);
      return targetIndex < 0 || targetIndex >= widget.itemCount
          ? .claim
          : .release;
    }
    return .claim;
  }

  /// Keyboard bindings: arrows are spatial (they move to the page
  /// visually in that direction, tracking reverse / RTL); PageUp /
  /// PageDown stay logical; Escape is two-stage. Relative steps build
  /// on [_navBaseIndex] so a held key flips page after page instead of
  /// re-targeting the one in flight.
  Map<ShortcutActivator, VoidCallback> _keyboardBindings() {
    final visualStep = _effectiveReverse ? -1 : 1;
    return <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
          _goTo(_navBaseIndex - visualStep),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
          _goTo(_navBaseIndex + visualStep),
      if (widget.pagerAxis == .vertical) ...{
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _goTo(_navBaseIndex - visualStep),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _goTo(_navBaseIndex + visualStep),
      },
      const SingleActivator(LogicalKeyboardKey.pageUp): () =>
          _goTo(_navBaseIndex - 1),
      const SingleActivator(LogicalKeyboardKey.pageDown): () =>
          _goTo(_navBaseIndex + 1),
      // Bound only while it does something: a bound key is consumed, and
      // the route's own Escape (a dialog's) must get it otherwise.
      if (widget.dismiss != null ||
          _imageControllers[_currentRawIndex]?.scaleState == .zoomed)
        const SingleActivator(LogicalKeyboardKey.escape): _handleEscape,
    };
  }

  @override
  Widget build(BuildContext context) {
    // Derived per build from the current page's controller — the
    // single source of truth for the swipe lock, the dismiss gate,
    // and PopScope.canPop. The controller's listener rebuilds on each
    // (coalesced) state transition.
    final currentImage = _imageControllers[_currentRawIndex];
    final swipeLocked =
        currentImage != null && !currentImage.canSwipe(widget.pagerAxis);
    final currentZoomed = currentImage?.scaleState == .zoomed;

    var physics = widget.scrollPhysics ?? const PageScrollPhysics();
    // A pager of one page has nothing to scroll, and would not take the
    // pull that dismissOnOverscroll waits for. Not while the photo
    // overflows: a trackpad's pan passes the pan gate, and would close
    // the gallery instead of moving the photo.
    if (widget.dismissOnOverscroll &&
        widget.itemCount == 1 &&
        (currentImage?.contentFits ?? true)) {
      physics = physics.applyTo(const AlwaysScrollableScrollPhysics());
    }

    Widget pageView = PageView.builder(
      // A replaced controller is a new scroll position: rebuild the
      // pager rather than let it carry the old position's pixels over.
      key: ObjectKey(_pageController),
      controller: _pageController,
      scrollDirection: widget.pagerAxis,
      reverse: widget.reverse,
      // A looping pager runs on an unbounded raw index space; pages
      // map to logical indices modulo itemCount.
      itemCount: _loopEnabled ? null : widget.itemCount,
      onPageChanged: _onPageChanged,
      allowImplicitScrolling: widget.allowImplicitScrolling,
      restorationId: widget.restorationId,
      physics: swipeLocked || _wheelSettling
          ? const NeverScrollableScrollPhysics()
          : physics,
      itemBuilder: (context, rawIndex) {
        final logical = _logicalFor(rawIndex);
        final imageController = _imageControllerFor(rawIndex);
        Widget page = ViewfinderPage(
          item: _itemAt(logical),
          isCurrent: rawIndex == _currentRawIndex,
          controller: imageController,
          panGate: (direction) =>
              _panVerdictForPage(rawIndex, imageController, direction),
          defaultInitialScale: widget.defaultInitialScale,
          doubleTapScales: widget.doubleTapScales,
          defaultMinScale: widget.minScale,
          defaultMaxScale: widget.maxScale,
          rotateEnabled: widget.rotateEnabled,
          interactionEndFrictionCoefficient:
              widget.interactionEndFrictionCoefficient,
          rubberBandPan: widget.rubberBandPan,
          panBoundary: widget.panBoundary,
          pageSpacing: widget.pageSpacing,
          pagerAxis: widget.pagerAxis,
          filterQuality: widget.filterQuality,
          onWheelDelta: widget.mouseWheelBehavior == .paging
              ? _onWheelPageDelta
              : null,
          // Decode-size policy; the same wrapping runs in
          // _precacheAround so cache keys match.
          wrapProvider: widget.decodeSizeMultiplier == null
              ? null
              : _decodeWrapped,
        );
        page = _PageScope(
          data: ViewfinderPageData._(
            index: logical,
            isCurrent: rawIndex == _currentRawIndex,
            imageController: imageController,
          ),
          child: page,
        );
        if (widget.keepAlivePages) {
          page = KeepAlivePage(child: page);
        }
        // In loop mode two raw slots can show the same logical page
        // (small galleries), so the public per-logical-index key is
        // only safe on a bounded pager.
        return KeyedSubtree(
          key: _loopEnabled
              ? ValueKey<String>('viewfinder-raw-page-$rawIndex')
              : ViewfinderKeys.page(logical),
          child: page,
        );
      },
    );

    pageView = NotificationListener<ScrollNotification>(
      onNotification: _handlePagerNotification,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) {
          if (n.depth == 0) _adoptRestoredPage();
          return false;
        },
        child: pageView,
      ),
    );

    // Observation only (never registers with the signal resolver):
    // while the page transition animates, the Scrollable's children
    // are not hit-testable, so the per-page wheel listeners go silent
    // — this outer listener keeps the wheel handler fed through the
    // momentum tail. Restricted by its handler to the locked/settling
    // window so idle wheel handling stays with the per-page listeners;
    // the pointer-signal resolver gives an event reaching both to the
    // page's. Mounted
    // unconditionally — gating it on the mode would recreate the
    // PageView (and every page's zoom) on a runtime mouseWheelBehavior
    // flip.
    pageView = Listener(onPointerSignal: _observeWheelSignal, child: pageView);

    Widget pager = ColoredBox(
      key: _pagerKey,
      color: widget.backgroundColor,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context)
            .copyWith(dragDevices: widget.swipeDragDevices),
        child: pageView,
      ),
    );

    // Tap anywhere on the pager area toggles chrome visibility.
    if (_chrome case final chrome?) {
      pager = GestureDetector(
        behavior: .translucent,
        onTap: chrome.toggle,
        child: pager,
      );
    }

    // `slideType: onlyImage` wraps Dismissible around the pager so the
    // thumbnails / indicator / chromeOverlays stay put during the
    // drag-to-dismiss gesture.
    if (widget.dismiss case final dismiss?
        when dismiss.slideType == .onlyImage) {
      pager = ViewfinderDismissible(
        config: dismiss,
        confirm: _confirmDismiss,
        isConfirming: () => _confirming,
        enabled: !swipeLocked,
        child: pager,
      );
    }

    final bar = _resolvedBar;

    final overlayChildren = <Widget>[
      if (widget.indicator case final indicator?)
        ViewfinderPageIndicatorOverlay(
          config: indicator,
          itemCount: widget.itemCount,
          currentIndex: _currentIndex,
          reverse: widget.reverse,
        ),
      ...widget.chromeOverlays,
    ];

    // The overlays sit over the same full-bleed viewer as the bar;
    // GalleryLayout keeps them clear of the bar, whatever its
    // thickness, and of the safe-area inset the bar leaves uncovered.
    Widget? overlays;
    if (overlayChildren.isNotEmpty) {
      overlays = Stack(fit: .expand, children: overlayChildren);
      if (_chrome case final chrome?) {
        overlays = ChromeFade(
          chrome: chrome,
          fadeDuration: widget.chromeFadeDuration,
          child: overlays,
        );
      }
    }

    Widget? barSlot;
    if (bar != null) {
      barSlot = BarSlotScope(position: bar.position, child: bar.child);
      if (_chrome case final chrome?) {
        barSlot = ChromeFade(
          chrome: chrome,
          fadeDuration: widget.chromeFadeDuration,
          child: barSlot,
        );
      }
    }

    Widget body = GalleryLayout(
      position: bar?.position ?? .bottom,
      pager: pager,
      overlays: overlays,
      bar: barSlot,
      onPagerLayout: _onPagerLayout,
    );

    // Above the pager, the overlays and the bar: everything the gallery
    // builds reads its state from here.
    body = GalleryInternalsScope(
      // For the built-in strip only. Equal from build to build until the
      // app rebuilds the gallery, when the items may have changed.
      internals: GalleryInternals(
        gallery: widget,
        itemBuilder: widget.itemBuilder,
        beginScrub: _beginScrub,
      ),
      child: _GalleryScope(
        data: ViewfinderGalleryData._(
          controller: _controller,
          chromeController: _chrome,
          itemCount: widget.itemCount,
          currentIndex: _currentIndex,
          loop: _loopEnabled,
          reverse: widget.reverse,
          pagerAxis: widget.pagerAxis,
          barPosition: bar?.position,
        ),
        child: body,
      ),
    );

    // `slideType: wholePage` (default) wraps Dismissible around the
    // full body so thumbnails and overlays slide together.
    if (widget.dismiss case final dismiss?
        when dismiss.slideType == .wholePage) {
      body = ViewfinderDismissible(
        config: dismiss,
        confirm: _confirmDismiss,
        isConfirming: () => _confirming,
        enabled: !swipeLocked,
        child: body,
      );
    }

    if (widget.enableKeyboardShortcuts) {
      body = CallbackShortcuts(
        bindings: _keyboardBindings(),
        child: Focus(autofocus: widget.autofocus, child: body),
      );
    }

    // PopScope does two things:
    //
    // 1. When a page is zoomed in, block the pop entirely so the first
    //    Android back-press / iOS back-swipe acts like the first Esc:
    //    it resets the zoom instead of leaving the gallery. A second
    //    back-press (now with scale==1) lets the pop through.
    // 2. When the pop does go through, snap all pages to identity in
    //    the callback *before* the Hero flight reads the source rect,
    //    so hero transitions stay coherent.
    body = PopScope<Object?>(
      canPop: !currentZoomed,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _jumpAllImagesToInitial();
        } else {
          // Pop was blocked because we were zoomed. Consume the press
          // by resetting the current image's transform.
          resetCurrentImage();
        }
      },
      child: body,
    );

    final semanticLabel = widget.itemCount == 0
        ? 'Photo gallery, empty'
        : 'Photo gallery, ${_currentIndex + 1} of ${widget.itemCount}';
    return Semantics(container: true, label: semanticLabel, child: body);
  }
}

/// A scrub of a gallery, from [_ViewfinderState._beginScrub]. It acts
/// while it is the gallery's scrub in progress: another navigation, a
/// newer scrub, or the gallery leaving the tree ends that.
final class _GalleryScrub implements GalleryScrub {
  _GalleryScrub(this._gallery) : _startIndex = _gallery._currentIndex;

  final _ViewfinderState _gallery;
  final int _startIndex;

  @override
  bool get isActive => identical(_gallery._scrub, this);

  @override
  void jumpTo(int index) {
    if (isActive) _gallery._scrubJump(index);
  }

  @override
  void end() {
    if (!isActive) return;
    _gallery._scrub = null;
    _gallery._settleScrub(_startIndex);
  }
}

/// Controls a [Viewfinder] and publishes the current page index.
class ViewfinderController extends ChangeNotifier {
  /// Creates a controller starting at [initialIndex].
  ViewfinderController({int initialIndex = 0}) : _currentIndex = initialIndex;

  _ViewfinderState? _state;
  int _currentIndex;

  /// Index of the page currently shown by the attached [Viewfinder].
  int get currentIndex => _currentIndex;

  void _attach(_ViewfinderState s) => _state = s;
  void _detach(_ViewfinderState s) {
    if (identical(_state, s)) _state = null;
  }

  void _setIndex(int i) {
    if (_currentIndex == i) return;
    _currentIndex = i;
    notifyListeners();
  }

  /// Takes [i] without notifying. For writes made from the gallery's
  /// build phase (mount, controller swap, item-space reconcile), where
  /// a listener calling `setState` would throw — the value is what
  /// callers read, and no page change happened that they asked to hear
  /// about.
  void _adoptIndex(int i) => _currentIndex = i;

  /// Jump to [index] without animation. No-op if not attached — a
  /// gallery leaving the tree detaches it; issued before the pager's
  /// first layout, it applies right after it.
  void jumpTo(int index) {
    if (_state case final s?) unawaited(s._goTo(index, animate: false));
  }

  /// Animate to [index]. No-op if not attached — a gallery leaving the
  /// tree detaches it; issued before the pager's first layout, it
  /// applies right after it.
  void animateTo(int index) {
    if (_state case final s?) unawaited(s._goTo(index, animate: true));
  }

  /// Reset the current page's zoom if it is zoomed in.
  ///
  /// Returns `true` when a reset actually happened — useful for
  /// intercepting a back-button press so the first press collapses the
  /// zoom and only the second one actually navigates away.
  bool resetCurrentImage() => _state?.resetCurrentImage() ?? false;
}
