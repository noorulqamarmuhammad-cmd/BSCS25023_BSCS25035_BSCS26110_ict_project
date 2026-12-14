import 'package:flutter/material.dart';
import '../core/strings.dart';
import '../core/supa.dart';
import '../services/api.dart';
import '../widgets/common.dart';

/// Admin sees statistics, users, reports, flagged claims and abuse reports.
/// Admins can NOT read private answers: Row Level Security blocks those tables.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});
  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  int _ver = 0;
  void reload() => setState(() => _ver++);

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 5,
        child: Scaffold(
          appBar: AppBar(
            title: Text(tr('admin_panel')),
            bottom: TabBar(isScrollable: true, labelColor: Colors.white, unselectedLabelColor: Colors.white70,
                indicatorColor: Colors.white, tabs: [
              Tab(text: tr('stats')), Tab(text: tr('users')), Tab(text: tr('reports_tab')),
              Tab(text: tr('disputes')), Tab(text: tr('abuse')),
            ]),
          ),
          body: TabBarView(key: ValueKey(_ver), children: [
            _Stats(onRetry: reload), _Users(reload), _Reports(reload), _Disputes(reload), _Abuse(reload),
          ]),
        ),
      );
}

Widget _futureList<T>(Future<List<T>> f, VoidCallback retry, Widget Function(T) row) =>
    FutureBuilder<List<T>>(
      future: f,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) return const LoadingBox();
        if (s.hasError) return ErrorBox(errText(s.error!), retry);
        if (s.data!.isEmpty) return const EmptyBox();
        return ListView.separated(
          padding: const EdgeInsets.all(12), itemCount: s.data!.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8), itemBuilder: (_, i) => row(s.data![i]));
      },
    );

class _Stats extends StatelessWidget {
  final VoidCallback onRetry;
  const _Stats({required this.onRetry});
  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
        future: Api.adminStats(),
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) return const LoadingBox();
          if (s.hasError) return ErrorBox(errText(s.error!), onRetry);
          final d = s.data!;
          const labels = {
            'users': 'Users', 'lost_reports': 'Lost reports', 'found_reports': 'Found reports',
            'open_reports': 'Open reports', 'matches': 'Matches', 'strong_matches': 'Strong matches',
            'claims_pending': 'Claims pending', 'claims_flagged': 'Claims flagged',
            'returned': 'Items returned', 'fraud_open': 'Open abuse reports',
          };
          return GridView.count(
            crossAxisCount: 2, padding: const EdgeInsets.all(12), mainAxisSpacing: 10, crossAxisSpacing: 10,
            childAspectRatio: 1.7,
            children: [
              for (final e in labels.entries)
                Card(child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('${d[e.key]}', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                  Text(e.value, style: TextStyle(color: Colors.grey.shade700)),
                ]))),
            ],
          );
        },
      );
}

class _Users extends StatelessWidget {
  final VoidCallback reload;
  const _Users(this.reload);
  @override
  Widget build(BuildContext context) => _futureList<Map<String, dynamic>>(Api.adminUsers(), reload, (u) {
        final suspended = u['account_status'] == 'suspended';
        final admin = u['role'] == 'admin';
        return Card(
          child: ListTile(
            title: Text('${u['full_name']}${admin ? '  (admin)' : ''}'),
            subtitle: Text('${u['city'] ?? ''}  ·  ${u['account_status']}'),
            trailing: admin || u['id'] == myId ? null : TextButton(
              onPressed: () async {
                try { await Api.adminSetStatus(u['id'] as String, suspended ? 'active' : 'suspended'); reload(); }
                catch (e) { if (context.mounted) showMsg(context, errText(e), error: true); }
              },
              child: Text(suspended ? tr('activate') : tr('suspend')),
            ),
          ),
        );
      });
}

class _Reports extends StatelessWidget {
  final VoidCallback reload;
  const _Reports(this.reload);
  @override
  Widget build(BuildContext context) => _futureList<Map<String, dynamic>>(Api.adminReports(), reload, (r) {
        final removed = r['status'] == 'removed';
        return Card(
          child: ListTile(
            title: Text('${r['item_name']}  (${r['report_code']})'),
            subtitle: Text('${r['type']}  ·  ${r['city']}  ·  ${r['status']}'),
            trailing: removed ? null : IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.red), tooltip: tr('remove'),
              onPressed: () async {
                try { await Api.adminRemoveReport(r['id'] as String); reload(); }
                catch (e) { if (context.mounted) showMsg(context, errText(e), error: true); }
              },
            ),
          ),
        );
      });
}

class _Disputes extends StatelessWidget {
  final VoidCallback reload;
  const _Disputes(this.reload);
  @override
  Widget build(BuildContext context) => _futureList<Map<String, dynamic>>(Api.adminFlaggedClaims(), reload, (c) => Card(
        child: ListTile(
          title: Text('Claim ${(c['id'] as String).substring(0, 8)}'),
          subtitle: Text('${c['risk_reason'] ?? 'Flagged'}'),
          trailing: Wrap(children: [
            TextButton(onPressed: () async {
              try { await Api.adminResolveClaim(c['id'] as String, 'dismiss'); reload(); }
              catch (e) { if (context.mounted) showMsg(context, errText(e), error: true); }
            }, child: Text(tr('dismiss'))),
            TextButton(onPressed: () async {
              try { await Api.adminResolveClaim(c['id'] as String, 'reject'); reload(); }
              catch (e) { if (context.mounted) showMsg(context, errText(e), error: true); }
            }, child: Text(tr('reject'))),
          ]),
        ),
      ));
}

class _Abuse extends StatelessWidget {
  final VoidCallback reload;
  const _Abuse(this.reload);
  @override
  Widget build(BuildContext context) => _futureList<Map<String, dynamic>>(Api.adminFraud(), reload, (f) => Card(
        child: ListTile(
          title: Text('${f['reason']}'),
          subtitle: Text('${f['details'] ?? ''}'),
          trailing: TextButton(onPressed: () async {
            try { await Api.adminReviewFraud(f['id'] as String, 'reviewed'); reload(); }
            catch (e) { if (context.mounted) showMsg(context, errText(e), error: true); }
          }, child: Text(tr('mark_reviewed'))),
        ),
      ));
}
