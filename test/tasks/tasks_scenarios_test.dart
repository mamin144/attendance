
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/tasks/model/task_model.dart';
import 'package:attendance/features/tasks/service/tasks_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Realistic task-assignment scenarios (real in-memory Firestore):
// a manager delegating work, an employee ticking it off, and the user
// picker that decides who can receive work.
// ─────────────────────────────────────────────────────────────────────────────

UserModel _user(
  String uid, {
  String name = '',
  String department = 'Accounting',
  String role = 'employee',
  String title = 'Staff',
}) {
  return UserModel(
    uid: uid,
    name: name.isEmpty ? uid : name,
    email: '$uid@company.test',
    phoneNumber: '0100000000',
    title: title,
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
  late TasksService service;

  setUp(() {
    fs = FakeFirebaseFirestore();
    service = TasksService(firestore: fs);
  });

  group('scenario: manager delegates the monthly reconciliation', () {
    test('created task lands with the pending status and full metadata',
        () async {
      final manager = _user(
        'mgr',
        name: 'Nada',
        department: 'Accounting',
        role: 'manager',
      );
      final employee = _user('emp', name: 'Sara');

      await service.createTask(
        createdBy: manager,
        assignedTo: employee,
        title: '  Monthly reconciliation  ',
        description: 'Close the October accounts before Thursday.',
        dueAt: DateTime(2026, 11, 12),
      );

      final snap = await fs.collection(AppConstants.tasksCollection).get();
      expect(snap.docs, hasLength(1));
      final task = TaskModel.fromDoc(snap.docs.single);
      expect(task.title, 'Monthly reconciliation'); // trimmed
      expect(task.isPending, isTrue);
      expect(task.assignedToId, 'emp');
      expect(task.assignedToName, 'Sara');
      expect(task.createdById, 'mgr');
      expect(task.dueAt, isNotNull);
    });

    test('a task with no title is rejected, nothing is written', () async {
      final manager = _user(
        'mgr',
        name: 'Nada',
        department: 'Accounting',
        role: 'manager',
      );

      await expectLater(
        service.createTask(
          createdBy: manager,
          assignedTo: _user('emp', name: 'Sara'),
          title: '   ',
          description: 'The description does not compensate for the title.',
        ),
        throwsA(isA<AppException>()),
      );
      final snap = await fs.collection(AppConstants.tasksCollection).get();
      expect(snap.docs, isEmpty);
    });

    test('task status advances pending → in_progress → done', () async {
      final manager = _user(
        'mgr',
        name: 'Nada',
        department: 'Accounting',
        role: 'manager',
      );
      await service.createTask(
        createdBy: manager,
        assignedTo: _user('emp', name: 'Sara'),
        title: 'Monthly reconciliation',
        description: 'Close the October accounts.',
      );
      final task = TaskModel.fromDoc(
        (await fs.collection(AppConstants.tasksCollection).get()).docs.single,
      );

      await service.updateStatus(taskId: task.id, status: 'in_progress');
      var doc = await fs
          .collection(AppConstants.tasksCollection)
          .doc(task.id)
          .get();
      expect(TaskModel.fromDoc(doc).isInProgress, isTrue);

      await service.updateStatus(taskId: task.id, status: 'done');
      doc = await fs
          .collection(AppConstants.tasksCollection)
          .doc(task.id)
          .get();
      expect(TaskModel.fromDoc(doc).isDone, isTrue);
    });
  });

  group('scenario: Sara opens the Tasks tab on Monday', () {
    test('she sees only tasks assigned to her, newest first', () async {
      final manager = _user(
        'mgr',
        name: 'Nada',
        department: 'Accounting',
        role: 'manager',
      );
      // Older task first so ordering is proven by insertion order.
      final oldDoc = fs.collection(AppConstants.tasksCollection).doc('old');
      await oldDoc.set({
        'title': 'Archive invoices',
        'description': 'October invoices into the archive box.',
        'status': 'pending',
        'assignedToId': 'sara',
        'assignedToName': 'Sara',
        'assignedToDepartment': 'Accounting',
        'createdById': 'mgr',
        'createdByName': 'Nada',
        'createdAt': Timestamp.fromMillisecondsSinceEpoch(1730000000000),
        'dueAt': null,
      });
      final newDoc = fs.collection(AppConstants.tasksCollection).doc('new');
      await newDoc.set({
        'title': 'Collect signatures',
        'description': 'Collect the Q3 signatures from HR.',
        'status': 'pending',
        'assignedToId': 'sara',
        'assignedToName': 'Sara',
        'assignedToDepartment': 'Accounting',
        'createdById': 'mgr',
        'createdByName': 'Nada',
        'createdAt': Timestamp.fromMillisecondsSinceEpoch(1731000000000),
        'dueAt': null,
      });
      // Someone else's task must not leak in.
      await fs.collection(AppConstants.tasksCollection).doc('other').set({
        'title': 'Reset the server room badge',
        'description': 'Badge reader died in the server room.',
        'status': 'pending',
        'assignedToId': 'omar',
        'assignedToName': 'Omar',
        'assignedToDepartment': 'IT',
        'createdById': 'mgr',
        'createdByName': 'Nada',
        'createdAt': Timestamp.now(),
        'dueAt': null,
      });

      final mine = await service.watchTasksAssignedTo('sara').first;
      expect(mine.map((t) => t.id), ['new', 'old']);
    });
  });

  group('scenario: picking who can receive a task', () {
    test('same-department colleagues come first, then everyone else A→Z',
        () async {
      await _seedUsers(fs, [
        _user('mgr', name: 'Nada', department: 'Accounting', role: 'manager'),
        _user('zaccount', name: 'Zaki', department: 'Accounting'),
        _user('aaccount', name: 'Ali', department: 'Accounting'),
        _user('bsales', name: 'Bassem', department: 'Sales'),
        _user('chrm', name: 'Hoda', department: 'HR'),
      ]);

      final requester = _user('mgr', name: 'Nada', department: 'Accounting');
      final users = await service.watchAssignableUsers(requester: requester).first;
      final byId = {for (final u in users) u.uid: u};

      // Self is never pickable.
      expect(byId.containsKey('mgr'), isFalse);
      // Same department first (suggestions), then everyone else A→Z.
      expect(
        users.map((u) => u.uid).toList(),
        ['aaccount', 'zaccount', 'bsales', 'chrm'],
      );
    });

    test('search matches name, email, department and job title (case-insensitive)',
        () async {
      await _seedUsers(fs, [
        _user('sara', name: 'Sara Sami', department: 'Accounting'),
        _user('omar', name: 'Omar', department: 'IT', title: 'IT Specialist'),
        _user('hoda', name: 'Hoda', department: 'HR'),
      ]);
      final requester = _user('mgr', name: 'Nada', department: 'Accounting');

      // Name.
      expect(
        (await service.watchAssignableUsers(requester: requester, query: 'sara').first)
            .map((u) => u.uid),
        ['sara'],
      );
      // Department.
      expect(
        (await service.watchAssignableUsers(requester: requester, query: 'IT').first)
            .map((u) => u.uid),
        ['omar'],
      );
      // Job title.
      expect(
        (await service
            .watchAssignableUsers(
          requester: requester,
          query: 'specialist',
        )
            .first)
            .map((u) => u.uid),
        ['omar'],
      );
      // Case-insensitivity.
      expect(
        (await service.watchAssignableUsers(requester: requester, query: 'HODA').first)
            .map((u) => u.uid),
        ['hoda'],
      );
      // Blank query returns everyone except self.
      expect(
        (await service.watchAssignableUsers(requester: requester, query: '  ').first)
            .map((u) => u.uid).toSet(),
        {'sara', 'omar', 'hoda'},
      );
    });
  });

  group('task status contract', () {
    test('TaskStatus exposes the three-state lifecycle', () {
      expect(
        TaskStatus.all,
        equals([TaskStatus.pending, TaskStatus.inProgress, TaskStatus.done]),
      );
    });
  });
}
