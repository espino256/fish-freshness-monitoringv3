function timestamp(value, Timestamp) {
  if (typeof value !== 'number' || !Number.isFinite(value) || value <= 0) return null;
  return Timestamp.fromMillis(Math.trunc(value));
}

export function mapBackfillRecord(collection, id, value, Timestamp) {
  if (collection === 'visual_inspections' && /^[A-Za-z0-9_-]{1,128}$/.test(id) && value && typeof value === 'object' && value.isDeleted === true) return { skipped: 'deleted' };
  const diagnostic = diagnoseBackfillRecord(collection, id, value);
  if (diagnostic.issues.length > 0) return null;
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(id) || !value || typeof value !== 'object' || Array.isArray(value)) return null;
  if (collection === 'users') {
    const createdAt = timestamp(value.createdAt, Timestamp);
    if (typeof value.email !== 'string' || value.email.length > 254 || !createdAt ||
        (value.displayName !== undefined && (typeof value.displayName !== 'string' || value.displayName.length > 100))) return null;
    return {
      uid: id,
      email: value.email,
      ...(typeof value.displayName === 'string' && value.displayName ? { displayName: value.displayName } : {}),
      createdAt,
      updatedAt: createdAt,
    };
  }
  if (collection === 'visual_inspections') {
    if (value.isDeleted === true) return { skipped: 'deleted' };
    if (!/^[A-Za-z0-9_-]{1,128}$/.test(id)) return null;
    const inspectedAt = timestamp(value.timestamp, Timestamp);
    const storage = value.imageStorage;
    const parts = ['gills', 'eyes', 'skinScales'];
    const classifications = ['Fresh', 'Moderate', 'Spoiled', 'Unable to classify', 'Unclassified', 'Inconclusive'];
    if (typeof value.createdBy !== 'string' || !value.createdBy || !inspectedAt ||
        !parts.includes(value.part) || !classifications.includes(value.classification) ||
        typeof value.experimentalModel !== 'string' || !value.experimentalModel ||
        typeof value.inferenceStatus !== 'string' || !value.inferenceStatus ||
        !['camera', 'gallery', 'esp32cam'].includes(value.imageSource) ||
        typeof value.imageUsable !== 'boolean' || !Number.isInteger(value.width) ||
        !Number.isInteger(value.height) || value.width < 0 || value.width > 16000 ||
        value.height < 0 || value.height > 16000) return null;
    const official = ['Fresh', 'Moderate', 'Spoiled'].includes(value.classification);
    if (official && (value.modelMappingVerified !== true || value.inferenceStatus !== 'completed')) return null;
    const numericRanges = {
      ph: [0, 14], confidence: [0, 1], meanHue: [0, 360],
      meanSaturation: [0, 1], meanValue: [0, 1], redFraction: [0, 1], usableFraction: [0, 1],
    };
    for (const [field, [minimum, maximum]] of Object.entries(numericRanges)) {
      if (field in value && (typeof value[field] !== 'number' || !Number.isFinite(value[field]) ||
          value[field] < minimum || value[field] > maximum)) return null;
    }
    if ((typeof value.sessionId === 'string' && value.sessionId.length > 100) ||
        (typeof value.notes === 'string' && value.notes.length > 1000) ||
        (typeof value.measurementId === 'string' && !/^[A-Za-z0-9_-]{1,128}$/.test(value.measurementId)) ||
        (value.revision !== undefined && (!Number.isInteger(value.revision) || value.revision < 1))) return null;
    if (storage && (storage.provider !== 'supabase' || storage.bucket !== 'fish-inspections' ||
        storage.contentType !== 'image/jpeg' ||
        storage.objectPath !== `${value.createdBy}/${value.part === 'skinScales' ? 'scales' : value.part}/${id}.jpg` ||
        !Number.isInteger(storage.sizeBytes) || storage.sizeBytes < 1 || storage.sizeBytes > 10485760 ||
        typeof storage.sha256 !== 'string' || !/^[a-f0-9]{64}$/.test(storage.sha256))) return null;
    return {
      inspectionId: id,
      inspectorUid: value.createdBy,
      part: value.part,
      classification: value.classification,
      classificationStatus: official ? 'classified' : 'unclassified',
      imageUsable: value.imageUsable,
      width: value.width,
      height: value.height,
      modelIdentity: value.experimentalModel,
      inferenceStatus: value.inferenceStatus,
      ...(typeof value.modelMappingVerified === 'boolean' ? { modelMappingVerified: value.modelMappingVerified } : {}),
      imageSource: value.imageSource,
      ...(typeof value.ph === 'number' && value.ph >= 0 && value.ph <= 14 ? { ph: value.ph } : {}),
      ...(typeof value.confidence === 'number' && value.confidence >= 0 && value.confidence <= 1 ? { confidence: value.confidence } : {}),
      ...(typeof value.sessionId === 'string' ? { sessionId: value.sessionId } : {}),
      ...(typeof value.notes === 'string' && value.notes.length <= 1000 ? { notes: value.notes } : {}),
      ...(typeof value.measurementId === 'string' ? { measurementId: value.measurementId } : {}),
      ...Object.fromEntries(['meanHue', 'meanSaturation', 'meanValue', 'redFraction', 'usableFraction']
        .filter(key => typeof value[key] === 'number' && Number.isFinite(value[key]))
        .map(key => [key, value[key]])),
      ...(storage ? { imageStorage: {
        provider: storage.provider, bucket: storage.bucket, objectPath: storage.objectPath,
        contentType: storage.contentType, sizeBytes: storage.sizeBytes, sha256: storage.sha256,
      } } : {}),
      inspectedAt,
      recordSchemaVersion: 1,
      revision: Number.isInteger(value.revision) && value.revision >= 1 ? value.revision : 1,
    };
  }
  if (collection === 'measurement_history') {
    const measuredAt = timestamp(value.timestamp, Timestamp);
    if (typeof value.createdBy !== 'string' || !value.createdBy || !measuredAt ||
        typeof value.ph !== 'number' || value.ph < 0 || value.ph > 14 ||
        typeof value.fishOrSessionId !== 'string' || !value.fishOrSessionId ||
        value.fishOrSessionId.length > 100 || typeof value.status !== 'string' || value.status.length > 50 ||
        typeof value.source !== 'string' || value.source.length > 100) return null;
    return {
      measurementId: id,
      inspectorUid: value.createdBy,
      fishOrSessionId: value.fishOrSessionId,
      ph: value.ph,
      status: value.status,
      source: value.source,
      measuredAt,
      recordSchemaVersion: 1,
    };
  }
  return null;
}

/** Return only field names and stable reason codes; never include source values. */
export function diagnoseBackfillRecord(collection, id, value) {
  const issues = [];
  const warnings = [];
  const add = (field, reason) => issues.push({ field, reason });
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(id)) add('$id', 'invalid_record_id');
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    add('$record', 'invalid_record_type');
    return { issues, warnings };
  }
  if (collection !== 'visual_inspections') {
    if (!['users', 'measurement_history'].includes(collection)) add('$collection', 'unsupported_collection');
    else if (collection === 'users') {
      if (typeof value.email !== 'string' || !value.email || value.email.length > 254) add('email', value.email === undefined ? 'missing_required_field' : 'invalid_email_field');
      if (!Number.isFinite(value.createdAt) || value.createdAt <= 0) add('createdAt', 'invalid_timestamp');
      if (value.displayName !== undefined && (typeof value.displayName !== 'string' || value.displayName.length > 100)) add('displayName', 'invalid_optional_field');
    } else {
      if (typeof value.createdBy !== 'string' || !value.createdBy) add('createdBy', 'missing_record_ownership');
      if (!Number.isFinite(value.timestamp) || typeof value.timestamp !== 'number' || value.timestamp <= 0) add('timestamp', 'invalid_timestamp');
      if (typeof value.ph !== 'number' || !Number.isFinite(value.ph) || value.ph < 0 || value.ph > 14) add('ph', 'invalid_numeric_value');
      if (typeof value.fishOrSessionId !== 'string' || !value.fishOrSessionId || value.fishOrSessionId.length > 100) add('fishOrSessionId', 'missing_or_invalid_required_field');
      if (typeof value.status !== 'string' || !value.status || value.status.length > 50) add('status', 'missing_or_invalid_required_field');
      if (typeof value.source !== 'string' || !value.source || value.source.length > 100) add('source', 'missing_or_invalid_required_field');
    }
    return { issues, warnings };
  }
  if (value.isDeleted === true) return { issues: [{ field: 'isDeleted', reason: 'record_is_deleted' }] };
  const requiredString = (field, reason = 'missing_required_field') => {
    if (value[field] === undefined || value[field] === null || value[field] === '') add(field, reason);
    else if (typeof value[field] !== 'string') add(field, 'invalid_type_string');
  };
  requiredString('createdBy', 'missing_record_ownership');
  if (!Number.isFinite(value.timestamp) || typeof value.timestamp !== 'number' || value.timestamp <= 0) add('timestamp', 'invalid_timestamp');
  if (!['gills', 'eyes', 'skinScales'].includes(value.part)) add('part', value.part === undefined ? 'missing_required_field' : 'unsupported_fish_part');
  const supportedClassifications = ['Fresh', 'Moderate', 'Spoiled', 'Unable to classify', 'Unclassified', 'Inconclusive'];
  if (typeof value.classification !== 'string' || !supportedClassifications.includes(value.classification)) add('classification', value.classification === undefined ? 'missing_required_field' : 'unsupported_classification');
  requiredString('experimentalModel');
  requiredString('inferenceStatus');
  if (!['camera', 'gallery', 'esp32cam'].includes(value.imageSource)) add('imageSource', value.imageSource === undefined ? 'missing_required_field' : 'unsupported_image_source');
  if (typeof value.imageUsable !== 'boolean') add('imageUsable', value.imageUsable === undefined ? 'missing_required_field' : 'invalid_type_boolean');
  for (const field of ['width', 'height']) {
    if (!Number.isInteger(value[field]) || value[field] < 0 || value[field] > 16000) add(field, value[field] === undefined ? 'missing_required_field' : 'invalid_image_dimensions');
  }
  if (['Fresh', 'Moderate', 'Spoiled'].includes(value.classification)) {
    if (value.modelMappingVerified !== true) add('modelMappingVerified', value.modelMappingVerified === undefined ? 'missing_model_mapping_verification' : 'model_mapping_not_verified');
    if (value.inferenceStatus !== 'completed') add('inferenceStatus', 'unsupported_inference_status');
  } else if (value.modelMappingVerified !== undefined && typeof value.modelMappingVerified !== 'boolean') {
    add('modelMappingVerified', 'invalid_type_boolean');
  }
  if (value.inferenceStatus !== undefined && !['completed', 'qualityRejected', 'modelUnavailable', 'runtimeUnavailable', 'invalidOutput', 'failed', 'disposed', 'not_run'].includes(value.inferenceStatus)) add('inferenceStatus', 'unsupported_inference_status');
  for (const [field, [minimum, maximum]] of Object.entries({ ph: [0, 14], confidence: [0, 1], meanHue: [0, 360], meanSaturation: [0, 1], meanValue: [0, 1], redFraction: [0, 1], usableFraction: [0, 1] })) {
    if (field in value && (typeof value[field] !== 'number' || !Number.isFinite(value[field]) || value[field] < minimum || value[field] > maximum)) add(field, field === 'confidence' ? 'invalid_confidence' : 'invalid_numeric_value');
  }
  if (value.sessionId !== undefined && (typeof value.sessionId !== 'string' || value.sessionId.length > 100)) add('sessionId', 'invalid_optional_field');
  if (value.notes !== undefined && (typeof value.notes !== 'string' || value.notes.length > 1000)) add('notes', 'invalid_optional_field');
  if (value.measurementId !== undefined && (typeof value.measurementId !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(value.measurementId))) add('measurementId', 'invalid_optional_field');
  if (value.revision !== undefined && (!Number.isInteger(value.revision) || value.revision < 1)) add('revision', 'invalid_revision');
  const storage = value.imageStorage;
  if (storage !== undefined) {
    if (!storage || typeof storage !== 'object' || Array.isArray(storage)) add('imageStorage', 'invalid_image_storage_metadata');
    else {
      if (storage.provider !== 'supabase') add('imageStorage.provider', 'invalid_image_storage_metadata');
      if (storage.bucket !== 'fish-inspections') add('imageStorage.bucket', 'invalid_image_storage_metadata');
      if (storage.contentType !== 'image/jpeg') add('imageStorage.contentType', 'invalid_image_storage_metadata');
      const part = value.part === 'skinScales' ? 'scales' : value.part;
      if (storage.objectPath !== `${value.createdBy}/${part}/${id}.jpg`) add('imageStorage.objectPath', 'invalid_image_storage_metadata');
      if (!Number.isInteger(storage.sizeBytes) || storage.sizeBytes < 1 || storage.sizeBytes > 10485760) add('imageStorage.sizeBytes', 'invalid_image_storage_metadata');
      if (typeof storage.sha256 !== 'string' || !/^[a-f0-9]{64}$/.test(storage.sha256)) add('imageStorage.sha256', 'invalid_image_storage_metadata');
    }
  }
  if (value.imageStorage === undefined) warnings.push({ field: 'imageStorage', reason: 'missing_image_storage_metadata_legacy_reference_not_available' });
  return { issues, warnings };
}

