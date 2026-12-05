# Verified Gills V3 image preprocessing

This component preserves the original trained TFLite file. It decodes JPEG RGB
with the exact dependency/settings selected by TensorFlow 2.21.0 and resizes
using float32 half-pixel bilinear interpolation. It performs no crop, EXIF
transpose, model invocation, output remapping, or input normalization.

The original notebook's `tf.io.decode_image(channels=3)` uses JDCT_IFAST and
fancy chroma upsampling. Its pinned source is libjpeg-turbo 2.1.4:

- https://github.com/tensorflow/tensorflow/blob/v2.21.0/third_party/jpeg/workspace.bzl
- https://github.com/tensorflow/tensorflow/blob/v2.21.0/tensorflow/core/kernels/image/decode_image_op.cc
- https://github.com/tensorflow/tensorflow/blob/v2.21.0/tensorflow/core/lib/jpeg/jpeg_mem.h

`third_party/libjpeg-turbo-2.1.4.tar.gz` is the unchanged upstream archive,
SHA-256 `a78b05c0d8427a90eb5b4eb08af25309770c8379592bb0b8a863373128e6143f`.
CMake checks this identity before extracting it in the build directory. Builds
do not fetch this dependency from the network. Licenses/notices are preserved in
the archive and in `assets/licenses`, bundled with the app and registered in
Flutter's license registry. This software uses the Independent JPEG Group's code
and libjpeg-turbo. Their original authors retain their copyrights.

JPEG input is limited to 10 MiB and 100x100 through 16 million pixels; native
dimensions are rechecked before scanline allocation. Corrupt/unsupported images
fail closed. C allocations belong to one invocation and are freed on failures;
Dart copies successful RGB/tensor output before releasing native buffers. Missing
native code is an explicit unavailable result, never a silent decoder fallback.
EXIF tags do not affect Gills pixels. The preview follows this same orientation
policy; explicit user rotation remains a separately identifiable image edit.

The Android Gradle build packages the shared library for the app's target ABIs.
Windows CMake packages it next to the executable. For local native unit tests,
build the library with an installed CMake/Visual Studio toolchain:

```powershell
cmake -S native -B build/native-image-host
cmake --build build/native-image-host --config Release --target aquasense_image
$env:AQUASENSE_IMAGE_LIB_PATH = (Resolve-Path build/native-image-host/Release/aquasense_image.dll).Path
# Keep the existing TFLITE_LIB_PATH configuration for real model runtime tests.
flutter test --no-pub
```

On the tested Bangus JPEG, the native decoded RGB SHA-256 and every resized
float32 tensor byte match actual TensorFlow 2.21.0. This is software parity on a
specific image, not independent specimen validation. Browser active inference
remains disabled; its image code is preview-only.
