# Attendance Feature Implementation Guide

## Overview
The attendance feature has been successfully built following the MVVM + Cubit architecture. It integrates facial recognition via Azure Face API for secure attendance tracking.

---

## Architecture Layers

### 1. **Model Layer** (`lib/features/attendance/model/`)

#### AttendanceRecord
- Represents a single day's attendance data
- Stores check-in/check-out times, location, and face verification status
- Serializes to/from Firestore

```dart
// Key properties:
- id: Unique record ID
- userId: User who checked in
- date: Date of attendance
- checkInTime: Check-in timestamp
- checkOutTime: Check-out timestamp
- checkInLocation: GPS coordinates at check-in
- checkOutLocation: GPS coordinates at check-out
- checkInFaceId: Azure face ID for verification
- checkOutFaceId: Azure face ID for verification
- status: 'present', 'absent', 'late', 'partial'
```

#### FaceProfile
- Stores user's face recognition data
- Used for verification during check-in/out
- Maintains reference to Azure Face API face ID

```dart
// Key properties:
- id: Unique profile ID
- userId: Associated user
- faceId: Azure Face API ID
- faceRectangle: Face coordinates
- createdAt: Profile creation timestamp
- isActive: Whether profile is active
```

---

### 2. **Service Layer** (`lib/features/attendance/service/`)

#### AttendanceService
**Responsibilities:**
- CRUD operations on attendance records
- Location verification
- Face profile management
- Real-time stream monitoring

**Key Methods:**

```dart
// Check-in
Future<AttendanceRecord> checkIn(
  String userId,
  File photoFile,
  {LocationData? currentLocation}
)

// Check-out
Future<AttendanceRecord> checkOut(
  String userId,
  File photoFile,
  {LocationData? currentLocation}
)

// Real-time monitoring
Stream<AttendanceRecord> watchUserTodayRecord(String userId)

// Face profile management
Future<FaceProfile> createFaceProfile(String userId, File photoFile)
Future<void> updateFaceProfile(String userId, File newPhotoFile)
Future<FaceProfile?> getUserFaceProfile(String userId)

// Verification
Future<bool> verifyFace(File photoFile, String userId)
```

**Error Handling:**
- Throws `AppException` on Firebase errors
- Converts Azure Face API errors to user-friendly messages
- Handles network timeouts gracefully

**Location Validation:**
```dart
// Office location (from constants):
- Latitude: 30.0444
- Longitude: 31.2357
- Radius: 100m

// Calculates distance and checks if within radius
double _calculateDistance(LocationData userLocation)
```

---

### 3. **State Management Layer** (`lib/features/attendance/cubit/`)

#### AttendanceState
**Properties:**
```dart
- status: AttendanceStatus enum (idle, loading, detecting, etc.)
- todayRecord: Current day's attendance record
- errorMessage: Error description
- successMessage: Success notification
- distanceFromOffice: Current distance in meters
- isWithinOfficeRadius: Boolean flag
- isOnline: Connected to location service
```

**Computed Properties:**
```dart
- hasCheckedInToday: bool
- hasCheckedOutToday: bool
- checkInTimeDisplay: Formatted time string
- checkOutTimeDisplay: Formatted time string
- checkInVerified: Face verified flag
- checkOutVerified: Face verified flag
- durationDisplay: "8h 30m" format
- distanceDisplay: "50m" format
```

#### AttendanceCubit
**Responsibilities:**
- Orchestrate check-in/checkout flows
- Manage real-time location updates
- Handle face verification
- Emit state changes

**Key Methods:**

```dart
// Check-in flow
Future<void> checkIn(XFile photo)
  1. Start loading state
  2. Validate image quality
  3. Detect face using Azure
  4. Verify against stored face profile
  5. Get current location
  6. Validate location (within office radius)
  7. Create/update attendance record
  8. Emit success state

// Check-out flow
Future<void> checkOut(XFile photo)
  - Similar to check-in but updates existing record

// Lifecycle
- Constructor: Initialize location stream
- close(): Cancel subscriptions, clean up resources
```

**Location Monitoring:**
```dart
_startLocationMonitoring()
  - Updates distance every 10 seconds
  - Emits state changes if within/outside radius
  - Cancels on close()
```

---

### 4. **Presentation Layer** (`lib/features/attendance/view/`)

#### AttendanceTab (Main Screen)
**Components:**

1. **Today's Status Card**
   - Display check-in/out times
   - Show online status indicator
   - Display face verification badges
   - Show duration worked

2. **Action Buttons**
   - Check In (enabled if not already checked in)
   - Check Out (enabled only after check-in)
   - Loading state with progress indicator

3. **Location Status**
   - Distance from office
   - Within/Outside radius indicator
   - Color-coded (green/orange)

4. **History Section**
   - Today's attendance record
   - Check-in/out times with verification status
   - Refresh button

**State Integration:**
```dart
BlocListener<AttendanceCubit, AttendanceState>
  - Shows error/success SnackBars

BlocBuilder<AttendanceCubit, AttendanceState>
  - Rebuilds UI on state changes
  - Only rebuilds on actual state changes (Equatable)
```

#### CameraScreen
**Flow:**
1. Initialize front camera
2. Show live preview with face detection frame
3. User positions face in frame
4. User clicks capture
5. Detect face using Google ML Kit
6. Validate face detected
7. Return photo to AttendanceCubit

**Features:**
- Real-time face detection feedback
- On-screen instructions
- Cancel/Capture buttons
- Error handling with user feedback

---

## Data Flow

### Check-In Flow
```
AttendanceTab (tap Check In)
  ↓
CameraScreen (capture photo)
  ↓
AttendanceCubit.checkIn(photo)
  ↓
[Parallel processes]
1. AzureFaceApi.detectFaces(photo)  → face ID
2. Geolocator.getCurrentPosition() → location
3. AttendanceService.verifyFace()  → confidence score
  ↓
[All data ready, create record]
AttendanceService.checkIn()
  ↓
Firestore: Create attendance record + face profile
  ↓
AttendanceCubit emits success state
  ↓
AttendanceTab rebuilds showing check-in time + face verified badge
```

### Real-Time Updates
```
AttendanceTab
  ↓
BlocBuilder listens to AttendanceCubit stream
  ↓
AttendanceCubit._startLocationMonitoring()
  - Geolocator.getPositionStream() every 10s
  - Calculate distance from office
  - Update distanceFromOffice
  ↓
Emit state with new distance
  ↓
UI rebuilds with updated distance + within/outside status
```

---

## Azure Face API Integration

### Setup Required
1. Create Azure Cognitive Services account
2. Generate Face API key and endpoint
3. Update `lib/core/config/constants.dart`:
```dart
static const String azureFaceApiKey = 'YOUR_KEY';
static const String azureFaceApiEndpoint = 'https://YOUR_REGION.face.cognitive.microsoft.com/';
```

### API Endpoints Used
- **Detect**: `/face/v1.0/detect` - Extract face ID from photo
- **Verify**: `/face/v1.0/verify` - Compare two faces
- **Find Similar**: `/face/v1.0/findsimilars` - Find matching faces

### Error Handling
```dart
AzureFaceApi errors convert to AppException:
- No face detected
- Poor quality image
- Invalid credentials
- Network timeout
- API rate limit exceeded
```

---

## Dependencies

### Required Packages (Already in pubspec.yaml)
- `flutter_bloc: ^9.1.1` - State management
- `bloc: ^9.2.0` - Core BLoC
- `camera: ^0.10.0+5` - Camera access
- `image_picker: ^1.0.0` - Image selection
- `google_ml_kit: ^0.16.0` - Local face detection
- `geolocator: ^9.0.0` - Location services
- `http: ^1.1.0` - Azure API calls
- `firebase_core: ^4.4.0` - Firebase
- `cloud_firestore` - Attendance record storage
- `equatable: ^2.0.5` - State comparison

---

## Files Created/Modified

```
lib/
├── features/attendance/
│   ├── model/
│   │   ├── attendance_record.dart       ✅ Created
│   │   └── face_profile.dart            ✅ Created
│   ├── service/
│   │   └── attendance_service.dart      ✅ Created
│   ├── cubit/
│   │   ├── attendance_cubit.dart        ✅ Created
│   │   └── attendance_state.dart        ✅ Created
│   └── view/
│       ├── attendance_tab.dart          ✅ Updated
│       └── camera_screen.dart           ✅ Created
├── core/
│   ├── config/
│   │   └── constants.dart               ✅ Updated (attendance constants)
│   └── utils/
│       └── azure_face_api.dart          ✅ Ready (already existed)
└── features/shell/
    └── view/
        └── app_shell.dart               ✅ Already integrated
```

---

## Testing the Feature

### Prerequisites
1. Azure Face API credentials configured
2. Phone with camera and location services
3. Office location set correctly in constants

### Test Scenarios

**Scenario 1: First-time user**
```
1. Enter Attendance tab
2. Tap "Check In"
3. CameraScreen opens
4. Take clear front photo
5. Face detected, photo returned
6. AttendanceCubit starts detecting
7. Azure detects face → face ID extracted
8. Location verified (within office)
9. Face profile created in Firestore
10. SUCCESS: "Checked in at 08:15"
```

**Scenario 2: Check-out (same day)**
```
1. User already has checkInRecord
2. Tap "Check Out"
3. Take photo
4. Face verified against stored profile
5. Location verified
6. Record updated with check-out time
7. Duration calculated: "8h 30m"
8. SUCCESS: "Checked out at 16:45"
```

**Scenario 3: Outside office radius**
```
1. User 500m away from office
2. Tap "Check In"
3. Location warning shown
4. User can still tap to proceed (optional location enforcement)
5. Check-in succeeds but marked as "outside office"
```

**Scenario 4: Poor image quality**
```
1. Take blurry/dark photo
2. Azure detects: quality "low"
3. Error: "Face quality too low. Better lighting needed."
4. User retakes photo
```

---

## Architecture Benefits

✅ **Separation of Concerns**
- Views only handle UI
- Services handle Firebase + Azure
- Cubits orchestrate logic

✅ **Testability**
- Mock AttendanceService for cubit tests
- Mock AttendanceCubit for view tests
- Mock Firebase for service tests

✅ **Reusability**
- AttendanceService can be used in reports, admin panels
- FaceProfile model used across features

✅ **Performance**
- Equatable prevents unnecessary rebuilds
- BlocBuilder only rebuilds on state change
- Location updates throttled to 10s intervals

✅ **Error Handling**
- Consistent AppException across layers
- User-friendly error messages
- Azure API errors mapped to app exceptions

---

## Next Steps (Optional Enhancements)

1. **Admin Dashboard**
   - View attendance reports
   - Batch export to CSV/PDF
   - Reuse AttendanceService

2. **Attendance History**
   - Weekly/monthly view
   - Statistics (average check-in time, etc.)
   - Filter by status/date

3. **Notifications**
   - Late check-in alert
   - Missed check-out reminder
   - Weekly report

4. **Offline Support**
   - Cache attendance records locally
   - Sync when online

5. **Performance**
   - Lazy load history
   - Paginate old records
   - Image compression before Azure

---

## Key Files Summary

| File | Lines | Purpose |
|------|-------|---------|
| attendance_cubit.dart | ~150 | State management orchestration |
| attendance_service.dart | ~250 | Firebase + location operations |
| attendance_tab.dart | ~440 | Main UI with BLoC integration |
| camera_screen.dart | ~210 | Camera capture interface |
| attendance_record.dart | ~100 | Data model with serialization |
| face_profile.dart | ~80 | Face data storage model |
| azure_face_api.dart | ~220 | Azure API integration |

**Total: ~1,450 lines of production code**

---

## Quick Reference: Adding to Existing Widgets

### In AppShell
```dart
final tabs = [
  FeedTab(user: widget.user),
  TasksTab(user: widget.user),
  AttendanceTab(user: widget.user),  // ← Already integrated
  ProfileTab(user: widget.user),
];
```

### In Router (if using routing)
```dart
GoRoute(
  path: '/attendance',
  builder: (context, state) => AttendanceTab(
    user: state.extra as UserModel,
  ),
)
```

---

**Implementation Status: ✅ Complete and Ready**

All layers are properly integrated following the Attendance project's MVVM + Cubit architecture.
