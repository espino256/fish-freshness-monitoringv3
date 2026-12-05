import 'package:aqua_sense/core/ai_interpretation.dart';
import 'package:aqua_sense/models/inspection_ai_evidence.dart';
import 'package:aqua_sense/screens/guide_screen.dart';
import 'package:aqua_sense/models/inspection_entry.dart';
import 'package:aqua_sense/models/visual_inspection.dart';
import 'package:aqua_sense/widgets/aqua_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

InspectionEntry entry(String? prediction) => InspectionEntry(
  id: 'x',
  fishId: 'FISH001',
  part: FishPart.eyes,
  result: VisualFreshness.inconclusive,
  timestamp: DateTime(2026, 12, 3),
  notes: prediction == null
      ? null
      : InspectionAiEvidence({
          'experimentalPrediction': prediction,
          'officialClassificationEnabled': false,
          'independentValidationCompleted': false,
        }).encode(),
);

void main() {
  test('falls back to the saved top class when below the threshold', () {
    final e = InspectionEntry(
      id: 'y',
      fishId: 'FISH002',
      part: FishPart.gills,
      result: VisualFreshness.inconclusive,
      timestamp: DateTime(2026, 12, 3),
      notes: InspectionAiEvidence({
        'experimentalPrediction': null,
        'topClass': 'Moderate',
        'modelScore': 0.51,
        'officialClassificationEnabled': false,
        'independentValidationCompleted': false,
      }).encode(),
    );
    expect(e.aiPrediction, VisualFreshness.moderate);
    expect(InspectionAiEvidence.decode(e.notes)!.lowConfidence, isTrue);
  });

  test('reads the saved experimental prediction', () {
    expect(entry('Fresh').aiPrediction, VisualFreshness.fresh);
    expect(entry('Spoiled').aiPrediction, VisualFreshness.spoiled);
    expect(entry('Inconclusive').aiPrediction, isNull);
    expect(entry(null).aiPrediction, isNull);
  });

  testWidgets('chip shows the AI estimate instead of unable to classify', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              FreshnessChip(
                VisualFreshness.inconclusive,
                aiPrediction: VisualFreshness.fresh,
              ),
              FreshnessChip(VisualFreshness.inconclusive),
            ],
          ),
        ),
      ),
    );
    expect(find.text('AI: Fresh'), findsOneWidget);
    expect(find.text('Unable to classify'), findsOneWidget);
  });

  test('interpretation leads with the class and flags low scores', () {
    final sure = interpretAiResult(
      part: 'Eyes',
      prediction: VisualFreshness.fresh,
      score: 0.889,
    );
    expect(sure, startsWith('The AI thinks this fish looks fresh.'));
    expect(sure, contains('fairly sure (88.9%)'));
    expect(
      interpretAiResult(
        part: 'Gills',
        prediction: VisualFreshness.spoiled,
        score: 0.6,
      ),
      contains('not very sure'),
    );
    expect(
      interpretAiResult(part: 'Eyes', prediction: null),
      startsWith('The AI could not decide'),
    );
  });

  testWidgets('guide lists numbered steps, faculty extras only for faculty', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: GuideScreen()));
    expect(find.text('Start your session'), findsOneWidget);
    expect(find.text('For faculty'), findsNothing);
    await tester.pumpWidget(
      const MaterialApp(home: GuideScreen(faculty: true)),
    );
    await tester.scrollUntilVisible(find.text('For faculty'), 300);
    expect(find.text('For faculty'), findsOneWidget);
  });
}
