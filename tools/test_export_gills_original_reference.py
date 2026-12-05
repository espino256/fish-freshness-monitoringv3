import unittest

from export_gills_original_reference import decision, sha256, validate_orientation


class OriginalReferenceContractTests(unittest.TestCase):
    # Software fixtures only; no original fish-image execution is claimed.
    def test_boundary_decision(self):
        self.assertEqual(decision([.85, .1, .05])['experimental_decision'], 'Fresh')
        self.assertEqual(decision([.849999, .1, .050001])['experimental_decision'], 'Inconclusive')

    def test_mapping(self):
        self.assertEqual(decision([.05, .9, .05])['experimental_decision'], 'Moderate')
        self.assertEqual(decision([.05, .05, .9])['experimental_decision'], 'Spoiled')

    def test_invalid_probabilities(self):
        for scores in [[float('nan'), 0, 1], [float('inf'), 0, 0], [.5, .5, .5], [-.1, .1, 1], [1, 0]]:
            with self.assertRaises(ValueError):
                decision(scores)

    def test_orientation_is_required_not_assumed(self):
        with self.assertRaises(ValueError):
            validate_orientation({})
        actual = {'policy': 'contract-fixture-only', 'decoded_width': 100, 'decoded_height': 200,
                  'oriented_width': 200, 'oriented_height': 100}
        self.assertEqual(validate_orientation(actual), actual)
        with self.assertRaises(ValueError):
            validate_orientation({**actual, 'oriented_width': 0})

    def test_hash_uses_original_bytes(self):
        self.assertNotEqual(sha256(b'unchanged original bytes'), sha256(b'reencoded bytes'))


if __name__ == '__main__':
    unittest.main()
