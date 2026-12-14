import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';

/// One place that watches the user's notifications.
/// - loads them once, then listens to live updates (realtime)
/// - also checks again every 30 seconds and when the app comes back to the
///   screen, so alerts still arrive if realtime drops
/// - calls [onNew] for every notification the user has not seen yet
class NotificationService {
  static final items = ValueNotifier<List<Map<String, dynamic>>>(const []);
  static final unread = ValueNotifier<int>(0);
  static final loaded = ValueNotifier<bool>(false);
  static void Function(Map<String, dynamic> n)? onNew;

  static StreamSubscription<List<Map<String, dynamic>>>? _sub;
  static Timer? _timer;
  static final Set<String> _seen = {};
  static bool _ready = false;

  static void start() {
    if (_sub != null || _timer != null) return;
    _ready = false;
    refresh(announce: false).then((_) => _ready = true);
    try {
      _sub = Api.notifications().listen(
        (rows) => _apply(rows, announce: _ready),
        onError: (_) {},
      );
    } catch (_) {}
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => refresh(announce: true));
  }

  static void stop() {
    _sub?.cancel();
    _timer?.cancel();
    _sub = null;
    _timer = null;
    _ready = false;
    _seen.clear();
    items.value = const [];
    unread.value = 0;
    loaded.value = false;
  }

  static Future<void> refresh({bool announce = false}) async {
    try {
      _apply(await Api.notificationsList(), announce: announce && _ready);
    } catch (_) {
      // offline or signed out: keep what we have
      if (!loaded.value) loaded.value = true;
    }
  }

  static void _apply(List<Map<String, dynamic>> rows, {required bool announce}) {
    items.value = rows;
    loaded.value = true;
    unread.value = rows.where((e) => e['read'] == false).length;
    for (final r in rows) {
      final isNew = _seen.add(r['id'] as String);
      if (isNew && announce && r['read'] == false) onNew?.call(r);
    }
  }
}

/// Phone (system) notifications on Android. Needs the notification permission,
/// which Android 13+ asks the user for. Web and iOS fall back to in-app alerts only.
class LocalNotifier {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static final enabled = ValueNotifier<bool>(true);

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> init() async {
    try {
      final p = await SharedPreferences.getInstance();
      enabled.value = p.getBool('alerts') ?? true;
      if (!supported) return;
      const settings = InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher'));
      await _plugin.initialize(settings);
      _ready = true;
    } catch (_) {}
  }

  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  static Future<bool> permissionGranted() async {
    if (!supported) return false;
    try {
      return await _android?.areNotificationsEnabled() ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestPermission() async {
    if (!supported) return false;
    try {
      return await _android?.requestNotificationsPermission() ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Asks for the permission one time after the first sign-in.
  static Future<void> askOnce() async {
    if (!supported || !enabled.value) return;
    try {
      final p = await SharedPreferences.getInstance();
      if (p.getBool('asked_notif') == true) return;
      await p.setBool('asked_notif', true);
      if (!await permissionGranted()) await requestPermission();
    } catch (_) {}
  }

  static Future<void> setEnabled(bool v) async {
    enabled.value = v;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool('alerts', v);
    } catch (_) {}
  }

  static Future<void> show(int id, String title, String body) async {
    if (!_ready || !enabled.value) return;
    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'linkora_alerts', 'Linkora alerts',
          channelDescription: 'Matches, claims, messages and handover updates',
          importance: Importance.high, priority: Priority.high,
        ),
      );
      await _plugin.show(id, title, body, details);
    } catch (_) {}
  }
}
