import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/supa.dart';
import '../models/report.dart';

class PrivateQ {
  final String question, answer, kind; // kind: exact | review
  PrivateQ(this.question, this.answer, this.kind);
}

List<Map<String, dynamic>> _list(dynamic r) =>
    (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();

/// Every call the UI makes to Supabase lives here, so screens stay simple.
class Api {
  // ---------------- auth & profile ----------------
  static Future<AuthResponse> signUp({
    required String email, required String password, required String name,
    String? phone, required String city, required String province}) =>
      supa.auth.signUp(email: email, password: password, data: {
        'full_name': name, 'phone': phone ?? '', 'city': city, 'province': province,
      });

  static Future<AuthResponse> signIn(String email, String password) =>
      supa.auth.signInWithPassword(email: email, password: password);

  static Future<void> signOut() => supa.auth.signOut();
  static Future<void> resetPassword(String email) => supa.auth.resetPasswordForEmail(email);

  static Future<Map<String, dynamic>?> myProfile() async =>
      await supa.from('profiles').select().eq('id', myId).maybeSingle();

  static Future<void> updateProfile(Map<String, dynamic> data) async {
    await supa.from('profiles').update(data).eq('id', myId);
  }

  // ---------------- reports ----------------
  static Future<List<Report>> search({
    String? query, String? category, String? city, String type = 'found',
    double? lat, double? lng, double? radiusKm, DateTime? from, int limit = 30}) async {
    final p = <String, dynamic>{'p_type': type, 'p_limit': limit};
    if (query != null && query.trim().isNotEmpty) p['p_query'] = query.trim();
    if (category != null) p['p_category'] = category;
    if (city != null) p['p_city'] = city;
    if (lat != null && lng != null && radiusKm != null) {
      p['p_lat'] = lat; p['p_lng'] = lng; p['p_radius_km'] = radiusKm;
    }
    if (from != null) p['p_from'] = from.toIso8601String().substring(0, 10);
    final res = await supa.rpc('search_public_reports', params: p);
    return _list(res).map(Report.fromJson).toList();
  }

  /// Creates a report (with optional photo and, for found items, private questions).
  static Future<Map<String, dynamic>> createReport({
    required String type, required Map<String, dynamic> fields,
    Uint8List? imageBytes, List<PrivateQ> privateQs = const []}) async {
    String? path;
    final bucket = supa.storage.from('report-images');
    if (imageBytes != null) {
      path = '$myId/${DateTime.now().millisecondsSinceEpoch}.jpg';
      await bucket.uploadBinary(path, imageBytes,
          fileOptions: const FileOptions(contentType: 'image/jpeg'));
    }
    Map<String, dynamic> row;
    try {
      row = await supa.from('reports').insert({
        ...fields, 'type': type, 'user_id': myId, if (path != null) 'image_path': path,
      }).select().single();
    } catch (e) {
      if (path != null) { try { await bucket.remove([path]); } catch (_) {} }
      rethrow;
    }
    for (final q in privateQs) {
      await supa.rpc('add_private_detail', params: {
        'p_report_id': row['id'], 'p_question': q.question, 'p_answer': q.answer, 'p_kind': q.kind,
      });
    }
    return row;
  }

  static Future<List<Map<String, dynamic>>> myReports(String type) async =>
      _list(await supa.from('reports').select().eq('user_id', myId).eq('type', type)
          .order('created_at', ascending: false));

  static Future<void> closeReport(String id) async {
    await supa.from('reports').update({'status': 'closed'}).eq('id', id);
  }

  static Future<int> rematch(String id) async =>
      (await supa.rpc('rematch_my_report', params: {'p_report_id': id})) as int;

  // ---------------- matches & claims ----------------
  static Future<List<Map<String, dynamic>>> myMatches() async =>
      _list(await supa.rpc('get_my_matches'));

  static Future<void> rejectMatch(String matchId) async {
    await supa.rpc('reject_match', params: {'p_match_id': matchId});
  }

  static Future<List<Map<String, dynamic>>> claimQuestions(String matchId) async =>
      _list(await supa.rpc('get_claim_questions', params: {'p_match_id': matchId}));

  static Future<Map<String, dynamic>> submitClaim(
      String matchId, List<Map<String, String>> answers, String? note) async {
    final r = await supa.rpc('submit_claim', params: {
      'p_match_id': matchId, 'p_answers': answers, 'p_note': note,
    });
    return Map<String, dynamic>.from(r as Map);
  }

  static Future<List<Map<String, dynamic>>> claimsForFinder() async =>
      _list(await supa.rpc('get_claims_for_finder'));

  static Future<void> decideClaim(String claimId, String decision, [String? note]) async {
    await supa.rpc('finder_decide_claim',
        params: {'p_claim_id': claimId, 'p_decision': decision, 'p_note': note});
  }

  static Future<void> addClaimInfo(String claimId, String note) async {
    await supa.rpc('claimant_add_info', params: {'p_claim_id': claimId, 'p_note': note});
  }

  static Future<void> cancelClaim(String claimId) async {
    await supa.rpc('cancel_claim', params: {'p_claim_id': claimId});
  }

  // ---------------- handover ----------------
  static Future<String> requestHandoverCode(String claimId) async =>
      (await supa.rpc('request_handover_code', params: {'p_claim_id': claimId})) as String;

  static Future<Map<String, dynamic>> finderConfirm(String claimId, String code) async =>
      Map<String, dynamic>.from(await supa.rpc('finder_confirm_handover',
          params: {'p_claim_id': claimId, 'p_code': code}) as Map);

  static Future<Map<String, dynamic>> claimantConfirm(String claimId) async =>
      Map<String, dynamic>.from(
          await supa.rpc('claimant_confirm_handover', params: {'p_claim_id': claimId}) as Map);

  static Future<void> reportAbuse({String? claimId, String? reportId,
      required String reason, String? details}) async {
    await supa.rpc('report_abuse', params: {
      'p_report_id': reportId, 'p_claim_id': claimId, 'p_reason': reason, 'p_details': details,
    });
  }

  // ---------------- notifications ----------------
  static Stream<List<Map<String, dynamic>>> notifications() => supa
      .from('notifications').stream(primaryKey: ['id'])
      .eq('user_id', myId).order('created_at', ascending: false);

  static Future<List<Map<String, dynamic>>> notificationsList() async =>
      _list(await supa.from('notifications').select().eq('user_id', myId)
          .order('created_at', ascending: false).limit(100));

  static Future<void> markAllRead() async {
    await supa.from('notifications').update({'read': true}).eq('user_id', myId).eq('read', false);
  }

  static Future<void> markRead(String id) async {
    await supa.from('notifications').update({'read': true}).eq('id', id);
  }

  // ---------------- chat ----------------
  static Stream<List<Map<String, dynamic>>> messages(String claimId) => supa
      .from('messages').stream(primaryKey: ['id'])
      .eq('claim_id', claimId).order('created_at', ascending: true);

  static Future<String?> claimStatus(String claimId) async {
    final r = await supa.from('claims').select('status').eq('id', claimId).maybeSingle();
    return r?['status'] as String?;
  }

  static Future<void> sendMessage(String claimId, String body) async {
    await supa.rpc('send_message', params: {'p_claim_id': claimId, 'p_body': body});
  }

  static Future<void> markChatRead(String claimId) async {
    await supa.from('notifications').update({'read': true})
        .eq('user_id', myId).eq('type', 'message').eq('data->>claim_id', claimId);
  }

  // ---------------- admin ----------------
  static Future<Map<String, dynamic>> adminStats() async =>
      Map<String, dynamic>.from(await supa.rpc('admin_stats') as Map);
  static Future<List<Map<String, dynamic>>> adminUsers() async =>
      _list(await supa.from('profiles').select().order('created_at', ascending: false).limit(200));
  static Future<List<Map<String, dynamic>>> adminReports() async =>
      _list(await supa.from('reports').select().order('created_at', ascending: false).limit(200));
  static Future<List<Map<String, dynamic>>> adminFlaggedClaims() async =>
      _list(await supa.from('claims').select().eq('status', 'flagged').order('created_at'));
  static Future<List<Map<String, dynamic>>> adminFraud() async =>
      _list(await supa.from('fraud_reports').select().eq('status', 'open').order('created_at'));
  static Future<void> adminSetStatus(String user, String status) async {
    await supa.rpc('admin_set_account_status', params: {'p_user': user, 'p_status': status});
  }
  static Future<void> adminRemoveReport(String id) async {
    await supa.rpc('admin_remove_report', params: {'p_report_id': id, 'p_reason': 'Removed by moderator'});
  }
  static Future<void> adminResolveClaim(String id, String decision) async {
    await supa.rpc('admin_resolve_claim', params: {'p_claim_id': id, 'p_decision': decision});
  }
  static Future<void> adminReviewFraud(String id, String status) async {
    await supa.rpc('admin_review_fraud', params: {'p_id': id, 'p_status': status});
  }
}
