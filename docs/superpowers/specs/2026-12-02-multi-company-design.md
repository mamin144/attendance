# تصميم: شركتين على قاعدة بيانات واحدة (Multi-company)

التاريخ: 2026-12-02 — المشروع: `D:\Default Project\attendance` — Firebase: `attendance-c4f81`

## الهدف وليه

تطبيق حضور واحد ومشروع Firebase واحد يخدموا شركتين (والتصميم يسمح بأكتر بعدين).
موظفين كل شركة يدخلوا ويشوفوا ويكتبوا بيانات شركتهم بس. وفي **مالك** واحد فوق
الشركتين بيعمل الشركات والأدمنز بتوعها ويقدر يدخل على أي شركة ويديرها.

السبب: تكلفة وإدارة مشروع Firebase واحد بدل اتنين، مع فصل حقيقي للبيانات.

## المطلوب (Goals)

1. كل بيانات الشركة تحت `companies/{companyId}/...`.
2. الفصل مضمون في `firestore.rules` و`storage.rules`، مش في الشاشات بس.
3. دور جديد `owner`: يشوف كل الشركات، ويختار شركة يشتغل جواها بصلاحيات admin.
4. شاشة للمالك: قائمة الشركات، إضافة شركة، وإنشاء أدمن لأي شركة.
5. اسم الشركة يظهر جوه التطبيق بعد الدخول (الـ AppBar / الـ Drawer).
6. الحضور أوفلاين يفضل شغال، والسجلات تتزامن على الشركة الصح.
7. نشر نسخة الويب على GitHub Pages (فرع `gh-pages`) زي تطبيق جودة.

## خارج النطاق (Non-goals)

- تقارير مجمّعة للشركتين في شاشة واحدة (المالك يفتح كل شركة لوحدها).
- شات أو فيد أو مهام مشتركة بين الشركتين.
- لوجو أو ألوان مختلفة لكل شركة (الاسم بس).
- Cloud Functions أو خطة Blaze.
- نقل بيانات قديمة (القاعدة الجديدة فاضية).

## اللي يعتبر فشل حتى لو شغال (Anti-goals)

- أي query أو مسار يخلّي موظف/أدمن شركة يقرا أو يكتب حاجة تبع الشركة التانية —
  حتى لو من خارج التطبيق (REST/console بحساب موظف).
- أدمن شركة يقدر يرقّي نفسه أو حد لـ `owner` أو ينقل موظف لشركة تانية.
- سجل حضور أوفلاين يتزامن على شركة غير اللي اتسجل فيها.

## الطرق اللي اتدرست (Approaches)

| الطريقة | المميزات | العيوب |
|---|---|---|
| 1. حقل `companyId` على كل مستند | تغيير بسيط في شكل البيانات | أي query ناسية الفلتر تكسر أو تكشف بيانات؛ indexes كتير |
| **2. فولدر لكل شركة `companies/{id}/...`** ✅ | الفصل في شكل البيانات نفسه؛ قاعدة rules واحدة تقفل الفولدر؛ المالك يبدّل بتغيير id | تعديل كل مكان بيوصل للقاعدة (~15 service)؛ تقارير الشركتين منفصلة |
| 3. custom claims في حساب الدخول | rules أسرع | محتاجة Cloud Functions وBlaze |

**المستخدم اختار الطريقة 2.**

## شكل البيانات

```
users/{uid}                       ← يفضل برّه (عشان وقت الدخول نعرف الشركة)
  companyId: "A"                  ← جديد. فاضي/null للـ owner بس
  role: owner | admin | hr | manager | employee
  ...باقي الحقول زي ما هي

companies/{companyId}             ← مستند الشركة
  name: "اسم الشركة"
  createdAt, createdBy

companies/{companyId}/attendance/{id}
companies/{companyId}/attendance_sites/{id}
companies/{companyId}/location_requests/{userId}
companies/{companyId}/attendance_review_requests/{eventId}
companies/{companyId}/faceProfiles/{uid}
companies/{companyId}/tasks/{id}
companies/{companyId}/tickets/{id}
companies/{companyId}/posts/{id}/comments/{id}
companies/{companyId}/channels/{id}/(messages|typing)/{id}
companies/{companyId}/system/{docId}       ← ticketCounter وغيره
```

Storage: كل المسارات تبدأ بـ `companies/{companyId}/...`
(صور الحضور، صور المراجعة الأوفلاين، ملفات الشات `chat/...`).

## الصلاحيات (Rules)

- Helpers جديدة:
  - `isOwner()` = `requesterData().role == 'owner'`
  - `myCompany()` = `requesterData().companyId`
  - `inCompany(cid)` = `isOwner() || myCompany() == cid`
  - `isAdmin()` جوه شركة = `isOwner() || (role == 'admin' && inCompany(cid))`
- كل الـ match blocks الحالية (attendance, sites, tasks, ...) تتنقل جوه
  `match /companies/{companyId} { ... }` ونفس منطقها يفضل، مع شرط
  `inCompany(companyId)` على كل read/write، و`isAdmin` يبقى بالنسخة اللي فوق.
- `companies/{companyId}` نفسه: قراءة لأعضاء الشركة والمالك، كتابة للمالك بس.
- `users/{uid}`:
  - القراءة: صاحبه، أو المالك، أو حد من نفس الشركة
    (`resource.data.companyId == myCompany()`). أي query على `users` لازم يبقى فيها
    `where('companyId', isEqualTo: ...)` عشان الـ rules تقبلها.
  - الإنشاء: المالك لأي شركة؛ أدمن الشركة لشركته بس، وما يقدرش يعمل `owner`.
  - `companyId` يتضاف لـ `touchesProtectedUserFields()`؛ والـ `owner` ماحدش يقدر
    يعمله غير من الـ console.
- `storage.rules` جديد: `companies/{cid}/**` بنفس شرط `inCompany(cid)`
  (بـ `firestore.get` على `users/{uid}`).

## التطبيق (Flutter)

- **CompanyScope**: حاجة واحدة بتشيل `companyId` الحالي واسم الشركة، وبتدي
  `companyDoc` (= `companies/{id}`). كل service يبني مساراته منه بدل
  `firestore.collection(...)` مباشرة. الأسماء في `AppConstants` تفضل زي ما هي.
- **بعد الدخول** (`AuthSessionCubit`):
  - موظف/أدمن: الـ scope = `user.companyId`. لو فاضي → رسالة
    "الحساب مش مربوط بشركة" وخروج.
  - المالك: يروح على شاشة **اختيار الشركة**؛ بعد الاختيار يدخل الـ shell
    كأدمن الشركة دي. في الـ Drawer زرار "تبديل الشركة". آخر شركة اختارها تتحفظ محليًا.
- **شاشة الشركات (للمالك)**: قائمة، إضافة شركة (اسم)، "إنشاء أدمن" لشركة —
  بتستخدم نفس `createUser` الحالي في `auth_service.dart` مع `companyId`.
- **إنشاء الموظفين**: أدمن الشركة لما يعمل موظف، الـ `companyId` بيتحط تلقائي
  من الـ scope (مش حقل يختاره).
- **الأوفلاين**: كل سجل في الطابور المحلي (sqflite) يتخزن معاه `companyId`
  وقت التسجيل، والمزامنة تكتب على `companies/{ذلك id}`. سجلات قديمة من غير
  `companyId` تاخد شركة المستخدم الحالي (عمليًا مفيش، القاعدة جديدة).
- **اسم الشركة**: يظهر في الـ AppBar/Drawer بعد الدخول. شاشة الدخول تفضل "Attendance".
- **التقارير والإكسل**: نفس الشكل، بس لشركة الـ scope الحالي، واسم الشركة يتكتب
  في عنوان التقرير.

## أول تشغيل (Bootstrap)

1. من Firebase Console: إنشاء حساب المالك في Authentication، ومستند
   `users/{uid}` بـ `role: "owner"` من غير `companyId`.
2. المالك يدخل → يعمل الشركتين → يعمل أدمن لكل شركة.
3. نشر `firestore.rules` و`storage.rules` (`firebase deploy --only firestore:rules,storage`).
4. ضبط Indexes اللي هتطلبها الـ queries (من رسائل الخطأ أو `firestore.indexes.json`).

## الاستضافة (GitHub Pages)

زي جودة (`mamin144.github.io/gawda` من فرع `gh-pages`):
- repo جديد على GitHub للمشروع.
- `flutter build web --release --base-href /<repo-name>/` ونشر `build/web` على `gh-pages`.
- إضافة دومين GitHub Pages في Firebase Auth → Authorized domains.
- (اسم الـ repo وإن كان public/private قرار المستخدم وقت التنفيذ.)

## الاختبارات

- اختبارات rules بالـ Emulator (لو متاح) أو على الأقل حالات يدوية:
  موظف A يقرا A ✅ / يقرا B ❌ / أدمن A يعمل owner ❌ / أدمن A يغيّر companyId ❌ /
  المالك يقرا الاتنين ✅.
- تحديث الاختبارات الحالية (fakes) عشان تستخدم CompanyScope.
- اختبار: سجل أوفلاين متخزن بـ companyId A يتزامن على A حتى لو الـ scope اتغيّر.

## قرارات أخدتها أنا (ممكن تتغيّر)

- `users` يفضل top-level بحقل `companyId` (عشان الدخول يعرف الشركة بقراءة واحدة).
- المالك مش بيسجّل حضور ومالوش `companyId`.
- المالك جوه الشركة = admin كامل.
- الـ device binding وبصمة الوش per-company زي باقي البيانات.
- الـ `companyId` = id تلقائي من Firestore، والاسم في مستند الشركة.

## المرحلة اللي بعدها: التحقق من الوش (موافق عليها، تصميم منفصل)

بعد ما فصل الشركتين يخلص: كشف الوش + اختبار شخص حي (رمشة) + مقارنة ببصمة
الوش، كله على الجهاز ومجاني (ML Kit + موديل مفتوح على الموبايل، ومكتبات JS على
الويب). البصمات تتحفظ في `companies/{companyId}/faceProfiles/{uid}`. هيتعمل له
تصميم صغير لوحده قبل التنفيذ.

## متروك للمنفّذ

- شكل CompanyScope بالظبط (Cubit / InheritedWidget / singleton) وإزاي يتحقن في الـ services.
- ترتيب تعديل الـ services وتقسيم الشغل على مراحل.
- تفاصيل شاشة اختيار الشركة وشاشة الشركات (بنفس الـ theme الحالي).
