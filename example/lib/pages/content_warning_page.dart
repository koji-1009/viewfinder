import 'dart:ui' as ui;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:viewfinder/viewfinder.dart';
import 'package:viewfinder_example/shared.dart';

final RouteBase contentWarningRoute = GoRoute(
  path: 'content-warning',
  builder: (_, _) => const ContentWarningPage(),
  routes: [
    GoRoute(path: 'viewer', builder: (_, _) => const _ContentWarningViewer()),
  ],
);

/// Scenario 6 — page frames.
///
/// `ViewfinderItem.pageFrameBuilder` wraps a page's viewer in widgets
/// that slide with the page but do not zoom with the photo: a blurred
/// content-warning barrier over the photos marked sensitive, and a
/// caption over the rest. The strip blurs the same photos with a
/// `.custom` tile built from the default tile's parts.
class ContentWarningPage extends StatelessWidget {
  const ContentWarningPage({super.key});

  static const routePath = '/content-warning';
  static const viewerPath = '$routePath/viewer';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Content warning')),
      body: Column(
        children: [
          const DemoHint(
            icon: Icons.visibility_off_outlined,
            message:
                'Photos 3, 6 and 10 are marked sensitive: pageFrameBuilder '
                'covers them with a blurred barrier until "Show photo" is '
                'tapped, and their thumbnails stay blurred. The other '
                'pages carry a caption that slides with the page but does '
                'not zoom with the photo. Swiping and drag-to-dismiss work '
                'over the barrier.',
          ),
          Expanded(
            child: Center(
              child: FilledButton.icon(
                icon: const Icon(Icons.open_in_full),
                label: const Text('Open gallery'),
                onPressed: () => context.go(ContentWarningPage.viewerPath),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ContentWarningViewer extends StatefulWidget {
  const _ContentWarningViewer();

  @override
  State<_ContentWarningViewer> createState() => _ContentWarningViewerState();
}

class _ContentWarningViewerState extends State<_ContentWarningViewer> {
  static const _sensitive = {2, 5, 9};

  final Set<int> _revealed = {};

  bool _hidden(int index) =>
      _sensitive.contains(index) && !_revealed.contains(index);

  void _reveal(int index) => setState(() => _revealed.add(index));

  Widget _barrier(BuildContext context, Widget child) {
    final page = Viewfinder.pageOf(context);
    return Stack(
      fit: .expand,
      children: [
        // AbsorbPointer: no zooming into, or long-pressing, the hidden
        // photo. Swiping and drag-to-dismiss still work.
        AbsorbPointer(
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: ExcludeSemantics(child: child),
          ),
        ),
        Center(child: _RevealCard(onReveal: () => _reveal(page.index))),
      ],
    );
  }

  Widget _caption(BuildContext context, Widget child) {
    final page = Viewfinder.pageOf(context);
    final gallery = Viewfinder.of(context);
    return Stack(
      fit: .expand,
      children: [
        child,
        Align(
          alignment: .topLeft,
          child: SafeArea(
            child: Padding(
              padding: const .fromLTRB(64, 12, 12, 12),
              // IgnorePointer: the caption lets pinch and double-tap
              // through to the photo under it.
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: .circular(8),
                  ),
                  child: Padding(
                    padding: const .symmetric(horizontal: 10, vertical: 6),
                    child: Text(
                      'Photo ${page.index + 1} of ${gallery.itemCount}',
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final images = DemoPhotos.images;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Stack(
        children: [
          Viewfinder(
            itemCount: images.length,
            backgroundColor: scheme.surface,
            indicator: const ViewfinderPageIndicatorLabel(alignment: .topRight),
            thumbnails: ViewfinderThumbnails.custom(
              size: 64,
              itemBuilder: (context, index, selected) =>
                  ViewfinderThumbnailTile(
                    selected: selected,
                    child: _hidden(index)
                        ? ImageFiltered(
                            imageFilter: ui.ImageFilter.blur(
                              sigmaX: 6,
                              sigmaY: 6,
                            ),
                            child: ViewfinderThumbnailImage(
                              image: images[index],
                            ),
                          )
                        : ViewfinderThumbnailImage(image: images[index]),
                  ),
            ),
            dismiss: ViewfinderDismiss(
              onDismiss: () => context.pop(),
              backgroundColor: scheme.surface,
            ),
            itemBuilder: (context, index) => ViewfinderItem(
              image: images[index],
              semanticLabel: _hidden(index)
                  ? 'Sensitive photo, hidden'
                  : 'Photo ${index + 1}',
              pageFrameBuilder: _hidden(index) ? _barrier : _caption,
              errorBuilder: (_, _, _) => const DemoBrokenImage(),
              loadingBuilder: (_, child, progress) => progress == null
                  ? child
                  : const Center(child: CircularProgressIndicator()),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            child: SafeArea(
              child: IconButton(
                icon: Icon(Icons.close, color: scheme.onSurface),
                style: IconButton.styleFrom(
                  backgroundColor: scheme.surface.withValues(alpha: 0.72),
                ),
                onPressed: () => context.pop(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RevealCard extends StatelessWidget {
  const _RevealCard({required this.onReveal});

  final VoidCallback onReveal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const .all(16),
        child: Column(
          mainAxisSize: .min,
          children: [
            const Icon(Icons.visibility_off_outlined, size: 32),
            const SizedBox(height: 8),
            Text('Sensitive content', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            const Text('This photo may be upsetting.'),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: onReveal,
              child: const Text('Show photo'),
            ),
          ],
        ),
      ),
    );
  }
}
