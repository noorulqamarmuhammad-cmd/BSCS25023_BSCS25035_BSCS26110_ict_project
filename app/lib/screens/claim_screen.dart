import 'package:flutter/material.dart';
import '../core/strings.dart';
import '../core/supa.dart';
import '../services/api.dart';
import '../widgets/common.dart';

/// Owner answers the finder's private questions. They only see the questions.
class ClaimScreen extends StatefulWidget {
  final String matchId;
  const ClaimScreen(this.matchId, {super.key});
  @override
  State<ClaimScreen> createState() => _ClaimScreenState();
}

class _ClaimScreenState extends State<ClaimScreen> {
  late Future<List<Map<String, dynamic>>> _f = Api.claimQuestions(widget.matchId);
  final Map<String, TextEditingController> _ctl = {};
  final _note = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    for (final c in _ctl.values) { c.dispose(); }
    _note.dispose();
    super.dispose();
  }

  Future<void> _send(List<Map<String, dynamic>> qs) async {
    setState(() => busy = true);
    try {
      final answers = [
        for (final q in qs) {'detail_id': q['detail_id'] as String, 'answer': _ctl[q['detail_id']]?.text.trim() ?? ''}
      ];
      final res = await Api.submitClaim(widget.matchId, answers, _note.text.trim().isEmpty ? null : _note.text.trim());
      if (!mounted) return;
      final status = res['status'] as String;
      String msg;
      if (status == 'pending') {
        msg = tr('claim_sent');
      } else if (status == 'flagged') {
        msg = tr('claim_flagged');
      } else if (status == 'blocked') {
        msg = tr('claim_flagged');
      } else {
        msg = '${tr('claim_rejected')}\n${tr('attempts_left')}: ${res['attempts_left']}';
      }
      await showDialog(
        context: context,
        builder: (d) => AlertDialog(
          icon: Icon(status == 'pending' ? Icons.check_circle : Icons.info, size: 40,
              color: status == 'pending' ? Colors.green : Colors.orange),
          content: Text(msg, textAlign: TextAlign.center),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('ok')))],
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showMsg(context, errText(e), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('claim_title'))),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _f,
          builder: (c, s) {
            if (s.connectionState != ConnectionState.done) return const LoadingBox();
            if (s.hasError) return ErrorBox(errText(s.error!), () => setState(() => _f = Api.claimQuestions(widget.matchId)));
            final qs = s.data!;
            return ListView(padding: const EdgeInsets.all(16), children: [
              if (qs.isEmpty) Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(tr('no_questions')))),
              for (final q in qs) Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: _ctl.putIfAbsent(q['detail_id'] as String, () => TextEditingController()),
                  decoration: InputDecoration(labelText: q['question'] as String),
                ),
              ),
              TextField(controller: _note, maxLines: 3, maxLength: 1000,
                  decoration: InputDecoration(labelText: tr('claim_note'), hintText: tr('claim_note_hint'))),
              const SizedBox(height: 8),
              const SafetyCard(),
              const SizedBox(height: 12),
              ElevatedButton(onPressed: busy ? null : () => _send(qs), child: Text(tr('send_claim'))),
            ]);
          },
        ),
      );
}
