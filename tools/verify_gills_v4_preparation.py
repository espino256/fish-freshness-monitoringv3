"""Check prepared notebook/bundle/original integrity without executing notebook cells."""
import hashlib
import importlib.metadata
import json
from pathlib import Path
import zipfile

from verify_ai_package import verify

ROOT = Path(__file__).resolve().parents[1]


def main():
    result=verify(ROOT/'docs/ai_integration')
    assert result['status']=='PASSED', result
    provenance=json.loads((ROOT/'docs/ai_training/gills_v4_preparation_integrity.json').read_text())
    notebook=ROOT/'docs/ai_training/AquaSense_Gills_V4_Improvement.ipynb'
    assert hashlib.sha256(notebook.read_bytes()).hexdigest()==provenance['notebook_sha256']
    document=json.loads(notebook.read_text())
    codes=[cell for cell in document['cells'] if cell['cell_type']=='code']
    assert len(codes)==13
    for index,cell in enumerate(codes):
        compile(cell['source'],f'prepared_v4_cell_{index}','exec')
        assert cell['outputs']==[] and cell['execution_count'] is None
    bundle=ROOT/provenance['bundle']
    assert hashlib.sha256(bundle.read_bytes()).hexdigest()==provenance['bundle_sha256']
    with zipfile.ZipFile(bundle) as archive:
        assert set(archive.namelist())==set(provenance['files'])
        for name,expected in provenance['files'].items():
            assert hashlib.sha256(archive.read(name)).hexdigest()==expected
        assert archive.read('gills_v4_workflow.py')==(ROOT/'tools/gills_v4_workflow.py').read_bytes()
    original=ROOT/'docs/ai_training/AquaSense_Model_Validation.ipynb'
    assert hashlib.sha256(original.read_bytes()).hexdigest()=='0c9376769e2b48edc879273a82f40fb11f1196984b91f3d9be4aa1f8e04498c5'
    original_codes=[cell for cell in json.loads(original.read_text())['cells'] if cell['cell_type']=='code']
    summary={'original_artifact_checks':len(result['checks']),'status':result['status'],
        'new_notebook_code_cells_compiled':len(codes),
        'original_notebook_code_cells':len(original_codes),
        'original_notebook_cells_with_outputs':sum(bool(cell.get('outputs')) for cell in original_codes),
        'bundle_bytes':bundle.stat().st_size,'training_executed':False,
        'dependencies':{name:importlib.metadata.version(name)
                        for name in ['tensorflow','numpy','pandas','scikit-learn','Pillow','matplotlib']}}
    target=ROOT/'build/critical-ai/final-original-artifact-verification.json'
    target.parent.mkdir(parents=True,exist_ok=True)
    target.write_text(json.dumps({'summary':summary,'original_artifact_verification':result},indent=2)+'\n')
    print(json.dumps(summary,indent=2))


if __name__=='__main__':
    main()
