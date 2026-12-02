
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/tickets/model/ticket_model.dart';
import 'package:attendance/features/tickets/service/tickets_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Realistic IT-support scenarios, run against a real in-memory Firestore
// (fake_cloud_firestore) so write paths, counters, transactions and streams
// behave like production instead of being hand-stubbed away.
// ─────────────────────────────────────────────────────────────────────────────

UserModel _user({
  required String uid,
  String name = '',
  String department = 'Accounting',
  String role = 'employee',
}) {
  return UserModel(
    uid: uid,
    name: name.isEmpty ? uid : name,
    email: '$uid@company.test',
    phoneNumber: '0100000000',
    title: 'Staff',
    department: department,
    role: role,
    createdAt: Timestamp.now(),
  );
}

Future<void> _seedUsers(FakeFirebaseFirestore fs, List<UserModel> users) async {
  for (final user in users) {
    await fs.collection(AppConstants.usersCollection).doc(user.uid).set(
          user.toFirestore(),
        );
  }
}

void main() {
  late FakeFirebaseFirestore fs;
  late TicketsService service;

  setUp(() {
    fs = FakeFirebaseFirestore();
    service = TicketsService(firestore: fs);
  });

  group('scenario: Sara from Accounting reports a broken printer', () {
    test('employee creates a ticket and gets the next sequential number', () async {
      final sara = _user(uid: 'sara');
      final ticket = await service.createTicket(
        user: sara,
        title: 'Accounting printer not printing',
        description: 'The HP printer near the accounting office is stuck.',
        category: 'Hardware',
        priority: 'Medium',
      );

      expect(ticket.ticketNumber, 'TK-00001');
      expect(ticket.status, 'Pending');
      expect(ticket.isPending, isTrue);
      expect(ticket.reporterId, 'sara');
      expect(ticket.itNotes, '');

      // The document really landed in Firestore with a Pending status.
      final doc = await fs
          .collection(AppConstants.ticketsCollection)
          .doc(ticket.id)
          .get();
      expect(doc.exists, isTrue);
      expect(doc.data()!['status'], 'Pending');
    });

    test('ticket numbers continue incrementing across the day', () async {
      final ahmed = _user(uid: 'ahmed', name: 'Ahmed');
      final mona = _user(uid: 'mona', name: 'Mona');

      final first = await service.createTicket(
        user: ahmed,
        title: 'VPN will not connect',
        description: 'Cannot reach the company VPN from home.',
        category: 'Network',
        priority: 'High',
      );
      final second = await service.createTicket(
        user: mona,
        title: 'Outlook signature reset daily',
        description: 'The email signature disappears after every restart.',
        category: 'Software',
        priority: 'Low',
      );

      expect(first.ticketNumber, 'TK-00001');
      expect(second.ticketNumber, 'TK-00002');
    });

    test('rejected inputs never reach Firestore', () async {
      final sara = _user(uid: 'sara');

      // Title too short.
      await expectLater(
        service.createTicket(
          user: sara,
          title: 'Bug',
          description: 'Description is long enough here.',
          category: 'Software',
          priority: 'Low',
        ),
        throwsA(isA<AppException>()),
      );
      // Description too short.
      await expectLater(
        service.createTicket(
          user: sara,
          title: 'Left mouse click broken',
          description: 'broken',
          category: 'Hardware',
          priority: 'Low',
        ),
        throwsA(isA<AppException>()),
      );
      // Unknown category.
      await expectLater(
        service.createTicket(
          user: sara,
          title: 'Left mouse click broken',
          description: 'The left click stopped clicking yesterday.',
          category: 'Robotics',
          priority: 'Low',
        ),
        throwsA(isA<AppException>()),
      );
      // Unknown priority.
      await expectLater(
        service.createTicket(
          user: sara,
          title: 'Left mouse click broken',
          description: 'The left click stopped clicking yesterday.',
          category: 'Hardware',
          priority: 'Apocalyptic',
        ),
        throwsA(isA<AppException>()),
      );

      final all = await fs.collection(AppConstants.ticketsCollection).get();
      expect(all.docs, isEmpty);
      // The counter must NOT advance on rejected creates.
      final counterDoc = await fs.collection('system').doc('ticketCounter').get();
      expect(counterDoc.exists, isFalse);
    });
  });

  group('scenario: IT team triages the queue', () {
    test('IT team member cannot create tickets', () async {
      final itStaff = _user(
        uid: 'mahmoud',
        name: 'Mahmoud',
        department: 'IT',
        role: 'employee',
      );

      await expectLater(
        service.createTicket(
          user: itStaff,
          title: 'Testing from IT directly',
          description: 'I want to log my own ticket like everyone else.',
          category: 'Software',
          priority: 'Low',
        ),
        throwsA(isA<AppException>()),
      );
    });

    test('IT assigns the ticket to himself and status moves to In Progress',
        () async {
      final sara = _user(uid: 'sara');
      final ticket = await service.createTicket(
        user: sara,
        title: 'Left mouse click broken',
        description: 'The left click stopped clicking yesterday.',
        category: 'Hardware',
        priority: 'High',
      );

      await service.assignTicketToMe(
        ticketId: ticket.id,
        itMemberId: 'mahmoud',
        itMemberName: 'Mahmoud IT',
      );

      final doc = await fs
          .collection(AppConstants.ticketsCollection)
          .doc(ticket.id)
          .get();
      final updated = TicketModel.fromFirestore(doc);
      expect(updated.isInProgress, isTrue);
      expect(updated.isAssigned, isTrue);
      expect(updated.isAssignedTo('mahmoud'), isTrue);
      expect(updated.assignedToItMemberName, 'Mahmoud IT');
    });

    test('workflow advances Pending → In Progress → Resolved → Closed and the chain ends',
        () {
      expect(TicketConstants.getNextStatus('Pending'), 'In Progress');
      expect(TicketConstants.getNextStatus('In Progress'), 'Resolved');
      expect(TicketConstants.getNextStatus('Resolved'), 'Closed');
      expect(TicketConstants.getNextStatus('Closed'), isNull);
      expect(TicketConstants.isTerminalStatus('Closed'), isTrue);
      expect(TicketConstants.isTerminalStatus('Resolved'), isFalse);
    });

    test('resolving stamps resolvedAt; closing leaves it untouched', () async {
      final sara = _user(uid: 'sara');
      final ticket = await service.createTicket(
        user: sara,
        title: 'Left mouse click broken',
        description: 'The left click stopped clicking yesterday.',
        category: 'Hardware',
        priority: 'Medium',
      );

      await service.updateTicketStatus(ticketId: ticket.id, newStatus: 'Resolved');
      var doc = await fs
          .collection(AppConstants.ticketsCollection)
          .doc(ticket.id)
          .get();
      var updated = TicketModel.fromFirestore(doc);
      expect(updated.isResolved, isTrue);
      expect(updated.resolvedAt, isNotNull);

      await service.updateTicketStatus(ticketId: ticket.id, newStatus: 'Closed');
      doc = await fs
          .collection(AppConstants.ticketsCollection)
          .doc(ticket.id)
          .get();
      updated = TicketModel.fromFirestore(doc);
      expect(updated.isClosed, isTrue);
      // resolvedAt stays: unlinking it on close would lose resolution time.
      expect(updated.resolvedAt, isNotNull);
    });

    test('invalid status never reaches Firestore', () async {
      final sara = _user(uid: 'sara');
      final ticket = await service.createTicket(
        user: sara,
        title: 'Left mouse click broken',
        description: 'The left click stopped clicking yesterday.',
        category: 'Hardware',
        priority: 'Medium',
      );

      await expectLater(
        service.updateTicketStatus(ticketId: ticket.id, newStatus: 'Frozen'),
        throwsA(isA<AppException>()),
      );
      final doc = await fs
          .collection(AppConstants.ticketsCollection)
          .doc(ticket.id)
          .get();
      expect(doc.data()!['status'], 'Pending');
    });

    test('IT notes are trimmed and blank notes are rejected', () async {
      final sara = _user(uid: 'sara');
      final ticket = await service.createTicket(
        user: sara,
        title: 'Left mouse click broken',
        description: 'The left click stopped clicking yesterday.',
        category: 'Hardware',
        priority: 'Medium',
      );

      await expectLater(
        service.addITNotes(ticketId: ticket.id, notes: '   '),
        throwsA(isA<AppException>()),
      );

      await service.addITNotes(
        ticketId: ticket.id,
        notes: '  Replaced left-click switch.  ',
      );
      final doc = await fs
          .collection(AppConstants.ticketsCollection)
          .doc(ticket.id)
          .get();
      expect(doc.data()!['itNotes'], 'Replaced left-click switch.');
    });
  });

  group('scenario: Sales manager assigns a department ticket', () {
    test('same-department assignment moves Pending to In Progress', () async {
      final rep = _user(uid: 'rep', name: 'Sayed', department: 'Sales');
      final manager = _user(
        uid: 'mgr',
        name: 'Nada',
        department: 'Sales',
        role: 'manager',
      );
      final ticket = await service.createTicket(
        user: rep,
        title: 'CRM shows duplicated leads',
        description: 'Every imported lead appears twice in the CRM list.',
        category: 'Software',
        priority: 'Medium',
      );

      await service.assignTicketToDepartmentMember(
        ticketId: ticket.id,
        assignedMemberId: 'rep',
        assignedMemberName: 'Sayed',
        managerDepartment: manager.department,
        ticket: ticket,
      );

      final doc = await fs
          .collection(AppConstants.ticketsCollection)
          .doc(ticket.id)
          .get();
      expect(doc.data()!['status'], 'In Progress');
      expect(doc.data()!['assignedToItMemberId'], 'rep');
    });

    test('cross-department assignment is rejected', () async {
      final rep = _user(uid: 'rep', name: 'Sayed', department: 'Sales');
      final ticket = await service.createTicket(
        user: rep,
        title: 'CRM shows duplicated leads',
        description: 'Every imported lead appears twice in the CRM list.',
        category: 'Software',
        priority: 'Medium',
      );

      await expectLater(
        service.assignTicketToDepartmentMember(
          ticketId: ticket.id,
          assignedMemberId: 'rep',
          assignedMemberName: 'Sayed',
          managerDepartment: 'IT',
          ticket: ticket,
        ),
        throwsA(isA<AppException>()),
      );
    });

    test('closed tickets cannot be re-assigned', () async {
      final rep = _user(uid: 'rep', name: 'Sayed', department: 'Sales');
      final ticket = await service.createTicket(
        user: rep,
        title: 'CRM shows duplicated leads',
        description: 'Every imported lead appears twice in the CRM list.',
        category: 'Software',
        priority: 'Medium',
      );
      final closed = ticket.copyWith(status: 'Closed');

      await expectLater(
        service.assignTicketToDepartmentMember(
          ticketId: ticket.id,
          assignedMemberId: 'rep',
          assignedMemberName: 'Sayed',
          managerDepartment: 'Sales',
          ticket: closed,
        ),
        throwsA(isA<AppException>()),
      );
    });

    test('non-Pending tickets keep their current status when assigned', () async {
      final rep = _user(uid: 'rep', name: 'Sayed', department: 'Sales');
      final ticket = await service.createTicket(
        user: rep,
        title: 'CRM shows duplicated leads',
        description: 'Every imported lead appears twice in the CRM list.',
        category: 'Software',
        priority: 'Medium',
      );
      final inProgress = ticket.copyWith(status: 'In Progress');

      await service.assignTicketToDepartmentMember(
        ticketId: ticket.id,
        assignedMemberId: 'rep',
        assignedMemberName: 'Sayed',
        managerDepartment: 'Sales',
        ticket: inProgress,
      );

      final doc = await fs
          .collection(AppConstants.ticketsCollection)
          .doc(ticket.id)
          .get();
      expect(doc.data()!['status'], 'In Progress');
    });
  });

  group('role-based streams', () {
    test('department manager sees his tickets plus his department tickets only',
        () async {
      await _seedUsers(fs, [
        _user(uid: 'rep', name: 'Sayed', department: 'Sales'),
        _user(uid: 'mgr', name: 'Nada', department: 'Sales', role: 'manager'),
      ]);

      await service.createTicket(
        user: _user(uid: 'resigned', name: 'Old Reporter', department: 'Sales'),
        title: 'Projector no signal at reception',
        description: 'The reception projector shows a black screen always.',
        category: 'Hardware',
        priority: 'Low',
      );

      await expectLater(
        service.watchManagerTickets('mgr', 'Sales').first,
        completion(hasLength(1)),
      );

      // Another department's ticket must not leak in.
      await service.createTicket(
        user: _user(uid: 'sara', name: 'Sara', department: 'Accounting'),
        title: 'Accounting printer not printing',
        description: 'The HP printer near the accounting office is stuck.',
        category: 'Hardware',
        priority: 'Medium',
      );

      final managerStream = await service.watchManagerTickets('mgr', 'Sales').first;
      expect(
        managerStream.every((t) => t.reporterDepartment == 'Sales'),
        isTrue,
      );
    });

    test('employee stream returns only his own tickets, newest first', () async {
      final sara = _user(uid: 'sara');
      final other = _user(uid: 'omar');

      final oldOne = await service.createTicket(
        user: sara,
        title: 'Left mouse click broken',
        description: 'The left click stopped clicking yesterday.',
        category: 'Hardware',
        priority: 'Medium',
      );
      await service.createTicket(
        user: other,
        title: 'Office WiFi keeps dropping',
        description: 'The WiFi disconnects every few minutes upstairs.',
        category: 'Network',
        priority: 'High',
      );
      final newOne = await service.createTicket(
        user: sara,
        title: 'Left mouse click again broken',
        description: 'The repaired switch failed once more this morning.',
        category: 'Hardware',
        priority: 'High',
      );

      final mine = await service.watchMyTickets('sara').first;
      expect(mine.map((t) => t.id), [newOne.id, oldOne.id]);
    });
  });

  group('queue operations (clients, filters, sorts)', () {
    List<TicketModel> queue() => [
      _mk('a', 'Pending', 'Low', DateTime(2026, 11, 1)),
      _mk('b', 'In Progress', 'High', DateTime(2026, 11, 3)),
      _mk('c', 'Pending', 'High', DateTime(2026, 11, 2)),
      _mk('d', 'Resolved', 'Medium', DateTime(2026, 11, 4)),
    ];

    test('status filter keeps only the requested status; All keeps everything', () {
      expect(service.filterByStatus(queue(), 'All'), hasLength(4));
      expect(
        service.filterByStatus(queue(), 'Pending').map((t) => t.id).toSet(),
        {'a', 'c'},
      );
    });

    test('priority filter behaves the same way', () {
      expect(service.filterByPriority(queue(), 'All'), hasLength(4));
      expect(service.filterByPriority(queue(), 'High').map((t) => t.id), ['b', 'c']);
    });

    test('sort by priority puts High first regardless of date', () {
      expect(service.sortTickets(queue(), 'priority_high').first.id, 'b');
    });

    test('sort by date works both directions', () {
      expect(service.sortTickets(queue(), 'date_new').first.id, 'd');
      expect(service.sortTickets(queue(), 'date_old').first.id, 'a');
    });

    test('unknown sort key leaves the list untouched (no crash)', () {
      expect(service.sortTickets(queue(), 'mystery'), hasLength(4));
    });
  });

  group('offline-read paths', () {
    test('getTicketById returns null for a deleted ticket, not an exception',
        () async {
      expect(await service.getTicketById('nope'), isNull);
    });

    test('getTicketById round-trips a stored ticket', () async {
      final sara = _user(uid: 'sara');
      final ticket = await service.createTicket(
        user: sara,
        title: 'Left mouse click broken',
        description: 'The left click stopped clicking yesterday.',
        category: 'Hardware',
        priority: 'Medium',
      );

      final loaded = await service.getTicketById(ticket.id);
      expect(loaded, isNotNull);
      expect(loaded!.ticketNumber, 'TK-00001');
      expect(loaded.title, 'Left mouse click broken');
    });
  });
}

TicketModel _mk(String id, String status, String priority, DateTime at) =>
    TicketModel(
      id: id,
      ticketNumber: 'TK-00$id',
      reporterId: 'rep',
      reporterName: 'Rep',
      reporterDepartment: 'Sales',
      title: 'Ticket $id',
      description: 'Description for ticket $id used in queue-operation tests.',
      category: 'Other',
      priority: priority,
      status: status,
      createdAt: at,
      updatedAt: at,
    );
