# Web URL sync and testing

## Browser back / URL sync (web)

The gallery doesn't write to the browser history itself — which router owns the URL is an app decision. Syncing is two lines in each direction: report page changes to your router, and drive the controller from the route:

```dart
final controller = ViewfinderController(initialIndex: initialFromUrl);

Viewfinder(
  controller: controller,
  onPageChanged: (index) {
    // e.g. go_router: context.replace('/photos/$index');
    // or:  Router.neglect(context, () => context.go('/photos/$index'));
  },
  // …
)

// When the route changes (browser back / deep link):
controller.jumpTo(indexFromUrl);
```

Use your router's "replace, don't push" flavor per swipe so the back button leaves the gallery rather than replaying every photo.

## Testing your gallery

Stable keys are attached for widget tests — no fishing through internal types:

```dart
await tester.tap(find.byKey(ViewfinderKeys.thumbnail(3)));
expect(find.byKey(ViewfinderKeys.page(3)), findsOneWidget);
```

`ViewfinderKeys.page` applies to bounded galleries only — a `loop: true` pager runs on internal raw-index keys, so the per-page key finds nothing there (thumbnail keys are unaffected).

`ViewfinderImage`'s runtime type is a package-internal subclass, so `find.byType(ViewfinderImage)` does not match; when you need the widget itself use `find.byWidgetPredicate((w) => w is ViewfinderImage)`. To drive zoom programmatically in a test, pass a `ViewfinderImageController` and call `animateToScale` / `jumpToTransform`.
