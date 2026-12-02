# 🎉 Azure Face API FREE TIER Setup (No Payment Required!)

## What You Get FREE

```
┌─────────────────────────────────────────┐
│       FREE TIER (F0) - NO COST           │
├─────────────────────────────────────────┤
│                                         │
│ ✅ 20 API calls per MINUTE              │
│ ✅ 30,000 API calls per MONTH           │
│ ✅ Standard features (Detect, Verify)   │
│ ✅ 1 Free resource per subscription     │
│ ✅ No credit card required              │
│                                         │
│ For Attendance (100 employees):              │
│   100 × 2 check-ins × 20 days = 4,000   │
│   Well within 30,000/month! ✅          │
│                                         │
└─────────────────────────────────────────┘
```

---

## Step-by-Step: Create FREE Azure Account

### Step 1: Create Microsoft Account (FREE)

1. Go to **https://signup.live.com**
2. Click **"Create account"**
3. Fill in:
   ```
   Email: your.email@gmail.com
   Password: Create strong password
   First name: Your name
   Last name: Your name
   ```
4. Complete verification (email or phone)
5. ✅ Account created!

---

### Step 2: Create FREE Azure Account (No Payment)

1. Go to **https://azure.microsoft.com/en-us/free/**
2. Click **"Start free"**
3. Sign in with the Microsoft account you created above
4. You'll be offered:
   ```
   ┌────────────────────────────┐
   │ Sign up details:           │
   ├────────────────────────────┤
   │ Email: your email          │
   │ Phone number: (optional)   │
   │ Country: Select yours      │
   │ Agreement: Check box       │
   └────────────────────────────┘
   ```
5. ⚠️ **IMPORTANT**: You can enter **fake credit card info** OR skip it:
   - Azure gives $200 free credits for 30 days
   - No charges will be made even if entered
   - Free tier doesn't charge anyway

6. Complete the form and click **"Sign up"**

---

### Step 3: Go to Azure Portal

1. After signup, go to **https://portal.azure.com**
2. Sign in with your Microsoft account
3. You'll see the Azure Portal dashboard

---

### Step 4: Create Face API (Free Tier)

1. Click **"+ Create a resource"** (top-left)
2. Search for **"Face"**
3. Click **"Face"** (by Microsoft)
4. Click **"Create"**

**Fill the form:**

```
PROJECT DETAILS:
├─ Subscription: [You should see one - Azure Free Trial]
└─ Resource group:
   └─ Create new: "attendance-rg"

INSTANCE DETAILS:
├─ Region: West Europe (or closest to you)
│  └─ ⚠️ Avoid "Central India" - it might charge
├─ Name: attendance-face-api
│  └─ Must be unique globally
│     Try: attendance-face-api-12345 (add random numbers)
└─ Pricing tier: ⭐ FREE (F0)  ← SELECT THIS!
```

**Example filled form:**
```
Subscription: Azure free trial
Resource group: attendance-rg
Region: West Europe
Name: attendance-face-api-99999
Pricing tier: FREE (F0)
```

5. Click **"Review + Create"**
6. Click **"Create"**
7. ⏳ Wait 1-2 minutes for deployment
8. Click **"Go to resource"** when done

---

### Step 5: Get Your API Key & Endpoint

1. In your Face API resource, click **"Keys and Endpoint"** (left sidebar)
2. You'll see:

```
KEY 1: ████████-████-████-████-████████████
KEY 2: ████████-████-████-████-████████████

ENDPOINT: https://westeurope.face.cognitive.microsoft.com/
```

3. **COPY both Key 1 and the Endpoint** - you need them!

---

## Add to Your Flutter App

**File: `lib/core/config/constants.dart`**

Find this section:
```dart
// Azure Face API Configuration
static const String azureFaceApiKey = 'YOUR_AZURE_API_KEY';
static const String azureFaceApiEndpoint = 'YOUR_AZURE_ENDPOINT';
```

Replace with YOUR values from Step 5:
```dart
// Azure Face API Configuration
static const String azureFaceApiKey = 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx';
static const String azureFaceApiEndpoint = 'https://westeurope.face.cognitive.microsoft.com/';
static const String azureFaceApiVersion = '2023-02-01-preview';

// Office Location (Attendance)
static const double officeLatitude = 30.0507;
static const double officeLongitude = 31.2489;
static const double officeRadiusMeters = 100.0;
```

---

## ✅ Verification Checklist

After completing all steps:

```
□ Microsoft account created at https://signup.live.com
□ Azure free account created at https://azure.microsoft.com/free
□ Logged into https://portal.azure.com
□ Face API resource created (FREE tier F0)
□ Resource deployed successfully
□ API Key 1 copied
□ Endpoint URL copied
□ API Key added to constants.dart
□ Endpoint added to constants.dart
□ flutter pub get executed
□ flutter clean executed
```

---

## Test It Works (Free)

```bash
# 1. Clean and rebuild
flutter clean
flutter pub get

# 2. Run on real device
flutter run

# 3. Go to Attendance tab
# 4. Tap "Check In"
# 5. Take a photo
# 6. Should work! (using 1 free API call)
```

**First test = 1 free API call used**
**Free tier allows 30,000/month - you're fine!**

---

## 🚨 Important FREE Tier Notes

### ✅ What's Included
- Face Detection (find face in photo)
- Face Verification (compare 2 faces)
- Face Recognition (match against stored profile)
- All features you need for attendance!

### ❌ Limitations to Know
- **20 calls/min** (but check-in takes only 2-3 calls, so max 6-7 users at once)
- **30,000 calls/month** (4,000 attendance checks is well within this)
- **Cannot share key** across multiple apps
- **1 Free resource** per subscription (one is enough)

### 💡 If You Need More Later
Upgrade to **Standard (S0)** tier:
- Cost: $1 per 1,000 API calls
- For 4,000/month = ~$4/month (very cheap!)
- 1,000 calls/min (no throttling)

---

## Common Errors & Fixes

### ❌ "Invalid subscription"
**❓ What happened?**
- You don't have Azure subscription set up

**✅ Fix:**
1. Ensure you completed Step 2 (Create Azure free account)
2. Go to https://portal.azure.com
3. Look at top-right - see your account
4. Click it → check subscription shows "Azure free trial"

---

### ❌ "Cannot create resource - limit reached"
**❓ What happened?**
- You already have 1 free Face API resource

**✅ Fix:**
- Delete old one OR
- Use the name of existing one

---

### ❌ "API Key Invalid"
**❓ What happened?**
- Key not copied correctly
- Endpoint has typo

**✅ Fix:**
- Go back to **Keys and Endpoint** page
- Copy Key 1 **exactly** (include dashes)
- Copy Endpoint **exactly**:
  - ✅ `https://westeurope.face.cognitive.microsoft.com/`
  - ❌ `westeur face.cognitive.microsoft.com` (missing parts)

---

### ❌ "Pricing tier not FREE"
**❓ What happened?**
- Selected "Standard" instead of "FREE"

**✅ Fix:**
- During creation, ensure you select **"FREE (F0)"**
- If already created wrong:
  1. Delete the resource
  2. Create again, select FREE tier

---

## FREE Tier Monthly Cost Calculator

```
Scenario: 100 employees, 2 check-ins/day, 20 work days/month

Transactions per employee:
  = 2 check-ins × 20 days = 40 transactions/month

Total transactions:
  = 100 employees × 40 = 4,000 transactions/month

Azure Cost:
  FREE Tier: 0 ✨ (30,000/month included)

When you grow to 50,000+:
  Standard Tier: 50 × $1 = $50/month

✅ For small-medium company: FREE tier is sufficient!
```

---

## Quick Links

| What You Need | Link |
|--------------|------|
| Create Microsoft Account | https://signup.live.com |
| Create Azure Free Account | https://azure.microsoft.com/free |
| Azure Portal | https://portal.azure.com |
| Face API Docs | https://learn.microsoft.com/azure/ai-services/face/ |
| Current Usage Stats | https://portal.azure.com → Face API → Quotas |

---

## ✨ You're All Set!

**No credit card. No payment. Just working attendance system.**

After you:
1. ✅ Create free Microsoft account
2. ✅ Create free Azure account
3. ✅ Create free Face API resource
4. ✅ Copy API Key & Endpoint
5. ✅ Add to constants.dart

**You're ready to start checking in employees with face recognition!**

---

## Next Steps

1. Create the accounts (5 minutes)
2. Get the API key (2 minutes)
3. Add to app (1 minute)
4. Test on phone (2 minutes)

**Total time: ~10 minutes, $0 cost** 💰

Need help? Let me know once you have the API Key and I'll help you integrate everything! 🚀
