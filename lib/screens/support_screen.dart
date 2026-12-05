import 'package:flutter/material.dart';

import '../core/app_palette.dart';
import '../core/formatting.dart';
import '../models/support_ticket.dart';
import '../widgets/aqua_ui.dart';
import '../widgets/soft_ui.dart';

typedef SubmitTicket =
    Future<void> Function(
      TicketCategory category,
      String subject,
      String message,
      String? relatedRecordId,
    );
typedef HandleTicket =
    Future<void> Function(
      SupportTicket ticket,
      TicketStatus status,
      String? response,
    );

/// Help & complaints. Everyone sees their own requests; faculty and the
/// super admin also get the inbox.
class SupportScreen extends StatelessWidget {
  const SupportScreen({
    super.key,
    required this.mine,
    required this.onSubmit,
    this.inbox,
    this.onHandle,
    this.superAdmin = false,
  });

  final Stream<List<SupportTicket>> mine;
  final SubmitTicket onSubmit;
  final Stream<List<SupportTicket>>? inbox;
  final HandleTicket? onHandle;
  final bool superAdmin;

  bool get _staff => inbox != null && onHandle != null;

  Future<void> _new(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _NewTicketDialog(onSubmit: onSubmit),
    );
    if (ok == true && context.mounted) {
      showNotice(context, 'Request sent. Faculty will reply here.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final myList = _TicketList(
      tickets: mine,
      empty: 'No requests yet. Use "New request" if something is wrong.',
    );
    final fab = FloatingActionButton.extended(
      onPressed: () => _new(context),
      icon: const Icon(Icons.add),
      label: const Text('New request'),
    );
    if (!_staff) {
      return Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        appBar: AppBar(title: const Text('Help & complaints')),
        floatingActionButton: fab,
        body: myList,
      );
    }
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        appBar: AppBar(
          title: const Text('Help & complaints'),
          bottom: TabBar(
            tabs: [
              Tab(text: superAdmin ? 'Inbox (super admin)' : 'Inbox'),
              const Tab(text: 'My requests'),
            ],
          ),
        ),
        floatingActionButton: fab,
        body: TabBarView(
          children: [
            _TicketList(
              tickets: inbox!,
              empty: 'No requests from users.',
              inbox: true,
              superAdmin: superAdmin,
              onTap: (t) => showDialog<void>(
                context: context,
                builder: (_) => _HandleDialog(ticket: t, onHandle: onHandle!),
              ),
            ),
            myList,
          ],
        ),
      ),
    );
  }
}

Color statusColor(AppPalette p, TicketStatus s) => switch (s) {
  TicketStatus.open => p.accent,
  TicketStatus.accepted => p.moderate,
  TicketStatus.escalated => p.spoiled,
  TicketStatus.resolved => p.fresh,
  TicketStatus.rejected => p.inconclusive,
};

class _TicketList extends StatelessWidget {
  const _TicketList({
    required this.tickets,
    required this.empty,
    this.inbox = false,
    this.superAdmin = false,
    this.onTap,
  });

  final Stream<List<SupportTicket>> tickets;
  final String empty;
  final bool inbox, superAdmin;
  final void Function(SupportTicket)? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return StreamBuilder<List<SupportTicket>>(
      stream: tickets,
      builder: (context, snap) {
        if (snap.hasError) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Could not load requests. Check your connection, or ask '
                'faculty to confirm the support rules are deployed.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final rows = inbox
            ? sortForInbox(snap.data!, superAdmin: superAdmin)
            : snap.data!;
        if (rows.isEmpty) {
          return Center(
            child: EmptyHint(icon: Icons.inbox_outlined, text: empty),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          itemCount: rows.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final t = rows[i];
            return AquaCard(
              padding: const EdgeInsets.all(14),
              onTap: onTap == null ? null : () => onTap!(t),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          t.subject,
                          style: TextStyle(
                            color: p.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      StatusChip(
                        label: t.status.label,
                        color: statusColor(p, t.status),
                        dense: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${t.category.label} · ${formatAge(t.createdAt)}'
                    '${inbox ? ' · ${t.reporterLabel}' : ''}'
                    '${t.relatedRecordId == null ? '' : ' · record ${t.relatedRecordId}'}',
                    style: TextStyle(color: p.muted, fontSize: 12.5),
                  ),
                  const SizedBox(height: 6),
                  Text(t.message, style: TextStyle(color: p.ink)),
                  if (t.response != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.cardAlt,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(
                        'Reply from ${t.handledByName ?? 'faculty'}: ${t.response}',
                        style: TextStyle(color: p.ink, fontSize: 13),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _NewTicketDialog extends StatefulWidget {
  const _NewTicketDialog({required this.onSubmit});
  final SubmitTicket onSubmit;

  @override
  State<_NewTicketDialog> createState() => _NewTicketDialogState();
}

class _NewTicketDialogState extends State<_NewTicketDialog> {
  TicketCategory _category = TicketCategory.account;
  final _subject = TextEditingController();
  final _message = TextEditingController();
  final _record = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _subject.dispose();
    _message.dispose();
    _record.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final problem = SupportTicket.validateNew(
      subject: _subject.text,
      message: _message.text,
      relatedRecordId: _record.text,
    );
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSubmit(
        _category,
        _subject.text,
        _message.text,
        _record.text.trim().isEmpty ? null : _record.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString().toLowerCase().contains('permission')
              ? 'The request was refused. Sign in again and retry.'
              : 'Could not send: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New request'),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<TicketCategory>(
              key: const ValueKey('ticket-category'),
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'About'),
              items: [
                for (final c in TicketCategory.values)
                  DropdownMenuItem(value: c, child: Text(c.label)),
              ],
              onChanged: (c) => setState(() => _category = c ?? _category),
            ),
            TextField(
              key: const ValueKey('ticket-subject'),
              controller: _subject,
              maxLength: 120,
              decoration: const InputDecoration(labelText: 'Subject'),
            ),
            TextField(
              key: const ValueKey('ticket-message'),
              controller: _message,
              maxLength: 2000,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'What happened?',
                alignLabelWithHint: true,
              ),
            ),
            TextField(
              controller: _record,
              decoration: const InputDecoration(
                labelText: 'Related capture / record ID (optional)',
              ),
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
        onPressed: _busy ? null : () => Navigator.of(context).pop(false),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _busy ? null : _send, child: const Text('Send')),
    ],
  );
}

class _HandleDialog extends StatefulWidget {
  const _HandleDialog({required this.ticket, required this.onHandle});
  final SupportTicket ticket;
  final HandleTicket onHandle;

  @override
  State<_HandleDialog> createState() => _HandleDialogState();
}

class _HandleDialogState extends State<_HandleDialog> {
  late TicketStatus _status = widget.ticket.status == TicketStatus.open
      ? TicketStatus.accepted
      : widget.ticket.status;
  late final _reply = TextEditingController(text: widget.ticket.response);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onHandle(widget.ticket, _status, _reply.text);
      if (mounted) {
        Navigator.of(context).pop();
        showNotice(context, 'Request marked ${_status.label.toLowerCase()}.');
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString().toLowerCase().contains('permission')
              ? 'Only faculty or the super admin can handle requests.'
              : 'Could not save: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.ticket;
    return AlertDialog(
      title: Text(t.subject),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${t.reporterLabel} · ${t.category.label}'),
              const SizedBox(height: 8),
              Text(t.message),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final s in TicketStatus.values)
                    if (s != TicketStatus.open)
                      ChoiceChip(
                        label: Text(s.label),
                        selected: _status == s,
                        onSelected: _busy
                            ? null
                            : (_) => setState(() => _status = s),
                      ),
                ],
              ),
              TextField(
                key: const ValueKey('ticket-reply'),
                controller: _reply,
                maxLength: 2000,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: 'Reply to the student (shown to them)',
                ),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
