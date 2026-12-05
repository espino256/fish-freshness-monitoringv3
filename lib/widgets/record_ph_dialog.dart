import 'package:flutter/material.dart';

import '../core/app_palette.dart';
import '../models/visual_inspection.dart';
import '../services/workspace_data.dart';
import 'aqua_ui.dart';
import 'soft_ui.dart';

/// Dialog for recording a confirmed pH measurement against a fish/session ID.
Future<void> showRecordPhDialog(BuildContext context, WorkspaceData data) =>
    showDialog<void>(
      context: context,
      builder: (_) => _RecordPhDialog(data: data, hostContext: context),
    );

class _RecordPhDialog extends StatefulWidget {
  const _RecordPhDialog({required this.data, required this.hostContext});
  final WorkspaceData data;
  final BuildContext hostContext;

  @override
  State<_RecordPhDialog> createState() => _RecordPhDialogState();
}

class _RecordPhDialogState extends State<_RecordPhDialog> {
  final _session = TextEditingController();
  final _manual = TextEditingController();
  bool _useLive = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _session.dispose();
    _manual.dispose();
    super.dispose();
  }

  double? get _livePh => widget.data.currentFish?.ph;

  double? get _value {
    if (_useLive) return _livePh;
    final v = double.tryParse(_manual.text.trim());
    return v != null && v.isFinite && v >= 0 && v <= 14 ? v : null;
  }

  Future<void> _save() async {
    if (_saving) return;
    final id = _session.text.trim();
    final ph = _value;
    if (id.isEmpty) {
      setState(() => _error = 'Enter the fish / session ID.');
      return;
    }
    if (id.length > 100) {
      setState(
        () => _error = 'Fish / session ID is too long (100 characters max).',
      );
      return;
    }
    if (ph == null) {
      setState(
        () => _error = _useLive
            ? 'Live ESP32 requires current, stable fish telemetry with mode FISH. Diagnostics, stale data and unknown stability cannot be recorded.'
            : 'Enter a pH between 0 and 14.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final outcome = await widget.data.savePh(
        ph: ph,
        status: phBand(ph).label,
        fishId: id,
        source: _useLive ? 'ESP32 DevKit V1' : 'Manual Entry',
        liveReading: _useLive ? widget.data.currentFish : null,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      if (widget.hostContext.mounted) {
        showNotice(widget.hostContext, outcome.message);
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e is ArgumentError
              ? e.message.toString()
              : e is StateError
              ? e.message
              : 'Could not save the measurement. Check storage and retry.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.data,
      builder: (context, _) => _dialog(context),
    );
  }

  Widget _dialog(BuildContext context) {
    final p = context.pal;
    final live = _livePh;
    final value = _value;
    return AlertDialog(
      title: const Text('Record pH measurement'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _session,
                enabled: !_saving,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Fish / Session ID',
                  hintText: 'e.g. FISH001',
                  prefixIcon: Icon(Icons.sell_outlined),
                ),
              ),
              const SizedBox(height: 14),
              SegmentedPills<bool>(
                items: const [(true, 'Live ESP32'), (false, 'Manual entry')],
                value: _useLive,
                onChanged: (v) {
                  if (_saving) return;
                  setState(() {
                    _useLive = v;
                    _error = null;
                  });
                },
              ),
              const SizedBox(height: 14),
              if (_useLive)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.cardAlt,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.sensors_rounded, color: p.accent),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          live == null
                              ? 'No eligible stable fish reading available'
                              : 'Live pH ${live.toStringAsFixed(2)}',
                          style: TextStyle(
                            color: p.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                TextField(
                  controller: _manual,
                  enabled: !_saving,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'pH value (0 – 14)',
                    prefixIcon: Icon(Icons.science_outlined),
                  ),
                ),
              if (value != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text('Band: ', style: TextStyle(color: p.muted)),
                    FreshnessChip(phBand(value), dense: true),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(
                    color: p.spoiled,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        AquaButton(
          label: 'Save measurement',
          icon: Icons.save_outlined,
          busy: _saving,
          dense: true,
          onPressed: _save,
        ),
      ],
    );
  }
}
