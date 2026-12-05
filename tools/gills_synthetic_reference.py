"""C API execution on synthetic RGB. Not upstream fish-reference parity."""
import argparse
import ctypes as c
import hashlib
import json
import os
from pathlib import Path

from verify_ai_package import MODEL_HASH


def generate(library, model):
    model = Path(model).resolve()
    assert hashlib.sha256(model.read_bytes()).hexdigest() == MODEL_HASH
    library = Path(library).resolve()
    directory = os.add_dll_directory(str(library.parent)) if os.name == 'nt' else None
    runtime = c.CDLL(str(library))

    def bind(name, result, *arguments):
        method = getattr(runtime, name)
        method.restype, method.argtypes = result, list(arguments)
        return method

    version = bind('TfLiteVersion', c.c_char_p)
    create_model = bind('TfLiteModelCreateFromFile', c.c_void_p, c.c_char_p)
    delete_model = bind('TfLiteModelDelete', None, c.c_void_p)
    create_options = bind('TfLiteInterpreterOptionsCreate', c.c_void_p)
    threads = bind('TfLiteInterpreterOptionsSetNumThreads', None, c.c_void_p, c.c_int)
    delete_options = bind('TfLiteInterpreterOptionsDelete', None, c.c_void_p)
    create = bind('TfLiteInterpreterCreate', c.c_void_p, c.c_void_p, c.c_void_p)
    delete = bind('TfLiteInterpreterDelete', None, c.c_void_p)
    allocate = bind('TfLiteInterpreterAllocateTensors', c.c_int, c.c_void_p)
    get_input = bind('TfLiteInterpreterGetInputTensor', c.c_void_p, c.c_void_p, c.c_int)
    get_output = bind('TfLiteInterpreterGetOutputTensor', c.c_void_p, c.c_void_p, c.c_int)
    copy_in = bind('TfLiteTensorCopyFromBuffer', c.c_int, c.c_void_p, c.c_void_p, c.c_size_t)
    copy_out = bind('TfLiteTensorCopyToBuffer', c.c_int, c.c_void_p, c.c_void_p, c.c_size_t)
    invoke = bind('TfLiteInterpreterInvoke', c.c_int, c.c_void_p)
    model_pointer = create_model(str(model).encode())
    options = create_options()
    interpreter = None
    try:
        threads(options, 2)
        interpreter = create(model_pointer, options)
        assert interpreter and allocate(interpreter) == 0
        values = [channel for y in range(224) for x in range(224)
                  for channel in (x % 256, (x + y) % 256, y % 256)]
        tensor = (c.c_float * len(values))(*values)
        assert copy_in(get_input(interpreter, 0), tensor, c.sizeof(tensor)) == 0
        assert invoke(interpreter) == 0
        output = (c.c_float * 3)()
        assert copy_out(get_output(interpreter, 0), output, c.sizeof(output)) == 0
        return {'fixture_type': 'synthetic_software_reference', 'scientific_validation': False,
                'upstream_fish_reference_parity': False, 'model_sha256': MODEL_HASH,
                'runtime': version().decode(), 'runtime_library_sha256': hashlib.sha256(library.read_bytes()).hexdigest(),
                'input_shape': [1, 224, 224, 3], 'input_pattern': 'R=x%256, G=(x+y)%256, B=y%256',
                'input_float32_sha256': hashlib.sha256(bytes(tensor)).hexdigest(),
                'output_shape': [1, 3], 'scores': list(output), 'absolute_tolerance': 0.0001}
    finally:
        if interpreter:
            delete(interpreter)
        delete_options(options)
        delete_model(model_pointer)
        if directory:
            directory.close()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--library', required=True)
    parser.add_argument('--model', default='docs/ai_integration/models/aquasense_gills_v3_model.tflite')
    parser.add_argument('--output')
    args = parser.parse_args()
    result = json.dumps(generate(args.library, args.model), indent=2)
    if args.output:
        Path(args.output).write_text(result + '\n', encoding='utf-8')
    print(result)
