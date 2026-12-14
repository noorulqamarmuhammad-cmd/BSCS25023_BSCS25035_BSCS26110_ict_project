import 'package:flutter/material.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import 'report_form_screen.dart';

/// The "Report" tab: choose lost or found.
class ReportTab extends StatelessWidget {
  const ReportTab({super.key});
  Widget _tile(BuildContext c, String type, String label, IconData icon, Color color) => Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => ReportFormScreen(type))),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
            child: Row(children: [
              CircleAvatar(radius: 30, backgroundColor: color, child: Icon(icon, color: Colors.white, size: 30)),
              const SizedBox(width: 16),
              Expanded(child: Text(label, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
              const Icon(Icons.chevron_right),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('report'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          _tile(context, 'lost', tr('i_lost'), Icons.search_off, kNavy),
          const SizedBox(height: 14),
          _tile(context, 'found', tr('i_found'), Icons.volunteer_activism, kGreen),
        ]),
      );
}
