import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import '../core/constants.dart';
import '../core/geo.dart';
import '../core/strings.dart';
import '../core/supa.dart';
import '../services/api.dart';
import '../widgets/common.dart';

class _QRow {
  final TextEditingController q, a;
  String kind;
  _QRow(String question, this.kind)
      : q = TextEditingController(text: question), a = TextEditingController();
}

/// One form for both "I lost something" and "I found something".
class ReportFormScreen extends StatefulWidget {
  final String type; // 'lost' | 'found'
  const ReportFormScreen(this.type, {super.key});
  @override
  State<ReportFormScreen> createState() => _ReportFormScreenState();
}

class _ReportFormScreenState extends State<ReportFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(), _brand = TextEditingController(), _colour = TextEditingController();
  final _desc = TextEditingController(), _dist = TextEditingController(), _area = TextEditingController();
  String? category, city;
  DateTime when = DateTime.now();
  double? lat, lng;
  Uint8List? photo;
  final List<_QRow> qs = [];
  bool busy = false;

  bool get isFound => widget.type == 'found';
  bool get isDoc => category == 'identity_documents';

  @override
  void dispose() {
    for (final c in [_name, _brand, _colour, _desc, _dist, _area]) { c.dispose(); }
    for (final r in qs) { r.q.dispose(); r.a.dispose(); }
    super.dispose();
  }

  void _onCategory(String? v) {
    setState(() {
      category = v;
      if (v == 'identity_documents') photo = null;
      if (isFound && v != null) {
        for (final r in qs) { r.q.dispose(); r.a.dispose(); }
        qs.clear();
        for (final s in (suggestedQuestions[v] ?? const [])) { qs.add(_QRow(s[0], s[1])); }
      }
    });
  }

  Future<void> _pickPhoto() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1280, imageQuality: 80);
      if (x != null) {
        final b = await x.readAsBytes();
        if (mounted) setState(() => photo = b);
      }
    } catch (e) {
      if (mounted) showMsg(context, errText(e), error: true);
    }
  }

  Future<void> _useMyLocation() async {
    final p = await currentPosition();
    if (p == null) {
      if (mounted) showMsg(context, 'Location permission is off. Pick the place on the map instead.', error: true);
      return;
    }
    setState(() { lat = p.latitude; lng = p.longitude; });
    final a = await reverseGeocode(p.latitude, p.longitude);
    if (a != null && _area.text.isEmpty && mounted) setState(() => _area.text = a);
  }

  Future<void> _pickOnMap() async {
    final c = cityByName(city);
    final start = LatLng(c?.lat ?? 30.3753, c?.lng ?? 69.3451);
    final res = await Navigator.push<LatLng>(context, MaterialPageRoute(
        builder: (_) => MapPickerScreen(start: start, current: lat == null ? null : LatLng(lat!, lng!))));
    if (res != null) setState(() { lat = res.latitude; lng = res.longitude; });
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: when,
        firstDate: DateTime.now().subtract(const Duration(days: 365)), lastDate: DateTime.now());
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(when));
    final dt = DateTime(d.year, d.month, d.day, t?.hour ?? when.hour, t?.minute ?? when.minute);
    setState(() => when = dt.isAfter(DateTime.now()) ? DateTime.now() : dt);
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (category == null || city == null) { showMsg(context, '${tr('category')} / ${tr('city')}', error: true); return; }
    final privates = <PrivateQ>[];
    if (isFound) {
      for (final r in qs) {
        if (r.q.text.trim().length >= 3 && r.a.text.trim().isNotEmpty) {
          privates.add(PrivateQ(r.q.text.trim(), r.a.text.trim(), r.kind));
        }
      }
    }
    setState(() => busy = true);
    try {
      final c = cityByName(city)!;
      final row = await Api.createReport(
        type: widget.type,
        imageBytes: isDoc ? null : photo,
        privateQs: privates,
        fields: {
          'item_name': _name.text.trim(), 'category': category,
          'brand': _brand.text.trim().isEmpty ? null : _brand.text.trim(),
          'colour': _colour.text.trim().isEmpty ? null : _colour.text.trim(),
          'description': _desc.text.trim(),
          'distinguishing': _dist.text.trim().isEmpty ? null : _dist.text.trim(),
          'province': c.province, 'city': c.name,
          'area': _area.text.trim().isEmpty ? null : _area.text.trim(),
          'latitude': lat, 'longitude': lng,
          'event_at': when.toUtc().toIso8601String(),
        },
      );
      if (!mounted) return;
      int matchCount = 0;
      try {
        final ms = await Api.myMatches();
        matchCount = ms.where((m) => (m['my_report'] as Map)['id'] == row['id']).length;
      } catch (_) {}
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (d) => AlertDialog(
          icon: Icon(matchCount > 0 ? Icons.celebration : Icons.check_circle, color: Colors.green, size: 44),
          title: Text(tr('report_saved')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('report_code')), const SizedBox(height: 6),
            SelectableText(row['report_code'] as String,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Text(matchCount > 0 ? '${tr('matches_found')}: $matchCount\n${tr('see_matches')}' : tr('no_match_yet'),
                textAlign: TextAlign.center),
          ]),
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
        appBar: AppBar(title: Text(isFound ? tr('found_title') : tr('lost_title'))),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            TextFormField(controller: _name, decoration: InputDecoration(labelText: tr('item_name')),
                textInputAction: TextInputAction.next,
                validator: (v) => (v ?? '').trim().length < 2 ? tr('item_name') : null),
            const SizedBox(height: 12),
            CategoryDropdown(value: category, onChanged: _onCategory),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextFormField(controller: _brand, decoration: InputDecoration(labelText: tr('brand')))),
              const SizedBox(width: 10),
              Expanded(child: TextFormField(controller: _colour, decoration: InputDecoration(labelText: tr('colour')))),
            ]),
            const SizedBox(height: 12),
            TextFormField(controller: _desc, maxLines: 3, maxLength: 2000,
                decoration: InputDecoration(labelText: tr('description'),
                    hintText: isFound ? 'Only public details. Keep secrets for the private questions below.' : null),
                validator: (v) => (v ?? '').trim().length < 5 ? tr('description') : null),
            TextFormField(controller: _dist, maxLines: 2, decoration: InputDecoration(labelText: tr('distinguishing'))),
            const SizedBox(height: 12),
            // photo
            if (isDoc)
              Text(tr('photo_note_docs'), style: TextStyle(color: Colors.orange.shade800))
            else ...[
              if (photo != null)
                ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(photo!, height: 180, fit: BoxFit.cover)),
              OutlinedButton.icon(onPressed: _pickPhoto, icon: const Icon(Icons.photo_camera),
                  label: Text(photo == null ? tr('add_photo') : tr('change_photo'))),
            ],
            const SizedBox(height: 16),
            CityDropdown(value: city, onChanged: (v) => setState(() => city = v)),
            const SizedBox(height: 12),
            TextFormField(controller: _area, decoration: InputDecoration(labelText: tr('area'))),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              OutlinedButton.icon(onPressed: _useMyLocation, icon: const Icon(Icons.my_location), label: Text(tr('use_my_location'))),
              OutlinedButton.icon(onPressed: _pickOnMap, icon: const Icon(Icons.map), label: Text(tr('pick_location'))),
            ]),
            if (lat != null) Padding(padding: const EdgeInsets.only(top: 6),
                child: Text('✓ ${tr('location_set')}. ${tr('location_hint')}', style: const TextStyle(fontSize: 12))),
            const SizedBox(height: 12),
            ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.grey.shade400)),
              tileColor: Colors.white, leading: const Icon(Icons.event),
              title: Text(fmtDate(when)), subtitle: Text(tr('date_time')), onTap: _pickDate),
            if (isFound) ...[
              const SizedBox(height: 20),
              Text(tr('private_title'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(tr('private_help'), style: TextStyle(color: Colors.grey.shade700, fontSize: 13)),
              const SizedBox(height: 8),
              for (int i = 0; i < qs.length; i++) _qCard(i),
              TextButton.icon(
                  onPressed: qs.length >= 8 ? null : () => setState(() => qs.add(_QRow('', 'review'))),
                  icon: const Icon(Icons.add), label: Text(tr('add_question'))),
            ],
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: busy ? null : _submit,
              child: busy
                  ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(tr('submit')),
            ),
            const SizedBox(height: 24),
          ]),
        ),
      );

  Widget _qCard(int i) {
    final r = qs[i];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(children: [
          Row(children: [
            Expanded(child: TextField(controller: r.q, decoration: InputDecoration(labelText: tr('question')))),
            IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() { qs.removeAt(i).q.dispose(); })),
          ]),
          const SizedBox(height: 8),
          TextField(controller: r.a, decoration: InputDecoration(labelText: tr('answer'))),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'exact', label: Text(tr('exact'))),
              ButtonSegment(value: 'review', label: Text(tr('review'))),
            ],
            selected: {r.kind},
            onSelectionChanged: (s) => setState(() => r.kind = s.first),
          ),
        ]),
      ),
    );
  }
}
