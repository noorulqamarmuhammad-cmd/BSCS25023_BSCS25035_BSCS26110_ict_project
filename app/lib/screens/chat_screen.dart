import 'package:flutter/material.dart';
import '../core/strings.dart';
import '../core/supa.dart';
import '../core/theme.dart';
import '../services/api.dart';
import '../services/notification_service.dart';
import '../widgets/common.dart';

/// Private chat between the finder and the owner. It opens after the finder
/// approves the claim. Names, phone numbers and emails are never shown; a person
/// can choose to send their own number inside the chat.
class ChatScreen extends StatefulWidget {
  final String claimId;
  final String title;
  const ChatScreen(this.claimId, {super.key, this.title = ''});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _text = TextEditingController();
  late Stream<List<Map<String, dynamic>>> _stream;
  bool? _open; // null = still checking
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _stream = Api.messages(widget.claimId);
    Api.claimStatus(widget.claimId).then((s) {
      if (mounted) setState(() => _open = s == 'approved');
    }).catchError((_) {});
    Api.markChatRead(widget.claimId).then((_) => NotificationService.refresh()).catchError((_) {});
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send([String? override]) async {
    final t = (override ?? _text.text).trim();
    if (t.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await Api.sendMessage(widget.claimId, t);
      if (override == null) _text.clear();
      if (mounted) setState(() => _stream = Api.messages(widget.claimId));
    } catch (e) {
      if (mounted) showMsg(context, errText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sharePhone() async {
    String phone = '';
    try {
      final p = await Api.myProfile();
      phone = (p?['phone'] ?? '').toString();
    } catch (_) {}
    if (!mounted) return;
    if (phone.isEmpty) {
      showMsg(context, tr('add_phone_first'), error: true);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('share_phone')),
        content: Text('${tr('share_phone_confirm')}\n\n$phone'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('cancel'))),
          TextButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('send'))),
        ],
      ),
    );
    if (ok == true) _send('${tr('my_phone')}: $phone');
  }

  String _hm(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title.isEmpty ? tr('chat') : widget.title)),
        body: Column(children: [
          Container(
            width: double.infinity,
            color: const Color(0xFFFFF8E1),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(children: [
              const Icon(Icons.shield_outlined, size: 18, color: Colors.orange),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('chat_safety'), style: const TextStyle(fontSize: 12))),
            ]),
          ),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _stream,
              builder: (c, s) {
                if (s.hasError) {
                  return ErrorBox(errText(s.error!), () => setState(() => _stream = Api.messages(widget.claimId)));
                }
                if (!s.hasData) return const LoadingBox();
                final msgs = s.data!.reversed.toList();
                if (msgs.isEmpty) return EmptyBox(tr('chat_empty'));
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: msgs.length,
                  itemBuilder: (_, i) {
                    final m = msgs[i];
                    final mine = m['sender_id'] == myId;
                    final t = DateTime.tryParse((m['created_at'] ?? '').toString())?.toLocal();
                    return Align(
                      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
                        decoration: BoxDecoration(
                          color: mine ? kGreen : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: mine ? null : Border.all(color: Colors.grey.shade300),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          SelectableText(m['body'] as String, style: TextStyle(color: mine ? Colors.white : Colors.black87)),
                          if (t != null)
                            Text(_hm(t), style: TextStyle(fontSize: 10, color: mine ? Colors.white70 : Colors.grey.shade600)),
                        ]),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (_open == false)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(tr('chat_closed'), textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade700)),
            )
          else
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: Row(children: [
                  IconButton(icon: const Icon(Icons.phone_outlined), tooltip: tr('share_phone'), onPressed: _sharePhone),
                  Expanded(
                    child: TextField(
                      controller: _text, minLines: 1, maxLines: 4, maxLength: 500,
                      textInputAction: TextInputAction.send, onSubmitted: (_) => _send(),
                      decoration: InputDecoration(hintText: tr('type_message'), counterText: ''),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: kGreen),
                    icon: const Icon(Icons.send, color: Colors.white),
                    onPressed: _busy ? null : () => _send(),
                  ),
                ]),
              ),
            ),
        ]),
      );
}
