import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../name_screening.dart';
import '../language_scope.dart';
import '../listings_store.dart';
import '../services/listings_service.dart';
import '../rates.dart';
import '../rates_store.dart';
import '../widgets.dart';

/// Post a listing: an agent sets their OWN buy and sell prices —
/// typed directly, in the same unit the rate card shows for that
/// currency. TrustPay's live reference rate is shown only as a
/// guide; it never constrains the prices, so an agent may price
/// above the reference if they want. One listing covers BOTH
/// directions — the agent both buys and sells the currency; the
/// user picks a direction on the Marketplace. Prices are stored
/// as-is and used directly.
class PostListingScreen extends StatefulWidget {
  final L10n l10n;
  const PostListingScreen({required this.l10n, super.key});

  @override
  State<PostListingScreen> createState() => _PostListingScreenState();
}

class _PostListingScreenState extends State<PostListingScreen> {
  final _nameController = TextEditingController();
  final _sellPriceController = TextEditingController();
  final _buyPriceController = TextEditingController();
  final _minController = TextEditingController();
  final _maxController = TextEditingController();

  String _currency = 'USD';

  String? _nameError;
  String? _sellPriceError;
  String? _buyPriceError;
  String? _amountsError;

  L10n get l10n => LanguageScope.l10nOf(context, widget.l10n);

  @override
  void dispose() {
    _nameController.dispose();
    _sellPriceController.dispose();
    _buyPriceController.dispose();
    _minController.dispose();
    _maxController.dispose();
    super.dispose();
  }

  CurrencyRate? get _rate => context.read<RatesStore>().rateFor(_currency);

  double? get _sellPrice =>
      ListingsService.parseListingNumber(_sellPriceController.text);
  double? get _buyPrice => ListingsService.parseListingNumber(_buyPriceController.text);

  /// A price is valid when it is a number above 0. There is no
  /// upper bound and no relation to the reference rate — the agent
  /// sets whatever price they want.
  String? _priceError(double? price) {
    if (price == null) return l10n('enterNumber');
    if (price <= 0) return l10n('priceMustBePositive');
    return null;
  }

  void _submit() {
    final name = _nameController.text.trim();
    final sellPrice = _sellPrice;
    final buyPrice = _buyPrice;
    final min = ListingsService.parseListingNumber(_minController.text);
    final max = ListingsService.parseListingNumber(_maxController.text);

    String? nameError;
    String? amountsError;

    if (name.isEmpty) {
      nameError = l10n('enterName');
    } else if (isReservedDisplayName(name)) {
      // H4: agentName is public identity — no impersonation.
      nameError = l10n('nameNotAllowed');
    }
    if (min == null || max == null) {
      amountsError = l10n('enterNumber');
    } else if (min <= 0 || max <= min) {
      amountsError = l10n('invalidAmounts');
    }

    final sellPriceError = _priceError(sellPrice);
    final buyPriceError = _priceError(buyPrice);

    setState(() {
      _nameError = nameError;
      _sellPriceError = sellPriceError;
      _buyPriceError = buyPriceError;
      _amountsError = amountsError;
    });
    if (nameError != null ||
        sellPriceError != null ||
        buyPriceError != null ||
        amountsError != null) {
      return;
    }

    // A Firestore-rejected write rethrows from addListing (the
    // optimistic entry is rolled back there); this legacy screen
    // has no error UI, so swallow it here rather than surfacing
    // an unhandled async error. The live posting path is the
    // Agent Dashboard form, which shows a snackbar.
    context
        .read<ListingsStore>()
        .addListing(Listing(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          agentName: name,
          currency: _currency,
          sellPrice: sellPrice!,
          buyPrice: buyPrice!,
          minAmount: min!,
          maxAmount: max!,
          createdAt: DateTime.now(),
        ))
        .catchError((Object _) {});
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(l10n('postListing'))),
      // Same centered max-width column as every other screen —
      // the form used to stretch full width on desktop.
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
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
          _label('${l10n('sellPrice')} (${priceUnit(_currency)})'),
          TextField(
            key: const ValueKey('sellPriceField'),
            controller: _sellPriceController,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: _rate == null ? null : 'e.g. ${_rate!.referenceSellPriceHint}',
              errorText: _sellPriceError,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_sellPriceError != null) {
                setState(() => _sellPriceError = null);
              } else {
                setState(() {});
              }
            },
          ),
          const SizedBox(height: 16),
          _label('${l10n('buyPrice')} (${priceUnit(_currency)})'),
          TextField(
            key: const ValueKey('buyPriceField'),
            controller: _buyPriceController,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: _rate == null ? null : 'e.g. ${_rate!.referenceBuyPriceHint}',
              errorText: _buyPriceError,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_buyPriceError != null) {
                setState(() => _buyPriceError = null);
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

  /// Live preview, updating as the agent types and when the live
  /// rates load: the reference rate (guide only), and the agent's
  /// two own prices in user terms — what buyers pay them, and what
  /// sellers get from them.
  Widget _livePreview() {
    // Watch the store so the preview refreshes when live rates arrive.
    final rate = context.watch<RatesStore>().rateFor(_currency);
    final sellPrice = _sellPrice;
    final buyPrice = _buyPrice;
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _previewRow(
            l10n('referenceRate'),
            rate == null
                ? '—'
                : '${l10n('buy')} ${rate.displayBuy} · '
                    '${l10n('sell')} ${rate.displaySell}',
          ),
          const SizedBox(height: 4),
          Text(
            l10n('referenceGuide'),
            style: const TextStyle(
                fontSize: 11.5,
                color: TpColors.muted,
                height: kMyLineHeight),
          ),
          const Divider(height: 14),
          _previewRow(
            l10n('buyersPayYou'),
            sellPrice == null || sellPrice <= 0 || rate == null
                ? '—'
                : display(sellPrice),
            bold: true,
            valueColor: TpColors.green,
          ),
          const SizedBox(height: 6),
          _previewRow(
            l10n('sellersGetFromYou'),
            buyPrice == null || buyPrice <= 0 || rate == null
                ? '—'
                : display(buyPrice),
            bold: true,
            valueColor: TpColors.green,
          ),
        ],
      ),
    );
  }

  /// Preview row: label on top, value below it — never side by
  /// side with an ellipsis. The long Myanmar labels ("ဝယ်သူ သင့်ထံ
  /// ပေးရမည့် နှုန်း") left no room for the value, so the old Row
  /// clipped "100,000 MMK = ฿640" to "100,000 M…" at phone width.
  /// A number is never cut mid-digit now: the value wraps instead.
  Widget _previewRow(String label, String value,
      {bool bold = false, Color? valueColor}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 13,
                height: kMyLineHeight,
                color: bold ? TpColors.text : TpColors.muted,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 13.5,
            height: kMyLineHeight,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            color: valueColor ?? TpColors.text,
          ),
        ),
      ],
    );
  }
}
