"""Verify Step 49 inputs without changing supplied evidence or model weights.

The config baseline is local: its contents were authorized by the user after
comparison with the checksummed source reports on 2026-11-30.
"""
import argparse
import hashlib
import json
from pathlib import Path
import sys

from inspect_tflite import inspect

MODEL_HASH = 'dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e'
LOCAL_CONFIG_BASELINE = '929258f0b7fe9230e8eb5d01f4e0a7868a03776f5c409c8b0338472c471a52ad'
CLASS_MAP = {'Fresh': 0, 'Moderate': 1, 'Spoiled': 2}
REQUIRED = (
    'models/aquasense_gills_v3_model.tflite',
    'models/aquasense_gills_v3_model_manifest.json',
    'reports/gills_v3_tflite_parity_report.json',
    'reports/gills_v3_reserved_test_report.json',
    'reports/aquasense_final_screening_report.json',
    'reports/aquasense_model_readiness_report.json',
)


def verify(root):
    root = Path(root).resolve()
    checks = []
    hashes = {}

    def check(name, condition):
        checks.append({'check': name, 'status': 'PASSED' if condition else 'FAILED'})

    def read(name):
        return json.loads((root / name).read_text(encoding='utf-8'))

    try:
        inventory = read('file_hashes.json')
        for name in (*REQUIRED, 'integration_config.json', 'file_hashes.json'):
            path = root / name
            check(f'present:{name}', path.is_file())
            if path.is_file():
                hashes[name] = hashlib.sha256(path.read_bytes()).hexdigest()
        for name in REQUIRED:
            check(f'sha256:{name}', hashes.get(name) == inventory.get(name)
                  and name in hashes and name in inventory)
        # Check any additional supplied entries too; disallow escaping the package.
        for name, expected in inventory.items():
            path = (root / name).resolve()
            if not path.is_relative_to(root):
                check(f'unsafe_inventory_path:{name}', False)
                continue
            check(f'inventory:{name}', path.is_file() and
                  hashlib.sha256(path.read_bytes()).hexdigest() == expected)
        check('model_user_expected_sha256', hashes.get(REQUIRED[0]) == MODEL_HASH)
        check('config_user_authorized_local_baseline',
              hashes.get('integration_config.json') == LOCAL_CONFIG_BASELINE)
        if any(c['status'] == 'FAILED' for c in checks):
            return {'status': 'FAILED', 'checks': checks, 'sha256': hashes}
        manifest, parity, reserved, screening, readiness = [read(n) for n in REQUIRED[1:]]
        config = read('integration_config.json')
        for name, document in [('manifest', manifest), ('parity', parity),
                               ('reserved', reserved), ('screening', screening),
                               ('config', config)]:
            check(f'{name}:class_mapping', document['class_mapping'] == CLASS_MAP)
            check(f'{name}:official_disabled', document.get('official_classification_enabled',
                  document.get('validation_status', {}).get('official_classification_enabled')) is False)
        check('readiness:official_disabled', readiness['official_classification_enabled'] is False)
        check('manifest:index_labels', manifest['class_names'] == list(CLASS_MAP) and
              manifest['output_index_to_label'] == {str(v): k for k, v in CLASS_MAP.items()})
        check('manifest:identity', manifest['model_sha256'] == MODEL_HASH and
              manifest['model_filename'] == Path(REQUIRED[0]).name and
              manifest['model_size_bytes'] == (root / REQUIRED[0]).stat().st_size)
        check('evidence:links', manifest['evidence']['reserved_test_report_sha256'] == hashes[REQUIRED[3]]
              and manifest['evidence']['parity_report_sha256'] == hashes[REQUIRED[2]]
              and parity['reserved_test_report_sha256'] == hashes[REQUIRED[3]])
        check('threshold:0.85', manifest['classification_policy']['experimental_threshold'] ==
              parity['experimental_threshold'] == reserved['locked_threshold'] ==
              config['models']['gills']['threshold'] == 0.85)
        check('gills:experimental_enabled', config['models']['gills']['experimental_inference_enabled'] is True
              and manifest['validation_status']['experimental_screening_passed'] is True
              and reserved['experimental_screening_status'] == 'EXPERIMENTAL_SCREENING_PASSED')
        for key, source in [('eyes', 'eyes_v4'), ('skin_scales', 'skin_scales_v3')]:
            entry = config['models'][key]
            check(f'{key}:screening_disabled', entry['experimental_inference_enabled'] is False
                  and entry['official_classification_enabled'] is False
                  and entry['reason'] == screening['models'][source]['status'] == 'SCREENING_NOT_PASSED')
        check('config:versions_and_fallbacks', [config['models'][k]['version'] for k in
              ('gills', 'eyes', 'skin_scales')] == ['V3', 'V4', 'V3'] and
              all(m['fallback'] == 'Inconclusive' and m['official_classification_enabled'] is False
                  for m in config['models'].values()) and
              config['models']['gills']['model_file'] == manifest['model_filename'])
        check('readiness:all_parts_disabled', all(m['official_classification'] is False
              for m in readiness['model_readiness']) and
              readiness['application_behavior'] == {'gills': 'Experimental only; official result Inconclusive',
              'eyes': 'Inconclusive', 'skin_scales': 'Inconclusive'})
        check('independent_validation_pending', config['independent_validation_completed'] is False
              and readiness['all_models_independently_validated'] is False
              and manifest['validation_status']['independent_specimen_validation'] is False)
        check('preprocessing:manifest_parity', manifest['input'] == {
            'shape': [1, 224, 224, 3], 'dtype': 'float32', 'color_order': 'RGB',
            'pixel_range': [0, 255], 'resize_method': 'bilinear', 'normalization_embedded': True,
            'normalization_formula': 'x / 127.5 - 1', 'external_normalization_required': False}
            and parity['input_shape'] == manifest['input']['shape']
            and parity['input_pixel_range'] == [0, 255] and parity['normalization_embedded'] is True
            and parity['color_order'] == 'RGB' and parity['resize_method'] == 'bilinear')
        structure = inspect(root / REQUIRED[0])
        graph = structure['subgraphs'][0]
        check('actual_tensor_metadata', len(graph['inputs']) == len(graph['outputs']) == 1
              and graph['inputs'][0]['shape'] == manifest['input']['shape']
              and graph['outputs'][0]['shape'] == manifest['output']['shape'] == [1, 3]
              and graph['inputs'][0]['type'] == graph['outputs'][0]['type'] == 'FLOAT32')
        first = graph['first_operators']
        check('embedded_normalization:graph', first[0]['operator'] == 'MUL'
              and abs(first[0]['small_float_constants'][0]['float32_values'][0] - 1 / 127.5) < 1e-9
              and first[1]['operator'] == 'ADD'
              and first[1]['small_float_constants'][0]['float32_values'] == [-1.0]
              and graph['last_operator'] == 'SOFTMAX')
    except (OSError, ValueError, KeyError, TypeError, IndexError) as error:
        checks.append({'check': 'package_contract', 'status': 'FAILED', 'reason': str(error)})
    return {'status': 'PASSED' if all(c['status'] == 'PASSED' for c in checks) else 'FAILED',
            'checks': checks, 'sha256': hashes,
            'config_baseline_provenance': 'User-authorized local baseline after content verification; not an independently supplied original checksum',
            'runtime_inference_tested': False}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('package', nargs='?', default='docs/ai_integration')
    result = verify(parser.parse_args().package)
    print(json.dumps(result, indent=2))
    sys.exit(0 if result['status'] == 'PASSED' else 1)
