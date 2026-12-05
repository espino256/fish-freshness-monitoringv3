"""Tensor/architecture checks only: no fitting, model export or V4 accuracy claims."""
from pathlib import Path
import json
import unittest

import numpy as np
import pandas as pd

import gills_v4_workflow as workflow
from gills_v3_notebook_preprocessing import prepare_original

ROOT = Path(__file__).resolve().parents[1]


class TensorContractTests(unittest.TestCase):
    def test_dataset_uses_exact_original_step46b_preprocessing(self):
        directory=ROOT/'docs/ai_integration/fixtures/gills_preprocessing_v3_tf221'
        reference=json.loads((directory/'reference.json').read_text())
        paths=[directory/sample['image'] for sample in reference['samples']]
        frame=pd.DataFrame({'image_path':list(map(str,paths)),'label_index':np.arange(len(paths))%3})
        dataset=workflow._dataset(frame,workflow.Config(batch_size=2))
        actual=np.concatenate([images.numpy() for images,_ in dataset])
        labels=np.concatenate([label.numpy() for _,label in dataset])
        for i,path in enumerate(paths):
            expected=prepare_original(path.read_bytes())['tensor'][0]
            np.testing.assert_array_equal(actual[i],expected)
        np.testing.assert_array_equal(labels,frame.label_index)
        self.assertEqual(actual.dtype,np.float32)

    def test_architecture_embeds_normalization_and_disables_augmentation_for_inference(self):
        import tensorflow as tf
        # Random untrained architecture fixture only; no ImageNet download or checkpoint writes.
        model,backbone_name=workflow.build_model(weights=None)
        self.assertFalse(model.get_layer(backbone_name).trainable)
        normalization=model.get_layer('embedded_normalization')
        np.testing.assert_allclose(normalization(tf.constant([0.,127.5,255.])).numpy(),[-1.,0.,1.],atol=1e-6)
        augmentation=model.get_layer('training_augmentation')
        source=tf.reshape(tf.range(224*224*3,dtype=tf.float32),[1,224,224,3])
        np.testing.assert_array_equal(augmentation(source,training=False).numpy(),source.numpy())
        scores=model(tf.zeros([1,224,224,3],dtype=tf.float32),training=False).numpy()
        self.assertEqual(scores.shape,(1,3))
        self.assertEqual(scores.dtype,np.float32)
        self.assertAlmostEqual(float(scores.sum()),1.,places=6)
        tf.keras.backend.clear_session()


if __name__=='__main__':
    unittest.main()
