import 'package:cloud_firestore/cloud_firestore.dart'
    show FirebaseException;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../language_scope.dart';
import '../rates.dart';
import '../rates_store.dart';
import '../services/auth_service.dart';
import '../widgets.dart';
import 'agent_apply_intro_screen.dart';
import 'dashboard_screen.dart';
import 'onboarding_choice_screen.dart';

/// Home tab (Gary 2026-12-30): signed out -> merchant hero at
/// the top; after sign-in the onboarding question (Merchant or
/// User) must be answered once, then the top card is the Ads
/// card again. Live Rate card second, 3 category cards,
/// Escrow Protected strip.
class HomeScreen extends StatefulWidget {
  final L10n l10n;

  /// Category card taps: Money Transfer -> Marketplace tab,
  /// Game / Monetized -> Account Market on that tab. Null in
  /// isolated tests (cards render, taps do nothing).
  final VoidCallback? onOpenMoney;
  final void Function(String category)? onOpenAccountMarket;

  /// Passed to pushed Agent/Dashboard screens so their shared
  /// AppBar language toggle keeps working.
  final ValueChanged<bool>? onLanguageChanged;
  const HomeScreen({
    required this.l10n,
    this.onOpenMoney,
    this.onOpenAccountMarket,
    this.onLanguageChanged,
    super.key,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _signingIn = false;
  bool _questionShowing = false;
  bool _applyFlowActive = false;

  L10n _l10n(BuildContext context) =>
      LanguageScope.l10nOf(context, widget.l10n);

  @override
  Widget build(BuildContext context) {
    final l10n = _l10n(context);
    return ListView(
      children: [
        _heroCard(context),
        _rateCard(context),
        SectionTitle(l10n('categories')),
        _categories(context),
        _trustStrip(context),
        const SizedBox(height: 24),
      ],
    );
  }

  /// Merchant hero in the former Ads position (Gary
  /// 2026-12-30): blue + light-blue gradient only. Signed out ->
  /// Agent apply (Google sign-in first, then straight to the
  /// apply intro) beside a Google sign-in button with the G
  /// icon; user -> Agent apply; pending -> status; agent/admin
  /// -> Dashboard/Panel shortcut.
  Widget _heroCard(BuildContext context) {
    final l10n = _l10n(context);
    final auth = context.watch<AuthService?>();
    if (auth == null || !auth.isSignedIn) {
      return _heroShell(
        context,
        title: l10n('homeMerchantTitle'),
        body: l10n('homeMerchantEarnings'),
        action: _signingIn
            ? const SizedBox(
                height: 44,
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Colors.white,
                    ),
                  ),
                ),
              )
            : Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: SizedBox(
                      height: 44,
                      child: FilledButton(
                        key: const ValueKey('homeAgentApplyButton'),
                        onPressed: () => _applySignedOut(context, auth),
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: TpColors.blueDark,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          l10n('homeAgentApplyShort'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            height: kMyLineHeight,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: SizedBox(
                      height: 44,
                      child: GoogleSignInButton(
                        key: const ValueKey('homeSignInButton'),
                        label: l10n('homeGoogleSignIn'),
                        onPressed: () => _signIn(context, auth),
                      ),
                    ),
                  ),
                ],
              ),
      );
    }
    // Signed in: the merchant hero is gone. A plain user who
    // has not answered the onboarding question gets it once
    // (existing users included); agent/pending/admin skip it.
    // Top card is the Ads card again (Gary 2026-12-30).
    _maybeShowQuestion(context, auth);
    return _adsCard(context);
  }

  void _maybeShowQuestion(BuildContext context, AuthService auth) {
    if (_questionShowing || _applyFlowActive) return;
    if (!auth.isSignedIn || !auth.intentLoaded) return;
    if (auth.currentRole != 'user' || auth.currentIntent != null) return;
    _questionShowing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _questionShowing = false;
        return;
      }
      final choice = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => OnboardingChoiceScreen(
            l10n: _l10n(context),
            myanmar: _l10n(context).my,
            onLanguageChanged: widget.onLanguageChanged ?? (_) {},
            auth: auth,
          ),
        ),
      );
      _questionShowing = false;
      if (choice == 'merchant' && context.mounted) {
        await _openAgentApply(context);
      }
    });
  }

  Widget _heroShell(
    BuildContext context, {
    required String title,
    required String body,
    required Widget action,
  }) {
    return Container(
      key: const ValueKey('homeCtaCard'),
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          colors: [TpColors.blueDark, TpColors.blue, Color(0xFF64B5F6)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: TpColors.blue.withValues(alpha: 0.35),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              height: kMyLineHeight,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            style: const TextStyle(
              fontSize: 13,
              color: Colors.white,
              height: kMyLineHeight,
            ),
          ),
          const SizedBox(height: 14),
          action,
        ],
      ),
    );
  }

  /// Signed-out Agent apply: sign in with Google first, then go
  /// straight to the apply intro — the application is tied to
  /// the account, but the user never has to hunt for login.
  Future<void> _applySignedOut(BuildContext context, AuthService? auth) async {
    // Straight to the agent form, no question first (Gary
    // 2026-12-30); exiting without applying shows the question.
    // BUT a returning pending agent / agent / admin must never
    // see the form again (Gary 2026-12-30 bug: pending user
    // signed out, tapped apply, signed in, got the form and
    // re-applied). Role resolves async from the user doc, so
    // wait for it before routing.
    _applyFlowActive = true;
    final ok = await _signIn(context, auth);
    if (ok && auth != null) await _waitRoleResolved(auth);
    if (ok && context.mounted && auth != null) {
      final role = auth.currentRole;
      if (role == 'agent-pending' || role == 'agent' || role == 'admin') {
        await _openDashboard(context);
      } else {
        // Plain user (incl. rejected applicant re-applying).
        await _openAgentApply(context);
      }
    }
    _applyFlowActive = false;
    if (ok && context.mounted && auth != null) {
      _maybeShowQuestion(context, auth);
    }
  }

  /// Wait until the users/{uid} snapshot has resolved role +
  /// intent (intentLoaded flips in the same snapshot that sets
  /// the role), max ~5s so a dead backend cannot hang the tap.
  Future<void> _waitRoleResolved(AuthService auth) async {
    if (auth.isAdmin || auth.intentLoaded) return;
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (mounted &&
        !auth.intentLoaded &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<void> _openDashboard(BuildContext context) {
    final l10n = _l10n(context);
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DashboardScreen(
          l10n: l10n,
          myanmar: l10n.my,
          onLanguageChanged: widget.onLanguageChanged ?? (_) {},
        ),
      ),
    );
  }

  Future<bool> _signIn(BuildContext context, AuthService? auth) async {
    final l10n = _l10n(context);
    if (auth == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n('servicesUnavailable'))));
      return false;
    }
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _signingIn = true);
    try {
      await auth.signInWithGoogle();
      return true;
    } catch (e) {
      if (!mounted) return false;
      final code = e is FirebaseException ? ' (${e.code})' : '';
      messenger.showSnackBar(
        SnackBar(content: Text('${l10n('somethingWentWrong')}$code')),
      );
      return false;
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  Future<void> _openAgentApply(BuildContext context) {
    final l10n = _l10n(context);
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AgentApplyIntroScreen(
          l10n: l10n,
          myanmar: l10n.my,
          onLanguageChanged: widget.onLanguageChanged ?? (_) {},
        ),
      ),
    );
  }

  /// Ads card — placeholder for a real business ad. Same gold
  /// gradient + glow/shine design as before, but no fake business
  /// name, phone or product. No exchange rate inside.
  Widget _adsCard(BuildContext context) {
    final l10n = _l10n(context);
    return Container(
      key: const ValueKey('homeAdsCard'),
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          colors: [Color(0xFFB45309), Color(0xFFF59E0B), Color(0xFFFDE68A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: TpColors.gold.withValues(alpha: 0.35),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Shine diagonal.
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: CustomPaint(painter: _ShinePainter()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(
                    Icons.campaign,
                    size: 44,
                    color: TpColors.gold,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              l10n('ads'),
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: 1,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(Icons.auto_awesome,
                              size: 16, color: Colors.white),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        l10n('advertiseHere'),
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          height: kMyLineHeight,
                        ),
                      ),
                      Text(
                        l10n('advertiseSub'),
                        style: const TextStyle(
                            fontSize: 14,
                            color: Colors.white,
                            height: kMyLineHeight),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: Colors.white),
              ],
            ),
          ),
        ],
      ),
    );
  }


  /// Live rate card — USD / THB / KRW / MYR / SGD street rates,
  /// refreshed hourly by the GitHub Action (rates.json).
  /// Shows demo rates until the live file loads or if it fails.
  Widget _rateCard(BuildContext context) {
    final l10n = _l10n(context);
    final rates = context.watch<RatesStore>().rates;
    final t = rates.updatedAt.toLocal();
    final hhmm =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      decoration: BoxDecoration(
        color: TpColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: TpColors.blue.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: TpColors.blue.withValues(alpha: 0.07),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header: icon + title + Live dot + updated time.
            Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: TpColors.blueLight,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.currency_exchange,
                      size: 16, color: TpColors.blue),
                ),
                const SizedBox(width: 8),
                Text(l10n('rateTitle'),
                    style: Theme.of(context).textTheme.titleSmall),
                if (rates.isLive) ...[
                  const SizedBox(width: 8),
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: TpColors.green,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    'Live',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: TpColors.green),
                  ),
                ],
                Expanded(
                  child: Text(
                    rates.isLive
                        ? '${l10n('rateUpdatedAt')} $hhmm'
                        : l10n('rateDemoNote'),
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11,
                        color: TpColors.muted,
                        height: kMyLineHeight),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(height: 1, color: TpColors.border),
            const SizedBox(height: 4),
            for (var i = 0; i < rates.rates.length; i++)
              _rateRow(l10n, rates.rates[i], i == rates.rates.length - 1),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.info_outline,
                    size: 13, color: TpColors.muted),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    rates.isLive
                        ? l10n('rateLiveNote')
                        : l10n('rateDemoNote'),
                    style: const TextStyle(
                        fontSize: 11,
                        color: TpColors.muted,
                        height: kMyLineHeight),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// One row: currency chip + base amount ("1 USD =" /
  /// "100,000 MMK =") on the left, Buy and Sell stacked on the
  /// right — each value on its own line with its unit, e.g.
  /// "Buy 5,263 MMK" / "Sell 5,369 MMK". The values are sized by
  /// their content (no fixed-width boxes), so the full number
  /// always fits at phone width and nothing is clipped: the old
  /// fixed 72px value boxes cut numbers off once the "MMK"
  /// suffix was added. The THB row is highlighted gold — it is
  /// the only corridor quoted per 100,000 MMK (တစ်သိန်း), see
  /// kRateDisplay in rates.dart.
  Widget _rateRow(L10n l10n, CurrencyRate r, bool isLast) {
    final isThb = r.code == 'THB';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
      decoration: BoxDecoration(
        color: isThb ? TpColors.goldLight : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: isLast
            ? null
            : const Border(
                bottom: BorderSide(color: TpColors.border, width: 0.5)),
      ),
      child: Row(
        children: [
          CurrencyChip(r.code),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              r.baseLabel,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                height: kMyLineHeight,
                fontWeight:
                    isThb ? FontWeight.w700 : FontWeight.w400,
                color: isThb ? TpColors.gold : TpColors.muted,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _rateValue(l10n('buy'), r.displayBuyWithUnit, TpColors.green),
              const SizedBox(height: 2),
              _rateValue(l10n('sell'), r.displaySellWithUnit, TpColors.red),
            ],
          ),
        ],
      ),
    );
  }

  /// One "Buy 5,263 MMK" value line: small caption + the number.
  /// The line never wraps or ellipsizes — the row gives this
  /// column the width its content needs.
  Widget _rateValue(String caption, String value, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          caption,
          style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
              height: kMyLineHeight),
        ),
        const SizedBox(width: 5),
        Text(
          value,
          softWrap: false,
          style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: color,
              height: kMyLineHeight),
        ),
      ],
    );
  }

  Widget _categories(BuildContext context) {
    final l10n = _l10n(context);
    final items = [
      (Icons.swap_horiz, l10n('moneyTransfer'), Market.money),
      (Icons.sports_esports, l10n('gameAccounts'), Market.game),
      (Icons.monetization_on, l10n('monetizedAccounts'), Market.monetized),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: items.map((item) {
          return Expanded(
            child: Card(
              margin: const EdgeInsets.only(right: 6),
              elevation: 0,
              color: TpColors.card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: TpColors.border),
              ),
              child: InkWell(
                key: ValueKey('homeCategory_${item.$3.name}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  if (item.$3 == Market.money) {
                    widget.onOpenMoney?.call();
                  } else {
                    widget.onOpenAccountMarket?.call(item.$3.name);
                  }
                },
                child: Padding(
                // Roomy on purpose: the live system font is WIDER
                // than the tester's Noto, and at 11px/4px padding the
                // label rendered 101px in a 103px box (~2px spare)
                // and wrapped on a real phone ("Monetized အကော" /
                // "င့်"). At 10px the label renders ~92px in a
                // ~109px box (~17px spare in the tester), so it
                // stays on one line on the wider live font too.
                padding:
                    const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
                child: Column(
                  children: [
                    Icon(item.$1, size: 24, color: TpColors.blue),
                    const SizedBox(height: 6),
                    Text(
                      item.$2,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          height: kMyLineHeight),
                    ),
                  ],
                ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _trustStrip(BuildContext context) {
    final l10n = _l10n(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: TpColors.blueLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.shield_outlined, color: TpColors.blue, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n('escrowProtected'),
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: kMyLineHeight)),
                Text(l10n('escrowNote'),
                    style: const TextStyle(
                        fontSize: 12,
                        color: TpColors.muted,
                        height: kMyLineHeight)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Diagonal shine band for the Ads card.
class _ShinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..style = PaintingStyle.fill;
    final path = Path()
      ..moveTo(size.width * 0.55, 0)
      ..lineTo(size.width * 0.75, 0)
      ..lineTo(size.width * 0.45, size.height)
      ..lineTo(size.width * 0.25, size.height)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
