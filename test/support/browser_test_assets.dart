import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// Flutter's browser unit-test binding has no native flutter/assets responder.
/// Fetch actual bundled bytes through the isolated test server instead. This
/// adapter is test-only; production uses the ordinary engine asset bundle.
void configureBrowserTestAssets() {
  if (!kIsWeb) return;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMessageHandler('flutter/assets', (message) async {
        if (message == null) return null;
        final key = utf8.decode(
          message.buffer.asUint8List(
            message.offsetInBytes,
            message.lengthInBytes,
          ),
        );
        final response = await http.get(Uri.base.resolve('/assets/$key'));
        if (response.statusCode != 200) {
          throw StateError(
            'Test asset $key returned HTTP ${response.statusCode}.',
          );
        }
        return ByteData.sublistView(response.bodyBytes);
      });
}
