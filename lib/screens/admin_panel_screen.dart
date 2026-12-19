import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../language_scope.dart';
import '../services/applications_service.dart';
import '../services/auth_service.dart';
import '../services/orders_service.dart';
import '../widgets.dart';
import 'escrow_screen.dart';
import 'orders_screen.dart';

/// Admin panel — Gary only (guarded by [AuthService.isAdmin]).
///
/// All Orders first (every trade, tappable into its escrow chat —
/// Gary is a participant in every chat and must be able to open
/// any of them; the same list is his Orders tab), then pending
/// applications with Approve / Reject, and a simple list of
/// approved agents. The data layer provides no approved-agents
/// stream, so that list is read here with a direct Firestore
/// query on `users` where role == 'agent'.
class AdminPanelScreen extends StatefulWidget {
  final L10n l10n;

  /// Current language + switch callback — the pushed escrow
  /// screen's shared TpAppBar needs them. Optional so existing
  /// constructions keep working; DashboardScreen passes both.
  final bool? myanmar;
  final ValueChanged<bool>? onLanguageChanged;
  const AdminPanelScreen({
    required this.l10n,
    this.myanmar,
    this.onLanguageChanged,
    super.key,
  });

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen> {
  String? _lastDecision;

  L10n get l10n => LanguageScope.l10nOf(context, widget.l10n);

  /// Direct Firestore query for approved agents — no service
  /// stream exists for this. Returns null when Firestore is not
  /// usable (e.g. Firebase unavailable); the UI then
  /// shows a friendly note instead of crashing.
  Stream<QuerySnapshot<Map<String, dynamic>>>? get _approvedAgentsStream {
    try {
      return FirebaseFirestore.instance
          .collection('users')
          .where('role', isEqualTo: 'agent')
          .snapshots();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService?>();
    if (auth == null || !auth.isAdmin) return _accessDenied();
    final service = context.watch<ApplicationsService?>();
    if (service == null) {
      return _centered(Text(l10n('servicesUnavailable'),
          textAlign: TextAlign.center,
          style: const TextStyle(
              fontSize: 13, color: TpColors.muted, height: kMyLineHeight)));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Text(l10n('adminPanel'),
            style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                height: kMyLineHeight)),
        const SizedBox(height: 4),
        if (_lastDecision != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: TpColors.green.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(_lastDecision!,
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.green,
                    height: kMyLineHeight)),
          ),
        _allOrders(),
        StreamBuilder<List<AgentApplication>>(
          stream: service.watchPendingApplications(),
          builder: (context, snapshot) {
            final apps = snapshot.data ?? const <AgentApplication>[];
            final title = SectionTitle(l10n('pendingApplications'),
                badgeCount: apps.length);
            if (snapshot.hasError) {
              return Column(children: [
                title,
                _centered(Text(l10n('somethingWentWrong'),
                    style: const TextStyle(
                        fontSize: 13,
                        color: TpColors.muted,
                        height: kMyLineHeight))),
              ]);
            }
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return Column(children: [
                title,
                const Center(
                    child: Padding(
                        padding: EdgeInsets.all(16),
                        child: CircularProgressIndicator())),
              ]);
            }
            if (apps.isEmpty) {
              return Column(children: [
                title,
                _centered(Text(l10n('noPendingApplications'),
                    style: const TextStyle(
                        fontSize: 13,
                        color: TpColors.muted,
                        height: kMyLineHeight))),
              ]);
            }
            return Column(
              children: [
                title,
                ...apps.map((a) => _applicationCard(a, service)),
              ],
            );
          },
        ),
        SectionTitle(l10n('approvedAgents')),
        _approvedAgents(),
      ],
    );
  }

  /// Every order (admin read-all in the rules), newest first.
  /// Tapping a row opens that order's escrow chat as Admin Gary.
  Widget _allOrders() {
    final service = context.watch<OrdersService?>();
    if (service == null) {
      return _centered(Text(l10n('servicesUnavailable'),
          style: const TextStyle(
              fontSize: 13, color: TpColors.muted, height: kMyLineHeight)));
    }
    return StreamBuilder<List<Order>>(
      stream: service.watchAllOrders(),
      builder: (context, snapshot) {
        // Closed orders live in Orders tab > History (admin
        // sees every order there), not in this working list.
        final orders = openOrders(snapshot.data ?? const <Order>[]);
        // Title inside the stream: red badge = open orders.
        final title =
            SectionTitle(l10n('openOrders'), badgeCount: orders.length);
        if (snapshot.hasError) {
          return Column(children: [
            title,
            _centered(Text(l10n('somethingWentWrong'),
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.muted,
                    height: kMyLineHeight))),
          ]);
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return Column(children: [
            title,
            const Center(
                child: Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator())),
          ]);
        }
        if (orders.isEmpty) {
          return Column(children: [
            title,
            _centered(Text(l10n('noOpenOrders'),
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.muted,
                    height: kMyLineHeight))),
          ]);
        }
        return Column(
          children: [
            title,
            ...orders
              .map((order) => OrderRow(
                    key: ValueKey('adminOrder_${order.id}'),
                    l10n: l10n,
                    order: order,
                    detail: '${l10n('agent')}: ${order.agentName} · '
                        '${l10n('buyer')}: ${order.buyerId}',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => PushedEscrowScreen(
                          l10n: l10n,
                          order: order,
                          orderId: order.id.isEmpty ? null : order.id,
                          myanmar: l10n.my,
                          onLanguageChanged:
                              widget.onLanguageChanged ?? (_) {},
                        ),
                      ),
                    ),
                  )),
          ],
        );
      },
    );
  }

  Widget _approvedAgents() {
    final stream = _approvedAgentsStream;
    if (stream == null) {
      return _centered(Text(l10n('servicesUnavailable'),
          style: const TextStyle(
              fontSize: 13, color: TpColors.muted, height: kMyLineHeight)));
    }
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _centered(Text(l10n('somethingWentWrong'),
              style: const TextStyle(
                  fontSize: 13,
                  color: TpColors.muted,
                  height: kMyLineHeight)));
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(
              child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator()));
        }
        final docs = snapshot.data?.docs ?? const [];
        if (docs.isEmpty) {
          return _centered(Text(l10n('noApprovedAgents'),
              style: const TextStyle(
                  fontSize: 13,
                  color: TpColors.muted,
                  height: kMyLineHeight)));
        }
        return Column(
          children: docs.map((d) {
            final data = d.data();
            final name = (data['displayName'] as String?) ??
                (data['email'] as String?) ??
                d.id;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              elevation: 0,
              color: TpColors.card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: TpColors.border),
              ),
              child: ListTile(
                dense: true,
                leading: const CircleAvatar(
                  backgroundColor: TpColors.blueLight,
                  child: Icon(Icons.person, size: 20, color: TpColors.blue),
                ),
                title: Text(name,
                    style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        height: kMyLineHeight)),
                subtitle: data['email'] is String
                    ? Text(data['email'] as String,
                        style: const TextStyle(
                            fontSize: 12,
                            color: TpColors.muted,
                            height: kMyLineHeight))
                    : null,
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _applicationCard(
      AgentApplication app, ApplicationsService service) {
    return Card(
      key: ValueKey('application_${app.applicantId}'),
      margin: const EdgeInsets.only(bottom: 8),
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
            Text(app.name,
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: kMyLineHeight)),
            const SizedBox(height: 4),
            Text('${l10n('contact')}: ${app.contact}',
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.muted,
                    height: kMyLineHeight)),
            const SizedBox(height: 2),
            Text(
                '${l10n('currencies')}: ${app.currencies.join(', ')}',
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.muted,
                    height: kMyLineHeight)),
            const SizedBox(height: 2),
            Text(
                '${l10n('submitted')}: ${_formatDate(app.createdAt)}',
                style: const TextStyle(
                    fontSize: 12,
                    color: TpColors.muted,
                    height: kMyLineHeight)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: ElevatedButton(
                      key: ValueKey('approve_${app.applicantId}'),
                      onPressed: () =>
                          _decide(service, app, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: TpColors.green,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(l10n('approve'),
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              height: kMyLineHeight)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: OutlinedButton(
                      key: ValueKey('reject_${app.applicantId}'),
                      onPressed: () =>
                          _decide(service, app, false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: TpColors.red,
                        side: const BorderSide(color: TpColors.red),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(l10n('reject'),
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              height: kMyLineHeight)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _decide(
      ApplicationsService service, AgentApplication app, bool approved) async {
    try {
      await service.decideApplication(app.applicantId, approved);
      if (mounted) {
        setState(() => _lastDecision =
            '${l10n('decisionRecorded')}: ${app.name} — '
            '${approved ? l10n('approve') : l10n('reject')}');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n('somethingWentWrong'))),
        );
      }
    }
  }

  String _formatDate(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  Widget _accessDenied() {
    return _centered(Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.lock_outline, size: 32, color: TpColors.muted),
        const SizedBox(height: 8),
        Text(l10n('accessDenied'),
            style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: kMyLineHeight)),
        const SizedBox(height: 4),
        Text(l10n('accessDeniedSub'),
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 13,
                color: TpColors.muted,
                height: kMyLineHeight)),
      ],
    ));
  }

  Widget _centered(Widget child) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      child: Center(child: child),
    );
  }
}
