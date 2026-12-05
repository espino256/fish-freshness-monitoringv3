"""Temporary software-contract fixtures only; never original-image parity."""
import hashlib
import json
from pathlib import Path
import struct
import tempfile
import unittest

from export_gills_original_reference import MODEL_SHA256, LABELS, decision
from verify_gills_reference_bundle import checked_path, verify


class BundleContractTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name).resolve()
        image = b'software-contract-fixture-not-an-original-fish-image'
        tensor = struct.pack('<f', 1.0) * (224 * 224 * 3)
        source = b'# software contract fixture only\n'
        for name, data in [('images/000.jpg', image), ('tensors/000.f32', tensor), ('original_preprocessing.py', source)]:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        digest = lambda data: hashlib.sha256(data).hexdigest()
        self.manifest = {'kind': 'original_fish_image_tflite_reference', 'model_sha256': MODEL_SHA256,
            'class_names': LABELS, 'threshold': .85, 'official_classification_enabled': False,
            'independent_freshness_validation': False,
            'provenance': {'source_kind': 'original_fish_images', 'original_preprocessing_confirmed': True,
                           'note': 'schema fixture only; not a provenance claim'},
            'preprocessing_source_path': 'original_preprocessing.py', 'preprocessing_source_sha256': digest(source),
            'samples': [{'id': '000', 'image_path': 'images/000.jpg', 'image_sha256': digest(image),
                'tensor_path': 'tensors/000.f32', 'tensor_sha256': digest(tensor),
                'tensor_shape': [1, 224, 224, 3], 'tensor_dtype': 'float32_little_endian',
                'orientation': {'policy': 'software-fixture', 'decoded_width': 224, 'decoded_height': 224,
                                'oriented_width': 224, 'oriented_height': 224},
                'scores': [.9, .05, .05], **decision([.9, .05, .05])}]}
        (self.root / 'reference_bundle.json').write_text(json.dumps(self.manifest))
        self.refresh_inventory()

    def refresh_inventory(self):
        hashes = {p.relative_to(self.root).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
                  for p in self.root.rglob('*') if p.is_file() and p.name != 'bundle_hashes.json'}
        (self.root / 'bundle_hashes.json').write_text(json.dumps(hashes))

    def test_integrity_pass_is_explicitly_not_android_execution(self):
        result = verify(self.root)
        self.assertEqual(result['status'], 'PASSED')
        self.assertFalse(result['android_parity_executed'])

    def test_changed_image_is_rejected(self):
        (self.root / 'images/000.jpg').write_bytes(b'changed bytes')
        with self.assertRaises(ValueError):
            verify(self.root)

    def test_stored_decision_cannot_disagree_with_scores(self):
        self.manifest['samples'][0]['experimental_decision'] = 'Spoiled'
        (self.root / 'reference_bundle.json').write_text(json.dumps(self.manifest))
        self.refresh_inventory()
        with self.assertRaises(ValueError):
            verify(self.root)

    def test_local_paths_cannot_escape_bundle(self):
        for name in ['../outside', '/absolute', 'C:/outside', 'images\\outside', 'images/%2e%2e/outside']:
            with self.assertRaises(ValueError):
                checked_path(self.root, name)


if __name__ == '__main__':
    unittest.main()
