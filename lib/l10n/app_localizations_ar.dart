// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get appTitle => 'الحضور';

  @override
  String get signIn => 'تسجيل الدخول';

  @override
  String get signOut => 'تسجيل الخروج';

  @override
  String welcome(Object appName) {
    return 'مرحبًا بك في $appName';
  }

  @override
  String get loginEmailLabel => 'البريد الإلكتروني';

  @override
  String get loginEmailHint => 'name@example.com';

  @override
  String get loginPasswordLabel => 'كلمة المرور';

  @override
  String get loginPasswordHint => 'أدخل كلمة مرورك';

  @override
  String get loginButton => 'تسجيل الدخول';

  @override
  String get loginForgotPassword => 'نسيت كلمة المرور؟';

  @override
  String get welcomeBack => 'أهلاً بعودتك';

  @override
  String get signInSubtitle => 'تسجيل الدخول باستخدام حساب الشركة لمتابعة.';

  @override
  String get workforceLabel => 'القوى العاملة';

  @override
  String get rememberMe => 'تذكرني';

  @override
  String get loginGuestButton => 'استمرار كضيف';

  @override
  String get loginGuestError => 'الوصول كضيف غير مُمكّن';

  @override
  String get authEmailRequired => 'البريد الإلكتروني مطلوب';

  @override
  String get authEmailInvalid => 'أدخل بريدًا إلكترونيًا صحيحًا';

  @override
  String get loginAccountsNote => 'الحسابات يتم إنشاؤها بواسطة المسؤول بتاعكم.';

  @override
  String get authPasswordRequired => 'كلمة المرور مطلوبة';

  @override
  String get authPasswordTooShort => 'كلمة المرور يجب أن تكون 6 أحرف على الأقل';

  @override
  String get authGuestNotAllowed => 'الوصول كضيف غير مُمكّن';

  @override
  String get authGateLoading => 'جاري التحقق من الجلسة...';

  @override
  String get profileTab => 'الملف الشخصي';

  @override
  String get profileName => 'الاسم الكامل';

  @override
  String get profileEmail => 'البريد الإلكتروني';

  @override
  String get profilePhone => 'رقم الهاتف (اختياري)';

  @override
  String get profileEmployeeId => 'رقم الموظف (اختياري)';

  @override
  String get profileDepartment => 'القسم';

  @override
  String get profileTitle => 'المسمى الوظيفي';

  @override
  String get profileRole => 'المنصب';

  @override
  String get profileStatus => 'الحالة';

  @override
  String get profileSave => 'حفظ التغييرات';

  @override
  String get profileUpdated => 'تم تحديث الملف الشخصي';

  @override
  String get profileSaveError => 'فشل تحديث الملف الشخصي';

  @override
  String get adminUsersTab => 'المستخدمين';

  @override
  String get addUser => 'إضافة مستخدم';

  @override
  String get editUser => 'تعديل مستخدم';

  @override
  String get createUser => 'إنشاء مستخدم';

  @override
  String get saveChanges => 'حفظ التغييرات';

  @override
  String get fullName => 'الاسم الكامل';

  @override
  String get emailAddress => 'البريد الإلكتروني';

  @override
  String get phoneLabel => 'رقم الهاتف (اختياري)';

  @override
  String get employeeIdLabel => 'رقم الموظف (اختياري)';

  @override
  String get roleLabel => 'المنصب';

  @override
  String get statusLabel => 'الحالة';

  @override
  String get employment => 'العمل';

  @override
  String get departmentLabel => 'القسم';

  @override
  String get titleLabel => 'المسمى الوظيفي';

  @override
  String get selectRole => 'اختر منصبًا';

  @override
  String get selectStatus => 'اختر حالة';

  @override
  String get nameRequired => 'الاسم مطلوب';

  @override
  String get emailRequired => 'البريد الإلكتروني مطلوب';

  @override
  String get emailInvalid => 'أدخل بريدًا إلكترونيًا صحيحًا';

  @override
  String get employeeIdInvalid => 'أدخل رقم موظف صحيح (5-10 أحرف وأرقام)';

  @override
  String get createUserSuccess => 'موظف جديد';

  @override
  String get userUpdated => 'تم تحديث المستخدم';

  @override
  String get deactivateOwnAccount => 'هل تريد تعطيل حسابك؟';

  @override
  String get deactivateOwnMessage =>
      'سيتم قفل حسابك فورًا ويجب على مسؤول آخر إعادة تفعيله.';

  @override
  String get deactivate => 'تعطيل';

  @override
  String get deactivateConfirmed => 'تم تعطيل الحساب';

  @override
  String get signInSuccess => 'تم تسجيل الدخول بنجاح';

  @override
  String signInFailure(Object error) {
    return 'فشل تسجيل الدخول: $error';
  }

  @override
  String get signOutSuccess => 'تم تسجيل الخروج';

  @override
  String get reportsTab => 'التقارير';

  @override
  String get reportsTitle => 'التقارير';

  @override
  String get reportDay => 'يوم';

  @override
  String get reportWeek => 'أسبوع';

  @override
  String get reportMonth => 'شهر';

  @override
  String get reportAllSites => 'كل المواقع';

  @override
  String get reportSiteFilter => 'الموقع';

  @override
  String get reportsNoSiteRecords => 'لا توجد سجلات لهذا الموقع';

  @override
  String get reportsNoSiteRecordsHint => 'جرّب موقعاً آخر أو فترة أعرض.';

  @override
  String get reportToday => 'اليوم';

  @override
  String get reportNextPeriod => 'الفترة التالية';

  @override
  String get exportExcel => 'تصدير Excel';

  @override
  String get exporting => 'جاري التصدير…';

  @override
  String exportComplete(Object fileName) {
    return 'تم تصدير التقرير إلى $fileName';
  }

  @override
  String exportFailed(Object error) {
    return 'فشل التصدير: $error';
  }

  @override
  String get exportRestricted => 'فقط المدير والمسؤولون يمكنهم تصدير التقارير';

  @override
  String get reportNoData => 'لم يتم العثور على سجلات حضور لهذه الفترة';

  @override
  String reportReachedLimit(Object limit, Object period) {
    return 'بلغ تقرير $period الحد الأقصى لعدد $limit سجل';
  }

  @override
  String get employeeOwnReportHint => 'أنت تعرض تقريرك الخاص';

  @override
  String get attendanceLabel => 'الحضور';

  @override
  String get checkIn => 'تسجيل دخول';

  @override
  String get checkOut => 'تسجيل خروج';

  @override
  String get punchSuccess => 'تم تسجيل الدخول';

  @override
  String punchFailure(Object error) {
    return 'فشل تسجيل الدخول: $error';
  }

  @override
  String get punchNoLocation => 'تعذر تحديد الموقع';

  @override
  String get punchLocationDenied => 'مطلوب إذن تحديد الموقع';

  @override
  String get punchOffline => 'تم حفظ تسجيل الدخول خارج الشبكة';

  @override
  String get locationsLabel => 'مواقع الحضور';

  @override
  String get locationManage => 'إدارة مواقع تسجيل الدخول';

  @override
  String get devicesLabel => 'الأجهزة';

  @override
  String get siteManage => 'إدارة الأجهزة';

  @override
  String get usersManage => 'إدارة المستخدمين';

  @override
  String get trackingLabel => 'التتبع';

  @override
  String get trackingRestricted => 'فقط المدير والمسؤولون يمكنهم عرض التتبع';

  @override
  String get reportsMenu => 'الحضور الأسبوعي والشهري';

  @override
  String get settingsLabel => 'الإعدادات';

  @override
  String get offlineModeLabel => 'الوضع الخارجي';

  @override
  String get supportLabel => 'الدعم والمساعدة';

  @override
  String get operations => 'العمليات';

  @override
  String get roleAdmin => 'مدير';

  @override
  String get roleCeo => 'الرئيس التنفيذي';

  @override
  String get roleHr => 'الموارد البشرية';

  @override
  String get roleManager => 'مدير';

  @override
  String get roleEmployee => 'موظف';

  @override
  String get roleAll => 'الكل';

  @override
  String get statusActive => 'نشط';

  @override
  String get statusInactive => 'غير نشط';

  @override
  String get statusPresent => 'حضور';

  @override
  String get statusAbsent => 'غياب';

  @override
  String get statusLate => 'تأخير';

  @override
  String get departmentAll => 'جميع الأقسام';

  @override
  String get commonOnline => 'متصل';

  @override
  String get commonOffline => 'غير متصل';

  @override
  String get commonCancel => 'إلغاء';

  @override
  String get commonRefresh => 'تحديث';

  @override
  String get commonAll => 'الكل';

  @override
  String get drawerLimitedAccess => 'وصول محدود';

  @override
  String get drawerWorkspace => 'مساحة العمل';

  @override
  String get drawerSupportTickets => 'تذاكر الدعم';

  @override
  String get drawerSupportTicketsIt =>
      'راجع المشكلات الواردة ووزّعها واعمل على حلها';

  @override
  String get drawerSupportTicketsManager => 'تابع تذاكر الدعم الخاصة بقسمك';

  @override
  String get drawerSupportTicketsEmployee =>
      'اكتب مشكلتك وتابع حالتها أولًا بأول';

  @override
  String get drawerOperations => 'العمليات';

  @override
  String get drawerAttendanceSites => 'مواقع الحضور';

  @override
  String get drawerAttendanceSitesSubtitle => 'تحكم في أماكن تسجيل الحضور';

  @override
  String get drawerManagedDevices => 'الأجهزة المرتبطة';

  @override
  String get drawerManagedDevicesSubtitle =>
      'اعرض الأجهزة المرتبطة وافصلها عند الحاجة';

  @override
  String get drawerTeamMembers => 'أعضاء الفريق';

  @override
  String get drawerTeamMembersSubtitle => 'أضف المستخدمين وأدِر حساباتهم';

  @override
  String get drawerTeamTracking => 'تتبع الفريق';

  @override
  String get drawerTeamTrackingSubtitle => 'اطلب موقع أي موظف عند الحاجة';

  @override
  String get drawerSession => 'الجلسة';

  @override
  String get drawerSignOutSubtitle => 'أنهِ جلستك على هذا الجهاز';

  @override
  String get drawerLanguage => 'اللغة';

  @override
  String get drawerChooseLanguage => 'اختر اللغة';

  @override
  String get drawerChatGroups => 'مجموعات المحادثة';

  @override
  String get drawerNewGroup => 'مجموعة جديدة';

  @override
  String get drawerNoGroups => 'لا توجد مجموعات بعد';

  @override
  String get drawerNoGroupsHint => 'اضغط + لإنشاء أول مجموعة';

  @override
  String get drawerVersion => 'الإصدار 1.0.1';

  @override
  String chatMemberSummary(Object members, Object online) {
    return '$online متصل الآن • $members عضو';
  }

  @override
  String get chatNewGroupTitle => 'مجموعة محادثة جديدة';

  @override
  String get chatNewGroupSubtitle =>
      'أنشئ المجموعة ويمكنك إضافة الأعضاء بعد إنشائها.';

  @override
  String get chatGroupName => 'اسم المجموعة';

  @override
  String get chatGroupDescription => 'الوصف';

  @override
  String get chatCreateGroup => 'إنشاء المجموعة';

  @override
  String get attendanceTitle => 'الحضور';

  @override
  String get attendanceDayComplete => 'انتهى يوم العمل';

  @override
  String get attendanceOnTheClock => 'أنت في العمل الآن';

  @override
  String get attendanceReady => 'جاهز متى شئت';

  @override
  String get attendanceCheckInAction => 'تسجيل الحضور';

  @override
  String get punchWaitDontLeave => 'استنى ومتقفلش الصفحة لحد ما نخلص';

  @override
  String get punchWaitPreparing => 'بنجهّز…';

  @override
  String get punchWaitLocation => 'بنحدد موقعك…';

  @override
  String get punchWaitSaving => 'بنسجّل الحضور…';

  @override
  String get punchWaitOffline => 'مفيش نت: بنحفظ على الموبايل…';

  @override
  String punchWaitSeconds(int seconds) {
    return '$seconds ث';
  }

  @override
  String get attendanceCheckOutAction => 'تسجيل الانصراف';

  @override
  String get attendanceCheckedIn => 'تم تسجيل الحضور';

  @override
  String get attendanceCheckedOut => 'تم تسجيل الانصراف';

  @override
  String get attendanceInside => 'داخل النطاق';

  @override
  String get attendanceOutside => 'خارج النطاق';

  @override
  String get attendanceInsideArea => 'داخل النطاق المسموح';

  @override
  String get attendanceOutsideArea => 'خارج النطاق المسموح';

  @override
  String get attendanceRecorded => 'تم التسجيل';

  @override
  String get attendanceFailed => 'فشل';

  @override
  String attendanceSiteDistance(Object distance, Object radius, Object site) {
    return '$site • يبعد $distance م • المسموح $radius م';
  }

  @override
  String get attendanceShowOnMap => 'اعرض على الخريطة';

  @override
  String get attendanceLedger => 'السجل';

  @override
  String get attendanceTodaySummary => 'ملخص اليوم';

  @override
  String get attendanceNoRecordsYet => 'لا توجد سجلات حضور حتى الآن.';

  @override
  String get attendancePermissionTitle => 'محتاجين إذن الموقع';

  @override
  String get attendancePermissionMessage =>
      'التطبيق محتاج يعرف موقعك عشان يتأكد إنك في مكان العمل. فعّل خدمة الموقع من الإعدادات وجرّب تاني.';

  @override
  String get attendanceMockLocationTitle => 'الموقع محاكى';

  @override
  String get attendanceMockLocationMessage =>
      'جهازك بيبلّغ إن الموقع الحالي محاكى (وهمي)، فمش اتحسّب حضور، والإدارة اتبلّغت بالمحاولة دي. تكرار المحاولة ممكن يأدي لخصم من الراتب. اقفل أي تطبيق أو إعداد بيحاكي الموقع، وجرّب تاني.';

  @override
  String get mockAlertsTitle => 'تنبيهات المحاكاة';

  @override
  String get mockAlertsEmpty => 'لا توجد محاولات محاكاة مسجّلة.';

  @override
  String get mockAlertsImmutableHint =>
      'التنبيهات سجلّ ثابت مش قابل للتعديل أو الحذف.';

  @override
  String mockAlertsReportedFix(Object lat, Object lng) {
    return 'الموقع المُبلَّغ (وهمي): $lat, $lng';
  }

  @override
  String get mockAlertsFakeLabel => 'موقع وهمي';

  @override
  String get mockAlertsAccuracyLabel => 'الدقة';

  @override
  String get drawerMockAlerts => 'تنبيهات المحاكاة';

  @override
  String get drawerMockAlertsSubtitle => 'محاولات محاكاة الموقع';

  @override
  String get attendanceServiceTitle => 'خدمة الموقع مقفولة';

  @override
  String get attendanceServiceMessage =>
      'شغّل خدمة الموقع عشان تسجّل حضورك. مش بنحفظ أي موقع وهي مقفولة.';

  @override
  String get attendanceNoSitesTitle => 'مفيش مواقع حضور مسجلة';

  @override
  String get attendanceNoSitesMessage =>
      'المسؤول لسه مضافش أي موقع حضور. تسجيل الحضور هيتاح بعد ما يضيفه.';

  @override
  String get attendanceOpenSettings => 'افتح الإعدادات';

  @override
  String get attendanceSavingLocal => 'بنحفظ على الجهاز…';

  @override
  String get attendanceSavedLocalTitle => 'اتحفظ على الجهاز';

  @override
  String get attendanceSavedLocalMessage =>
      'حضورك محفوظ على الموبايل وهيتزامن مع السيرفر لما النت يرجع.';

  @override
  String get attendanceSyncNow => 'مزامنة الآن';

  @override
  String get attendanceUnconfirmedTitle => 'التسجيل غير مؤكد';

  @override
  String get attendanceUnconfirmedMessage =>
      'معرفناش نتأكد إن تسجيلك وصل. محفظناش حاجة على الجهاز عشان مايحصلش تسجيل مكرر.';

  @override
  String get attendanceSyncing => 'بنزامن…';

  @override
  String get attendanceQueueTitle => 'حركات محفوظة على الجهاز';

  @override
  String attendanceQueuePending(Object count) {
    return '$count حركة محفوظة على الجهاز في انتظار المزامنة.';
  }

  @override
  String attendanceQueueReview(Object count) {
    return '$count حركة محتاجة مراجعة المسؤول';
  }

  @override
  String attendanceQueueReviewReason(Object count, Object reason) {
    return '$count حركة محتاجة مراجعة المسؤول: $reason';
  }

  @override
  String get attendanceReviewAndSync => 'مراجعة ومزامنة';

  @override
  String get attendanceReviewQueue => 'مراجعة القائمة';

  @override
  String get attendanceGettingPosition => 'بنجيب موقعك…';

  @override
  String attendanceWithinRadius(Object distance) {
    return 'داخل النطاق المسموح • $distance';
  }

  @override
  String attendanceOutsideRadius(Object distance, Object radius) {
    return 'خارج النطاق المسموح • $distance (المسموح: $radius م)';
  }

  @override
  String attendanceAccuracy(Object accuracy) {
    return 'دقة الـ GPS: ±$accuracy م';
  }

  @override
  String attendanceAccuracyPercent(Object accuracy, Object percent) {
    return 'دقة GPS: ±$accuracy م ($percent% دقة)';
  }

  @override
  String get attendanceBoundary => 'على حدود الموقع';

  @override
  String attendanceBoundaryRadius(Object distance, Object radius) {
    return 'على حدود النطاق • $distance (المسموح: $radius م)';
  }

  @override
  String attendanceRangeBoundary(Object distance, Object radius) {
    return 'إنت على حدود الموقع — بعد $distance متر عن حد الـ $radius متر. اقرب شوية وجرّب تاني.';
  }

  @override
  String attendanceRangeOutside(Object distance, Object radius, Object site) {
    return 'إنت برّه النطاق المسموح في $site (بعد $distance متر، المسموح $radius متر). ارجع جوه الموقع وجرّب تاني.';
  }

  @override
  String get attendanceSwipeRefresh => 'اسحب لتحديث موقعك';

  @override
  String get attendanceLocationSharing => 'مشاركة الموقع';

  @override
  String get attendanceLocationSharingNote =>
      'موقعك الحالي بيتشارك بس لما يوصلك طلب موقع معتمد.';

  @override
  String get attendanceLocationRequested => 'في طلب موقع — بنشارك…';

  @override
  String attendanceLastSharedAt(Object time) {
    return 'آخر مشاركة الساعة $time';
  }

  @override
  String attendanceCheckInLine(Object checkIn, Object checkOut) {
    return 'الحضور: $checkIn   الانصراف: $checkOut';
  }

  @override
  String attendanceSiteIn(Object site) {
    return 'دخول: $site';
  }

  @override
  String attendanceSiteOut(Object site) {
    return 'خروج: $site';
  }

  @override
  String get attendanceVerificationLabel => 'التحقق بالوجه';

  @override
  String get attendanceVerificationCheckIn => 'التحقق عند تسجيل الحضور';

  @override
  String get attendanceVerificationCheckOut => 'التحقق عند تسجيل الانصراف';

  @override
  String get attendanceVerificationNotAttempted => 'لم تتم المحاولة';

  @override
  String get attendanceVerificationFailed => 'فشل';

  @override
  String get attendanceVerificationVerified => 'تم التحقق';

  @override
  String get attendanceVerificationUnknownLegacy => 'غير مسجّل (سجل قديم)';

  @override
  String get attendanceVerificationRetiredNote =>
      'التحقق بالوجه متوقف. الحضور بيتأكد من خلال فحص الموقع بالـ GPS فقط، من غير التحقق من الهوية.';

  @override
  String get reportsPreviousPeriod => 'الفترة السابقة';

  @override
  String get reportsNoReportYet => 'مفيش تقرير لسه.';

  @override
  String get reportsNoReportHint => 'اسحب لتحديث الصفحة أو اختار فترة.';

  @override
  String get reportsExportIncompleteTitle => 'تصدير تقرير ممكن يكون ناقص؟';

  @override
  String reportsExportIncompleteBody(Object limit, Object period) {
    return 'تقرير $period وصل لحد $limit سجل، فممكن مايكونش فيه كل الحركات. الملف المصدر هيتعلّم إنه ممكن يكون ناقص.';
  }

  @override
  String get reportsExportAnyway => 'صدّر على أي حال';

  @override
  String get reportsPresent => 'حضور';

  @override
  String get reportsLate => 'تأخير';

  @override
  String get reportsHours => 'الساعات';

  @override
  String get reportsNoAttendanceInPeriod => 'مفيش حضور في الفترة دي.';

  @override
  String get reportsNoAttendanceHint => 'السجلات هتظهر هنا بعد تسجيل الحضور.';

  @override
  String reportsDetailsCount(Object count) {
    return 'التفاصيل ($count)';
  }

  @override
  String reportsLimitNotice(Object limit) {
    return 'وصلنا لحد $limit سجل — التقرير ممكن يكون ناقص. اختار فترة أقصر أو نطاق أضيق عشان تجيب الإجمالي كامل.';
  }

  @override
  String get reportsReview => 'مراجعة';

  @override
  String reportsDetailTimes(Object checkIn, Object checkOut, Object worked) {
    return 'الحضور: $checkIn   الانصراف: $checkOut   العمل: $worked';
  }

  @override
  String reportsDurationMinutes(Object minutes) {
    return '$minutes دقيقة';
  }

  @override
  String reportsDurationHours(Object hours, Object minutes) {
    return '$hours ساعة و$minutes دقيقة';
  }

  @override
  String get sitesAdd => 'إضافة موقع';

  @override
  String get sitesAdminOnly => 'إدارة مواقع الحضور متاحة للمسؤولين فقط.';

  @override
  String get sitesEmptyHint => 'ضيف أول موقع عشان تسجيل الحضور بالـ GPS يشتغل.';

  @override
  String sitesRadius(Object radius) {
    return 'النطاق $radius م';
  }

  @override
  String get sitesAccepting => 'بيستقبل تسجيل الحضور';

  @override
  String get sitesPaused => 'متوقف مؤقتًا';

  @override
  String get sitesEdit => 'تعديل الموقع';

  @override
  String get sitesSectionSite => 'الموقع';

  @override
  String get sitesNameHint => 'اسم الموقع (مثال: المقر الرئيسي)';

  @override
  String get sitesSectionLocation => 'الموقع الجغرافي';

  @override
  String get sitesLatHint => 'خط العرض (مثال: 30.050700)';

  @override
  String get sitesLngHint => 'خط الطول (مثال: 31.248900)';

  @override
  String get sitesMyLocation => 'موقعي الحالي';

  @override
  String get sitesPickOnMap => 'اختار من الخريطة';

  @override
  String get sitesGeofenceRadius => 'نطاق الموقع المسموح';

  @override
  String sitesRadiusHint(Object defaultRadius) {
    return 'النطاق بالمتر (فاضي = $defaultRadius م)';
  }

  @override
  String get sitesServicesOff => 'خدمة الموقع مقفولة. شغّلها الأول.';

  @override
  String get sitesPermissionDenied => 'تم رفض إذن الموقع.';

  @override
  String get sitesPermissionDeniedForever =>
      'إذن الموقع مرفوض نهائيًا. راجع إعدادات التطبيق.';

  @override
  String sitesLocationError(Object error) {
    return 'معرفناش نجيب موقعك. $error';
  }

  @override
  String get sitesMapTitle => 'حدد الموقع على الخريطة';

  @override
  String get sitesMapCenter => 'تمركز على موقعي';

  @override
  String sitesMapPin(Object lat, Object lng) {
    return 'الدبوس: $lat, $lng';
  }

  @override
  String get sitesMapHint => 'اضغط في أي مكان على الخريطة عشان تحرك الدبوس.';

  @override
  String get sitesMapUse => 'استخدم المكان ده';

  @override
  String get sitesMapPermissionDenied =>
      'صلاحية الموقع مرفوضة. فعّلها من إعدادات التطبيق.';

  @override
  String get sitesMapServicesOff => 'خدمات الموقع مقفولة.';

  @override
  String get devicesTitle => 'الأجهزة المرتبطة';

  @override
  String get devicesAdminOnly => 'إدارة الأجهزة متاحة للمسؤولين فقط.';

  @override
  String get devicesNoUsers => 'مفيش مستخدمين.';

  @override
  String get devicesBoundDevice => 'جهاز مرتبط';

  @override
  String get devicesNoDevice => 'مفيش جهاز مرتبط';

  @override
  String get devicesBound => 'مرتبط';

  @override
  String get devicesUnbound => 'غير مرتبط';

  @override
  String get devicesBindingUnknown => 'تاريخ الربط غير معروف';

  @override
  String devicesBoundOn(Object date) {
    return 'اتربط في $date';
  }

  @override
  String get devicesUnbind => 'فصل الجهاز';

  @override
  String get devicesUnbindTitle => 'تفصل الجهاز؟';

  @override
  String devicesUnbindMessage(Object name) {
    return '$name هيقدر يربط جهاز جديد مع أول تسجيل دخول. الخطوة دي مش هتترجع تلقائيًا.';
  }

  @override
  String get usersTitle => 'أعضاء الفريق';

  @override
  String get usersAdminOnly => 'إدارة المستخدمين متاحة للمسؤولين فقط.';

  @override
  String get usersEmptyTitle => 'مفيش مستخدمين لسه';

  @override
  String get usersEmptyHint => 'ضيف أول عضو في الفريق عشان تبدأ.';

  @override
  String get usersNoMatch => 'مفيش نتائج مطابقة للفلاتر';

  @override
  String get usersNoMatchHint => 'جرّب تمسح البحث أو الفلاتر.';

  @override
  String get usersSearchHint => 'ابحث بالاسم أو البريد أو رقم الموظف';

  @override
  String get devicesSearchHint => 'ابحث بالاسم أو البريد أو القسم أو الجهاز';

  @override
  String get usersName => 'الاسم';

  @override
  String get usersEmployeeId => 'رقم الموظف';

  @override
  String get usersDevice => 'الجهاز';

  @override
  String usersEditTooltip(Object name) {
    return 'تعديل $name';
  }

  @override
  String usersIdValue(Object id) {
    return 'الكود $id';
  }

  @override
  String get usersPersonal => 'البيانات الشخصية';

  @override
  String get usersAccess => 'صلاحيات الوصول';

  @override
  String get usersEmployeeIdTooShort => 'رقم الموظف قصير جدًا';

  @override
  String get usersSelfWarning => 'أنت بتعدل حسابك. لو عطّلته هتتقفل من النظام.';

  @override
  String get usersNoPasswordNote =>
      'مفيش كلمة مرور هنا: المستخدم بيوصله إيميل دعوة وبيختار كلمة مروره بنفسه أول مرة.';

  @override
  String get usersDeactivateOwnTitle => 'تعمل تعطيل لحسابك ده؟';

  @override
  String get usersDeactivateOwnMessage =>
      'هتتقفل من النظام فورًا وبيستدمن تاني يعيدلك الشغل.';

  @override
  String get usersDeactivate => 'تعطيل الحساب';

  @override
  String get trackingTitle => 'تتبع الفريق';

  @override
  String get trackingRefresh => 'تحديث الطلبات';

  @override
  String get trackingAdminOnly => 'عرض التتبع متاح للمسؤولين والمديرين فقط.';

  @override
  String get trackingNoEmployees => 'مفيش موظفين.';

  @override
  String get trackingRequestLocation => 'اطلب الموقع';

  @override
  String get trackingExpire => 'إنهاء الطلب';

  @override
  String get trackingNoRequestLine => 'مفيش طلب لسه.';

  @override
  String get trackingResponded => 'تم الرد';

  @override
  String get trackingWaiting => 'في انتظار الرد…';

  @override
  String get trackingExpired => 'انتهت المدة';

  @override
  String get trackingAnswered => 'تم الرد';

  @override
  String get trackingPending => 'قيد الانتظار';

  @override
  String get trackingNoRequest => 'مفيش طلب';

  @override
  String ticketsDeptTitle(Object department) {
    return 'تذاكر $department';
  }

  @override
  String get ticketsRefresh => 'تحديث التذاكر';

  @override
  String get ticketsNone => 'مفيش تذاكر';

  @override
  String ticketsNoneHint(Object department) {
    return 'تذاكر قسم $department هتظهر هنا.';
  }

  @override
  String get ticketsDeptLabel => 'القسم';

  @override
  String ticketsOverview(Object department) {
    return 'نظرة عامة على $department';
  }

  @override
  String ticketsStats(
    Object active,
    Object pending,
    Object resolved,
    Object total,
  ) {
    return '$total إجمالي  •  $pending قيد الانتظار  •  $active نشطة  •  $resolved تم حلها';
  }

  @override
  String ticketsReportedBy(Object name) {
    return 'بلاغ من $name';
  }

  @override
  String ticketsAssignedTo(Object name) {
    return 'مسند إلى $name';
  }

  @override
  String get ticketsStatusPending => 'قيد الانتظار';

  @override
  String get ticketsStatusInProgress => 'جاري التنفيذ';

  @override
  String get ticketsStatusResolved => 'تم الحل';

  @override
  String get ticketsStatusClosed => 'مغلق';

  @override
  String get overtimeTitle => 'العمل الإضافي';

  @override
  String get overtimeSubmit => 'تقديم عمل إضافي';

  @override
  String get overtimeDate => 'التاريخ';

  @override
  String get overtimeStart => 'وقت البداية';

  @override
  String get overtimeEnd => 'وقت النهاية';

  @override
  String get overtimeReason => 'السبب';

  @override
  String get overtimeSubmitting => 'جاري التقديم…';

  @override
  String get overtimeSubmitAction => 'تقديم';

  @override
  String get overtimeListTitle => 'جلسات العمل الإضافي';

  @override
  String get overtimeNowTitle => 'شغالين وقت إضافي دلوقتي';

  @override
  String get overtimeEmpty => 'لا توجد جلسات بعد.';

  @override
  String get overtimeApprove => 'موافقة';

  @override
  String get overtimeReject => 'رفض';

  @override
  String get overtimeApproved => 'موافق عليه';

  @override
  String get overtimeRejected => 'مرفوض';

  @override
  String get overtimePending => 'قيد الانتظار';

  @override
  String get overtimeNote => 'ملاحظة';

  @override
  String get overtimeStartAction => 'بدء العمل الإضافي';

  @override
  String get overtimeEndAction => 'إنهاء العمل الإضافي';

  @override
  String get overtimeStartedAt => 'بدأ في';

  @override
  String get overtimeSite => 'الموقع';

  @override
  String get overtimeInProgress => 'قيد التنفيذ';

  @override
  String get leaveTitle => 'الإجازة';

  @override
  String get leaveSubmit => 'طلب إجازة';

  @override
  String get leaveType => 'نوع الإجازة';

  @override
  String get leaveTypeAnnual => 'سنوية';

  @override
  String get leaveTypeSick => 'مرضية';

  @override
  String get leaveTypeUnpaid => 'بدون راتب';

  @override
  String get leaveTypeOther => 'أخرى';

  @override
  String get leaveStart => 'تاريخ البداية';

  @override
  String get leaveEnd => 'تاريخ النهاية';

  @override
  String get leaveReason => 'السبب';

  @override
  String get leaveSubmitting => 'جاري التقديم…';

  @override
  String get leaveSubmitAction => 'تقديم';

  @override
  String get leaveListTitle => 'طلبات الإجازة';

  @override
  String get leaveEmpty => 'لا توجد طلبات بعد.';

  @override
  String get leaveApprove => 'موافقة';

  @override
  String get leaveReject => 'رفض';

  @override
  String get leaveApproved => 'موافق عليه';

  @override
  String get leaveRejected => 'مرفوض';

  @override
  String get leavePending => 'قيد الانتظار';

  @override
  String get leaveNote => 'ملاحظة';

  @override
  String get zoneEditorTitle => 'Draw geofence zone';

  @override
  String get zoneEditorSave => 'حفظ المنطقة';

  @override
  String get zoneEditorNeedThreePoints => 'أضف 3 نقاط على الأقل';

  @override
  String zoneEditorVertexCount(Object count) {
    return '$count نقاط';
  }

  @override
  String zoneEditorArea(Object area) {
    return '$area م²';
  }

  @override
  String get zoneEditorUndo => 'تراجع';

  @override
  String get zoneEditorClear => 'مسح';

  @override
  String get zoneEditorDeleteVertex => 'حذف النقطة';

  @override
  String get sitesZoneType => 'نوع المنطقة';

  @override
  String get sitesZoneCircle => 'دائرة (نصف قطر)';

  @override
  String get sitesZonePolygon => 'مضلّع (مرسوم)';

  @override
  String get sitesDrawZone => 'رسم المنطقة على الخريطة';

  @override
  String sitesZoneVertices(Object count) {
    return '$count نقاط مرسومة';
  }

  @override
  String get sitesZone => 'النطاق';

  @override
  String get sitesZoneOnMap => 'نطاق الموقع على الخريطة';

  @override
  String get updateRequiredTitle => 'تحديث مطلوب';

  @override
  String get updateRequiredBody =>
      'هذا الإصدار من التطبيق لم يعد مدعومًا. من فضلك ثبّت الإصدار الجديد لتتمكن من تسجيل الحضور.';

  @override
  String get updateNow => 'تحديث الآن';

  @override
  String get updateCheckAgain => 'تحقق مرة أخرى';

  @override
  String get updatePatchTitle => 'يوجد تحديث جاهز';

  @override
  String get updatePatchDownloadingBody =>
      'جارٍ تنزيل تحديث مطلوب. لن يستغرق ذلك سوى لحظات.';

  @override
  String get updatePatchReadyBody =>
      'تم تنزيل التحديث. أغلق التطبيق تمامًا ثم افتحه مرة أخرى للمتابعة.';

  @override
  String get updatePatchFailedBody =>
      'تعذّر تنزيل التحديث. تحقق من اتصالك بالإنترنت وحاول مرة أخرى.';

  @override
  String get updatePatchReopen => 'أغلق التطبيق وافتحه مرة أخرى';

  @override
  String get updateOpenFailed =>
      'تعذّر فتح رابط التحديث. حاول مرة أخرى أو اطلب أحدث نسخة من المسؤول.';

  @override
  String updateCurrentVersion(String version) {
    return 'الإصدار الحالي: $version';
  }

  @override
  String updateRequiredVersion(String version) {
    return 'الإصدار المطلوب: $version';
  }

  @override
  String get faceTitle => 'التحقق من الوش';

  @override
  String get faceConsentBody =>
      'شركتك بتتحقق من وشك وقت الحضور والانصراف. هنسجّل بصمة وشك مرة واحدة: أرقام بس، من غير أي صورة. محدش يشوفها غيرك وأدمن شركتك، والأدمن يقدر يمسحها.';

  @override
  String get faceConsentAgree => 'موافق';

  @override
  String get faceCancel => 'إلغاء';

  @override
  String get faceLookAtCamera => 'بص للكاميرا';

  @override
  String get faceBlink => 'ارمش مرة';

  @override
  String get faceTurnLeft => 'لف راسك ناحية شمالك وارجع';

  @override
  String get faceTurnRight => 'لف راسك ناحية يمينك وارجع';

  @override
  String get faceHoldStill => 'اثبت شوية…';

  @override
  String faceRetry(int attempt, int total) {
    return 'مطابقتش. جرّب تاني ($attempt من $total)';
  }

  @override
  String get faceEnrolled => 'وشك اتسجّل';

  @override
  String get faceBlocked => 'التحقق من الوش فشل، فالحضور متسجلش.';

  @override
  String get faceUnavailable =>
      'مفيش بصمة وش محفوظة على الجهاز ده، فالحضور هيتسجل من غير تحقق من الوش.';

  @override
  String get faceEnrollFailed => 'مقدرناش ناخد وشك. جرّب تاني في إضاءة أحسن.';

  @override
  String get faceCameraError => 'الكاميرا مفتحتش.';

  @override
  String faceSamples(int done, int total) {
    return 'بناخد لقطة $done من $total';
  }

  @override
  String get faceLookStraight => 'بص للكاميرا على طول';

  @override
  String get facePoseLeft => 'لف وشك بالراحة ناحية شمالك';

  @override
  String get facePoseRight => 'لف وشك بالراحة ناحية يمينك';

  @override
  String get facePoseUp => 'ارفع راسك لفوق شوية';

  @override
  String get facePoseDown => 'نزّل راسك لتحت شوية';

  @override
  String get faceHintNoFace => 'دخّل وشك جوه الدايرة';

  @override
  String get faceHintManyFaces => 'لازم شخص واحد بس قدام الكاميرا';

  @override
  String get faceHintTooFar => 'قرّب شوية';

  @override
  String get faceHintTooClose => 'بعّد شوية';

  @override
  String get faceHintOffCenter => 'خلّي وشك في نص الدايرة';

  @override
  String get faceHintEyesClosed => 'فتّح عينيك';

  @override
  String faceMovement(int n, int total) {
    return 'حركة $n من $total';
  }

  @override
  String get faceSpoof => 'ده شكله صورة أو شاشة. استخدم وشك الحقيقي.';

  @override
  String get faceEnrollTitle => 'تسجيل بصمة الوش';

  @override
  String get faceEnrollTips =>
      'خليك في مكان منوّر، اقلع نضارة الشمس أو الماسك، وامسك الموبايل قدام وشك.\n\n1. بص للكاميرا على طول واثبت لحد ما الدايرة تبدأ تتملي.\n2. لف راسك شوية لأي ناحية، زي ما تكون بتبص على كتفك، واثبت ثانيتين.\n3. لف للناحية التانية واثبت ثانيتين.\n\nالشاشة هتقولك تلف أكتر ولا تثبت. كله بياخد أقل من دقيقة.';

  @override
  String get faceDemoStraight => '1. بص للكاميرا على طول';

  @override
  String get faceDemoSide => '2. لف راسك شوية لأي ناحية واثبت';

  @override
  String get faceDemoOther => '3. وبعدين للناحية التانية واثبت';

  @override
  String get faceTurnAnySide =>
      'لف راسك شوية يمين أو شمال، زي ما تكون بتبص على كتفك، واثبت';

  @override
  String get faceTurnOtherSide => 'تمام! دلوقتي لف للناحية التانية واثبت';

  @override
  String get faceAdviceTurnMore => 'لف أكتر شوية…';

  @override
  String get faceAdviceTurnLess => 'كده كتير، ارجع شوية';

  @override
  String get faceAdviceOtherWay => 'لأ، الناحية التانية';

  @override
  String get faceAdviceHold => 'حلو كده، اثبت…';

  @override
  String get faceVerified => 'تم التحقق من وشك';

  @override
  String get faceUnavailableBlocked =>
      'مفيش بصمة وش محفوظة على الجهاز ده وإنت مش متصل بالنت. اتصل وجرّب تاني.';

  @override
  String get faceSettingsTitle => 'إعدادات بصمة الوش';

  @override
  String get faceSettingsSubtitle => 'التحقق بالوش في الحضور والانصراف';

  @override
  String get faceRequiredLabel => 'اطلب بصمة الوش في كل حضور وانصراف';

  @override
  String get faceThresholdLabel => 'درجة صرامة المطابقة';

  @override
  String get faceThresholdHelp =>
      'كل ما تعلّيها المطابقة تبقى أصعب: الشبيه ميعديش، بس الموظف ممكن يعيد أكتر.';

  @override
  String get faceFailModeLabel => 'بعد 3 محاولات فاشلة';

  @override
  String get faceFailReview => 'يتسجل الحضور ويتعلّم للمراجعة';

  @override
  String get faceFailBlock => 'يترفض الحضور ومايتسجلش';

  @override
  String get faceSettingsSave => 'حفظ';

  @override
  String get faceSettingsSaved => 'اتحفظ';

  @override
  String get myFaceTitle => 'بصمة وشي';

  @override
  String get myFaceSubtitle => 'سجّل وشك أو جرّبه';

  @override
  String get myFaceNotEnrolled => 'وشك لسه متسجلش.';

  @override
  String get myFaceEnrolled => 'وشك متسجّل.';

  @override
  String get myFaceEnrollAction => 'سجّل وشي';

  @override
  String get myFaceVerifyAction => 'جرّب التحقق';

  @override
  String get myFaceDeleteAction => 'امسح وسجّل من جديد';

  @override
  String get myFaceDeleteConfirm => 'امسح';

  @override
  String get myFaceDeleteBody => 'بصمة وشك هتتمسح، وتقدر تسجّل تاني على طول.';

  @override
  String get myFaceAskAdmin =>
      'لو عايز تسجّل من جديد، اطلب من الأدمن يمسح بصمتك.';

  @override
  String myFaceMatch(String score) {
    return 'مطابق (النتيجة $score)';
  }

  @override
  String myFaceNoMatch(String score) {
    return 'مش مطابق (النتيجة $score)';
  }

  @override
  String get faceStarting =>
      'بنجهّز الكاميرا ونحمّل نموذج الوش (أول مرة ممكن تاخد دقيقة)…';

  @override
  String get faceStartRetry => 'جرّب الكاميرا تاني';
}
