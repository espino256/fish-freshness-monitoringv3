import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';

import '../core/formatting.dart';
import '../screens/login_screen.dart';
import '../screens/role_admin_screen.dart';
import '../screens/support_screen.dart';
import '../services/role_admin_service.dart';
import '../services/support_service.dart';
import '../widgets/soft_ui.dart';

/// Whether these ID-token claims belong to a super admin (faculty role plus
/// the super_admin flag, as set by supabase/functions/admin-roles).
bool isSuperAdminClaims(Map<String, dynamic>? claims) {
  final c = claims ?? const {};
  final role = c['app_role'] ?? c['role'];
  return c['email_verified'] == true &&
      role == 'admin' &&
      c['super_admin'] == true;
}

/// Separate super admin console (web: isufstcici.app/aquasense-admin).
/// Students and faculty never see these screens in the lab app.
class AdminConsoleApp extends StatelessWidget {
  const AdminConsoleApp({super.key, required this.theme});
  final ThemeData theme;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'AquaSense Admin Console',
    debugShowCheckedModeBanner: false,
    theme: theme,
    builder: (context, child) =>
        OceanBackdrop(child: child ?? const SizedBox()),
    home: StreamBuilder<User?>(
      stream: FirebaseAuth.instance.idTokenChanges(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const _Centered(child: CircularProgressIndicator());
        }
        final user = snap.data;
        if (user == null) return const LoginScreen();
        return _Gate(key: ValueKey(user.uid), user: user);
      },
    ),
  );
}

class _Gate extends StatefulWidget {
  const _Gate({super.key, required this.user});
  final User user;
  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> {
  late final Future<bool> _allowed = widget.user
      .getIdTokenResult(true)
      .then((t) => isSuperAdminClaims(t.claims));

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _allowed,
    builder: (context, snap) {
      if (!snap.hasData && !snap.hasError) {
        return const _Centered(child: CircularProgressIndicator());
      }
      if (snap.data == true) return AdminConsole(user: widget.user);
      return _Centered(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_outline, size: 48),
            const SizedBox(height: 12),
            Text(
              'Super admins only',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              '${widget.user.email ?? 'This account'} is not a super admin. '
              'Students and faculty use the AquaSense app instead.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => FirebaseAuth.instance.signOut(),
              child: const Text('Sign out'),
            ),
          ],
        ),
      );
    },
  );
}

class AdminConsole extends StatefulWidget {
  const AdminConsole({super.key, required this.user});
  final User user;
  @override
  State<AdminConsole> createState() => _AdminConsoleState();
}

class _AdminConsoleState extends State<AdminConsole> {
  int _tab = 0;
  final _roles = RoleAdminService();
  final _support = SupportService();

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final name = (user.displayName?.trim().isNotEmpty ?? false)
        ? user.displayName!.trim()
        : (user.email ?? '').split('@').first;
    final pages = [
      RoleAdminScreen(
        selfUid: user.uid,
        loadUsers: _roles.listUsers,
        setRole: _roles.setRole,
        markVerified: _roles.markEmailVerified,
      ),
      SupportScreen(
        mine: _support.watchMine(user.uid),
        onSubmit: (category, subject, message, related) => _support.submit(
          uid: user.uid,
          email: user.email,
          name: name,
          category: category,
          subject: subject,
          message: message,
          relatedRecordId: related,
        ),
        inbox: _support.watchAll(),
        superAdmin: true,
        onHandle: (ticket, status, response) => _support.handle(
          ticketId: ticket.id,
          handlerUid: user.uid,
          handlerName: name,
          status: status,
          response: response,
        ),
      ),
      const AuditLogScreen(),
    ];
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: Row(
          children: [
            NavigationRail(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              labelType: NavigationRailLabelType.all,
              leading: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  children: [
                    Icon(Icons.admin_panel_settings_outlined, size: 32),
                    SizedBox(height: 4),
                    Text('Admin'),
                  ],
                ),
              ),
              trailing: Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Column(
                  children: [
                    Tooltip(
                      message: user.email ?? '',
                      child: const Icon(Icons.account_circle_outlined),
                    ),
                    TextButton(
                      key: const Key('admin-signout'),
                      onPressed: () => FirebaseAuth.instance.signOut(),
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              ),
              destinations: const [
                NavigationRailDestination(
                  icon: Icon(Icons.manage_accounts_outlined),
                  label: Text('Roles'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.inbox_outlined),
                  label: Text('Complaints'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.history),
                  label: Text('Audit log'),
                ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: pages[_tab]),
          ],
        ),
      ),
    );
  }
}

class AuditEntry {
  const AuditEntry({
    required this.action,
    required this.at,
    this.by,
    this.target,
    this.targetEmail,
    this.from,
    this.to,
  });
  final String action;
  final DateTime at;
  final String? by, target, targetEmail, from, to;

  static AuditEntry? fromJson(Object? v) {
    if (v is! Map || v['action'] is! String || v['at'] is! num) return null;
    String? s(String k) => v[k] is String ? v[k] as String : null;
    return AuditEntry(
      action: v['action'] as String,
      at: DateTime.fromMillisecondsSinceEpoch((v['at'] as num).toInt()),
      by: s('by'),
      target: s('target'),
      targetEmail: s('targetEmail'),
      from: s('from'),
      to: s('to'),
    );
  }

  String get summary {
    final who = targetEmail ?? target ?? 'an account';
    return switch (action) {
      'set_role' =>
        '$who: ${roleLabel(from ?? 'none')} → ${roleLabel(to ?? 'none')}',
      'verify_email' => '$who: email marked verified',
      _ => '$who: $action',
    };
  }

  static List<AuditEntry> parse(Object? value) {
    final out = <AuditEntry>[
      if (value is Map)
        for (final v in value.values) ?AuditEntry.fromJson(v),
    ];
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }
}

/// Newest 200 role changes and verifications made through admin-roles.
class AuditLogScreen extends StatelessWidget {
  const AuditLogScreen({super.key, this.entries});
  final Stream<List<AuditEntry>>? entries;

  @override
  Widget build(BuildContext context) {
    final stream =
        entries ??
        FirebaseDatabase.instance
            .ref('admin_audit')
            .orderByChild('at')
            .limitToLast(200)
            .onValue
            .map((e) => AuditEntry.parse(e.snapshot.value));
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(title: const Text('Audit log')),
      body: StreamBuilder<List<AuditEntry>>(
        stream: stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('Could not load: ${snap.error}'));
          }
          final list = snap.data;
          if (list == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (list.isEmpty) {
            return const Center(child: Text('No admin actions yet.'));
          }
          return ListView.separated(
            itemCount: list.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) => ListTile(
              leading: Icon(
                list[i].action == 'set_role'
                    ? Icons.manage_accounts_outlined
                    : Icons.verified_outlined,
              ),
              title: Text(list[i].summary),
              subtitle: Text(
                formatDateTime(list[i].at, DateFormatStyle.usLong),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Centered extends StatelessWidget {
  const _Centered({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).colorScheme.surface,
    body: Center(
      child: Padding(padding: const EdgeInsets.all(24), child: child),
    ),
  );
}
