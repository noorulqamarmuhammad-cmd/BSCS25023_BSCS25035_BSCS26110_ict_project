import 'package:flutter/material.dart';
import '../core/strings.dart';
import '../core/supa.dart';
import '../core/theme.dart';
import '../models/report.dart';
import '../services/api.dart';
import '../widgets/common.dart';
import 'auth_screen.dart';
import 'item_detail_screen.dart';
import 'notifications_screen.dart';
import 'report_form_screen.dart';
import 'search_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<List<Report>> _recent = Api.search(limit: 6);

  void _report(String type) {
    if (!signedIn) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const AuthScreen()));
      return;
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => ReportFormScreen(type)))
        .then((_) => setState(() => _recent = Api.search(limit: 6)));
  }

  Widget _bigButton(String text, IconData icon, Color color, VoidCallback onTap) => Expanded(
        child: SizedBox(
          height: 120,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: color, padding: const EdgeInsets.all(8)),
            onPressed: onTap,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 36), const SizedBox(height: 8),
              Text(text, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(tr('app_name')),
          actions: [if (signedIn) const NotificationBell()],
        ),
        body: RefreshIndicator(
          onRefresh: () async => setState(() => _recent = Api.search(limit: 6)),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text(tr('tagline'), textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(color: kNavy, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            Row(children: [
              _bigButton(tr('i_lost'), Icons.search_off, kNavy, () => _report('lost')),
              const SizedBox(width: 12),
              _bigButton(tr('i_found'), Icons.volunteer_activism, kGreen, () => _report('found')),
            ]),
            const SizedBox(height: 16),
            TextField(
              readOnly: true,
              decoration: InputDecoration(hintText: tr('search_hint'), prefixIcon: const Icon(Icons.search)),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchScreen(embedded: false))),
            ),
            const SizedBox(height: 20),
            Text(tr('recent_found'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            FutureBuilder<List<Report>>(
              future: _recent,
              builder: (c, s) {
                if (s.connectionState != ConnectionState.done) return const LoadingBox();
                if (s.hasError) return ErrorBox(errText(s.error!), () => setState(() => _recent = Api.search(limit: 6)));
                final l = s.data!;
                if (l.isEmpty) return const EmptyBox();
                return Column(children: [
                  for (final r in l) Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ReportCard(r, onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => ItemDetailScreen(r)))),
                  ),
                ]);
              },
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('how_title'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  const SizedBox(height: 8),
                  for (final k in ['how_1', 'how_2', 'how_3'])
                    Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('• ${tr(k)}')),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            const SafetyCard(),
          ]),
        ),
      );
}
