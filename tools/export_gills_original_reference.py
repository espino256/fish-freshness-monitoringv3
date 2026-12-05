"""Colab export of original-image Gills V3 TFLite reference evidence.

No training, conversion, model edits, or guessed preprocessing. Supply the exact
original preprocessing callback and its source file; see the parity workflow in
docs/ai_integration/AQUASENSE_AI_INTEGRATION_REPORT.md.
TensorFlow/numpy are imported only by export_reference, so contract checks can
run locally without installing a training environment.
"""
import argparse
import hashlib
import importlib.util
import json
import math
from pathlib import Path

MODEL_SHA256 = 'dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e'
LABELS = ['Fresh', 'Moderate', 'Spoiled']
THRESHOLD = 0.85


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def decision(scores):
    if len(scores) != 3 or any(not math.isfinite(v) or v < 0 or v > 1 for v in scores):
        raise ValueError('Expected three finite softmax probabilities')
    if abs(sum(scores) - 1) > 1e-5:
        raise ValueError('Scores are not a probability distribution')
    maximum = max(scores)
    leaders = [i for i, score in enumerate(scores) if score == maximum]
    raw = LABELS[leaders[0]] if len(leaders) == 1 else 'Tie'
    return {'raw_class': raw, 'experimental_decision': raw if len(leaders) == 1 and maximum >= THRESHOLD else 'Inconclusive'}


def validate_orientation(value):
    if not isinstance(value, dict) or not value.get('policy') or not isinstance(value.get('policy'), str):
        raise ValueError('Original preprocessing must describe its actual orientation policy')
    for field in ['decoded_width', 'decoded_height', 'oriented_width', 'oriented_height']:
        if not isinstance(value.get(field), int) or isinstance(value[field], bool) or value[field] <= 0:
            raise ValueError(f'Missing actual orientation dimension: {field}')
    return value


def export_reference(model_path, image_paths, output, preprocess, preprocessing_source, provenance):
    """Callback(encoded_bytes) -> {'tensor': ndarray, 'orientation': actual facts}."""
    import numpy as np
    import tensorflow as tf

    model_path, output, preprocessing_source = map(Path, [model_path, output, preprocessing_source])
    if output.exists():
        raise ValueError('Output already exists; choose a new directory. Nothing is overwritten.')
    if provenance.get('source_kind') != 'original_fish_images' or not provenance.get('original_preprocessing_confirmed'):
        raise ValueError('Confirm original fish-image provenance and original preprocessing; synthetic fixtures do not qualify')
    if not provenance.get('preprocessing_description'):
        raise ValueError('Describe the original decoder/resize/orientation pipeline')
    model_bytes = model_path.read_bytes()
    if sha256(model_bytes) != MODEL_SHA256:
        raise ValueError('Model SHA-256 does not match verified Gills V3')
    source_bytes = preprocessing_source.read_bytes()
    images = [Path(p) for p in image_paths]
    if not images:
        raise ValueError('Supply at least one unchanged original fish image')
    interpreter = tf.lite.Interpreter(model_path=str(model_path), num_threads=2)
    interpreter.allocate_tensors()
    inputs, outputs = interpreter.get_input_details(), interpreter.get_output_details()
    if len(inputs) != 1 or len(outputs) != 1 or list(inputs[0]['shape']) != [1, 224, 224, 3] or list(outputs[0]['shape']) != [1, 3]:
        raise ValueError('Actual TFLite tensor shapes disagree with the manifest')
    if inputs[0]['dtype'] != np.float32 or outputs[0]['dtype'] != np.float32:
        raise ValueError('Actual TFLite tensors must be float32')
    # Validate and execute every sample before creating any output directory.
    samples, payloads = [], []
    for index, image_path in enumerate(images):
        if image_path.suffix.lower() not in {'.jpg', '.jpeg', '.png'}:
            raise ValueError('Original files must be JPEG or PNG; do not transcode them for this test')
        encoded = image_path.read_bytes()
        if not encoded or len(encoded) > 10 * 1024 * 1024:
            raise ValueError(f'Original image is empty or exceeds the app limit: {image_path.name}')
        prepared = preprocess(encoded)
        orientation = validate_orientation(prepared['orientation'])
        tensor = np.asarray(prepared['tensor'])
        if tensor.dtype != np.float32 or tensor.shape != (1, 224, 224, 3):
            raise ValueError('Original callback must return float32 [1,224,224,3], without an automatic cast here')
        if not np.isfinite(tensor).all() or tensor.min() < 0 or tensor.max() > 255:
            raise ValueError('Expected raw RGB values in 0–255; Gills normalization is embedded')
        interpreter.set_tensor(inputs[0]['index'], tensor)
        interpreter.invoke()
        scores = interpreter.get_tensor(outputs[0]['index'])[0].astype(float).tolist()
        sample_id = f'{index:03d}'
        image_name = f'images/{sample_id}{image_path.suffix.lower()}'
        tensor_name = f'tensors/{sample_id}.f32'
        tensor_bytes = tensor.astype('<f4', copy=False).tobytes(order='C')
        samples.append({'id': sample_id, 'original_filename': image_path.name,
                        'image_path': image_name, 'image_sha256': sha256(encoded),
                        'tensor_path': tensor_name, 'tensor_sha256': sha256(tensor_bytes),
                        'tensor_shape': [1, 224, 224, 3], 'tensor_dtype': 'float32_little_endian',
                        'orientation': orientation, 'scores': scores, **decision(scores)})
        payloads.extend([(image_name, encoded), (tensor_name, tensor_bytes)])
    report = {'schema_version': 1, 'kind': 'original_fish_image_tflite_reference',
              'model_sha256': MODEL_SHA256, 'model_filename': model_path.name,
              'class_names': LABELS, 'threshold': THRESHOLD,
              'official_classification_enabled': False, 'independent_freshness_validation': False,
              'input_shape': [1, 224, 224, 3], 'input_dtype': 'float32',
              'color_order': 'RGB', 'pixel_range': [0, 255], 'normalization_embedded': True,
              'output_shape': [1, 3], 'output_dtype': 'float32',
              'tensorflow_version': tf.__version__, 'provenance': provenance,
              'preprocessing_source_path': 'original_preprocessing.py',
              'preprocessing_source_sha256': sha256(source_bytes),
              'score_absolute_tolerance': 0.0001,
              'tensor_absolute_tolerance': 0.001,
              'tensor_tolerance_provenance': 'Local software acceptance tolerance in raw RGB units; not a supplied scientific tolerance',
              'samples': samples}
    output.mkdir(parents=True)
    for name, data in payloads + [('original_preprocessing.py', source_bytes)]:
        target = output / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    (output / 'reference_bundle.json').write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
    files = {p.relative_to(output).as_posix(): sha256(p.read_bytes()) for p in output.rglob('*') if p.is_file()}
    (output / 'bundle_hashes.json').write_text(json.dumps(files, indent=2) + '\n', encoding='utf-8')
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--model', type=Path, required=True)
    parser.add_argument('--images', type=Path, nargs='+', required=True)
    parser.add_argument('--preprocessor', type=Path, required=True, help='Actual original preprocessing module; exports prepare_original(encoded_bytes)')
    parser.add_argument('--provenance', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    spec = importlib.util.spec_from_file_location('original_gills_preprocessor', args.preprocessor)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    result = export_reference(args.model, args.images, args.output, module.prepare_original,
                              args.preprocessor, json.loads(args.provenance.read_text(encoding='utf-8')))
    print(f"Exported {len(result['samples'])} original-image TFLite references to {args.output}. Android parity remains pending execution.")


if __name__ == '__main__':
    main()
