"""Check a Colab original-image bundle before serving it to the Android test."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import math

from export_gills_original_reference import MODEL_SHA256, LABELS, decision, validate_orientation


def checked_path(root, name):
    if not isinstance(name, str) or not re.fullmatch(r'[A-Za-z0-9_./-]+', name):
        raise ValueError('Invalid reference path')
    path = (root / name).resolve()
    if not path.is_relative_to(root) or name.startswith('/') or any(p in {'.', '..'} for p in name.split('/')):
        raise ValueError('Reference path escapes bundle')
    return path


def verify(root):
    root = Path(root).resolve()
    inventory = json.loads((root / 'bundle_hashes.json').read_text(encoding='utf-8'))
    manifest = json.loads((root / 'reference_bundle.json').read_text(encoding='utf-8'))
    for name, expected in inventory.items():
        path = checked_path(root, name)
        if not isinstance(expected, str) or not re.fullmatch('[0-9a-f]{64}', expected):
            raise ValueError('Invalid expected digest')
        if hashlib.sha256(path.read_bytes()).hexdigest() != expected:
            raise ValueError(f'Checksum mismatch: {name}')
    if manifest['kind'] != 'original_fish_image_tflite_reference' or manifest['model_sha256'] != MODEL_SHA256:
        raise ValueError('Not an original-image Gills V3 bundle')
    if (manifest['class_names'] != LABELS or manifest['threshold'] != .85 or
            manifest['official_classification_enabled'] is not False or
            manifest['independent_freshness_validation'] is not False or
            manifest['provenance']['source_kind'] != 'original_fish_images' or
            manifest['provenance']['original_preprocessing_confirmed'] is not True):
        raise ValueError('Reference policy or provenance mismatch')
    required = ['reference_bundle.json', manifest['preprocessing_source_path']]
    source = checked_path(root, manifest['preprocessing_source_path']).read_bytes()
    if hashlib.sha256(source).hexdigest() != manifest['preprocessing_source_sha256']:
        raise ValueError('Original preprocessing source mismatch')
    if not manifest['samples']:
        raise ValueError('No original image samples')
    seen = set()
    for sample in manifest['samples']:
        if sample['id'] in seen:
            raise ValueError('Duplicate sample identifier')
        seen.add(sample['id'])
        validate_orientation(sample['orientation'])
        for kind in ['image', 'tensor']:
            name = sample[f'{kind}_path']
            required.append(name)
            if hashlib.sha256(checked_path(root, name).read_bytes()).hexdigest() != sample[f'{kind}_sha256']:
                raise ValueError(f'{kind} identity mismatch')
        tensor = checked_path(root, sample['tensor_path']).read_bytes()
        if len(tensor) != 224 * 224 * 3 * 4 or sample['tensor_shape'] != [1, 224, 224, 3] or sample['tensor_dtype'] != 'float32_little_endian':
            raise ValueError('Invalid canonical tensor')
        if any(not math.isfinite(v) or v < 0 or v > 255 for (v,) in struct.iter_unpack('<f', tensor)):
            raise ValueError('Tensor requires finite raw RGB values')
        if decision(sample['scores']) != {key: sample[key] for key in ['raw_class', 'experimental_decision']}:
            raise ValueError('Saved decision disagrees with scores')
    if any(name not in inventory for name in required):
        raise ValueError('A required reference file lacks a bundle checksum')
    return {'status': 'PASSED', 'samples': len(seen),
            'manifest_sha256': hashlib.sha256((root / 'reference_bundle.json').read_bytes()).hexdigest(),
            'android_parity_executed': False, 'independent_freshness_validation': False}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('bundle', type=Path)
    args = parser.parse_args()
    try:
        print(json.dumps(verify(args.bundle), indent=2))
    except (OSError, ValueError, KeyError, TypeError) as error:
        parser.exit(1, f'FAILED: {error}\n')
