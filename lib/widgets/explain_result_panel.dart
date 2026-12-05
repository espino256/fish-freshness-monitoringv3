import 'package:flutter/material.dart';

import '../services/explain_service.dart';

/// "Explain this result" button plus the explanation once it arrives.
/// Resets when [request] changes (a new photo or a different part).
class ExplainResultPanel extends StatefulWidget {
  const ExplainResultPanel({
    super.key,
    required this.request,
    required this.explain,
  });

  final ExplainRequest request;
  final Future<String> Function(ExplainRequest request) explain;

  @override
  State<ExplainResultPanel> createState() => _ExplainResultPanelState();
}

class _ExplainResultPanelState extends State<ExplainResultPanel> {
  bool _loading = false;
  String? _text;
  String? _error;

  @override
  void didUpdateWidget(covariant ExplainResultPanel old) {
    super.didUpdateWidget(old);
    final a = old.request, b = widget.request;
    if (a.part != b.part ||
        a.prediction != b.prediction ||
        a.score != b.score ||
        a.ph != b.ph) {
      _text = null;
      _error = null;
    }
  }

  Future<void> _run() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final text = await widget.explain(widget.request);
      if (mounted) setState(() => _text = text);
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const Key('explain-result'),
            onPressed: _loading ? null : _run,
            icon: _loading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.lightbulb_outline),
            label: Text(
              _loading
                  ? 'Explaining…'
                  : _text == null
                  ? 'Explain this result'
                  : 'Explain again',
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            key: const Key('explain-error'),
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ],
        if (_text != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Explanation for students',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                SelectableText(_text!, key: const Key('explain-text')),
                const SizedBox(height: 8),
                Text(
                  'Written by DeepSeek AI from the result above. It can be '
                  'wrong and does not certify food safety.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
