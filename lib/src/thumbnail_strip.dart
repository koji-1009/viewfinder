/// @docImport 'package:viewfinder/src/thumbnail_bar.dart';
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/internal/gallery_internals.dart';
import 'package:viewfinder/src/internal/position_axis.dart';
import 'package:viewfinder/src/item.dart';
import 'package:viewfinder/src/keys.dart';
import 'package:viewfinder/src/thumbnail_tile.dart';
import 'package:viewfinder/src/thumbnails.dart';
import 'package:viewfinder/src/viewfinder.dart';

/// The built-in thumbnail strip, as a widget.
///
/// `Viewfinder.thumbnails` places one for you. Build it yourself inside
/// a [ViewfinderBar] to combine it with other widgets in the bar slot:
///
/// ```dart
/// Viewfinder(
///   thumbnailBar: const ViewfinderBar(
///     child: Column(
///       mainAxisSize: MainAxisSize.min,
///       children: [PageCounter(), ViewfinderThumbnailStrip()],
///     ),
///   ),
///   // ...
/// )
/// ```
///
/// It shows and drives the [Viewfinder] it is built in, so it must sit
/// inside one: in the bar slot, or in `chromeOverlays`. Inside the bar
/// slot it lays out along the slot's edge, [ViewfinderBar.position];
/// elsewhere along [ViewfinderThumbnails.position].
class ViewfinderThumbnailStrip extends StatefulWidget {
  /// Creates a thumbnail strip for the gallery it is built in.
  const ViewfinderThumbnailStrip({
    super.key,
    this.config = const ViewfinderThumbnails(),
  });

  /// Tile size, spacing, padding, look, and scrubbing behaviour.
  final ViewfinderThumbnails config;

  @override
  State<ViewfinderThumbnailStrip> createState() =>
      _ViewfinderThumbnailStripState();
}

class _ViewfinderThumbnailStripState extends State<ViewfinderThumbnailStrip> {
  late final _scrollController = _StripScrollController(this);

  /// The scrub the user is driving ([ViewfinderThumbnails.selectOnScroll]
  /// only): from the user's drag or wheel until the strip's scroll
  /// position stops moving for the user. The gallery ends it early when
  /// the page is turned some other way.
  GalleryScrub? _scrub;

  /// The gallery the strip is built in, as of its latest dependency
  /// change.
  ViewfinderGalleryData? _galleryData;
  GalleryInternals? _galleryInternals;

  /// The edge of the bar slot the strip is in, or null outside one.
  ViewfinderThumbnailPosition? _slotPosition;

  ViewfinderGalleryData get _gallery => _galleryData!;
  GalleryInternals get _internals => _galleryInternals!;

  ViewfinderThumbnails get _config => widget.config;

  ViewfinderThumbnailPosition get _position =>
      _slotPosition ?? _config.position;

  bool get _isHorizontal => _position.runsHorizontally;

  double get _extent => _config.size + _config.spacing;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final old = _galleryData;
    final oldPosition = _position;
    _galleryData = Viewfinder.of(context);
    _galleryInternals = GalleryInternalsScope.maybeOf(context);
    _slotPosition = BarSlotScope.positionOf(context);
    if (old?.controller != _gallery.controller) {
      // Follow the page as the gallery's controller reports it, as a
      // TabBar follows its TabController.
      old?.controller.removeListener(_followPage);
      _gallery.controller.addListener(_followPage);
    }
    if (old != null &&
        (oldPosition != _position ||
            old.reverse != _gallery.reverse ||
            old.itemCount != _gallery.itemCount)) {
      _recentre();
    }
  }

  @override
  void didUpdateWidget(covariant ViewfinderThumbnailStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_config.selectOnScroll) {
      // Scrubbing turned off mid-scrub: the listener that would see the
      // scrub end is gone, so end it now.
      _scrub?.end();
      _scrub = null;
    }
    // Only what moves the tiles re-centres the strip: a config with a
    // closure (an `itemBuilder`, a `semanticLabelBuilder`) built inline
    // is unequal on every build, and must not undo where the user
    // scrolled a free strip.
    if (_movesTiles(oldWidget.config, widget.config) ||
        (_slotPosition == null &&
            oldWidget.config.position != widget.config.position)) {
      _recentre();
    }
  }

  /// Centres the current tile at the strip's next layout, which the
  /// change that calls this brings, unless the user is scrubbing.
  void _recentre() {
    if (_scrub != null || !_scrollController.hasClients) return;
    (_scrollController.position as _StripScrollPosition).markNeedsCentring();
  }

  /// The gallery's page changed: bring its tile to the centre, unless
  /// the user is scrubbing — the scrub made the change, or, ended by
  /// it, re-centres when the user lets go.
  void _followPage() {
    if (_scrub == null) _scrollToCurrent();
  }

  static bool _movesTiles(ViewfinderThumbnails a, ViewfinderThumbnails b) =>
      a.size != b.size ||
      a.spacing != b.spacing ||
      a.padding != b.padding ||
      a.safeArea != b.safeArea ||
      a.selectOnScroll != b.selectOnScroll;

  @override
  void dispose() {
    _scrub?.end();
    _gallery.controller.removeListener(_followPage);
    _scrollController.dispose();
    super.dispose();
  }

  AxisDirection _axisDirection(BuildContext context) =>
      getAxisDirectionFromAxisReverseAndDirectionality(
        context,
        _isHorizontal ? Axis.horizontal : Axis.vertical,
        _gallery.reverse,
      );

  /// Main-axis padding before the first tile when scrubbing: enough to
  /// centre tile 0 in a [viewport]-long strip.
  double _padBefore(double viewport) =>
      math.max(0, (viewport - _config.size) / 2);

  /// Main-axis padding after the last tile when scrubbing. The last
  /// slot already ends in `spacing`, so this is that much shorter than
  /// [_padBefore] — enough to centre the last tile.
  double _padAfter(double viewport) =>
      math.max(0, _padBefore(viewport) - _config.spacing);

  /// The strip's padding at the scroll origin: the side the first tile
  /// sits on, which the scroll direction decides (RTL and `reverse`
  /// both move it).
  double _leadingInset(AxisDirection direction, double viewport) {
    if (_config.selectOnScroll) return _padBefore(viewport);
    final p = _config.padding;
    return switch (direction) {
      AxisDirection.right => p.left,
      AxisDirection.left => p.right,
      AxisDirection.down => p.top,
      AxisDirection.up => p.bottom,
    };
  }

  /// The scroll offset that centres the current page's tile, for a
  /// [viewport]-long strip scrolling between [min] and [max].
  double _centredOffset(double viewport, double min, double max) {
    final leading = _leadingInset(_axisDirection(context), viewport);
    // Tile i starts at `leading + i * extent` in scroll coordinates and
    // its visual square is the first `size` of its slot (the spacing
    // trails it in scroll order), so its centre is `size / 2` further.
    final tileCenter =
        leading + _gallery.controller.currentIndex * _extent + _config.size / 2;
    return (tileCenter - viewport / 2).clamp(min, max);
  }

  /// Animates the current page's tile to the centre.
  void _scrollToCurrent() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (!position.hasViewportDimension || !position.hasContentDimensions) {
      return;
    }
    final desired = _centredOffset(
      position.viewportDimension,
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _scrollController.jumpTo(desired);
    } else {
      unawaited(
        _scrollController.animateTo(
          desired,
          duration: const .new(milliseconds: 200),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  int _centredIndex(ScrollMetrics metrics) => (metrics.pixels / _extent)
      .round()
      .clamp(0, math.max(0, _gallery.itemCount - 1));

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    final userDirection = _scrollController.position.userScrollDirection;
    final scrub = _scrub;
    switch (notification) {
      case ScrollStartNotification(:final dragDetails) when scrub == null:
        // Only the user's own input scrubs: a drag, or a mouse wheel,
        // which turns the position's user scroll direction before its
        // scroll starts. The strip's own jumpTo / animateTo, and
        // another's (a screen reader bringing a tile into view), leave
        // that direction idle.
        if (dragDetails == null && userDirection == ScrollDirection.idle) {
          break;
        }
        _scrub = _internals.beginScrub();
      case ScrollUpdateNotification() when scrub != null:
        scrub.jumpTo(_centredIndex(notification.metrics));
      case UserScrollNotification(direction: ScrollDirection.idle)
          when scrub != null:
        // The position stopped moving for the user: after a drag's
        // coast, after a wheel notch's snap.
        _endScrub(scrub, notification.metrics);
      case ScrollEndNotification()
          when scrub != null && userDirection == ScrollDirection.idle:
        // A drag that never moved the strip never left idle.
        _endScrub(scrub, notification.metrics);
      default:
        break;
    }
    return false;
  }

  /// Keeps the chrome up while the user browses the free strip, as a
  /// scrub does through the gallery.
  bool _onFreeScroll(ScrollUpdateNotification notification) {
    if (notification.depth == 0 &&
        _scrollController.position.userScrollDirection !=
            ScrollDirection.idle) {
      _gallery.chromeController?.bumpAutoHide();
    }
    return false;
  }

  void _endScrub(GalleryScrub scrub, ScrollMetrics metrics) {
    _scrub = null;
    if (scrub.isActive) {
      scrub
        ..jumpTo(_centredIndex(metrics))
        ..end();
    } else if (!(_scrollController.position as _StripScrollPosition).isHeld) {
      // Someone else turned the page mid-scrub; keep their page and
      // bring its tile back to the centre. While a finger holds the
      // strip, its release does (see [_StripScrollPosition.goBallistic]):
      // a glide from here would replace the hold that is being set up.
      _scrollToCurrent();
    }
  }

  /// The spacing after each tile, on the trailing side in scroll order,
  /// so the visual square is the first `size` of its slot in every
  /// direction.
  EdgeInsets _tileSpacing(AxisDirection direction) {
    final s = _config.spacing;
    return switch (direction) {
      AxisDirection.right => EdgeInsets.only(right: s),
      AxisDirection.left => EdgeInsets.only(left: s),
      AxisDirection.down => EdgeInsets.only(bottom: s),
      AxisDirection.up => EdgeInsets.only(top: s),
    };
  }

  /// Strip padding with the scrubbing ends on the main axis: the
  /// cross-axis padding from the config, [before] at the scroll origin
  /// and [after] at the far end.
  EdgeInsets _scrubPadding(
    AxisDirection direction,
    double before,
    double after,
  ) {
    final p = _config.padding;
    return switch (direction) {
      AxisDirection.right => EdgeInsets.fromLTRB(
        before,
        p.top,
        after,
        p.bottom,
      ),
      AxisDirection.left => EdgeInsets.fromLTRB(after, p.top, before, p.bottom),
      AxisDirection.down => EdgeInsets.fromLTRB(p.left, before, p.right, after),
      AxisDirection.up => EdgeInsets.fromLTRB(p.left, after, p.right, before),
    };
  }

  @override
  Widget build(BuildContext context) {
    final cfg = _config;
    final gallery = _gallery;
    final itemBuilder = _internals.itemBuilder;
    final direction = _axisDirection(context);
    final tileSpacing = _tileSpacing(direction);

    Widget list(EdgeInsets padding) => ListView.builder(
      controller: _scrollController,
      scrollDirection: _isHorizontal ? .horizontal : .vertical,
      reverse: gallery.reverse,
      padding: padding,
      physics: cfg.selectOnScroll
          ? _SnapToExtentPhysics(extent: _extent)
          : null,
      itemCount: gallery.itemCount,
      itemExtent: _extent,
      itemBuilder: (context, i) {
        final selected = i == gallery.currentIndex;
        return _ThumbnailTile(
          key: ViewfinderKeys.thumbnail(i),
          config: cfg,
          index: i,
          selected: selected,
          spacing: tileSpacing,
          onTap: () => gallery.controller.animateTo(i),
          // The item is built only for the default tile: a custom
          // builder draws the tile itself.
          child:
              cfg.itemBuilder?.call(context, i, selected) ??
              _DefaultThumbnailTile(
                config: cfg,
                item: itemBuilder(context, i),
                selected: selected,
              ),
        );
      },
    );

    final Widget strip;
    if (cfg.selectOnScroll) {
      strip = NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final viewport = _isHorizontal
                ? constraints.maxWidth
                : constraints.maxHeight;
            return list(
              _scrubPadding(
                direction,
                _padBefore(viewport),
                _padAfter(viewport),
              ),
            );
          },
        ),
      );
    } else {
      strip = NotificationListener<ScrollUpdateNotification>(
        onNotification: _onFreeScroll,
        child: list(cfg.padding),
      );
    }

    final crossExtent = cfg.crossExtentAt(_position);
    Widget content = SizedBox(
      height: _isHorizontal ? crossExtent : null,
      width: _isHorizontal ? null : crossExtent,
      child: strip,
    );

    if (cfg.safeArea) {
      final pos = _position;
      content = SafeArea(
        // Only the outer edge (the one facing away from the main viewer)
        // plus the perpendicular edges get the inset — so the bar hugs
        // the main content on the inner edge but keeps clear of notches
        // and the home indicator.
        top: pos == .top || !_isHorizontal,
        bottom: pos == .bottom || !_isHorizontal,
        left: pos == .left || _isHorizontal,
        right: pos == .right || _isHorizontal,
        child: content,
      );
    }

    return ColoredBox(color: cfg.backgroundColor, child: content);
  }
}

/// Snaps the strip so a tile sits at its centre: a fling or a release
/// settles on the nearest multiple of [extent] to where the platform's
/// own physics would have landed.
class _SnapToExtentPhysics extends ScrollPhysics {
  const _SnapToExtentPhysics({required this.extent, super.parent});

  final double extent;

  @override
  _SnapToExtentPhysics applyTo(ScrollPhysics? ancestor) =>
      _SnapToExtentPhysics(extent: extent, parent: buildParent(ancestor));

  @override
  bool shouldUpdate(ScrollPhysics oldPhysics) =>
      (oldPhysics is _SnapToExtentPhysics && oldPhysics.extent != extent) ||
      super.shouldUpdate(oldPhysics);

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      // At or past an end, moving outward: keep the platform's clamp or
      // bounce back.
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    final landing = _landing(position, velocity);
    final target = ((landing / extent).round() * extent).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < tolerance.distance &&
        velocity.abs() < tolerance.velocity) {
      return null;
    }
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }

  /// Where the platform's own ballistic simulation would come to rest,
  /// read as `FixedExtentScrollPhysics` reads it.
  double _landing(ScrollMetrics position, double velocity) =>
      super.createBallisticSimulation(position, velocity)?.x(double.infinity) ??
      position.pixels;
}

/// The strip's scroll controller: its positions centre the current tile
/// as they are laid out, as a `TabBar`'s scroll positions do.
class _StripScrollController extends ScrollController {
  _StripScrollController(this._strip);

  final _ViewfinderThumbnailStripState _strip;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _StripScrollPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
    strip: _strip,
  );
}

/// Starts with the current tile centred, and centres it again at the
/// layout after [markNeedsCentring], by correcting its pixels once the
/// viewport and the scroll limits are known.
class _StripScrollPosition extends ScrollPositionWithSingleContext {
  _StripScrollPosition({
    required super.physics,
    required super.context,
    required ScrollPosition? oldPosition,
    required this.strip,
  }) : // The list's viewport lays its slivers out from the pixels before
       // it applies the content dimensions; start at the scroll origin.
       // The offset is not kept: every strip starts centred, and it would
       // land in the PageStorage slot of the gallery's pager.
       super(
         initialPixels: 0,
         keepScrollOffset: false,
         oldPosition: oldPosition,
       ) {
    // The Scrollable makes a new position when its dependencies change;
    // it carries on from the old one.
    if (oldPosition case final _StripScrollPosition old) {
      _needsCentring = old._needsCentring;
    }
  }

  final _ViewfinderThumbnailStripState strip;

  // The position is centred at least once.
  bool _needsCentring = true;

  void markNeedsCentring() => _needsCentring = true;

  /// Whether a finger rests on the strip without dragging it.
  bool get isHeld => activity is HoldScrollActivity;

  @override
  void goBallistic(double velocity) {
    // A held strip is let go, and no scrub is to pick the page.
    if (isHeld &&
        strip._config.selectOnScroll &&
        !(strip._scrub?.isActive ?? false)) {
      strip._scrollToCurrent();
    } else {
      super.goBallistic(velocity);
    }
  }

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    var result = true;
    if (_needsCentring) {
      // Until the viewport has a length, keep centring at each layout: a
      // strip first laid out with none would otherwise keep that
      // offset.
      if (viewportDimension != 0) _needsCentring = false;
      final centred = strip._centredOffset(
        viewportDimension,
        minScrollExtent,
        maxScrollExtent,
      );
      if (centred != pixels) {
        correctPixels(centred);
        result = false;
      }
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent) &&
        result;
  }
}

class _ThumbnailTile extends StatelessWidget {
  const _ThumbnailTile({
    super.key,
    required this.config,
    required this.index,
    required this.selected,
    required this.spacing,
    required this.onTap,
    required this.child,
  });

  final ViewfinderThumbnails config;
  final int index;
  final bool selected;
  final EdgeInsets spacing;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: spacing,
    child: Semantics(
      button: true,
      selected: selected,
      label:
          config.semanticLabelBuilder?.call(index, selected) ??
          'Thumbnail ${index + 1}',
      child: GestureDetector(behavior: .opaque, onTap: onTap, child: child),
    ),
  );
}

/// The default tile: the public tile parts, so a `.custom` builder can
/// rebuild the same look around other content.
class _DefaultThumbnailTile extends StatelessWidget {
  const _DefaultThumbnailTile({
    required this.config,
    required this.item,
    required this.selected,
  });

  final ViewfinderThumbnails config;
  final ViewfinderItem item;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    // The image decodes for the tile's own size × DPR, not the source
    // resolution. The main viewer's decode size is left alone.
    final content = switch (item) {
      // A failed thumbImage shows the error widget: falling back to the
      // image would load the full photo the thumbImage is there to spare.
      ViewfinderImageItem(:final image, :final thumbImage) =>
        ViewfinderThumbnailImage(
          image: thumbImage ?? image,
          errorBuilder: config.errorBuilder,
        ),
      // A tile shows the child; it is not a second place to use it. A
      // button in it would take the tap that selects the tile, and a Hero
      // in it would have the page's tag.
      ViewfinderChildItem(:final child) => HeroMode(
        enabled: false,
        child: ExcludeFocus(
          child: ExcludeSemantics(child: IgnorePointer(child: child)),
        ),
      ),
    };
    // The single sizer for the tile — both branches and the border /
    // clip inherit its tight constraints.
    return SizedBox(
      width: config.size,
      height: config.size,
      child: ViewfinderThumbnailTile(
        selected: selected,
        selectedBorder: config.selectedBorder,
        unselectedOpacity: config.unselectedOpacity,
        child: content,
      ),
    );
  }
}
