import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../language_scope.dart';
import '../services/auth_service.dart';
import '../services/support_service.dart';
import '../widgets.dart';

/// Support form section inside Profile → Help & Support
/// (Gary 2026-12-21: NOT a bottom tab). Signed-in users message
/// the Admin Team; own messages + open/resolved status below.
/// Failures are visible with the Firebase error code.
class SupportFormSection extends StatefulWidget {
  final L10n l10n;
  const SupportFormSection({required this.l10n, super.key});
  @override
  State<SupportFormSection> createState() => _SupportFormSectionState();
}

class _SupportFormSectionState extends State<SupportFormSection> {
  final _controller = TextEditingController();
  String _category = 'general';
  bool _busy = false;
  bool _formOpen = false;
  String? _notice;
  bool _noticeError = false;
  late final SupportService _fallback = FirestoreSupportService();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _catLabel(L10n l10n, String c) => l10n(switch (c) {
    'order' => 'supportCatOrder',
    'payment' => 'supportCatPayment',
    'account' => 'supportCatAccount',
    'agent' => 'supportCatAgent',
    'other' => 'supportCatOther',
    _ => 'supportCatGeneral',
  });

  Future<void> _send(L10n l10n, AuthService auth, SupportService svc) async {
    final text = _controller.text.trim();
    if (text.length < 3) {
      setState(() {
        _notice = l10n('supportTooShort');
        _noticeError = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final user = auth.currentUser;
      await svc.submit(
        userId: auth.uid ?? '',
        userName: auth.currentDisplayName ?? 'User',
        userEmail: user?.email ?? '',
        category: _category,
        message: text,
      );
      if (!mounted) return;
      _controller.clear();
      setState(() {
        _busy = false;
        _notice = l10n('supportSent');
        _noticeError = false;
      });
    } catch (e) {
      if (!mounted) return;
      final code = e is FirebaseException ? ' (${e.code})' : '';
      setState(() {
        _busy = false;
        _notice = '${l10n('supportFailed')}$code';
        _noticeError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = LanguageScope.l10nOf(context, widget.l10n);
    final auth = context.watch<AuthService?>();
    final svc = context.watch<SupportService?>() ?? _fallback;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TpScreenHeader(
          icon: Icons.support_agent_outlined,
          title: l10n('supportTitle'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(
            l10n('supportIntro'),
            style: const TextStyle(
              fontSize: 13,
              color: TpColors.muted,
              height: kMyLineHeight,
            ),
          ),
        ),
        if (auth == null || !auth.isSignedIn)
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                l10n('signInToSupport'),
                style: const TextStyle(fontSize: 13.5, height: kMyLineHeight),
              ),
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: FilledButton.icon(
              key: const ValueKey('supportOpenButton'),
              onPressed: () => setState(() => _formOpen = !_formOpen),
              icon: Icon(_formOpen
                  ? Icons.expand_less
                  : Icons.support_agent_outlined),
              label: Text(
                l10n(_formOpen ? 'supportClose' : 'supportOpen'),
                style: const TextStyle(height: kMyLineHeight),
              ),
            ),
          ),
          if (_formOpen)
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n('supportCategory'),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      height: kMyLineHeight,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in kSupportCategories)
                        ChoiceChip(
                          key: ValueKey('supportCat-$c'),
                          label: Text(
                            _catLabel(l10n, c),
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: kMyLineHeight,
                            ),
                          ),
                          selected: _category == c,
                          onSelected: (_) => setState(() => _category = c),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('supportMessageField'),
                    controller: _controller,
                    minLines: 4,
                    maxLines: 8,
                    maxLength: 2000,
                    style: const TextStyle(
                      fontSize: 13.5,
                      height: kMyLineHeight,
                    ),
                    decoration: InputDecoration(
                      labelText: l10n('supportMessage'),
                      hintText: l10n('supportMessageHint'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (_notice != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      key: const ValueKey('supportNotice'),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: (_noticeError ? TpColors.red : TpColors.green)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _notice!,
                        style: TextStyle(
                          fontSize: 13,
                          color: _noticeError ? TpColors.red : TpColors.green,
                          height: kMyLineHeight,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton(
                    key: const ValueKey('supportSendButton'),
                    onPressed: _busy ? null : () => _send(l10n, auth, svc),
                    child: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            l10n('supportSend'),
                            style: const TextStyle(height: kMyLineHeight),
                          ),
                  ),
                ],
              ),
            ),
          ),
          SectionTitle(l10n('mySupportMessages')),
          StreamBuilder<List<SupportMessage>>(
            stream: svc.watchMine(auth.uid ?? ''),
            builder: (context, snap) {
              if (snap.hasError) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    l10n('somethingWentWrong'),
                    style: const TextStyle(
                      color: TpColors.red,
                      fontSize: 13,
                      height: kMyLineHeight,
                    ),
                  ),
                );
              }
              final msgs = snap.data ?? const <SupportMessage>[];
              if (msgs.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    l10n('noSupportMessages'),
                    style: const TextStyle(
                      color: TpColors.muted,
                      fontSize: 13,
                      height: kMyLineHeight,
                    ),
                  ),
                );
              }
              return Column(
                children: [
                  for (final m in msgs)
                    Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: ListTile(
                        title: Text(
                          m.message,
                          style: const TextStyle(
                            fontSize: 13.5,
                            height: kMyLineHeight,
                          ),
                        ),
                        subtitle: Text(
                          '${_catLabel(l10n, m.category)} · '
                          '${l10n(m.isOpen ? 'statusOpen' : 'statusResolved')}',
                          style: const TextStyle(
                            fontSize: 12,
                            height: kMyLineHeight,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}
