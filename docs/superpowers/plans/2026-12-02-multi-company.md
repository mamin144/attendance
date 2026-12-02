# Multi-company (شركتين على قاعدة واحدة) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** All company data lives under `companies/{companyId}/...`, an `owner` role manages companies and can switch between them, and the separation is enforced by Firestore/Storage rules.

**Architecture:** A static `CompanyScope` holds the active company id/name. A `FirebaseFirestore` extension (`companyCollection(name)`) builds every company path from it; services swap `collection(X)` for `companyCollection(X)`. `users/{uid}` stays top-level with a new `companyId` field; the session resolves the scope after sign-in (owner goes through a company picker). Offline events store their `companyId` and sync to that company regardless of the current scope.

**Tech Stack:** Flutter 3.47 / Dart, cloud_firestore, firebase_storage, flutter_bloc, sqflite (offline), Firebase CLI 15.37.

**Spec:** `docs/superpowers/specs/2026-12-02-multi-company-design.md`

## Global Constraints

- Firebase project: `attendance-c4f81`. App id: `com.example.attendance`.
- Company data path: `companies/{companyId}/<collection>`; collection names stay as in `AppConstants` (`attendance`, `attendance_sites`, `location_requests`, `attendance_review_requests`, `faceProfiles`, `tasks`, `tickets`, `posts`, `channels`, `system`).
- `users/{uid}` stays top-level; new field `companyId` (String, null only for `owner`).
- Roles: `owner | admin | hr | manager | employee`. `owner` can only be created from the Firebase console; inside a company the owner has full admin rights.
- Storage paths start with `companies/{companyId}/`.
- Company identity = name only (no per-company logo/colours). Login screen keeps "Attendance".
- No Cloud Functions, no Blaze-only features.
- Every user-visible string the plan adds is Arabic-first where the surrounding screen is Arabic; keep the existing theme widgets (`AppScaffold`, `SectionHeader`, `AppFeedback`).
- Commands run from `D:\Default Project\attendance` with `PATH` including `/c/flutter/bin`.

## Review Focus

1. **Owner switches company while offline events from company A are still queued** → they must sync to A, never to B. Test in Task 6 (`offline event keeps its company after scope switch`).
2. **A user doc without `companyId` (non-owner)** → sign-in must end with a clear Arabic error and sign-out, not a crash or an empty shell. Test in Task 4 (`non-owner without companyId is rejected`).
3. **Any `users` list query without the `companyId` filter** → would be denied by rules in production and silently show nothing. Guard test in Task 3 (`user list queries filter by company`) that scans `lib/` for `collection(AppConstants.usersCollection)` / `collection('users')` queries lacking `companyId`.
4. **Service called before a scope is set** (e.g. a cubit created during startup) → must throw a clear `StateError('No active company')`, never write to the root. Test in Task 1.
5. **Company admin tries to create a user with `role: owner` or another company's id** → UI never offers it and rules deny it. Tests in Task 5 (UI) and Task 8 (rules guard).

---

### Task 0: Git baseline

**Files:** whole folder.

- [ ] **Step 1:** `git init -b master` in `D:\Default Project\attendance`; confirm `.gitignore` excludes `build/`, `.dart_tool/`.
- [ ] **Step 2:** `flutter test` once to record the baseline (note any pre-existing failures in the commit message; do not fix them here).
- [ ] **Step 3: Commit**

```bash
git add -A
git commit -m "chore: baseline of attendance app (rebranded, new Firebase project)"
```

---

### Task 1: CompanyScope + Firestore helpers

**Files:**
- Create: `lib/core/company/company_scope.dart`
- Modify: `lib/core/config/constants.dart` (add `companiesCollection = 'companies'`, `UserRole.owner = 'owner'`; `UserRole.all` stays the four assignable roles — owner is NOT in it)
- Test: `test/core/company_scope_test.dart`

**Interfaces — Produces:**
```dart
class CompanyScope {
  static String? get currentId;
  static String? get currentName;
  static String get requireId;          // throws StateError('No active company')
  static void set({required String id, required String name});
  static void clear();
  static Stream<String?> get changes;   // emits id on set/clear
}
extension CompanyFirestore on FirebaseFirestore {
  DocumentReference<Map<String, dynamic>> companyDocFor(String companyId);
  DocumentReference<Map<String, dynamic>> get companyDoc;          // uses requireId
  CollectionReference<Map<String, dynamic>> companyCollection(String name);
  CollectionReference<Map<String, dynamic>> companyCollectionFor(String companyId, String name);
}
String companyStoragePath(String companyId, String rest); // 'companies/$companyId/$rest'
```

- [ ] **Step 1: Write failing tests** — `requireId throws StateError when unset`; `companyPath('A', 'attendance') == 'companies/A/attendance'` (the extension delegates to this pure function, so no Firebase is needed in the test); `companyPath rejects empty or slash-containing ids` (throws `ArgumentError`); `set then clear emits [A, null] on changes`; `companyStoragePath('A','chat/x.png') == 'companies/A/chat/x.png'`.
- [ ] **Step 2:** `flutter test test/core/company_scope_test.dart` → FAIL (missing file).
- [ ] **Step 3:** Implement. Add pure `String companyPath(String companyId, String collection)` so path logic is testable without Firebase.
- [ ] **Step 4:** Run test → PASS.
- [ ] **Step 5:** Commit `feat: add CompanyScope and company path helpers`.

---

### Task 2: Company-scoped attendance services

**Files (Modify):** `attendance_service.dart`, `sites/service/site_service.dart`, `tracking/service/tracking_service.dart`, `reports/service/reports_service.dart`, `offline/attendance_tx_store.dart`, `offline/attendance_review_store.dart`, `offline/attendance_review_service.dart` (Storage ref), `tracking/view/tracking_position_map_view.dart`, `review/view/attendance_review_view.dart` — every `collection(AppConstants.<company collection>)` → `companyCollection(...)`; every Storage ref → `companyStoragePath(CompanyScope.requireId, <old path>)`.
- `AttendanceTxStore` / `AttendanceReviewStore` gain an explicit `companyId` parameter on the methods the sync path calls (they must not read `CompanyScope`; see Task 6). Signature: `FirestoreAttendanceTxStore({FirebaseFirestore? firestore})` unchanged; methods take `{required String companyId}` and use `companyCollectionFor`.
- Test: update existing tests under `test/attendance/**` to call `CompanyScope.set(id: 'A', name: 'A')` in `setUp` and `CompanyScope.clear()` in `tearDown`; add `test/core/company_paths_guard_test.dart`.

- [ ] **Step 1: Write failing guard test** `no root company collections in lib` — reads every `.dart` under `lib/` and fails if it finds `.collection(AppConstants.X)` or `.collection('X')` for X in the company collection list, outside `lib/core/company/`.
- [ ] **Step 2:** Run → FAIL listing the files.
- [ ] **Step 3:** Convert the attendance files listed above.
- [ ] **Step 4:** `flutter test test/attendance test/sites` → PASS (guard test still fails only for Task 3 files).
- [ ] **Step 5:** Commit `feat: scope attendance data to the active company`.

---

### Task 3: User queries (chat/tasks/tickets/feed stay as dead code)

> **User decision (2026-12-02):** chat, tickets, feed and tasks will not be used — leave their code untouched as dead code. Only the attendance features matter. So this task only filters the admin users list (`auth_service.dart`) by `companyId`, the guard tests exempt `lib/features/{chat,tasks,tickets,feed}/`, and Task 8 denies all access to the root `posts`, `tasks`, `tickets`, `channels`, `system` collections.

~~Original scope below kept for reference.~~

**Files (Modify):** `tasks/service/tasks_service.dart`, `tickets/service/tickets_service.dart` (counter → `companyCollection('system').doc('ticketCounter')`), `feed/service/feed_service.dart`, `chat/service/chat_service.dart`, `chat/service/storage_service .dart`, `chat/view/group_info_view.dart`, `auth/service/auth_service.dart` (user list).
- Every query that LISTS users adds `.where('companyId', isEqualTo: CompanyScope.requireId)` (auth_service user list, chat member search, tasks user picker). Single-doc reads `users/{uid}` unchanged.
- Test: `test/core/company_paths_guard_test.dart` (from Task 2) + new `user list queries filter by company` in the same file: any statement chaining `collection(...users...)` followed by `.snapshots()`/`.get()` without `doc(` must contain `companyId` within the chain.

- [ ] **Step 1:** Add the user-query guard test → FAIL.
- [ ] **Step 2:** Convert files.
- [ ] **Step 3:** `flutter test` (full) → guard tests PASS; fix fakes in `test/` that construct these services.
- [ ] **Step 4:** Commit `feat: scope tasks, tickets, feed and chat to the active company`.

---

### Task 4: User model + session resolves the company

**Files:**
- Modify: `lib/features/auth/model/user_model.dart` — add `final String? companyId;` (read/write `companyId`), `bool get isOwner => role == UserRole.owner;`, and `isAdmin` returns true for owner too (`role == 'admin' || isOwner`).
- Modify: `lib/features/auth/cubit/auth_session_cubit.dart` + `auth_session_state.dart` — new state `AuthSessionNeedsCompany(UserModel owner)`. After the existing gates in `_resolve`: owner → emit `AuthSessionNeedsCompany` (remembering the last choice is added in Task 6). Non-owner with null/empty `companyId` → sign out and emit `AuthSessionGateError('الحساب ده مش مربوط بأي شركة. كلّم الأدمن.')`. Non-owner with companyId → load `companies/{id}` name, `CompanyScope.set`, emit signed-in. Sign-out → `CompanyScope.clear()`.
- Modify: `lib/features/auth/view/login_view.dart` + `auth_session_gate.dart` — route `AuthSessionNeedsCompany` to `RouteName.companyPicker` (new, Task 5).
- Create: `lib/core/company/company_repository.dart` — `Future<CompanyInfo?> load(String id)`, `Stream<List<CompanyInfo>> watchAll()`, `Future<CompanyInfo> create(String name)`; `class CompanyInfo { final String id; final String name; }`. No new dependency.
- Tests: `test/auth/company_session_test.dart` — `employee with companyId sets scope and signs in`; `non-owner without companyId is rejected` (state is GateError with that Arabic text, sign-out called); `owner without remembered company needs picker`; `sign-out clears scope`.

- [ ] **Step 1:** Write the 4 failing tests (inject `CompanyRepository` fake into `AuthSessionCubit`).
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement model + cubit + repository.
- [ ] **Step 4:** Run → PASS; run `test/auth` + `test/core/app_router_*` → PASS.
- [ ] **Step 5:** Commit `feat: resolve active company on sign-in`.

---

### Task 5: Owner screens (picker, companies admin, switch, name in shell)

**Files:**
- Create: `lib/features/company/view/company_picker_view.dart` — list from `CompanyRepository.watchAll()`; tap → `CompanyScope.set`, `pushNamedAndRemoveUntil(RouteName.appShell)` (rebuilds all cubits). Empty list → message + button to companies admin.
- Create: `lib/features/company/view/companies_admin_view.dart` — list, "إضافة شركة" (name field, `create`), per-company "إنشاء أدمن" opening the existing user-provisioning form preset to `role: admin` and that `companyId`.
- Modify: `auth_service.dart` `provisionManagedUser({..., required String companyId})` writes `companyId`; the admin users screen passes `CompanyScope.requireId` (not user-editable). Role dropdown uses `UserRole.all` (no owner).
- Modify: `route_name.dart` (`companyPicker = '/companyPicker'`, `companiesAdmin = '/companiesAdmin'`), `app_router.dart` (owner-only guard for both, like the existing admin guard).
- Modify: `drawer_widgets.dart` `_DrawerHeader` — shows `CompanyScope.currentName`; for owner add rows "تبديل الشركة" → picker and "الشركات" → companies admin.
- Tests: `test/company/company_picker_view_test.dart` (`tapping a company sets scope and opens shell`), `test/company/companies_admin_view_test.dart` (`adding a company calls create with trimmed name`; `role list never contains owner`), `test/core/app_router_admin_guard_test.dart` add `non-owner cannot open companiesAdmin`.

- [ ] **Step 1:** Failing widget tests.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run → PASS.
- [ ] **Step 5:** Commit `feat: owner company picker and companies admin`.

---

### Task 6: Offline queue carries companyId

**Files:**
- Modify: `offline/offline_database.dart` — `latestVersion = 5`; migration 5: `ALTER TABLE offline_events ADD COLUMN companyId TEXT`, `ALTER TABLE offline_session ADD COLUMN companyId TEXT`, `ALTER TABLE offline_session ADD COLUMN companyName TEXT`, `ALTER TABLE cached_sites ADD COLUMN companyId TEXT`; `onCreate` schema includes them.
- Modify: `offline_event.dart` (`final String? companyId;` + map), `offline_capture.dart` (stores `CompanyScope.requireId`), `offline_session_store.dart` (`OfflineSession.companyId` + `companyName`, offline startup calls `CompanyScope.set` from it; the owner's picker also saves its choice here, and `AuthSessionCubit` uses a saved owner choice to skip the picker when that company doc still loads), `site_cache_store.dart` (cache per company; reading filters by current company), `offline_sync.dart` (writes via `companyCollectionFor(event.companyId ?? session.companyId, ...)` and Storage via `companyStoragePath(event.companyId, ...)`; event with no resolvable company → `failed` with lastError `missing companyId`, never written).
- Tests: extend `test/attendance/offline/offline_queue_test.dart` (`migration 4→5 keeps rows and adds companyId`), `offline_sync_test.dart` (`offline event keeps its company after scope switch`: capture under A, `CompanyScope.set(B)`, sync → fake tx store received `companyId: 'A'`), `offline_bootstrap_test.dart` (`offline start restores company scope from session`), `test/auth/company_session_test.dart` (`owner with a saved company that still exists skips the picker`; `owner with a saved company that was deleted gets the picker`).

- [ ] **Step 1:** Failing tests.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `flutter test test/attendance/offline` → PASS.
- [ ] **Step 5:** Commit `feat: offline events remember their company`.

---

### Task 7: Company name in reports

**Files:** `reports/export/excel_report_writer.dart` (title `'$companyName — Attendance Report'`, summary likewise; `companyName` passed in from `ReportExportService`, which reads `CompanyScope.currentName`), `report_export_naming.dart` unchanged.
- Tests: update `test/attendance/reports/excel_export_test.dart` expected title to `'Co A — Attendance Report'`; `test/branding/release_identity_test.dart` assertion on `_title` updated accordingly.

- [ ] **Step 1:** Update tests → FAIL. **Step 2:** Implement. **Step 3:** `flutter test test/attendance/reports test/branding` → PASS. **Step 4:** Commit `feat: show company name on reports`.

---

### Task 8: Firestore + Storage rules

**Files:**
- Modify: `firestore.rules` — helpers `isOwner()`, `myCompany()`; `isAdmin()` becomes `role in ['admin','owner']`. All existing blocks except `users` move inside `match /companies/{companyId} { function inCompany() { return isOwner() || myCompany() == companyId; } ... }` and every `allow` gains `inCompany() &&`. Add `match /companies/{companyId}` doc: read `inCompany()`, write `isOwner()`.
- `users/{uid}`: read = self || owner || `resource.data.companyId == myCompany()`; create by owner, or by admin when `request.resource.data.companyId == myCompany() && request.resource.data.role != 'owner'`; `companyId` added to `touchesProtectedUserFields()`; any write setting `role == 'owner'` denied for non-owners.
- Delete `firestore.rules.draft` (stale copy of the old project).
- Create: `storage.rules` — `match /companies/{companyId}/{allPaths=**}`: read/write if signed in and (`firestore.get(/databases/(default)/documents/users/$(request.auth.uid)).data.role == 'owner'` or `.companyId == companyId`); everything else denied.
- Modify: `firebase.json` add `"storage": {"rules": "storage.rules"}`.
- Test: `test/core/rules_guard_test.dart` (static, no emulator — Java is not installed): `every allow under companies has inCompany`, `admin cannot grant owner` (rules text contains the `role != 'owner'` create condition), `companyId is protected`, `storage rules only allow companies paths`.

- [ ] **Step 1:** Failing guard tests. **Step 2:** Rewrite rules. **Step 3:** Tests PASS + `firebase deploy --only firestore:rules,storage --project attendance-c4f81 --dry-run` compiles. **Step 4:** Commit `feat: enforce company isolation in rules`.

---

### Task 9: Bootstrap + deploy + manual isolation check (needs the user)

- [ ] **Step 1:** Ask the user to: create the owner in Authentication; enable Email/Password, Firestore, Storage (if not yet). Then create `users/{ownerUid}` `{role: 'owner', name, email, status: 'active', createdAt}` (via console, or by Claude with the Firebase CLI only after the user confirms).
- [ ] **Step 2:** With the user's go-ahead: `firebase deploy --only firestore:rules,storage --project attendance-c4f81`.
- [ ] **Step 3:** Run the web app (`flutter run -d chrome`), owner creates "Company A" + "Company B" and an admin for each; each admin creates one employee.
- [ ] **Step 4:** Manual checks (record results in `docs/superpowers/specs/...` as a short checklist): employee A sees only A sites/records; admin A's users list has no B users; owner switches A↔B; offline check-in under A syncs into `companies/A/attendance`.
- [ ] **Step 5:** Commit any fixes; commit `docs: multi-company verification notes`.

---

### Task 10: GitHub Pages hosting (like gawda)

- [ ] **Step 1:** Ask the user for the repo name and public/private (Pages on private needs a paid GitHub plan).
- [ ] **Step 2:** Create repo with `gh repo create <name> --source . --push` (after confirmation).
- [ ] **Step 3:** `flutter build web --release --base-href /<name>/`; publish `build/web` to `gh-pages` (`git worktree add` of an orphan `gh-pages` branch, copy, commit, push); add `.nojekyll`.
- [ ] **Step 4:** `gh api repos/<owner>/<name>/pages -X POST -f "source[branch]=gh-pages" -f "source[path]=/"`; add `<owner>.github.io` to Firebase Auth → Authorized domains (user does it in the console, or CLI after confirmation).
- [ ] **Step 5:** Open the URL, sign in as the owner, confirm the PWA loads and location permission prompts over HTTPS.

---

## Next phase (separate design, not in this plan)

Face verification (on-device detection + blink liveness + embedding match, free), profiles in `companies/{companyId}/faceProfiles/{uid}`.
