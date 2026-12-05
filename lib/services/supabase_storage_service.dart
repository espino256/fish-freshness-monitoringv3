import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_info.dart';
import 'human_inspection_access.dart';
import '../core/config/supabase_config.dart';
import '../models/visual_inspection.dart';

class StoredInspectionImage {
  const StoredInspectionImage({
    required this.bucket,
    required this.objectPath,
    required this.contentType,
    required this.sizeBytes,
    required this.sha256,
  });

  final String bucket;
  final String objectPath;
  final String contentType;
  final int sizeBytes;
  final String sha256;

  Map<String, Object> toJson() => {
    'provider': 'supabase',
    'bucket': bucket,
    'objectPath': objectPath,
    'contentType': contentType,
    'sizeBytes': sizeBytes,
    'sha256': sha256,
  };
}

/// Firebase remains the identity provider; Supabase stores private image bytes.
class SupabaseStorageService {
  SupabaseStorageService._();
  static bool _initialized = false;
  static Future<bool>? _initializing;
  static const maxBytes = 10 * 1024 * 1024;
  static const signedUrlTtl = Duration(seconds: 300);
  static bool get isConfigured => SupabaseConfig.isValid && _initialized;

  static void _log(String stage, String outcome, [String? detail]) {
    // Never pass tokens, keys, signed URLs, email addresses, or raw server
    // errors here. Details are fixed diagnostic labels only.
    debugPrint(
      '[${AppInfo.name}][$stage] $outcome${detail == null ? '' : ' ($detail)'}',
    );
  }

  static void _logStorageException(String operation, StorageException error) {
    _log('SUPABASE_STORAGE', 'failed', '$operation request rejected');
  }

  static Future<bool> initialize() async {
    if (_initialized) return true;
    return _initializing ??= _initialize().whenComplete(
      () => _initializing = null,
    );
  }

  static Future<bool> _initialize() async {
    if (!SupabaseConfig.isValid) {
      final missing = <String>[
        if (SupabaseConfig.url.isEmpty) 'SUPABASE_URL',
        if (SupabaseConfig.publishableKey.isEmpty) 'SUPABASE_PUBLISHABLE_KEY',
        if (SupabaseConfig.url.isNotEmpty &&
            SupabaseConfig.publishableKey.isNotEmpty)
          'invalid configuration',
      ];
      _log(
        'SUPABASE_CONFIGURATION',
        'failed',
        'missing/invalid: ${missing.join(', ')}',
      );
      return false;
    }
    if (_initialized) return true;
    try {
      await Supabase.initialize(
        url: SupabaseConfig.url,
        publishableKey: SupabaseConfig.publishableKey,
        debug: false,
        accessToken: () async =>
            await FirebaseAuth.instance.currentUser?.getIdToken(),
      );
      _initialized = true;
      _log(
        'SUPABASE_CONFIGURATION',
        'ready',
        'host: ${Uri.parse(SupabaseConfig.url).host}',
      );
      return true;
    } on Object catch (error) {
      _log('SUPABASE_CONFIGURATION', 'failed', _safeErrorType(error));
      rethrow;
    }
  }

  static SupabaseClient get _client {
    if (!isConfigured) {
      throw StateError(
        'Private image storage is unavailable. Start ${AppInfo.name} with '
        'SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY from supabase/.env.',
      );
    }
    return Supabase.instance.client;
  }

  static Future<void> _requireHumanInspector(String uid) async {
    await HumanInspectionAccess.require(uid);
    if (!await initialize()) {
      throw StateError(
        'Private image storage needs valid SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY in this build.',
      );
    }
  }

  static String _safeErrorType(Object error) =>
      error is StateError ? 'account or setup check failed' : 'request failed';

  static String _partFolder(FishPart part) => switch (part) {
    FishPart.gills => 'gills',
    FishPart.eyes => 'eyes',
    FishPart.skinScales => 'scales',
  };

  static String _safeSegment(String value, String label) {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(value) ||
        value == '.' ||
        value == '..') {
      throw ArgumentError.value(value, label, 'Invalid identifier.');
    }
    return value;
  }

  static Uint8List prepareImage(Uint8List bytes) {
    _log('IMAGE_PREPARATION', 'started');
    if (bytes.isEmpty || bytes.length > maxBytes) {
      _log('IMAGE_PREPARATION', 'failed', 'input size invalid');
      throw FormatException('Choose a valid image no larger than 10 MiB.');
    }
    if (!_hasSupportedSignature(bytes)) {
      _log('IMAGE_PREPARATION', 'failed', 'unsupported image signature');
      throw const FormatException('Choose a JPEG, PNG, or WebP image.');
    }
    img.Image? original;
    try {
      original = img.decodeImage(bytes);
    } on Object {
      _log('IMAGE_PREPARATION', 'failed', 'image decode failed');
      throw const FormatException(
        'The selected image is corrupted or unsupported.',
      );
    }
    if (original == null ||
        original.width > 16000 ||
        original.height > 16000 ||
        original.width * original.height > 40000000) {
      _log('IMAGE_PREPARATION', 'failed', 'image decode failed');
      throw const FormatException(
        'The selected image is corrupted or unsupported.',
      );
    }
    var image = img.bakeOrientation(original);
    final longest = image.width > image.height ? image.width : image.height;
    if (longest > 1600) {
      image = img.copyResize(
        image,
        width: image.width >= image.height ? 1600 : null,
        height: image.height > image.width ? 1600 : null,
        interpolation: img.Interpolation.average,
      );
    }
    // Re-encoding strips EXIF/GPS metadata. Keep high detail for visual review.
    final optimized = Uint8List.fromList(
      img.encodeJpg(
        img.Image.fromBytes(
          width: image.width,
          height: image.height,
          bytes: image.getBytes(order: img.ChannelOrder.rgb).buffer,
          numChannels: 3,
        ),
        quality: 85,
      ),
    );
    if (optimized.isEmpty || optimized.length > maxBytes) {
      _log('IMAGE_PREPARATION', 'failed', 'optimized image size invalid');
      throw const FormatException('Optimized image exceeds the 10 MiB limit.');
    }
    return optimized;
  }

  static Future<StoredInspectionImage> uploadInspectionImage({
    required Uint8List bytes,
    required String uid,
    required String inspectionId,
    required FishPart part,
    void Function(String)? onStatus,
  }) async {
    await _requireHumanInspector(uid);
    final userId = _safeSegment(uid, 'uid');
    final id = _safeSegment(inspectionId, 'inspectionId');
    final optimized = prepareImage(bytes);
    final path = '$userId/${_partFolder(part)}/$id.jpg';
    final hash = sha256.convert(optimized).toString();
    _log(
      'IMAGE_PREPARATION',
      'success',
      'type=image/jpeg bytes=${optimized.length} bucket=${SupabaseConfig.bucket} path-shape=${_partFolder(part)}',
    );
    _log(
      'SUPABASE_UPLOAD_STARTED',
      'started',
      'bucket=${SupabaseConfig.bucket} upsert=false bytes=${optimized.length} type=image/jpeg',
    );
    onStatus?.call('Uploading image');
    try {
      await _client.storage
          .from(SupabaseConfig.bucket)
          .uploadBinary(
            path,
            optimized,
            fileOptions: const FileOptions(
              contentType: 'image/jpeg',
              upsert: false,
              cacheControl: '3600',
            ),
          )
          .timeout(const Duration(seconds: 45));
      _log(
        'SUPABASE_UPLOAD_RESPONSE',
        'success',
        'server accepted upload response',
      );
    } on StorageException catch (error) {
      _logStorageException('upload', error);
      // A retry after a lost response may encounter the same deterministic
      // path. Adopt only if its bytes hash to the exact expected content.
      try {
        _log(
          'SUPABASE_READBACK_STARTED',
          'started',
          'duplicate/retry verification',
        );
        final existing = await _client.storage
            .from(SupabaseConfig.bucket)
            .download(path)
            .timeout(const Duration(seconds: 15));
        if (sha256.convert(existing).toString() == hash) {
          _log(
            'SUPABASE_READBACK_SUCCESS',
            'success',
            'existing object retrieved',
          );
          _log('IMAGE_HASH_VERIFICATION', 'success', 'expected hash matched');
          _log(
            'SUPABASE_UPLOAD_SUCCESS',
            'success',
            'duplicate object verified after upload response error',
          );
          return StoredInspectionImage(
            bucket: SupabaseConfig.bucket,
            objectPath: path,
            contentType: 'image/jpeg',
            sizeBytes: existing.length,
            sha256: hash,
          );
        }
        throw StateError('An image already exists at this inspection path.');
      } on StorageException catch (readError) {
        _logStorageException('readback', readError);
        throw StateError(_storageMessage(readError));
      } on StateError {
        _log(
          'SUPABASE_UPLOAD_SUCCESS',
          'failed',
          'existing object did not match expected image',
        );
        rethrow;
      } on Object {
        _log(
          'SUPABASE_UPLOAD_SUCCESS',
          'failed',
          'could not confirm existing object after upload response error',
        );
        throw StateError(
          'The image upload could not be confirmed. Check your connection and retry.',
        );
      }
    } on StateError catch (error) {
      _log('SUPABASE_UPLOAD_FAILED', 'failed', _safeErrorType(error));
      rethrow;
    } on Object {
      _log('SUPABASE_UPLOAD_FAILED', 'failed', 'upload request failed');
      throw StateError(
        'Image storage is unavailable or the upload could not be confirmed. '
        'Check your connection and private bucket access, then retry.',
      );
    }
    _log('SUPABASE_UPLOAD_RESPONSE', 'success', 'upload response received');
    _log('SUPABASE_READBACK_STARTED', 'started', 'confirming uploaded object');
    onStatus?.call('Verifying image');
    late Uint8List confirmed;
    try {
      confirmed = await _client.storage
          .from(SupabaseConfig.bucket)
          .download(path)
          .timeout(const Duration(seconds: 45));
      _log('SUPABASE_READBACK_SUCCESS', 'success', 'private object downloaded');
    } on StorageException catch (error) {
      _logStorageException('readback', error);
      throw StateError(_storageMessage(error));
    } on Object {
      _log('SUPABASE_READBACK_FAILED', 'failed', 'download request failed');
      throw StateError(
        'Upload was accepted, but the image could not be read back.',
      );
    }
    final hashMatches = sha256.convert(confirmed).toString() == hash;
    _log(
      'IMAGE_HASH_VERIFICATION',
      hashMatches ? 'success' : 'failed',
      hashMatches ? 'expected hash matched' : 'downloaded object hash mismatch',
    );
    if (!hashMatches) {
      throw StateError('Upload was accepted, but image verification failed.');
    }
    _log('SUPABASE_UPLOAD_SUCCESS', 'success', 'uploaded object confirmed');
    // Ensure logout/account switching during a request cannot create mismatched metadata.
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      // The owner-scoped outbox retains this object for reconciliation/retry.
      throw StateError('The account changed during upload. Sign in and retry.');
    }
    return StoredInspectionImage(
      bucket: SupabaseConfig.bucket,
      objectPath: path,
      contentType: 'image/jpeg',
      sizeBytes: optimized.length,
      sha256: hash,
    );
  }

  static bool _hasSupportedSignature(Uint8List bytes) {
    final jpeg =
        bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff;
    const png = [137, 80, 78, 71, 13, 10, 26, 10];
    final isPng =
        bytes.length >= png.length &&
        List<int>.generate(png.length, (index) => bytes[index]).join(',') ==
            png.join(',');
    final isWebp =
        bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP';
    return jpeg || isPng || isWebp;
  }

  static Future<String> createSignedUrl(String objectPath) async {
    await _requireHumanInspector(_validateOwnedPath(objectPath));
    try {
      return await _client.storage
          .from(SupabaseConfig.bucket)
          .createSignedUrl(objectPath, signedUrlTtl.inSeconds)
          .timeout(const Duration(seconds: 15));
    } on StorageException catch (error) {
      throw StateError(_storageMessage(error));
    }
  }

  static Future<Uint8List> download(String objectPath) async {
    await _requireHumanInspector(_validateOwnedPath(objectPath));
    try {
      return await _client.storage
          .from(SupabaseConfig.bucket)
          .download(objectPath)
          .timeout(const Duration(seconds: 30));
    } on StorageException catch (error) {
      throw StateError(_storageMessage(error));
    }
  }

  /// Confirms a retry's existing private image before treating its Firebase
  /// metadata row as a completed save.
  static Future<bool> verifyExistingInspectionImage({
    required String uid,
    required String objectPath,
    required String expectedSha256,
  }) async {
    await _requireHumanInspector(uid);
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('Sign in with the owning account before retrying.');
    }
    await _requireHumanInspector(_validateOwnedPath(objectPath));
    try {
      final bytes = await _client.storage
          .from(SupabaseConfig.bucket)
          .download(objectPath)
          .timeout(const Duration(seconds: 45));
      final matches = sha256.convert(bytes).toString() == expectedSha256;
      _log(
        'SUPABASE_UPLOAD_SUCCESS',
        matches ? 'success' : 'failed',
        matches
            ? 'existing retry object and hash verified'
            : 'existing retry object hash mismatch',
      );
      return matches;
    } on StorageException catch (error) {
      _log(
        'SUPABASE_UPLOAD_SUCCESS',
        'failed',
        'existing retry object unavailable',
      );
      throw StateError(_storageMessage(error));
    } on Object {
      _log(
        'SUPABASE_UPLOAD_SUCCESS',
        'failed',
        'could not verify existing retry object',
      );
      throw StateError(
        'The saved image could not be verified. Check your connection and retry.',
      );
    }
  }

  static Future<void> delete(String objectPath) async {
    await _requireHumanInspector(_validateOwnedPath(objectPath));
    try {
      await _client.storage.from(SupabaseConfig.bucket).remove([objectPath]);
      _log('ORPHAN_IMAGE_CLEANUP', 'success', 'unreferenced object removed');
    } on StorageException catch (error) {
      _log('ORPHAN_IMAGE_CLEANUP', 'failed', 'storage rejected removal');
      throw StateError(_storageMessage(error));
    }
  }

  static String _validateOwnedPath(String path) {
    final user = FirebaseAuth.instance.currentUser;
    final segments = path.split('/');
    if (user == null ||
        segments.length != 3 ||
        !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(segments.first) ||
        !const {
          'gills',
          'eyes',
          'scales',
          'whole-fish',
        }.contains(segments[1]) ||
        !RegExp(r'^[A-Za-z0-9_-]{1,128}\.jpg$').hasMatch(segments[2])) {
      throw ArgumentError.value(
        path,
        'objectPath',
        'Invalid private image path.',
      );
    }
    return user.uid;
  }

  static String _storageMessage(StorageException error) {
    final message = error.message.toLowerCase();
    if (message.contains('bucket')) {
      return 'The private image bucket is missing or unavailable.';
    }
    if (message.contains('permission') || message.contains('policy')) {
      return 'Image access was denied. Check verified account access and storage policies.';
    }
    if (message.contains('not found')) {
      return 'The stored image is no longer available.';
    }
    return 'Image storage failed. Check your connection and retry.';
  }
}
