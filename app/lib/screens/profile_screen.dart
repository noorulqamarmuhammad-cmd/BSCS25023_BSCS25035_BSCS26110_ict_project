import 'package:flutter/material.dart';
import '../core/constants.dart';
import '../core/strings.dart';
import '../core/supa.dart';
import '../services/api.dart';
import '../services/notification_service.dart';
import '../widgets/common.dart';
import 'admin_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late Future<Map<String, dynamic>?> _f = Api.myProfile();

  Future<void> _edit(Map<String, dynamic> p) async {
    final name = TextEditingController(text: p['full_name'] as String? ?? '');
    final phone = TextEditingController(text: p['phone'] as String? ?? '');
    String? city = p['city'] as String?;
    if (cityByName(city) == null) city = null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(tr('edit_profile')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: InputDecoration(labelText: tr('full_name'))),
              const SizedBox(height: 10),
              CityDropdown(value: city, onChanged: (v) => set(() => city = v)),
              const SizedBox(height: 10),
              TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('phone'))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('cancel'))),
            TextButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('save'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final ph = phone.text.trim();
    if (ph.isNotEmpty && !phoneRegex.hasMatch(ph)) {
      if (mounted) showMsg(context, 'e.g. 03001234567', error: true);
      return;
    }
    try {
      final c = cityByName(city);
      await Api.updateProfile({
        'full_name': name.text.trim(), 'phone': ph.isEmpty ? null : ph,
        if (c != null) 'city': c.name, if (c != null) 'province': c.province,
      });
      setState(() => _f = Api.myProfile());
    } catch (e) {
      if (mounted) showMsg(context, errText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('profile')), actions: const [NotificationBell()]),
        body: FutureBuilder<Map<String, dynamic>?>(
          future: _f,
          builder: (c, s) {
            if (s.connectionState != ConnectionState.done) return const LoadingBox();
            if (s.hasError) return ErrorBox(errText(s.error!), () => setState(() => _f = Api.myProfile()));
            final p = s.data ?? {};
            final isAdmin = p['role'] == 'admin';
            return ListView(padding: const EdgeInsets.all(16), children: [
              Card(
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.person)),
                  title: Text((p['full_name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${supa.auth.currentUser?.email ?? ''}\n${p['city'] ?? ''}, ${p['province'] ?? ''}'),
                  isThreeLine: true,
                  trailing: IconButton(icon: const Icon(Icons.edit), onPressed: () => _edit(p)),
                ),
              ),
              if (p['account_status'] == 'suspended')
                Padding(padding: const EdgeInsets.only(top: 8),
                    child: Text(errText('account_suspended'), style: const TextStyle(color: Colors.red))),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('language'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'en', label: Text('English')),
                        ButtonSegment(value: 'ur', label: Text('اردو')),
                      ],
                      selected: {appLocale.value.languageCode},
                      onSelectionChanged: (v) => setLocale(v.first),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 12),
              const _NotifSettings(),
              if (isAdmin) ...[
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  icon: const Icon(Icons.admin_panel_settings), label: Text(tr('admin_panel')),
                  onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const AdminScreen())),
                ),
              ],
              const SizedBox(height: 12),
              const SafetyCard(),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.logout), label: Text(tr('logout')),
                onPressed: () async { await Api.signOut(); },
              ),
            ]);
          },
        ),
      );
}

/// Phone alerts switch. Asks Android for the notification permission when turned on.
class _NotifSettings extends StatefulWidget {
  const _NotifSettings();
  @override
  State<_NotifSettings> createState() => _NotifSettingsState();
}

class _NotifSettingsState extends State<_NotifSettings> {
  bool granted = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final g = await LocalNotifier.permissionGranted();
    if (mounted) setState(() => granted = g);
  }

  Future<void> _toggle(bool v) async {
    if (v) {
      var ok = await LocalNotifier.permissionGranted();
      if (!ok) ok = await LocalNotifier.requestPermission();
      if (!ok) {
        if (mounted) showMsg(context, tr('alerts_blocked'), error: true);
        await _check();
        return;
      }
      await LocalNotifier.setEnabled(true);
    } else {
      await LocalNotifier.setEnabled(false);
    }
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    if (!LocalNotifier.supported) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.notifications_outlined),
          title: Text(tr('phone_alerts')),
          subtitle: Text(tr('alerts_web')),
        ),
      );
    }
    return Card(
      child: ValueListenableBuilder<bool>(
        valueListenable: LocalNotifier.enabled,
        builder: (c, on, _) => SwitchListTile(
          secondary: const Icon(Icons.notifications_active_outlined),
          title: Text(tr('phone_alerts')),
          subtitle: Text(granted ? tr('alerts_hint') : tr('alerts_blocked')),
          value: on && granted,
          onChanged: _toggle,
        ),
      ),
    );
  }
}
