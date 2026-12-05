/// Help / complaint requests (`/support_tickets/{id}` in Realtime Database).
///
/// Anyone signed in may file one (even without a role or a verified email,
/// since those are common reasons to ask for help). Faculty (admin) and the
/// super admin review them: accept, reply, resolve, reject or escalate.
library;

enum TicketCategory {
  account('Account / access'),
  station('Lab station'),
  capture('Photo / AI result'),
  ph('pH reading'),
  other('Other');

  const TicketCategory(this.label);
  final String label;

  static TicketCategory? parse(Object? v) {
    for (final c in values) {
      if (c.name == v) return c;
    }
    return null;
  }
}

enum TicketStatus {
  open('Open'),
  accepted('Accepted'),
  escalated('Escalated to super admin'),
  resolved('Resolved'),
  rejected('Rejected');

  const TicketStatus(this.label);
  final String label;

  bool get closed => this == resolved || this == rejected;

  static TicketStatus? parse(Object? v) {
    for (final s in values) {
      if (s.name == v) return s;
    }
    return null;
  }
}

final _recordIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

class SupportTicket {
  const SupportTicket({
    required this.id,
    required this.createdBy,
    required this.category,
    required this.subject,
    required this.message,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.createdByEmail,
    this.createdByName,
    this.relatedRecordId,
    this.handledBy,
    this.handledByName,
    this.response,
  });

  final String id;
  final String createdBy;
  final String? createdByEmail;
  final String? createdByName;
  final TicketCategory category;
  final String subject;
  final String message;
  final String? relatedRecordId;
  final TicketStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? handledBy;
  final String? handledByName;
  final String? response;

  String get reporterLabel =>
      createdByName ??
      createdByEmail ??
      'Account ${createdBy.substring(0, createdBy.length.clamp(0, 6))}';

  /// Returns a user-facing problem with a new request, or null.
  static String? validateNew({
    required String subject,
    required String message,
    String? relatedRecordId,
  }) {
    final s = subject.trim();
    final m = message.trim();
    if (s.isEmpty || s.length > 120) {
      return 'Enter a short subject (120 characters max).';
    }
    if (m.isEmpty || m.length > 2000) {
      return 'Describe the problem (2000 characters max).';
    }
    final r = relatedRecordId?.trim() ?? '';
    if (r.isNotEmpty && !_recordIdPattern.hasMatch(r)) {
      return 'Record ID may use letters, numbers, _ and - only.';
    }
    return null;
  }

  static SupportTicket? fromFirebase(String id, Object? value) {
    if (value is! Map) return null;
    final category = TicketCategory.parse(value['category']);
    final status = TicketStatus.parse(value['status']);
    final createdBy = value['createdBy'];
    final subject = value['subject'];
    final message = value['message'];
    final createdAt = value['createdAt'];
    final updatedAt = value['updatedAt'];
    if (category == null ||
        status == null ||
        createdBy is! String ||
        subject is! String ||
        message is! String ||
        createdAt is! num ||
        updatedAt is! num) {
      return null;
    }
    String? str(String k) => value[k] is String ? value[k] as String : null;
    return SupportTicket(
      id: id,
      createdBy: createdBy,
      createdByEmail: str('createdByEmail'),
      createdByName: str('createdByName'),
      category: category,
      subject: subject,
      message: message,
      relatedRecordId: str('relatedRecordId'),
      status: status,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        createdAt.toInt(),
        isUtc: true,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        updatedAt.toInt(),
        isUtc: true,
      ),
      handledBy: str('handledBy'),
      handledByName: str('handledByName'),
      response: str('response'),
    );
  }
}

/// Inbox ordering: escalated first (for the super admin) or open first (for
/// faculty), then other active ones, closed last; newest first within each.
List<SupportTicket> sortForInbox(
  Iterable<SupportTicket> tickets, {
  required bool superAdmin,
}) {
  int rank(TicketStatus s) => switch (s) {
    TicketStatus.escalated => superAdmin ? 0 : 2,
    TicketStatus.open => superAdmin ? 1 : 0,
    TicketStatus.accepted => superAdmin ? 2 : 1,
    TicketStatus.resolved || TicketStatus.rejected => 3,
  };
  return [...tickets]..sort((a, b) {
    final r = rank(a.status).compareTo(rank(b.status));
    return r != 0 ? r : b.createdAt.compareTo(a.createdAt);
  });
}
