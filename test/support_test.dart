import 'dart:async';

import 'package:aqua_sense/models/support_ticket.dart';
import 'package:aqua_sense/screens/support_screen.dart';
import 'package:aqua_sense/services/role_admin_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime.utc(2026, 12, 3, 1);

SupportTicket ticket(
  String id,
  TicketStatus status, {
  int minutesAgo = 0,
  String? response,
}) => SupportTicket(
  id: id,
  createdBy: 'ana',
  createdByName: 'Ana',
  category: TicketCategory.account,
  subject: 'Subject $id',
  message: 'Message $id',
  status: status,
  createdAt: t0.subtract(Duration(minutes: minutesAgo)),
  updatedAt: t0,
  response: response,
  handledByName: response == null ? null : 'Prof',
);

void main() {
  test('validates new requests', () {
    expect(SupportTicket.validateNew(subject: 'Hi', message: 'Help'), isNull);
    expect(SupportTicket.validateNew(subject: ' ', message: 'Help'), isNotNull);
    expect(SupportTicket.validateNew(subject: 'Hi', message: ''), isNotNull);
    expect(
      SupportTicket.validateNew(
        subject: 'Hi',
        message: 'Help',
        relatedRecordId: 'bad id!',
      ),
      isNotNull,
    );
  });

  test('parses the database shape and rejects junk', () {
    final t = SupportTicket.fromFirebase('t1', {
      'createdBy': 'ana',
      'category': 'station',
      'subject': 'S',
      'message': 'M',
      'status': 'escalated',
      'createdAt': 1000,
      'updatedAt': 2000,
    });
    expect(t?.category, TicketCategory.station);
    expect(t?.status, TicketStatus.escalated);
    expect(SupportTicket.fromFirebase('t2', {'status': 'nope'}), isNull);
  });

  test('inbox order: faculty see open first, super admin sees escalated first', () {
    final rows = [
      ticket('closed', TicketStatus.resolved),
      ticket('esc', TicketStatus.escalated),
      ticket('old-open', TicketStatus.open, minutesAgo: 30),
      ticket('new-open', TicketStatus.open),
      ticket('acc', TicketStatus.accepted),
    ];
    expect(sortForInbox(rows, superAdmin: false).map((t) => t.id), [
      'new-open',
      'old-open',
      'acc',
      'esc',
      'closed',
    ]);
    expect(sortForInbox(rows, superAdmin: true).first.id, 'esc');
  });

  test('role labels', () {
    expect(roleLabel('super_admin'), 'Super admin');
    expect(roleLabel('none'), 'No role');
    expect(
      AppUser.fromJson({'uid': 'u', 'role': 'ph_device'})?.isDevice,
      isTrue,
    );
  });

  testWidgets('student files a request and sees the reply', (tester) async {
    final submitted = <String>[];
    final mine = StreamController<List<SupportTicket>>();
    await tester.pumpWidget(
      MaterialApp(
        home: SupportScreen(
          mine: mine.stream,
          onSubmit: (c, s, m, r) async => submitted.add('${c.name}|$s|$m'),
        ),
      ),
    );
    mine.add([ticket('t1', TicketStatus.resolved, response: 'Role fixed')]);
    await tester.pump();
    expect(find.text('Reply from Prof: Role fixed'), findsOneWidget);
    expect(find.text('Inbox'), findsNothing);

    await tester.tap(find.text('New request'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('ticket-subject')),
      'No role',
    );
    await tester.enterText(
      find.byKey(const ValueKey('ticket-message')),
      'I cannot save captures',
    );
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(submitted, ['account|No role|I cannot save captures']);
    await mine.close();
  });

  testWidgets('faculty accept a request with a reply from the inbox', (
    tester,
  ) async {
    final handled = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SupportScreen(
          mine: Stream.value(const []),
          onSubmit: (c, s, m, r) async {},
          inbox: Stream.value([ticket('t1', TicketStatus.open)]),
          onHandle: (t, status, response) async =>
              handled.add('${t.id}|${status.name}|$response'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Inbox'), findsOneWidget);
    await tester.tap(find.text('Subject t1'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('ticket-reply')),
      'On it',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(handled, ['t1|accepted|On it']);
  });
}
