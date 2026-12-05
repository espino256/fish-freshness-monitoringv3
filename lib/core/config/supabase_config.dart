import 'dart:convert';

class SupabaseConfig {
  const SupabaseConfig._();

  static const String url = String.fromEnvironment('SUPABASE_URL');
  static const String publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );
  static const String bucket = 'fish-inspections';

  static bool get isValid {
    return validate(url, publishableKey);
  }

  static bool validate(String url, String key) {
    final uri = Uri.tryParse(url);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host == 'lctbjufgqmuvkzshhsdl.supabase.co' &&
        uri.userInfo.isEmpty &&
        (uri.path.isEmpty || uri.path == '/') &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        !uri.hasPort &&
        isClientSafeKey(key);
  }

  static bool isClientSafeKey(String key) {
    if (RegExp(r'^sb_publishable_[A-Za-z0-9_-]+$').hasMatch(key)) return true;
    // Also reject legacy JWT-format service-role keys if one is passed by mistake.
    if (!RegExp(
      r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$',
    ).hasMatch(key)) {
      return false;
    }
    final parts = key.split('.');
    if (parts.length == 3) {
      try {
        final payload = jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
        );
        return payload is Map &&
            payload['role'] == 'anon' &&
            payload['ref'] == 'lctbjufgqmuvkzshhsdl';
      } on Object {
        return false;
      }
    }
    return false;
  }
}
