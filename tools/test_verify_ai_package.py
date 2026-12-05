import hashlib
import json
from pathlib import Path
import shutil
import tempfile
import unittest

from verify_ai_package import REQUIRED, verify


class PackageVerificationTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.package = Path(self.temporary.name) / 'package'
        source = Path(__file__).resolve().parents[1] / 'docs' / 'ai_integration'
        for name in (*REQUIRED, 'file_hashes.json', 'integration_config.json'):
            target = self.package / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source / name, target)

    def test_supplied_package_passes(self):
        self.assertEqual(verify(self.package)['status'], 'PASSED')

    def test_missing_required_file_stops_integration(self):
        (self.package / REQUIRED[2]).unlink()
        self.assertEqual(verify(self.package)['status'], 'FAILED')

    def test_corrupt_model_stops_integration(self):
        with (self.package / REQUIRED[0]).open('ab') as handle:
            handle.write(b'corrupt')
        self.assertEqual(verify(self.package)['status'], 'FAILED')

    def test_config_drift_rejects_local_baseline(self):
        path = self.package / 'integration_config.json'
        data = json.loads(path.read_text())
        data['models']['eyes']['experimental_inference_enabled'] = True
        path.write_text(json.dumps(data))
        self.assertEqual(verify(self.package)['status'], 'FAILED')

    def test_rehashed_but_inconsistent_manifest_mapping_stops_integration(self):
        path = self.package / REQUIRED[1]
        data = json.loads(path.read_text())
        data['class_mapping']['Fresh'] = 2
        path.write_text(json.dumps(data))
        inventory_path = self.package / 'file_hashes.json'
        inventory = json.loads(inventory_path.read_text())
        inventory[REQUIRED[1]] = hashlib.sha256(path.read_bytes()).hexdigest()
        inventory_path.write_text(json.dumps(inventory))
        result = verify(self.package)
        self.assertEqual(result['status'], 'FAILED')
        self.assertIn({'check': 'manifest:class_mapping', 'status': 'FAILED'}, result['checks'])

    def test_inventory_cannot_escape_package(self):
        path = self.package / 'file_hashes.json'
        inventory = json.loads(path.read_text())
        inventory['../outside'] = '0' * 64
        path.write_text(json.dumps(inventory))
        self.assertEqual(verify(self.package)['status'], 'FAILED')


if __name__ == '__main__':
    unittest.main()
