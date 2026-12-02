# 🚀 Azure Face API - Quick Start (5 minutes)

## Step 1: Get Credentials (3 min)

```
1. Go to https://portal.azure.com
2. Click "+ Create a resource"
3. Search "Face" → Select "Face"
4. Click "Create"

   Fill form:
   ├─ Subscription: [Your subscription]
   ├─ Resource group: Create new "attendance-rg"
   ├─ Region: West Europe (or closest to you)
   ├─ Name: attendance-face-api
   └─ Pricing: Free (F0) - good for testing

5. Click "Review + Create" → Wait for deployment

6. Click "Go to resource"
7. Click "Keys and Endpoint" in left menu
8. COPY these two things:

   Key 1: ████████-████-████-████-████████████

   Endpoint: https://westeurope.face.cognitive.microsoft.com/
```

---

## Step 2: Add to App (2 min)

**File: `lib/core/config/constants.dart`**

Find this section:
```dart
// Azure Face API Configuration
// TODO: Replace with actual credentials or use environment variables
static const String azureFaceApiKey = 'YOUR_AZURE_API_KEY';
static const String azureFaceApiEndpoint =
    'YOUR_AZURE_ENDPOINT'; // e.g., https://westus.face.cognitive.microsoft.com/
```

Replace with YOUR values:
```dart
// Azure Face API Configuration
static const String azureFaceApiKey = 'xxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx';
static const String azureFaceApiEndpoint = 'https://westeurope.face.cognitive.microsoft.com/';
```

---

## Step 3: Permissions (1 min)

### Android
**File: `android/app/src/main/AndroidManifest.xml`**

Add before `<application>` tag:
```xml
<uses-permission android:name="android.permission.CAMERA" />
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
<uses-permission android:name="android.permission.INTERNET" />
```

### iOS
**File: `ios/Runner/Info.plist`**

Add inside `<dict>` tag:
```xml
<key>NSCameraUsageDescription</key>
<string>We need camera access to verify your face for attendance</string>

<key>NSLocationWhenInUseUsageDescription</key>
<string>We need your location to verify you are at the office</string>

<key>NSLocationAlwaysAndWhenInUseUsageDescription</key>
<string>We need your location to verify you are at the office</string>
```

---

## Step 4: Test (1 min)

```bash
# Clean and rebuild
flutter clean
flutter pub get

# Run on REAL device (not emulator)
# Phone must have: Camera + GPS enabled
flutter run
```

### Test Flow:
1. Open app → Go to Attendance tab
2. Make sure you're **at office** (30.0507, 31.2489)
3. Tap **"Check In"**
4. **Take photo** (good lighting, face centered)
5. Wait for face detection...
6. ✅ Should show "Checked in at 09:15" with ✓ badge

---

## ✅ Verification Checklist

After following all steps, verify:

```
□ Azure resource created successfully
□ API Key obtained
□ Endpoint obtained
□ API Key added to constants.dart
□ Endpoint added to constants.dart
□ Android permissions added
□ iOS permissions added
□ flutter clean executed
□ flutter pub get executed
□ App installed on real device
□ Camera permission granted on device
□ Location permission granted on device
□ GPS enabled on device
□ At office location (within 100m)
□ Test check-in successful
□ Face verified badge showing
```

---

## 🎯 Common Issues & Fixes

### ❌ "No face detected"
✅ **Fix:** Better lighting + face centered

### ❌ "API key invalid"
✅ **Fix:**
- Copy key without spaces
- Check endpoint has trailing slash: `https://region.cognitive.microsoft.com/`

### ❌ "Location not found"
✅ **Fix:**
- Run on real phone (not emulator)
- Enable GPS
- Wait 20 seconds for GPS lock

### ❌ "Timeout error"
✅ **Fix:** Check internet connection & try again

---

## 💡 Pro Tips

1. **Always test on real device** (emulator has no camera/GPS)
2. **Use Free tier (F0)** for development (no cost!)
3. **Take clear photos** - lighting is key
4. **Wait for GPS** - takes 10-20 seconds initially
5. **Keep API key secret** - never commit to git

---

## 📞 Need Help?

| Problem | Where to Check |
|---------|----------------|
| Azure creation | https://portal.azure.com |
| API not working | App console logs: `flutter run` |
| No camera | Grant app permission in Settings |
| No GPS | Enable GPS in Settings |
| Wrong coordinates | Ask office location manager |

---

**Ready?** Follow steps 1-4 above and let me know when you have the API Key! ✨
