import '../core/supa.dart';

class Report {
  final String id, code, type, itemName, category, city, status;
  final String? brand, colour, description, imagePath, province, area;
  final double? lat, lng;
  final DateTime eventAt, createdAt;

  Report({
    required this.id, required this.code, required this.type, required this.itemName,
    required this.category, required this.city, required this.status,
    this.brand, this.colour, this.description, this.imagePath, this.province, this.area,
    this.lat, this.lng, required this.eventAt, required this.createdAt,
  });

  factory Report.fromJson(Map<String, dynamic> j) => Report(
        id: j['id'] as String,
        code: (j['report_code'] ?? '') as String,
        type: (j['type'] ?? 'found') as String,
        itemName: (j['item_name'] ?? '') as String,
        category: (j['category'] ?? 'other') as String,
        city: (j['city'] ?? '') as String,
        status: (j['status'] ?? 'open') as String,
        brand: j['brand'] as String?,
        colour: j['colour'] as String?,
        description: j['description'] as String?,
        imagePath: j['image_path'] as String?,
        province: j['province'] as String?,
        area: j['area'] as String?,
        lat: (j['latitude'] as num?)?.toDouble(),
        lng: (j['longitude'] as num?)?.toDouble(),
        eventAt: DateTime.parse(j['event_at'] as String).toLocal(),
        createdAt: DateTime.parse((j['created_at'] ?? j['event_at']) as String).toLocal(),
      );

  String? get imageUrl =>
      imagePath == null ? null : supa.storage.from('report-images').getPublicUrl(imagePath!);
}
