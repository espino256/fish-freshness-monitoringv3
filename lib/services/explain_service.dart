import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../core/config/supabase_config.dart';

class ExplainException implements Exception {
  ExplainException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What the student wants explained. Mirrors the explain-result function's
/// accepted fields (supabase/functions/explain-result/prompt.js).
class ExplainRequest {
  const ExplainRequest({
    required this.part,
    required this.prediction,
    required this.modelVersion,
    this.score,
    this.threshold = 0.85,
    this.ph,
  });

  /// 'Gills', 'Eyes' or 'Skin / Scales'.
  final String part;

  /// 'Fresh', 'Moderate', 'Spoiled' or 'Inconclusive'.
  final String prediction;
  final double? score;
  final double threshold;
  final double? ph;
  final String modelVersion;

  Map<String, Object> toJson() => {
    'part': part,
    'prediction': prediction,
    'score': ?score,
    'threshold': threshold,
    'ph': ?ph,
    'modelVersion': modelVersion,
  };
}

/// Asks the `explain-result` Supabase Edge Function for a plain-language
/// explanation. The DeepSeek key lives only on the server.
class ExplainService {
  ExplainService({http.Client? client, Future<String?> Function()? idToken})
    : _client = client ?? http.Client(),
      _idToken =
          idToken ??
          (() async => FirebaseAuth.instance.currentUser?.getIdToken());

  final http.Client _client;
  final Future<String?> Function() _idToken;

  Future<String> explain(ExplainRequest request) async {
    if (!SupabaseConfig.isValid) {
      throw ExplainException('Explanations need the Supabase settings.');
    }
    final token = await _idToken();
    if (token == null) throw ExplainException('Sign in first.');
    final http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('${SupabaseConfig.url}/functions/v1/explain-result'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
              'apikey': SupabaseConfig.publishableKey,
            },
            body: jsonEncode(request.toJson()),
          )
          .timeout(const Duration(seconds: 60));
    } on Object {
      throw ExplainException(
        'Could not reach the server. Check your connection.',
      );
    }
    return parseResponse(res.statusCode, res.body);
  }

  static String parseResponse(int status, String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw ExplainException('Unexpected server response ($status).');
    }
    if (decoded is Map && decoded['error'] is Map) {
      throw ExplainException(
        '${(decoded['error'] as Map)['message'] ?? 'Request refused.'}',
      );
    }
    final text = decoded is Map && decoded['result'] is Map
        ? (decoded['result'] as Map)['text']
        : null;
    if (status == 200 && text is String && text.trim().isNotEmpty) {
      return text.trim();
    }
    throw ExplainException('Unexpected server response ($status).');
  }
}
