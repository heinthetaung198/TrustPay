import 'package:flutter/material.dart';

import '../data.dart';
import '../l10n.dart';
import '../widgets.dart';

/// Orders tab: Chat + Escrow for the active order.
/// Merchant Ko Aung, chat bubbles, escrow order card
/// (USD 100, 450,000 + 1% fee 4,500 = 454,500 MMK to KPay),
/// Pay to Escrow button, 5-step timeline.
class EscrowScreen extends StatefulWidget {
  final L10n l10n;
  final Merchant merchant;
  const EscrowScreen({
    required this.l10n,
    required this.merchant,
    super.key,
  });

  @override
  State<EscrowScreen> createState() => _EscrowScreenState();
}

class _EscrowScreenState extends State<EscrowScreen> {
  bool _paid = false;

  /// Timeline step reached: 0 = order created, 1 = buyer paid,
  /// 2 = escrow confirmed, 3 = merchant sent, 4 = completed.
  int get _step => _paid ? 2 : 0;

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    final m = widget.merchant;
    return ListView(
      children: [
        _merchantHeader(m, l10n),
        _chatSection(l10n),
        _escrowCard(l10n),
        _timeline(l10n),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _merchantHeader(Merchant m, L10n l10n) {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: TpColors.blueLight,
              child: Text(
                m.name[0],
                style: const TextStyle(
                    color: TpColors.blue, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(m.name,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 4),
                      const Icon(Icons.verified,
                          size: 14, color: TpColors.blue),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      RatingStars(m.rating),
                      Text(
                        '${m.trades} ${l10n('trades')}',
                        style: const TextStyle(
                            fontSize: 11, color: TpColors.muted),
                      ),
                      OnlineDot(online: m.online, l10n: l10n),
                    ],
                  ),
                ],
              ),
            ),
            VerifiedBadge(l10n),
          ],
        ),
      ),
    );
  }

  Widget _chatSection(L10n l10n) {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...demoChat.map((msg) => _bubble(msg)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: l10n('typeMessage'),
                      hintStyle: const TextStyle(fontSize: 13),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: const BorderSide(color: TpColors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: const BorderSide(color: TpColors.border),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const CircleAvatar(
                  radius: 18,
                  backgroundColor: TpColors.blue,
                  child: Icon(Icons.send, size: 16, color: Colors.white),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _bubble(ChatMessage msg) {
    final isMe = msg.fromMe;
    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 280),
        decoration: BoxDecoration(
          color: isMe ? TpColors.blue : TpColors.bg,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(12),
            topRight: const Radius.circular(12),
            bottomLeft: Radius.circular(isMe ? 12 : 2),
            bottomRight: Radius.circular(isMe ? 2 : 12),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              msg.text,
              style: TextStyle(
                fontSize: 13,
                color: isMe ? Colors.white : TpColors.text,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              msg.time,
              style: TextStyle(
                fontSize: 10,
                color: isMe ? Colors.white70 : TpColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _escrowCard(L10n l10n) {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.shield_outlined,
                    size: 18, color: TpColors.blue),
                const SizedBox(width: 6),
                Text(l10n('escrowOrder'),
                    style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                const Text(
                  '#TP-1042',
                  style: TextStyle(fontSize: 11, color: TpColors.muted),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _moneyRow(l10n('amount'), 'USD $escrowUsd',
                '${formatMmk(escrowBase)} MMK'),
            _moneyRow(l10n('fee'), '1%', '${formatMmk(escrowFee)} MMK'),
            const Divider(height: 16),
            _moneyRow(
              l10n('total'),
              l10n('payTo'),
              '${formatMmk(escrowTotal)} MMK',
              bold: true,
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 40,
              child: ElevatedButton(
                onPressed: _paid
                    ? null
                    : () {
                        setState(() => _paid = true);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(l10n('demoPaid'))),
                        );
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: TpColors.green,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor:
                      TpColors.green.withValues(alpha: 0.6),
                  disabledForegroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  _paid ? l10n('escrowConfirmed') : l10n('payToEscrow'),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _moneyRow(String label, String left, String right,
      {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 13,
                  color: bold ? TpColors.text : TpColors.muted)),
          const Spacer(),
          Flexible(
            child: Text(
              left,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(
                  fontSize: 12,
                  color: TpColors.muted,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w400),
            ),
          ),
          const SizedBox(width: 8),
          Text(right,
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _timeline(L10n l10n) {
    final steps = [
      l10n('orderCreated'),
      l10n('buyerPaid'),
      l10n('escrowConfirmed'),
      l10n('merchantSent'),
      l10n('done'),
    ];
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            for (var i = 0; i < steps.length; i++) _stepRow(i, steps[i]),
          ],
        ),
      ),
    );
  }

  Widget _stepRow(int index, String label) {
    final done = index < _step;
    final current = index == _step;
    final color =
        done ? TpColors.green : (current ? TpColors.blue : TpColors.muted);
    final isLast = index == 4;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: done || current ? color : TpColors.bg,
                shape: BoxShape.circle,
                border: Border.all(
                    color: done || current ? color : TpColors.border),
              ),
              child: Icon(
                done ? Icons.check : Icons.circle,
                size: 12,
                color: done || current ? Colors.white : TpColors.muted,
              ),
            ),
            if (!isLast)
              Container(
                width: 2,
                height: 18,
                color: done ? TpColors.green : TpColors.border,
              ),
          ],
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight:
                    current ? FontWeight.w700 : FontWeight.w400,
                color: done || current ? TpColors.text : TpColors.muted,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
