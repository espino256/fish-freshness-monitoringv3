import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
import { before, after, beforeEach, test } from 'node:test';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { ref, get, set, serverTimestamp } from 'firebase/database';
import { doc, getDoc, setDoc } from 'firebase/firestore';

let env;
const endpoint = (name) => {
  const parsed = new URL(`http://${process.env[name]}`);
  return {host: parsed.hostname, port: Number(parsed.port)};
};
before(async () => {
  env = await initializeTestEnvironment({projectId:'demo-aquasense',
    database: {...endpoint('FIREBASE_DATABASE_EMULATOR_HOST'), rules:await readFile(new URL('../database.rules.json', import.meta.url),'utf8')},
    firestore: {...endpoint('FIRESTORE_EMULATOR_HOST'), rules:await readFile(new URL('../firestore.rules', import.meta.url),'utf8')},
  });
});
beforeEach(async () => {await env.clearDatabase(); await env.clearFirestore();});
after(async () => env?.cleanup());
const human = (uid='inspector1', role='inspector') => env.authenticatedContext(uid,{email_verified:true, role:'authenticated',app_role:role});
const evidence = 'AQUASENSE_AI_V1\n' + JSON.stringify({experimentalPrediction:'Fresh',modelScore:.9,
  modelVersion:'3.0.0-experimental',modelSha256:'dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e',
  officialClassificationEnabled:false,independentValidationCompleted:false,
  inconclusiveReason:'Synthetic rules fixture only. Independent freshness validation pending.'}) + '\n---\n';

test('V3 experimental metadata round-trips under existing RTDB schema without official classification', async () => {
  const db=human().database();
  const row={part:'gills',classification:'Unable to classify',imageUsable:true,width:224,height:224,
    experimentalModel:'aquasense_gills_v3_model.tflite',inferenceStatus:'completed',modelMappingVerified:true,
    timestamp:serverTimestamp(),createdBy:'inspector1',revision:1,isDeleted:false,imageSource:'gallery',
    sessionId:'FISH001',notes:evidence};
  await assertSucceeds(set(ref(db,'visual_inspections/v3-1'),row));
  const saved=(await get(ref(db,'visual_inspections/v3-1'))).val();
  assert.equal(saved.classification,'Unable to classify'); assert.equal(saved.notes,evidence);
  assert.equal(saved.confidence,undefined); assert.equal(saved.ph,undefined);
  for(const client of [env.unauthenticatedContext(),human('vendor1','vendor'),
    env.authenticatedContext('sensor1',{role:'ph_device'})]) {
    await assertFails(set(ref(client.database(),'visual_inspections/v3-unauthorized'),row));
  }
  await assertFails(set(ref(human('attacker').database(),'visual_inspections/v3-1'),row));
});

test('V3 evidence and session survive owner reads and owner-only mirror writes', async () => {
  const owner=human(); const db=owner.firestore();
  const row={inspectionId:'v3-mirror',inspectorUid:'inspector1',part:'gills',classification:'Unable to classify',
    classificationStatus:'unclassified',imageUsable:true,width:224,height:224,modelIdentity:'aquasense_gills_v3_model.tflite',
    modelMappingVerified:true,inferenceStatus:'completed',imageSource:'gallery',recordSchemaVersion:1,
    revision:1,inspectedAt:new Date(),sessionId:'FISH001',notes:evidence};
  await assertSucceeds(setDoc(doc(db,'visual_inspections/v3-mirror'),row));
  const saved=(await getDoc(doc(db,'visual_inspections/v3-mirror'))).data();
  assert.equal(saved.classificationStatus,'unclassified'); assert.equal(saved.sessionId,'FISH001');
  assert.equal(saved.notes,evidence);
  // Evidence and image metadata remain private to the owner and admins.
  await assertFails(getDoc(doc(human('other').firestore(),'visual_inspections/v3-mirror')));
  await assertFails(getDoc(doc(env.unauthenticatedContext().firestore(),'visual_inspections/v3-mirror')));
  await assertFails(getDoc(doc(env.authenticatedContext('sensor1',{role:'ph_device'}).firestore(),'visual_inspections/v3-mirror')));
  await assertFails(setDoc(doc(human('other').firestore(),'visual_inspections/v3-mirror'),row));
});
