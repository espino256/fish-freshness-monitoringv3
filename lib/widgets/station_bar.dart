import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_palette.dart';
import '../models/station.dart';
import 'aqua_ui.dart';
import 'soft_ui.dart';

/// Compact "who holds the lab station" bar shown above the workspace.
///
/// Pure UI: the parent supplies the session stream and the actions, so this
/// widget can be tested without Firebase.
class StationBar extends StatefulWidget {
  const StationBar({
    super.key,
    required this.session,
    required this.uid,
    required this.accountName,
    required this.faculty,
    required this.onStartMine,
    required this.onStartWalkIn,
    required this.onEnd,
    required this.onHeartbeat,
    this.onOpenUnclaimed,
    this.clock = DateTime.now,
  });

  final Stream<StationSession?> session;
  final String uid;
  final String accountName;
  final bool faculty;
  final Future<void> Function(String? section) onStartMine;
  final Future<void> Function(String name, String section) onStartWalkIn;
  final Future<void> Function() onEnd;
  final Future<void> Function() onHeartbeat;
  final VoidCallback? onOpenUnclaimed;
  final DateTime Function() clock;

  @override
  State<StationBar> createState() => _StationBarState();
}

class _StationBarState extends State<StationBar> {
  StreamSubscription<StationSession?>? _sub;
  StationSession? _session;
  bool _loaded = false, _busy = false;
  String? _error;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _listen();
    // Re-render so "times out in" and expiry stay current without new data.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(StationBar old) {
    super.didUpdateWidget(old);
    if (old.session != widget.session) _listen();
  }

  void _listen() {
    _sub?.cancel();
    _sub = widget.session.listen(
      (s) => setState(() {
        _session = s;
        _loaded = true;
        _error = null;
      }),
      onError: (Object _) => setState(() {
        _loaded = true;
        _error =
            'Station status unavailable (check permissions or connection).';
      }),
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showNotice(context, done);
    } on Object catch (e) {
      if (mounted) showNotice(context, _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _message(Object e) {
    final text = e is ArgumentError
        ? '${e.message}'
        : e is StateError
        ? e.message
        : e.toString();
    if (text.toLowerCase().contains('permission')) {
      return 'The database refused this station change for your account.';
    }
    return text;
  }

  Future<void> _start({required bool walkIn}) async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) =>
          _StartDialog(walkIn: walkIn, accountName: widget.accountName),
    );
    if (result == null) return;
    final (name, section) = result;
    final takingOver =
        _session != null && !_session!.isExpired(widget.clock().toUtc());
    await _run(
      () => walkIn
          ? widget.onStartWalkIn(name, section)
          : widget.onStartMine(section.isEmpty ? null : section),
      takingOver ? 'You took over the station.' : 'Station session started.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final now = widget.clock().toUtc();
    final s = _session;
    final active = s != null && !s.isExpired(now);
    final mine = active && s.isOwnedBy(widget.uid);

    final String title;
    final String detail;
    final Color tone;
    if (!_loaded) {
      title = 'Lab station';
      detail = 'Checking who holds the station…';
      tone = p.inconclusive;
    } else if (_error != null) {
      title = 'Lab station';
      detail = _error!;
      tone = p.moderate;
    } else if (s == null) {
      title = 'Station free';
      detail =
          'Captures and pH saved now are unclaimed until someone starts a session.';
      tone = p.inconclusive;
    } else if (!active) {
      title = '${s.holder.label}: session timed out';
      detail =
          'No activity for ${stationIdleTimeout.inMinutes} min. Start a new session to be credited.';
      tone = p.moderate;
    } else {
      final left = stationIdleTimeout - now.difference(s.lastActiveAt);
      final kind = s.holder.kind == StationHolderKind.walkin
          ? ' (walk-in)'
          : '';
      title = mine
          ? 'You hold the station$kind'
          : 'Held by ${s.holder.label}$kind';
      detail = mine && s.holder.kind == StationHolderKind.walkin
          ? 'Credited to ${s.holder.label}. Times out after ${left.inMinutes + 1} min idle.'
          : 'Records are credited to ${mine ? 'you' : s.holder.name}. '
                'Times out after ${left.inMinutes + 1} min idle.';
      tone = p.fresh;
    }

    final actions = <Widget>[
      if (_loaded && _error == null) ...[
        if (mine) ...[
          AquaButton(
            dense: true,
            kind: AquaButtonKind.tonal,
            icon: Icons.touch_app_outlined,
            label: "I'm still here",
            onPressed: _busy
                ? null
                : () => _run(widget.onHeartbeat, 'Session kept active.'),
          ),
          AquaButton(
            dense: true,
            kind: AquaButtonKind.outlined,
            icon: Icons.logout_rounded,
            label: 'End session',
            onPressed: _busy
                ? null
                : () => _run(widget.onEnd, 'Station session ended.'),
          ),
        ] else ...[
          AquaButton(
            dense: true,
            icon: active ? Icons.swap_horiz_rounded : Icons.play_arrow_rounded,
            label: active ? 'Take over' : 'Start my session',
            busy: _busy,
            onPressed: _busy ? null : () => _start(walkIn: false),
          ),
          if (active && widget.faculty)
            AquaButton(
              dense: true,
              kind: AquaButtonKind.outlined,
              icon: Icons.stop_circle_outlined,
              label: 'End',
              onPressed: _busy
                  ? null
                  : () => _run(widget.onEnd, 'Station session ended.'),
            ),
        ],
        AquaButton(
          dense: true,
          kind: AquaButtonKind.outlined,
          icon: Icons.person_add_alt_outlined,
          label: 'Walk-in',
          onPressed: _busy ? null : () => _start(walkIn: true),
        ),
      ],
      if (widget.faculty && widget.onOpenUnclaimed != null)
        AquaButton(
          dense: true,
          kind: AquaButtonKind.tonal,
          icon: Icons.assignment_ind_outlined,
          label: 'Unclaimed captures',
          onPressed: widget.onOpenUnclaimed,
        ),
    ];

    return AquaCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 8,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.science_outlined, color: tone),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        key: const ValueKey('station-title'),
                        style: TextStyle(
                          color: p.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        detail,
                        style: TextStyle(color: p.muted, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

class _StartDialog extends StatefulWidget {
  const _StartDialog({required this.walkIn, required this.accountName});
  final bool walkIn;
  final String accountName;

  @override
  State<_StartDialog> createState() => _StartDialogState();
}

class _StartDialogState extends State<_StartDialog> {
  late final _name = TextEditingController(
    text: widget.walkIn ? '' : widget.accountName,
  );
  final _section = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _section.dispose();
    super.dispose();
  }

  void _submit() {
    final problem = StationHolder.validate(
      kind: widget.walkIn
          ? StationHolderKind.walkin
          : StationHolderKind.account,
      name: _name.text,
      uid: widget.walkIn ? null : 'signed-in',
      section: _section.text,
    );
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.of(context).pop((_name.text.trim(), _section.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.walkIn ? 'Start a walk-in session' : 'Start my session'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const ValueKey('station-name'),
          controller: _name,
          enabled: widget.walkIn,
          decoration: InputDecoration(
            labelText: widget.walkIn ? 'Student name' : 'Account name',
          ),
          textInputAction: TextInputAction.next,
        ),
        TextField(
          key: const ValueKey('station-section'),
          controller: _section,
          decoration: InputDecoration(
            labelText: widget.walkIn ? 'Section' : 'Section (optional)',
          ),
          onSubmitted: (_) => _submit(),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Start')),
    ],
  );
}
