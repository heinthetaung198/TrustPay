import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../name_screening.dart';
import '../language_scope.dart';
import '../rates.dart';
import '../services/applications_service.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';

/// Small agent application form — replaces the public post-listing
/// flow. Fields: name, contact (phone / Telegram), currencies to
/// trade (multi-select chips, at least one required). On submit it
/// calls [ApplicationsService.submitApplication] and shows the
/// pending state. Compact, as Gary asked.
class AgentApplicationScreen extends StatefulWidget {
  final L10n l10n;

  /// Current language (true = Myanmar) — the shared AppBar's
  /// toggle needs it, and the toggle calls this back.
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;

  const AgentApplicationScreen({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    super.key,
  });

  @override
  State<AgentApplicationScreen> createState() =>
      _AgentApplicationScreenState();
}

class _AgentApplicationScreenState extends State<AgentApplicationScreen> {
  final _nameController = TextEditingController();
  final _contactController = TextEditingController();
  final _selected = <String>{};
  String? _nameError;
  String? _contactError;
  String? _currenciesError;
  bool _submitted = false;
  bool _submitting = false;

  L10n get l10n => LanguageScope.l10nOf(context, widget.l10n);

  @override
  void dispose() {
    _nameController.dispose();
    _contactController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    final contact = _contactController.text.trim();
    String? nameError;
    String? contactError;
    String? currenciesError;
    if (name.isEmpty) {
      nameError = l10n('enterYourName');
    } else if (isReservedDisplayName(name)) {
      // H4: no Admin/TrustPay impersonation in agent names.
      nameError = l10n('nameNotAllowed');
    }
    if (contact.isEmpty) contactError = l10n('enterContact');
    if (_selected.isEmpty) {
      currenciesError = l10n('selectAtLeastOneCurrency');
    }
    setState(() {
      _nameError = nameError;
      _contactError = contactError;
      _currenciesError = currenciesError;
    });
    if (nameError != null || contactError != null || currenciesError != null) {
      return;
    }
    final service = context.read<ApplicationsService?>();
    if (service == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n('servicesUnavailable'))),
        );
      }
      return;
    }
    setState(() => _submitting = true);
    try {
      await service.submitApplication(
        name: name,
        contact: contact,
        currencies: kRateOrder.where(_selected.contains).toList(),
      );
      if (mounted) setState(() => _submitted = true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n('somethingWentWrong'))),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_submitted) return _pendingView();
    return Scaffold(
      // The shared top bar stays visible (TrustPay + language +
      // bell, blue back arrow) — the old title-only AppBar made
      // the bar disappear when this screen opened. The screen's
      // own title is the header below.
      appBar: TpAppBar(
        l10n: l10n,
        myanmar: l10n.my,
        onLanguageChanged: widget.onLanguageChanged,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              TpScreenHeader(
                  icon: Icons.person_add_outlined,
                  title: l10n('agentApplication')),
              const SizedBox(height: 8),
              _label(l10n('yourName')),
              TextField(
                key: const ValueKey('applicationNameField'),
                controller: _nameController,
                decoration: InputDecoration(
                  hintText: l10n('yourName'),
                  errorText: _nameError,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (_nameError != null) {
                    setState(() => _nameError = null);
                  }
                },
              ),
              const SizedBox(height: 16),
              _label(l10n('contactPhoneTelegram')),
              TextField(
                key: const ValueKey('applicationContactField'),
                controller: _contactController,
                decoration: InputDecoration(
                  hintText: l10n('contactPhoneTelegram'),
                  errorText: _contactError,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (_contactError != null) {
                    setState(() => _contactError = null);
                  }
                },
              ),
              const SizedBox(height: 16),
              _label(l10n('currenciesYouTrade')),
              Wrap(
                spacing: 8,
                children: kRateOrder.map((code) {
                  final selected = _selected.contains(code);
                  return ChoiceChip(
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (kCurrencyFlags[code] != null)
                          Text(kCurrencyFlags[code]!,
                              style: const TextStyle(fontSize: 13)),
                        if (kCurrencyFlags[code] != null)
                          const SizedBox(width: 4),
                        Text(code, style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                    selected: selected,
                    onSelected: (_) => setState(() {
                      if (selected) {
                        _selected.remove(code);
                      } else {
                        _selected.add(code);
                      }
                      _currenciesError = null;
                    }),
                    selectedColor: TpColors.blue,
                    labelStyle: TextStyle(
                        color: selected ? Colors.white : TpColors.text),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: TpColors.border),
                  );
                }).toList(),
              ),
              if (_currenciesError != null) ...[
                const SizedBox(height: 6),
                Text(_currenciesError!,
                    style: const TextStyle(
                        fontSize: 12,
                        color: TpColors.red,
                        height: kMyLineHeight)),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: ElevatedButton(
                  key: const ValueKey('submitApplicationButton'),
                  onPressed: _submitting ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: TpColors.blue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(l10n('submitApplication'),
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pendingView() {
    // Keeps the Scaffold + shared top bar (the old version
    // returned a bare Center, so the whole bar vanished the
    // moment the application was submitted). Back is the
    // AppBar's blue back arrow — the old in-content "← Back"
    // button is gone, so back is the same everywhere.
    return Scaffold(
      appBar: TpAppBar(
        l10n: l10n,
        myanmar: l10n.my,
        onLanguageChanged: widget.onLanguageChanged,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: TpColors.goldLight,
                  borderRadius: BorderRadius.circular(32),
                ),
                child: const Icon(Icons.hourglass_top,
                    size: 32, color: TpColors.gold),
              ),
              const SizedBox(height: 12),
              Text(
                l10n('applicationSubmitted'),
                key: const ValueKey('applicationPendingState'),
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: kMyLineHeight),
              ),
              const SizedBox(height: 4),
              Text(
                l10n('applicationUnderReview'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.muted,
                    height: kMyLineHeight),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text,
          style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              height: kMyLineHeight)),
    );
  }
}
