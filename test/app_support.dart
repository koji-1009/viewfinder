import 'package:flutter/widgets.dart';

// Widgets-layer stand-ins for the Material app shell, so the tests stay
// off package:flutter/material.dart like the library itself.

/// Minimal app shell: a [WidgetsApp] whose navigator has a
/// [HeroController], so Hero flights run as they would under a full app.
class TestApp extends StatefulWidget {
  const TestApp({
    super.key,
    this.home,
    this.navigatorKey,
    this.restorationScopeId,
  });

  final Widget? home;
  final GlobalKey<NavigatorState>? navigatorKey;
  final String? restorationScopeId;

  @override
  State<TestApp> createState() => _TestAppState();
}

class _TestAppState extends State<TestApp> {
  final HeroController _heroController = HeroController();

  @override
  void dispose() {
    _heroController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HeroControllerScope(
      controller: _heroController,
      child: WidgetsApp(
        color: const Color(0xFF000000),
        home: widget.home,
        navigatorKey: widget.navigatorKey,
        restorationScopeId: widget.restorationScopeId,
        pageRouteBuilder: <T>(settings, builder) =>
            TestPageRoute<T>(settings: settings, builder: builder),
      ),
    );
  }
}

/// Opaque page route with a 300 ms transition and no transition visuals.
class TestPageRoute<T> extends PageRoute<T> {
  TestPageRoute({required this.builder, super.settings});

  final WidgetBuilder builder;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 300);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => builder(context);
}

/// Lays [body] out the way a Scaffold body without bars is: loose
/// constraints up to the full size, anchored at the top-left.
class TestScaffold extends StatelessWidget {
  const TestScaffold({super.key, required this.body});

  final Widget body;

  @override
  Widget build(BuildContext context) =>
      Align(alignment: Alignment.topLeft, child: body);
}
