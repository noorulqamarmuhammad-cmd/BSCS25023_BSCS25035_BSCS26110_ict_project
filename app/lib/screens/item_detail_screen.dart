import 'package:flutter/material.dart';
import '../core/strings.dart';
import '../core/supa.dart';
import '../models/report.dart';
import '../services/api.dart';
import '../widgets/common.dart';

/// Public view of a report: approximate location only, no private data.
class ItemDetailScreen extends StatelessWidget {
  final Report r;
  const ItemDetailScreen(this.r, {super.key});

  Future<void> _abuse(BuildContext context) async {
    if (!signedIn) { showMsg(context, tr('need_login'), error: true); return; }
    final reason = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(title: Text(tr('report_abuse')), children: [
        for (final e in {
          'suspicious': 'Suspicious', 'fake_claim': 'Fake report', 'spam': 'Spam',
          'harassment': 'Harassment', 'payment_demand': 'Asks for money', 'other': 'Other'
        }.entries)
          SimpleDialogOption(onPressed: () => Navigator.pop(c, e.key), child: Text(e.value)),
      ]),
    );
    if (reason == null) return;
    try {
      await Api.reportAbuse(reportId: r.id, reason: reason);
      if (context.mounted) showMsg(context, tr('abuse_sent'));
    } catch (e) {
      if (context.mounted) showMsg(context, errText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = r.imageUrl;
    return Scaffold(
      appBar: AppBar(title: Text(r.code), actions: [
        IconButton(icon: const Icon(Icons.flag_outlined), tooltip: tr('report_abuse'), onPressed: () => _abuse(context)),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (url != null)
          ClipRRect(borderRadius: BorderRadius.circular(16),
              child: Image.network(url, height: 230, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(height: 60, child: Icon(Icons.image_not_supported)))),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Text(r.itemName, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
          StatusChip(statusLabel(r.status), statusColor(r.status)),
        ]),
        const SizedBox(height: 4),
        Text('${catLabel(r.category)}  ·  ${r.type == 'found' ? tr('found_tab') : tr('lost_tab')}'),
        const SizedBox(height: 12),
        if (r.brand != null || r.colour != null)
          Wrap(spacing: 8, children: [
            if (r.brand != null && r.brand!.isNotEmpty) Chip(label: Text(r.brand!)),
            if (r.colour != null && r.colour!.isNotEmpty) Chip(label: Text(r.colour!)),
          ]),
        if ((r.description ?? '').isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(r.description!)),
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.place),
            title: Text([r.area, r.city, r.province].where((e) => e != null && e.isNotEmpty).join(', ')),
            subtitle: Text(tr('approx_location'))),
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.event), title: Text(fmtDate(r.eventAt))),
        if (r.lat != null && r.lng != null) ...[MiniMap(r.lat!, r.lng!), const SizedBox(height: 4),
          Text(tr('location_hint'), style: TextStyle(fontSize: 12, color: Colors.grey.shade700))],
        const SizedBox(height: 16),
        const SafetyCard(),
      ]),
    );
  }
}
