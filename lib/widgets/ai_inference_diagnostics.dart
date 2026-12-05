import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/experimental_ai.dart';

/// Optional troubleshooting detail. Contains model/image evidence, no account,
/// camera password, auth token, signed URL, or invented sensor measurement.
class AiInferenceDiagnostics extends StatelessWidget {
  const AiInferenceDiagnostics({
    super.key,
    required this.result,
    required this.imageSource,
  });
  final ExperimentalAiResult result;
  final String imageSource;

  @override
  Widget build(BuildContext context) {
    final report = result.diagnosticReport(imageSource);
    final json = const JsonEncoder.withIndent('  ').convert(report);
    return ExpansionTile(
      key: ValueKey(
        'inference-diagnostics-${report['imageSha256']}-${result.model.name}',
      ),
      tilePadding: EdgeInsets.zero,
      title: const Text('Inference diagnostics'),
      subtitle: Text(
        result.diagnostics['inferenceExecuted'] == true
            ? 'Actual TensorFlow Lite invocation completed'
            : 'Status: ${result.status.label}',
      ),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: SelectableText(
            json,
            key: const Key('ai-diagnostics-json'),
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
          ),
        ),
        TextButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: json));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Inference diagnostics copied.')),
              );
            }
          },
          icon: const Icon(Icons.copy_outlined),
          label: const Text('Copy inference diagnostics'),
        ),
      ],
    );
  }
}
