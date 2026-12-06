import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../listings_store.dart';
import '../rates.dart';
import '../rates_store.dart';
import '../widgets.dart';

/// Post a listing: an agent sets a *margin* ("shave") against
/// TrustPay's live reference rate. One listing covers BOTH directions
/// — the agent both buys and sells the currency; the user picks a
/// direction on the Marketplace. The listing's rates are never stored
/// — they are computed at display time as reference minus margin, so
/// they follow our rate automatically when our rate changes.
class PostListingScreen extends StatefulWidget {
  final L10n l10n;
  const PostListingScreen({required this.l10n, super.key});

  @override
  State<PostListingScreen> createState() => _PostListingScreenState();
}

class _PostListingScreenState extends State<PostListingScreen> {
  final _nameController = TextEditingController();
  final _marginController = TextEditingController();
  final _minController = TextEditingController();
  final _maxController = TextEditingController();

  String _currency = 'USD';

  String? _nameError;
  String? _marginError;
  String? _amountsError;

  L10n get l10n => widget.l10n;

  @override
  void dispose() {
    _nameController.dispose();
    _marginController.dispose();
    _minController.dispose();
    _maxController.dispose();
    super.dispose();
  }

  CurrencyRate? get _rate => context.read<RatesStore>().rateFor(_currency);

  /// The two reference display numbers for the chosen currency,
  /// e.g. USD buy 4,500 / sell 4,480; THB ฿759 / ฿750 (per 100,000 MMK).
  double? get _refBuy {
    final r = _rate;
    if (r == null) return null;
    return displayRefValue(r, 'buy');
  }

  double? get _refSell {
    final r = _rate;
    if (r == null) return null;
    return displayRefValue(r, 'sell');
  }

  double? get _margin => double.tryParse(_marginController.text.trim());

  /// The margin must be smaller than BOTH reference rates, so both
  /// effective rates stay positive.
  bool get _marginValid {
    final m = _margin;
    final b = _refBuy;
    final s = _refSell;
    return m != null && b != null && s != null && m >= 0 && m < b && m < s;
  }

  void _submit() {
    final name = _nameController.text.trim();
    final margin = _margin;
    final min = double.tryParse(_minController.text.trim());
    final max = double.tryParse(_maxController.text.trim());

    String? nameError;
    String? marginError;
    String? amountsError;

    if (name.isEmpty) nameError = l10n('enterName');
    if (margin == null) {
      marginError = l10n('enterNumber');
    } else if (margin < 0) {
      marginError = l10n('marginNegative');
    } else if (!_marginValid) {
      marginError = l10n('marginTooHigh');
    }
    if (min == null || max == null) {
      amountsError = l10n('enterNumber');
    } else if (min <= 0 || max <= min) {
      amountsError = l10n('invalidAmounts');
    }

    setState(() {
      _nameError = nameError;
      _marginError = marginError;
      _amountsError = amountsError;
    });
    if (nameError != null || marginError != null || amountsError != null) {
      return;
    }

    context.read<ListingsStore>().addListing(Listing(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          agentName: name,
          currency: _currency,
          margin: margin!,
          minAmount: min!,
          maxAmount: max!,
          createdAt: DateTime.now(),
        ));
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(l10n('postListing'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _label(l10n('agentName')),
          TextField(
            key: const ValueKey('agentNameField'),
            controller: _nameController,
            decoration: InputDecoration(
              hintText: l10n('agentName'),
              errorText: _nameError,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          const SizedBox(height: 16),
          _label(l10n('currency')),
          Wrap(
            spacing: 8,
            children: kRateOrder.map((code) {
              final selected = _currency == code;
              return ChoiceChip(
                label: Text(code, style: const TextStyle(fontSize: 13)),
                selected: selected,
                onSelected: (_) => setState(() => _currency = code),
                selectedColor: TpColors.blue,
                labelStyle: TextStyle(
                    color: selected ? Colors.white : TpColors.text),
                backgroundColor: Colors.white,
                side: const BorderSide(color: TpColors.border),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          _label(l10n('margin')),
          TextField(
            key: const ValueKey('marginField'),
            controller: _marginController,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: l10n('marginHint'),
              errorText: _marginError,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_marginError != null) {
                setState(() => _marginError = null);
              } else {
                setState(() {});
              }
            },
          ),
          const SizedBox(height: 12),
          _livePreview(),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label(l10n('minAmount')),
                    TextField(
                      key: const ValueKey('minAmountField'),
                      controller: _minController,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) {
                        if (_amountsError != null) {
                          setState(() => _amountsError = null);
                        }
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label(l10n('maxAmount')),
                    TextField(
                      key: const ValueKey('maxAmountField'),
                      controller: _maxController,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) {
                        if (_amountsError != null) {
                          setState(() => _amountsError = null);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_amountsError != null) ...[
            const SizedBox(height: 6),
            Text(
              _amountsError!,
              style: const TextStyle(fontSize: 12, color: TpColors.red),
            ),
          ],
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton(
              key: const ValueKey('submitListingButton'),
              onPressed: _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: TpColors.blue,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(l10n('postListing'),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
    );
  }

  /// Live preview, updating as the agent types and when the live
  /// rates load: reference rates, margin, and BOTH effective rates
  /// (what buyers pay and what sellers get).
  Widget _livePreview() {
    // Watch the store so the preview refreshes when live rates arrive.
    final rate = context.watch<RatesStore>().rateFor(_currency);
    final margin = _margin;
    final valid = _marginValid;
    String display(double value) =>
        '${rate?.baseLabel ?? ''} ${rate?.formatDisplay(value) ?? value}'
        '${rate?.code == 'THB' ? '' : ' MMK'}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: TpColors.blueLight.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: TpColors.blue.withValues(alpha: 0.2)),
      ),
      child: Column(
        children: [
          _previewRow(
            l10n('referenceRate'),
            rate == null
                ? '—'
                : '${l10n('buy')} ${rate.displayBuy} · '
                    '${l10n('sell')} ${rate.displaySell}',
          ),
          const SizedBox(height: 6),
          _previewRow(
            l10n('yourMargin'),
            margin == null ? '—' : '-${rate?.formatDisplay(margin) ?? margin}',
          ),
          const Divider(height: 14),
          _previewRow(
            l10n('buyersPay'),
            !valid || rate == null
                ? '—'
                : display(userBuysDisplayValue(rate, margin!)),
            bold: true,
            valueColor: valid ? TpColors.green : TpColors.muted,
          ),
          const SizedBox(height: 6),
          _previewRow(
            l10n('sellersGet'),
            !valid || rate == null
                ? '—'
                : display(userSellsDisplayValue(rate, margin!)),
            bold: true,
            valueColor: valid ? TpColors.green : TpColors.muted,
          ),
        ],
      ),
    );
  }

  Widget _previewRow(String label, String value,
      {bool bold = false, Color? valueColor}) {
    return Row(
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 13,
                color: bold ? TpColors.text : TpColors.muted,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: valueColor ?? TpColors.text,
            ),
          ),
        ),
      ],
    );
  }
}
