"""Build the unexecuted V4 Colab notebook and checksum-pinned preparation bundle."""
from pathlib import Path
import hashlib
import json
import textwrap
import zipfile

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / 'docs' / 'ai_training'
BUILD = ROOT / 'build' / 'critical-ai'
REQUIREMENTS = '''tensorflow[and-cuda]==2.21.0; sys_platform == "linux"
tensorflow==2.21.0; sys_platform != "linux"
numpy==2.5.5
pandas==3.1.1
scikit-learn==1.9.1
Pillow==13.0.0
matplotlib==3.11.2
'''
README = '''AquaSense Gills V4 preparation bundle

Use the separate AquaSense_Gills_V4_Improvement.ipynb in Google Colab.
This archive contains workflow source and pinned requirements, not model weights or datasets.
Original V3 data/checkpoints/reports/backups remain read-only.
TRAINING_APPROVED defaults to False. No training was executed to prepare this bundle.
The notebook and workflow integrity checks are locally generated baselines, not independently supplied original checksums.
'''


def main():
    BUILD.mkdir(parents=True, exist_ok=True)
    DOCS.mkdir(parents=True, exist_ok=True)
    payload = {'gills_v4_workflow.py': (ROOT/'tools/gills_v4_workflow.py').read_bytes(),
               'requirements.txt': REQUIREMENTS.encode(), 'README.txt': README.encode()}
    inventory = {name: hashlib.sha256(data).hexdigest() for name,data in payload.items()}
    bundle = BUILD/'gills-v4-preparation.zip'
    with zipfile.ZipFile(bundle,'w',compression=zipfile.ZIP_DEFLATED) as archive:
        for name,data in payload.items():
            info = zipfile.ZipInfo(name, date_time=(2026,11,30,0,0,0))
            info.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(info,data)
    bundle_sha = hashlib.sha256(bundle.read_bytes()).hexdigest()
    cells = []
    def markdown(source):
        cells.append({'cell_type':'markdown','metadata':{},'source':textwrap.dedent(source).strip()+'\n'})
    def code(source):
        cells.append({'cell_type':'code','metadata':{},'source':textwrap.dedent(source).strip()+'\n',
                      'execution_count':None,'outputs':[]})

    markdown('''
    # AquaSense Gills V4: audited data, separate research candidate
    Prepared workflow, **not an executed training result**. Review and run cells in order.
    The original `AquaSense_Model_Validation.ipynb`, datasets, V3/Eyes/Scales weights,
    validation reports and backups are read-only. Outputs use a new V4 Drive directory.
    Current app stays on Gills V3, threshold **0.85**, official classification disabled.

    Corrected physical Android preprocessing matches the exact original Colab Bangus tensor.
    Original Keras and TFLite still predict Spoiled; independent freshness ground truth is
    unavailable. This does not prove a model generalization failure or establish food safety.

    **Start with a CPU runtime for the read-only audit and manual label review.**
    After approval, a GPU runtime can resume the frozen run for new V4 training.
    Training defaults to disabled and stops before TensorFlow initialization/downloads.
    Do not enable training without the owner's explicit approval. Do not run the original notebook.
    ''')
    markdown(f'''
    ## 1. Upload and verify the preparation bundle
    Upload only `gills-v4-preparation.zip`. Expected SHA-256: `{bundle_sha}`.
    The digest is a locally generated integrity baseline for this prepared bundle.
    Dependencies were tested on Python 3.12; use a compatible Colab Python runtime.
    Installing dependencies changes only this disposable Colab environment.
    ''')
    code(f'''
    from google.colab import files
    from pathlib import Path
    import hashlib, json, sys, zipfile, subprocess
    expected_bundle_sha = {bundle_sha!r}
    expected_files = {inventory!r}
    uploaded = files.upload()
    payload = uploaded['gills-v4-preparation.zip']
    assert hashlib.sha256(payload).hexdigest() == expected_bundle_sha, 'Bundle integrity differs'
    bundle_path = Path('/content/gills-v4-preparation.zip')
    bundle_path.write_bytes(payload)
    workflow_dir = Path('/content/aquasense_v4_workflow_' + expected_bundle_sha[:12])
    workflow_dir.mkdir(exist_ok=True)
    with zipfile.ZipFile(bundle_path) as archive:
        assert set(archive.namelist()) == set(expected_files), 'Unexpected archive entries'
        for name, expected in expected_files.items():
            data = archive.read(name)
            assert hashlib.sha256(data).hexdigest() == expected, name
            target = workflow_dir / name
            if target.exists():
                assert hashlib.sha256(target.read_bytes()).hexdigest() == expected
            else:
                with target.open('xb') as stream:
                    stream.write(data)
    subprocess.check_call([sys.executable, '-m', 'pip', 'install', '-r', str(workflow_dir/'requirements.txt')])
    print('Bundle verified. If Colab requests a runtime restart, restart and rerun this cell.')
    ''')
    code('''
    import importlib.metadata as metadata
    for package, expected in {'tensorflow':'2.21.0', 'numpy':'2.5.5', 'pandas':'3.1.1',
                              'scikit-learn':'1.9.1', 'Pillow':'13.0.0', 'matplotlib':'3.11.2'}.items():
        assert metadata.version(package) == expected, (package, metadata.version(package))
    sys.path.insert(0, str(workflow_dir))
    import gills_v4_workflow as wf
    import pandas as pd
    assert wf.sha_file(Path(wf.__file__)) == expected_files['gills_v4_workflow.py']
    print('Workflow imported; no training or model initialization performed.')
    ''')
    markdown('''
    ## 2. Mount Drive and create a separate run
    For the first audit leave EXISTING_RUN empty. To resume after manual review or a runtime
    switch, paste the exact printed V4 run path. A frozen run cannot change configuration.
    Hashing the existing backup ZIP can take time; it is read-only and never extracted here.
    ''')
    code('''
    from google.colab import drive
    drive.mount('/content/gdrive')
    TRAINING_APPROVED = False  # Change only following explicit owner approval.
    RUN_FINE_TUNING = False    # Optional new V4 Phase 2; never use original V3 checkpoints.
    EXISTING_RUN = ''          # Example: /content/gdrive/MyDrive/AquaSense_Gills_V4_Development/run_...
    if EXISTING_RUN:
        run = Path(EXISTING_RUN).resolve()
        config = wf.Config(**json.loads((run/'workflow_config.json').read_text()))
        wf._run_path(config, run)
    else:
        config = wf.Config()
        run = wf.create_run(config)
    baseline_path = run/'protected_originals_before.json'
    if baseline_path.exists():
        protected_before = json.loads(baseline_path.read_text())
        wf.assert_protected_unchanged(config, protected_before)
    else:
        protected_before = wf.protected_snapshot(config)
        assert protected_before, 'Original Drive sources were not found'
        wf.write_new(baseline_path, protected_before)
    print('RECORD THIS RUN PATH:', run)
    print('Protected original artifacts:', len(protected_before))
    print('Training enabled:', TRAINING_APPROVED, '| mapping:', wf.MAPPING, '| threshold:', config.threshold)
    ''')
    markdown('''
    ## 3. Audit the actual historical V3 source data
    Source: `MyDrive/AquaSense_Gills_Splits_V3.csv`, verified SHA-256
    `5b1baca66902f858c09a2ae88a8f37a6ca77abdedacd8507fa1af01833bab928`.
    Uses the original columns image_path, image_sha256, label, new_split,
    fish_group_id, original_group, split_group_id. Mount aliases are resolved without editing CSVs.
    Inspect class counts, image/hash failures, training_config differences, missing metadata,
    exact duplicates and cross-split perceptual candidates. Similarity is a review lead, not
    proof of duplicate identity. Any integrity/group/configuration failure stops this workflow.
    Old labels remain historical labels until independently reviewed.
    ''')
    code('''
    if (run/'legacy_v3_audited.csv').exists():
        assert wf.sha_file(Path(config.drive_root)/'AquaSense_Gills_Splits_V3.csv') == wf.V3_MANIFEST_SHA
        wf.assert_protected_unchanged(config, protected_before)
        legacy = pd.read_csv(run/'legacy_v3_audited.csv', dtype=str, keep_default_na=False)
        legacy_report = json.loads((run/'legacy_v3_audit.json').read_text())
    else:
        legacy, legacy_report = wf.audit_legacy(config, run)
    print(json.dumps(legacy_report, indent=2))
    display(pd.crosstab(legacy.legacy_split, legacy.legacy_label))
    print('Review:', run/'legacy_near_duplicate_candidates.csv')
    assert legacy_report['training_config']['available'], 'Original training_config.json must be located and reviewed first'
    ''')
    markdown('''
    ## 4. Collect new field captures and create the independent-review sheet
    Put **new** JPEG/PNG field images in `MyDrive/AquaSense_Gills_V4_Input/images/`.
    This cell only reads that folder and writes candidate/review CSVs inside the new run.
    Capture clear gills close-ups as the full frame; do not introduce a hidden inference crop.
    Include multiple independently identified fish, all three independently established freshness
    categories, species (including Bangus), phone and ESP32-CAM devices, distances, lighting,
    handlers and backgrounds. Record camera failures separately rather than labelling them Spoiled.

    Establish Fresh/Moderate/Spoiled with a qualified reference protocol and traceable evidence
    before training. A CSV flag, red color, model prediction, elapsed time alone or unvalidated
    pH reading cannot establish truth. Resolve disagreements; quarantine uncertain labels.
    Use a qualified protocol's predefined category boundaries, reviewers and evidence identifiers.
    Keep sequential observations of the **same physical fish** together even if its label changes.
    ''')
    code('''
    field_root = Path(config.drive_root)/'AquaSense_Gills_V4_Input'/'images'
    assert field_root.is_dir(), 'Collect new independently referenceable field captures first'
    candidate_path = run/'new_field_candidates.csv'
    if not candidate_path.exists():
        images = sorted(p for p in field_root.rglob('*') if p.suffix.lower() in {'.jpg','.jpeg','.png'})
        assert images, 'No new field images found'
        wf.frame_csv(candidate_path, pd.DataFrame({'image_path': list(map(str,images))}))
    if not (run/'review_template.csv').exists():
        wf.make_review_template(config, run, legacy, candidate_path)
    print('Complete a COPY of', run/'review_template.csv')
    print('Save the reviewed copy as', run/'reviewed_labels.csv')
    print('Required review fields:', wf.REVIEW_COLUMNS)
    ''')
    markdown('''
    ## 5. Manual review, quarantine and group construction
    Fill `reviewed_label` with exactly Fresh, Moderate or Spoiled. Provide actual `physical_fish_id`,
    `capture_session_id` and source/video `source_series_id` wherever known (leave unknown session/series
    blank rather than inventing IDs). Document species, lighting, device and capture_domain.
    Set `capture_protocol=gills_closeup_full_frame_v1` only after verifying that framing.
    Set `gills_visible_verified=true` and `independent_label_verified=true` only with supporting review;
    provide reference_protocol_id, reference_evidence_id, reference_reviewer_id and ISO date/time
    reference_reviewed_at. All review fields start blank; legacy labels are never auto-approved.

    Original V3 reserved-test images, known same-fish relatives and perceptually similar held-out
    candidates are quarantined from this V4 development dataset. Byte-identical conflicting labels
    or fish IDs stop preparation. Exact duplicates are represented once in the new manifest;
    source files remain untouched. Perceptual candidates are conservatively grouped for splitting
    and require human review, not automatically relabelled. Code cannot verify reference truth.
    ''')
    code('''
    reviewed_path = run/'reviewed_labels.csv'
    assert reviewed_path.is_file(), 'Stop here and complete independent reference review'
    eligible = wf.prepare_reviewed(config, run, reviewed_path, legacy)
    print('Review audit:', eligible.attrs['review_audit_directory'])
    display(eligible.groupby(['source_kind','label']).size())
    print('Review exclusions and near_duplicate_review.csv before freezing the dataset.')
    ''')
    markdown('''
    ## 6. Freeze group-disjoint data before training
    All physical-fish, session, source-series, historical split groups and conservative perceptual
    relations stay in one split. Mixed-label observations of one fish are allowed within that split.
    Targets are approximately 70/15/15; report actual counts rather than promising exact percentages.
    Default minimum is five independent groups per class in EACH split, plus three new-field groups
    per class in validation. The reserved test uses only new-field groups unseen by V3.
    These are practical minimum-support proposals, not sufficient statistical proof of accuracy.
    If a safe supported split cannot be found, collect/review more groups; do not weaken grouping.
    Copies preserve original encoded bytes and are placed only in this new run's images directory.
    ''')
    code('''
    if (run/'dataset_lock.json').exists():
        frozen, dataset_lock = wf.locked_manifest(run)
    else:
        frozen, dataset_lock = wf.freeze_dataset(config, run, eligible)
    display(pd.crosstab(frozen.split, frozen.label))
    display(frozen.groupby(['split','label']).leakage_group.nunique().unstack(fill_value=0))
    print(json.dumps(dataset_lock, indent=2))
    wf.assert_protected_unchanged(config, protected_before)
    ''')
    markdown('''
    ## 7. Proposed new V4 Phase 1 — approval required
    **Do not run training before explicit approval.** The flag is false by default on every runtime.
    A GPU runtime is useful only after data review/freeze; resume using EXISTING_RUN after switching.
    Model: ImageNet MobileNetV2 frozen backbone, embedded x/127.5-1, global pooling,
    Dense128/ReLU, dropout0.30, three-class float32 softmax. Inputs are the verified CPU
    TensorFlow2.21 decode_image RGB uint8 → float32 half-pixel bilinear224 → raw0..255 pipeline,
    no EXIF transpose and no external normalization. Geometry-only train augmentation:
    horizontal flip, rotation0.03, zoom0.05; no hue/saturation shifts or flips that invent freshness.
    Inverse-frequency training class weights do not replace collecting deficient classes.
    Best epoch selection uses ONLY independent field validation, minimizing accepted Spoiled→Fresh
    first, then maximizing macro-F1 and Spoiled recall. No reserved-test prediction is used here.
    ''')
    code('''
    if not TRAINING_APPROVED:
        raise PermissionError('Training disabled. Obtain explicit approval before enabling new V4 training.')
    import tensorflow as tf
    assert tf.__version__ == '2.21.0', 'Restart Colab after changing TensorFlow'
    print('TensorFlow devices:', tf.config.list_physical_devices('GPU'))
    phase1_checkpoint = wf.train_phase(config, run, phase=1, approved=TRAINING_APPROVED)
    print('New V4 checkpoint:', phase1_checkpoint)
    ''')
    markdown('''
    ## 8. Optional new V4 Phase 2
    If approved and needed, unfreeze only the last20 backbone layers, keep BatchNormalization
    frozen/in inference mode, use Adam1e-5 and the same field-validation selection.
    No original V3 checkpoint is loaded or overwritten. The optional phase must finish before locking.
    ''')
    code('''
    if RUN_FINE_TUNING:
        print(wf.train_phase(config, run, phase=2, approved=TRAINING_APPROVED))
    else:
        print('Fine-tuning not requested; Phase 1 remains the only candidate.')
    ''')
    markdown('''
    ## 9. Lock the validation-selected candidate and fixed threshold
    Compare approved V4 phases using field validation only; freeze the checkpoint hash and mapping.
    Threshold screening at0.85/0.90/0.95 reports per-class coverage/recall and Spoiled→Fresh errors;
    **the exported threshold remains0.85**. Scores remain uncalibrated. Reject a candidate that
    predicts only Spoiled or abstains on Fresh/Moderate despite a superficially high overall score.
    Proposed research gates: Spoiled recall≥0.95, each class recall≥0.70, each class coverage≥0.50,
    accepted Spoiled→Fresh=0. These are starting proposals, not validated food-safety criteria.
    ''')
    code('''
    if (run/'gills_v4_model_lock.json').exists():
        model_lock = json.loads((run/'gills_v4_model_lock.json').read_text())
    else:
        model_lock = wf.lock_candidate(config, run)
    print(json.dumps(model_lock, indent=2))
    print((run/'validation_threshold_screening.json').read_text())
    for path in sorted(run.glob('phase*_history.csv')):
        history = pd.read_csv(path)
        display(history)
        history.plot(x='epoch', y=[name for name in ['loss','val_loss'] if name in history], title=path.name)
    ''')
    markdown('''
    ## 10. One reserved evaluation after the model lock
    Evaluate once; no tuning or training after access. Report confusion matrix, every class's
    recall/support, raw and accepted Spoiled→Fresh errors, abstention/coverage and breakdowns
    by species, device, lighting and domain. Inspect small group counts and uncertainty rather than
    treating zero observed errors as a safety guarantee. Failed proposed gates stay failed.
    A later experiment requires a new protocol and untouched reserved specimens.
    ''')
    code('''
    if (run/'reserved_test_report.json').exists():
        reserved = json.loads((run/'reserved_test_report.json').read_text())
    else:
        reserved = wf.evaluate_reserved(config, run)
    print(json.dumps(reserved, indent=2))
    from IPython.display import Image, display
    display(Image(filename=str(run/'reserved_confusion_matrix.png')))
    ''')
    markdown('''
    ## 11. Float32 TFLite export and future Android fixtures
    Export the locked NEW V4 checkpoint only, with training=False, builtin float32 operators and
    no quantization. Test Keras versus TFLite on validation fixtures: all three scores within1e-4,
    equal top class and equal0.85 decisions. Preserve the encoded images, original TensorFlow
    tensors and hashes for physical Android acceptance; rawRGB tolerance is0.001.
    V4 remains inactive even if these checks pass. This notebook does not claim Android V4
    execution or independent validation. Preserve V3 until separate acceptance is approved.
    ''')
    code('''
    assert (run/'reserved_test_report.json').is_file(), 'Complete the locked reserved evaluation first'
    if (run/'aquasense_gills_v4_model_manifest.json').exists():
        candidate = json.loads((run/'aquasense_gills_v4_model_manifest.json').read_text())
        parity = json.loads((run/'android_reference'/'reference.json').read_text())
    else:
        candidate, parity = wf.export_and_verify(config, run)
    print(json.dumps(candidate, indent=2))
    print('Keras/TFLite fixtures:', len(parity['samples']), '| passed:', parity['passed'])
    print('Physical Android V4 execution:', parity['android_execution_completed'])
    assert candidate['experimental_inference_enabled'] is False
    assert candidate['official_classification_enabled'] is False
    ''')
    markdown('''
    ## 12. Verify originals and package only the new run's research artifacts
    This checks original model/config/report/backup hashes against the locally recorded baseline.
    It does not invent original checksums or imply that source-image truth was verified by software.
    The results archive excludes the copied training images; it includes reference fixtures for
    parity. Do not publish identifiable reference metadata without appropriate authorization.
    No Firebase rules, records, sensor calibration, app activation or firmware is changed here.

    References: [TensorFlow transfer learning](https://www.tensorflow.org/tutorials/images/transfer_learning),
    [group-aware evaluation](https://scikit-learn.org/stable/modules/cross_validation.html#cross-validation-iterators-for-grouped-data),
    [data leakage](https://scikit-learn.org/stable/common_pitfalls.html#data-leakage).
    ''')
    code('''
    preserved = wf.assert_protected_unchanged(config, protected_before)
    if not (run/'protected_originals_after.json').exists():
        wf.write_new(run/'protected_originals_after.json', wf.protected_snapshot(config))
        wf.write_new(run/'preservation_result.json', preserved)
    result_zip = run/'gills_v4_research_results.zip'
    if not result_zip.exists():
        with zipfile.ZipFile(result_zip, 'x', compression=zipfile.ZIP_DEFLATED) as archive:
            for path in sorted(run.rglob('*')):
                if path.is_file() and path != result_zip and 'images' not in path.relative_to(run).parts:
                    archive.write(path, path.relative_to(run))
    print(preserved)
    print('Research result archive:', result_zip, '| SHA-256:', wf.sha_file(result_zip))
    print('Official classification remains disabled. V4 is not activated in AquaSense.')
    ''')
    for index,cell in enumerate(cells):
        cell['id'] = f'gills-v4-{index:02d}'
        if cell['cell_type'] == 'code':
            compile(cell['source'], f'cell_{index}', 'exec')
    notebook = {'cells':cells,'metadata':{'kernelspec':{'display_name':'Python 3','language':'python','name':'python3'},
                 'language_info':{'name':'python'},'colab':{'name':'AquaSense_Gills_V4_Improvement.ipynb','provenance':[]}},
                'nbformat':4,'nbformat_minor':5}
    target = DOCS/'AquaSense_Gills_V4_Improvement.ipynb'
    target.write_text(json.dumps(notebook, indent=1)+'\n',encoding='utf-8')
    provenance = {'bundle':str(bundle.relative_to(ROOT)).replace('\\','/'),'bundle_sha256':bundle_sha,
        'bundle_bytes':bundle.stat().st_size,'files':inventory,'notebook_sha256':hashlib.sha256(target.read_bytes()).hexdigest(),
        'code_cells_compiled':sum(c['cell_type']=='code' for c in cells),'training_executed':False,
        'integrity_provenance':'Locally generated preparation baseline, not independently supplied original hashes'}
    (DOCS/'gills_v4_preparation_integrity.json').write_text(json.dumps(provenance,indent=2)+'\n',encoding='utf-8')
    print(json.dumps(provenance, indent=2))


if __name__ == '__main__':
    main()
