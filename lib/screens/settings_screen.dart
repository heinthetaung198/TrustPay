import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../logo_asset.dart';
import '../language_scope.dart';
import '../services/auth_service.dart';
import '../services/fcm_service.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';

/// Settings: language, notifications, About, sign out.
///
/// The language choice is the app-wide one — main.dart owns it
/// and saves it (same storage as the header toggle); this screen
/// just offers the same switch. Language is live via
/// LanguageScope, so switching rebuilds this screen in place
/// — no pop (Gary 2026-12-19).
class SettingsScreen extends StatelessWidget {
  final L10n l10n;

  /// Current language (true = Myanmar).
  final bool myanmar;

  /// Called with the new language; main.dart saves it and
  /// rebuilds the app.
  final ValueChanged<bool> onLanguageChanged;

  const SettingsScreen({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final scope = LanguageScope.maybeOf(context);
    final l10n = scope?.l10n ?? this.l10n;
    final myanmar = scope?.myanmar ?? this.myanmar;
    final auth = context.watch<AuthService?>();
    final fcm = context.watch<FcmService?>();
    final signedIn = auth != null && auth.isSignedIn;
    // Notification status is honest about what the app knows:
    // permissionGranted is true only once the browser granted
    // permission and a token was fetched. No service (tests) or
    // no permission yet both read as Off.
    final notiTitle = fcm == null
        ? l10n('notifications')
        : fcm.permissionGranted
            ? '${l10n('notifications')}: ${l10n('notificationsOn')}'
            : '${l10n('notifications')}: ${l10n('notificationsOff')}';
    return Scaffold(
      // The shared top bar stays visible (TrustPay + language +
      // bell, blue back arrow) — the old title-only AppBar made
      // the bar disappear when this screen opened. The screen's
      // own title is the header below.
      appBar: TpAppBar(
        l10n: l10n,
        myanmar: myanmar,
        onLanguageChanged: onLanguageChanged,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            children: [
              TpScreenHeader(
                  icon: Icons.settings, title: l10n('settings')),
              SectionTitle(l10n('language')),
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                elevation: 0,
                color: TpColors.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: TpColors.border),
                ),
                child: Column(
                  children: [
                    _languageTile(context, false, l10n('languageEnglish')),
                    const Divider(height: 1, color: TpColors.border),
                    _languageTile(context, true, l10n('languageMyanmar')),
                  ],
                ),
              ),
              SectionTitle(l10n('notifications')),
              InfoCard(
                title: notiTitle,
                body: l10n('notificationsNote'),
                icon: Icons.notifications_outlined,
              ),
              SectionTitle(l10n('about')),
              InfoCard(
                title: 'TrustPay',
                body: l10n('aboutBody'),
                leading: const TpLogo(size: 32),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text(
                  l10n('appVersion'),
                  style: const TextStyle(
                      fontSize: 12.5,
                      color: TpColors.muted,
                      height: kMyLineHeight),
                ),
              ),
              if (signedIn) ...[
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: OutlinedButton(
                      key: const ValueKey('settingsSignOutButton'),
                      onPressed: () async {
                        // signedIn implies auth is non-null here.
                        try {
                          await auth.signOut();
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content: Text(
                                      l10n('somethingWentWrong'))),
                            );
                          }
                        }
                      },
                      child: Text(l10n('signOut'),
                          style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              height: kMyLineHeight)),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _languageTile(BuildContext context, bool value, String label) {
    final liveMyanmar =
        LanguageScope.maybeOf(context)?.myanmar ?? myanmar;
    final selected = value == liveMyanmar;
    return ListTile(
      key: ValueKey(value ? 'languageMyanmarOption' : 'languageEnglishOption'),
      dense: true,
      title: Text(label,
          style:
              const TextStyle(fontSize: 13.5, height: kMyLineHeight)),
      trailing: selected
          ? const Icon(Icons.check, size: 20, color: TpColors.blue)
          : null,
      onTap: () => onLanguageChanged(value),
    );
  }
}
