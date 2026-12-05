import ast
import copy
import hashlib
import json
from pathlib import Path
import unittest
from unittest.mock import patch

import compare_gills_bangus_colab as compare


class BangusComparisonContractTests(unittest.TestCase):
    # Software contract tests, not Keras/TensorFlow execution or fish ground truth.
    def test_comparison_keeps_score_and_threshold_differences_separate(self):
        result = compare.scores_difference([.84999, .1, .05001], [.85001, .1, .04999])
        self.assertTrue(result['within_tolerance'])
        self.assertTrue(result['raw_class_agrees'])
        self.assertFalse(result['threshold_decision_agrees'])

    def test_comparison_rejects_invalid_outputs(self):
        with self.assertRaises(ValueError):
            compare.scores_difference([float('nan'), 0, 1], [.1, .1, .8])

    def test_only_phase1_checkpoint_is_pinned(self):
        self.assertIn('aquasense_gills_v3_phase1_best.keras', compare.ARTIFACT_HASHES)
        self.assertNotIn('aquasense_gills_v3_phase2_best.keras', compare.ARTIFACT_HASHES)
        self.assertEqual(compare.THRESHOLD, .85)

    def test_android_evidence_rejects_wrong_model_mapping_or_unexecuted_run(self):
        # Mock only identities of temporary software bytes, never physical evidence.
        record = {
            'imageSha256': compare.IMAGE_SHA256,
            'preprocessedTensorSha256': compare.TENSOR_SHA256,
            'selectedFishPart': 'gills', 'imageSource': 'gallery',
            'modelFilename': 'aquasense_gills_v3_model.tflite',
            'modelVersion': '3.0.0-experimental',
            'loadedModelSha256': compare.ARTIFACT_HASHES['aquasense_gills_v3_model.tflite'],
            'interpreterInitialized': True, 'inferenceExecuted': True,
            'interpreterClosed': True, 'manifestContractVerified': True,
            'tensorMetadataVerified': True, 'classMappingVerified': True,
            'actualInputTensorShape': [1, 224, 224, 3], 'actualOutputTensorShape': [1, 3],
            'actualInputTensorType': 'float32', 'actualOutputTensorType': 'float32',
            'classMapping': {'Fresh': 0, 'Moderate': 1, 'Spoiled': 2},
            'experimentalThreshold': .85, 'officialClassificationEnabled': False,
            'officialResult': 'Inconclusive', 'outputScores': {'Fresh': .9, 'Moderate': .05, 'Spoiled': .05},
            'thresholdDecision': 'Fresh', 'highestScoringClass': 'Fresh', 'maximumSoftmaxScore': .9,
        }
        def check(value):
            with patch.object(compare, 'sha256', side_effect=[compare.IMAGE_SHA256, compare.TENSOR_SHA256]):
                return compare.validate_android(value, b'software image', bytes(602112))
        self.assertEqual(check(record), [.9, .05, .05])
        for mutation in [
            {'inferenceExecuted': False}, {'interpreterInitialized': False},
            {'loadedModelSha256': 'wrong'}, {'experimentalThreshold': .5},
            {'classMapping': {'Fresh': 2, 'Moderate': 1, 'Spoiled': 0}},
            {'thresholdDecision': 'Spoiled'},
        ]:
            value = copy.deepcopy(record)
            value.update(mutation)
            with self.assertRaises(ValueError):
                check(value)

    def test_original_notebook_function_is_preserved_verbatim(self):
        root = Path(__file__).resolve().parents[1]
        notebook = json.loads((root / 'docs/ai_training/AquaSense_Model_Validation.ipynb').read_text(encoding='utf-8'))
        source = ''.join(notebook['cells'][150]['source'])
        self.assertEqual(hashlib.sha256(source.encode()).hexdigest(),
                         'b9c8c3f2f4a2868edad37eadc8e2c355d5382aba1b5e151744765992f5e538c2')
        adapter = (root / 'tools/gills_v3_notebook_preprocessing.py').read_text(encoding='utf-8')
        original_function = next(n for n in ast.parse(source).body
                                 if isinstance(n, ast.FunctionDef) and n.name == 'preprocess_image')
        copied_function = next(n for n in ast.parse(adapter).body
                               if isinstance(n, ast.FunctionDef) and n.name == 'preprocess_image')
        self.assertEqual(ast.get_source_segment(source, original_function),
                         ast.get_source_segment(adapter, copied_function))


if __name__ == '__main__':
    unittest.main()
