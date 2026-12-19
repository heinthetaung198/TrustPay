import 'package:flutter/widgets.dart';

import 'l10n.dart';

/// Live language for the whole app (Gary 2026-12-19: changing
/// language inside the escrow chat kicked him OUT of the chat).
///
/// Before this, pushed routes captured a snapshot [L10n] at push
/// time, so the AppBar toggle popped the route to force a
/// rebuild in the new language. Now the root wraps the
/// Navigator (MaterialApp.builder) in this scope; any screen
/// that reads [LanguageScope.of] in build rebuilds IN PLACE
/// when the language changes — route, chat state, typed text
/// and scroll position all survive.
class LanguageScope extends InheritedWidget {
  final bool myanmar;
  const LanguageScope({
    required this.myanmar,
    required super.child,
    super.key,
  });

  L10n get l10n => L10n(myanmar);

  /// The live language, or null when no scope is above (tests
  /// that pump a screen standalone with a snapshot l10n).
  static LanguageScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LanguageScope>();

  /// Live [L10n] if a scope exists, else [fallback] (the
  /// snapshot the screen was constructed with).
  static L10n l10nOf(BuildContext context, L10n fallback) =>
      maybeOf(context)?.l10n ?? fallback;

  @override
  bool updateShouldNotify(LanguageScope oldWidget) =>
      myanmar != oldWidget.myanmar;
}
