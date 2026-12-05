import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

/// Incremental JPEG extraction with a strict buffer cap, including split markers.
class JpegFrames {
  final List<int> _buffer = [];
  static const maxBytes = 2 * 1024 * 1024;
  List<Uint8List> add(List<int> chunk) {
    if (chunk.length + _buffer.length > maxBytes) {
      _buffer.clear();
      throw const FormatException(
        'Camera frame exceeds 2 MiB. Lower the resolution.',
      );
    }
    _buffer.addAll(chunk);
    final frames = <Uint8List>[];
    while (true) {
      var start = -1;
      for (var i = 0; i + 1 < _buffer.length; i++) {
        if (_buffer[i] == 255 && _buffer[i + 1] == 216) {
          start = i;
          break;
        }
      }
      if (start < 0) {
        final last = _buffer.isNotEmpty ? _buffer.last : 0;
        _buffer.clear();
        if (last == 255) _buffer.add(last);
        break;
      }
      if (start > 0) _buffer.removeRange(0, start);
      var end = -1;
      for (var i = 2; i + 1 < _buffer.length; i++) {
        if (_buffer[i] == 255 && _buffer[i + 1] == 217) {
          end = i + 2;
          break;
        }
      }
      if (end < 0) break;
      frames.add(Uint8List.fromList(_buffer.sublist(0, end)));
      _buffer.removeRange(0, end);
    }
    return frames;
  }
}

class CameraService {
  CameraService(
    String streamUrl,
    String controlUrl,
    String token, {
    this.secured = true,
    String? captureUrl,
    http.Client? client,
    http.Client Function()? streamClientFactory,
    this.requestTimeout = const Duration(seconds: 8),
    this.retryDelay = const Duration(milliseconds: 250),
  }) : streamClientFactory = streamClientFactory ?? http.Client.new,
       streamBase = _base(streamUrl),
       controlBase = _control(streamUrl, controlUrl),
       captureUri = _capture(
         captureUrl ??
             '${controlUrl.trim().replaceFirst(RegExp(r'/+$'), '')}/capture',
         controlUrl,
       ),
       _authorization = secured
           ? 'Basic ${base64Encode(utf8.encode('camera:$token'))}'
           : '',
       _controlClient = client ?? http.Client();
  final Uri streamBase, controlBase, captureUri;
  final String _authorization;
  final bool secured;
  final http.Client Function() streamClientFactory;
  final Duration requestTimeout, retryDelay;
  http.Client? _streamClient;
  bool _closed = false;
  final http.Client _controlClient;
  Future<Uint8List>? _captureInFlight;
  bool _streamLogStarted = false;

  String _safeEndpoint(Uri uri) => Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: uri.path,
  ).toString();

  void _log(
    String stage, {
    required Uri endpoint,
    int? status,
    String? mime,
    Duration? elapsed,
    Object? error,
  }) {
    final fields = <String>['endpoint=${_safeEndpoint(endpoint)}'];
    if (status != null) fields.add('http=$status');
    if (mime != null && mime.isNotEmpty) fields.add('mime=$mime');
    if (elapsed != null) fields.add('elapsed_ms=${elapsed.inMilliseconds}');
    if (error != null) fields.add('reason=$error');
    debugPrint('$stage ${fields.join(' ')}');
  }

  static Uri _control(String streamUrl, String controlUrl) {
    final stream = _base(streamUrl);
    final control = _base(controlUrl);
    if (stream.scheme != control.scheme || stream.host != control.host) {
      throw const FormatException(
        'Stream and control URLs must use the same local camera.',
      );
    }
    return control;
  }

  static Uri _capture(String input, String controlUrl) {
    final uri = Uri.tryParse(input.trim());
    final base = _base(controlUrl);
    if (uri == null ||
        uri.path != '/capture' ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty ||
        uri.host != base.host ||
        uri.scheme != base.scheme ||
        uri.port != base.port) {
      throw const FormatException(
        'Capture endpoint must use the control port on the same local camera and end in /capture.',
      );
    }
    return uri;
  }

  static Uri _base(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !['', '/'].contains(uri.path)) {
      throw const FormatException(
        'Enter a camera base URL, e.g. http://192.168.1.11.',
      );
    }
    final octets = uri.host.split('.').map(int.tryParse).toList();
    final privateIp =
        octets.length == 4 &&
        octets.every((n) => n != null && n >= 0 && n <= 255) &&
        (octets[0] == 10 ||
            octets[0] == 192 && octets[1] == 168 ||
            octets[0] == 172 && octets[1]! >= 16 && octets[1]! <= 31);
    if (!privateIp && !uri.host.endsWith('.local')) {
      throw const FormatException(
        'Camera URLs must resolve to a private LAN IP or .local hostname.',
      );
    }
    return uri;
  }

  Stream<Uint8List> frames() async* {
    if (_closed) throw StateError('Camera is closed.');
    final client = streamClientFactory();
    _streamClient?.close();
    _streamClient = client;
    final stopwatch = Stopwatch()..start();
    final endpoint = streamBase.resolve('/stream');
    _streamLogStarted = true;
    _log('CAMERA_STREAM_CONNECTING', endpoint: endpoint);
    var firstFrame = true;
    try {
      final request = http.Request('GET', endpoint);
      if (secured) request.headers['Authorization'] = _authorization;
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 8));
      final mime = response.headers['content-type'] ?? '';
      _log(
        'CAMERA_STREAM_RESPONSE',
        endpoint: endpoint,
        status: response.statusCode,
        mime: mime,
        elapsed: stopwatch.elapsed,
      );
      if (response.statusCode != 200) {
        throw StateError('Camera stream returned HTTP ${response.statusCode}.');
      }
      if (!mime.toLowerCase().startsWith('multipart/x-mixed-replace')) {
        throw FormatException(
          'Camera stream returned unsupported content type: ${mime.isEmpty ? 'missing' : mime}.',
        );
      }
      final parser = JpegFrames();
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 10),
      )) {
        for (final frame in parser.add(chunk)) {
          if (firstFrame) {
            firstFrame = false;
            _log(
              'CAMERA_STREAM_FIRST_FRAME',
              endpoint: endpoint,
              status: response.statusCode,
              mime: mime,
              elapsed: stopwatch.elapsed,
            );
            _log(
              'CAMERA_STREAM_CONNECTED',
              endpoint: endpoint,
              status: response.statusCode,
              mime: mime,
              elapsed: stopwatch.elapsed,
            );
          }
          yield frame;
        }
      }
      if (!_closed) {
        throw StateError('Camera disconnected. Reconnect to resume.');
      }
    } on Object catch (error) {
      if (!_closed) {
        _log(
          'CAMERA_STREAM_FAILED',
          endpoint: endpoint,
          elapsed: stopwatch.elapsed,
          error: error,
        );
      }
      rethrow;
    } finally {
      client.close();
      if (_streamClient == client) _streamClient = null;
      if (_streamLogStarted) {
        _log(
          'CAMERA_STREAM_DISCONNECTED',
          endpoint: endpoint,
          elapsed: stopwatch.elapsed,
        );
        _streamLogStarted = false;
      }
    }
  }

  Future<Uint8List> capture() {
    if (_closed) return Future.error(StateError('Camera is closed.'));
    if (_captureInFlight == null) {
      _log('CAMERA_SNAPSHOT_STARTED', endpoint: captureUri);
    }
    return _captureInFlight ??= _captureWithRetry().whenComplete(
      () => _captureInFlight = null,
    );
  }

  Future<void> testConnection() async {
    await capture();
  }

  Future<Uint8List> _captureWithRetry() async {
    final stopwatch = Stopwatch()..start();
    Object? failure;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final result = await _captureOnce();
        _log(
          'CAMERA_SNAPSHOT_SUCCESS',
          endpoint: captureUri,
          elapsed: stopwatch.elapsed,
        );
        return result;
      } on TimeoutException catch (error) {
        failure = error;
      } on http.ClientException catch (error) {
        failure = error;
      } on Object catch (error) {
        _log(
          'CAMERA_SNAPSHOT_FAILED',
          endpoint: captureUri,
          elapsed: stopwatch.elapsed,
          error: error,
        );
        rethrow;
      }
      if (attempt == 0) await Future<void>.delayed(retryDelay);
    }
    final error = StateError(
      'Camera snapshot failed after one retry: $failure',
    );
    _log(
      'CAMERA_SNAPSHOT_FAILED',
      endpoint: captureUri,
      elapsed: stopwatch.elapsed,
      error: error,
    );
    throw error;
  }

  Future<Uint8List> _captureOnce() async {
    final request = http.Request('GET', captureUri);
    if (secured) request.headers['Authorization'] = _authorization;
    final response = await _controlClient.send(request).timeout(requestTimeout);
    final mime = response.headers['content-type'] ?? '';
    _log(
      'CAMERA_SNAPSHOT_RESPONSE',
      endpoint: captureUri,
      status: response.statusCode,
      mime: mime,
    );
    if (response.statusCode != 200) {
      throw StateError('Snapshot failed (HTTP ${response.statusCode}).');
    }
    final contentType = (response.headers['content-type'] ?? '').toLowerCase();
    if (contentType.split(';').first.trim() != 'image/jpeg') {
      throw const FormatException('Camera response is not image/jpeg.');
    }
    final bytes = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in response.stream.timeout(requestTimeout)) {
      total += chunk.length;
      if (total > JpegFrames.maxBytes) {
        throw const FormatException('Camera JPEG exceeds 2 MiB.');
      }
      bytes.add(chunk);
    }
    final body = bytes.takeBytes();
    if (body.length < 4 ||
        body[0] != 0xff ||
        body[1] != 0xd8 ||
        body[body.length - 2] != 0xff ||
        body.last != 0xd9) {
      throw const FormatException('Camera response contains a corrupted JPEG.');
    }
    final decoder = img.JpegDecoder();
    final info = decoder.startDecode(body);
    if (info == null ||
        info.width < 100 ||
        info.height < 100 ||
        info.width * info.height > 16000000) {
      throw const FormatException(
        'Camera JPEG dimensions are unsupported or invalid.',
      );
    }
    try {
      decoder.decodeFrame(0);
    } on Object {
      throw const FormatException(
        'Camera JPEG is corrupted and cannot be decoded.',
      );
    }
    return body;
  }

  Future<void> control(String name, int value) async {
    final uri = controlBase
        .resolve('/control')
        .replace(queryParameters: {'var': name, 'val': '$value'});
    final response = await _controlClient
        .get(uri, headers: secured ? {'Authorization': _authorization} : {})
        .timeout(requestTimeout);
    if (response.statusCode != 200) {
      throw StateError('Camera control failed (HTTP ${response.statusCode}).');
    }
  }

  void close() {
    _closed = true;
    if (_streamClient != null || _streamLogStarted) {
      _log(
        'CAMERA_STREAM_DISCONNECTED',
        endpoint: streamBase.resolve('/stream'),
      );
      _streamLogStarted = false;
    }
    _streamClient?.close();
    _controlClient.close();
  }
}

typedef CameraServiceFactory =
    CameraService Function(
      String streamUrl,
      String controlUrl,
      String token, {
      required bool secured,
      String? captureUrl,
    });

CameraService createCameraService(
  String streamUrl,
  String controlUrl,
  String token, {
  required bool secured,
  String? captureUrl,
}) => CameraService(
  streamUrl,
  controlUrl,
  token,
  secured: secured,
  captureUrl: captureUrl,
);
