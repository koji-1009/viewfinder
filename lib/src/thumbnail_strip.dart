/// @docImport 'package:viewfinder/src/thumbnail_bar.dart';
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/internal/colors.dart' as colors;
import 'package:viewfinder/src/internal/gallery_internals.dart';
import 'package:viewfinder/src/internal/position_axis.dart';
import 'package:viewfinder/src/item.dart';
import 'package:viewfinder/src/keys.dart';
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
  final _scrollController = ScrollController();

  /// True while the strip's own `jumpTo` / `animateTo` runs. The scroll
  /// session such a call starts is dispatched synchronously inside it.
  bool _programmaticScroll = false;

  /// True from a mouse wheel event over the strip until the end of its
  /// dispatch: the scroll it causes, and the snap after it, run
  /// synchronously inside that dispatch.
  bool _wheelInput = false;

  /// A user scroll session is in progress ([ViewfinderThumbnails
  /// .selectOnScroll] only).
  bool _userScrolling = false;

  /// The last index this session handed to `scrubTo`.
  int? _lastScrubbed;

  /// The page changed during this session for a reason other than the
  /// strip's own scrub (a key, the controller, a swipe on the pager).
  bool _changedElsewhere = false;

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
  void initState() {
    super.initState();
    // Bring the initially-selected tile into view on first render —
    // a gallery opened at a non-zero index would otherwise show the
    // strip scrolled to offset 0 with the highlight off-screen. Jump
    // (no animation): there is no previous position to animate from.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToCurrent(animate: false);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final old = _galleryData;
    final oldPosition = _position;
    _galleryData = Viewfinder.of(context);
    _galleryInternals = GalleryInternalsScope.maybeOf(context);
    _slotPosition = BarSlotScope.positionOf(context);
    if (old == null) return;
    _onInputsChanged(
      oldIndex: old.currentIndex,
      layoutChanged:
          oldPosition != _position || old.reverse != _gallery.reverse,
    );
  }

  @override
  void didUpdateWidget(covariant ViewfinderThumbnailStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only what moves the tiles re-centres the strip at once: a config
    // with a closure (an `itemBuilder`, a `semanticLabelBuilder`) built
    // inline is unequal on every build, and must neither undo where the
    // user scrolled a free strip nor turn page-change animations into
    // jumps.
    _onInputsChanged(
      oldIndex: _gallery.currentIndex,
      layoutChanged:
          _movesTiles(oldWidget.config, widget.config) ||
          (_slotPosition == null &&
              oldWidget.config.position != widget.config.position),
    );
  }

  /// Follows a change of page or layout, unless the user is scrolling.
  void _onInputsChanged({required int oldIndex, required bool layoutChanged}) {
    final index = _gallery.currentIndex;
    if (_userScrolling && !_config.selectOnScroll) {
      // Scrubbing turned off mid-session: the listener that would see
      // the session end is gone, so end it now.
      _userScrolling = false;
      _internals.endScrub();
    }
    if (_userScrolling) {
      // Don't fight the finger: the strip re-centres once the session
      // ends. Note a page change the scrub did not make, so the end of
      // the session does not undo it.
      if (index != oldIndex && index != _lastScrubbed) {
        _changedElsewhere = true;
      }
      return;
    }
    if (layoutChanged || oldIndex != index) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_userScrolling) {
          _scrollToCurrent(animate: !layoutChanged);
        }
      });
    }
  }

  static bool _movesTiles(ViewfinderThumbnails a, ViewfinderThumbnails b) =>
      a.size != b.size ||
      a.spacing != b.spacing ||
      a.padding != b.padding ||
      a.safeArea != b.safeArea ||
      a.selectOnScroll != b.selectOnScroll;

  @override
  void dispose() {
    if (_userScrolling) _internals.endScrub();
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

  void _scrollToCurrent({bool animate = true}) {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (!position.hasViewportDimension || !position.hasContentDimensions) {
      return;
    }
    final viewport = position.viewportDimension;
    final leading = _leadingInset(_axisDirection(context), viewport);
    // Tile i starts at `leading + i * extent` in scroll coordinates and
    // its visual square is the first `size` of its slot (the spacing
    // trails it in scroll order), so its centre is `size / 2` further.
    final tileCenter =
        leading + _gallery.currentIndex * _extent + _config.size / 2;
    final desired = (tileCenter - viewport / 2).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    _programmaticScroll = true;
    try {
      if (!animate || MediaQuery.maybeDisableAnimationsOf(context) == true) {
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
    } finally {
      _programmaticScroll = false;
    }
  }

  int _centredIndex(ScrollMetrics metrics) => (metrics.pixels / _extent)
      .round()
      .clamp(0, math.max(0, _gallery.itemCount - 1));

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    switch (notification) {
      case ScrollStartNotification(:final dragDetails):
        // Only the user's own input scrubs: a drag (its coast belongs to
        // the same session) or a mouse wheel. Not the strip's own
        // scrolls, nor another's — a screen reader bringing a tile into
        // view.
        _userScrolling =
            !_programmaticScroll && (dragDetails != null || _wheelInput);
        _lastScrubbed = null;
        _changedElsewhere = false;
      case ScrollUpdateNotification() when _userScrolling:
        if (!_changedElsewhere) _scrub(_centredIndex(notification.metrics));
      case ScrollEndNotification() when _userScrolling:
        _userScrolling = false;
        if (!_changedElsewhere) _scrub(_centredIndex(notification.metrics));
        _internals.endScrub();
        if (_changedElsewhere) {
          // Someone else turned the page mid-scrub; keep their page and
          // bring its tile back to the centre.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_userScrolling) _scrollToCurrent();
          });
        }
      default:
        break;
    }
    return false;
  }

  void _scrub(int index) {
    if (_internals.scrubTo(index)) {
      _lastScrubbed = index;
    } else {
      // Another navigation ended the scrub before this widget was
      // rebuilt with its page.
      _changedElsewhere = true;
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
    final internals = _internals;
    final dpr = MediaQuery.devicePixelRatioOf(context);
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
      itemBuilder: (context, i) => _ThumbnailTile(
        key: ViewfinderKeys.thumbnail(i),
        config: cfg,
        item: internals.itemAt(i),
        index: i,
        selected: i == gallery.currentIndex,
        dpr: dpr,
        spacing: tileSpacing,
        onTap: () => gallery.controller.animateTo(i),
      ),
    );

    final Widget strip;
    if (cfg.selectOnScroll) {
      strip = NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        // Sees a wheel event before the list scrolls for it: the list
        // registers with the pointer-signal resolver, which runs once
        // every listener on the path has seen the event.
        child: Listener(
          onPointerSignal: (event) {
            if (event is! PointerScrollEvent) return;
            _wheelInput = true;
            scheduleMicrotask(() => _wheelInput = false);
          },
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
        ),
      );
    } else {
      strip = list(cfg.padding);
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
    final landing = _landing(position, velocity, tolerance);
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

  /// Where the platform's own ballistic simulation would come to rest.
  double _landing(
    ScrollMetrics position,
    double velocity,
    Tolerance tolerance,
  ) {
    if (velocity.abs() < tolerance.velocity) return position.pixels;
    final simulation = parent?.createBallisticSimulation(position, velocity);
    if (simulation == null) return position.pixels;
    const step = 1 / 60;
    var t = 0.0;
    while (!simulation.isDone(t) && t < 10) {
      t += step;
    }
    return simulation.x(t);
  }
}

class _ThumbnailTile extends StatelessWidget {
  const _ThumbnailTile({
    super.key,
    required this.config,
    required this.item,
    required this.index,
    required this.selected,
    required this.dpr,
    required this.spacing,
    required this.onTap,
  });

  final ViewfinderThumbnails config;
  final ViewfinderItem item;
  final int index;
  final bool selected;
  final double dpr;
  final EdgeInsets spacing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final inner = switch (config.itemBuilder) {
      final builder? => builder(context, index, selected),
      _ => _DefaultThumbnailTile(
        config: config,
        item: item,
        selected: selected,
        dpr: dpr,
      ),
    };
    return Padding(
      padding: spacing,
      child: Semantics(
        button: true,
        selected: selected,
        label:
            config.semanticLabelBuilder?.call(index, selected) ??
            'Thumbnail ${index + 1}',
        child: GestureDetector(behavior: .opaque, onTap: onTap, child: inner),
      ),
    );
  }
}

class _DefaultThumbnailTile extends StatelessWidget {
  const _DefaultThumbnailTile({
    required this.config,
    required this.item,
    required this.selected,
    required this.dpr,
  });

  final ViewfinderThumbnails config;
  final ViewfinderItem item;
  final bool selected;
  final double dpr;

  @override
  Widget build(BuildContext context) {
    // Thumbnails are visually constrained to `config.size` logical px on
    // both axes, so we decode at that size × DPR regardless of the
    // source resolution. The main viewer's decode size is left alone.
    final thumbPx = (config.size * dpr).ceil();
    final img = switch (item) {
      ViewfinderImageItem(:final image) => Image(
        image: ResizeImage(image, width: thumbPx, height: thumbPx),
        fit: .cover,
        gaplessPlayback: true,
        errorBuilder:
            config.errorBuilder ??
            (_, _, _) => const ColoredBox(color: colors.white12),
      ),
      ViewfinderChildItem(:final child) => child,
    };
    // The single sizer for the tile — both branches and the border /
    // clip below inherit its tight constraints.
    return SizedBox(
      width: config.size,
      height: config.size,
      child: AnimatedOpacity(
        duration: const .new(milliseconds: 150),
        opacity: selected ? 1.0 : config.unselectedOpacity,
        child: DecoratedBox(
          // Foreground, so the selection border stays visible over a
          // cover-fit image.
          position: .foreground,
          decoration: BoxDecoration(
            border: selected ? config.selectedBorder : null,
          ),
          // A small source decodes below the tile size (ResizeImage
          // never upscales), so the cover fit can paint past the tile.
          child: ClipRect(child: img),
        ),
      ),
    );
  }
}
