import 'package:firebase_database/firebase_database.dart';

import '../models/support_ticket.dart';

/// Realtime Database access for help / complaint requests.
class SupportService {
  SupportService({FirebaseDatabase? database})
    : _db = database ?? FirebaseDatabase.instance;

  final FirebaseDatabase _db;
  DatabaseReference get _tickets => _db.ref('support_tickets');

  Future<String> submit({
    required String uid,
    required TicketCategory category,
    required String subject,
    required String message,
    String? email,
    String? name,
    String? relatedRecordId,
  }) async {
    final problem = SupportTicket.validateNew(
      subject: subject,
      message: message,
      relatedRecordId: relatedRecordId,
    );
    if (problem != null) throw ArgumentError(problem);
    final ref = _tickets.push();
    final id = ref.key;
    if (id == null) throw StateError('Could not create a request ID.');
    final related = relatedRecordId?.trim() ?? '';
    final n = name?.trim() ?? '';
    await ref.set({
      'createdBy': uid,
      if (email != null && email.isNotEmpty) 'createdByEmail': email,
      if (n.isNotEmpty)
        'createdByName': n.length > 100 ? n.substring(0, 100) : n,
      'category': category.name,
      'subject': subject.trim(),
      'message': message.trim(),
      if (related.isNotEmpty) 'relatedRecordId': related,
      'status': TicketStatus.open.name,
      'createdAt': ServerValue.timestamp,
      'updatedAt': ServerValue.timestamp,
    });
    return id;
  }

  /// The signed-in user's own requests (the rules only allow this query).
  Stream<List<SupportTicket>> watchMine(String uid) => _tickets
      .orderByChild('createdBy')
      .equalTo(uid)
      .onValue
      .map((e) => _parse(e.snapshot.value));

  /// Every request; faculty and super admin only.
  Stream<List<SupportTicket>> watchAll() =>
      _tickets.onValue.map((e) => _parse(e.snapshot.value));

  List<SupportTicket> _parse(Object? value) {
    final out = <SupportTicket>[];
    if (value is Map) {
      for (final e in value.entries) {
        final t = SupportTicket.fromFirebase(e.key.toString(), e.value);
        if (t != null) out.add(t);
      }
    }
    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  }

  /// Faculty / super admin decision on a request.
  Future<void> handle({
    required String ticketId,
    required String handlerUid,
    required String handlerName,
    required TicketStatus status,
    String? response,
  }) {
    if (status == TicketStatus.open) {
      throw ArgumentError('Choose accepted, escalated, resolved or rejected.');
    }
    final r = response?.trim() ?? '';
    if (r.length > 2000) throw ArgumentError('Reply is too long (2000 max).');
    final name = handlerName.trim();
    return _tickets.child(ticketId).update({
      'status': status.name,
      'handledBy': handlerUid,
      'handledByName': name.length > 100 ? name.substring(0, 100) : name,
      'response': r.isEmpty ? null : r,
      'updatedAt': ServerValue.timestamp,
    });
  }
}
