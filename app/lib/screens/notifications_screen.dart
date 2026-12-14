import 'package:flutter/material.dart';
import '../core/strings.dart';
import '../core/supa.dart';
import '../services/api.dart';
import '../services/notification_service.dart';
import '../widgets/common.dart';
import 'chat_screen.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  Future<void> _open(BuildContext c, Map<String, dynamic> n) async {
    try {
      await Api.markRead(n['id'] as String);
      await NotificationService.refresh();
    } catch (_) {}
    if (n['type'] == 'message') {
      final cid = (n['data'] as Map?)?['claim_id'];
      if (cid is String && c.mounted) {
        Navigator.push(c, MaterialPageRoute(builder: (_) => ChatScreen(cid)));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('notifications')), actions: [
          TextButton(
            onPressed: () async {
              try {
                await Api.markAllRead();
                await NotificationService.refresh();
              } catch (e) {
                if (context.mounted) showMsg(context, errText(e), error: true);
              }
            },
            child: Text(tr('mark_read'), style: const TextStyle(color: Colors.white, fontSize: 12)),
          ),
        ]),
        body: ValueListenableBuilder<bool>(
          valueListenable: NotificationService.loaded,
          builder: (c, loaded, _) {
            if (!loaded) return const LoadingBox();
            return ValueListenableBuilder<List<Map<String, dynamic>>>(
              valueListenable: NotificationService.items,
              builder: (c, l, _) {
                if (l.isEmpty) return const EmptyBox();
                return RefreshIndicator(
                  onRefresh: () => NotificationService.refresh(),
                  child: ListView.separated(
                    itemCount: l.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final n = l[i];
                      final unread = n['read'] == false;
                      return ListTile(
                        tileColor: unread ? Colors.green.withOpacity(0.06) : Colors.white,
                        leading: Icon(unread ? Icons.notifications_active : Icons.notifications_none),
                        title: Text(n['title'] as String,
                            style: TextStyle(fontWeight: unread ? FontWeight.w700 : FontWeight.w400)),
                        subtitle: Text(n['body'] as String),
                        trailing: n['type'] == 'message' ? const Icon(Icons.chevron_right) : null,
                        onTap: () => _open(c, n),
                      );
                    },
                  ),
                );
              },
            );
          },
        ),
      );
}
