import 'package:flutter/widgets.dart';

/// An inherited widget the gallery provides to the widgets it builds,
/// which a Hero shuttle — built in the Overlay, outside the gallery —
/// gets too (see [wrapInCapturedScopes]).
abstract class CapturedScope extends InheritedWidget {
  const CapturedScope({super.key, required super.child});

  /// A copy of this scope around [child].
  Widget rewrap(Widget child);
}

/// [child] inside a copy of every [CapturedScope] above [context], in
/// the same order, so a widget built away from [context] reads the
/// same scopes.
Widget wrapInCapturedScopes(BuildContext context, Widget child) {
  if (!context.mounted) return child;
  final scopes = <CapturedScope>[];
  context.visitAncestorElements((element) {
    if (element.widget case final CapturedScope scope) scopes.add(scope);
    return true;
  });
  // Nearest first: each outer scope wraps the inner ones.
  var result = child;
  for (final scope in scopes) {
    result = scope.rewrap(result);
  }
  return result;
}
