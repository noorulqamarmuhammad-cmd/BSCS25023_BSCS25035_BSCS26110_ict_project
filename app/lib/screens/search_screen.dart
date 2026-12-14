import 'package:flutter/material.dart';
import '../core/geo.dart';
import '../core/strings.dart';
import '../core/supa.dart';
import '../models/report.dart';
import '../services/api.dart';
import '../widgets/common.dart';
import 'item_detail_screen.dart';

class SearchScreen extends StatefulWidget {
  final String? initialQuery;
  final bool embedded;
  const SearchScreen({super.key, this.initialQuery, this.embedded = true});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _q = TextEditingController();
  String type = 'found';
  String? category, city;
  bool nearMe = false;
  DateTime? from;
  double? _lat, _lng;
  late Future<List<Report>> _f;

  @override
  void initState() {
    super.initState();
    _q.text = widget.initialQuery ?? '';
    _f = _load();
  }

  @override
  void dispose() { _q.dispose(); super.dispose(); }

  Future<List<Report>> _load() async {
    if (nearMe && _lat == null) {
      final p = await currentPosition();
      if (p == null) {
        nearMe = false;
        if (mounted) showMsg(context, 'Location permission is off.', error: true);
      } else { _lat = p.latitude; _lng = p.longitude; }
    }
    return Api.search(query: _q.text, category: category, city: city, type: type,
        lat: nearMe ? _lat : null, lng: nearMe ? _lng : null, radiusKm: nearMe ? 10 : null, from: from);
  }

  void _refresh() => setState(() => _f = _load());

  @override
  Widget build(BuildContext context) {
    final body = Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: Column(children: [
          TextField(
            controller: _q, textInputAction: TextInputAction.search, onSubmitted: (_) => _refresh(),
            decoration: InputDecoration(hintText: tr('search_hint'), prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward), onPressed: _refresh)),
          ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'found', label: Text(tr('found_items'))),
              ButtonSegment(value: 'lost', label: Text(tr('lost_items'))),
            ],
            selected: {type},
            onSelectionChanged: (s) { type = s.first; _refresh(); },
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: CategoryDropdown(value: category, allowAll: true, onChanged: (v) { category = v; _refresh(); })),
            const SizedBox(width: 8),
            Expanded(child: CityDropdown(value: city, allowAll: true, onChanged: (v) { city = v; _refresh(); })),
          ]),
          const SizedBox(height: 4),
          Wrap(spacing: 8, children: [
            FilterChip(
              label: Text(tr('near_me')), selected: nearMe,
              avatar: const Icon(Icons.my_location, size: 18),
              onSelected: (v) { nearMe = v; if (!v) { _lat = null; _lng = null; } _refresh(); }),
            ActionChip(
              avatar: const Icon(Icons.event, size: 18),
              label: Text(from == null ? tr('from_date') : fmtDate(from!).split(',').first),
              onPressed: () async {
                final d = await showDatePicker(context: context, initialDate: from ?? DateTime.now(),
                    firstDate: DateTime.now().subtract(const Duration(days: 365)), lastDate: DateTime.now());
                if (d != null) { from = d; _refresh(); }
              }),
            if (from != null) ActionChip(label: const Icon(Icons.close, size: 16), onPressed: () { from = null; _refresh(); }),
          ]),
        ]),
      ),
      Expanded(
        child: FutureBuilder<List<Report>>(
          future: _f,
          builder: (c, s) {
            if (s.connectionState != ConnectionState.done) return const LoadingBox();
            if (s.hasError) return ErrorBox(errText(s.error!), _refresh);
            final list = s.data!;
            if (list.isEmpty) return const EmptyBox();
            return RefreshIndicator(
              onRefresh: () async => _refresh(),
              child: ListView.separated(
                padding: const EdgeInsets.all(12), itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) => ReportCard(list[i],
                    onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => ItemDetailScreen(list[i])))),
              ),
            );
          },
        ),
      ),
    ]);
    if (widget.embedded) return body;
    return Scaffold(appBar: AppBar(title: Text(tr('search'))), body: body);
  }
}
