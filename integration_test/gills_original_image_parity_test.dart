import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:aqua_sense/models/experimental_ai.dart';
import 'package:aqua_sense/models/visual_inspection.dart';
import 'package:aqua_sense/services/ai/ai_runtime.dart';
import 'package:aqua_sense/services/ai/ai_runtime_native.dart';
import 'package:aqua_sense/services/visual_inspection_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_litert/flutter_litert.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/original_parity_contract.dart';

/// Separate diagnostic entry point. No Firebase/Supabase initialization or writes.
/// Missing original fixtures fail explicitly; synthetic fixtures cannot satisfy
/// this acceptance task merely by passing the earlier native smoke test.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const referenceUrl = String.fromEnvironment(
    'AQUASENSE_ORIGINAL_REFERENCE_URL',
  );
  testWidgets(
    'original fish-image Gills V3 parity on actual Android',
    (tester) async {
      await tester.runAsync(() async {
        expect(
          Platform.isAndroid,
          isTrue,
          reason: 'Run this acceptance entry point on Android.',
        );
        expect(
          referenceUrl,
          isNotEmpty,
          reason:
              'Export unchanged original files and provide AQUASENSE_ORIGINAL_REFERENCE_URL.',
        );
        final manifestUri = Uri.parse(referenceUrl);
        expect(
          ['127.0.0.1', 'localhost'],
          contains(manifestUri.host),
          reason: 'Use the loopback bundle server with adb reverse.',
        );
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 15);
        AiRuntime? runtime;
        final results = <Map<String, Object?>>[];
        try {
          final manifestBytes = await _fetch(client, manifestUri, 1024 * 1024);
          final reference =
              jsonDecode(utf8.decode(manifestBytes)) as Map<String, dynamic>;
          validateOriginalReference(reference);
          final source = await _fetch(
            client,
            referenceAssetUri(
              manifestUri,
              reference['preprocessing_source_path'] as String,
            ),
            1024 * 1024,
          );
          expect(
            sha256.convert(source).toString(),
            reference['preprocessing_source_sha256'],
          );
          final bytes = await loadModelBytes(ExperimentalFishModel.gills);
          final metadata = await Isolate.run(
            () => _actualTensorMetadata(bytes),
          );
          runtime = await createAiRuntime(ExperimentalFishModel.gills);
          for (final raw in reference['samples'] as List) {
            final sample = Map<String, dynamic>.from(raw as Map);
            final image = await _fetch(
              client,
              referenceAssetUri(manifestUri, sample['image_path'] as String),
              10 * 1024 * 1024,
            );
            expect(sha256.convert(image).toString(), sample['image_sha256']);
            final tensorBytes = await _fetch(
              client,
              referenceAssetUri(manifestUri, sample['tensor_path'] as String),
              224 * 224 * 3 * 4,
            );
            expect(
              sha256.convert(tensorBytes).toString(),
              sample['tensor_sha256'],
            );
            expect(tensorBytes.length, 224 * 224 * 3 * 4);
            expect(sample['tensor_shape'], [1, 224, 224, 3]);
            expect(sample['tensor_dtype'], 'float32_little_endian');
            final canonical = Float32List(224 * 224 * 3);
            final view = ByteData.sublistView(tensorBytes);
            for (var i = 0; i < canonical.length; i++) {
              canonical[i] = view.getFloat32(i * 4, Endian.little);
              expect(
                canonical[i].isFinite &&
                    canonical[i] >= 0 &&
                    canonical[i] <= 255,
                isTrue,
              );
            }
            final scores = (sample['scores'] as List)
                .map((n) => (n as num).toDouble())
                .toList();
            expect(
              experimentalDecision(scores),
              sample['experimental_decision'],
            );
            expect(rawReferenceClass(scores), sample['raw_class']);
            final canonicalOutput = await runtime.run(canonical);
            expect(
              isSoftmaxDistribution(
                canonicalOutput.scores,
                canonicalOutput.shape,
              ),
              isTrue,
            );
            final canonicalDifference = numericalDifference(
              scores,
              canonicalOutput.scores,
              .0001,
            );
            final request = VisualInspectionRequest(image, FishPart.gills);
            final preview = VisualInspectionService.preview(request);
            final prepared = VisualInspectionService.prepare(request);
            final row = <String, Object?>{
              'sample_id': sample['id'],
              'input_image_sha256': sha256.convert(image).toString(),
              'reference_orientation': sample['orientation'],
              'flutter_orientation_policy': 'bake EXIF; no user rotation',
              'flutter_oriented_dimensions': [preview.width, preview.height],
              'resized_dimensions': [224, 224],
              'input_dtype': 'float32',
              'color_order': 'RGB',
              'pixel_range': [0, 255],
              'normalization': 'embedded x / 127.5 - 1',
              'canonical_tensor_sha256': sample['tensor_sha256'],
              'reference_scores': Map.fromIterables(originalClassNames, scores),
              'android_canonical_scores': Map.fromIterables(
                originalClassNames,
                canonicalOutput.scores,
              ),
              'canonical_output_difference': canonicalDifference,
              'runtime': canonicalOutput.runtime,
              'image_usable': prepared.inspection.isImageUsable,
              'image_reason': prepared.inspection.reason,
              'reference_decision': sample['experimental_decision'],
              'reference_raw_class': sample['raw_class'],
              'android_canonical_raw_class': rawReferenceClass(
                canonicalOutput.scores,
              ),
              'android_canonical_decision': experimentalDecision(
                canonicalOutput.scores,
              ),
              'official_classification_enabled': false,
            };
            var passed =
                canonicalDifference['passed'] == true &&
                rawReferenceClass(canonicalOutput.scores) ==
                    sample['raw_class'] &&
                experimentalDecision(canonicalOutput.scores) ==
                    sample['experimental_decision'];
            final input = prepared.input;
            if (input == null) {
              passed = false;
            } else {
              final tensorDifference = numericalDifference(
                canonical,
                input,
                .001,
              );
              final output = await runtime.run(input);
              expect(
                isSoftmaxDistribution(output.scores, output.shape),
                isTrue,
              );
              final scoreDifference = numericalDifference(
                scores,
                output.scores,
                .0001,
              );
              final orientation = sample['orientation'] as Map;
              final orientationMatches =
                  preview.width == orientation['oriented_width'] &&
                  preview.height == orientation['oriented_height'];
              final androidDecision = experimentalDecision(output.scores);
              row.addAll({
                'flutter_tensor_sha256': sha256
                    .convert(
                      input.buffer.asUint8List(
                        input.offsetInBytes,
                        input.lengthInBytes,
                      ),
                    )
                    .toString(),
                'tensor_difference': tensorDifference,
                'android_image_scores': Map.fromIterables(
                  originalClassNames,
                  output.scores,
                ),
                'image_output_difference': scoreDifference,
                'android_experimental_decision': androidDecision,
                'orientation_dimensions_match': orientationMatches,
                'android_raw_class': rawReferenceClass(output.scores),
              });
              passed =
                  passed &&
                  tensorDifference['passed'] == true &&
                  scoreDifference['passed'] == true &&
                  orientationMatches &&
                  androidDecision == sample['experimental_decision'] &&
                  rawReferenceClass(output.scores) == sample['raw_class'];
            }
            row['passed'] = passed;
            results.add(row);
          }
          final report = <String, Object?>{
            'kind': 'android_original_image_parity',
            'model_sha256': ExperimentalFishModel.gills.sha256,
            'actual_tensor_metadata': metadata,
            'manifest_sha256': sha256.convert(manifestBytes).toString(),
            'class_mapping': {'Fresh': 0, 'Moderate': 1, 'Spoiled': 2},
            'experimental_threshold': .85,
            'official_classification_enabled': false,
            'independent_freshness_validation': false,
            'samples': results,
            'passed':
                results.isNotEmpty && results.every((r) => r['passed'] == true),
          };
          binding.reportData = report;
          debugPrint('AQUASENSE_ORIGINAL_PARITY ${jsonEncode(report)}');
          expect(
            report['passed'],
            isTrue,
            reason:
                'Review measured tensor/score differences and decisions; never relabel synthetic agreement as original-image parity.',
          );
        } finally {
          await runtime?.dispose();
          client.close(force: true);
        }
      });
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

Future<Uint8List> _fetch(HttpClient client, Uri uri, int maximum) async {
  final request = await client.getUrl(uri).timeout(const Duration(seconds: 15));
  request.followRedirects = false;
  final response = await request.close().timeout(const Duration(seconds: 30));
  if (response.statusCode != 200) {
    throw HttpException('Reference HTTP ${response.statusCode}', uri: uri);
  }
  final builder = BytesBuilder(copy: false);
  await for (final chunk in response.timeout(const Duration(seconds: 30))) {
    if (builder.length + chunk.length > maximum) {
      throw const FormatException('Reference exceeds its allowed byte size.');
    }
    builder.add(chunk);
  }
  return builder.takeBytes();
}

Map<String, Object> _actualTensorMetadata(Uint8List bytes) {
  final interpreter = Interpreter.fromBuffer(bytes);
  try {
    final input = interpreter.getInputTensor(0),
        output = interpreter.getOutputTensor(0);
    checkTensorContract(
      inputShape: input.shape,
      outputShape: output.shape,
      float32:
          input.type == TensorType.float32 && output.type == TensorType.float32,
    );
    return {
      'input_shape': input.shape,
      'input_dtype': input.type.toString(),
      'output_shape': output.shape,
      'output_dtype': output.type.toString(),
      'runtime_version': Interpreter.version,
    };
  } finally {
    interpreter.close();
  }
}
