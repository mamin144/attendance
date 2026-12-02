# تقرير تسليم المشروع: Attendance (شركتين على قاعدة بيانات واحدة)

آخر تحديث: 2026-12-02. الكاتب: Claude (جلسة Claude Code على جهاز المستخدم).

> الملف ده مكتوب عشان أي جلسة Claude جديدة (حتى على أكونت تاني) تفهم المشروع كله
> وتكمّل من نفس النقطة. **اقرا الملف كله قبل ما تعمل أي حاجة.** في آخره برومبت جاهز.

---

## 1. الهدف

تطبيق حضور وانصراف واحد (Flutter: أندرويد + آيفون كـ Web PWA) ومشروع Firebase
واحد مجاني (`attendance-c4f81`، خطة Spark)، بيخدم **شركتين أو أكتر** في نفس الوقت:

- كل شركة بياناتها منفصلة تمامًا (المواقع، الحضور، الأوفرتايم، الإجازات، التقارير...).
- فوق الشركات في **مالك (owner)** واحد بيعمل الشركات والأدمنز، ويقدر يدخل أي شركة ويديرها.
- الفصل مضمون في **Firestore rules** مش في الشاشات بس.
- **كل حاجة لازم تفضل مجانية**: ممنوع أي حاجة محتاجة خطة Blaze (Cloud Functions، Storage...).
- التطبيق اتعمل نسخة محايدة من تطبيق قديم لشركة تانية، و**ممنوع يظهر أي اسم للشركة
  القديمة** (EMG / إعمار مصر جروب / المعادي) في الكود أو الشاشات أو التاريخ.

## 2. أماكن كل حاجة

| الحاجة | المكان |
|---|---|
| المشروع الجديد (اشتغل هنا) | `D:\Default Project\attendance` فرع **`main`** |
| GitHub | ريبو جديد خاص (انظر قسم 9) — **مش** ريبو المشروع القديم |
| المشروع القديم (مرجع بس، متلمسهوش) | `D:\Default Project\EL-Maadi-Group-main` فرع `ios-pwa` (a21387c) |
| Firebase | مشروع `attendance-c4f81` — الـ CLI عامل login بـ `attendanceadmin4@gmail.com` |
| تصميم فصل الشركات | `docs/superpowers/specs/2026-12-02-multi-company-design.md` |
| خطة التنفيذ الأولى | `docs/superpowers/plans/2026-12-02-multi-company.md` |
| تقارير المشروع القديم (features) | `docs/reports/` |

فروع محلية تانية في `attendance` (متتنشرش): `latest` (نفس الكود بتاريخ المشروع القديم)،
`multi-company` و`master` (نسخة قديمة غلط مبنية على كوميت أقدم — **مهملة**).

### الأدوات على الجهاز
- Flutter: `C:\flutter\bin` (3.47.6) — مش في الـ PATH، استخدم المسار الكامل أو ضيفه.
- JDK 21 (للـ emulator): `C:\Program Files\Microsoft\jdk-21.0.13.103-hotspot`
  (في كمان JDK 17 في `C:\jdk-17\...` بس الـ Firebase CLI 15 بيرفضه).
- Firebase CLI 15.37 (global npm)، FlutterFire CLI (`dart pub global run flutterfire_cli:flutterfire`).
- gh CLI: `D:\Default Project\gawda\tools\gh-2.106.0\bin` (التوكن بتاعه كان منتهي — `gh auth login`).
- Python 3 موجود.

### أوامر أساسية
```bash
# تشغيل التطبيق على الويب
cd "D:/Default Project/attendance"
/c/flutter/bin/flutter run -d web-server --web-port 8090 --web-hostname localhost

# كل الاختبارات (المتوقع: كله ينجح ما عدا 3 اختبارات chat/feed قديمة)
/c/flutter/bin/flutter test

# اختبارات الـ rules على الـ emulator (مشروع وهمي، ملوش علاقة بالحقيقي)
export JAVA_HOME="/c/Program Files/Microsoft/jdk-21.0.13.103-hotspot"
export PATH="$JAVA_HOME/bin:$PATH"
(cd test/rules && npm ci)
firebase emulators:exec --only firestore --project demo-attendance-rules \
  "node --test test/rules/firestore_rules_hardening.test.mjs"

# التأكد إن الـ rules بتـ compile من غير رفع
firebase deploy --only firestore:rules --project attendance-c4f81 --dry-run
```

## 3. الحالة الحالية على Firebase (بيانات تجربة)

- **المالك:** `users/POXE0QmZOQZ15kOUTDJuE4Ldxao1` — `attendanceadmin4@gmail.com`،
  `role: owner`، من غير شركة، ومربوط بجهاز (browser).
- **الشركات:**
  - `companies/3oHOH277hGpnsugcFcxz` — المتحف النبوي
  - `companies/IgLswwy53cNILHZTPNJo` — المجمع الاسلامي
- **أدمن واحد** للمتحف النبوي (إيميل gmail يبدأ بـ `mim`)، ومستنده لسه فيه الحقل القديم
  `companyId` (نص) — الكود الجديد بيقراه كقائمة من عنصر واحد، بس الـ rules الجديدة
  (لما تتعمل) هتحتاج تحويله لـ `companyIds` (قسم 7، خطوة 5).
- **الـ rules المرفوعة حاليًا:** نسخة الكوميت `feat: make title and department optional`
  (فصل الشركات بـ `companyId` واحد). **نسخة الـ WIP لم تُرفع.**
- **Storage:** مش متفعّل (محتاج Blaze) — `storage.rules` موجود في المشروع ومش مرفوع.
  التطبيق شغال **GPS بس من غير صور** (`AttendanceService.requirePhoto = false`).
- Email/Password متفعّل في Authentication.

## 4. اللي اتعمل (بالترتيب في التاريخ)

1. **Import + rebrand:** نسخة من `ios-pwa` (a21387c، فيها Shorebird build 5، الأوفرتايم،
   الإجازات، مواقع polygon، دور CEO، الترجمة العربي). اتشال كل اسم قديم من 264 ملف،
   الـ package بقى `attendance`، الـ app id `com.example.attendance`، عنوان التطبيق
   Attendance / الحضور. التاريخ القديم **مش** متنشر (أول كوميت = النسخة المنضفة).
2. **Firebase:** `firebase_options.dart` و`google-services.json` و`firebase.json` على
   `attendance-c4f81` (5 apps متسجلين: android/ios/macos/web/windows).
3. **Shorebird:** الـ `app_id` القديم اتشال وحطيت `REPLACE_WITH_NEW_SHOREBIRD_APP_ID`
   عشان ولا patch يروح للتطبيق القديم. **لازم `shorebird init --force` من حساب المستخدم.**
4. **فصل الشركات** (كوميتات `feat:` من CompanyScope لحد الـ rules):
   - `lib/core/company/company_scope.dart`: `CompanyScope` (الشركة الحالية، static) +
     extension `companyCollection(name)` / `companyCollectionFor(id, name)` + `companyStoragePath`.
   - كل بيانات الشركة تحت `companies/{companyId}/...`: `attendance`, `attendance_sites`,
     `location_requests`, `attendance_review_requests`, `overtime_sessions`, `leave_requests`,
     `mockLocationAlerts`. الـ `users` و`system` (update floor) فضلوا top-level.
   - دور `owner` (يتعمل من الكونسول بس، مش في `UserRole.all`)، وجوه الشركة = أدمن كامل.
   - `CompanySessionResolver` (`lib/core/company/company_session.dart`) بيقرر الشركة في
     **التلات طرق دخول**: فورم الدخول (`LoginCubit.resolveCompany` — required)، شاشة البداية
     (`SessionRestorer` + verdict `needsCompany`)، والدخول التلقائي في `login_view._coldStart`.
   - شاشات المالك: `lib/features/company/` (اختيار الشركة، الشركات، `enterCompany`).
     "إنشاء أدمن لشركة" = المالك يدخل شاشة الموظفين بتاعتها (`enterCompany(route: adminUsers)`).
   - Drawer: شريحة باسم الشركة + للمالك "تبديل الشركة" و"الشركات".
   - الأوفلاين: قاعدة sqflite **v8** (`companyId` على `offline_events`، و`companyId/companyName`
     على `offline_session`). كل سجل بيتجمّد على شركته، والـ sync بيكتب عليها، وسجلات شركة
     تانية بتستنى لحد ما ترجع لها، والدخول الأوفلاين من غير شركة مرفوض.
   - التقارير: اسم الشركة في عنوان الإكسل.
   - الـ rules: كل اللي تحت `companies/{companyId}` عليه `inCompany()`؛ `users` مقفول على
     نفس الشركة؛ الأدمن ميقدرش يعدل مستند المالك؛ `companyId` محمي؛ `system/app_version`
     **للمالك بس** (عشان أدمن شركة ميقفلش التطبيق على الشركة التانية)؛ chat/tasks/tickets/
     posts/channels مقفولين (كود ميت ومخفي بـ `FeatureFlags.fullWorkspace = false`).
5. **التايتل والديبارتمنت اختياريين** (الفورم، الأوفلاين، الـ rules) — حد أقصى 100 حرف.
6. **إصلاح:** `LoginCubit` مبقاش يعمل emit بعد ما الشاشة تتقفل.
7. **WIP (آخر كوميت، مش مرفوع على Firebase):** حساب واحد في أكتر من شركة (قسم 7).

## 5. قرارات مهمة اتاخدت (متغيّرهاش من غير ما تسأل المستخدم)

- طريقة الفصل: **فولدر لكل شركة** `companies/{id}/...` (مش حقل companyId على كل مستند).
- الشات/التذاكر/الفيد/المهام: **كود ميت**، متلمسوش، والـ rules قافلاهم.
- المالك مش بيسجل حضور، ومش تابع لشركة.
- الفرق بين الشركات **الاسم بس** (مفيش لوجو/ألوان لكل شركة).
- **حساب واحد في أكتر من شركة بنفس الدور** (المستخدم اختار ده). ربط إيميل موجود بشركة
  تانية = **المالك بس**.
- **مجاني بالكامل.** Storage مش هيتفعّل. التحقق من الوش (لما يتعمل) = بصمة وش (أرقام)
  في Firestore، من غير صور.
- الاستضافة: **GitHub Pages** زي مشروع جودة (`gh-pages` branch)، مش Firebase Hosting.
- أي رفع على Firebase أو GitHub أو حذف = **اسأل المستخدم الأول**.

## 6. مشاكل معروفة

- 3 اختبارات بتفشل من الأصل (`test/chat/chat_scenarios_test.dart` ×2،
  `test/feed/feed_scenarios_test.dart` ×1) — بتفشل على المشروع القديم برضه، كود ميت.
- `test/rules/firestore_rules_hardening.test.mjs` (اختبارات emulator من المشروع القديم)
  **لسه على المسارات القديمة** (`attendance/...` بدل `companies/{id}/attendance/...`) فبيفشل.
  محتاج يتحدّث.
- نصوص شاشات المالك (اختيار الشركة، الشركات، Drawer) عربي مكتوب مباشرة، مش في ملفات
  الترجمة `lib/l10n/*.arb`.
- ملاحظات صغيرة مؤجلة من المراجعة:
  - قراءة قرار الأدمن على طلب المراجعة بتستخدم الشركة الحالية مش شركة السجل.
  - كاش المواقع الأوفلاين ملوش عمود شركة (المالك بس اللي ممكن يتأثر).
  - اختيار الشركة المحفوظ ممكن يتمسح لو `recordLoginSession` خلص بعد `rememberCompany`.
- وقت التجربة على الويب ظهر خطأ ربط جهاز للمالك (مفتاح الـ device id في المتصفح
  اتغيّر بين النسخة القديمة والجديدة). المستخدم حلّه. لو اتكرر: فك الربط من الكونسول.

## 7. الشغل اللي واقف في النص: حساب واحد في أكتر من شركة

**الطلب:** نفس الإيميل يبقى أدمن (أو أي دور) في الشركتين، **بنفس الدور**.

**التصميم المتفق عليه:**
- `users/{uid}.companyIds: [A, B]` بدل `companyId` (المستندات القديمة بتتقري كقائمة).
- شركة واحدة → يدخل على طول. أكتر من شركة → شاشة اختيار فيها شركاته بس (إلا لو في
  شركة محفوظة على الجهاز ولسه في قائمته). "تبديل الشركة" في الـ Drawer.
- المالك بس يربط إيميل موجود بشركة تانية (زرار في شاشة الشركات).
- الأدمن يقدر يعدل موظف لو بينهم شركة مشتركة. تعديل الدور/القسم بيأثر على الكل.

**اتعمل (في كوميت `wip: ...`):**
- `UserModel.companyIds` + `hasManyCompanies` + قراءة `companyId` القديم.
- `CompanySessionResolver.resolve` (شركة/أكتر/محفوظة/محذوفة) + `companiesFor(user)`.
- الـ picker بيعرض شركات العضو بس + `AppRouter.redirectsFromPicker`.
- استعلامات الموظفين `where('companyIds', arrayContains: ...)`، والموظف الجديد
  `companyIds: [الشركة الحالية]`، والأوفلاين بيعيد بناء `companyIds` من الجلسة.
- اختبارات Dart كلها شغالة (1086 نجاح + 3 قديمة فاشلة).
- **تجربة على الـ emulator أثبتت** إن rule زي:
  `resource.data.get('companyIds', []).hasAny(myCompanies())` بتقبل
  `where('companyIds', 'array-contains', X)` لشركات الشخص، وبترفض شركة تانية أو
  الكل. (الـ spike اتمسح؛ نفس الفكرة لازم تبقى اختبار دائم.)

**باقي (بالترتيب):**
1. **Drawer:** صف "تبديل الشركة" يظهر لو `user.isOwner || user.hasManyCompanies`؛ صف
   "الشركات" للمالك بس. (`lib/features/shell/view/widgets/drawer_widgets.dart` حوالين سطر 89.)
2. **ربط إيميل موجود (المالك):** في `companies_admin_view.dart` زرار لكل شركة "ربط موظف
   موجود بالإيميل" → `AuthService.linkUserToCompany(email, companyId)`: يدوّر على
   `users where email == ...` (المالك يقدر يعمل list) ويعمل `FieldValue.arrayUnion([companyId])`.
   ولما الأدمن يحاول يعمل موظف بإيميل موجود، الرسالة توضّح إن المالك هو اللي يربطه.
3. **firestore.rules** (وكمان `storage.rules`):
   - `myCompanies() = requesterData().get('companyIds', [])`.
   - `inCompany(): isOwner() || companyId in myCompanies()`؛
     `targetInCompany(uid)`: `companyId in get(users/uid).data.get('companyIds', [])`.
   - users read: نفسه || المالك || `resource.data.get('companyIds', []).hasAny(myCompanies())`.
   - users create: `validUserCreate` بـ `companyIds` (list، size 1..20) بدل `companyId`،
     والأدمن: `request.resource.data.companyIds.hasOnly(myCompanies())`.
   - users update (أدمن): الهدف `hasAny(myCompanies())` ومش owner؛ `companyIds` محمي
     (`touchesProtectedUserFields`)، ومتغيّرش في `firstBindingAllowed`.
   - فرع جديد للمالك يقدر يغيّر `companyIds` (ربط/فك).
   - تحديث `test/core/rules_guard_test.dart` للنصوص الجديدة.
4. **اختبارات emulator:** ملف جديد `test/rules/company_isolation.test.mjs` (عضو A ميقراش B،
   عضو A+B يقرا الاتنين، الأدمن ميقدرش يغيّر companyIds، المالك يقدر، list بالـ
   array-contains...) + تحديث `firestore_rules_hardening.test.mjs` للمسارات الجديدة.
5. **ترحيل البيانات:** تحويل مستند الأدمن الحالي من `companyId` لـ `companyIds` (بسكربت
   REST بتوكن الـ Firebase CLI — اتعمل قبل كده لإنشاء مستند المالك؛ **اسأل الأول**).
6. **رفع الـ rules** (`firebase deploy --only firestore:rules --project attendance-c4f81`) —
   **بعد موافقة المستخدم**، وبعدين تجربة على الويب: الأدمن يدخل، يختار شركة، يبدّل،
   ويتأكد إنه ميشوفش موظفين شركة مش بتاعته.

## 8. الخطة بعد كده (بالترتيب)

1. خلّص قسم 7 بالكامل.
2. **تجربة الفصل يدوي** على الويب: أدمن كل شركة + موظف + مواقع + تسجيل حضور أونلاين
   وأوفلاين، والتأكد إن كل حاجة بتروح لشركتها.
3. **الاستضافة على GitHub Pages** زي جودة: `flutter build web --release --base-href /<repo>/`
   ونشر `build/web` على فرع `gh-pages` + `.nojekyll`، وإضافة الدومين في Firebase Auth →
   Authorized domains. (اسأل عن اسم الريبو / public-private قبل.)
4. **Shorebird:** المستخدم يعمل `shorebird init --force` من حسابه ويحط الـ app_id الجديد.
5. **التحقق من الوش (مرحلة لوحدها، محتاجة تصميم صغير الأول):** كشف وش + اختبار شخص
   حي (رمشة) + مقارنة ببصمة، كله على الجهاز ومجاني (أندرويد: `google_mlkit_face_detection`
   + موديل مفتوح زي MobileFaceNet؛ الويب/آيفون: MediaPipe / face-api.js). البصمات في
   `companies/{companyId}/faceProfiles/{uid}`.
6. الملاحظات الصغيرة المؤجلة (قسم 6) + نقل نصوص شاشات المالك لملفات الترجمة.

## 9. GitHub

- الريبو الجديد (خاص): https://github.com/mamin144/attendance — `origin` في `D:\Default Project\attendance`.
- الفرع الأساسي: `main` (تاريخ نضيف من غير المشروع القديم).
- المشروع القديم عنده 8 كوميتات على `ios-pwa` **مش مرفوعة** على ريبو المشروع القديم —
  ده قرار المستخدم، متلمسهوش.

## 10. طريقة الشغل اللي المستخدم متعود عليها

- **الرد بالعربي المصري على طول** (الكود والأوامر زي ما هي).
- اختبار يفشل الأول وبعدين الكود (TDD)، وكوميت لكل خطوة مع
  `Co-Authored-By: Claude ...`.
- قبل أي رفع (Firebase / GitHub) أو حذف أو حاجة برّه الجهاز: **اسأل**.
- مفيش باسوردات: المستخدم بيكتبها بنفسه.

---

## برومبت للجلسة الجديدة (انسخه زي ما هو)

```text
إنت هتكمّل شغل على مشروع Flutter + Firebase اسمه Attendance على جهازي.
رد عليا بالعربي المصري على طول.

1. اقرا الأول بالكامل: D:\Default Project\attendance\docs\HANDOFF.md
   (فيه الهدف، أماكن كل حاجة، الحالة على Firebase، القرارات، والخطة).
   واقرا كمان docs/superpowers/specs/2026-12-02-multi-company-design.md.
2. اشتغل في D:\Default Project\attendance على فرع main بس.
   المشروع القديم D:\Default Project\EL-Maadi-Group-main مرجع بس، متعدلش فيه.
3. شغّل `C:\flutter\bin\flutter test` وتأكد إن النتيجة: كله ناجح ما عدا 3 اختبارات
   chat/feed قديمة. لو في غير كده قولي قبل ما تكمّل.
4. كمّل من "قسم 7 — باقي" في HANDOFF.md بالترتيب (Drawer → ربط إيميل موجود →
   rules → اختبارات emulator → ترحيل مستند الأدمن → رفع الـ rules → تجربة على الويب).
   الهدف: نفس الإيميل يبقى في أكتر من شركة بنفس الدور، والشركات تفضل منفصلة تمامًا.
5. قواعد مهمة:
   - كل حاجة لازم تفضل مجانية (ممنوع أي حاجة محتاجة خطة Blaze).
   - ممنوع يظهر أي اسم للشركة القديمة (EMG / إعمار مصر / المعادي).
   - اسألني قبل أي رفع على Firebase أو GitHub أو أي حذف.
   - اختبار يفشل الأول وبعدين الكود، وكوميت لكل خطوة.
   - قبل ما تقول إن حاجة خلصت، شغّل الاختبارات ووريني النتيجة.
6. ابدأ بإنك تلخصلي في سطرين فهمت إيه والخطوة الجاية، وبعدين ابدأ.
```
