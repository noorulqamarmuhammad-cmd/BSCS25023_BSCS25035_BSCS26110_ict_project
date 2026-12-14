import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../core/constants.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../models/report.dart';
import '../screens/auth_screen.dart';
import '../screens/notifications_screen.dart';
import '../services/notification_service.dart';

void showMsg(BuildContext c, String m, {bool error = false}) {
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
        content: Text(m), backgroundColor: error ? Colors.red.shade700 : kNavy,
        behavior: SnackBarBehavior.floating));
}

Color statusColor(String s) {
  switch (s) {
    case 'open': return kGreen;
    case 'matched': return Colors.orange.shade800;
    case 'claimed': return Colors.blue.shade700;
    case 'returned': return Colors.teal.shade700;
    default: return Colors.grey.shade600;
  }
}

class StatusChip extends StatelessWidget {
  final String label;
  final Color color;
  const StatusChip(this.label, this.color, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(20)),
        child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
      );
}

class LoadingBox extends StatelessWidget {
  const LoadingBox({super.key});
  @override
  Widget build(BuildContext context) =>
      const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
}

class ErrorBox extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const ErrorBox(this.message, this.onRetry, {super.key});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, size: 40, color: Colors.redAccent),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: Text(tr('retry'))),
          ]),
        ),
      );
}

class EmptyBox extends StatelessWidget {
  final String? text;
  const EmptyBox([this.text, Key? key]) : super(key: key);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(40),
        child: Center(
            child: Text(text ?? tr('nothing_here'), style: TextStyle(color: Colors.grey.shade600))),
      );
}

/// Shown on tabs that need an account.
class LoginRequired extends StatelessWidget {
  const LoginRequired({super.key});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_outline, size: 56, color: kGreen),
            const SizedBox(height: 12),
            Text(tr('need_login'), style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(tr('login_to_continue'), textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AuthScreen())),
              child: Text(tr('sign_in')),
            ),
          ]),
        ),
      );
}

String fmtDate(DateTime d) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final mm = d.minute.toString().padLeft(2, '0');
  return '${d.day} ${m[d.month - 1]} ${d.year}, $h:$mm ${d.hour >= 12 ? 'PM' : 'AM'}';
}

class ReportCard extends StatelessWidget {
  final Report r;
  final VoidCallback onTap;
  const ReportCard(this.r, {super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final url = r.imageUrl;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 76, height: 76,
                child: url == null
                    ? Container(color: kGreen.withOpacity(0.08),
                        child: Icon(categoryIcons[r.category] ?? Icons.category, color: kGreen, size: 34))
                    : Image.network(url, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(color: Colors.grey.shade200,
                            child: const Icon(Icons.image_not_supported))),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.itemName, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 2),
                Text(catLabel(r.category), style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
                const SizedBox(height: 2),
                Row(children: [
                  const Icon(Icons.place, size: 14, color: kNavy),
                  const SizedBox(width: 2),
                  Expanded(child: Text([r.area, r.city].where((e) => e != null && e.isNotEmpty).join(', '),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                ]),
                const SizedBox(height: 4),
                Row(children: [
                  StatusChip(statusLabel(r.status), statusColor(r.status)),
                  const SizedBox(width: 8),
                  Text(fmtDate(r.eventAt).split(',').first, style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Small non-interactive OpenStreetMap preview with a circle (approximate area).
class MiniMap extends StatelessWidget {
  final double lat, lng;
  const MiniMap(this.lat, this.lng, {super.key});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 170,
          child: FlutterMap(
            options: MapOptions(
                initialCenter: LatLng(lat, lng), initialZoom: 13.5,
                interactionOptions: const InteractionOptions(flags: InteractiveFlag.none)),
            children: [
              TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'pk.linkora.app'),
              CircleLayer(circles: [
                CircleMarker(point: LatLng(lat, lng), radius: 600, useRadiusInMeter: true,
                    color: kGreen.withOpacity(0.25), borderColor: kGreen, borderStrokeWidth: 2),
              ]),
              const RichAttributionWidget(attributions: [TextSourceAttribution('© OpenStreetMap contributors')]),
            ],
          ),
        ),
      );
}

/// Full screen map: tap to choose a location. Returns LatLng via Navigator.pop.
class MapPickerScreen extends StatefulWidget {
  final LatLng start;
  final LatLng? current;
  const MapPickerScreen({super.key, required this.start, this.current});
  @override
  State<MapPickerScreen> createState() => _MapPickerScreenState();
}

class _MapPickerScreenState extends State<MapPickerScreen> {
  LatLng? picked;
  @override
  void initState() {
    super.initState();
    picked = widget.current;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('pick_location'))),
        body: FlutterMap(
          options: MapOptions(
              initialCenter: widget.current ?? widget.start, initialZoom: 14,
              onTap: (_, p) => setState(() => picked = p)),
          children: [
            TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'pk.linkora.app'),
            if (picked != null)
              MarkerLayer(markers: [
                Marker(point: picked!, width: 44, height: 44,
                    child: const Icon(Icons.location_on, color: Colors.red, size: 44)),
              ]),
            const RichAttributionWidget(attributions: [TextSourceAttribution('© OpenStreetMap contributors')]),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: ElevatedButton(
              onPressed: picked == null ? null : () => Navigator.pop(context, picked),
              child: Text(tr('save')),
            ),
          ),
        ),
      );
}

class SafetyCard extends StatelessWidget {
  const SafetyCard({super.key});
  @override
  Widget build(BuildContext context) => Card(
        color: const Color(0xFFFFF8E1),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.shield_outlined, color: Colors.orange),
              const SizedBox(width: 8),
              Text(tr('safety_title'), style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 8),
            for (final k in ['safety_1', 'safety_2', 'safety_3', 'safety_4'])
              Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• ${tr(k)}')),
          ]),
        ),
      );
}

class CategoryDropdown extends StatelessWidget {
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool allowAll;
  const CategoryDropdown({super.key, required this.value, required this.onChanged, this.allowAll = false});
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        value: value, isExpanded: true,
        decoration: InputDecoration(labelText: tr('category')),
        items: [
          if (allowAll) DropdownMenuItem<String>(value: null, child: Text(tr('all_categories'))),
          for (final k in categoryList)
            DropdownMenuItem(value: k, child: Row(children: [
              Icon(categoryIcons[k], size: 20, color: kGreen), const SizedBox(width: 10), Text(catLabel(k)),
            ])),
        ],
        onChanged: onChanged,
      );
}

class CityDropdown extends StatelessWidget {
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool allowAll;
  const CityDropdown({super.key, required this.value, required this.onChanged, this.allowAll = false});
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        value: value, isExpanded: true,
        decoration: InputDecoration(labelText: tr('city')),
        items: [
          if (allowAll) DropdownMenuItem<String>(value: null, child: Text(tr('any_city'))),
          for (final c in pkCities) DropdownMenuItem(value: c.name, child: Text('${c.name}  ·  ${c.province}')),
        ],
        onChanged: onChanged,
      );
}

/// Bell with the unread count. Shown on the main tabs.
class NotificationBell extends StatelessWidget {
  const NotificationBell({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: NotificationService.unread,
        builder: (c, n, _) => IconButton(
          tooltip: tr('notifications'),
          icon: Badge(isLabelVisible: n > 0, label: Text('$n'), child: const Icon(Icons.notifications_outlined)),
          onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
        ),
      );
}
