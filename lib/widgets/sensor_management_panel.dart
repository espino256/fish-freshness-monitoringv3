import 'package:flutter/material.dart';

import '../core/app_info.dart';
import '../core/app_palette.dart';
import '../core/app_preferences.dart';
import '../core/formatting.dart';
import '../services/sensor_monitor.dart';
import '../services/workspace_data.dart';
import '../screens/sensor_diagnostics_screen.dart';
import 'aqua_ui.dart';

class SensorManagementPanel extends StatelessWidget {
  const SensorManagementPanel({
    super.key,
    required this.data,
    required this.preferences,
  });
  final WorkspaceData data;
  final AppPreferences preferences;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) {
      final p = context.pal, monitor = data.sensorMonitor;
      final fish = monitor?.fish ?? data.latest;
      final diagnostic = monitor?.diagnostic;
      final state = monitor?.state ?? SensorState.unknown;
      String time(DateTime? value) => value == null
          ? 'Unavailable'
          : formatDateTime(value, preferences.dateFormat);
      final color =
          state == SensorState.online || state == SensorState.diagnostic
          ? p.fresh
          : state == SensorState.error
          ? p.spoiled
          : p.moderate;
      final diagnosticNewer =
          diagnostic != null &&
          (fish == null || !fish.timestamp.isAfter(diagnostic.timestamp));
      final voltage = diagnosticNewer
          ? diagnostic.voltage
          : fish?.measuredVoltage;
      final adc = diagnosticNewer ? diagnostic.adcRaw : fish?.adcRaw;
      final stable = diagnosticNewer ? diagnostic.stable : fish?.stable;
      Widget detail(String label, String value) => SizedBox(
        width: 245,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: p.muted, fontSize: 12)),
              SelectableText(
                value,
                style: TextStyle(color: p.ink, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'ESP32 pH sensor',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              StatusChip(
                label: data.monitoringEnabled
                    ? state.label
                    : 'MONITORING PAUSED',
                color: color,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            monitor?.explanation ??
                'Live device status is unavailable in this session.',
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Application sensor monitoring'),
            subtitle: const Text(
              'Controls application subscriptions. It does not power off the ESP32 or send firmware commands.',
            ),
            value: preferences.liveSensor,
            onChanged: (value) {
              data.setMonitoringEnabled(value);
              preferences.update(() => preferences.liveSensor = value);
            },
          ),
          if (monitor != null && monitor.devices.isNotEmpty) ...[
            DropdownButtonFormField<String>(
              key: ValueKey(
                'sensor-selection-${monitor.selectedDevice}-${monitor.devices.join(',')}',
              ),
              initialValue: monitor.devices.contains(monitor.selectedDevice)
                  ? monitor.selectedDevice
                  : null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Authorized sensor device',
              ),
              items: [
                for (final id in monitor.devices)
                  DropdownMenuItem(
                    value: id,
                    child: Text(id, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (id) {
                if (id != null) monitor.selectDevice(id);
              },
            ),
            const SizedBox(height: 12),
          ],
          Wrap(
            spacing: 16,
            runSpacing: 8,
            children: [
              detail(
                'Latest fish pH',
                fish == null
                    ? 'Unavailable'
                    : '${fish.ph.toStringAsFixed(3)}${fish.isStale(data.sensorNow) ? ' (stale)' : ''}',
              ),
              detail(
                'Separate diagnostic pH',
                diagnostic == null
                    ? 'Unavailable'
                    : '${diagnostic.ph.toStringAsFixed(3)} ? ${diagnostic.medium}${diagnostic.isStale(data.sensorNow) ? ' (stale)' : ''}',
              ),
            ],
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Device details & diagnostics'),
            children: [
              LayoutBuilder(
                builder: (context, constraints) => Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children:
                      [
                            detail('Device name', AppInfo.sensorDeviceLabel),
                            detail(
                              'Authorized device identification',
                              monitor?.selectedDevice ??
                                  'Unavailable — no device selected',
                            ),
                            detail(
                              'GPIO / ADC specification (project wiring)',
                              'GPIO34 · ADC1 · 12 bit · 0–4095',
                            ),
                            detail(
                              'Firmware version',
                              'Unknown — not reported',
                            ),
                            detail(
                              'Application authentication',
                              monitor == null
                                  ? 'Unavailable'
                                  : monitor.access.fish
                                  ? 'Verified authorized account'
                                  : 'Not authorized',
                            ),
                            detail(
                              'Application Firebase connection',
                              monitor?.databaseConnected == true
                                  ? 'Connected'
                                  : monitor?.databaseConnected == false
                                  ? 'Disconnected'
                                  : 'Unknown',
                            ),
                            detail(
                              'Device Wi-Fi / Firebase authentication',
                              'Unknown — not reported',
                            ),
                            detail(
                              'Current device mode / cloud publishing',
                              'Unknown — no device status channel',
                            ),
                            detail(
                              'Latest fish pH',
                              fish == null
                                  ? 'Unavailable'
                                  : '${fish.ph.toStringAsFixed(3)}${fish.isStale(data.sensorNow) ? ' (stale)' : ''}',
                            ),
                            detail(
                              'Separate diagnostic pH',
                              diagnostic == null
                                  ? 'Unavailable'
                                  : '${diagnostic.ph.toStringAsFixed(3)} · ${diagnostic.medium}${diagnostic.isStale(data.sensorNow) ? ' (stale)' : ''}',
                            ),
                            detail(
                              'Sensor voltage at capture',
                              voltage == null
                                  ? 'Unavailable'
                                  : '${voltage.toStringAsFixed(3)} V · ${(voltage * 1000).toStringAsFixed(1)} mV',
                            ),
                            detail(
                              'ADC at capture',
                              adc == null
                                  ? 'Unavailable'
                                  : adc.toStringAsFixed(1),
                            ),
                            detail(
                              'Stability at capture',
                              stable == null
                                  ? 'Unknown — legacy snapshot has no stability evidence'
                                  : stable
                                  ? 'Stable'
                                  : 'Unstable',
                            ),
                            detail(
                              'Last fish measurement',
                              time(fish?.timestamp),
                            ),
                            detail(
                              'Last diagnostic measurement',
                              time(diagnostic?.timestamp),
                            ),
                            detail(
                              'Calibration / VERIFY7 / VERIFY4',
                              'Unknown — inspect Serial STATUS',
                            ),
                            detail(
                              'Physical device connectivity',
                              'Unknown — no heartbeat; stale data does not prove power loss',
                            ),
                          ]
                          .map(
                            (widget) => ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: constraints.maxWidth,
                              ),
                              child: widget,
                            ),
                          )
                          .toList(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AquaButton(
                label: 'Test sensor connection',
                icon: Icons.network_check,
                busy: monitor?.testing ?? false,
                onPressed: monitor?.testConnection,
              ),
              AquaButton(
                label: 'Refresh pH feed',
                icon: Icons.refresh,
                kind: AquaButtonKind.outlined,
                onPressed: data.refreshSensorFeed,
              ),
              AquaButton(
                label: 'Sensor Diagnostics',
                icon: Icons.monitor_heart_outlined,
                kind: AquaButtonKind.outlined,
                onPressed:
                    monitor?.access.diagnostics == true &&
                        data.monitoringEnabled
                    ? () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => Theme(
                            data: Theme.of(context),
                            child: const SensorDiagnosticsScreen(),
                          ),
                        ),
                      )
                    : null,
              ),
              AquaButton(
                label: 'Measurement instructions',
                icon: Icons.help_outline,
                kind: AquaButtonKind.outlined,
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('pH measurement instructions'),
                    content: const SingleChildScrollView(
                      child: Text(
                        'Use the configured GPIO34 probe wiring and inspect Serial STATUS at 115200 baud. '
                        'Preserve saved calibration. Rinse between liquids and complete VERIFY7 and VERIFY4 with stable buffer readings. '
                        'Water and buffer commands publish only diagnostics; STOP ends publishing and leaves the last snapshot in Firebase. '
                        'The app clears diagnostic freshness after 30 seconds.\n\n'
                        'Actual fish measurements require a real Fish / Session ID. Only after separate authorization for an actual fish experiment, '
                        'use START on updated firmware for automatic cloud publishing. FISH stays local-only; FISH then LIVE remains supported. '
                        'Publishing resumes after network recovery only while armed. STOP keeps it off until explicitly started again. Never use these commands with water or buffers. '
                        'Live recording requires a current fish snapshot with explicit stable=true and mode=FISH; older firmware snapshots show stability Unknown. '
                        'Manual entry is for actual independently measured pH. Use the same Fish / Session ID in visual inspections to associate records. '
                        'The monitoring toggle sends no device commands and cannot stop the hardware.',
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (monitor?.testResult != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SelectableText(monitor!.testResult!),
            ),
        ],
      );
    },
  );
}
