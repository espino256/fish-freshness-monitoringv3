function toFirestoreTombstone(id, row, Timestamp) {
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(id) || !row || typeof row !== 'object' || row.isDeleted !== true ||
      typeof row.createdBy !== 'string' || !Number.isInteger(row.revision) || row.revision < 2 ||
      typeof row.updatedBy !== 'string' || row.updatedBy !== row.deletedBy ||
      typeof row.updatedAt !== 'number' || !Number.isFinite(row.updatedAt) ||
      typeof row.deletedAt !== 'number' || !Number.isFinite(row.deletedAt) ||
      typeof row.deletedBy !== 'string' || row.deletedAt <= 0 || row.updatedAt <= 0 ||
      typeof row.timestamp !== 'number' || !Number.isFinite(row.timestamp) || typeof row.part !== 'string' ||
      !['gills', 'eyes', 'skinScales'].includes(row.part) ||
      typeof row.classification !== 'string' || typeof row.inferenceStatus !== 'string' ||
      typeof row.experimentalModel !== 'string' || typeof row.imageSource !== 'string' ||
      typeof row.imageUsable !== 'boolean' || !Number.isInteger(row.width) ||
      !Number.isInteger(row.height) || row.width < 0 || row.height < 0 ||
      row.width > 16000 || row.height > 16000 || row.timestamp <= 0 ||
      !['camera', 'gallery', 'esp32cam'].includes(row.imageSource)) {
    return null;
  }
  if (row.deletionReason !== undefined &&
      (typeof row.deletionReason !== 'string' || row.deletionReason.length > 300)) {
    return null;
  }
  const numericRanges = {
    ph: [0, 14], confidence: [0, 1], meanHue: [0, 360],
    meanSaturation: [0, 1], meanValue: [0, 1], redFraction: [0, 1], usableFraction: [0, 1],
  };
  for (const [field, [minimum, maximum]] of Object.entries(numericRanges)) {
    if (field in row && (typeof row[field] !== 'number' || !Number.isFinite(row[field]) ||
        row[field] < minimum || row[field] > maximum)) return null;
  }
  if (!['completed', 'qualityRejected', 'modelUnavailable', 'runtimeUnavailable', 'invalidOutput', 'failed', 'disposed', 'not_run'].includes(row.inferenceStatus)) return null;
  if ((typeof row.sessionId === 'string' && row.sessionId.length > 100) ||
      (typeof row.notes === 'string' && row.notes.length > 1000) ||
      (typeof row.measurementId === 'string' && !/^[A-Za-z0-9_-]{1,128}$/.test(row.measurementId))) return null;
  const official = ['Fresh', 'Moderate', 'Spoiled'].includes(row.classification);
  if (official && (row.modelMappingVerified !== true || row.inferenceStatus !== 'completed')) {
    return null;
  }
  if (!official && !['Unable to classify', 'Unclassified', 'Inconclusive'].includes(row.classification)) {
    return null;
  }
  const part = row.part === 'skinScales' ? 'scales' : row.part;
  const imageStorage = row.imageStorage;
  if (imageStorage !== undefined && (!imageStorage || typeof imageStorage !== 'object' || Array.isArray(imageStorage) || imageStorage.provider !== 'supabase' ||
      imageStorage.bucket !== 'fish-inspections' || imageStorage.contentType !== 'image/jpeg' ||
      imageStorage.objectPath !== `${row.createdBy}/${part}/${id}.jpg` ||
      !Number.isInteger(imageStorage.sizeBytes) || imageStorage.sizeBytes < 1 ||
      imageStorage.sizeBytes > 10485760 || typeof imageStorage.sha256 !== 'string' ||
      !/^[a-f0-9]{64}$/.test(imageStorage.sha256))) {
    return null;
  }
  return {
    inspectionId: id,
    inspectorUid: row.createdBy,
    part: row.part,
    classification: row.classification,
    classificationStatus: official ? 'classified' : 'unclassified',
    imageUsable: row.imageUsable,
    width: row.width,
    height: row.height,
    modelIdentity: row.experimentalModel,
    ...(typeof row.modelMappingVerified === 'boolean' ? { modelMappingVerified: row.modelMappingVerified } : {}),
    inferenceStatus: row.inferenceStatus,
    imageSource: row.imageSource,
    ...(typeof row.ph === 'number' ? { ph: row.ph } : {}),
    ...(typeof row.confidence === 'number' ? { confidence: row.confidence } : {}),
    ...(typeof row.sessionId === 'string' ? { sessionId: row.sessionId } : {}),
    ...(typeof row.notes === 'string' ? { notes: row.notes } : {}),
    ...(typeof row.measurementId === 'string' ? { measurementId: row.measurementId } : {}),
    ...(imageStorage ? { imageStorage: {
      provider: imageStorage.provider,
      bucket: imageStorage.bucket,
      objectPath: imageStorage.objectPath,
      contentType: imageStorage.contentType,
      sizeBytes: imageStorage.sizeBytes,
      sha256: imageStorage.sha256,
    } } : {}),
    inspectedAt: Timestamp.fromMillis(row.timestamp),
    recordSchemaVersion: 1,
    revision: row.revision,
    updatedAt: Timestamp.fromMillis(row.updatedAt),
    updatedBy: row.updatedBy,
    isDeleted: true,
    deletedAt: Timestamp.fromMillis(row.deletedAt),
    deletedBy: row.deletedBy,
    ...(typeof row.deletionReason === 'string' ? { deletionReason: row.deletionReason } : {}),
  };
}

module.exports = { toFirestoreTombstone };
