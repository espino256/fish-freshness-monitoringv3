/* AquaSense's bounded RGB JPEG adapter. Original trained weights are untouched.
 * libjpeg-turbo 2.1.4 / JDCT_IFAST / fancy chroma upsampling matches TF 2.21
 * DecodeImage's JPEG defaults. No EXIF transform, rescale, crop or normalization.
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <setjmp.h>
#include <string.h>
#include <math.h>
#include "jpeglib.h"

#if defined(_WIN32)
#define AQ_EXPORT __declspec(dllexport)
#else
#define AQ_EXPORT __attribute__((visibility("default")))
#endif

typedef struct {
  struct jpeg_decompress_struct decoder;
  struct jpeg_error_mgr errors;
  jmp_buf jump;
  unsigned char *pixels;
  int created;
} DecodeContext;

static void reject_jpeg(j_common_ptr decoder) {
  DecodeContext *context = (DecodeContext *)decoder->client_data;
  longjmp(context->jump, 1);
}

static void reject_warning(j_common_ptr decoder, int level) {
  if (level < 0) reject_jpeg(decoder);
}

AQ_EXPORT void aquasense_image_free(void *buffer) { free(buffer); }

/* TensorFlow ResizeBilinear: float32 coordinates and intermediates, half-pixel
 * centers, align_corners=false, no antialiasing. No output quantization.
 */
AQ_EXPORT int aquasense_resize_rgb(const unsigned char *pixels, size_t length,
    int width, int height, float *output, size_t output_count) {
  if (!pixels || !output || width < 1 || height < 1 ||
      (uint64_t)width * height > 16000000u ||
      length != (size_t)width * height * 3u || output_count != 224u * 224u * 3u) return 2;
  const float sx = (float)width / 224.0f;
  const float sy = (float)height / 224.0f;
  for (int y = 0; y < 224; ++y) {
    const float in_y = ((float)y + 0.5f) * sy - 0.5f;
    const int floor_y = (int)floorf(in_y);
    const int y0 = floor_y < 0 ? 0 : floor_y;
    const int y1 = floor_y + 1 < height ? floor_y + 1 : height - 1;
    const float dy = in_y - (float)floor_y;
    for (int x = 0; x < 224; ++x) {
      const float in_x = ((float)x + 0.5f) * sx - 0.5f;
      const int floor_x = (int)floorf(in_x);
      const int x0 = floor_x < 0 ? 0 : floor_x;
      const int x1 = floor_x + 1 < width ? floor_x + 1 : width - 1;
      const float dx = in_x - (float)floor_x;
      for (int c = 0; c < 3; ++c) {
        const float a = pixels[((size_t)y0 * width + x0) * 3 + c];
        const float b = pixels[((size_t)y0 * width + x1) * 3 + c];
        const float d = pixels[((size_t)y1 * width + x0) * 3 + c];
        const float e = pixels[((size_t)y1 * width + x1) * 3 + c];
        const float top = a + (b - a) * dx;
        const float bottom = d + (e - d) * dx;
        output[(y * 224 + x) * 3 + c] = top + (bottom - top) * dy;
      }
    }
  }
  return 0;
}

/* Returns 0 on success; 1 malformed/unsupported, 2 dimensions/size, 3 memory.
 * Caller owns *pixels on success and frees it via aquasense_image_free.
 * No native buffer is retained across calls or passed across Dart isolates.
 */
AQ_EXPORT int aquasense_decode_jpeg(const unsigned char *encoded, size_t length,
                                   unsigned char **pixels, int *width, int *height) {
  if (!pixels || !width || !height) return 1;
  *pixels = NULL; *width = 0; *height = 0;
  if (!encoded || length < 4 || length > 10u * 1024u * 1024u) return 2;
  DecodeContext *context = (DecodeContext *)calloc(1, sizeof(DecodeContext));
  if (!context) return 3;
  context->decoder.err = jpeg_std_error(&context->errors);
  context->errors.error_exit = reject_jpeg;
  context->errors.emit_message = reject_warning;
  context->decoder.client_data = context;
  if (setjmp(context->jump)) {
    free(context->pixels);
    if (context->created) jpeg_destroy_decompress(&context->decoder);
    free(context);
    return 1;
  }
  jpeg_create_decompress(&context->decoder);
  context->created = 1;
  jpeg_mem_src(&context->decoder, encoded, (unsigned long)length);
  if (jpeg_read_header(&context->decoder, TRUE) != JPEG_HEADER_OK) reject_jpeg((j_common_ptr)&context->decoder);
  if (context->decoder.image_width < 100 || context->decoder.image_height < 100 ||
      (uint64_t)context->decoder.image_width * context->decoder.image_height > 16000000u) {
    jpeg_destroy_decompress(&context->decoder); free(context); return 2;
  }
  context->decoder.out_color_space = JCS_RGB;
  context->decoder.dct_method = JDCT_IFAST;
  context->decoder.do_fancy_upsampling = TRUE;
  context->decoder.scale_num = context->decoder.scale_denom = 1;
  jpeg_start_decompress(&context->decoder);
  size_t stride = (size_t)context->decoder.output_width * 3u;
  if (context->decoder.output_components != 3) reject_jpeg((j_common_ptr)&context->decoder);
  context->pixels = (unsigned char *)malloc(stride * context->decoder.output_height);
  if (!context->pixels) {
    jpeg_destroy_decompress(&context->decoder); free(context); return 3;
  }
  while (context->decoder.output_scanline < context->decoder.output_height) {
    JSAMPROW row = context->pixels + stride * context->decoder.output_scanline;
    if (jpeg_read_scanlines(&context->decoder, &row, 1) != 1) reject_jpeg((j_common_ptr)&context->decoder);
  }
  jpeg_finish_decompress(&context->decoder);
  *width = (int)context->decoder.output_width;
  *height = (int)context->decoder.output_height;
  *pixels = context->pixels;
  jpeg_destroy_decompress(&context->decoder);
  free(context);
  return 0;
}
