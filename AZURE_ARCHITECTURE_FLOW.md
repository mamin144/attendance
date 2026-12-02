# 🎨 Azure Face API Integration Architecture

## Complete Data Flow

```
┌──────────────────────────────────────────────────────────────────┐
│                        USER ACTION                                │
│                    (Tap "Check In")                               │
└────────────────────────┬─────────────────────────────────────────┘
                         │
                         ▼
┌──────────────────────────────────────────────────────────────────┐
│                   UI LAYER (Flutter)                              │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │           AttendanceTab + CameraScreen                   │   │
│  │  ├─ User taps "Check In"                                 │   │
│  │  ├─ Camera opens                                         │   │
│  │  ├─ User captures photo                                  │   │
│  │  └─ Photo file saved (XFile)                             │   │
│  └──────────────────────────────────────────────────────────┘   │
└────────────────────────┬─────────────────────────────────────────┘
                         │
                         ▼
┌──────────────────────────────────────────────────────────────────┐
│               STATE MANAGEMENT (Cubit)                            │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │                 AttendanceCubit                           │   │
│  │  checkIn(XFile photo)                                    │   │
│  │  ├─ Emit LoadingState                                    │   │
│  │  ├─ Call attendanceService.checkIn(photo)                │   │
│  │  └─ Emit SuccessState / ErrorState                       │   │
│  └──────────────────────────────────────────────────────────┘   │
└────────────────────────┬─────────────────────────────────────────┘
                         │
                         ▼
┌──────────────────────────────────────────────────────────────────┐
│            BUSINESS LOGIC (Service Layer)                         │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │            AttendanceService.checkIn(photo)              │   │
│  │                                                          │   │
│  │  1️⃣  Validate image quality                              │   │
│  │  ├─ File exists?                                         │   │
│  │  ├─ File size < 4MB?                                     │   │
│  │  └─ Pass validation                                      │   │
│  │                                                          │   │
│  │  2️⃣  Get current location (Geolocator)                   │   │
│  │  ├─ Call geolocator.getCurrentPosition()                 │   │
│  │  ├─ Get GPS: latitude, longitude                         │   │
│  │  └─ Calculate distance from office                       │   │
│  │                                                          │   │
│  │  3️⃣  Validate location radius                            │   │
│  │  ├─ Distance from office (30.0507, 31.2489)              │   │
│  │  ├─ Check if <= 100m                                     │   │
│  │  └─ IF NOT, throw AppException("Outside office")         │   │
│  │                                                          │   │
│  │  4️⃣  CALL AZURE FACE API                                 │   │
│  │  └─ See diagram below ⬇️                                  │   │
│  │                                                          │   │
│  │  5️⃣  Create/Update Firestore record                      │   │
│  │  ├─ Store attendance record                              │   │
│  │  ├─ Store face profile                                   │   │
│  │  └─ Return record to cubit                               │   │
│  │                                                          │   │
│  └──────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
```

---

## Azure Face API Integration Details

```
┌──────────────────────────────────────────────────────────────────┐
│         AZURE FACE API INTEGRATION (Step 4 above)                 │
│                                                                   │
│  called from: AttendanceService.checkIn(photo)                    │
│                                                                   │
└──────────────────────────────────────────────────────────────────┘

                         FLOW:

┌─────────────────────────────────┐
│  Photo file from Camera          │
│  (XFile)                         │
└────────────┬────────────────────┘
             │
             ▼
┌─────────────────────────────────┐
│  Check if credentials configured │
│  (API Key + Endpoint)            │
│                                  │
│  AzureFaceApi                    │
│  .areCredentialsConfigured()     │
│                                  │
│  if false:                       │
│  throw AppException              │
│  "Azure not configured"          │
└────────────┬────────────────────┘
             │
             ▼ (only if credentials valid)
┌──────────────────────────────────────────────┐
│  DETECT FACES (Step 1)                       │
│                                              │
│  AzureFaceApi.detectFaces(imageBytes)        │
│                                              │
│  HTTP POST to Azure:                         │
│  URL: {endpoint}/face/v1.0/detect            │
│  Headers:                                    │
│  ├─ Ocp-Apim-Subscription-Key: {apiKey}      │
│  └─ Content-Type: application/octet-stream   │
│  Body: image bytes                           │
│                                              │
│  Response: [                                 │
│    {                                         │
│      "faceId": "uuid-1234",                  │
│      "faceRectangle": { x, y, w, h },        │
│      "faceAttributes": {                     │
│        "age": 28,                            │
│        "gender": "male",                     │
│        "emotion": { ... },                   │
│        "qualityForRecognition": "high"       │
│      }                                       │
│    }                                         │
│  ]                                           │
│                                              │
│  Error handling:                             │
│  ├─ 200 OK ✅ → Extract faceId              │
│  ├─ 400 Bad Request ❌ → Invalid image       │
│  ├─ 401 Unauthorized ❌ → Bad API key        │
│  ├─ 429 Too Many Requests ❌ → Rate limit    │
│  └─ 500 Server Error ❌ → Azure down         │
│                                              │
│  Quality checks:                             │
│  └─ Only accept "high" or "medium" quality  │
│     If "low" or empty → throw error         │
│                                              │
└────────────┬─────────────────────────────────┘
             │
             ▼
        faceId extracted
             │
             ▼
┌──────────────────────────────────────────────┐
│  CHECK FOR EXISTING FACE PROFILE (Step 2)    │
│                                              │
│  Firestore query:                            │
│  Collection: "faceProfiles"                  │
│  Where userId == currentUserId               │
│                                              │
│  Results:                                    │
│  ├─ Found existing profile?                 │
│  │  └─ Use old faceId for verification      │
│  └─ No profile found?                       │
│     └─ Skip verification (first time)       │
│                                              │
└────────────┬─────────────────────────────────┘
             │
             ├─ IF EXISTING PROFILE
             │  │
             │  ▼
             │  ┌──────────────────────────────┐
             │  │ VERIFY FACES (Step 3)        │
             │  │                              │
             │  │ AzureFaceApi.verifyFaces(    │
             │  │   faceId1: oldStoredId,      │
             │  │   faceId2: newDetectedId     │
             │  │ )                            │
             │  │                              │
             │  │ HTTP POST:                   │
             │  │ URL: {endpoint}/face/v1.0/ve │
             │  │      verify                  │
             │  │ Body: {                      │
             │  │   "faceId1": "uuid-old",     │
             │  │   "faceId2": "uuid-new"      │
             │  │ }                            │
             │  │                              │
             │  │ Response: {                  │
             │  │   "isIdentical": true,       │
             │  │   "confidence": 0.89         │
             │  │ }                            │
             │  │                              │
             │  │ Decision:                    │
             │  │ if confidence >= 0.6:        │
             │  │   ✅ verified = true         │
             │  │ else:                        │
             │  │   ❌ verified = false        │
             │  │       throw error            │
             │  │                              │
             │  └──────────────┬───────────────┘
             │                 │
             └─────────────────┴────┐
                                    │
                                    ▼
                         ┌────────────────────┐
                         │ verified = true/   │
                         │ false              │
                         └────────┬───────────┘
                                  │
                                  ▼
┌──────────────────────────────────────────────┐
│  STORE IN FIRESTORE (Step 4)                 │
│                                              │
│  If first time (no profile):                 │
│  ├─ Create new FaceProfile document          │
│  │  ├─ userId                               │
│  │  ├─ faceId (from Azure)                  │
│  │  ├─ faceRectangle                        │
│  │  └─ createdAt                            │
│  │                                          │
│  Create AttendanceRecord:                   │
│  ├─ userId                                  │
│  ├─ date (today)                            │
│  ├─ checkInTime (now)                       │
│  ├─ checkInLocation (GPS coords)            │
│  ├─ checkInPhotoUrl (photo in Storage)      │
│  ├─ checkInVerified (true/false)            │
│  ├─ distanceFromOffice                      │
│  ├─ status ("present", "late", etc.)        │
│  └─ createdAt                               │
│                                              │
│  Upload photo to Firebase Storage:          │
│  ├─ Path: users/{userId}/attendance/        │
│  │         {date}/checkin.jpg               │
│  └─ Return photoUrl to record               │
│                                              │
└────────────┬─────────────────────────────────┘
             │
             ▼
┌──────────────────────────────────────────────┐
│  RETURN TO CUBIT                             │
│                                              │
│  AttendanceRecord object with:               │
│  ├─ checkInTime                             │
│  ├─ checkInVerified ✓                       │
│  ├─ distanceFromOffice: "45m"               │
│  ├─ status: "present"                       │
│  └─ checkInPhotoUrl                         │
│                                              │
└────────────┬─────────────────────────────────┘
             │
             ▼
┌──────────────────────────────────────────────┐
│  EMIT STATE (Cubit)                          │
│                                              │
│  emit(AttendanceState(                       │
│    status: AttendanceStatus.success,         │
│    todayRecord: record,                      │
│    successMessage: "Checked in at 09:15 ✓"  │
│  ))                                          │
│                                              │
└────────────┬─────────────────────────────────┘
             │
             ▼
┌──────────────────────────────────────────────┐
│  UI REBUILDS (BlocBuilder)                   │
│                                              │
│  Shows:                                      │
│  ├─ "Checked in at 09:15"                   │
│  ├─ ✓ Face verified badge                   │
│  ├─ Distance: "45m"                         │
│  ├─ Status: "Within Office" (green)         │
│  └─ Check Out button now enabled            │
│                                              │
└──────────────────────────────────────────────┘
```

---

## Error Handling Flow

```
ANY ERROR IN ABOVE FLOW
            │
            ▼
┌──────────────────────────────────────────────┐
│  catch(e) in AttendanceService               │
│                                              │
│  if (e is AzureFaceException)                │
│  └─ throw AppException(                      │
│       message: e.message,  ← user-friendly   │
│       code: e.code,                          │
│       originalException: e                   │
│     )                                        │
│  else if (e is other)                       │
│  └─ throw AppException(...)                 │
│                                              │
└────────────┬─────────────────────────────────┘
             │
             ▼
┌──────────────────────────────────────────────┐
│  catch(e) in AttendanceCubit                 │
│                                              │
│  emit(AttendanceState(                       │
│    status: AttendanceStatus.error,           │
│    errorMessage: e.toString()  ← Show user   │
│  ))                                          │
│                                              │
└────────────┬─────────────────────────────────┘
             │
             ▼
┌──────────────────────────────────────────────┐
│  BlocListener detects errorMessage           │
│                                              │
│  Shows SnackBar:                             │
│  "❌ No face detected"                       │
│  or                                          │
│  "❌ You are outside office"                 │
│  or                                          │
│  "❌ Face quality too low"                   │
│                                              │
└──────────────────────────────────────────────┘
```

---

## Key Components & Dependencies

```
┌─────────────────────────────────────────────────────────┐
│                  CONSTANTS                              │
│  lib/core/config/constants.dart                         │
│                                                         │
│  azureFaceApiKey: "YOUR_KEY"                            │
│  azureFaceApiEndpoint: "https://region.../face/..."    │
│  azureFaceApiVersion: "2023-02-01-preview"             │
│  officeLatitude: 30.0507                                │
│  officeLongitude: 31.2489                               │
│  officeRadiusMeters: 100.0                              │
│                                                         │
└─────────────────────────────────────────────────────────┘

                         │
        ┌────────────────┼────────────────┐
        │                │                │
        ▼                ▼                ▼

┌──────────────────┐ ┌──────────────────┐ ┌──────────────────┐
│  AzureFaceApi    │ │  Geolocator      │ │  AttendanceServ. │
│                  │ │                  │ │                  │
│  ├─ detectFaces  │ │ ├─ getCurrentPos │ │├─ checkIn()      │
│  ├─ verifyFaces  │ │ ├─ getPosition   │ │├─ checkOut()     │
│  └─ findSimilar  │ │ │   Stream()     │ │├─ verifyFace()   │
│                  │ │ └─ distance()    │ │└─ createProfile()│
│  HTTP calls to   │ │                  │ │                  │
│  Azure           │ │  GPS location    │ │Firebase + Azure  │
│                  │ │  tracking        │ │orchestration     │
└──────────────────┘ └──────────────────┘ └──────────────────┘

                         │
        ┌────────────────┴────────────────┐
        │                                 │
        ▼                                 ▼

┌──────────────────┐              ┌──────────────────┐
│  AttendanceCubit │              │  AttendanceTab   │
│                  │              │  + CameraScreen  │
│ ├─ checkIn()     │    emit()    │                  │
│ ├─ checkOut()    │◄─────────────│ ├─ listen()      │
│ └─ locMonitor    │              │ └─ rebuild()     │
│                  │              │                  │
│  State mgmt      │              │  UI Layer        │
└──────────────────┘              └──────────────────┘
```

---

## Environmental Setup (Before Running)

```
Phone/Device Setup:
┌────────────────────────────┐
│ ✅ REQUIRED                │
│ ├─ Camera enabled          │
│ ├─ GPS/Location ON         │
│ ├─ Internet connection     │
│ ├─ Permissions granted     │
│ │  ├─ Camera permission    │
│ │  └─ Location permission  │
│ └─ At office location      │
│    (30.0507, 31.2489)      │
│                            │
└────────────────────────────┘

App Configuration:
┌────────────────────────────┐
│ ✅ REQUIRED                │
│ ├─ API Key in constants    │
│ ├─ Endpoint in constants   │
│ ├─ Permissions in manifest │
│ ├─ Permissions in Info.plist
│ └─ Dependencies resolved   │
│                            │
└────────────────────────────┘

Azure Account:
┌────────────────────────────┐
│ ✅ REQUIRED                │
│ ├─ Face API resource       │
│ ├─ API Key generated       │
│ ├─ Endpoint available      │
│ └─ Active subscription     │
│                            │
└────────────────────────────┘
```

---

**This diagram shows the complete flow from UI to Azure and back!**
