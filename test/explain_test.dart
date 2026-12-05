import 'dart:async';

import 'package:aqua_sense/services/explain_service.dart';
import 'package:aqua_sense/widgets/explain_result_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const req = ExplainRequest(
  part: 'Eyes',
  prediction: 'Fresh',
  score: 0.889,
  modelVersion: '8.0.0-experimental',
);

Future<void> pump(
  WidgetTester tester,
  Future<String> Function(ExplainRequest) explain, {
  ExplainRequest request = req,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: ExplainResultPanel(request: request, explain: explain),
    ),
  ),
);

void main() {
  test('request carries only given fields', () {
    expect(req.toJson(), {
      'part': 'Eyes',
      'prediction': 'Fresh',
      'score': 0.889,
      'threshold': 0.85,
      'modelVersion': '8.0.0-experimental',
    });
  });

  test('parses server answers and errors', () {
    expect(
      ExplainService.parseResponse(200, '{"result":{"text":" Hi "}}'),
      'Hi',
    );
    expect(
      () => ExplainService.parseResponse(
        403,
        '{"error":{"message":"Only verified students"}}',
      ),
      throwsA(
        isA<ExplainException>().having(
          (e) => e.message,
          'message',
          'Only verified students',
        ),
      ),
    );
    expect(
      () => ExplainService.parseResponse(502, '<html>'),
      throwsA(isA<ExplainException>()),
    );
  });

  testWidgets('shows the explanation after tapping', (tester) async {
    final calls = <ExplainRequest>[];
    final done = Completer<String>();
    await pump(tester, (r) {
      calls.add(r);
      return done.future;
    });
    await tester.tap(find.byKey(const Key('explain-result')));
    await tester.pump();
    expect(find.text('Explaining…'), findsOneWidget);
    done.complete('Clear, bulging eyes usually mean fresh fish.');
    await tester.pumpAndSettle();
    expect(calls.single.part, 'Eyes');
    expect(
      find.text('Clear, bulging eyes usually mean fresh fish.'),
      findsOneWidget,
    );
    expect(find.text('Explain again'), findsOneWidget);
  });

  testWidgets('shows server errors and resets on a new result', (
    tester,
  ) async {
    await pump(tester, (_) async => throw ExplainException('Out of credit.'));
    await tester.tap(find.byKey(const Key('explain-result')));
    await tester.pumpAndSettle();
    expect(find.text('Out of credit.'), findsOneWidget);
    await pump(
      tester,
      (_) async => 'x',
      request: const ExplainRequest(
        part: 'Gills',
        prediction: 'Spoiled',
        modelVersion: 'v3',
      ),
    );
    await tester.pump();
    expect(find.text('Out of credit.'), findsNothing);
  });
}
