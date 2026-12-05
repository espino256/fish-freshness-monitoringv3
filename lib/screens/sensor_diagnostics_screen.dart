import 'package:flutter/material.dart';
import '../core/app_palette.dart';
import '../models/sensor_diagnostic.dart';
import '../services/sensor_diagnostics_controller.dart';
import '../services/sensor_diagnostics_repository.dart';
import '../widgets/aqua_ui.dart';

/// A dedicated, independently authorized route. No save or remote commands.
class SensorDiagnosticsScreen extends StatefulWidget {
  const SensorDiagnosticsScreen({super.key, this.controller});
  final SensorDiagnosticsController? controller;

  @override
  State<SensorDiagnosticsScreen> createState() =>
      _SensorDiagnosticsScreenState();
}

class _SensorDiagnosticsScreenState extends State<SensorDiagnosticsScreen> {
  late final SensorDiagnosticsController _controller;
  @override
  void initState() {
    super.initState();
    _controller =
        widget.controller ??
        SensorDiagnosticsController(FirebaseSensorDiagnosticsSource());
  }

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.pal.page,
    appBar: AppBar(title: const Text('Sensor Diagnostics')),
    body: AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final c = _controller, p = context.pal;
        if (!c.authorized) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Sensor diagnostics requires a verified inspector or administrator account.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final reading = c.current;
        final last = c.latest;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AquaCard(
                  color: p.accentSoft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SENSOR TEST — NOT FISH MEASUREMENT',
                        style: TextStyle(
                          color: p.ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Water and buffer diagnostics only. These readings are never saved to fish history or classified for freshness.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                AquaCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropdownButtonFormField<String>(
                        key: ValueKey(
                          'device-${c.selectedDevice}-${c.devices.join(',')}',
                        ),
                        initialValue: c.selectedDevice,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Selected device',
                        ),
                        items: [
                          for (final uid in c.devices)
                            DropdownMenuItem(
                              value: uid,
                              child: Text(uid, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: c.selectDevice,
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        initialValue: c.selectedMedium,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Test medium (display filter)',
                        ),
                        items: [
                          for (final medium in SensorDiagnostic.media)
                            DropdownMenuItem(
                              value: medium,
                              child: Text(medium),
                            ),
                        ],
                        onChanged: (medium) {
                          if (medium != null) c.selectMedium(medium);
                        },
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Select the matching TESTWATER, TESTBUFFER4 or TESTBUFFER7 command on the ESP32. This filter sends no commands.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                AquaCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _status(c.state),
                        key: const ValueKey('diagnostic-status'),
                        style: TextStyle(
                          color: p.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Center(
                        child: SizedBox(
                          width: 164,
                          height: 164,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              SizedBox.expand(
                                child: CircularProgressIndicator(
                                  value: (reading?.ph ?? 0) / 14,
                                  strokeWidth: 12,
                                  color: p.accent,
                                  backgroundColor: p.border,
                                ),
                              ),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    reading?.ph.toStringAsFixed(3) ?? '—',
                                    key: const ValueKey('diagnostic-ph'),
                                    style: TextStyle(
                                      color: p.ink,
                                      fontSize: 32,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const Text('pH · 0–14'),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Wrap(
                        spacing: 24,
                        runSpacing: 14,
                        children: [
                          _Metric(
                            'Sensor voltage',
                            reading == null
                                ? '—'
                                : '${reading.millivolts.toStringAsFixed(2)} mV',
                          ),
                          _Metric(
                            'Actual ADC',
                            reading?.adcRaw.toStringAsFixed(2) ?? '—',
                          ),
                          _Metric(
                            'Sensor stability',
                            reading?.stable == true
                                ? 'Stable at capture'
                                : 'Unavailable',
                          ),
                          _Metric(
                            'Last measurement',
                            last?.timestamp.toLocal().toString() ?? '—',
                          ),
                        ],
                      ),
                      if (last != null && reading == null) ...[
                        const SizedBox(height: 12),
                        Text(
                          'Previous snapshot: pH ${last.ph.toStringAsFixed(3)}. It is not current live data.',
                        ),
                      ],
                      if (reading?.extrapolated == true) ...[
                        const SizedBox(height: 12),
                        const Text(
                          'EXTRAPOLATED: outside the pH 4–7 calibration interval. Accuracy is unvalidated.',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                AquaCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionHeader(
                        title: 'Diagnostic pH curve',
                        subtitle:
                            'Up to 120 unique live snapshots · memory only',
                      ),
                      const SizedBox(height: 12),
                      if (c.chart.isEmpty)
                        const SizedBox(
                          height: 180,
                          child: Center(
                            child: Text(
                              'Waiting for eligible sensor snapshots.',
                            ),
                          ),
                        )
                      else
                        Semantics(
                          label:
                              '${c.chart.length} diagnostic snapshots; pH scale zero to fourteen; time increases left to right',
                          child: SizedBox(
                            height: 180,
                            child: CustomPaint(
                              painter: _DiagnosticCurve(
                                c.chart,
                                p.accent,
                                p.muted,
                                p.border,
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(height: 8),
                      if (c.chart.isNotEmpty)
                        Text(
                          '${c.chart.first.timestamp.toLocal()} → ${c.chart.last.timestamp.toLocal()}',
                          style: TextStyle(color: p.muted, fontSize: 11),
                        ),
                      const SizedBox(height: 12),
                      const Text(
                        'The curve shows earlier diagnostic captures. Only a current, valid snapshot appears in the live gauge. Physical LED illumination must be checked on the device.',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

String _status(DiagnosticState state) => switch (state) {
  DiagnosticState.denied => 'Access restricted',
  DiagnosticState.connecting => 'Connecting to diagnostics…',
  DiagnosticState.offline => 'Firebase disconnected — no live reading',
  DiagnosticState.empty => 'No diagnostic snapshots available',
  DiagnosticState.waiting => 'Waiting for selected device and medium',
  DiagnosticState.invalid => 'Malformed or future snapshot — no live reading',
  DiagnosticState.stale => 'Stale — no eligible update for 30 seconds',
  DiagnosticState.live => 'Live diagnostic snapshot',
  DiagnosticState.permissionDenied =>
    'Permission denied — refresh your account permissions and reopen diagnostics',
  DiagnosticState.error => 'Diagnostics feed unavailable — reopen to retry',
};

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 220,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: context.pal.muted)),
        Text(
          value,
          style: TextStyle(color: context.pal.ink, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

class _DiagnosticCurve extends CustomPainter {
  _DiagnosticCurve(this.rows, this.color, this.textColor, this.gridColor);
  final List<SensorDiagnostic> rows;
  final Color color, textColor, gridColor;
  @override
  void paint(Canvas canvas, Size size) {
    const left = 28.0;
    final plotWidth = size.width - left - 6;
    final height = size.height - 12;
    for (final ph in [0, 7, 14]) {
      final y = 6 + (14 - ph) / 14 * height;
      canvas.drawLine(
        Offset(left, y),
        Offset(size.width, y),
        Paint()..color = gridColor,
      );
      final label = TextPainter(
        text: TextSpan(
          text: '$ph',
          style: TextStyle(color: textColor, fontSize: 11),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, Offset(0, (y - 6).clamp(0, size.height - 12)));
    }
    final first = rows.first.timestamp.millisecondsSinceEpoch;
    final span = rows.last.timestamp.millisecondsSinceEpoch - first;
    final points = [
      for (final row in rows)
        Offset(
          left +
              (span == 0
                  ? 0
                  : (row.timestamp.millisecondsSinceEpoch - first) /
                        span *
                        plotWidth),
          6 + (14 - row.ph) / 14 * height,
        ),
    ];
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      line.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    for (final point in points) {
      canvas.drawCircle(point, 2, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _DiagnosticCurve oldDelegate) => true;
}
