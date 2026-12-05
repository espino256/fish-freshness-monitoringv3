"""Prepared Gills V4 research workflow. Importing this module never trains.

Original V3 data/checkpoints are read-only. All outputs belong to a new V4 run.
Independent label assertions require human/reference review; code cannot prove
freshness from a CSV flag, color, model output or a pH reading alone.
"""
from dataclasses import asdict, dataclass
from datetime import datetime, timezone
from pathlib import Path
import hashlib
import json
import math
import re
import shutil

import numpy as np
import pandas as pd
from PIL import Image
from sklearn.metrics import classification_report, confusion_matrix, f1_score

CLASSES = ['Fresh', 'Moderate', 'Spoiled']
MAPPING = dict(zip(CLASSES, range(3)))
V3_MANIFEST_SHA = '5b1baca66902f858c09a2ae88a8f37a6ca77abdedacd8507fa1af01833bab928'
REVIEW_COLUMNS = [
    'reviewed_label', 'physical_fish_id', 'capture_session_id', 'source_series_id',
    'species', 'lighting', 'device', 'capture_domain', 'capture_protocol',
    'gills_visible_verified', 'independent_label_verified', 'reference_protocol_id',
    'reference_evidence_id', 'reference_reviewer_id', 'reference_reviewed_at',
]


@dataclass(frozen=True)
class Config:
    drive_root: str = '/content/gdrive/MyDrive'
    seed: int = 42
    threshold: float = .85
    batch_size: int = 16
    min_groups_per_class: int = 5
    min_field_val_groups_per_class: int = 3
    near_duplicate_distance: int = 4
    split_trials: int = 3000
    phase1_epochs: int = 30
    phase2_epochs: int = 15
    fine_tune_last_layers: int = 20
    min_spoiled_recall: float = .95
    min_class_recall: float = .70
    min_class_coverage: float = .50


def sha_file(path):
    digest = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def write_new(path, value):
    path = Path(path)
    with path.open('x', encoding='utf-8') as stream:
        json.dump(value, stream, indent=2, allow_nan=False)
        stream.write('\n')


def frame_csv(path, frame):
    with Path(path).open('x', encoding='utf-8', newline='') as stream:
        frame.to_csv(stream, index=False)


def resolve_image(value, drive_root):
    """Rebase the original /content/drive mount alias without modifying CSVs."""
    root = Path(drive_root).resolve()
    text = str(value).replace('\\', '/')
    if '/MyDrive/' in text:
        text = text.split('/MyDrive/', 1)[1]
    path = Path(text)
    resolved = (path if path.is_absolute() else root / path).resolve()
    if not resolved.is_relative_to(root):
        raise ValueError('Image path must stay inside the selected Drive root')
    return resolved


def create_run(config, run_id=None):
    if config.threshold != .85:
        raise ValueError('The experimental threshold must remain 0.85')
    if (config.min_groups_per_class < 2 or config.min_field_val_groups_per_class < 1 or
            config.batch_size < 1 or config.split_trials < 1 or
            not 0 < config.min_class_recall <= config.min_spoiled_recall <= 1 or
            not 0 < config.min_class_coverage <= 1):
        raise ValueError('Invalid proposed research configuration')
    run_id = run_id or datetime.now(timezone.utc).strftime('run_%Y%m%d_%H%M%S_%f')
    if not re.fullmatch(r'[A-Za-z0-9_-]+', run_id):
        raise ValueError('Unsafe run identifier')
    run = Path(config.drive_root).resolve() / 'AquaSense_Gills_V4_Development' / run_id
    run.mkdir(parents=True, exist_ok=False)
    write_new(run / 'workflow_config.json', asdict(config))
    return run


def _run_path(config, run):
    run = Path(run).resolve()
    expected = Path(config.drive_root).resolve() / 'AquaSense_Gills_V4_Development'
    if expected.resolve() != expected or run.parent != expected:
        raise ValueError('Outputs must stay in a newly created V4 run, away from original artifacts')
    if json.loads((run/'workflow_config.json').read_text()) != asdict(config):
        raise ValueError('Frozen workflow configuration differs')
    return run


def _true(values):
    return values.astype(str).str.lower().eq('true')


def protected_snapshot(config):
    """Read-only fingerprints of original manifests, checkpoints/reports/backups."""
    root=Path(config.drive_root).resolve()
    folders=[root/'AquaSense_Gills_V3_Training',root/'AquaSense_Experimental_Training_V7'/'Eyes_V4',
             root/'AquaSense_Experimental_Training_V7'/'Scales_V3',root/'AquaSense_AI_Model_Backups']
    paths=list(root.glob('AquaSense_Gills_*.csv'))
    for folder in folders:
        if folder.is_dir():
            paths.extend(p for p in folder.rglob('*') if p.is_file() and
                         p.suffix.lower() in {'.keras','.h5','.tflite','.json','.csv','.zip'})
    return {str(path.relative_to(root)):sha_file(path) for path in sorted(set(paths))}


def assert_protected_unchanged(config,before):
    after=protected_snapshot(config)
    if after!=before:
        raise ValueError('Original source artifact inventory or bytes changed; stop and investigate')
    return {'original_artifacts_unchanged':True,'artifacts_checked':len(after),
            'hash_provenance':'Read-only local before/after integrity baseline, not newly supplied original checksums'}


def image_facts(path):
    path = Path(path)
    if path.stat().st_size > 10 * 1024 * 1024:
        raise ValueError('Image exceeds unchanged mobile 10 MiB limit')
    with Image.open(path) as source:
        if source.format not in {'JPEG', 'PNG'}:
            raise ValueError('Only JPEG/PNG match the current mobile contract')
        if source.format == 'JPEG' and source.mode not in {'RGB', 'L'}:
            raise ValueError('JPEG color space is outside the verified mobile RGB/grayscale decoder contract')
        w, h = source.size
        if min(w, h) < 100 or w * h > 16000000:
            raise ValueError('Image dimensions exceed the mobile contract')
        source.verify()
    with Image.open(path) as source:
        # Duplicate candidates, not freshness classification or a training crop.
        small = np.asarray(source.convert('L').resize((9, 8)))
        bits = (small[:, 1:] > small[:, :-1]).reshape(-1)
        dhash = 0
        for bit in bits:
            dhash = (dhash << 1) | int(bit)
        rgb = np.asarray(source.convert('RGB'), dtype=float) / 255
        luminance = rgb @ np.array([.2126, .7152, .0722])
    return {'image_sha256': sha_file(path), 'dhash': f'{dhash:016x}',
            'width': w, 'height': h, 'brightness_review_only': float(luminance.mean()),
            'detail_review_only': float(luminance.var())}


def audit_legacy(config, run, expected_sha=V3_MANIFEST_SHA):
    """Read the actual V3 CSV and images, preserving all source columns/files."""
    run = _run_path(config, run)
    manifest = Path(config.drive_root) / 'AquaSense_Gills_Splits_V3.csv'
    if sha_file(manifest) != expected_sha:
        raise ValueError('Original V3 manifest SHA mismatch; do not replace it')
    frame = pd.read_csv(manifest, dtype=str, keep_default_na=False)
    required = {'image_path', 'image_sha256', 'label', 'new_split',
                'fish_group_id', 'original_group', 'split_group_id'}
    if not required.issubset(frame.columns):
        raise ValueError(f'Original manifest schema differs: {sorted(frame.columns)}')
    if not frame.image_path.is_unique or not frame.label.isin(CLASSES).all():
        raise ValueError('Duplicate paths or unknown original labels')
    if not frame.new_split.isin(['train', 'val', 'test']).all():
        raise ValueError('Unknown original split')
    leaks = {}
    for column in ['fish_group_id', 'original_group', 'split_group_id', 'image_sha256']:
        valid = frame[frame[column].str.strip().ne('')]
        leaks[column] = int((valid.groupby(column).new_split.nunique() > 1).sum())
    records, problems = [], []
    for row in frame.to_dict('records'):
        try:
            path = resolve_image(row['image_path'], config.drive_root)
            facts = image_facts(path)
            if facts['image_sha256'] != row['image_sha256']:
                raise ValueError('Original image hash differs')
            records.append({**row, **facts, 'image_path': str(path),
                            'legacy_label': row['label'], 'legacy_split': row['new_split'],
                            'source_kind': 'legacy_v3'})
        except (OSError, ValueError) as error:
            problems.append({'image_path': row['image_path'], 'reason': str(error)})
    counts = pd.crosstab(frame.new_split, frame.label).to_dict()
    duplicate_candidates, tree = [], HashTree()
    for index, row in enumerate(records):
        value = int(row['dhash'], 16)
        for other in tree.matches(value, config.near_duplicate_distance):
            prior = records[other]
            duplicate_candidates.append({'image_a': prior['image_path'], 'image_b': row['image_path'],
                'cross_split': prior['new_split'] != row['new_split'],
                'distance': (value ^ int(prior['dhash'], 16)).bit_count(),
                'proven_duplicate': prior['image_sha256'] == row['image_sha256']})
        tree.add(value, index)
    frame_csv(run / 'legacy_near_duplicate_candidates.csv', pd.DataFrame(duplicate_candidates))
    missing_groups = {name: int(frame[name].str.strip().eq('').sum())
                      for name in ['fish_group_id', 'original_group', 'split_group_id', 'image_sha256']}
    conflicting_hashes = int((frame.groupby('image_sha256').label.nunique() > 1).sum())
    config_path = Path(config.drive_root) / 'AquaSense_Gills_V3_Training' / 'training_config.json'
    config_audit = {'available': config_path.is_file(), 'mismatches': {}}
    if config_path.is_file():
        original_config = json.loads(config_path.read_text(encoding='utf-8'))
        expected_config = {'architecture': 'MobileNetV2', 'initial_weights': 'ImageNet',
            'dataset_manifest': manifest.name, 'dataset_manifest_sha256': expected_sha,
            'input_shape': [224,224,3], 'input_dtype': 'float32', 'input_pixel_range': [0,255],
            'color_order': 'RGB', 'resize_method': 'bilinear', 'normalization': 'embedded_rescaling',
            'class_names': CLASSES, 'class_mapping': MAPPING,
            'independent_specimen_validation': False, 'official_classification_enabled': False}
        config_audit.update({'sha256': sha_file(config_path), 'values': original_config,
            'mismatches': {key: {'expected': value, 'actual': original_config.get(key)}
                          for key,value in expected_config.items() if original_config.get(key) != value}})
        formula = str(original_config.get('normalization_formula', '')).replace(' ', '')
        if formula != 'x/127.5-1':
            config_audit['mismatches']['normalization_formula'] = formula
    report = {'manifest_sha256': expected_sha, 'rows': len(frame), 'training_config': config_audit,
              'counts': counts, 'known_cross_split_group_violations': leaks,
              'exact_duplicate_rows': int(frame.image_sha256.duplicated().sum()),
              'exact_duplicate_label_conflicts': conflicting_hashes,
              'missing_group_or_hash_rows': missing_groups,
              'near_duplicate_candidates': len(duplicate_candidates),
              'cross_split_near_duplicate_candidates': sum(row['cross_split'] for row in duplicate_candidates),
              'near_duplicate_note': 'Perceptual candidates require visual review; similarity alone does not prove leakage',
              'image_problems': problems, 'label_truth_verified_by_this_audit': False,
              'species_lighting_background_bias_proven': False,
              'capture_metadata_nonempty_rows': {
                  name: int(frame[name].str.strip().ne('').sum()) if name in frame else 0
                  for name in ['species','fish_species','lighting','device','capture_domain',
                               'reference_protocol_id','reference_evidence_id']},
              'original_files_modified': False}
    write_new(Path(run) / 'legacy_v3_audit.json', report)
    if problems or any(leaks.values()) or config_audit['mismatches'] or any(missing_groups.values()) or conflicting_hashes:
        raise ValueError('Legacy audit found integrity/leakage problems; inspect its report')
    audit = pd.DataFrame(records)
    frame_csv(Path(run) / 'legacy_v3_audited.csv', audit)
    return audit, report


def make_review_template(config, run, legacy, additional_csv=None):
    run = _run_path(config, run)
    rows = legacy.to_dict('records')
    if additional_csv:
        extra = pd.read_csv(additional_csv, dtype=str, keep_default_na=False)
        if 'image_path' not in extra:
            raise ValueError('Additional candidate CSV requires image_path')
        for row in extra.to_dict('records'):
            path = resolve_image(row['image_path'], config.drive_root)
            facts = image_facts(path)
            if row.get('image_sha256') and row['image_sha256'] != facts['image_sha256']:
                raise ValueError('New capture image SHA mismatch')
            rows.append({**row, **facts, 'image_path': str(path), 'source_kind': 'new_field',
                         'legacy_label': '', 'legacy_split': ''})
    result = pd.DataFrame(rows).fillna('')
    if not result.image_path.is_unique:
        raise ValueError('Candidate paths must be unique')
    for field in REVIEW_COLUMNS:
        result[field] = ''  # Never promote historical/model labels to reference truth.
    frame_csv(Path(run) / 'review_template.csv', result)
    return result


class Union:
    def __init__(self, count):
        self.parent = list(range(count))

    def find(self, i):
        while self.parent[i] != i:
            self.parent[i] = self.parent[self.parent[i]]
            i = self.parent[i]
        return i

    def join(self, a, b):
        self.parent[self.find(b)] = self.find(a)


class HashTree:
    """BK tree for conservative near-duplicate grouping, not label inference."""
    def __init__(self):
        self.root = None

    def matches(self, value, radius):
        result, stack = [], [self.root] if self.root else []
        while stack:
            key, indices, children = stack.pop()
            distance = (key ^ value).bit_count()
            if distance <= radius:
                result.extend(indices)
            stack.extend(child for edge, child in children.items()
                         if distance - radius <= edge <= distance + radius)
        return result

    def add(self, value, index):
        if self.root is None:
            self.root = [value, [index], {}]
            return
        node = self.root
        while True:
            distance = (node[0] ^ value).bit_count()
            if distance == 0:
                node[1].append(index)
                return
            if distance not in node[2]:
                node[2][distance] = [value, [index], {}]
                return
            node = node[2][distance]


def prepare_reviewed(config, run, reviewed_csv, legacy):
    run = _run_path(config, run)
    attempt = run / ('review_' + datetime.now(timezone.utc).strftime('%Y%m%d_%H%M%S_%f'))
    attempt.mkdir(exist_ok=False)
    reviewed = pd.read_csv(reviewed_csv, dtype=str, keep_default_na=False)
    required = set(REVIEW_COLUMNS + ['image_path', 'image_sha256', 'source_kind'])
    if not required.issubset(reviewed.columns) or not reviewed.image_path.is_unique:
        raise ValueError('Reviewed CSV schema/unique image paths differ')
    original = legacy.set_index('image_sha256')
    legacy_hashes = set(legacy.image_sha256)
    heldout_hashes = set(legacy.loc[legacy.legacy_split.eq('test'), 'image_sha256'])
    heldout_tree = HashTree()
    for i, value in enumerate(legacy.loc[legacy.legacy_split.eq('test'),'dhash']):
        heldout_tree.add(int(value,16),i)
    heldout_fish_ids = set(reviewed.loc[reviewed.image_sha256.isin(heldout_hashes),'physical_fish_id'].str.strip()) - {''}
    legacy_tree = HashTree()
    for i, value in enumerate(legacy.dhash):
        legacy_tree.add(int(value, 16), i)
    kept, rejected = [], []
    evidence = ['physical_fish_id', 'species', 'lighting', 'device', 'capture_domain',
                'reference_protocol_id', 'reference_evidence_id', 'reference_reviewer_id',
                'reference_reviewed_at']
    for row in reviewed.to_dict('records'):
        reason = ''
        try:
            path = resolve_image(row['image_path'], config.drive_root)
            facts = image_facts(path)
            if facts['image_sha256'] != row['image_sha256']:
                raise ValueError('Reviewed image changed')
            if row['reviewed_label'] not in CLASSES or any(not row[k].strip() for k in evidence):
                raise ValueError('Independent label/specimen/capture provenance is incomplete')
            datetime.fromisoformat(row['reference_reviewed_at'].replace('Z', '+00:00'))
            if row['independent_label_verified'].lower() != 'true' or row['gills_visible_verified'].lower() != 'true':
                raise ValueError('Independent label and visible gills require explicit human confirmation')
            if row['capture_protocol'] != 'gills_closeup_full_frame_v1':
                raise ValueError('Use reviewed full-frame gills closeups; automatic crop is not enabled')
            if row['source_kind'] not in {'legacy_v3', 'new_field'}:
                raise ValueError('Unknown candidate source kind')
            if row['image_sha256'] in heldout_hashes:
                raise ValueError('Original V3 reserved test remains frozen and excluded')
            if row['physical_fish_id'] in heldout_fish_ids or heldout_tree.matches(int(facts['dhash'],16),config.near_duplicate_distance):
                raise ValueError('Known specimen/near-duplicate relationship to the frozen V3 test requires exclusion and review')
            # Preserve known legacy relationships even if a reviewer edits source_kind.
            if row['image_sha256'] in legacy_hashes:
                row['source_kind'] = 'legacy_v3'
                source = original.loc[row['image_sha256']]
                if isinstance(source, pd.DataFrame):
                    source = source.iloc[0]
                for column in ['fish_group_id', 'original_group', 'split_group_id']:
                    row[column] = source[column]
            near_legacy = bool(legacy_tree.matches(int(facts['dhash'],16), config.near_duplicate_distance))
            kept.append({**row, **facts, 'image_path': str(path),
                         'label': row['reviewed_label'], 'label_index': MAPPING[row['reviewed_label']],
                         'field_unseen_by_v3': row['source_kind'] == 'new_field' and not near_legacy})
        except (OSError, ValueError) as error:
            reason = str(error)
        if reason:
            rejected.append({**row, 'exclusion_reason': reason})
    frame_csv(attempt / 'review_exclusions.csv', pd.DataFrame(rejected,columns=list(reviewed.columns)+['exclusion_reason']))
    write_new(attempt/'review_input.json',{'reviewed_csv_sha256':sha_file(reviewed_csv),
              'eligible_before_exact_deduplication':len(kept),'excluded':len(rejected),
              'independent_label_truth_proven_by_software':False})
    if not kept:
        raise ValueError('No eligible independently referenced images. Complete label/capture review first.')
    result = pd.DataFrame(kept).fillna('').reset_index(drop=True)
    for _, duplicate in result.groupby('image_sha256'):
        if duplicate.label.nunique() > 1 or duplicate.physical_fish_id.nunique() > 1:
            raise ValueError('Identical bytes have conflicting labels/specimen IDs; resolve before training')
    result = result.drop_duplicates('image_sha256').reset_index(drop=True)
    graph, tree, pairs = Union(len(result)), HashTree(), []
    for column in ['physical_fish_id', 'capture_session_id', 'source_series_id',
                   'fish_group_id', 'original_group', 'split_group_id']:
        if column not in result:
            continue
        for _, group in result[result[column].astype(str).str.strip().ne('')].groupby(column):
            indices = group.index.tolist()
            for index in indices[1:]:
                graph.join(indices[0], index)
    for i, row in result.iterrows():
        value = int(row.dhash, 16)
        for j in tree.matches(value, config.near_duplicate_distance):
            graph.join(i, j)
            pairs.append({'image_a': result.iloc[j].image_path, 'image_b': row.image_path,
                          'distance': (value ^ int(result.iloc[j].dhash,16)).bit_count(),
                          'status': 'Candidate relationship, conservatively grouped; not proven identity'})
        tree.add(value, i)
    result['leakage_group'] = [f'G{graph.find(i):06d}' for i in result.index]
    frame_csv(attempt / 'near_duplicate_review.csv', pd.DataFrame(pairs))
    frame_csv(attempt / 'eligible_reviewed.csv', result)
    result.attrs['review_audit_directory']=str(attempt)
    return result


def grouped_split(frame, config):
    """Allows mixed-label time series of one fish; keeps its whole group together."""
    if not frame.image_sha256.is_unique:
        raise ValueError('Deduplicate before splitting')
    groups = sorted(frame.leakage_group.unique())
    vectors = np.array([[int(((frame.leakage_group == g) & (frame.label == c)).sum())
                         for c in CLASSES] for g in groups])
    present = vectors > 0
    eligible_test = [i for i,g in enumerate(groups)
                     if _true(frame.loc[frame.leakage_group.eq(g), 'field_unseen_by_v3']).all()]
    minimum = config.min_groups_per_class
    if any(present[eligible_test].sum(axis=0) < minimum):
        raise ValueError('Collect more independent new-field groups per class for a reserved test')
    lower_bound = math.ceil(3 * minimum / max(1, int(present.sum(axis=1).max())))
    n_test = min(len(eligible_test), max(lower_bound, round(len(groups)*.15)))
    n_val = max(lower_bound, round(len(groups)*.15))
    if len(groups)-n_test-n_val < lower_bound:
        raise ValueError('Too few independent groups for three supported splits')
    rng, best = np.random.default_rng(config.seed), None
    target = np.array([.70,.15,.15])[:,None] * vectors.sum(axis=0)
    for _ in range(config.split_trials):
        test = rng.permutation(eligible_test)[:n_test]
        remaining = rng.permutation([i for i in range(len(groups)) if i not in set(test)])
        val, train = remaining[:n_val], remaining[n_val:]
        indices = [train,val,test]
        if any(np.any(present[part].sum(axis=0) < minimum) for part in indices):
            continue
        # Validation must measure actual new capture domains, not just historical stock images.
        val_groups = {groups[i] for i in val}
        field = frame[frame.leakage_group.isin(val_groups) & _true(frame.field_unseen_by_v3)]
        if any(field[field.label.eq(c)].leakage_group.nunique() < config.min_field_val_groups_per_class for c in CLASSES):
            continue
        counts = np.array([vectors[part].sum(axis=0) for part in indices])
        cost = float(np.square((counts-target)/np.maximum(target,1)).sum())
        if best is None or cost < best[0]:
            best = (cost, {groups[i]: split for part,split in zip(indices,['train','val','test']) for i in part})
    if best is None:
        raise ValueError('No safe class-supported split found; collect/review groups instead of weakening safeguards')
    result = frame.copy()
    result['split'] = result.leakage_group.map(best[1])
    for column in ['physical_fish_id','leakage_group','image_sha256']:
        if (result.groupby(column).split.nunique() > 1).any():
            raise ValueError('Cross-split leakage detected')
    return result


def freeze_dataset(config, run, frame):
    run = _run_path(config, run)
    if (not _true(frame.independent_label_verified).all() or not _true(frame.gills_visible_verified).all() or
            not frame.label.eq(frame.reviewed_label).all() or
            not frame.label_index.eq(frame.reviewed_label.map(MAPPING)).all()):
        raise ValueError('Reviewed label provenance/mapping changed before dataset freeze')
    split = grouped_split(frame, config)
    images = run/'images'
    images.mkdir(exist_ok=False)
    split['source_image_path'] = split.image_path
    for index,row in split.iterrows():
        source=Path(row.image_path)
        if sha_file(source)!=row.image_sha256:
            raise ValueError('Image changed before the immutable V4 snapshot')
        destination=images/(row.image_sha256+source.suffix.lower())
        with source.open('rb') as incoming,destination.open('xb') as outgoing:
            shutil.copyfileobj(incoming,outgoing)
        if sha_file(destination)!=row.image_sha256:
            raise ValueError('Snapshot readback hash differs')
        split.loc[index,'image_path']=str(destination)
    frame_csv(run/'gills_v4_frozen_manifest.csv', split)
    lock = {'manifest_sha256': sha_file(run/'gills_v4_frozen_manifest.csv'),
            'config_sha256': sha_file(run/'workflow_config.json'),
            'class_mapping': MAPPING, 'threshold': .85,
            'labels_are_owner_reference_attestations': True,
            'review_audit_directory':frame.attrs.get('review_audit_directory'),
            'official_classification_enabled': False,
            'split_counts': split.groupby(['split','label']).size().unstack(fill_value=0).to_dict(),
            'group_counts': split.groupby(['split','label']).leakage_group.nunique().unstack(fill_value=0).to_dict()}
    write_new(run/'dataset_lock.json', lock)
    return split, lock


def locked_manifest(run):
    run=Path(run)
    lock=json.loads((run/'dataset_lock.json').read_text())
    if (sha_file(run/'gills_v4_frozen_manifest.csv') != lock['manifest_sha256'] or
            sha_file(run/'workflow_config.json') != lock['config_sha256'] or
            lock['class_mapping'] != MAPPING or lock['threshold'] != .85):
        raise ValueError('Frozen dataset/configuration drift')
    return pd.read_csv(run/'gills_v4_frozen_manifest.csv',keep_default_na=False),lock


def metrics(labels, scores, threshold=.85):
    raw_labels=np.asarray(labels)
    if raw_labels.ndim!=1 or raw_labels.dtype.kind=='b' or not np.isin(raw_labels,[0,1,2]).all() or not .85<=threshold<=1:
        raise ValueError('Invalid reference labels or threshold below the fixed 0.85 baseline')
    labels=raw_labels.astype(int);scores=np.asarray(scores,dtype=float)
    if (scores.shape != (len(labels),3) or len(labels)==0 or
            not np.isfinite(scores).all() or np.any(scores<0) or np.any(scores>1) or
            not np.allclose(scores.sum(axis=1),1,atol=1e-5,rtol=0) or
            not np.isin(labels,[0,1,2]).all()):
        raise ValueError('Invalid labels/softmax output')
    predicted=scores.argmax(axis=1);accepted=scores.max(axis=1)>=threshold
    matrix=confusion_matrix(labels,predicted,labels=[0,1,2])
    report=classification_report(labels,predicted,labels=[0,1,2],target_names=CLASSES,
                                 output_dict=True,zero_division=0)
    by_class={}
    for i,name in enumerate(CLASSES):
        mask=labels==i;count=int(mask.sum());covered=int((mask&accepted).sum())
        by_class[name]={'total':count,'accepted':covered,
            'coverage':covered/count if count else None,'recall':report[name]['recall'] if count else None}
    return {'images':len(labels),'confusion_matrix':matrix.tolist(),
        'classification_report':report,'macro_f1':float(f1_score(labels,predicted,labels=[0,1,2],average='macro',zero_division=0)),
        'class_specific':by_class,'threshold':float(threshold),'accepted_images':int(accepted.sum()),
        'coverage':float(accepted.mean()),'accepted_accuracy':float((predicted[accepted]==labels[accepted]).mean()) if accepted.any() else None,
        'raw_spoiled_to_fresh':int(((labels==2)&(predicted==0)).sum()),
        'accepted_spoiled_to_fresh':int(((labels==2)&(predicted==0)&accepted).sum()),
        'confidence_calibrated':False,'official_classification_enabled':False}


def proposed_screening(report, config):
    """Proposed V4 research gates, not validated scientific acceptance criteria."""
    return (report['accepted_spoiled_to_fresh']==0 and
            report['class_specific']['Spoiled']['recall'] is not None and
            report['class_specific']['Spoiled']['recall']>=config.min_spoiled_recall and
            all(v['recall'] is not None and v['recall']>=config.min_class_recall
                for v in report['class_specific'].values()) and
            all(v['coverage'] is not None and v['coverage']>=config.min_class_coverage
                for v in report['class_specific'].values()))


def _tf():
    import tensorflow as tf
    if tf.__version__ != '2.21.0':
        raise ValueError('Use TensorFlow 2.21.0 to retain the verified preprocessing contract')
    return tf


def preprocess(path, label=None):
    tf=_tf()
    with tf.device('/CPU:0'):
        image=tf.io.decode_image(tf.io.read_file(path),channels=3,expand_animations=False)
        image.set_shape([None,None,3])
        image=tf.ensure_shape(tf.cast(tf.image.resize(image,(224,224),method='bilinear'),tf.float32),[224,224,3])
    return image if label is None else (image,tf.cast(label,tf.int32))


def _dataset(frame,config,training=False):
    tf=_tf()
    data=tf.data.Dataset.from_tensor_slices((frame.image_path.astype(str).to_numpy(),frame.label_index.to_numpy(dtype='int32')))
    if training:
        data=data.shuffle(len(frame),seed=config.seed,reshuffle_each_iteration=True)
    return data.map(preprocess,num_parallel_calls=tf.data.AUTOTUNE,deterministic=True).batch(config.batch_size).prefetch(tf.data.AUTOTUNE)


def build_model(seed=42,weights='imagenet'):
    """Architecture construction only; training is separately approval gated."""
    tf=_tf();tf.keras.utils.set_random_seed(seed)
    base=tf.keras.applications.MobileNetV2(input_shape=(224,224,3),include_top=False,weights=weights)
    base.trainable=False
    inputs=tf.keras.Input(shape=(224,224,3),dtype='float32',name='fish_gills_rgb')
    x=tf.keras.Sequential([
        tf.keras.layers.RandomFlip('horizontal',seed=seed),
        tf.keras.layers.RandomRotation(.03,fill_mode='reflect',seed=seed+1),
        tf.keras.layers.RandomZoom(.05,fill_mode='reflect',seed=seed+2),
    ],name='training_augmentation')(inputs)
    x=tf.keras.layers.Rescaling(1/127.5,offset=-1,name='embedded_normalization')(x)
    x=base(x,training=False)
    x=tf.keras.layers.GlobalAveragePooling2D()(x)
    x=tf.keras.layers.Dense(128,activation='relu')(x)
    x=tf.keras.layers.Dropout(.30,seed=seed+3)(x)
    outputs=tf.keras.layers.Dense(3,activation='softmax',dtype='float32',name='freshness_prediction')(x)
    return tf.keras.Model(inputs,outputs,name='AquaSense_Gills_V4'),base.name


def _approved(approved,run):
    if approved is not True:
        raise PermissionError('Training is disabled. Obtain explicit approval before enabling the new V4 training cells.')
    if (Path(run)/'reserved_test_access.json').exists() or (Path(run)/'gills_v4_model_lock.json').exists():
        raise ValueError('Model/test lock already frozen; do not tune after reserved evaluation')


def _scores(model,frame,config):
    return np.asarray(model.predict(_dataset(frame,config),verbose=0),dtype=float)


def train_phase(config,run,phase=1,approved=False):
    _approved(approved,run)  # Before TF initialization or ImageNet downloads.
    run=_run_path(config,run);frame,_=locked_manifest(run)
    if asdict(config) != json.loads((run/'workflow_config.json').read_text()):
        raise ValueError('Frozen workflow configuration differs')
    if phase not in [1,2]:
        raise ValueError('Phase must be 1 or 2')
    checkpoint=run/f'gills_v4_phase{phase}_best.keras'
    if checkpoint.exists() or (run/f'phase{phase}_history.csv').exists():
        raise FileExistsError('Start a new run; do not overwrite a completed training phase')
    tf=_tf();tf.keras.mixed_precision.set_global_policy('float32')
    tf.keras.utils.set_random_seed(config.seed)
    train=frame[frame.split.eq('train')];val=frame[frame.split.eq('val')]
    for row in pd.concat([train,val]).itertuples(index=False):
        if sha_file(row.image_path)!=row.image_sha256:
            raise ValueError('Frozen training/validation image bytes changed')
    field_val=val[val.field_unseen_by_v3.astype(str).str.lower().eq('true')]
    if any(field_val[field_val.label.eq(c)].leakage_group.nunique()<config.min_field_val_groups_per_class for c in CLASSES):
        raise ValueError('Independent field validation support is insufficient')
    if phase==1:
        model,backbone_name=build_model(config.seed)
        write_new(run/'architecture.json',{'backbone_name':backbone_name,'class_mapping':MAPPING,
                   'normalization_embedded':True,'input_range':[0,255],'augmentation_preserves_color':True})
    else:
        model=tf.keras.models.load_model(run/'gills_v4_phase1_best.keras',compile=False)
        base=model.get_layer(json.loads((run/'architecture.json').read_text())['backbone_name'])
        base.trainable=True
        for layer in base.layers:
            layer.trainable=False
        for layer in base.layers[-config.fine_tune_last_layers:]:
            if not isinstance(layer,tf.keras.layers.BatchNormalization):
                layer.trainable=True
    model.compile(optimizer=tf.keras.optimizers.Adam(1e-3 if phase==1 else 1e-5),
                  loss='sparse_categorical_crossentropy',metrics=['accuracy'])
    counts=train.label_index.value_counts()
    if any(i not in counts for i in range(3)):
        raise ValueError('All classes require training examples')
    weights={i:len(train)/(3*int(counts[i])) for i in range(3)}
    class ConservativeCheckpoint(tf.keras.callbacks.Callback):
        def __init__(self):
            super().__init__();self.best=None;self.stale=0;self.records=[]
        def on_epoch_end(self,epoch,logs=None):
            score=_scores(self.model,field_val,config)
            report=metrics(field_val.label_index,score)
            key=(report['accepted_spoiled_to_fresh'],-report['macro_f1'],-report['class_specific']['Spoiled']['recall'])
            self.records.append({'epoch':epoch+1,'field_validation':report})
            if self.best is None or key<self.best:
                self.best=key;self.stale=0;self.model.save(checkpoint)
            else:
                self.stale+=1
            if self.stale>=6:
                self.model.stop_training=True
    checkpoint_callback=ConservativeCheckpoint()
    history=model.fit(_dataset(train,config,True),validation_data=_dataset(val,config),
        epochs=config.phase1_epochs if phase==1 else config.phase2_epochs,
        class_weight=weights,callbacks=[checkpoint_callback,tf.keras.callbacks.CSVLogger(str(run/f'phase{phase}_history.csv'))])
    write_new(run/f'phase{phase}_field_validation_history.json',checkpoint_callback.records)
    write_new(run/f'phase{phase}_history.json',{k:list(map(float,v)) for k,v in history.history.items()})
    return str(checkpoint)


def lock_candidate(config,run):
    run=_run_path(config,run)
    if (run/'reserved_test_access.json').exists():
        raise ValueError('Reserved test has already been accessed')
    frame,dataset_lock=locked_manifest(run);val=frame[frame.split.eq('val')]
    for row in val.itertuples(index=False):
        if sha_file(row.image_path)!=row.image_sha256:
            raise ValueError('Frozen validation image bytes changed')
    field=val[val.field_unseen_by_v3.astype(str).str.lower().eq('true')]
    tf=_tf();candidates=[]
    for phase in [1,2]:
        path=run/f'gills_v4_phase{phase}_best.keras'
        if not path.is_file():
            continue
        model=tf.keras.models.load_model(path,compile=False)
        scores=_scores(model,field,config);report=metrics(field.label_index,scores)
        key=(report['accepted_spoiled_to_fresh'],-report['macro_f1'],-report['class_specific']['Spoiled']['recall'])
        candidates.append((key,path,report,model))
    if not candidates:
        raise ValueError('No new V4 checkpoint exists; training has not been approved/completed')
    _,path,report,model=min(candidates,key=lambda row:row[0])
    val_scores=_scores(model,val,config)
    screening={str(t):metrics(val.label_index,val_scores,t) for t in [.85,.90,.95]}
    write_new(run/'validation_threshold_screening.json',screening)
    lock={'checkpoint':path.name,'checkpoint_sha256':sha_file(path),
          'dataset_lock_sha256':sha_file(run/'dataset_lock.json'),
          'manifest_sha256':dataset_lock['manifest_sha256'],'class_mapping':MAPPING,
          'experimental_threshold':.85,'threshold_selected_using':'fixed requirement; higher thresholds are diagnostics only',
          'selection_used':'independent field validation only; no reserved predictions',
          'field_validation':report,'proposed_validation_screen_passed':proposed_screening(report,config),
          'official_classification_enabled':False,'independent_model_validation_completed':False}
    write_new(run/'gills_v4_model_lock.json',lock)
    return lock


def _locked_model(run):
    run=Path(run);lock=json.loads((run/'gills_v4_model_lock.json').read_text())
    if (sha_file(run/'dataset_lock.json') != lock['dataset_lock_sha256'] or
            lock['class_mapping'] != MAPPING or lock['experimental_threshold'] != .85):
        raise ValueError('Frozen model/decision contract differs')
    checkpoint=run/lock['checkpoint']
    if checkpoint.parent.resolve()!=run.resolve() or not checkpoint.name.startswith('gills_v4_') or sha_file(checkpoint)!=lock['checkpoint_sha256']:
        raise ValueError('New V4 checkpoint identity/path differs')
    return _tf().keras.models.load_model(checkpoint,compile=False),lock


def evaluate_reserved(config,run):
    run=_run_path(config,run);frame,_=locked_manifest(run);model,lock=_locked_model(run)
    write_new(run/'reserved_test_access.json',{'model_lock_sha256':sha_file(run/'gills_v4_model_lock.json'),
              'time_utc':datetime.now(timezone.utc).isoformat(),'policy':'One locked evaluation; no subsequent tuning in this run'})
    test=frame[frame.split.eq('test')].copy()
    for row in test.itertuples(index=False):
        if sha_file(row.image_path)!=row.image_sha256:
            raise ValueError('Frozen reserved image bytes changed')
    scores=_scores(model,test,config)
    report=metrics(test.label_index,scores)
    report['proposed_screening_passed']=proposed_screening(report,config)
    report['criteria_provenance']='Proposed research gates; not validated scientific safety criteria'
    report['model_lock_sha256']=sha_file(run/'gills_v4_model_lock.json')
    report['independent_model_validation_completed']=False
    report['groups_per_class']={c:int(test[test.label.eq(c)].leakage_group.nunique()) for c in CLASSES}
    report['breakdowns']={}
    for column in ['species','lighting','device','capture_domain']:
        report['breakdowns'][column]={}
        for value,part in test.groupby(column):
            position=test.index.get_indexer(part.index)
            report['breakdowns'][column][str(value)]=metrics(part.label_index,scores[position])
    predictions=test.copy()
    for i,c in enumerate(CLASSES):
        predictions[c+'_score']=scores[:,i]
    predictions['predicted_class']=[CLASSES[i] for i in scores.argmax(axis=1)]
    predictions['experimental_decision']=np.where(scores.max(axis=1)>=.85,predictions.predicted_class,'Inconclusive')
    frame_csv(run/'reserved_test_predictions.csv',predictions)
    write_new(run/'reserved_test_report.json',report)
    import matplotlib.pyplot as plt
    fig,axis=plt.subplots(figsize=(5,4))
    matrix=np.asarray(report['confusion_matrix']);axis.imshow(matrix,cmap='Blues')
    axis.set(xticks=range(3),yticks=range(3),xticklabels=CLASSES,yticklabels=CLASSES,
             xlabel='Predicted',ylabel='Reference',title='Gills V4 reserved test')
    for y in range(3):
        for x in range(3):
            axis.text(x,y,str(matrix[y,x]),ha='center',va='center')
    fig.tight_layout();fig.savefig(run/'reserved_confusion_matrix.png',dpi=160);plt.close(fig)
    return report


def export_and_verify(config,run,max_images=50):
    run=_run_path(config,run)
    if not (run/'reserved_test_report.json').is_file():
        raise ValueError('Complete the locked reserved evaluation before exporting a candidate')
    frame,_=locked_manifest(run);model,lock=_locked_model(run);tf=_tf()
    normalization=model.get_layer('embedded_normalization')
    if not np.isclose(float(normalization.scale),1/127.5) or float(normalization.offset)!=-1:
        raise ValueError('Embedded normalization differs')
    output=run/'aquasense_gills_v4_model.tflite'
    if output.exists():
        raise FileExistsError('V4 export already exists; preserve its evidence')
    inputs=tf.keras.Input(batch_size=1,shape=(224,224,3),dtype=tf.float32,name='fish_gills_rgb')
    inference=tf.keras.Model(inputs,model(inputs,training=False))
    converter=tf.lite.TFLiteConverter.from_keras_model(inference)
    converter.optimizations=[]
    converter.target_spec.supported_ops=[tf.lite.OpsSet.TFLITE_BUILTINS]
    converter.inference_input_type=converter.inference_output_type=tf.float32
    payload=converter.convert()
    with output.open('xb') as stream:
        stream.write(payload)
    interpreter=tf.lite.Interpreter(model_path=str(output),num_threads=2);interpreter.allocate_tensors()
    inp,out=interpreter.get_input_details(),interpreter.get_output_details()
    if (len(inp)!=1 or len(out)!=1 or inp[0]['shape'].tolist()!=[1,224,224,3] or
            out[0]['shape'].tolist()!=[1,3] or inp[0]['dtype']!=np.float32 or out[0]['dtype']!=np.float32):
        raise ValueError('Exported tensor contract differs')
    reference=run/'android_reference';reference.mkdir(exist_ok=False)
    samples=[];passed=True
    val=frame[frame.split.eq('val')].sort_values('image_sha256').head(max_images)
    for i,row in enumerate(val.itertuples(index=False)):
        source=Path(row.image_path);encoded=source.read_bytes()
        if sha_file(source)!=row.image_sha256:
            raise ValueError('Reference image changed after dataset freeze')
        tensor=tf.expand_dims(preprocess(str(source)),0).numpy()
        with tf.device('/CPU:0'):
            expected=np.asarray(model(tensor,training=False))[0].astype(float)
        interpreter.set_tensor(inp[0]['index'],tensor);interpreter.invoke()
        actual=interpreter.get_tensor(out[0]['index'])[0].astype(float)
        difference=float(np.max(np.abs(expected-actual)))
        decisions=lambda s: CLASSES[int(s.argmax())] if s.max()>=.85 else 'Inconclusive'
        matched=difference<=1e-4 and int(expected.argmax())==int(actual.argmax()) and decisions(expected)==decisions(actual)
        passed=passed and matched
        image_name=f'{i:03d}'+source.suffix.lower();tensor_name=f'{i:03d}.f32'
        (reference/image_name).write_bytes(encoded);(reference/tensor_name).write_bytes(tensor.astype('<f4').tobytes())
        samples.append({'image':image_name,'image_sha256':sha_file(reference/image_name),
            'tensor':tensor_name,'tensor_sha256':sha_file(reference/tensor_name),
            'keras_scores':expected.tolist(),'tflite_scores':actual.tolist(),
            'maximum_absolute_score_difference':difference,'score_tolerance':1e-4,
            'decision':decisions(actual),'matched':bool(matched)})
    parity={'passed':bool(passed),'samples':samples,'model_sha256':sha_file(output),
            'class_mapping':MAPPING,'experimental_threshold':.85,
            'android_execution_completed':False,'official_classification_enabled':False}
    write_new(reference/'reference.json',parity)
    manifest={'model_id':'aquasense_gills_v4','model_filename':output.name,'model_sha256':sha_file(output),
        'keras_sha256':lock['checkpoint_sha256'],'input_shape':[1,224,224,3],'input_dtype':'float32',
        'color_order':'RGB','pixel_range':[0,255],'normalization_embedded':True,
        'normalization_formula':'x / 127.5 - 1','class_mapping':MAPPING,'experimental_threshold':.85,
        'keras_tflite_parity_passed':bool(passed),'experimental_inference_enabled':False,
        'official_classification_enabled':False,'independent_model_validation_completed':False,
        'status':'RESEARCH_CANDIDATE_REQUIRES_ANDROID_AND_INDEPENDENT_ACCEPTANCE'}
    write_new(run/'aquasense_gills_v4_model_manifest.json',manifest)
    if not passed:
        raise ValueError('Keras/TFLite parity failed; candidate remains disabled')
    return manifest,parity
