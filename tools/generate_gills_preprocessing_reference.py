"""Generate software-only preprocessing references; no model/training execution."""
import argparse
import hashlib
import json
from pathlib import Path


def generate(output):
    import numpy as np
    import tensorflow as tf
    import io
    import PIL
    from PIL import Image
    import gills_v3_notebook_preprocessing as original
    original.tf, original.np = tf, np
    if tf.__version__ != '2.21.0':
        raise ValueError('Use original TensorFlow 2.21.0')
    output = Path(output)
    if output.exists():
        raise ValueError('Choose a new output directory')
    output.mkdir(parents=True)
    y, x = np.mgrid[:113, :127]
    rgb = np.stack([(3*x+5*y) % 256, (7*x+2*y) % 256, (11*x+13*y) % 256], axis=-1).astype('uint8')
    gray = ((9*x+17*y) % 256).astype('uint8')[..., None]
    rgba = np.concatenate([rgb, ((x+y) % 256).astype('uint8')[..., None]], axis=-1)
    rgb16 = rgb.astype('uint16') * 256 + ((x+y) % 256).astype('uint16')[..., None]
    progressive = io.BytesIO()
    Image.fromarray(rgb).save(progressive, format='JPEG', progressive=True, quality=95)
    images = {
        'rgb.jpg': tf.io.encode_jpeg(rgb).numpy(),
        'progressive.jpg': progressive.getvalue(),
        'gray.jpg': tf.io.encode_jpeg(gray, format='grayscale').numpy(),
        'rgb.png': tf.io.encode_png(rgb).numpy(),
        'rgba.png': tf.io.encode_png(rgba).numpy(),
        'rgb16.png': tf.io.encode_png(rgb16).numpy(),
    }
    samples = []
    for name, encoded in images.items():
        path = output / name
        path.write_bytes(encoded)
        tensor = original.preprocess_image(path)
        samples.append({'image': name, 'image_sha256': hashlib.sha256(encoded).hexdigest(),
                        'tensor_sha256': hashlib.sha256(tensor.astype('<f4').tobytes()).hexdigest(),
                        'source_dimensions': [127, 113], 'shape': list(tensor.shape),
                        'pixel_range': [float(tensor.min()), float(tensor.max())]})
    small = np.array([[[0,20,40],[224,20,40]],[[0,20,40],[224,20,40]]],dtype='uint8')
    resized = tf.image.resize(small, (224,224), method='bilinear').numpy()
    result = {'kind': 'synthetic_software_preprocessing_reference', 'scientific_validation': False,
              'tensorflow_version': tf.__version__, 'original_notebook_step': '46B',
              'progressive_fixture_encoder': 'Pillow ' + PIL.__version__,
              'model_execution': False, 'samples': samples,
              'small_bilinear_samples': {str(x): resized[0,x].astype(float).tolist() for x in [56,112]}}
    (output/'reference.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result,indent=2))


if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output',type=Path)
    generate(parser.parse_args().output)
