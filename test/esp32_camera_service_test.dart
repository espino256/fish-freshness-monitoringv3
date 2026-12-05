import 'dart:async';
import 'dart:typed_data';

import 'package:aqua_sense/services/camera_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

void main() {
  Uint8List validJpeg() {
    final image = img.Image(width: 200, height: 200);
    img.fill(image, color: img.ColorRgb8(40, 110, 160));
    return Uint8List.fromList(img.encodeJpg(image));
  }

  http.StreamedResponse response(
    List<int> bytes, {
    int status = 200,
    String type = 'image/jpeg',
  }) => http.StreamedResponse(
    Stream<List<int>>.value(bytes),
    status,
    headers: {'content-type': type},
  );

  CameraService service(
    _StubClient client, {
    Duration timeout = const Duration(seconds: 8),
    bool secured = true,
  }) => CameraService(
    'http://192.168.1.11:81',
    'http://192.168.1.11',
    secured ? 'camera-password-long-enough' : '',
    secured: secured,
    captureUrl: 'http://192.168.1.11/capture',
    client: client,
    requestTimeout: timeout,
    retryDelay: Duration.zero,
  );

  test(
    'accepts a real JPEG snapshot and verifies the image dimensions',
    () async {
      final client = _StubClient((_) async => response(validJpeg()));
      final camera = service(client);
      final bytes = await camera.capture();
      expect(bytes, validJpeg());
      expect(client.requests, 1);
      expect(client.lastRequest!.url.toString(), 'http://192.168.1.11/capture');
      expect(client.lastRequest!.headers['Authorization'], isNotNull);
      camera.close();
    },
  );

  test('connection test reports only after a validated snapshot', () async {
    final client = _StubClient((_) async => response(validJpeg()));
    final camera = service(client);
    await camera.testConnection();
    expect(client.requests, 1);
    camera.close();
  });

  test(
    'Standard Arduino snapshot uses port 80 without Authorization',
    () async {
      final client = _StubClient((_) async => response(validJpeg()));
      final camera = service(client, secured: false);
      final bytes = await camera.capture();
      expect(bytes, isNotEmpty);
      expect(camera.streamBase.port, 81);
      expect(camera.controlBase.port, 80);
      expect(camera.captureUri.toString(), 'http://192.168.1.11/capture');
      expect(client.lastRequest!.method, 'GET');
      expect(client.lastRequest!.headers.containsKey('Authorization'), isFalse);
      camera.close();
    },
  );

  test('snapshot defaults to the control port, not the stream port', () async {
    final client = _StubClient((_) async => response(validJpeg()));
    final camera = CameraService(
      'http://192.168.1.11:81',
      'http://192.168.1.11',
      '',
      secured: false,
      client: client,
    );
    await camera.capture();
    expect(camera.captureUri.port, 80);
    expect(client.lastRequest!.url.path, '/capture');
    camera.close();

    expect(
      () => CameraService(
        'http://192.168.1.11:81',
        'http://192.168.1.11',
        '',
        secured: false,
        captureUrl: 'http://192.168.1.11:81/capture',
      ),
      throwsFormatException,
    );
  });

  test(
    'control request respects secured and standard authentication modes',
    () async {
      final standardClient = _StubClient((_) async => response([]));
      final standard = service(standardClient, secured: false);
      await standard.control('flash', 0);
      expect(standardClient.lastRequest!.url.port, 80);
      expect(
        standardClient.lastRequest!.headers.containsKey('Authorization'),
        isFalse,
      );
      standard.close();

      final securedClient = _StubClient((_) async => response([]));
      final secured = service(securedClient);
      await secured.control('flash', 0);
      expect(
        securedClient.lastRequest!.headers['Authorization'],
        startsWith('Basic '),
      );
      secured.close();
    },
  );

  test(
    'standard and secured stream requests use only their selected auth mode',
    () async {
      for (final securedMode in [false, true]) {
        final streamClient = _StubClient(
          (_) async => response(
            validJpeg(),
            type: 'multipart/x-mixed-replace; boundary=frame',
          ),
        );
        final camera = CameraService(
          'http://192.168.1.11:81',
          'http://192.168.1.11',
          securedMode ? 'camera-password-long-enough' : '',
          secured: securedMode,
          captureUrl: 'http://192.168.1.11/capture',
          client: _StubClient((_) async => response([])),
          streamClientFactory: () => streamClient,
        );
        await camera.frames().first;
        expect(streamClient.lastRequest!.url.port, 81);
        expect(
          streamClient.lastRequest!.headers.containsKey('Authorization'),
          securedMode,
        );
        camera.close();
      }
    },
  );

  test('rejects public, malformed, credentialed, and cross-host URLs', () {
    for (final url in [
      'http://example.com',
      'file:///camera',
      'http://user:secret@192.168.1.11',
      'http://192.168.1.11/path',
    ]) {
      expect(
        () => CameraService(url, 'http://192.168.1.11:81', 'password'),
        throwsFormatException,
      );
    }
    expect(
      () => CameraService(
        'http://192.168.1.11',
        'http://192.168.1.12:81',
        'password',
      ),
      throwsFormatException,
    );
  });

  test(
    'rejects offline status, non-JPEG MIME, and corrupt JPEG bytes',
    () async {
      for (final client in [
        _StubClient((_) async => response([], status: 503)),
        _StubClient((_) async => response(validJpeg(), type: 'text/html')),
        _StubClient((_) async => response([0xff, 0xd8, 1, 2, 0xff, 0xd9])),
      ]) {
        final camera = service(client);
        await expectLater(camera.capture(), throwsA(anything));
        camera.close();
      }
    },
  );

  test('rejects snapshots larger than the configured size limit', () async {
    final oversized = List<int>.filled(JpegFrames.maxBytes + 1, 0);
    oversized[0] = 0xff;
    oversized[1] = 0xd8;
    oversized[oversized.length - 2] = 0xff;
    oversized[oversized.length - 1] = 0xd9;
    final camera = service(_StubClient((_) async => response(oversized)));
    await expectLater(camera.capture(), throwsFormatException);
    camera.close();
  });

  test('coalesces concurrent captures into one HTTP request', () async {
    final gate = Completer<http.StreamedResponse>();
    final client = _StubClient((_) => gate.future);
    final camera = service(client);
    final first = camera.capture();
    final second = camera.capture();
    expect(identical(first, second), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(client.requests, 1);
    gate.complete(response(validJpeg()));
    await Future.wait([first, second]);
    camera.close();
  });

  test('times out with one controlled retry', () async {
    final client = _StubClient((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      return response(validJpeg());
    });
    final camera = service(client, timeout: const Duration(milliseconds: 2));
    await expectLater(camera.capture(), throwsStateError);
    expect(client.requests, 2);
    camera.close();
  });
}

class _StubClient extends http.BaseClient {
  _StubClient(this.responder);
  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  responder;
  int requests = 0;
  http.BaseRequest? lastRequest;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requests++;
    lastRequest = request;
    return responder(request);
  }
}
