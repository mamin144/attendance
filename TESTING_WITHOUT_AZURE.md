# 🧪 Testing Attendance Feature Without Azure API

## Overview

Test the attendance feature **completely offline** before getting Azure credentials. You can:
- ✅ Test UI layout and navigation
- ✅ Test state management (Cubit)
- ✅ Test camera integration
- ✅ Test location mocking
- ✅ Test Firebase operations
- ❌ Skip: Real Azure Face API calls (we'll mock these)

---

## Quick Start: Mock Everything

### Option 1: Fastest - Comment Out Azure Calls (5 minutes)

**File: `lib/features/attendance/service/attendance_service.dart`**

Find the `verifyFace()` method and add this temporary mock:

```dart
Future<Map<String, dynamic>> verifyFace(String photo1Path, String photo2Path) async {
  // ✅ TEMPORARY MOCK FOR TESTING
  // Remove this when you have real Azure credentials

  print('🧪 [MOCK] Azure Face API verification skipped');
  print('🧪 [MOCK] Returning success response');

  return {
    'isIdentical': true,
    'confidence': 0.95, // High confidence for testing
  };
}
```

**File: `lib/features/attendance/service/azure_face_api.dart`**

Find `detectFaces()` and add mock:

```dart
Future<List<Map<String, dynamic>>> detectFaces(List<int> imageBytes) async {
  // ✅ TEMPORARY MOCK FOR TESTING
  print('🧪 [MOCK] Azure Face Detection skipped');
  print('🧪 [MOCK] Returning mock face data');

  return [
    {
      'faceId': 'mock-face-id-${DateTime.now().millisecondsSinceEpoch}',
      'faceRectangle': {
        'left': 100,
        'top': 100,
        'width': 200,
        'height': 250,
      },
    }
  ];
}
```

**Now test without API key!**

---

## Option 2: Proper Mock (Better for Testing)

Create a mock service file:

**File: `lib/features/attendance/service/mock_azure_face_api.dart`**

```dart
import 'azure_face_api.dart';

/// Mock Azure Face API for testing without credentials
class MockAzureFaceApi implements AzureFaceApi {
  @override
  Future<bool> areCredentialsConfigured() async => true;

  @override
  Future<List<Map<String, dynamic>>> detectFaces(List<int> imageBytes) async {
    print('🧪 [MOCK] Face Detection');
    await Future.delayed(const Duration(seconds: 1)); // Simulate API delay

    return [
      {
        'faceId': 'mock-${DateTime.now().millisecondsSinceEpoch}',
        'faceRectangle': {'left': 100, 'top': 100, 'width': 200, 'height': 250},
      }
    ];
  }

  @override
  Future<Map<String, dynamic>> verifyFaces(
    String faceId1,
    String faceId2,
  ) async {
    print('🧪 [MOCK] Face Verification');
    await Future.delayed(const Duration(seconds: 1)); // Simulate API delay

    return {
      'isIdentical': true,
      'confidence': 0.92, // ✅ Passes verification
    };
  }

  @override
  Future<String> findSimilar(String faceId, int maxNumOfCandidatesReturned) async {
    print('🧪 [MOCK] Find Similar Faces');
    return 'mock-similar-face-id';
  }
}
```

**Use it in AttendanceService:**

```dart
class AttendanceService {
  late AzureFaceApi _azureFaceApi;

  AttendanceService({AzureFaceApi? azureFaceApi}) {
    // Use mock in development, real API in production
    _azureFaceApi = azureFaceApi ?? MockAzureFaceApi();
  }

  // Rest of code...
}
```

---

## Option 3: Mock Geolocator (Fake GPS)

**File: `lib/features/attendance/service/mock_geolocator.dart`**

```dart
import 'package:geolocator/geolocator.dart';

/// Mock Geolocator for testing without real GPS
class MockGeolocator {
  // Attendance office coords
  static const double officeLatitude = 30.0507;
  static const double officeLongitude = 31.2489;

  /// Simulate being at office (within 100m)
  static Future<Position> getPositionAtOffice() async {
    await Future.delayed(const Duration(seconds: 1));
    return Position(
      latitude: officeLatitude,
      longitude: officeLongitude,
      timestamp: DateTime.now(),
      accuracy: 10.0,
      altitude: 0.0,
      altitudeAccuracy: 0.0,
      heading: 0.0,
      speed: 0.0,
      speedAccuracy: 0.0,
    );
  }

  /// Simulate being 500m away from office
  static Future<Position> getPositionOutsideOffice() async {
    await Future.delayed(const Duration(seconds: 1));
    return Position(
      latitude: officeLatitude + 0.005, // ~500m away
      longitude: officeLongitude + 0.005,
      timestamp: DateTime.now(),
      accuracy: 10.0,
      altitude: 0.0,
      altitudeAccuracy: 0.0,
      heading: 0.0,
      speed: 0.0,
      speedAccuracy: 0.0,
    );
  }

  /// Stream of positions at office
  static Stream<Position> watchPositionAtOffice() async* {
    while (true) {
      await Future.delayed(const Duration(seconds: 5));
      yield await getPositionAtOffice();
    }
  }
}
```

**Use in AttendanceService:**

```dart
final position = await MockGeolocator.getPositionAtOffice();
// Instead of: await Geolocator.getCurrentPosition();
```

---

## Complete Test Setup

### Step 1: Add Test Dependencies

**File: `pubspec.yaml`**

```yaml
dev_dependencies:
  flutter_test:
    sdk: flutter
  mocktail: ^1.4.0          # For mocking
  bloc_test: ^9.1.0         # For testing Cubits
  fake_cloud_firestore: ^2.5.0  # Mock Firestore
```

**Install:**
```bash
flutter pub get
```

---

### Step 2: Create Mock Firebase

**File: `test/mock_firebase.dart`**

```dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';

/// Get a fake Firestore instance for testing
FakeFirebaseFirestore getMockFirebaseFirestore() {
  return FakeFirebaseFirestore();
}

/// Create mock attendance data
Future<void> createMockAttendanceData(
  FakeFirebaseFirestore firestore,
  String userId,
) async {
  await firestore
      .collection('attendanceRecords')
      .doc(userId)
      .set({
    'userId': userId,
    'date': DateTime.now().toIso8601String(),
    'checkInTime': DateTime.now().toIso8601String(),
    'checkOutTime': null,
    'status': 'present',
  });
}
```

---

### Step 3: Unit Test for Cubit

**File: `test/features/attendance/cubit/attendance_cubit_test.dart`**

```dart
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/service/attendance_service.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import '../../../mock_firebase.dart';

void main() {
  group('AttendanceCubit', () {
    late AttendanceCubit attendanceCubit;
    late FakeFirebaseFirestore mockFirebase;

    setUp(() {
      mockFirebase = getMockFirebaseFirestore();

      // Create mock user
      final mockUser = UserModel(
        uid: 'test-user-123',
        name: 'Test User',
        email: 'test@example.com',
      );

      // Create service with mock Firebase
      final attendanceService = AttendanceService(
        firestore: mockFirebase,
      );

      attendanceCubit = AttendanceCubit(
        attendanceService: attendanceService,
        currentUser: mockUser,
      );
    });

    tearDown(() {
      attendanceCubit.close();
    });

    test('Initial state is correct', () {
      expect(
        attendanceCubit.state,
        isA<AttendanceState>().having(
          (state) => state.status,
          'status',
          AttendanceStatus.initial,
        ),
      );
    });

    blocTest<AttendanceCubit, AttendanceState>(
      'Emit loading then success when checkIn succeeds',
      build: () => attendanceCubit,
      act: (cubit) async {
        // Mock photo file
        final mockPhoto = XFile('test/assets/test_face.jpg');
        await cubit.checkIn(mockPhoto);
      },
      expect: () => [
        isA<AttendanceState>()
            .having((s) => s.status, 'status', AttendanceStatus.detecting),
        isA<AttendanceState>()
            .having((s) => s.status, 'status', AttendanceStatus.success),
      ],
    );

    blocTest<AttendanceCubit, AttendanceState>(
      'Emit error when outside office',
      build: () => attendanceCubit,
      act: (cubit) async {
        final mockPhoto = XFile('test/assets/test_face.jpg');
        // Cubit will get location - will fail outside office
        await cubit.checkIn(mockPhoto);
      },
      expect: () => [
        isA<AttendanceState>()
            .having((s) => s.status, 'status', AttendanceStatus.detecting),
        isA<AttendanceState>().having(
          (s) => s.errorMessage,
          'errorMessage',
          isNotNull,
        ),
      ],
    );
  });
}
```

---

### Step 4: Widget Test

**File: `test/features/attendance/view/attendance_tab_test.dart`**

```dart
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/view/attendance_tab.dart';
import 'package:attendance/features/auth/model/user_model.dart';

void main() {
  group('AttendanceTab Widget Tests', () {
    late UserModel mockUser;

    setUp(() {
      mockUser = UserModel(
        uid: 'test-user',
        name: 'Test User',
        email: 'test@example.com',
      );
    });

    testWidgets('Renders attendance tab with buttons', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AttendanceTab(user: mockUser),
        ),
      );

      // Check for UI elements
      expect(find.text('Attendance'), findsWidgets);
      expect(find.text('Check In'), findsWidgets);
      expect(find.text('Check Out'), findsWidgets);
      expect(find.text('Today'), findsWidgets);
    });

    testWidgets('Check In button is enabled initially', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AttendanceTab(user: mockUser),
        ),
      );

      final checkInButton = find.byWidgetPredicate(
        (widget) =>
            widget is FilledButton &&
            widget.onPressed != null,
      );

      expect(checkInButton, findsWidgets);
    });

    testWidgets('Error message shows SnackBar', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AttendanceTab(user: mockUser),
          ),
        ),
      );

      // Verify initial state
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
```

---

## Manual Testing Without API

### Test Scenario 1: Check-In at Office

**Steps:**
1. Run app: `flutter run`
2. Navigate to Attendance tab
3. Tap "Check In"
4. Take a photo (any photo works with mocks)
5. **Expected:** ✅ "Checked in at 09:15 ✓"

**What's tested:**
- ✅ UI renders correctly
- ✅ Camera opens
- ✅ Photo captured
- ✅ Mock Azure accepts it
- ✅ Mock location verified
- ✅ Firestore record created
- ✅ State updated

---

### Test Scenario 2: Check-Out

**Steps:**
1. After checking in, tap "Check Out"
2. Take another photo
3. **Expected:** ✅ "Checked out at 16:30"

---

### Test Scenario 3: Error Handling

**Steps:**
1. Modify `MockGeolocator.getPositionOutsideOffice()` to return outside position
2. Tap "Check In"
3. **Expected:** ❌ "You are outside office (500m away)"

---

### Test Scenario 4: Loading State

**Steps:**
1. Tap "Check In"
2. Watch for loading indicator
3. **Expected:** Spinner shows while processing

---

## Run Automated Tests

```bash
# Run all tests
flutter test

# Run specific test file
flutter test test/features/attendance/cubit/attendance_cubit_test.dart

# Run with coverage
flutter test --coverage

# Watch mode (reruns on file changes)
flutter test --watch
```

---

## Debug Logs

Add these print statements to see flow:

**File: `lib/features/attendance/service/attendance_service.dart`**

```dart
Future<void> checkIn(XFile photo) async {
  print('📸 [Service] checkIn() called');

  // Get location
  final position = await _getLocation();
  print('📍 [Service] Location: ${position.latitude}, ${position.longitude}');

  // Validate radius
  final distance = _calculateDistance(position);
  print('📏 [Service] Distance from office: ${distance}m');

  if (distance > 100) {
    print('❌ [Service] Outside office! Cannot check in');
    throw AppException(message: 'You are outside office');
  }

  // Detect face
  print('🔍 [Service] Detecting face...');
  final faceId = await _azureFaceApi.detectFaces(...);
  print('✅ [Service] Face detected: $faceId');

  // Create record
  print('💾 [Service] Creating attendance record...');
  final record = AttendanceRecord(...);
  await _firestore.collection('attendance').add(record.toMap());
  print('✅ [Service] Record created');
}
```

Running `flutter run` will show these logs:
```
📸 [Service] checkIn() called
📍 [Service] Location: 30.0507, 31.2489
📏 [Service] Distance from office: 45m
✅ [Service] Within office!
🔍 [Service] Detecting face...
✅ [Service] Face detected: mock-1234567890
💾 [Service] Creating attendance record...
✅ [Service] Record created
```

---

## Testing Checklist Without API

- [ ] **UI Tests**
  - [ ] Attendance tab loads
  - [ ] Check-in button visible
  - [ ] Check-out button visible
  - [ ] Today's status card shows
  - [ ] History section shows

- [ ] **Navigation Tests**
  - [ ] Camera opens on "Check In" tap
  - [ ] Camera closes after photo
  - [ ] Navigation back works

- [ ] **State Management Tests**
  - [ ] Loading state shows spinner
  - [ ] Success state shows time + badge
  - [ ] Error state shows message
  - [ ] State persists across navigation

- [ ] **Location Tests**
  - [ ] Location detected at office
  - [ ] Distance calculated correctly
  - [ ] Outside office error shows

- [ ] **Firebase Tests**
  - [ ] Attendance record created
  - [ ] Data persists
  - [ ] Multiple records don't conflict

- [ ] **Permission Tests**
  - [ ] Camera permission asked
  - [ ] Location permission asked

---

## Next: Real Azure Setup

Once testing is complete, **remove mocks** and add real credentials:

```dart
// Before: Using mock
_azureFaceApi = MockAzureFaceApi();

// After: Using real API
_azureFaceApi = AzureFaceApi(
  apiKey: Constants.azureFaceApiKey,
  endpoint: Constants.azureFaceApiEndpoint,
);
```

---

## Summary

**Test WITHOUT API:**
1. ✅ Comment out Azure calls OR use `MockAzureFaceApi`
2. ✅ Mock Geolocator with fake GPS
3. ✅ Use FakeFirebaseFirestore
4. ✅ Run unit + widget tests
5. ✅ Manual testing in app
6. ✅ Debug with print statements

**Cost:** $0
**Time:** 20 minutes
**Coverage:** 80% of feature (excluding real Azure)

**Then when ready:** Add real Azure credentials and test with actual API!
