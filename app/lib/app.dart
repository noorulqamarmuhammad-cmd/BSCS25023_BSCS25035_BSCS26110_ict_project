import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/config.dart';
import 'core/strings.dart';
import 'core/supa.dart';
import 'core/theme.dart';
import 'screens/home_screen.dart';
import 'screens/my_reports_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/report_tab.dart';
import 'screens/search_screen.dart';
import 'services/notification_service.dart';
import 'widgets/common.dart';

class LinkoraApp extends StatelessWidget {
  const LinkoraApp({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Locale>(
        valueListenable: appLocale,
        builder: (_, locale, __) => MaterialApp(
          title: 'Linkora',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          locale: locale,
          supportedLocales: const [Locale('en'), Locale('ur')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Config.isConfigured ? const Shell() : const _SetupNeeded(),
        ),
      );
}

class _SetupNeeded extends StatelessWidget {
  const _SetupNeeded();
  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Linkora is not configured.\n\nCopy env.example.json to env.json, fill in your Supabase URL and anon key, '
              'then run:\nflutter run --dart-define-from-file=env.json',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
}

/// Bottom navigation with 5 sections. Tabs that need an account show a sign-in prompt.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int index = 0;
  bool _foreground = true;
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NotificationService.onNew = _onNew;
    _authSub = supa.auth.onAuthStateChange.listen((_) => _sync());
    _sync();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    NotificationService.onNew = null;
    NotificationService.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && signedIn) NotificationService.refresh(announce: true);
  }

  /// Start or stop watching notifications when the user signs in or out.
  void _sync() {
    if (signedIn) {
      NotificationService.start();
      LocalNotifier.askOnce();
    } else {
      NotificationService.stop();
    }
  }

  /// A new notification arrived: banner inside the app, or a phone notification
  /// if the app is in the background.
  void _onNew(Map<String, dynamic> n) {
    final title = (n['title'] ?? '').toString();
    final body = (n['body'] ?? '').toString();
    if (_foreground) {
      if (mounted) showMsg(context, '$title: $body');
    } else {
      LocalNotifier.show((n['id'] as String).hashCode & 0x7fffffff, title, body);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
        stream: supa.auth.onAuthStateChange,
        builder: (context, _) {
          final user = signedIn;
          final pages = <Widget>[
            const HomeScreen(),
            Scaffold(appBar: AppBar(title: Text(tr('search'))), body: const SearchScreen()),
            user ? const ReportTab() : _locked(tr('report')),
            user ? const MyReportsScreen() : _locked(tr('my_reports')),
            user ? const ProfileScreen() : _locked(tr('profile')),
          ];
          return Scaffold(
            body: IndexedStack(index: index, children: [
              for (int i = 0; i < pages.length; i++)
                KeyedSubtree(key: ValueKey('p$i-$user-${appLocale.value.languageCode}'), child: pages[i]),
            ]),
            bottomNavigationBar: ValueListenableBuilder<int>(
              valueListenable: NotificationService.unread,
              builder: (context, unread, _) => NavigationBar(
                selectedIndex: index,
                onDestinationSelected: (i) => setState(() => index = i),
                destinations: [
                  NavigationDestination(icon: const Icon(Icons.home_outlined), selectedIcon: const Icon(Icons.home, color: kGreen), label: tr('home')),
                  NavigationDestination(icon: const Icon(Icons.search), label: tr('search')),
                  NavigationDestination(icon: const Icon(Icons.add_circle_outline), selectedIcon: const Icon(Icons.add_circle, color: kGreen), label: tr('report')),
                  NavigationDestination(
                    icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.inventory_2_outlined)),
                    selectedIcon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.inventory_2, color: kGreen)),
                    label: tr('my_reports'),
                  ),
                  NavigationDestination(icon: const Icon(Icons.person_outline), selectedIcon: const Icon(Icons.person, color: kGreen), label: tr('profile')),
                ],
              ),
            ),
          );
        },
      );

  Widget _locked(String title) => Scaffold(appBar: AppBar(title: Text(title)), body: const LoginRequired());
}
