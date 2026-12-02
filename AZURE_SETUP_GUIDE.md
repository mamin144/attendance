# 🔧 Azure Face API Setup & Integration Guide

## Phase 1: Create Azure Account & Face API Resource

### Step 1.1: Create/Login to Azure Account
1. Go to [https://portal.azure.com](https://portal.azure.com)
2. Sign in with Microsoft account (create one if needed)
3. You'll see the Azure Portal dashboard

### Step 1.2: Create Cognitive Services Resource

1. Click **"+ Create a resource"** (top-left corner)
2. Search for **"Face"**
3. Select **"Face"** from results (by Microsoft)
4. Click **"Create"**

### Step 1.3: Configure Face Resource

Fill in the form:
```
Project details:
├─ Subscription: [Select your subscription]
└─ Resource group: [Create new or select existing]
   Example: "attendance-rg"

Instance details:
├─ Region: [Select closest to users]
│  Options: West Europe, East US, Southeast Asia, etc.
│  Recommendation: Europe (West Europe) for better latency
├─ Name: attendance-face-api
│  ⚠️ Must be unique globally
└─ Pricing tier: Free (F0) or Standard (S0)
   - Free: 20 API calls/minute, 30K/month
   - Standard: 1000 API calls/minute

✅ Review + Create
```

### Step 1.4: Wait for Deployment
- Click **"Go to resource"** once deployment completes
- You'll see your Face API resource

---

## Phase 2: Get API Credentials

### Step 2.1: Find API Key

1. In your Face API resource, click **"Keys and Endpoint"** (left sidebar)
2. You'll see:
   ```
   Key 1: ****-****-****-****  (copy this)
   Key 2: ****-****-****-****  (backup)
   ```
3. **Copy "Key 1"** and save it somewhere safe

### Step 2.2: Find Endpoint

In the same "Keys and Endpoint" page, you'll see:
```
Endpoint: https://REGION.face.cognitive.microsoft.com/
Example: https://westeurope.face.cognitive.microsoft.com/
```

**Copy the full endpoint URL**

### Step 2.3: Store Credentials Safely

```
API Key:      [Your Key 1 from step 2.1]
Endpoint:     [Your Endpoint from step 2.2]
Region:       [westeurope, eastus, etc.]
```

⚠️ **NEVER commit these to git** - Use environment variables instead

---

## Phase 3: Integrate with Flutter App

### Step 3.1: Add Credentials to Constants

**File: `lib/core/config/constants.dart`**

```dart
// Azure Face API Configuration
static const String azureFaceApiKey = 'YOUR_API_KEY_HERE';
static const String azureFaceApiEndpoint = 'https://westeurope.face.cognitive.microsoft.com/';
static const String azureFaceApiVersion = '2023-02-01-preview';
```

**Replace:**
- `YOUR_API_KEY_HERE` → Your Key 1 from Azure
- `westeurope` → Your region (if different)

---

## Phase 4: Configure Platform Permissions

### Step 4.1: Android Permissions

**File: `android/app/src/main/AndroidManifest.xml`**

Add these permissions inside `<manifest>` tag (before `<application>`):

```xml
<uses-permission android:name="android.permission.CAMERA" />
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
<uses-permission android:name="android.permission.INTERNET" />
```

**Example with context:**
```xml
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="com.example.attendance">

    <!-- Add these permissions -->
    <uses-permission android:name="android.permission.CAMERA" />
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
    <uses-permission android:name="android.permission.INTERNET" />

    <application
        android:label="@string/app_name"
        android:icon="@mipmap/ic_launcher">
        ...
    </application>
</manifest>
```

### Step 4.2: iOS Permissions

**File: `ios/Runner/Info.plist`**

Add these keys:

```xml
<dict>
    ...existing keys...

    <!-- Camera permission -->
    <key>NSCameraUsageDescription</key>
    <string>We need camera access to verify your face for attendance check-in/out</string>

    <!-- Location permissions -->
    <key>NSLocationWhenInUseUsageDescription</key>
    <string>We need your location to verify you are at the office for attendance</string>

    <key>NSLocationAlwaysAndWhenInUseUsageDescription</key>
    <string>We need your location to verify you are at the office for attendance</string>

    ...rest of keys...
</dict>
```

### Step 4.3: iOS Camera Entitlements

**File: `ios/Runner/Runner.entitlements`**

Create this file if it doesn't exist:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.developer.camera.on-device-processing</key>
    <true/>
</dict>
</plist>
```

---

## Phase 5: Test the Integration

### Step 5.1: Build & Run

```bash
# Get latest dependencies
flutter pub get

# Clean build
flutter clean

# Run on device (not emulator - needs camera & GPS)
flutter run
```

### Step 5.2: Test Attendance Check-In

1. **Open app** and navigate to **Attendance tab**
2. Ensure you're **within 100m of office** (30.0507, 31.2489)
3. Tap **"Check In"** button
4. **CameraScreen opens**:
   - Position face in center frame
   - Ensure good lighting
   - Click **capture button**
5. **Face detection happens**:
   - Google ML Kit detects face locally
   - Returns face ID
6. **Azure verification**:
   - Sends photo to Azure Face API
   - Creates/verifies face profile
   - Returns confidence score
7. **Result**:
   - ✅ Success: "Checked in at 09:15" with face badge
   - ❌ Error: Shows error message

### Step 5.3: Verify Logs

Check Flutter console for debug info:

```bash
# If you see errors like:
I/flutter (12345): Azure Face API: Detecting face...
I/flutter (12345): Face detected, ID: 12abc...
I/flutter (12345): Verification: confidence 0.89

# Success indicators:
√ Face detected
√ Face ID created
√ Verification passed (confidence > 0.6)
```

---

## Phase 6: Production Checklist

### ☑️ Security Best Practices

#### ❌ DON'T DO THIS:
```dart
// ❌ Never commit API keys to git
static const String azureFaceApiKey = 'YOUR_REAL_KEY';
```

#### ✅ USE ENVIRONMENT VARIABLES INSTEAD:

**Option A: Flutter Environment Files**

Create `lib/config/env.dart`:
```dart
const String azureFaceApiKey = String.fromEnvironment(
  'AZURE_FACE_API_KEY',
  defaultValue: 'PLACEHOLDER_KEY_DO_NOT_USE',
);

const String azureFaceApiEndpoint = String.fromEnvironment(
  'AZURE_FACE_API_ENDPOINT',
  defaultValue: 'PLACEHOLDER_ENDPOINT',
);
```

Run with:
```bash
flutter run \
  --dart-define=AZURE_FACE_API_KEY=YOUR_KEY \
  --dart-define=AZURE_FACE_API_ENDPOINT=YOUR_ENDPOINT
```

**Option B: Firebase Remote Config** (Recommended for production)

1. Go to Firebase Console
2. Create Remote Config with:
   ```
   azure_face_api_key: YOUR_KEY
   azure_face_api_endpoint: YOUR_ENDPOINT
   ```
3. Load in app:
   ```dart
   final remoteConfig = FirebaseRemoteConfig.instance;
   final apiKey = remoteConfig.getString('azure_face_api_key');
   ```

### ☑️ Error Handling Already Implemented

The following errors are handled automatically:

```dart
✅ No face detected
   Message: "No face detected. Try again with better lighting."

✅ Poor image quality
   Message: "Face quality too low. Better lighting needed."

✅ Invalid credentials
   Message: "Azure API configuration error"

✅ Network timeout
   Message: "Face detection timed out. Try again."

✅ Face verification failed
   Message: "Face does not match stored profile"

✅ Location outside radius
   Message: "You are outside office radius (50m away)"
```

### ☑️ Testing Matrix

| Scenario | Action | Expected | Status |
|----------|--------|----------|--------|
| First check-in | Tap Check In → Capture photo | Creates face profile + record | ✅ |
| Same day check-out | Tap Check Out → Capture photo | Verifies face + updates record | ✅ |
| Poor lighting | Capture blurry photo | Error: "Face quality too low" | ✅ |
| No face in photo | Capture empty background | Error: "No face detected" | ✅ |
| Outside office | 200m away, tap Check In | Warning: "Outside office" | ✅ |
| Bad credentials | Wrong API key | Error: "Azure config error" | ✅ |

---

## Phase 7: API Pricing & Limits

### Azure Face API Pricing

**Free Tier (F0):**
- Cost: $0/month
- Calls/min: 20
- Calls/month: 30,000
- ✅ Good for: Development & testing
- ❌ Limit: 1 resource per subscription

**Standard Tier (S0):**
- Cost: $1 per 1,000 transactions
- Calls/min: 1,000
- ✅ Good for: Production use
- Features: Unlimited resources

**Recommendation for Attendance:**
- Start with **Free tier** (F0) for development
- Upgrade to **Standard** (S0) for production (cheap!)

### Estimate Monthly Cost

```
Scenario: 100 employees, 2 check-ins/day, 240 work days/year

Monthly transactions:
  = 100 employees × 2 check-ins × 20 work days
  = 4,000 transactions/month

Standard tier (S0) cost:
  = 4,000 × ($1 / 1,000)
  = $4/month

✅ Very affordable!
```

---

## Phase 8: Troubleshooting

### Issue 1: Face Not Detected

**Symptoms:** "No face detected" error

**Solutions:**
1. ✅ Improve lighting (face must be well-lit)
2. ✅ Position face centered in frame
3. ✅ Remove glasses/sunglasses
4. ✅ Keep face still for 2-3 seconds
5. ✅ Try different angle

### Issue 2: Face Verification Failed

**Symptoms:** "Face does not match profile"

**Solutions:**
1. ✅ Check-in photo different from stored profile
2. ✅ Lighting was different
3. ✅ Face partially obscured
4. ✅ Confidence score too low (< 0.6)

**Debug: Check console logs:**
```dart
I/flutter: Face verification response
I/flutter: Confidence score: 0.65 (threshold: 0.60)
```

### Issue 3: API Key Invalid

**Symptoms:** "Invalid Azure credentials"

**Solutions:**
1. ✅ Copy API key exactly (no spaces)
2. ✅ Copy endpoint correctly:
   - `https://westeurope.face.cognitive.microsoft.com/` ✅
   - `https://westeurope.face.cognitive.microsoft.com` ❌ (missing slash)
3. ✅ Check region matches endpoint

### Issue 4: Location Not Detected

**Symptoms:** Distance always showing "--"

**Solutions:**
1. ✅ Grant location permissions on device
2. ✅ Enable GPS on device
3. ✅ Run on physical phone (emulator doesn't have GPS)
4. ✅ Wait 10-20 seconds for GPS lock

### Issue 5: Timeout Errors

**Symptoms:** "Face detection timed out"

**Solutions:**
1. ✅ Check internet connection
2. ✅ Check Azure region is responsive
3. ✅ Image file size < 4MB
4. ✅ Try again (might be temporary)

---

## Phase 9: Monitor & Analytics

### Enable Logging

**File: `lib/core/utils/app_exceptions.dart`**

Add logging when Face API called:

```dart
void _logFaceApiCall(String method, Map<String, dynamic> response) {
  print('🔍 Face API: $method');
  print('📊 Result: ${response['faceId']}');
  print('✅ Confidence: ${response['confidence']}');
}
```

### Track API Usage

In Firebase Firestore, create `analytics/face_api_usage`:

```dart
{
  'date': '2024-01-15',
  'successful_detections': 45,
  'failed_detections': 3,
  'avg_confidence': 0.87,
  'verification_pass_rate': 0.98,
}
```

---

## Quick Reference Checklist

### ✅ Pre-Flight Checklist

- [ ] Azure Face API resource created
- [ ] API Key copied: `___________________`
- [ ] Endpoint copied: `https://________________.cognitive.microsoft.com/`
- [ ] Constants.dart updated with credentials
- [ ] Android permissions added to AndroidManifest.xml
- [ ] iOS permissions added to Info.plist
- [ ] iOS entitlements file created
- [ ] Dependencies resolved: `flutter pub get`
- [ ] App cleaned: `flutter clean`
- [ ] Permissions granted on test device
- [ ] GPS enabled on test device
- [ ] Within 100m of office location

### 🚀 Deployment Checklist

- [ ] API key moved to environment variables
- [ ] Error messages user-friendly
- [ ] Logging configured
- [ ] Test on multiple devices
- [ ] Test on both Android & iOS
- [ ] Network timeout handling works
- [ ] Offline mode graceful
- [ ] Upgrade to Standard (S0) tier if needed

---

## Support & Resources

### Azure Documentation
- [Face API Docs](https://learn.microsoft.com/en-us/azure/ai-services/computer-vision/overview-identity)
- [Face API REST API](https://learn.microsoft.com/en-us/rest/api/face)
- [Face API Pricing](https://azure.microsoft.com/en-us/pricing/details/cognitive-services/face-api/)

### Flutter Packages Used
- `camera: ^0.10.0` - Camera access
- `geolocator: ^9.0.0` - GPS location
- `google_ml_kit: ^0.16.0` - Local face detection
- `http: ^1.1.0` - HTTP requests to Azure

### Common Issues
- [Azure Face API FAQ](https://learn.microsoft.com/en-us/azure/ai-services/computer-vision/face/face-api-how-to-topics)
- [Flutter Camera Plugin Guide](https://pub.dev/packages/camera)
- [Flutter Geolocator Guide](https://pub.dev/packages/geolocator)

---

## Next Steps

1. **IMMEDIATELY:** Follow Phase 1-2 to get Azure credentials
2. **THEN:** Complete Phase 3-4 to integrate with app
3. **THEN:** Phase 5 to test on device
4. **FINALLY:** Phase 6-9 for production readiness

**Ready to start? Let me know when you have the API Key & Endpoint!**
