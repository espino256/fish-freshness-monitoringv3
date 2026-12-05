import 'package:flutter/material.dart';

import '../core/app_palette.dart';
import '../core/formatting.dart';
import '../services/role_admin_service.dart';
import '../widgets/aqua_ui.dart';
import '../widgets/soft_ui.dart';

/// Super admin: see every account, change roles, mark emails verified.
class RoleAdminScreen extends StatefulWidget {
  const RoleAdminScreen({
    super.key,
    required this.selfUid,
    required this.loadUsers,
    required this.setRole,
    required this.markVerified,
  });

  final String selfUid;
  final Future<List<AppUser>> Function() loadUsers;
  final Future<void> Function(String uid, String role) setRole;
  final Future<void> Function(String uid) markVerified;

  @override
  State<RoleAdminScreen> createState() => _RoleAdminScreenState();
}

class _RoleAdminScreenState extends State<RoleAdminScreen> {
  List<AppUser>? _users;
  String? _error, _busyUid;
  String _filter = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final users = await widget.loadUsers();
      if (mounted) setState(() => _users = users);
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _act(
    String uid,
    Future<void> Function() action,
    String done,
  ) async {
    setState(() => _busyUid = uid);
    try {
      await action();
      if (mounted) showNotice(context, done);
      await _load();
    } on Object catch (e) {
      if (mounted) showNotice(context, '$e');
    } finally {
      if (mounted) setState(() => _busyUid = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final users = _users;
    final q = _filter.trim().toLowerCase();
    final shown = users
        ?.where(
          (u) =>
              q.isEmpty ||
              (u.email ?? '').toLowerCase().contains(q) ||
              (u.displayName ?? '').toLowerCase().contains(q) ||
              roleLabel(u.role).toLowerCase().contains(q),
        )
        .toList();
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(
        title: const Text('Manage roles'),
        actions: [
          IconButton(
            tooltip: 'Reload',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
            )
          : shown == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      labelText: 'Search email, name or role',
                    ),
                    onChanged: (v) => setState(() => _filter = v),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    '${users!.length} accounts · '
                    '${users.where((u) => u.role == 'none').length} without a role · '
                    '${users.where((u) => !u.emailVerified && !u.isDevice).length} unverified',
                    style: TextStyle(color: p.muted, fontSize: 12.5),
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, i) => _row(context, shown[i]),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _row(BuildContext context, AppUser u) {
    final p = context.pal;
    final self = u.uid == widget.selfUid;
    final busy = _busyUid == u.uid;
    return AquaCard(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 220, maxWidth: 380),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  u.email ?? u.uid,
                  style: TextStyle(color: p.ink, fontWeight: FontWeight.w700),
                ),
                Text(
                  [
                    ?u.displayName,
                    u.emailVerified ? 'verified' : 'email not verified',
                    if (u.lastSignInAt != null)
                      'last sign-in ${formatAge(u.lastSignInAt!)}',
                    if (self) 'you',
                  ].join(' · '),
                  style: TextStyle(color: p.muted, fontSize: 12.5),
                ),
              ],
            ),
          ),
          if (u.isDevice || self)
            StatusChip(label: roleLabel(u.role), color: p.inconclusive)
          else
            DropdownButton<String>(
              value: assignableRoles.containsKey(u.role) ? u.role : null,
              hint: Text(roleLabel(u.role)),
              onChanged: busy
                  ? null
                  : (role) {
                      if (role == null || role == u.role) return;
                      _act(
                        u.uid,
                        () => widget.setRole(u.uid, role),
                        '${u.email ?? 'User'} is now ${roleLabel(role)}. '
                        'They must sign out and back in.',
                      );
                    },
              items: [
                for (final e in assignableRoles.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
            ),
          if (!u.emailVerified && !u.isDevice)
            AquaButton(
              dense: true,
              kind: AquaButtonKind.outlined,
              icon: Icons.mark_email_read_outlined,
              label: 'Mark verified',
              busy: busy,
              onPressed: busy
                  ? null
                  : () => _act(
                      u.uid,
                      () => widget.markVerified(u.uid),
                      'Email marked verified.',
                    ),
            ),
        ],
      ),
    );
  }
}
