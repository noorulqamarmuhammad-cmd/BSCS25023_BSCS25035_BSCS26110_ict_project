import 'package:supabase_flutter/supabase_flutter.dart';

SupabaseClient get supa => Supabase.instance.client;

bool get signedIn => supa.auth.currentSession != null;
String get myId => supa.auth.currentUser!.id;

/// Turns database/auth errors into a short message people can act on.
/// Server errors look like "code: human message"; we show the human part.
String errText(Object e) {
  String m;
  if (e is PostgrestException) {
    m = e.message;
  } else if (e is AuthException) {
    m = e.message;
  } else if (e is StorageException) {
    m = e.message;
  } else {
    m = e.toString();
  }
  if (m.contains('row-level security')) return 'This action is not allowed for your account.';
  if (m.contains('permission denied')) return 'Please sign in to continue.';
  final i = m.indexOf(':');
  if (i > 0 && i < 30 && !m.contains('://')) {
    final rest = m.substring(i + 1).trim();
    if (rest.isNotEmpty) return rest;
  }
  switch (m) {
    case 'forbidden': return 'You are not allowed to do that.';
    case 'claim_exists': return 'You already have an open claim for this item.';
    case 'not_claimable': return 'This item can no longer be claimed.';
    case 'account_suspended': return 'Your account is suspended. Please contact support.';
    case 'not_authenticated': return 'Please sign in to continue.';
  }
  return m;
}
