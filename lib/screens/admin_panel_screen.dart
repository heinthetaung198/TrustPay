import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../language_scope.dart';
import '../name_screening.dart';
import '../services/admin_queues_service.dart';
import '../services/applications_service.dart';
import '../services/auth_service.dart';
import '../services/orders_service.dart';
import '../services/support_service.dart';
import '../services/verified_service.dart';
import '../services/stream_limits.dart';
import '../widgets.dart';
import 'boost_chat_screen.dart';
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
  final Set<String> _markBusy = {};

  /// Fallback when no provider is registered (isolated tests
  /// inject a fake via Provider; production registers the
  /// real service in main.dart).
  late final AdminQueuesService _fallbackQueues =
      FirestoreAdminQueuesService();

  AdminQueuesService get _queues =>
      context.watch<AdminQueuesService?>() ?? _fallbackQueues;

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
          .limit(kApprovedAgentsLimit)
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
        BoostChatsSection(
          l10n: l10n,
          onLanguageChanged: widget.onLanguageChanged ?? (_) {},
        ),
        _supportQueue(),
        _reportsQueue(),
        _orderFlagsQueue(),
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

  /// Listing reports queue (re-audit: reports were write-only).
  /// Open reports only; resolving writes status/resolvedAt/
  /// resolvedBy and the card leaves the queue via the stream.
  Widget _supportQueue() {
    final svc = context.watch<SupportService?>() ?? FirestoreSupportService();
    return StreamBuilder<List<SupportMessage>>(
      stream: svc.watchAll(),
      builder: (context, snapshot) {
        final open = (snapshot.data ?? const <SupportMessage>[])
            .where((m) => m.isOpen)
            .toList();
        final title = SectionTitle(
          l10n('supportQueue'),
          badgeCount: open.length,
        );
        if (snapshot.hasError) {
          return Column(
            children: [
              title,
              _centered(
                Text(
                  l10n('somethingWentWrong'),
                  key: const ValueKey('supportQueueError'),
                  style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.red,
                    height: kMyLineHeight,
                  ),
                ),
              ),
            ],
          );
        }
        if (open.isEmpty) {
          return Column(
            children: [
              title,
              _centered(
                Text(
                  l10n('noSupportQueue'),
                  key: const ValueKey('noSupportQueue'),
                  style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.muted,
                    height: kMyLineHeight,
                  ),
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            title,
            ...open.map(
              (m) => Card(
                key: ValueKey('supportMsg_${m.id}'),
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
                      Text(
                        '${m.category} · ${m.userName} ${m.userEmail}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: TpColors.muted,
                          height: kMyLineHeight,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        m.message,
                        style: const TextStyle(
                          fontSize: 13,
                          height: kMyLineHeight,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 38,
                        child: OutlinedButton.icon(
                          key: ValueKey('supportResolve_${m.id}'),
                          onPressed: () async {
                            final uid = context.read<AuthService?>()?.uid ?? '';
                            final messenger = ScaffoldMessenger.of(context);
                            final resolvedText = l10n('supportResolved');
                            final errorText = l10n('somethingWentWrong');
                            try {
                              await svc.markResolved(m.id, adminUid: uid);
                              messenger.showSnackBar(
                                SnackBar(content: Text(resolvedText)),
                              );
                            } catch (_) {
                              messenger.showSnackBar(
                                SnackBar(content: Text(errorText)),
                              );
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: TpColors.green,
                            side: const BorderSide(color: TpColors.green),
                          ),
                          icon: const Icon(
                            Icons.check_circle_outline,
                            size: 16,
                          ),
                          label: Text(
                            l10n('markResolved'),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              height: kMyLineHeight,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _reportsQueue() {
    final queues = _queues;
    return StreamBuilder<List<ListingReport>>(
      stream: queues.watchReports(),
      builder: (context, snapshot) {
        final open = (snapshot.data ?? const <ListingReport>[])
            .where((r) => r.isOpen)
            .toList();
        final title =
            SectionTitle(l10n('reportsQueue'), badgeCount: open.length);
        if (snapshot.hasError) {
          return Column(children: [
            title,
            _centered(Text(l10n('somethingWentWrong'),
                key: const ValueKey('reportsError'),
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.red,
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
        if (open.isEmpty) {
          return Column(children: [
            title,
            _centered(Text(l10n('noReports'),
                key: const ValueKey('noReports'),
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.muted,
                    height: kMyLineHeight))),
          ]);
        }
        return Column(
          children: [
            title,
            ...open.map((r) => _reportCard(r, queues)),
          ],
        );
      },
    );
  }

  Widget _reportCard(ListingReport report, AdminQueuesService queues) {
    return Card(
      key: ValueKey('report_${report.id}'),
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
            Row(
              children: [
                const Icon(Icons.flag_outlined,
                    size: 16, color: TpColors.red),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                      '${l10n('listingIdLabel')}: ${report.listingId}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
                '${l10n('reason')}: '
                '${report.reason.trim().isEmpty ? l10n('noReasonGiven') : report.reason.trim()}',
                style: const TextStyle(
                    fontSize: 13, height: kMyLineHeight)),
            const SizedBox(height: 2),
            Text(
                '${l10n('reporter')}: ${report.reporterId}'
                '${report.createdAt == null ? '' : ' · ${_formatDateTime(report.createdAt!)}'}',
                style: const TextStyle(
                    fontSize: 12,
                    color: TpColors.muted,
                    height: kMyLineHeight)),
            const SizedBox(height: 8),
            SizedBox(
              height: 38,
              child: OutlinedButton.icon(
                key: ValueKey('reportResolve_${report.id}'),
                onPressed: () => _resolveReport(queues, report),
                style: OutlinedButton.styleFrom(
                  foregroundColor: TpColors.green,
                  side: const BorderSide(color: TpColors.green),
                ),
                icon: const Icon(Icons.check_circle_outline, size: 16),
                label: Text(l10n('markResolved'),
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: kMyLineHeight)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _resolveReport(
      AdminQueuesService queues, ListingReport report) async {
    final uid = context.read<AuthService?>()?.uid ?? '';
    try {
      await queues.markReportResolved(report.id, adminUid: uid);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n('reportResolved'))));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n('somethingWentWrong'))));
      }
    }
  }

  /// Order flags queue (re-audit: orderFlags were write-only).
  /// Unacknowledged only; tap a card to open that order's
  /// escrow chat, acknowledge to clear it from the queue.
  Widget _orderFlagsQueue() {
    final queues = _queues;
    return StreamBuilder<List<OrderFlag>>(
      stream: queues.watchOrderFlags(),
      builder: (context, snapshot) {
        final open = (snapshot.data ?? const <OrderFlag>[])
            .where((f) => f.isOpen)
            .toList();
        final title = SectionTitle(l10n('orderFlagsQueue'),
            badgeCount: open.length);
        if (snapshot.hasError) {
          return Column(children: [
            title,
            _centered(Text(l10n('somethingWentWrong'),
                key: const ValueKey('orderFlagsError'),
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.red,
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
        if (open.isEmpty) {
          return Column(children: [
            title,
            _centered(Text(l10n('noOrderFlags'),
                key: const ValueKey('noOrderFlags'),
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.muted,
                    height: kMyLineHeight))),
          ]);
        }
        return Column(
          children: [
            title,
            ...open.map((f) => _orderFlagCard(f, queues)),
          ],
        );
      },
    );
  }

  Widget _orderFlagCard(OrderFlag flag, AdminQueuesService queues) {
    return Card(
      key: ValueKey('orderFlag_${flag.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: InkWell(
        key: ValueKey('orderFlagOpen_${flag.id}'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openFlaggedOrder(flag),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.warning_amber_outlined,
                      size: 16, color: TpColors.gold),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                        '${l10n('orderIdLabel')}: ${flag.orderId}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            height: kMyLineHeight)),
                  ),
                  Text(l10n('openOrder'),
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: TpColors.blue,
                          height: kMyLineHeight)),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                  flag.reasons.isEmpty
                      ? l10n('noReasonGiven')
                      : flag.reasons.join(' · '),
                  style: const TextStyle(
                      fontSize: 13, height: kMyLineHeight)),
              if (flag.createdAt != null) ...[
                const SizedBox(height: 2),
                Text(_formatDateTime(flag.createdAt!),
                    style: const TextStyle(
                        fontSize: 12,
                        color: TpColors.muted,
                        height: kMyLineHeight)),
              ],
              const SizedBox(height: 8),
              SizedBox(
                height: 38,
                child: OutlinedButton.icon(
                  key: ValueKey('flagAck_${flag.id}'),
                  onPressed: () => _acknowledgeFlag(queues, flag),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: TpColors.green,
                    side: const BorderSide(color: TpColors.green),
                  ),
                  icon: const Icon(Icons.done_all_outlined, size: 16),
                  label: Text(l10n('acknowledge'),
                      style: const TextStyle(
                          fontSize: 13,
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

  Future<void> _acknowledgeFlag(
      AdminQueuesService queues, OrderFlag flag) async {
    final uid = context.read<AuthService?>()?.uid ?? '';
    try {
      await queues.acknowledgeOrderFlag(flag.id, adminUid: uid);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n('flagAcknowledged'))));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n('somethingWentWrong'))));
      }
    }
  }

  /// Tap a flag: fetch the order and open its escrow chat.
  /// A missing/failed fetch says so — never a dead tap.
  Future<void> _openFlaggedOrder(OrderFlag flag) async {
    final orders = context.read<OrdersService?>();
    Order? order;
    try {
      order = orders == null
          ? null
          : await orders.watchOrder(flag.orderId).first;
    } catch (_) {
      order = null;
    }
    if (!mounted) return;
    if (order == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n('somethingWentWrong'))));
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PushedEscrowScreen(
          l10n: l10n,
          order: order!,
          orderId: order.id.isEmpty ? flag.orderId : order.id,
          myanmar: l10n.my,
          onLanguageChanged: widget.onLanguageChanged ?? (_) {},
        ),
      ),
    );
  }

  String _formatDateTime(DateTime date) =>
      '${_formatDate(date)} '
      '${date.hour.toString().padLeft(2, '0')}:'
      '${date.minute.toString().padLeft(2, '0')}';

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
            // Never the email as the name (re-audit H4); the
            // email stays as the admin-only subtitle below.
            final name = safeDisplayName(
                data['displayName'] as String?,
                fallback: l10n('trustPayUser'));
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
                title: NameWithGreenMark(
                  name: name,
                  verified: data['verified'] == true,
                  l10n: l10n,
                  style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      height: kMyLineHeight),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (data['email'] is String)
                      Text(data['email'] as String,
                          style: const TextStyle(
                              fontSize: 12,
                              color: TpColors.muted,
                              height: kMyLineHeight)),
                    GreenMarkToggle(
                      l10n: l10n,
                      verified: data['verified'] == true,
                      onChanged: _markBusy.contains(d.id)
                          ? null
                          : (v) => _setGreenMark(d.id, v),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Future<void> _setGreenMark(String uid, bool verified) async {
    setState(() => _markBusy.add(uid));
    try {
      final svc = context.read<VerifiedService?>() ??
          FirestoreVerifiedService();
      await svc.setVerified(uid, verified);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(l10n(
                verified ? 'greenMarkGranted' : 'greenMarkRemoved'))));
      }
    } catch (e) {
      if (mounted) {
        final code = e is FirebaseException ? ' (${e.code})' : '';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('${l10n('somethingWentWrong')}$code')));
      }
    } finally {
      if (mounted) setState(() => _markBusy.remove(uid));
    }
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
