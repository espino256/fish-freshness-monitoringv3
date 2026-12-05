"""Software-only audit/split/metric tests. Never trains or evaluates a V4 model."""
from dataclasses import replace
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import numpy as np
import pandas as pd
from PIL import Image

import gills_v4_workflow as workflow


class WorkflowTests(unittest.TestCase):
    def setUp(self):
        base=Path('build/critical-ai/test-scratch').resolve()
        base.mkdir(parents=True,exist_ok=True)
        self.temporary=tempfile.TemporaryDirectory(prefix='v4_',dir=base)
        self.root=Path(self.temporary.name).resolve()
        assert self.root.is_relative_to(base)
        self.addCleanup(self.temporary.cleanup)
        self.config=workflow.Config(drive_root=str(self.root),min_groups_per_class=2,
                                   min_field_val_groups_per_class=1,split_trials=80)
        self.run=workflow.create_run(self.config,'software_contract_test')

    def image(self,name,seed=0):
        path=self.root/name
        Image.fromarray(np.random.default_rng(seed).integers(0,256,(113,127,3),dtype='uint8')).save(path)
        return path

    def test_new_run_and_path_guards_preserve_originals(self):
        original=self.root/'AquaSense_Gills_V3_Training'
        original.mkdir()
        checkpoint=original/'original.keras';checkpoint.write_bytes(b'original fixture, not a model')
        with self.assertRaises(ValueError):
            workflow.create_run(self.config,'../escape')
        with self.assertRaises(ValueError):
            workflow.create_run(replace(self.config,threshold=.8),'invalid')
        with self.assertRaises(ValueError):
            workflow._run_path(self.config,original)
        with self.assertRaises(ValueError):
            workflow.resolve_image('../outside.png',self.root)
        self.assertEqual(checkpoint.read_bytes(),b'original fixture, not a model')

    def test_no_training_or_tf_initialization_without_explicit_approval(self):
        with patch.object(workflow,'_tf',side_effect=AssertionError('Must not initialize TF')):
            with self.assertRaises(PermissionError):
                workflow.train_phase(self.config,self.run,approved=False)

    def test_protected_snapshot_detects_changes_without_writing_originals(self):
        original=self.root/'AquaSense_Gills_V3_Training'
        original.mkdir()
        checkpoint=original/'original.keras';checkpoint.write_bytes(b'software-only fixture')
        before=workflow.protected_snapshot(self.config)
        self.assertEqual(workflow.assert_protected_unchanged(self.config,before)['artifacts_checked'],1)
        checkpoint.write_bytes(b'simulated externally changed bytes')
        with self.assertRaises(ValueError):
            workflow.assert_protected_unchanged(self.config,before)

    def test_original_training_config_mismatch_stops_audit_without_repairing_it(self):
        import json
        original=self.root/'AquaSense_Gills_V3_Training';original.mkdir()
        config_path=original/'training_config.json'
        config_path.write_text(json.dumps({'architecture':'WrongArchitecture'}))
        path=self.image('original.png')
        manifest=self.root/'AquaSense_Gills_Splits_V3.csv'
        pd.DataFrame([{'image_path':str(path),'image_sha256':workflow.sha_file(path),
            'label':'Fresh','new_split':'train','fish_group_id':'f1',
            'original_group':'s1','split_group_id':'g1'}]).to_csv(manifest,index=False)
        before=config_path.read_bytes()
        with self.assertRaisesRegex(ValueError,'integrity/leakage'):
            workflow.audit_legacy(self.config,self.run,workflow.sha_file(manifest))
        self.assertEqual(config_path.read_bytes(),before)
        report=json.loads((self.run/'legacy_v3_audit.json').read_text())
        self.assertIn('architecture',report['training_config']['mismatches'])

    def test_group_split_keeps_mixed_label_fish_and_false_strings_out_of_test(self):
        rows=[]
        for group in range(36):
            for label in workflow.CLASSES:
                rows.append({'leakage_group':f'g{group:03d}','physical_fish_id':f'fish{group}',
                    'label':label,'image_sha256':f'{group:03d}-{label}',
                    'field_unseen_by_v3':'false' if group<8 else 'true'})
        frame=pd.DataFrame(rows)
        split=workflow.grouped_split(frame,self.config)
        self.assertTrue(split.groupby('physical_fish_id').split.nunique().eq(1).all())
        self.assertFalse(split.loc[split.split.eq('test'),'leakage_group'].isin({f'g{i:03d}' for i in range(8)}).any())
        for part in ['train','val','test']:
            for label in workflow.CLASSES:
                self.assertGreaterEqual(split[split.split.eq(part)&split.label.eq(label)].leakage_group.nunique(),2)
        pd.testing.assert_frame_equal(frame,pd.DataFrame(rows))

    def test_split_refuses_missing_independent_field_support(self):
        frame=pd.DataFrame([{'leakage_group':f'g{i}','physical_fish_id':f'f{i}',
            'label':'Spoiled','image_sha256':str(i),'field_unseen_by_v3':False} for i in range(20)])
        with self.assertRaisesRegex(ValueError,'independent new-field'):
            workflow.grouped_split(frame,self.config)

    def test_metrics_do_not_accept_an_all_spoiled_model_or_invent_empty_accuracy(self):
        truth=[0,1,2]
        all_spoiled=np.tile([.05,.05,.9],(3,1))
        report=workflow.metrics(truth,all_spoiled)
        self.assertEqual(report['accepted_spoiled_to_fresh'],0)
        self.assertFalse(workflow.proposed_screening(report,self.config))
        abstaining=workflow.metrics(truth,np.tile([.4,.3,.3],(3,1)))
        self.assertIsNone(abstaining['accepted_accuracy'])
        self.assertEqual(abstaining['accepted_images'],0)
        perfect=np.full((3,3),.05);np.fill_diagonal(perfect,.9)
        self.assertTrue(workflow.proposed_screening(workflow.metrics(truth,perfect),self.config))
        for labels,scores,threshold in [([0.5,1,2],perfect,.85),(truth,perfect,.8),
                (truth,[[float('nan'),0,1]]*3,.85)]:
            with self.assertRaises(ValueError):
                workflow.metrics(labels,scores,threshold)

    def test_legacy_audit_checks_hashes_and_does_not_rewrite_the_source(self):
        rows=[]
        for i,label in enumerate(workflow.CLASSES):
            path=self.image(f'legacy{i}.png',i)
            rows.append({'image_path':str(path),'image_sha256':workflow.sha_file(path),'label':label,
                'new_split':['train','val','test'][i],'fish_group_id':str(i),
                'original_group':str(i),'split_group_id':str(i)})
        manifest=self.root/'AquaSense_Gills_Splits_V3.csv'
        pd.DataFrame(rows).to_csv(manifest,index=False)
        before=manifest.read_bytes()
        audit,report=workflow.audit_legacy(self.config,self.run,workflow.sha_file(manifest))
        self.assertEqual(report['rows'],3)
        self.assertEqual(audit.source_kind.unique().tolist(),['legacy_v3'])
        self.assertEqual(manifest.read_bytes(),before)
        self.assertFalse(report['label_truth_verified_by_this_audit'])

    def test_review_does_not_inherit_labels_and_allows_a_new_review_attempt(self):
        path=self.image('field.png')
        facts=workflow.image_facts(path)
        legacy=pd.DataFrame(columns=['image_sha256','legacy_split','dhash'])
        row={**facts,'image_path':str(path),'source_kind':'new_field',
             **{key:'' for key in workflow.REVIEW_COLUMNS}}
        review=self.run/'reviewed_labels.csv';pd.DataFrame([row]).to_csv(review,index=False)
        with self.assertRaisesRegex(ValueError,'No eligible independently'):
            workflow.prepare_reviewed(self.config,self.run,review,legacy)
        row.update(reviewed_label='Fresh',physical_fish_id='software-fish',species='Bangus',
            lighting='software fixture',device='software fixture',capture_domain='software fixture',
            capture_protocol='gills_closeup_full_frame_v1',gills_visible_verified='true',
            independent_label_verified='true',reference_protocol_id='SOFTWARE_TEST_ONLY',
            reference_evidence_id='SOFTWARE_TEST_ONLY',reference_reviewer_id='test',
            reference_reviewed_at='2026-11-30T00:00:00+00:00')
        pd.DataFrame([row]).to_csv(review,index=False)
        result=workflow.prepare_reviewed(self.config,self.run,review,legacy)
        self.assertEqual(result.label.tolist(),['Fresh'])
        self.assertEqual(len(list(self.run.glob('review_*'))),2)

    def test_hash_tree_matches_conservative_hamming_neighbors(self):
        tree=workflow.HashTree()
        values=[0,1,3,0xff,0xffffffff00000000]
        for i,value in enumerate(values):
            tree.add(value,i)
        for value in values:
            expected={i for i,other in enumerate(values) if (value^other).bit_count()<=2}
            self.assertEqual(set(tree.matches(value,2)),expected)

    def test_freeze_copies_bytes_to_new_run_and_detects_manifest_drift(self):
        rows=[]
        for group in range(6):
            for index,label in enumerate(workflow.CLASSES):
                path=self.image(f'capture_{group}_{index}.png',group*3+index)
                rows.append({'image_path':str(path),'image_sha256':workflow.sha_file(path),
                    'leakage_group':f'g{group}','physical_fish_id':f'fish{group}',
                    'label':label,'reviewed_label':label,'label_index':index,
                    'field_unseen_by_v3':True,'independent_label_verified':True,'gills_visible_verified':True})
        frame=pd.DataFrame(rows)
        before={str(path):workflow.sha_file(path) for path in map(Path,frame.image_path)}
        frozen,lock=workflow.freeze_dataset(self.config,self.run,frame)
        self.assertTrue(all(Path(path).is_relative_to(self.run/'images') for path in frozen.image_path))
        self.assertEqual(before,{path:workflow.sha_file(path) for path in before})
        reloaded,_=workflow.locked_manifest(self.run)
        self.assertEqual(len(reloaded),18)
        self.assertEqual(lock['class_mapping'],{'Fresh':0,'Moderate':1,'Spoiled':2})
        manifest=self.run/'gills_v4_frozen_manifest.csv'
        with manifest.open('a') as stream:
            stream.write('\n')
        with self.assertRaisesRegex(ValueError,'drift'):
            workflow.locked_manifest(self.run)


if __name__=='__main__':
    unittest.main()
