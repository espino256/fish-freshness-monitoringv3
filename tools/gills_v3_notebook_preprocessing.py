"""Original Gills V3 preprocessing, extracted verbatim from notebook code cell 150.

Notebook: docs/ai_training/AquaSense_Model_Validation.ipynb, STEP 46B.
Function body is preserved; prepare_original is a byte-input diagnostic adapter.
No EXIF transpose, pixel rescaling, augmentation, training or model writing.
TensorFlow/numpy imports are lazy so the source contract can be audited locally.
"""
import tempfile
from pathlib import Path


def preprocess_image(path):

    image = tf.io.decode_image(
        tf.io.read_file(str(path)),
        channels=3,
        expand_animations=False
    )

    image.set_shape([None, None, 3])

    image = tf.image.resize(
        image,
        (224, 224),
        method="bilinear"
    )

    image = tf.cast(
        image,
        tf.float32
    )

    image = tf.ensure_shape(
        image,
        [224, 224, 3]
    )

    image = tf.expand_dims(
        image,
        axis=0
    )

    values = image.numpy()

    assert values.shape == (
        1, 224, 224, 3
    )

    assert np.isfinite(values).all()

    assert values.min() >= 0

    assert values.max() <= 255.001

    return values


def prepare_original(encoded_bytes):
    global tf, np
    import tensorflow as tf
    import numpy as np

    decoded = tf.io.decode_image(encoded_bytes, channels=3, expand_animations=False)
    height, width = map(int, decoded.shape[:2])
    # Preserve the actual original path-based function rather than replace its decoder.
    with tempfile.TemporaryDirectory() as directory:
        image_file = Path(directory) / "original-input.jpg"
        image_file.write_bytes(encoded_bytes)
        tensor = preprocess_image(image_file)
    return {
        "tensor": tensor,
        "orientation": {
            "policy": "Original notebook TF decode_image; no EXIF transpose or user rotation",
            "decoded_width": width,
            "decoded_height": height,
            "oriented_width": width,
            "oriented_height": height,
        },
    }
