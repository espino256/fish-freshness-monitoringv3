"""Measure corrected Android preprocessing against the original Gills V3 function.

Inference only. No notebook execution, training, conversion or model changes.
"""
import argparse
import hashlib
import json
from pathlib import Path

from compare_gills_bangus_colab import ARTIFACT_HASHES, LABELS, scores_difference
from export_gills_original_reference import decision


def verify(image, android_report, model, output, colab_report=None):
    image, android_report, model, output = map(Path, (image, android_report, model, output))
    if output.exists():
        raise ValueError('Choose a new evidence output filename')
    encoded = image.read_bytes()
    digest = hashlib.sha256(encoded).hexdigest()
    android = json.loads(android_report.read_text())
    expected_model = ARTIFACT_HASHES['aquasense_gills_v3_model.tflite']
    if hashlib.sha256(model.read_bytes()).hexdigest() != expected_model:
        raise ValueError('Trained model integrity failure')
    required = {
        'imageSha256': digest, 'imageBytes': len(encoded),
        'selectedFishPart': 'gills', 'userQuarterTurns': 0,
        'modelFilename': 'aquasense_gills_v3_model.tflite',
        'modelVersion': '3.0.0-experimental', 'loadedModelSha256': expected_model,
        'interpreterInitialized': True, 'inferenceExecuted': True, 'interpreterClosed': True,
        'actualInputTensorShape': [1, 224, 224, 3], 'actualOutputTensorShape': [1, 3],
        'actualInputTensorType': 'float32', 'actualOutputTensorType': 'float32',
        'classMapping': {'Fresh': 0, 'Moderate': 1, 'Spoiled': 2},
        'experimentalThreshold': .85, 'officialClassificationEnabled': False,
    }
    if any(android.get(key) != value for key, value in required.items()):
        raise ValueError('Actual Android input, execution or classification contract differs')
    android_scores = [android['outputScores'][name] for name in LABELS]
    if decision(android_scores)['experimental_decision'] != android['thresholdDecision']:
        raise ValueError('Android decision differs from its scores')
    import numpy as np
    import tensorflow as tf
    import gills_v3_notebook_preprocessing as original
    if tf.__version__ != '2.21.0':
        raise ValueError('Use original TensorFlow 2.21.0')
    original.tf, original.np = tf, np
    tensor = original.preprocess_image(image)
    tensor_bytes = tensor.astype('<f4').tobytes()
    tensor_hash = hashlib.sha256(tensor_bytes).hexdigest()
    tensor_equal = tensor_hash == android['preprocessedTensorSha256']
    interpreter = tf.lite.Interpreter(model_path=str(model), num_threads=2)
    interpreter.allocate_tensors()
    inp, out = interpreter.get_input_details(), interpreter.get_output_details()
    if (len(inp) != 1 or len(out) != 1 or inp[0]['shape'].tolist() != [1,224,224,3] or
            out[0]['shape'].tolist() != [1,3] or inp[0]['dtype'] != np.float32 or out[0]['dtype'] != np.float32):
        raise ValueError('Original TFLite tensor metadata differs')
    interpreter.set_tensor(inp[0]['index'], tensor)
    interpreter.invoke()
    scores = interpreter.get_tensor(out[0]['index'])[0].astype(float).tolist()
    comparison = scores_difference(android_scores, scores)
    result = {
        'image_sha256': digest, 'image_bytes': len(encoded),
        'model_filename': model.name, 'model_sha256': expected_model,
        'model_version': '3.0.0-experimental', 'selected_fish_part': 'gills',
        'android_source': android['imageSource'], 'android_runtime': android['runtime'],
        'reference_environment': 'Local original TensorFlow 2.21.0; exact notebook STEP 46B function',
        'reference_tensor_sha256': tensor_hash,
        'actual_android_tensor_sha256': android['preprocessedTensorSha256'],
        'tensor_bytes_identical_by_complete_sha256': tensor_equal,
        'tensor_maximum_absolute_difference': 0.0 if tensor_equal else None,
        'tensor_mean_absolute_difference': 0.0 if tensor_equal else None,
        'tensor_elements_outside_tolerance': 0 if tensor_equal else None,
        'tensor_difference_basis': 'Equality of full actual on-device tensor hash and full original-function reference tensor hash; not a device-memory export',
        'tensor_tolerance_raw_rgb': .001, 'score_tolerance': .0001,
        'input_shape': list(tensor.shape), 'input_dtype': str(tensor.dtype),
        'reference_pixel_range': [float(tensor.min()), float(tensor.max())],
        'android_scores': dict(zip(LABELS, android_scores)),
        'original_tflite_scores': dict(zip(LABELS, scores)),
        'original_tflite_inference_executed': True,
        'original_tflite_interpreter_initialized': True,
        'reference_decision': decision(scores), 'threshold': .85,
        'score_comparison': comparison,
        'original_keras_reference': None,
        'passed': tensor_equal and comparison['within_tolerance'] and comparison['threshold_decision_agrees'],
        'official_classification_enabled': False, 'independent_freshness_ground_truth': False,
        'weights_modified': False, 'training_executed': False,
    }
    if colab_report:
        colab_path = Path(colab_report)
        colab = json.loads(colab_path.read_text())
        if colab['image_sha256'] != digest or colab['artifact_hashes'] != ARTIFACT_HASHES:
            raise ValueError('Supplied Colab report belongs to another input or model')
        keras_scores = [colab['original_notebook_preprocessing']['keras']['scores'][name] for name in LABELS]
        result['original_keras_reference'] = {
            'provenance': 'User-supplied completed Google Colab report; no local Keras execution claimed',
            'report_sha256': hashlib.sha256(colab_path.read_bytes()).hexdigest(),
            'scores': dict(zip(LABELS, keras_scores)),
            'versus_corrected_android': scores_difference(android_scores, keras_scores),
        }
        result['passed'] = result['passed'] and result['original_keras_reference']['versus_corrected_android']['within_tolerance']
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, indent=2) + '\n')
    output.with_suffix('.reference.f32').write_bytes(tensor_bytes)
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--image', required=True)
    parser.add_argument('--android-report', required=True)
    parser.add_argument('--model', default='docs/ai_integration/models/aquasense_gills_v3_model.tflite')
    parser.add_argument('--output', required=True)
    parser.add_argument('--colab-report')
    args = parser.parse_args()
    result = verify(args.image, args.android_report, args.model, args.output, args.colab_report)
    print(json.dumps(result, indent=2))
    raise SystemExit(0 if result['passed'] else 1)
