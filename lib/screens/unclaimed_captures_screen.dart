import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_palette.dart';
import '../core/formatting.dart';
import '../models/inspection_entry.dart';
import '../models/station.dart';
import '../services/workspace_data.dart';
import '../widgets/aqua_ui.dart';
import '../widgets/soft_ui.dart';

/// Captures that never got a stamp are listed only if they are this recent,
/// so cloud history from before station sessions existed does not flood the
/// faculty list. Older ones can still be credited from History later.
const unstampedCaptureWindow = Duration(days: 14);

/// Cloud captures that need faculty: stamped `unclaimed`, or recent and
/// never stamped (attribution is best-effort at save time).
List<InspectionEntry> capturesNeedingFaculty(
  Iterable<InspectionEntry> inspections,
  Map<String, RecordAttribution> attributions,
  DateTime now,
) => [
  for (final e in inspections)
    if (!e.local &&
        e.origin == InspectionOrigin.ai &&
        (attributions[e.id]?.needsFaculty ??
            now.difference(e.timestamp) <= unstampedCaptureWindow))
      e,
];

/// Distinct people from recent sessions, newest first, for the assign picker.
List<StationSessionLogEntry> distinctHolders(
  List<StationSessionLogEntry> sessions,
) {
  final seen = <String>{};
  return [
    for (final s in sessions)
      if (seen.add(
        '${s.holder.kind.name}|${s.holder.uid ?? ''}|${s.holder.name.toLowerCase()}|${(s.holder.section ?? '').toLowerCase()}',
      ))
        s,
  ];
}

class UnclaimedCapturesScreen extends StatefulWidget {
  const UnclaimedCapturesScreen({
    super.key,
    required this.data,
    required this.attributions,
    required this.sessions,
    required this.onAssign,
  });

  final WorkspaceData data;
  final Stream<Map<String, RecordAttribution>> attributions;
  final Stream<List<StationSessionLogEntry>> sessions;
  final Future<void> Function(
    InspectionEntry capture,
    RecordAttribution? existing,
    StationHolder holder,
    String? sessionId,
  )
  onAssign;

  @override
  State<UnclaimedCapturesScreen> createState() =>
      _UnclaimedCapturesScreenState();
}

class _UnclaimedCapturesScreenState extends State<UnclaimedCapturesScreen> {
  Map<String, RecordAttribution> _attr = const {};
  List<StationSessionLogEntry> _sessions = const [];
  bool _attrLoaded = false;
  String? _error;
  final _subs = <StreamSubscription<Object?>>[];

  @override
  void initState() {
    super.initState();
    _subs
      ..add(
        widget.attributions.listen(
          (a) => setState(() {
            _attr = a;
            _attrLoaded = true;
          }),
          onError: (Object _) => setState(
            () => _error =
                'Could not read attributions. Faculty (admin) '
                'access and the station rules are required.',
          ),
        ),
      )
      ..add(
        widget.sessions.listen(
          (s) => setState(() => _sessions = distinctHolders(s)),
          onError: (Object _) {},
        ),
      );
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _assign(InspectionEntry capture) async {
    final choice = await showDialog<(StationHolder, String?)>(
      context: context,
      builder: (_) => _AssignDialog(sessions: _sessions),
    );
    if (choice == null || !mounted) return;
    try {
      await widget.onAssign(capture, _attr[capture.id], choice.$1, choice.$2);
      if (mounted) showNotice(context, 'Credited to ${choice.$1.label}.');
    } on Object catch (e) {
      if (mounted) {
        showNotice(
          context,
          e.toString().toLowerCase().contains('permission')
              ? 'The database refused this assignment for your account.'
              : 'Assignment failed: $e',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(title: const Text('Unclaimed captures')),
      body: ListenableBuilder(
        listenable: widget.data,
        builder: (context, _) {
          if (_error != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
            );
          }
          if (!_attrLoaded) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = capturesNeedingFaculty(
            widget.data.inspections,
            _attr,
            DateTime.now().toUtc(),
          );
          if (rows.isEmpty) {
            return const Center(
              child: EmptyHint(
                icon: Icons.task_alt_rounded,
                text: 'Every capture is credited to someone.',
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, i) {
              final e = rows[i];
              final stamped = _attr[e.id] != null;
              return AquaCard(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    ImageThumb(
                      bytes: e.thumb,
                      storagePath: e.imageStoragePath,
                      firebaseStoragePath: e.firebaseStoragePath,
                      size: 56,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${e.part?.label ?? 'Capture'} · ${e.fishId.isEmpty ? 'no fish ID' : e.fishId}',
                            style: TextStyle(
                              color: p.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${formatAge(e.timestamp)} · '
                            '${stamped ? 'saved while the station was free' : 'not stamped at save time'}',
                            style: TextStyle(color: p.muted, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    AquaButton(
                      dense: true,
                      icon: Icons.person_pin_outlined,
                      label: 'Assign',
                      onPressed: () => _assign(e),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _AssignDialog extends StatefulWidget {
  const _AssignDialog({required this.sessions});
  final List<StationSessionLogEntry> sessions;

  @override
  State<_AssignDialog> createState() => _AssignDialogState();
}

class _AssignDialogState extends State<_AssignDialog> {
  final _name = TextEditingController();
  final _section = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _section.dispose();
    super.dispose();
  }

  void _manual() {
    final problem = StationHolder.validate(
      kind: StationHolderKind.walkin,
      name: _name.text,
      section: _section.text,
    );
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.of(context).pop((
      StationHolder(
        kind: StationHolderKind.walkin,
        name: _name.text.trim(),
        section: _section.text.trim(),
      ),
      null,
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Credit this capture to'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.sessions.isNotEmpty) ...[
              const Text('Recent station users'),
              for (final s in widget.sessions.take(25))
                ListTile(
                  dense: true,
                  leading: Icon(
                    s.holder.kind == StationHolderKind.walkin
                        ? Icons.person_outline
                        : Icons.verified_user_outlined,
                  ),
                  title: Text(s.holder.label),
                  subtitle: Text(
                    '${s.holder.kind == StationHolderKind.walkin ? 'Walk-in' : 'Account'} · ${formatAge(s.startedAt)}',
                  ),
                  onTap: () =>
                      Navigator.of(context).pop((s.holder, s.sessionId)),
                ),
              const Divider(),
            ],
            const Text('Someone else (name and section)'),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            TextField(
              controller: _section,
              decoration: const InputDecoration(labelText: 'Section'),
              onSubmitted: (_) => _manual(),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _manual, child: const Text('Assign by name')),
    ],
  );
}
