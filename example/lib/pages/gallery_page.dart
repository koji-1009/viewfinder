import 'package:flutter/gestures.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:viewfinder/viewfinder.dart';
import 'package:viewfinder_example/shared.dart';

final RouteBase galleryRoute = GoRoute(
  path: 'gallery',
  builder: (_, _) => const GalleryPage(),
  routes: [
    GoRoute(
      path: 'photo/:index',
      builder: (context, state) {
        // A deep link can carry any index, including none.
        final index = int.tryParse(state.pathParameters['index'] ?? '') ?? 0;
        return _GalleryViewer(
          initialIndex: index.clamp(0, DemoPhotos.images.length - 1),
        );
      },
    ),
  ],
);

/// Owns the gallery's live settings above the router: the viewer is not
/// built inside the grid's subtree, so neither page can hold them.
class GallerySettingsHost extends StatefulWidget {
  const GallerySettingsHost({super.key, required this.child});

  final Widget child;

  @override
  State<GallerySettingsHost> createState() => _GallerySettingsHostState();
}

class _GallerySettingsHostState extends State<GallerySettingsHost> {
  final _settings = _Settings();

  @override
  void dispose() {
    _settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SettingsScope(settings: _settings, child: widget.child);
  }
}

/// Scenario 1 — the full gallery demo.
///
/// A responsive thumbnail grid opens into a full-screen [Viewfinder] with
/// a thumbnail strip, page indicator, drag-to-dismiss, a tap-to-toggle
/// chrome overlay, Hero flight, and a live settings sheet (tune icon)
/// that flips every knob without restarting.
class GalleryPage extends StatelessWidget {
  const GalleryPage({super.key});

  static const routePath = '/gallery';

  static String photoPath(int index) => '$routePath/photo/$index';

  @override
  Widget build(BuildContext context) => const _GalleryGrid();
}

class _GalleryGrid extends StatelessWidget {
  const _GalleryGrid();

  @override
  Widget build(BuildContext context) {
    final heroEnabled = _Settings.of(context).heroEnabled;
    final images = DemoPhotos.images;
    final width = MediaQuery.widthOf(context);
    final columns = (width / 180).floor().clamp(2, 6);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Gallery'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.tune),
            onPressed: () => _openSettings(context),
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(
            child: DemoHint(
              icon: Icons.touch_app_outlined,
              message:
                  'Tap a photo to open the full-screen gallery. Swipe between '
                  'pages, pinch / double-tap to zoom, drag down to dismiss, and '
                  'tap the photo to toggle chrome. The tune icon flips every '
                  'knob live.',
            ),
          ),
          SliverPadding(
            padding: const .all(8),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: images.length,
              itemBuilder: (ctx, i) {
                final thumb = ClipRRect(
                  borderRadius: .circular(8),
                  child: Image(image: images[i], fit: .cover),
                );
                return InkWell(
                  borderRadius: .circular(8),
                  onTap: () => context.go(GalleryPage.photoPath(i)),
                  child: heroEnabled
                      ? Hero(tag: 'gallery-photo-$i', child: thumb)
                      : thumb,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _openSettings(BuildContext context) {
    // The sheet builds inside this Navigator's overlay, which is below
    // the app-wide _SettingsScope, so it inherits the same instance.
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => const _SettingsSheet(),
    );
  }
}

class _GalleryViewer extends StatefulWidget {
  const _GalleryViewer({required this.initialIndex});

  final int initialIndex;

  @override
  State<_GalleryViewer> createState() => _GalleryViewerState();
}

class _GalleryViewerState extends State<_GalleryViewer> {
  late final ViewfinderController _controller;
  ViewfinderChromeController? _chrome;
  bool _chromeBound = false;

  @override
  void initState() {
    super.initState();
    _controller = ViewfinderController(initialIndex: widget.initialIndex);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Snapshot settings once at gallery-open time; only the initial
    // values matter for chrome lifecycle.
    if (_chromeBound) return;
    _chromeBound = true;
    final s = _Settings.of(context);
    if (s.chromeEnabled) {
      _chrome = ViewfinderChromeController(
        autoHideAfter: s.chromeAutoHideAfter,
        autoHideWhileZoomed: s.chromeAutoHideWhileZoomed,
      );
    }
  }

  @override
  void dispose() {
    _chrome?.dispose();
    _controller.dispose();
    super.dispose();
  }

  ViewfinderThumbnails? _buildThumbnails(_Settings s) {
    if (!s.thumbnailsEnabled) return null;
    if (s.thumbnailsCustomBuilder) {
      return .custom(
        position: s.thumbnailsPosition,
        size: 64,
        safeArea: s.thumbnailsSafeArea,
        selectOnScroll: s.thumbnailsSelectOnScroll,
        itemBuilder: (context, index, selected) => Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: .circular(8),
            side: BorderSide(
              color: selected ? Colors.amber : Colors.transparent,
              width: 3,
            ),
          ),
          clipBehavior: .hardEdge,
          child: Image(
            image: DemoPhotos.images[index],
            fit: .cover,
            width: 64,
            height: 64,
          ),
        ),
      );
    }
    return ViewfinderThumbnails(
      position: s.thumbnailsPosition,
      safeArea: s.thumbnailsSafeArea,
      size: 64,
      selectOnScroll: s.thumbnailsSelectOnScroll,
    );
  }

  /// The strip in a bar of the demo's own, under a caption that reads
  /// the gallery's state from context.
  ViewfinderBar? _buildBar(ViewfinderThumbnails? thumbnails) {
    if (thumbnails == null) return null;
    return ViewfinderBar(
      position: thumbnails.position,
      child: _CaptionBar(thumbnails: thumbnails),
    );
  }

  /// Asks before leaving, as `Dismissible.confirmDismiss` would.
  Future<bool?> _confirmLeave() => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Leave the gallery?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Stay'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Leave'),
        ),
      ],
    ),
  );

  ViewfinderPageIndicator? _buildIndicator(_Settings s) {
    if (!s.indicatorEnabled) return null;
    if (s.indicatorForceNumeric) return const ViewfinderPageIndicatorLabel();
    return const ViewfinderPageIndicatorAdaptive();
  }

  ViewfinderDismiss? _buildDismiss(_Settings s) {
    if (!s.dismissEnabled) return null;
    return ViewfinderDismiss(
      onDismiss: () => context.pop(),
      confirmDismiss: s.dismissConfirm ? _confirmLeave : null,
      slideType: s.dismissSlide,
      backgroundColor: Theme.of(context).colorScheme.surface,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _Settings.of(context);
    final images = DemoPhotos.images;
    final thumbnails = _buildThumbnails(s);
    return Scaffold(
      body: Viewfinder(
        itemCount: images.length,
        backgroundColor: Theme.of(context).colorScheme.surface,
        controller: _controller,
        // Keep the URL on the photo being viewed, but neglected: a swipe
        // must not leave a history entry, or Back would replay every
        // photo instead of leaving the gallery.
        onPageChanged: (index) => Router.neglect(
          context,
          () => context.go(GalleryPage.photoPath(index)),
        ),
        defaultInitialScale: s.initialScale,
        precacheAdjacent: s.precacheAdjacent,
        pagerAxis: s.pagerAxis,
        reverse: s.reverse,
        loop: s.loop,
        keepAlivePages: s.keepAlivePages,
        immersiveSystemUi: s.immersiveSystemUi,
        decodeSizeMultiplier: s.decodeSizeMultiplier,
        mouseWheelBehavior: s.mouseWheelBehavior,
        panBoundary: s.panBoundary,
        rotateEnabled: s.rotateEnabled,
        swipeDragDevices: s.dragDevices,
        doubleTapScales: const [1.0, 2.5, 5.0],
        indicator: _buildIndicator(s),
        thumbnails: s.thumbnailsCaptionBar ? null : thumbnails,
        thumbnailBar: s.thumbnailsCaptionBar ? _buildBar(thumbnails) : null,
        dismiss: _buildDismiss(s),
        dismissOnOverscroll: s.overscrollDismissActive,
        chromeController: _chrome,
        chromeOverlays: _chrome == null
            ? const []
            : [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _ChromeBar(controller: _controller),
                ),
              ],
        itemBuilder: (context, index) => ViewfinderItem(
          image: images[index],
          // thumbnailFit matches the grid tiles, so the pop flight
          // lands exactly on their cover crop.
          hero: s.heroEnabled
              ? ViewfinderHero('gallery-photo-$index', thumbnailFit: .cover)
              : null,
          semanticLabel: 'Photo ${index + 1}',
          errorBuilder: (_, _, _) => const DemoBrokenImage(),
          loadingBuilder: (_, child, progress) => progress == null
              ? child
              : const Center(child: CircularProgressIndicator()),
        ),
      ),
    );
  }
}

/// A translucent top bar shown as a chrome overlay, demonstrating that
/// [Viewfinder.chromeOverlays] fade in sync with the thumbnails and
/// indicator.
class _ChromeBar extends StatelessWidget {
  const _ChromeBar({required this.controller});

  final ViewfinderController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surface.withValues(alpha: 0.72),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: kToolbarHeight,
          child: Row(
            children: [
              IconButton(
                icon: Icon(Icons.arrow_back, color: scheme.onSurface),
                onPressed: () {
                  // Two-stage back: reset zoom first, then pop.
                  if (controller.resetCurrentImage()) return;
                  context.pop();
                },
              ),
              Expanded(
                child: Text(
                  'Tap photo to toggle this bar',
                  style: .new(color: scheme.onSurface),
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// The `thumbnailBar` demo: a counter that reads the gallery's state
/// from context and jumps back to the first photo, beside the built-in
/// strip.
class _CaptionBar extends StatelessWidget {
  const _CaptionBar({required this.thumbnails});

  final ViewfinderThumbnails thumbnails;

  @override
  Widget build(BuildContext context) {
    final gallery = Viewfinder.of(context);
    final scheme = Theme.of(context).colorScheme;
    final runsHorizontally =
        thumbnails.position == .top || thumbnails.position == .bottom;
    final caption = Row(
      mainAxisSize: .min,
      children: [
        Text(
          '${gallery.currentIndex + 1} / ${gallery.itemCount}',
          style: .new(color: scheme.onSurface),
        ),
        IconButton(
          tooltip: 'First photo',
          icon: Icon(Icons.first_page, color: scheme.onSurface),
          onPressed: () {
            gallery.chromeController?.bumpAutoHide();
            gallery.controller.animateTo(0);
          },
        ),
      ],
    );
    final strip = ViewfinderThumbnailStrip(config: thumbnails);
    return ColoredBox(
      color: scheme.surface.withValues(alpha: 0.72),
      child: runsHorizontally
          ? Column(
              mainAxisSize: .min,
              children: [
                if (thumbnails.position == .bottom) caption,
                strip,
                if (thumbnails.position == .top) caption,
              ],
            )
          : Column(
              children: [
                caption,
                Expanded(child: strip),
              ],
            ),
    );
  }
}

// -----------------------------------------------------------------------------
// Settings UI and model — drives the live tuning panel.
// -----------------------------------------------------------------------------

class _SettingsSheet extends StatelessWidget {
  const _SettingsSheet();

  @override
  Widget build(BuildContext context) {
    final settings = _Settings.of(context);
    return ListView(
      padding: const .symmetric(horizontal: 16),
      children: [
        const _SectionLabel('Pager'),
        ListTile(
          dense: true,
          title: const Text('pagerAxis'),
          trailing: SegmentedButton<Axis>(
            segments: const [
              ButtonSegment(value: .horizontal, label: Text('horiz')),
              ButtonSegment(value: .vertical, label: Text('vert')),
            ],
            selected: {settings.pagerAxis},
            onSelectionChanged: (value) => settings.update(() {
              settings.pagerAxis = value.first;
              // Vertical pager + dismiss assert together; drop dismiss
              // automatically so the live toggle never crashes.
              if (settings.pagerAxis == .vertical) {
                settings.dismissEnabled = false;
              }
            }),
          ),
        ),
        SwitchListTile(
          dense: true,
          title: const Text('reverse'),
          value: settings.reverse,
          onChanged: (v) => settings.update(() => settings.reverse = v),
        ),
        SwitchListTile(
          dense: true,
          title: const Text('loop'),
          subtitle: const Text(
            'Swiping past the last photo lands on the first.',
          ),
          value: settings.loop,
          onChanged: (v) => settings.update(() => settings.loop = v),
        ),
        SwitchListTile(
          dense: true,
          title: const Text('keepAlivePages'),
          value: settings.keepAlivePages,
          onChanged: (v) => settings.update(() => settings.keepAlivePages = v),
        ),
        SwitchListTile(
          dense: true,
          title: const Text('immersiveSystemUi'),
          subtitle: const Text(
            'Status and navigation bars follow the chrome (mobile only).',
          ),
          value: settings.immersiveSystemUi,
          onChanged: (v) =>
              settings.update(() => settings.immersiveSystemUi = v),
        ),
        ListTile(
          dense: true,
          title: const Text('decodeSizeMultiplier'),
          subtitle: SegmentedButton<double>(
            segments: const [
              ButtonSegment(value: 0, label: Text('native')),
              ButtonSegment(value: 1, label: Text('1×')),
              ButtonSegment(value: 2, label: Text('2×')),
            ],
            selected: {settings.decodeSizeMultiplier ?? 0},
            onSelectionChanged: (s) => settings.update(() {
              final v = s.first;
              settings.decodeSizeMultiplier = v == 0 ? null : v;
            }),
          ),
        ),
        ListTile(
          dense: true,
          title: const Text('mouseWheelBehavior'),
          trailing: SegmentedButton<ViewfinderMouseWheelBehavior>(
            segments: const [
              ButtonSegment(value: .zoom, label: Text('zoom')),
              ButtonSegment(value: .paging, label: Text('paging')),
            ],
            selected: {settings.mouseWheelBehavior},
            onSelectionChanged: (value) => settings.update(
              () => settings.mouseWheelBehavior = value.first,
            ),
          ),
        ),
        ListTile(
          dense: true,
          title: const Text('panBoundary'),
          trailing: SegmentedButton<ViewfinderPanBoundary>(
            segments: const [
              ButtonSegment(value: .image, label: Text('image')),
              ButtonSegment(value: .viewport, label: Text('viewport')),
            ],
            selected: {settings.panBoundary},
            onSelectionChanged: (value) =>
                settings.update(() => settings.panBoundary = value.first),
          ),
        ),
        ListTile(
          dense: true,
          title: const Text('precacheAdjacent'),
          subtitle: Slider(
            value: settings.precacheAdjacent.toDouble(),
            min: 0,
            max: 3,
            divisions: 3,
            label: '${settings.precacheAdjacent}',
            onChanged: (v) =>
                settings.update(() => settings.precacheAdjacent = v.round()),
          ),
        ),
        ListTile(
          dense: true,
          title: const Text('swipeDragDevices'),
          subtitle: DropdownButton<Set<PointerDeviceKind>>(
            isExpanded: true,
            value: settings.dragDevices,
            items: const [
              DropdownMenuItem(
                value: kViewfinderDefaultSwipeDragDevices,
                child: Text('all kinds (default)'),
              ),
              DropdownMenuItem(
                value: _touchLikeDevices,
                child: Text('touch / stylus only'),
              ),
              DropdownMenuItem(
                value: _allButMouseDevices,
                child: Text('all except mouse'),
              ),
            ],
            onChanged: (v) => v == null
                ? null
                : settings.update(() => settings.dragDevices = v),
          ),
        ),
        SwitchListTile(
          dense: true,
          title: const Text('rotateEnabled'),
          value: settings.rotateEnabled,
          onChanged: (v) => settings.update(() => settings.rotateEnabled = v),
        ),
        SwitchListTile(
          dense: true,
          title: const Text('heroEnabled'),
          subtitle: const Text(
            'Wraps grid thumbnails and the gallery image in Hero. Off '
            'to compare against the route transition alone.',
          ),
          value: settings.heroEnabled,
          onChanged: (v) => settings.update(() => settings.heroEnabled = v),
        ),
        ListTile(
          dense: true,
          title: const Text('defaultInitialScale'),
          subtitle: SegmentedButton<ViewfinderInitialScale>(
            segments: const [
              ButtonSegment(value: .contain(), label: Text('contain')),
              ButtonSegment(value: .cover(), label: Text('cover')),
              ButtonSegment(value: .contain(1.5), label: Text('contain(1.5)')),
            ],
            selected: {settings.initialScale},
            onSelectionChanged: (s) =>
                settings.update(() => settings.initialScale = s.first),
          ),
        ),
        const _SectionLabel('Thumbnails'),
        SwitchListTile(
          dense: true,
          title: const Text('enabled'),
          value: settings.thumbnailsEnabled,
          onChanged: (v) =>
              settings.update(() => settings.thumbnailsEnabled = v),
        ),
        if (settings.thumbnailsEnabled) ...[
          ListTile(
            dense: true,
            title: const Text('position'),
            subtitle: SegmentedButton<ViewfinderThumbnailPosition>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: .top,
                  icon: Icon(Icons.keyboard_arrow_up),
                  tooltip: 'top',
                ),
                ButtonSegment(
                  value: .bottom,
                  icon: Icon(Icons.keyboard_arrow_down),
                  tooltip: 'bottom',
                ),
                ButtonSegment(
                  value: .left,
                  icon: Icon(Icons.keyboard_arrow_left),
                  tooltip: 'left',
                ),
                ButtonSegment(
                  value: .right,
                  icon: Icon(Icons.keyboard_arrow_right),
                  tooltip: 'right',
                ),
              ],
              selected: {settings.thumbnailsPosition},
              onSelectionChanged: (s) =>
                  settings.update(() => settings.thumbnailsPosition = s.first),
            ),
          ),
          SwitchListTile(
            dense: true,
            title: const Text('safeArea'),
            value: settings.thumbnailsSafeArea,
            onChanged: (v) =>
                settings.update(() => settings.thumbnailsSafeArea = v),
          ),
          SwitchListTile(
            dense: true,
            title: const Text('custom builder (highlight selected)'),
            value: settings.thumbnailsCustomBuilder,
            onChanged: (v) =>
                settings.update(() => settings.thumbnailsCustomBuilder = v),
          ),
          SwitchListTile(
            dense: true,
            title: const Text('selectOnScroll'),
            subtitle: const Text(
              'Scrub: the tile at the strip’s centre is the current photo.',
            ),
            value: settings.thumbnailsSelectOnScroll,
            onChanged: (v) =>
                settings.update(() => settings.thumbnailsSelectOnScroll = v),
          ),
          SwitchListTile(
            dense: true,
            title: const Text('thumbnailBar (counter + strip)'),
            subtitle: const Text(
              'The strip in a bar of the app’s own, beside a counter that '
              'reads Viewfinder.of(context).',
            ),
            value: settings.thumbnailsCaptionBar,
            onChanged: (v) =>
                settings.update(() => settings.thumbnailsCaptionBar = v),
          ),
        ],
        const _SectionLabel('Page indicator'),
        SwitchListTile(
          dense: true,
          title: const Text('enabled'),
          value: settings.indicatorEnabled,
          onChanged: (v) =>
              settings.update(() => settings.indicatorEnabled = v),
        ),
        if (settings.indicatorEnabled)
          SwitchListTile(
            dense: true,
            title: const Text('force numeric (label)'),
            value: settings.indicatorForceNumeric,
            onChanged: (v) =>
                settings.update(() => settings.indicatorForceNumeric = v),
          ),
        const _SectionLabel('Drag-to-dismiss'),
        SwitchListTile(
          dense: true,
          title: const Text('enabled'),
          subtitle: settings.pagerAxis == .vertical
              ? const Text(
                  'Disabled while pagerAxis is vertical — both read '
                  'vertical drags.',
                )
              : null,
          value: settings.dismissEnabled,
          onChanged: settings.pagerAxis == .vertical
              ? null
              : (v) => settings.update(() => settings.dismissEnabled = v),
        ),
        if (settings.dismissEnabled) ...[
          ListTile(
            dense: true,
            title: const Text('slideType'),
            subtitle: SegmentedButton<ViewfinderDismissSlideType>(
              segments: const [
                ButtonSegment(value: .wholePage, label: Text('wholePage')),
                ButtonSegment(value: .onlyImage, label: Text('onlyImage')),
              ],
              selected: {settings.dismissSlide},
              onSelectionChanged: (s) =>
                  settings.update(() => settings.dismissSlide = s.first),
            ),
          ),
          SwitchListTile(
            dense: true,
            title: const Text('confirmDismiss (ask first)'),
            value: settings.dismissConfirm,
            onChanged: (v) =>
                settings.update(() => settings.dismissConfirm = v),
          ),
          SwitchListTile(
            dense: true,
            title: const Text('dismissOnOverscroll'),
            subtitle: settings.loop
                ? const Text('Off while loop is on — no first or last photo.')
                : const Text('Pull past the first or last photo to leave.'),
            value: settings.overscrollDismissActive,
            onChanged: settings.loop
                ? null
                : (v) =>
                      settings.update(() => settings.dismissOnOverscroll = v),
          ),
        ],
        const _SectionLabel('Chrome controller'),
        SwitchListTile(
          dense: true,
          title: const Text('enabled (tap to toggle)'),
          value: settings.chromeEnabled,
          onChanged: (v) => settings.update(() => settings.chromeEnabled = v),
        ),
        if (settings.chromeEnabled) ...[
          SwitchListTile(
            dense: true,
            title: const Text('autoHideWhileZoomed'),
            value: settings.chromeAutoHideWhileZoomed,
            onChanged: (v) =>
                settings.update(() => settings.chromeAutoHideWhileZoomed = v),
          ),
          ListTile(
            dense: true,
            title: const Text('autoHideAfter'),
            subtitle: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: -1, label: Text('off')),
                ButtonSegment(value: 1, label: Text('1s')),
                ButtonSegment(value: 3, label: Text('3s')),
              ],
              selected: {settings.chromeAutoHideAfter?.inSeconds ?? -1},
              onSelectionChanged: (s) => settings.update(() {
                final v = s.first;
                settings.chromeAutoHideAfter = v < 0 ? null : .new(seconds: v);
              }),
            ),
          ),
        ],
        SizedBox(height: MediaQuery.paddingOf(context).bottom),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const .fromLTRB(0, 16, 0, 4),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );
}

class _SettingsScope extends InheritedNotifier<_Settings> {
  const _SettingsScope({required _Settings settings, required super.child})
    : super(notifier: settings);
}

class _Settings extends ChangeNotifier {
  static _Settings of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SettingsScope>()!.notifier!;

  Axis pagerAxis = .horizontal;
  bool reverse = false;
  bool loop = false;
  bool keepAlivePages = false;
  bool immersiveSystemUi = false;
  double? decodeSizeMultiplier;
  ViewfinderMouseWheelBehavior mouseWheelBehavior = .zoom;
  ViewfinderPanBoundary panBoundary = .image;
  int precacheAdjacent = 2;
  Set<PointerDeviceKind> dragDevices = kViewfinderDefaultSwipeDragDevices;
  bool rotateEnabled = false;
  ViewfinderInitialScale initialScale = const .contain();
  bool heroEnabled = true;

  bool thumbnailsEnabled = true;
  ViewfinderThumbnailPosition thumbnailsPosition = .bottom;
  bool thumbnailsCustomBuilder = false;
  bool thumbnailsSafeArea = true;
  bool thumbnailsSelectOnScroll = false;
  bool thumbnailsCaptionBar = false;

  bool indicatorEnabled = true;
  bool indicatorForceNumeric = false;

  bool dismissEnabled = true;
  ViewfinderDismissSlideType dismissSlide = .wholePage;
  bool dismissConfirm = false;
  bool dismissOnOverscroll = false;

  /// Overscroll-to-dismiss needs drag-to-dismiss's callback and a first
  /// and last page to pull past.
  bool get overscrollDismissActive =>
      dismissOnOverscroll && dismissEnabled && !loop;

  bool chromeEnabled = true;
  bool chromeAutoHideWhileZoomed = true;
  Duration? chromeAutoHideAfter = const .new(seconds: 3);

  void update(VoidCallback f) {
    f();
    notifyListeners();
  }
}

/// Preset device sets for the swipeDragDevices dropdown. Const so the
/// dropdown's identity-based selection works.
const Set<PointerDeviceKind> _touchLikeDevices = {
  .touch,
  .stylus,
  .invertedStylus,
};

const Set<PointerDeviceKind> _allButMouseDevices = {
  .touch,
  .stylus,
  .invertedStylus,
  .trackpad,
  .unknown,
};
