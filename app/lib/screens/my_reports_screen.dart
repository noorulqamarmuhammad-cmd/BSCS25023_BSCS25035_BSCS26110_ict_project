import 'package:flutter/material.dart';
import '../core/strings.dart';
import '../core/supa.dart';
import '../core/theme.dart';
import '../models/report.dart';
import '../services/api.dart';
import '../widgets/common.dart';
import 'chat_screen.dart';
import 'claim_screen.dart';
import 'item_detail_screen.dart';

class MyReportsScreen extends StatefulWidget {
  const MyReportsScreen({super.key});
  @override
  State<MyReportsScreen> createState() => _MyReportsScreenState();
}

class _MyReportsScreenState extends State<MyReportsScreen> {
  int _ver = 0;
  void reload() => setState(() => _ver++);

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 4,
        child: Scaffold(
          appBar: AppBar(
            title: Text(tr('my_reports')),
            actions: const [NotificationBell()],
            bottom: TabBar(
              isScrollable: true, labelColor: Colors.white, unselectedLabelColor: Colors.white70, indicatorColor: Colors.white,
              tabs: [Tab(text: tr('lost_tab')), Tab(text: tr('found_tab')), Tab(text: tr('matches')), Tab(text: tr('claims'))],
            ),
          ),
          body: TabBarView(children: [
            _ReportList(key: ValueKey('l$_ver'), type: 'lost', onChanged: reload),
            _ReportList(key: ValueKey('f$_ver'), type: 'found', onChanged: reload),
            _MatchList(key: ValueKey('m$_ver'), onChanged: reload),
            _FinderClaims(key: ValueKey('c$_ver'), onChanged: reload),
          ]),
        ),
      );
}

// ---------------------------------------------------------------- my reports
class _ReportList extends StatelessWidget {
  final String type;
  final VoidCallback onChanged;
  const _ReportList({super.key, required this.type, required this.onChanged});

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
        future: Api.myReports(type),
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) return const LoadingBox();
          if (s.hasError) return ErrorBox(errText(s.error!), onChanged);
          final list = s.data!.map(Report.fromJson).toList();
          if (list.isEmpty) return const EmptyBox();
          return RefreshIndicator(
            onRefresh: () async => onChanged(),
            child: ListView.separated(
              padding: const EdgeInsets.all(12), itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final r = list[i];
                final open = r.status == 'open' || r.status == 'matched';
                return Column(children: [
                  ReportCard(r, onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => ItemDetailScreen(r)))),
                  if (open)
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      TextButton.icon(
                        icon: const Icon(Icons.refresh, size: 18), label: Text(tr('rematch')),
                        onPressed: () async {
                          try {
                            final n = await Api.rematch(r.id);
                            if (c.mounted) showMsg(c, '$n');
                            onChanged();
                          } catch (e) { if (c.mounted) showMsg(c, errText(e), error: true); }
                        }),
                      TextButton.icon(
                        icon: const Icon(Icons.close, size: 18), label: Text(tr('close_report')),
                        onPressed: () async {
                          try { await Api.closeReport(r.id); onChanged(); }
                          catch (e) { if (c.mounted) showMsg(c, errText(e), error: true); }
                        }),
                    ]),
                ]);
              },
            ),
          );
        },
      );
}

// ---------------------------------------------------------------- matches
class _MatchList extends StatelessWidget {
  final VoidCallback onChanged;
  const _MatchList({super.key, required this.onChanged});

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
        future: Api.myMatches(),
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) return const LoadingBox();
          if (s.hasError) return ErrorBox(errText(s.error!), onChanged);
          final list = s.data!;
          if (list.isEmpty) return const EmptyBox();
          return RefreshIndicator(
            onRefresh: () async => onChanged(),
            child: ListView.separated(
              padding: const EdgeInsets.all(12), itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) => _MatchCard(list[i], onChanged),
            ),
          );
        },
      );
}

class _MatchCard extends StatelessWidget {
  final Map<String, dynamic> m;
  final VoidCallback onChanged;
  const _MatchCard(this.m, this.onChanged);

  Future<void> _run(BuildContext c, Future<void> Function() fn) async {
    try { await fn(); onChanged(); }
    catch (e) { if (c.mounted) showMsg(c, errText(e), error: true); }
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = m['my_role'] == 'owner';
    final other = m['other_report'] == null ? null : Report.fromJson(Map<String, dynamic>.from(m['other_report'] as Map));
    final mine = Map<String, dynamic>.from(m['my_report'] as Map);
    final claim = m['claim'] == null ? null : Map<String, dynamic>.from(m['claim'] as Map);
    final status = m['status'] as String;
    final score = (m['score'] as num).toDouble();
    final reasons = ((m['reasons'] as Map?)?['messages'] as List?)?.cast<String>() ?? const <String>[];
    final claimStatus = claim?['status'] as String?;
    final handover = claim?['handover_status'] as String?;
    final strong = status == 'strong';

    final actions = <Widget>[];
    if (isOwner) {
      if (status == 'returned' || claimStatus == 'completed') {
        // done
      } else if (claimStatus == 'approved') {
        if (handover == 'finder_confirmed') {
          actions.add(ElevatedButton(
              onPressed: () => _run(context, () async {
                    await Api.claimantConfirm(claim!['claim_id'] as String);
                    if (context.mounted) showMsg(context, tr('returned_msg'));
                  }),
              child: Text(tr('confirm_received'))));
        } else {
          actions.add(ElevatedButton(
              onPressed: () async {
                try {
                  final code = await Api.requestHandoverCode(claim!['claim_id'] as String);
                  if (!context.mounted) return;
                  await showDialog(context: context, builder: (d) => AlertDialog(
                    title: Text(tr('your_code')),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      SelectableText(code, style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: 6)),
                      const SizedBox(height: 10), Text(tr('code_help')),
                    ]),
                    actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('ok')))],
                  ));
                  onChanged();
                } catch (e) { if (context.mounted) showMsg(context, errText(e), error: true); }
              },
              child: Text(tr('get_code'))));
        }
      } else if (claimStatus == 'needs_more_info') {
        actions.add(ElevatedButton(
            onPressed: () async {
              final ctl = TextEditingController();
              final note = await showDialog<String>(context: context, builder: (d) => AlertDialog(
                title: Text(tr('add_info')),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  if ((claim?['finder_note'] ?? '').toString().isNotEmpty) Text('“${claim!['finder_note']}”'),
                  TextField(controller: ctl, maxLines: 3),
                ]),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('cancel'))),
                  TextButton(onPressed: () => Navigator.pop(d, ctl.text), child: Text(tr('send'))),
                ],
              ));
              if (note != null && note.trim().length >= 5 && context.mounted) {
                _run(context, () => Api.addClaimInfo(claim!['claim_id'] as String, note));
              }
            },
            child: Text(tr('add_info'))));
      } else if (claimStatus == 'pending') {
        actions.add(Text(tr('waiting_finder'), style: TextStyle(color: Colors.orange.shade800)));
        actions.add(TextButton(onPressed: () => _run(context, () => Api.cancelClaim(claim!['claim_id'] as String)), child: Text(tr('cancel'))));
      } else if (claimStatus != 'flagged') {
        actions.add(ElevatedButton(
            onPressed: () async {
              final r = await Navigator.push(context, MaterialPageRoute(builder: (_) => ClaimScreen(m['match_id'] as String)));
              if (r == true) onChanged();
            },
            child: Text(tr('claim_this'))));
        actions.add(TextButton(onPressed: () => _run(context, () => Api.rejectMatch(m['match_id'] as String)), child: Text(tr('not_mine'))));
      }
    } else {
      if (claimStatus == null) actions.add(TextButton(
          onPressed: () => _run(context, () => Api.rejectMatch(m['match_id'] as String)), child: Text(tr('not_mine'))));
      if (claimStatus == 'pending' || claimStatus == 'needs_more_info') {
        actions.add(Text('→ ${tr('claims')}', style: TextStyle(color: kGreen, fontWeight: FontWeight.w700)));
      }
    }

    if (claim != null && (claimStatus == 'approved' || claimStatus == 'completed')) {
      actions.add(OutlinedButton.icon(
        icon: const Icon(Icons.chat_bubble_outline, size: 18),
        label: Text(isOwner ? tr('chat_finder') : tr('chat_owner')),
        onPressed: () => Navigator.push(context, MaterialPageRoute(
            builder: (_) => ChatScreen(claim['claim_id'] as String,
                title: isOwner ? tr('chat_finder') : tr('chat_owner')))),
      ));
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            StatusChip(status == 'returned' ? tr('returned') : status == 'verification_required'
                ? tr('verification_required') : (strong ? tr('match_strong') : tr('match_possible')),
                strong ? kGreen : Colors.orange.shade800),
            const Spacer(),
            Text('${(score * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          ]),
          const SizedBox(height: 8),
          Text(isOwner ? tr('owner_role') : tr('finder_role'), style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
          Text('${mine['item_name']}  (${mine['report_code']})', style: const TextStyle(fontWeight: FontWeight.w700)),
          const Divider(),
          if (other != null)
            ReportCard(other, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ItemDetailScreen(other)))),
          const SizedBox(height: 8),
          Text(tr('why_match'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          for (final r in reasons) Text('✓ $r', style: const TextStyle(fontSize: 13)),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
          ],
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- finder inbox
class _FinderClaims extends StatelessWidget {
  final VoidCallback onChanged;
  const _FinderClaims({super.key, required this.onChanged});

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
        future: Api.claimsForFinder(),
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) return const LoadingBox();
          if (s.hasError) return ErrorBox(errText(s.error!), onChanged);
          final list = s.data!;
          if (list.isEmpty) return const EmptyBox();
          return RefreshIndicator(
            onRefresh: () async => onChanged(),
            child: ListView.separated(
              padding: const EdgeInsets.all(12), itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) => _ClaimCard(list[i], onChanged),
            ),
          );
        },
      );
}

class _ClaimCard extends StatefulWidget {
  final Map<String, dynamic> c;
  final VoidCallback onChanged;
  const _ClaimCard(this.c, this.onChanged);
  @override
  State<_ClaimCard> createState() => _ClaimCardState();
}

class _ClaimCardState extends State<_ClaimCard> {
  final _code = TextEditingController();
  @override
  void dispose() { _code.dispose(); super.dispose(); }

  Future<void> _run(Future<void> Function() fn) async {
    try { await fn(); widget.onChanged(); }
    catch (e) { if (mounted) showMsg(context, errText(e), error: true); }
  }

  Future<String?> _askNote(String title) async {
    final ctl = TextEditingController();
    return showDialog<String>(context: context, builder: (d) => AlertDialog(
      title: Text(title), content: TextField(controller: ctl, maxLines: 2),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('cancel'))),
        TextButton(onPressed: () => Navigator.pop(d, ctl.text), child: Text(tr('send'))),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final status = c['status'] as String;
    final answers = (c['answers'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final id = c['claim_id'] as String;
    final handover = c['handover_status'] as String?;
    final canDecide = status == 'pending' || status == 'needs_more_info';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${c['item_name']}  (${c['report_code']})', style: const TextStyle(fontWeight: FontWeight.w700))),
            StatusChip(status, status == 'approved' || status == 'completed' ? kGreen : (status == 'flagged' ? Colors.red : Colors.orange.shade800)),
          ]),
          Text('${tr('claimant')}: ${c['claimant_name']}', style: TextStyle(color: Colors.grey.shade700)),
          if (c['risk_flag'] == true)
            Padding(padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  const Icon(Icons.warning_amber, color: Colors.orange, size: 18), const SizedBox(width: 6),
                  Expanded(child: Text('${tr('risk')}: ${c['risk_reason'] ?? ''}', style: const TextStyle(fontSize: 12))),
                ])),
          if ((c['note'] ?? '').toString().isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text('“${c['note']}”')),
          const Divider(),
          for (final a in answers) Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a['question'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('${tr('their_answer')}: ${a['claimant_answer']}'),
              if (a['kind'] == 'review') Text('${tr('your_answer')}: ${a['expected']}', style: TextStyle(color: kGreen))
              else Text(a['auto_result'] == 'correct' ? '✓ ${tr('auto_correct')}' : '✗ ${tr('auto_incorrect')}',
                  style: TextStyle(color: a['auto_result'] == 'correct' ? Colors.green.shade700 : Colors.red)),
            ]),
          ),
          if (canDecide)
            Wrap(spacing: 8, children: [
              ElevatedButton(onPressed: () => _run(() => Api.decideClaim(id, 'approve')), child: Text(tr('approve'))),
              OutlinedButton(onPressed: () async {
                final n = await _askNote(tr('ask_more'));
                if (n != null && n.trim().isNotEmpty) _run(() => Api.decideClaim(id, 'request_info', n.trim()));
              }, child: Text(tr('ask_more'))),
              OutlinedButton(onPressed: () => _run(() => Api.decideClaim(id, 'reject')), child: Text(tr('reject'))),
            ]),
          if (status == 'approved' && handover != 'finder_confirmed') ...[
            Text(tr('enter_code'), style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: TextField(controller: _code, keyboardType: TextInputType.number, maxLength: 6,
                  decoration: InputDecoration(labelText: tr('type_code'), counterText: ''))),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () async {
                  try {
                    final r = await Api.finderConfirm(id, _code.text.trim());
                    if (!mounted) return;
                    if (r['ok'] == true) { showMsg(context, 'OK ✓'); widget.onChanged(); }
                    else { showMsg(context, '${r['reason']}', error: true); }
                  } catch (e) { if (mounted) showMsg(context, errText(e), error: true); }
                },
                child: Text(tr('confirm_code'))),
            ]),
          ],
          if (handover == 'finder_confirmed') Text('✓ ${tr('confirm_code')}'),
          if (status == 'approved' || status == 'completed')
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.chat_bubble_outline, size: 18),
                label: Text(tr('chat_owner')),
                onPressed: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => ChatScreen(id, title: tr('chat_owner')))),
              ),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              icon: const Icon(Icons.flag_outlined, size: 18), label: Text(tr('report_abuse')),
              onPressed: () => _run(() => Api.reportAbuse(claimId: id, reason: 'suspicious')),
            ),
          ),
        ]),
      ),
    );
  }
}
