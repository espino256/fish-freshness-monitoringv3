import 'package:aqua_sense/models/inspection_entry.dart';
import 'package:aqua_sense/models/visual_inspection.dart';
import 'package:aqua_sense/models/visual_inspection_history.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'history projection retains audited metadata without changing evidence',
    () {
      final record = VisualInspectionHistoryRecord.fromFirebase(
        'inspection-1',
        {
          'part': 'gills',
          'timestamp': DateTime.utc(2026).millisecondsSinceEpoch,
          'classification': 'Moderate',
          'createdBy': 'owner',
          'imageUsable': true,
          'width': 640,
          'height': 480,
          'experimentalModel': 'aquasense_gills_model.tflite',
          'inferenceStatus': 'completed',
          'confidence': 0.72,
          'ph': 6.8,
          'sessionId': 'fish-02',
          'notes': 'Human observation',
          'measurementId': 'measurement-1',
          'revision': 4,
          'imageSource': 'esp32cam',
          'firestoreSyncStatus': 'pending',
          'imageStorage': {
            'provider': 'supabase',
            'bucket': 'fish-inspections',
            'objectPath': 'owner/gills/inspection-1.jpg',
          },
        },
      );

      final entry = InspectionEntry.fromVisual(record);
      expect(entry.id, 'inspection-1');
      expect(entry.ownerUid, 'owner');
      expect(entry.fishId, 'fish-02');
      expect(entry.notes, 'Human observation');
      expect(entry.measurementId, 'measurement-1');
      expect(entry.revision, 4);
      expect(entry.imageSource, 'esp32cam');
      expect(entry.syncStatus, 'pending');
      expect(entry.imageStoragePath, 'owner/gills/inspection-1.jpg');
      expect(entry.part, FishPart.gills);
      expect(entry.result.label, 'Moderate');
      expect(entry.confidence, 0.72);
      expect(entry.ph, 6.8);
      expect(entry.timestamp, DateTime.utc(2026));
    },
  );
}
