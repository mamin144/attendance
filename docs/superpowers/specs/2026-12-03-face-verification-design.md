# تصميم: التحقق من الوش وقت الحضور (مجاني، على الجهاز)

التاريخ: 2026-12-03 — المشروع: `D:\Default Project\attendance` — Firebase: `attendance-c4f81` (Spark)
الأساس: HANDOFF.md قسم 8.1. الملف ده بيحوّل الخطة لقرارات محددة **محتاجة موافقة المستخدم قبل التنفيذ**.

## الهدف
وقت تسجيل الحضور/الانصراف نتأكد إن **صاحب الحساب هو اللي قدام الكاميرا**:
1. **كشف:** وش واحد بالظبط، واضح وقريب.
2. **شخص حي (liveness):** تحدّي عشوائي (رمشة أو لف الراس يمين/شمال) خلال 5 ثواني.
3. **تعرّف:** بصمة (embedding) من الوش تتقارن ببصمة الموظف المسجّلة (cosine similarity ≥ عتبة).

كله على الجهاز، مجاني 100%. **مفيش صور بتتخزن ولا بتترفع.** بنخزّن أرقام البصمة بس في Firestore.

## خارج النطاق
- أي API مدفوع (Azure/AWS) أو Firebase Storage أو Cloud Functions (كلهم Blaze).
- إثبات قاطع ضد تطبيق متعدّل (انظر "الحدود").

## قرار 1: الموديل ورخصته ⚠️ (تغيير عن الخطة)
الخطة كانت **MobileFaceNet**. المشكلة: الأوزان الجاهزة المنتشرة ليه (ومنها `w600k_mbf` من InsightFace)
رخصتها **"non-commercial research only"**، والتطبيق ده هيستخدمه شركات حقيقية، فده خطر قانوني.
([InsightFace model zoo](https://github.com/deepinsight/insightface/blob/e68b8b076fb11e9f75c87244d234385f0f318181/model_zoo/README.md))

**المقترح: SFace من OpenCV Zoo** — رخصة **Apache-2.0** (تسمح بالاستخدام التجاري).
([opencv/face_recognition_sface](https://huggingface.co/opencv/face_recognition_sface)، [LICENSE commit](https://huggingface.co/opencv/opencv_zoo/commit/9d96bb5f8971b0075cf886aecd4c12c57df5a15c))
- input: وش متعدّل (aligned) 112×112، output: بصمة **128 رقم**.
- ONNX (حوالي 37MB، وفي نسخة int8 أصغر بكتير — هنقيس الدقة بتاعتها في الـ spike).
- **نفس الملف بالظبط** على أندرويد والويب/آيفون، فالبصمات قابلة للمقارنة بين المنصات.
- قبل الاعتماد النهائي: نتأكد من ملف LICENSE جوه فولدر الموديل نفسه ونحطه في `assets/models/`.

## قرار 2: التقنية لكل منصة
| | أندرويد (التطبيق) | الويب / آيفون (PWA) |
|---|---|---|
| كشف + landmarks + رمشة/لف | `google_mlkit_face_detection` (احتمال فتح العين + زاوية الراس) | MediaPipe Face Landmarker (JS، blendshapes `eyeBlinkLeft/Right`) |
| البصمة | SFace ONNX عن طريق ONNX Runtime | SFace ONNX عن طريق `onnxruntime-web` (`dart:js_interop`) |
| الكاميرا | `camera` (موجود، `camera_screen.dart`) | نفس الـ package (camera_web) |

التجهيز (نفس الخطوات على المنصتين): 5 نقط (عينين، أنف، طرفين البوق) → affine alignment لـ 112×112 → البصمة → normalize.

## قرار 3: العتبة المبدئية
OpenCV بيستخدم لـ SFace عتبة cosine ≈ **0.363**. نبدأ بـ **0.40** (أشد شوية)، وتتظبط بعد التجربة الميدانية.
العتبة إعداد **لكل شركة** (`faceThreshold`)، والأدمن يقدر يغيّرها في حدود (0.30–0.60).

## قرار 4: لما التحقق يفشل
3 محاولات. بعدها، **المقترح:** السجل يتسجل عادي بس `checkInVerified = false` ويروح **للمراجعة**
(فيه review flow جاهز). السبب: إضاءة وحشة أو كمامة مش لازم تمنع موظف من الحضور، والأدمن يحكم.
البديل: رفض التسجيل خالص. الإعداد لكل شركة: `faceFailMode: review | block` (الافتراضي `review`).

## قرار 5: التسجيل (enrollment)
- **المقترح:** الموظف يسجّل وشه بنفسه أول مرة يسجّل حضور بعد ما الشركة تفعّل الخاصية:
  شاشة موافقة صريحة → liveness → 5 لقطات → متوسط البصمات يتحفظ.
- الأدمن يقدر **يمسح** التسجيل (الموظف يعيد). الموظف ميقدرش يعدّل بصمته (منع استبدال الوش).
- لو `faceRequired = false`: مفيش أي كاميرا، زي النهارده.

## شكل البيانات
```
companies/{companyId}                      (موجود) + :
  faceRequired: bool          (افتراضي false)
  faceThreshold: number       (افتراضي 0.40)
  faceFailMode: 'review'|'block'
companies/{companyId}/faceProfiles/{uid}   (جديد)
  embedding: [128 double]
  model: 'sface-2021dec'
  samples: int (3..10)
  consentAt, enrolledAt: server time
  enrolledBy: uid
attendance record + :
  checkInFaceScore / checkOutFaceScore: number
  checkInFaceMethod / checkOutFaceMethod: 'onDeviceFace' | 'none'
```
`AttendanceVerificationMethod` يتضاف له `onDeviceFace`. `checkInVerified = true` **بس** لما الوش يطابق
(قرار D-01 القديم ساري). نسخة من البصمة تتكاش في sqflite عشان التحقق يشتغل أوفلاين، والسجل الأوفلاين
يحفظ الـ score.

## الـ rules
- `faceProfiles/{uid}` جوه `inCompany()`:
  - read: صاحبه + أدمن الشركة. create: صاحبه (لو مش موجود) أو الأدمن. update: ممنوع. delete: الأدمن بس.
  - الشكل: `embedding` list طولها 128 بالظبط، `model` نص، `enrolledAt == request.time`، `consentAt == request.time`.
- `companies/{id}`: `faceRequired/faceThreshold/faceFailMode` يكتبهم المالك **وأدمن الشركة** (حدود للعتبة).
- `attendance`: الحقول الجديدة في الـ allowlists، والـ score رقم بين -1 و1.
- اختبارات emulator لكل ده.

## الحدود (لازم تتقال بصراحة)
- التحقق على الجهاز: حد عنده تطبيق متعدّل يقدر يتخطاه، والـ rules مش هتقدر تتأكد من بصمة.
  ده **ردع قوي مش إثبات قاطع**. التخفيف: حفظ الـ score ونسخة الموديل، والمراجعة، وتنبيه للحالات الغريبة.
- الدقة بتتأثر بالإضاءة والنضارة والكمامة؛ العتبة محتاجة تجربة على موظفين حقيقيين.
- حجم التطبيق يزيد (الموديل + runtime)؛ الويب بيحمّل الموديل أول مرة ويتكاش.

## الخصوصية (قانون حماية البيانات المصري 151/2020)
موافقة صريحة قبل التسجيل، إمكانية مسح البصمة، القراءة مقفولة على صاحبها وأدمن شركته، ومفيش صور.

## خطوات التنفيذ (كل خطوة: اختبار يفشل الأول، وكوميت)
1. الموافقة على التصميم ده.
2. **Spike** على موبايل أندرويد حقيقي + المتصفح: SFace على المنصتين، ونقارن نفس الشخص/شخص تاني،
   ونتأكد إن البصمة من أندرويد بتطابق البصمة من الويب لنفس الشخص. **محتاج موبايل أندرويد متوصّل بالجهاز.**
3. الكود المشترك (pure Dart، يتختبر من غير كاميرا): alignment، cosine، متوسط البصمات، قرار النجاح/الفشل/المراجعة.
4. الـ rules + اختبارات emulator.
5. التسجيل على أندرويد، وبعده التحقق وربطه بالحضور (أونلاين وأوفلاين).
6. مسار الويب/آيفون.
7. شاشات الأدمن: حالة التسجيل، مسح التسجيل، إعدادات الشركة.
8. تجربة ميدانية وضبط العتبة.
9. شيل كود Azure القديم (`azure_face_api.dart`، `mock_azure_face_api.dart`) وإعادة كتابة `FaceProfile`.
