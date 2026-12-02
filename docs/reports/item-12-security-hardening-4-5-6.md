# بند 12 — إصلاح ثغرات (4) ربط المواقع، (5) Update Gate على السيرفر، (6) Overtime

## الحالة
✅ **اتنشر على production في 2026-12-01 الصبح** (التفاصيل في بند 5 تحت "نتيجة القطع"). analyze نضيف، flutter test: 1017 ✅ / 3 ❌ (قدام بند 12). تستات الـ rules: 46 / 46، والأدمن مستثنى في الأوفرتايم، والأوفرتايم ظاهر.

## Skills المستخدمة
- `firebase-security-rules-auditor` — مراجعة الـ rules (Update Bypass / Authority Source / Business Logic / Storage / Type Safety / hasOnly vs ownership).
- `firestore-rules-creation` — Validator pattern، State transitions، Permission-field lockdown، حدود الأطوال.
- `firebase-firestore` + `firebase-auth-basics` (security_rules) — أنماط الـ client والـ auth في الـ rules.
- `firebase-basics` — إعداد الـ emulator لتشغيل اختبارات الـ rules.
- `firebase-remote-config-basics` — اتراجعت كبديل لـ `system/app_version`؛ **مش مستخدمة**: Remote Config مينفعش يتقري من الـ rules، فالـ floor لازم يفضل في Firestore.
- باقي الـ skills (`ai-logic`, `analytics`, `app-hosting`, `crashlytics`, `data-connect`, `hosting`, `extension-to-functions`, `xcode`) مالهاش علاقة بالبنود دي.

> ملاحظة: فولدرات `.claude/skills/*` فاضية على الديسك (غالبًا links)؛ النسخ الفعلية في `.agents/skills/` واتقرت من هناك.

---

## بند 4 — `assignedSiteIds`

### المشكلة
1. الأدمن مكانش يقدر يحدد sites في production: `validUserCreate` و`adminUserUpdateOk` مفيهمش `assignedSiteIds` في الـ `hasOnly` → PERMISSION_DENIED (التستات كانت بتعدي لأنها على `FakeAuthService`).
2. الموظف كان يقدر يمسح الربط بنفسه (= "أي مكان")، لأن الحقل مش في `touchesProtectedUserFields`.
3. (اكتشاف إضافي) `firstBindingAllowed` كانت بتسمح بأي حقول تانية جنب الـ binding — يعني أول ربط جهاز كان ممكن يعدل `assignedSiteIds` / `employeeId` / `email`.

### الحل (`firestore.rules`)
- `assignedSiteIds` اتضاف لـ `validUserCreate` و`adminUserUpdateOk` + `validAssignedSiteIds()` (list، ≤ 50 عنصر).
- اتضاف لـ `touchesProtectedUserFields` → الموظف مايقدرش يلمسه.
- `firstBindingAllowed` بقت تسمح **بالـ 3 حقول بتوع الربط بس** (`boundDeviceId/Label/At`) — ودا بالظبط اللي الـ client بيبعته في `verifyOrBindDevice`.

---

## بند 5 — الـ Update Gate بقى له أسنان على السيرفر

### المشكلة
- الـ gate كان client-only: أي build قديم أو متعدل بيكتب حضور عادي.
- مسار الـ 426 / `APP_UPDATE_REQUIRED` ميت (Firestore بيرجع `permission-denied` بس).
- `system/{docId}` كان `write: if isSignedIn()` → أي موظف يقفل الكل أو يغير `updateUrl` لـ APK غريب.

### الحل
**Rules**
- `system/app_version`: كتابة **للأدمن بس**. باقي `system/*` (زي `ticketCounter` اللي بيكتبه أي حد بيعمل ticket) زي ما هو.
- `clientBuildOk(field)`: كل كتابة حضور من موظف لازم تحمل رقم الـ build ≥ `system/app_version.minimumBuild`.
  - check-in (أونلاين + أوفلاين): `checkInClientBuild`.
  - check-out (أونلاين + أوفلاين): `checkOutClientBuild` (حقل منفصل عشان قيمة الـ check-in القديمة متتحسبش).
  - مفيش document / مفيش `minimumBuild` / `forceUpdate: false` → مفيش floor.
  - الأدمن معفي (نفس استثناء `requesterIsBound`)، ومسار موافقة المراجعة مش متأثر.

**App**
- `lib/core/update/client_build.dart` (جديد): رقم الـ build من `PackageInfo` مرة واحدة في `main()`، fallback لـ `AppConstants.appBuildNumber`.
- `attendance_service.dart` + `attendance_tx_store.dart`: الـ stamp اتضاف لكل write maps (`checkOutWriteKeys` اتحدثت بنفس ترتيب الـ rules).
- `AppUpdateSignal.requestRecheck()`: لما السيرفر يرفض كتابة (`permission-denied`) الـ gate يعيد قراية الـ policy **ويقفل بس لو الـ policy فعلًا بتقول كدا** — فرفض بسبب الساعة مثلًا مش هيقفل حد.

### ⚠️ حدود لازم تعرفها
- `clientBuild` قيمة **الـ client بيبعتها**: بتجبر الـ builds الأصلية القديمة تتحدث، لكن تطبيق متعدل يقدر يبعت أي رقم. القفل الحقيقي ضد التلاعب = **App Check enforcement** (موجود في الكود ومش مفعل في الـ console).
- الـ rules بتقرا `minimumBuild` (رقم) و`forceUpdate` (bool) **بالأسامي دي بالظبط**؛ الـ parser في الـ app بيقبل أسامي تانية (snake_case / strings) لكن الـ rules لأ.
- حدث أوفلاين اترفض بسبب الـ floor والساعة مظبوطة بيروح `needs_review` (الدليل محفوظ والأدمن يقدر يوافق).

### 🚦 ترتيب النشر (مهم — غلطه يقفل الموظفين)
1. ارفع `pubspec.yaml` لـ `1.0.3+4` و`AppConstants.appBuildNumber = 4`، ووزّع الـ build.
2. استنى لحد ما الموظفين يحدّثوا.
3. اعمل `system/app_version` = `{ minimumBuild: 4, forceUpdate: true, updateUrl: ... }`.
4. **بعد كدا** انشر الـ rules.

> لو اتنشرت الـ rules ولسه `minimumBuild` ≥ 1 والموظفين على build قديم (من غير stamp) → حضورهم هيترفض.

---

### ⛔ تحديث 2026-11-30: ترتيب النشر اللي فوق **مايشتغلش** مع الـ rules الحالية في production
اتقرا من production (قراية بس، من غير أي تعديل):
- `system/app_version` = `{ minimumBuild: 3, forceUpdate: true, latestBuild: 3, ... }`
- الـ rules المنشورة (2026-11-16) = `firestore.rules.backup-20261130`. الاختلاف الوحيد تعليق في أول الملف.

النتيجة: فيه **deadlock**، وكل ترتيب منهم بيقفل الموظفين:
| الترتيب | اللي هيحصل |
|---|---|
| build 4 الأول وبعدين الـ rules (ترتيب الريبورت) | الـ rules الحالية فيها `attendanceUpdateOk` و`attendanceOfflineUpdateOk` بـ `hasOnly([...])` من غير `checkOutClientBuild`، فـ **كل check-out من build 4 هيترفض** |
| الـ rules الأول | build 3 مش بيبعت stamp (يعني 0)، و`minimumBuild: 3` و`forceUpdate: true`، فـ **كل حضور build 3 هيترفض** |

~~الحل المقترح كان `serverMinimumBuild`~~ واتلغى بقرار القطع (تحت).

### ✅ القرار (2026-11-30): قطع مرة واحدة بكرا الصبح — من غير `serverMinimumBuild`
الهدف إن النسخ القديمة تتقطع وتجبر الموظفين يحدّثوا. فمش محتاجين انتقال هادي:
- **build 1** (`1.0.0+1`، أغلب الموظفين): **مفيهوش update gate خالص**، فالـ rules الجديدة هي اللي هتقطعه، لأنه مش بيبعت stamp. هيطلعله **"Check-in/Check-out failed. You don't have permission to do this. If you need access, ask your admin."**. الرسالة دي جوه كود build 1 ومقدرش أغيرها: build 1 بيعرض تاب الحضور بس (`fullWorkspace = false`)، ومفيهوش feed ولا إشعارات ولا أي نص بيتقري من السيرفر. **فالتوضيح لازم يوصل من برا التطبيق** (إيميل App Distribution + واتساب).
- **build 3**: الـ gate بتاعه هيقفل التطبيق بشاشة "التحديث إجباري" فيها لينك build 4، أول ما يفتح أو يرجع للتطبيق.
- **build 4 وأحدث**: لو كتابة اترفضت بسبب الـ floor، الـ gate بيعيد قراية الـ policy ويقفل بشاشة التحديث (`AppUpdateSignal.requestRecheck`). يعني المرة الجاية الرسالة هتبقى واضحة.
- الـ rules بتقطع **الحضور والانصراف بس**. لكن build 1 أصلًا مفيهوش غير تاب الحضور.

### ✅ نتيجة القطع (2026-12-01، بتوقيت مصر)
| الخطوة | الوقت (UTC) | النتيجة |
|---|---|---|
| App Distribution | ~08:24 | إصدار `1.0.3 (4)` رقم `21sjn9of9oh60` اتوزع على جروب `attendance`. SHA-256 بتاع الملف `e90461268254c5d6c8bea3954bb99b490225292d3da3f59a5bdcde849b564a57` |
| Hosting | ~08:25 | `attendance-c4f81.web.app/version.json` → 1.0.3 / build 4 |
| `system/app_version` | 08:25:48 | `minimumBuild: 4`، `latestBuild: 4`، `1.0.3`، `forceUpdate: true`، `updateUrl` → `.../releases/21sjn9of9oh60` |
| Rules | 08:26:09 | ruleset `d033d7ad-fd6f-4286-8c7a-2975dbfb42bb`، واتأكدت إنه مطابق لـ `firestore.rules` في commit `5966723` |

اللوجز: `build/checks/cutover-*.log`. التجربة على موبايل حقيقي (check-in/check-out من build 4، وشاشة التحديث على build 3) لسه محتاجة تتعمل من موبايل.

### 📋 خطوات القطع (اتنفذت 2026-12-01)
0. ابعت رسالة الواتساب اللي تحت للموظفين (إنت). وبلّغ الأدمنز إن أي حد يقول "You don't have permission" يبقى محتاج يحدّث.
1. `firebase appdistribution:distribute build/app/outputs/flutter-apk/app-release.apk --app <ANDROID_FIREBASE_APP_ID> --groups attendance --release-notes "<الملاحظات>"`. ده بيبعت إيميل للـ 32 موظف، وبناخد لينك الإصدار منه.
2. `firebase deploy --only hosting` (الـ PWA تبقى build 4).
3. تعديل `system/app_version`: `minimumBuild: 4`، `latestBuild: 4`، `minimumVersion/latestVersion: "1.0.3"`، `forceUpdate: true`، `updateUrl: <لينك الإصدار الجديد>`، `releaseNotes`.
4. `firebase deploy --only firestore:rules`.
5. تجربة سريعة: check-in وcheck-out من build 4، والتأكد إن build 3 بيطلعله شاشة التحديث.
- الـ Rollback: `firestore.rules.backup-20261130`، وبعدها `firebase deploy --only firestore:rules`، ونرجّع `minimumBuild: 3`.

**ملاحظات الإصدار:** «v1.0.3 — تحديث إجباري: تحسينات أمان في الحضور والانصراف، وإضافة الأوفرتايم. النسخ القديمة مش هتقدر تسجل حضور أو انصراف.»

**رسالة الواتساب (جاهزة):**
> السلام عليكم، من النهارده لازم كل الموظفين يحدّثوا تطبيق الحضور للنسخة 1.0.3.
> النسخة القديمة مش هتقبل تسجيل حضور أو انصراف، وهتطلعلك رسالة "You don't have permission".
> التحديث: افتح إيميل Firebase App Distribution اللي وصلك (أو اللينك ده: …) ونزّل النسخة الجديدة. مستخدمين الآيفون: افتحوا التطبيق من الشاشة الرئيسية وهيتحدث لوحده.
> لو حد عمل حضور على النسخة القديمة ومعرفش يعمل انصراف، يحدّث ويكلم الأدمن.

### تعديلات 2026-11-30 (بعد القرار)
- **الأدمن (والـ CEO) مستثنيين** من منع الموافقة على الأوفرتايم بتاعهم. المدير لسه ممنوع. تستات الـ rules بقت **46 / 46**.
- **صفحة الأوفرتايم ظاهرة** (`FeatureFlags.overtime = true`). زراير الموافقة/الرفض بقت بتظهر بس لما الـ rules تسمح (`OvertimeCubit.canReviewSession`)، بعد ما كان المدير بيشوف زراير على كل الأقسام وعلى طلبه هو، وكانت بتفشل. اتأكدت كمان إن الـ payloads بتاعة البداية والنهاية والمراجعة مطابقة للـ rules. اتضاف تست `test/overtime/overtime_review_permission_test.dart`.
- `flutter test`: **1017 عدّى / 3 وقعوا** (نفس تستات chat/feed القديمة).

### 🔒 عوائق التوزيع (اتحلت: المفتاح اتنقل)
- مفتاح التوقيع `C:\Users\PC-01\attendance-keystore\attendance-release.jks` مش على الجهاز ده (`key.properties` بيشاور على جهاز PC-01). من غيره الـ APK مش هيتسطب كتحديث.
- الـ PWA (`attendance-c4f81.web.app`) آخر نشر ليها كان 2026-11-16 على build 3، فلازم build 4 تتنشر على Hosting كمان، مش APK بس.
- ملاحظة للبيئة: الجهاز ده فيه برنامج بيعترض TLS. Node محتاج `NODE_OPTIONS=--use-system-ca`، وJava/Gradle محتاج `JAVA_TOOL_OPTIONS=-Djavax.net.ssl.trustStoreType=Windows-ROOT`، والـ PowerShell محتاج `firebase.cmd` بدل `firebase`.

### 📦 Build 4 (اتوزع 2026-12-01)
- APK: `build/app/outputs/flutter-apk/app-release.apk`، `com.example.attendance`، versionCode **4** / 1.0.3، موقّع v2 بـ `CN=Attendance Attendance, O=EL Attendance Group`
  - SHA-256 بتاع شهادة التوقيع: `57f1e6718479f8070a9b440b786e7d39541209fe9e8294211d5bed1c64410796`
- Web/PWA: `build/web` (`version.json` → 1.0.3 / build 4)
- المفتاح اتنقل لـ `attendance-keystore/` جوه المشروع (متغطي بـ `.gitignore`)، و`android/key.properties` بقى يشاور عليه.
- اتوزع واتنشرت الـ rules معاه في نفس الدقايق (شوف "نتيجة القطع").

---

## بند 6 — `overtime_sessions`

### المشكلة
صاحب الطلب كان يقدر يعدل أي حقل ما عدا `userId` → `status: approved` بنفسه، أو يزود الساعات بعد التقديم.

### الحل — State machine صريح
| الخطوة | مين | المسموح |
|---|---|---|
| إنشاء | الموظف | `in_progress` بس، `hours == 0`، `startTime/createdAt == request.time`، `department` = قسمه الحقيقي، schema محدد + حدود أطوال |
| إنهاء | صاحب الطلب | `in_progress → pending`، حقول النهاية بس، `endTime == request.time`، `hours` ≤ الوقت الفعلي من بداية السيرفر + 15 دقيقة |
| قرار | أدمن / مدير نفس القسم | `pending → approved/rejected` مرة واحدة، حقول القرار بس، `reviewedBy == نفسه`، `reviewedAt == request.time` |
| — | المدير / الموظف | **ممنوع يقرر في طلبه هو** (الأدمن والـ CEO مستثنيين) |

> ✅ اتحسم 2026-11-30: الأدمن مستثنى، والمدير لسه ممنوع يقرر في طلبه.

---

## الاختبارات
- `test/rules/firestore_rules_hardening.test.mjs` — **44 اختبار emulator** (بنود 4/5/6 + regressions: presence، أول ربط، ticketCounter، بداية/نهاية الأوفرتايم).
  ```
  cd test/rules
  npm install
  npm test
  ```
- `test/update/app_update_recheck_test.dart` — recheck signal + gate + الـ stamps + parity مع نص الـ rules.
- `test/attendance/clock_integrity_test.dart` — اتحدث بالمفتاح الجديد `checkOutClientBuild`.
### النتايج الفعلية (2026-11-30) — اللوجز في `build/checks/`
| الخطوة | النتيجة |
|---|---|
| `dart analyze lib test` | ✅ **0 errors** — 10 warnings (unused imports/vars، ولا واحد في ملفات بند 12) + infos |
| `flutter test` (كله) | **1012 عدّى / 3 وقعوا** |
| — `test/update/` | ✅ 102 / 102 |
| — `test/attendance/` | ✅ 595 / 595 |
| — `test/auth/` | ✅ 106 / 106 |
| `test/rules` → `npm install` | ✅ |
| `test/rules` → `npm test` (Firestore emulator، مشروع `demo-attendance-rules`) | ✅ **44 / 44 عدّوا، 0 وقع** — 4 suites، ~4.5 ثانية. ماحتاجش أي تعديل في الـ rules ولا في التستات |

**اللي اتصلح (تستات بس، من غير أي تغيير في سلوك الأمان):**
- `test/sites/sites_cubit_test.dart`: الـ `FakeSiteService` مكانش متحدث بعد إضافة `zoneType`/`polygon` → compile error (وكان بيوقع `admin_sites_view_test` معاه).
- `offline_login_view_test`, `tracking_view_test`, `login_branding_test`, `admin_sites_view_test`: الـ `MaterialApp` في التست مكانش فيه `localizationsDelegates` بعد الترجمة → `AppLocalizations.of(context)!` بيرجع null. اتضاف بنفس شكل التستات اللي شغالة.
- نصوص الـ login في التستات اتحدثت للنصوص الحالية: `Email address`، `Enter your password`، واسم الشركة `Attendance`.
- اتأكدت إن كل الفشل دا **كان موجود قبل بند 12**: نفس الملفات على `HEAD` نضيف وقع فيها نفس الـ 31 تست.

**الـ 3 اللي لسه بيقعوا (قدام بند 12، ومالهمش علاقة بيه):**
- `chat_scenarios_test` — reply: التست بيتوقع `'nahla'` والـ sender متسجل باسم `'Nahla'` (غلط في التست).
- `chat_scenarios_test` — reactions: التوجل التاني مش بيشيل الـ reaction تحت `fake_cloud_firestore`.
- `feed_scenarios_test` — like: التوجل التاني على نسخة الـ post القديمة بيعمل `arrayUnion` تاني بدل remove.

### البيئة اللي اتشغلت عليها تستات الـ rules
- `firebase-tools@14.27.0` (global). نسخة 15 بتطلب Java 21، فاتستخدمت 14 عشان تشتغل مع JDK 17.
- JDK 17: `C:\jdk-17\jdk-17.0.20.1+1`. لازم `JAVA_HOME` يشاور عليه (أو يبقى في الـ PATH) قبل `npm test` أو `tool\run_checks.bat`.
- الـ emulator اشتغل على مشروع demo، ومفيش أي اتصال بـ Firestore الحقيقي.

## الملفات
- `firestore.rules` (+ نسخة احتياطية `firestore.rules.backup-20261130`)
- `lib/core/update/client_build.dart` (جديد), `app_update_manager.dart`, `app_update_gate.dart`
- `lib/core/config/constants.dart`, `lib/main.dart`
- `lib/features/attendance/service/attendance_service.dart`
- `lib/features/attendance/offline/attendance_tx_store.dart`, `offline_sync.dart`
- `test/update/app_update_recheck_test.dart` (جديد), `test/attendance/clock_integrity_test.dart`
- `test/rules/` (جديد)
- تستات اتصلحت: `test/sites/sites_cubit_test.dart`, `test/sites/admin_sites_view_test.dart`, `test/attendance/offline/offline_login_view_test.dart`, `test/attendance/tracking/tracking_view_test.dart`, `test/branding/login_branding_test.dart`, `test/branding/release_identity_test.dart`

## Build 5 (1.0.4+5) — أول نسخة بـ Shorebird (2026-12-01)

- **ليه:** عشان التصليحات الجاية (كود Dart) تنزل لوحدها من غير APK. build 5 هو آخر APK يتحمّل بالإيد.
- **فيه:** فحص الـ mock location في الأوفرتايم (`da656ed`)، وشاشة التحديث بقت فاهمة Shorebird patches (`ae73dd7`، `39ccdc8`)، و`shorebird init` (`74f39e4`).
- **Shorebird:** release `1.0.4+5` اتنشر بأمر `shorebird release android --artifact=apk --flutter-version=3.47.6` (نفس نسخة Flutter اللي التستات اشتغلت عليها). `app_id` في `shorebird.yaml`.
- **APK:** versionCode 5 / 1.0.4، نفس مفتاح الشركة (SHA-256 بتاع الشهادة `57f1e671…0796`). SHA-256 بتاع الملف `38494ea076dec112c2f4e5f885be884f6ae1016b00b7b7d751015244714f5ca5`.
- **التوزيع:** App Distribution إصدار `21q6hnf422s08` على جروب `attendance`. Hosting: `attendance-c4f81.web.app/version.json` → 1.0.4 / build 5.
- **لسه:** `system/app_version.minimumBuild` لسه 4، ومحتاج موافقة قبل ما يبقى 5.

### إزاي نبعت تصليح من غير APK (patch)
1. صلّح كود Dart، واعمل commit.
2. `D:\shorebird-bin\shorebird.cmd patch android --release-version=1.0.4+5` (استخدم نسخة `D:\shorebird`، لأن المسافة في `C:\Users\pc market` بتبوّظ الـ build).
3. الموبايلات بتنزّل الـ patch في الخلفية، وبيشتغل لما الموظف يقفل التطبيق ويفتحه تاني.
4. **لو التصليح إجباري:** بعد ما الـ patch يتنشر، حط `minimumPatch: <رقمه>` في `system/app_version`. أي موبايل على build 5 بـ patch أقدم هتطلعله شاشة "يوجد تحديث جاهز" اللي بتنزّل الـ patch وتطلب إعادة فتح التطبيق. الآيفون (PWA) مش متأثر بالشرط ده، لأنه بيتحدث من Hosting.
- **حدود Shorebird:** بيغيّر كود Dart بس. أي تغيير في كود Android الأصلي، أو package جديدة فيها كود native، أو نسخة Flutter جديدة، محتاج APK جديد (build 6).
- **السيرفر:** الـ rules لسه بتقفل على أساس رقم الـ build بس، مش رقم الـ patch. فالـ patch الإجباري بتوقفه شاشة التحديث في التطبيق، مش السيرفر.

---

## Rollback
`firestore.rules.backup-20261130` → `firebase deploy --only firestore:rules`، ونرجّع `system/app_version.minimumBuild` لـ 3 و`updateUrl` لـ `.../releases/5inmgm07qdtb8`.

---
**تاريخ:** 2026-11-30
