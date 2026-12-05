"""Read-only Keras/TFLite/Android comparison for the exact tested Bangus input.

Run in the original TensorFlow 2.21.0 Colab environment. No training,
conversion, checkpoint writing, threshold selection, or class remapping.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path

from export_gills_original_reference import decision, validate_orientation

LABELS = ['Fresh', 'Moderate', 'Spoiled']
THRESHOLD = 0.85
SCORE_TOLERANCE = 0.0001
TENSOR_TOLERANCE = 0.001
IMAGE_SHA256 = 'b34d4bccaa20c5d0a37997fbde8ecdc9e5ed3b154d4dfa5810d185ecf29daa54'
TENSOR_SHA256 = '1e4abd1dcb4a6fac638f9efc0133965420d34a782189de19689d975ea051a00d'
ARTIFACT_HASHES = {
    'aquasense_gills_v3_model.tflite': 'dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e',
    'aquasense_gills_v3_phase1_best.keras': 'e0f47d474b6ebe7b8a6bf6a6b829d034c32a4cb344066aee985f088f5c6dc67a',
    'aquasense_gills_v3_model_manifest.json': 'e59bd95075b9cb14ec324f362974ef881ce99e1cf386846056be996d849ef100',
    'gills_v3_experimental_model_lock.json': '69a41a32d03681abe7a91d39db301af772f8f9bd71b1af481ad37912b788371a',
    'gills_v3_tflite_parity_report.json': '367864b1e64e0136dd6358eb49f795c78464f2bae89c0e9649e1a19e9de390e4',
}


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def scores_difference(left, right):
    decision(left)
    decision(right)
    differences = [abs(a - b) for a, b in zip(left, right)]
    return {
        'maximum_absolute_difference': max(differences),
        'mean_absolute_difference': sum(differences) / 3,
        'absolute_tolerance': SCORE_TOLERANCE,
        'within_tolerance': max(differences) <= SCORE_TOLERANCE,
        'raw_class_agrees': decision(left)['raw_class'] == decision(right)['raw_class'],
        'threshold_decision_agrees': decision(left)['experimental_decision'] == decision(right)['experimental_decision'],
    }


def validate_android(report, image, tensor_bytes):
    if sha256(image) != IMAGE_SHA256 or report.get('imageSha256') != IMAGE_SHA256:
        raise ValueError('This diagnostic requires the exact accepted Bangus model-input JPEG')
    if (sha256(tensor_bytes) != TENSOR_SHA256 or
            report.get('preprocessedTensorSha256') != TENSOR_SHA256 or
            len(tensor_bytes) != 1 * 224 * 224 * 3 * 4):
        raise ValueError('Android prepared tensor identity/size differs')
    expected = {
        'selectedFishPart': 'gills', 'imageSource': 'gallery',
        'modelFilename': 'aquasense_gills_v3_model.tflite',
        'modelVersion': '3.0.0-experimental',
        'loadedModelSha256': ARTIFACT_HASHES['aquasense_gills_v3_model.tflite'],
        'interpreterInitialized': True, 'inferenceExecuted': True,
        'interpreterClosed': True, 'manifestContractVerified': True,
        'tensorMetadataVerified': True, 'classMappingVerified': True,
        'actualInputTensorShape': [1, 224, 224, 3],
        'actualOutputTensorShape': [1, 3],
        'actualInputTensorType': 'float32', 'actualOutputTensorType': 'float32',
        'classMapping': {'Fresh': 0, 'Moderate': 1, 'Spoiled': 2},
        'experimentalThreshold': THRESHOLD,
        'officialClassificationEnabled': False, 'officialResult': 'Inconclusive',
    }
    if any(report.get(key) != value for key, value in expected.items()):
        raise ValueError('Android execution, mapping, tensor or policy evidence differs')
    scores = [report['outputScores'][name] for name in LABELS]
    result = decision(scores)
    if (report.get('thresholdDecision') != result['experimental_decision'] or
            report.get('highestScoringClass') != result['raw_class'] or
            report.get('maximumSoftmaxScore') != max(scores)):
        raise ValueError('Android saved decision disagrees with its actual scores')
    return scores


def run(artifact_dir, bundle_dir, output):
    # Check identities before importing large ML dependencies or executing models.
    artifact_dir, bundle_dir, output = map(Path, (artifact_dir, bundle_dir, output))
    if output.exists():
        raise ValueError('Output already exists; choose a new local report filename')
    for name, expected in ARTIFACT_HASHES.items():
        if sha256((artifact_dir / name).read_bytes()) != expected:
            raise ValueError(f'Original artifact SHA-256 mismatch: {name}')
    inventory = json.loads((bundle_dir / 'bundle_hashes.json').read_text())
    for name, expected in inventory.items():
        path = Path(name)
        if path.is_absolute() or '..' in path.parts or '\\' in name or ':' in name:
            raise ValueError('Unsafe bundle path')
        if sha256((bundle_dir / path).read_bytes()) != expected:
            raise ValueError(f'Local USB evidence/diagnostic bundle changed: {name}')
    image = (bundle_dir / 'bangus-gills-android-input.jpg').read_bytes()
    tensor_bytes = (bundle_dir / 'android-input.f32').read_bytes()
    android = json.loads((bundle_dir / 'android-inference.json').read_text())
    android_scores = validate_android(android, image, tensor_bytes)
    lock = json.loads((artifact_dir / 'gills_v3_experimental_model_lock.json').read_text())
    if (lock['selected_model'] != 'aquasense_gills_v3_phase1_best.keras' or
            lock['selected_model_sha256'] != ARTIFACT_HASHES[lock['selected_model']] or
            lock['selected_training_phase'] != 1 or lock['experimental_threshold'] != THRESHOLD or
            lock['class_mapping'] != {'Fresh': 0, 'Moderate': 1, 'Spoiled': 2}):
        raise ValueError('Original model lock disagrees with the verified export')

    import numpy as np
    import tensorflow as tf
    from gills_v3_notebook_preprocessing import prepare_original

    if tf.__version__ != '2.21.0':
        raise ValueError(f'Use the original TensorFlow 2.21.0 environment; found {tf.__version__}')
    prepared = prepare_original(image)
    orientation = validate_orientation(prepared['orientation'])
    original = np.asarray(prepared['tensor'])
    android_tensor = np.frombuffer(tensor_bytes, dtype='<f4').reshape(1, 224, 224, 3).copy()
    for tensor in (original, android_tensor):
        if (tensor.dtype != np.float32 or tensor.shape != (1, 224, 224, 3) or
                not np.isfinite(tensor).all() or tensor.min() < 0 or tensor.max() > 255):
            raise ValueError('Invalid float32 raw RGB tensor')
    keras = tf.keras.models.load_model(
        artifact_dir / 'aquasense_gills_v3_phase1_best.keras', compile=False)
    if keras.input_shape != (None, 224, 224, 3) or keras.output_shape != (None, 3):
        raise ValueError('Original Keras tensor shapes differ')
    normalization = keras.get_layer('embedded_normalization')
    if (not math.isclose(float(normalization.scale), 1 / 127.5, rel_tol=1e-7) or
            not math.isclose(float(normalization.offset), -1.0, rel_tol=1e-7)):
        raise ValueError('Original Keras embedded normalization differs')
    interpreter = tf.lite.Interpreter(
        model_path=str(artifact_dir / 'aquasense_gills_v3_model.tflite'), num_threads=2)
    interpreter.allocate_tensors()
    inputs, outputs = interpreter.get_input_details(), interpreter.get_output_details()
    if (len(inputs) != 1 or len(outputs) != 1 or
            list(inputs[0]['shape']) != [1, 224, 224, 3] or list(outputs[0]['shape']) != [1, 3] or
            inputs[0]['dtype'] != np.float32 or outputs[0]['dtype'] != np.float32):
        raise ValueError('Original TFLite metadata differs')

    def infer(tensor, source):
        interpreter.set_tensor(inputs[0]['index'], tensor)
        interpreter.invoke()
        lite_scores = interpreter.get_tensor(outputs[0]['index'])[0].astype(float).tolist()
        keras_scores = np.asarray(keras(tensor, training=False))[0].astype(float).tolist()
        def record(scores):
            return {'scores': dict(zip(LABELS, scores)), **decision(scores),
                    'maximum_softmax_score': max(scores), 'threshold': THRESHOLD,
                    'inference_executed': True, 'official_result': 'Inconclusive',
                    'official_classification_enabled': False}
        return {'input_source': source, 'selected_fish_part': 'gills',
                'input_shape': list(tensor.shape), 'dtype': str(tensor.dtype),
                'observed_pixel_range': [float(tensor.min()), float(tensor.max())],
                'tensor_sha256': sha256(tensor.astype('<f4').tobytes()),
                'keras': record(keras_scores), 'tflite': record(lite_scores),
                'keras_vs_tflite': scores_difference(keras_scores, lite_scores),
                'android_vs_tflite': scores_difference(android_scores, lite_scores),
                'android_vs_keras': scores_difference(android_scores, keras_scores)}

    difference = np.abs(original.astype(np.float64) - android_tensor.astype(np.float64))
    report = {
        'schema_version': 1, 'comparison': 'Exact tested Bangus: original Keras, original TFLite, physical Android',
        'image_sha256': sha256(image), 'artifact_hashes': ARTIFACT_HASHES,
        'selected_checkpoint': lock['selected_model'], 'selected_phase': 1,
        'tensorflow_version': tf.__version__, 'android_runtime': android['runtime'],
        'original_preprocessing_provenance': json.loads((bundle_dir / 'preprocessing-provenance.json').read_text()),
        'original_orientation_policy': orientation,
        'android_orientation_policy': android['orientationPolicy'],
        'original_vs_android_tensor': {
            'byte_identical': sha256(original.astype('<f4').tobytes()) == TENSOR_SHA256,
            'maximum_absolute_difference': float(difference.max()),
            'mean_absolute_difference': float(difference.mean()),
            'elements_outside_tolerance': int(np.count_nonzero(difference > TENSOR_TOLERANCE)),
            'absolute_tolerance_raw_rgb': TENSOR_TOLERANCE,
            'within_tolerance': bool(np.all(difference <= TENSOR_TOLERANCE)),
            'tolerance_provenance': 'Local software tolerance, not scientific validation',
        },
        'android': android,
        'canonical_android_tensor': infer(android_tensor, 'Exact Android prepared tensor; isolates runtime/export differences'),
        'original_notebook_preprocessing': infer(original, 'Same JPEG through original notebook TF preprocessing'),
        'independent_freshness_ground_truth_available': False,
        'model_generalization_failure_proven': False,
        'weights_modified': False, 'retraining_executed': False,
        'classification_policy_modified': False,
    }
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
    return report


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--artifact-dir', type=Path, required=True)
    parser.add_argument('--bundle-dir', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    result = run(args.artifact_dir, args.bundle_dir, args.output)
    print(json.dumps({
        'selected_checkpoint': result['selected_checkpoint'],
        'original_vs_android_tensor': result['original_vs_android_tensor'],
        'canonical_android_tensor': result['canonical_android_tensor'],
        'original_notebook_preprocessing': result['original_notebook_preprocessing'],
        'report': str(args.output),
    }, indent=2))
