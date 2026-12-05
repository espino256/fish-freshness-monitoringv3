import 'package:aqua_sense/admin/admin_console.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only verified admins with the super_admin flag get in', () {
    expect(
      isSuperAdminClaims({
        'email_verified': true,
        'app_role': 'admin',
        'super_admin': true,
      }),
      isTrue,
    );
    expect(
      isSuperAdminClaims({'email_verified': true, 'app_role': 'admin'}),
      isFalse,
    );
    expect(
      isSuperAdminClaims({
        'email_verified': false,
        'app_role': 'admin',
        'super_admin': true,
      }),
      isFalse,
    );
    expect(
      isSuperAdminClaims({
        'email_verified': true,
        'app_role': 'inspector',
        'super_admin': true,
      }),
      isFalse,
    );
    expect(isSuperAdminClaims(null), isFalse);
  });

  test('audit entries parse newest first and skip junk', () {
    final list = AuditEntry.parse({
      'a': {
        'action': 'set_role',
        'at': 1000,
        'targetEmail': 'x@isufst.edu.ph',
        'from': 'none',
        'to': 'inspector',
      },
      'b': {'action': 'verify_email', 'at': 2000, 'target': 'uid1'},
      'c': {'nope': true},
    });
    expect(list.map((e) => e.action), ['verify_email', 'set_role']);
    expect(list.last.summary, 'x@isufst.edu.ph: No role → Student (inspector)');
    expect(list.first.summary, 'uid1: email marked verified');
  });

  testWidgets('audit log lists entries', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AuditLogScreen(
          entries: Stream.value(
            AuditEntry.parse({
              'a': {'action': 'verify_email', 'at': 1, 'targetEmail': 'y@z'},
            }),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('y@z: email marked verified'), findsOneWidget);
  });
}
