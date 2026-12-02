# Attendance Replan — Design Document

> **Status:** Final Design — Locked
> **Scope:** Attendance feature only
> **Architecture:** Flutter + Firebase Firestore + Cubit/MVVM
> **Hard Constraint:** 100% free tier — Firebase/Firestore Spark
> **Implementation Rule:** Do not refactor, delete, migrate, or improve unrelated features.

---

# 1. Understanding Summary

The project will replan the **attendance feature only**.

The user-facing application will expose only:

* Login
* Attendance

Existing features such as tasks, tickets, feed, chat, and profile remain in the codebase but are hidden through the router/shell. They must **not be deleted**.

The attendance system will support:

* Multiple manually managed attendance sites.
* GPS-only check-in/check-out.
* On-demand employee location tracking.
* Automatic location response from the employee app.
* Device binding to prevent unauthorized device usage.
* Anomaly detection.
* Weekly/monthly attendance reports.
* Admin and manager access with strict department boundaries.
* Full compatibility with Firestore Spark free-tier limits.

Existing photo/face functionality remains in the codebase behind:

```text
requirePhoto = false
```

It is disabled for the current GPS-only test and must not be deleted.

---

# 2. Non-Negotiable Constraints

## 2.1 Free Tier

The entire implementation must remain compatible with the Firebase/Firestore Spark free tier.

No implementation may introduce unnecessary:

* Writes
* Reads
* Realtime listeners
* Polling
* Background writes
* Continuous location streaming
* Unbounded collection reads

Any new Firestore query, listener, or write pattern must be evaluated for its impact on Spark quotas.

### Explicitly prohibited unless the design is changed and approved

* Continuous GPS streaming.
* Periodic background location writes.
* Cloud Functions introduced solely for aggregation.
* New backend services.
* Unbounded Firestore reads.
* Unnecessary duplicated writes.
* New collections when an existing document structure is sufficient.

---

# 3. Scope Boundary

## In Scope

* Attendance sites.
* GPS attendance validation.
* Check-in/check-out.
* Device binding.
* On-demand tracking.
* Location request/response.
* Reports.
* Anomaly detection.
* Attendance-related security rules.
* Attendance UI.
* Login/device validation.
* Hiding unrelated features.
* Attendance tests.

## Out of Scope

* Rebuilding the authentication system.
* Rebuilding unrelated features.
* Deleting old features.
* Refactoring unrelated code.
* Continuous live tracking.
* Face recognition.
* Selfie verification.
* Cloud Functions for aggregation.
* Shift-management system.
* Payroll.
* Leave management.

Existing unrelated code should remain untouched unless a direct dependency makes a minimal change necessary.

---

# 4. Phase 0 — Codebase Audit

Before modifying code, the implementation agent must inspect the existing project.

No implementation should begin before this audit.

Inspect:

* Project structure.
* Firebase configuration.
* Firestore collections.
* Firestore security rules.
* Existing authentication flow.
* User/role model.
* Department model.
* Existing attendance model.
* Existing attendance service/repository.
* Existing geolocation implementation.
* Existing permission handling.
* Existing router/shell.
* Cubit/MVVM conventions.
* Existing state-management patterns.
* Existing UI conventions.
* Existing tests.
* Existing mocks.
* Installed `device_info_plus` version.
* Existing `device_info_plus` usage.
* Existing Firebase package versions.

The agent must follow the existing project conventions instead of inventing a new architecture.

The audit must produce a concise implementation map before major changes begin.

---

# 5. Roles and Access Model

There are three relevant roles:

### Admin

Can:

* Create/edit/deactivate attendance sites.
* View all attendance records.
* View all tracking information.
* Request employee locations.
* View reports.
* Manage device bindings.
* Unbind/reset employee devices.

### Manager

Can:

* View attendance/tracking/report data for their own department only.
* Request location from employees within their department.
* View reports for their department.

Managers must not gain access to another department by manipulating:

* UI filters.
* User IDs.
* Document IDs.
* Query parameters.

Department restrictions must be enforced at the **Firestore security-rule level**, not only in the UI.

### Employee

Can:

* View their own attendance.
* Check in.
* Check out.
* Respond automatically to valid location requests.
* Read only their own location request state as required for automatic response.

Employees cannot:

* Create attendance sites.
* Modify attendance sites.
* Request another employee's location.
* Read another employee's attendance.
* Modify their device binding.
* Access manager/admin tracking data.

---

# 6. Assumptions

* Managers are restricted to their own department.
* Employee consent for automatic location responses is collected during account setup.
* A persistent notice is displayed while automatic location tracking functionality is enabled.
* Existing attendance `status` semantics remain the source of truth for attendance status.
* Exact late-arrival threshold will reuse existing semantics unless implementation inspection shows a required clarification.
* Checkout at a different site from check-in is allowed.
* Checkout records the checkout site independently.
* Device identity uses platform-supported identifiers through `device_info_plus`.
* MAC addresses must never be used.
* Factory reset or OS-level changes may change the device identifier; admin unbind flow handles this.
* GPS may drift near site boundaries.
* Nearest-site-wins is the deterministic rule when multiple active sites overlap.

---

# 7. Rejected Alternatives

## Continuous Live Streaming

Rejected.

Example of the rejected design:

* GPS ping every 60 seconds.

Reason:

It creates unnecessary Firestore writes and threatens Spark quota limits.

The system uses on-demand tracking instead.

---

## MAC Address Binding

Rejected.

Modern Android/iOS environments do not provide a reliable application-level MAC address.

Device binding must use supported OS/device identifiers.

---

## Selfie/Face Verification

Rejected for this phase.

The current test is intentionally GPS-only.

Existing photo/face code remains behind:

```text
requirePhoto = false
```

---

## Cloud Functions for Reports

Rejected for initial implementation.

Reports will use bounded client-side aggregation.

Cloud Functions may only be introduced later if the architecture is explicitly re-approved.

---

## Deleting Hidden Features

Rejected.

Existing tasks, tickets, feed, chat, and profile functionality remains in the codebase.

Only routing/shell visibility changes.

---

# 8. Data Model

## 8.1 `attendance_sites/{siteId}`

Fields:

```text
name: string
latitude: number
longitude: number
radiusMeters: number
isActive: bool
createdBy: string
createdAt: timestamp
```

Rules:

* `radiusMeters` defaults to 100m unless explicitly configured.
* Only admins can create/edit/deactivate sites.
* Hard deletion is not allowed.
* Inactive sites never validate attendance.
* Site documents are never physically deleted by application code.

The site name stored in attendance records is a **historical snapshot**, not a live reference.

---

# 8.2 Attendance Records

The existing attendance structure must be preserved as much as possible.

Site information must distinguish check-in and check-out locations when they differ.

Preferred structure:

```text
checkInSiteId: string?
checkInSiteName: string?

checkOutSiteId: string?
checkOutSiteName: string?
```

If the existing attendance model already contains equivalent separate location fields, reuse them rather than introducing duplicate fields.

For old records:

* Site fields remain nullable.
* Historical records must continue to display correctly.
* No unnecessary migration is required.

The existing:

```text
distanceFromOffice
```

field may retain its name for backward compatibility.

Its new semantics are:

> Distance from the matched attendance site.

Do not rename it solely for semantic cleanup unless the existing model makes the change necessary.

---

# 8.3 `location_requests/{userId}`

Use one live document per employee.

The document is overwritten rather than accumulating historical request documents.

Fields:

```text
requestedBy: string
requestedAt: timestamp
status: string
lastKnownLocation: GeoPoint?
respondedAt: timestamp?
```

Allowed request states:

```text
pending
responded
expired
```

Only one active request may exist for an employee.

The employee application must automatically respond only to a **new/current pending request**.

A listener reconnect or application restart must not cause the same request to be repeatedly processed.

The employee response must be idempotent.

Location request history is intentionally not stored as an ever-growing collection.

---

# 8.4 `users/{uid}`

Add:

```text
boundDeviceId: string?
boundDeviceLabel: string?
boundDeviceAt: timestamp?
```

`boundDeviceLabel` is a human-readable device description, such as the phone model.

The exact device identifier implementation must be based on the installed `device_info_plus` version and actual platform capabilities.

The implementation agent must inspect the current dependency/version and must not assume an API that is not present.

Never use MAC addresses.

---

# 9. Device Binding

## First Device

If the user has no bound device:

* The first valid device may be bound automatically.
* The binding must be recorded with timestamp.
* The device label should be stored for administrator visibility.
* The operation must not silently overwrite an existing binding.

## Existing Binding

If:

```text
currentDeviceId == boundDeviceId
```

login continues normally.

If:

```text
currentDeviceId != boundDeviceId
```

login/attendance access is denied with a clear user-facing message.

The employee cannot override the binding.

The admin can unbind/reset the device from the admin devices screen.

After unbinding:

* The next valid login/device may establish the new binding.
* The old binding must not be silently replaced without an explicit admin unbind action.

## Important Limitation

Device identifiers are not treated as cryptographically perfect hardware identity.

Rooted devices, OS behavior, factory resets, and platform changes can affect the identifier.

Device binding is therefore a preventive control, not an absolute anti-spoofing mechanism.

---

# 10. Attendance Validation

## Site Resolution

For check-in/check-out:

1. Fetch active attendance sites.
2. Determine distance from current GPS position to each active site.
3. Ignore inactive sites.
4. Find the nearest active site.
5. If the nearest site is within its configured radius:

   * accept the attendance action.
6. Otherwise:

   * reject the action.
   * show the nearest site and distance where appropriate.

If sites overlap:

> **Nearest active site wins.**

This provides deterministic behavior.

---

# 11. GPS Boundary Handling

GPS drift near a site boundary must be handled without creating a new complex geofencing system.

The implementation should reuse existing geolocation behavior where possible.

A small retry/hysteresis mechanism may be used to reduce false rejection caused by GPS fluctuation.

The implementation agent must not invent a large new geofencing policy.

If exact values are required, they must be chosen conservatively and documented in code/configuration.

---

# 12. Check-In / Check-Out

The attendance UI exposes one primary action:

* Check In
* Check Out

The button reflects the user's current attendance state.

Existing guards remain:

* Duplicate check-in is rejected.
* Checkout without valid check-in is rejected.
* Invalid GPS is rejected.
* Out-of-range attendance is rejected.
* Inactive sites never validate.

Photo/face verification remains disabled:

```text
requirePhoto = false
```

The existing camera/face implementation remains untouched unless required by the current service structure.

---

# 13. Cross-Site Checkout

Cross-site checkout is explicitly allowed.

Example:

```text
Check-in → Site A
Check-out → Site B
```

The record must preserve both locations independently.

Historical attendance must therefore never infer checkout site from check-in site.

---

# 14. On-Demand Tracking

Tracking is not continuous.

The admin/manager explicitly presses:

> Request Location

The flow:

```text
Admin/Manager
      ↓
Create/update pending request
      ↓
Employee app listener detects pending request
      ↓
Employee app obtains current GPS location
      ↓
Employee app updates request
      ↓
Admin/Manager sees location + response time
```

No continuous streaming is permitted.

No periodic background writes are permitted.

---

# 15. Location Request State Machine

Valid states:

```text
pending → responded
pending → expired
```

A response must contain:

```text
lastKnownLocation
respondedAt
status = responded
```

The employee listener must:

* Detect only relevant pending requests.
* Avoid processing already responded requests.
* Avoid duplicate responses.
* Handle listener reconnects safely.
* Avoid creating additional request documents.

One request = one active document per employee.

---

# 16. Location Request Permissions

### Admin

Can:

* Create request.
* Read response.
* Request any employee.

### Manager

Can:

* Create request only for employees in their department.
* Read responses only for employees in their department.

### Employee

Can:

* Access only their own current request.
* Automatically respond to valid pending requests.
* Never modify another employee's request.

These restrictions must be enforced by Firestore security rules.

---

# 17. Employee Consent and Privacy

Automatic location response requires employee consent.

Consent is collected during account setup.

While the feature is enabled, the employee receives a persistent notice explaining that:

* Administrators/managers may request their current location.
* The application responds automatically when a valid request is received.

The system does not continuously track the employee.

Only on-demand requests trigger a location response.

---

# 18. Device Permissions

GPS permission handling must include:

* Permission not yet requested.
* Permission denied.
* Permission permanently denied.
* Location services disabled.

For permanently denied permission:

> Guide the user to system settings.

The existing permission-handling conventions should be reused where possible.

---

# 19. Reports

A new `ReportsService` provides:

```text
summary
details
```

Reports support:

* Weekly range.
* Monthly range.

Summary:

* Present.
* Absent.
* Late.
* Total hours.

Details:

* Date.
* Check-in.
* Check-out.
* Duration.
* Site information.
* Status.
* Review/anomaly badge where applicable.

---

# 20. Report Query Rules

Reports must use bounded queries.

Never:

```text
read entire attendance collection
→ filter locally
```

Instead:

```text
query only the required user/department + date range
```

Client-side aggregation is acceptable because the initial dataset is expected to remain bounded.

If the dataset eventually grows beyond practical client-side limits, migration to a different aggregation strategy can be considered as a separate approved architecture change.

No Cloud Function is introduced for day-one aggregation.

---

# 21. Anomaly Detection

No additional anomaly collection is required.

Anomalies are computed during report/record processing.

Initial detection focuses on impossible travel speed.

Conceptually:

```text
distance between attendance locations
-------------------------------------
elapsed time
```

If implied travel speed exceeds a reasonable configured threshold:

```text
reviewFlag = true
```

The exact threshold should be implemented as a named/configurable constant rather than a magic number.

The implementation agent must not silently introduce multiple anomaly rules beyond the approved scope.

Anomaly flags are:

* Detective, not preventive.
* Review indicators, not automatic proof of fraud.
* Computed without additional Firestore writes.

---

# 22. Security Rules

Security rules are a core part of the implementation.

## Attendance Sites

* Admin: read/write/deactivate.
* Manager: read active sites as needed.
* Employee: read active sites as needed for attendance.

## Attendance Records

* Employee: own records only.
* Manager: own department only.
* Admin: all.

## Location Requests

* Admin: all relevant requests.
* Manager: own department only.
* Employee: own request only.

## User Device Binding

* Employee cannot change their own binding.
* Admin can unbind/reset.
* Manager cannot modify bindings unless explicitly approved later.

Department-based access must be enforced at the database/rules layer, not only by UI filtering.

---

# 23. UI

## Admin Sites Screen

Features:

* List sites.
* Active/inactive state.
* Add site.
* Edit site.
* Activate.
* Deactivate.

No hard delete.

---

## Attendance Screen

Features:

* Current attendance state.
* GPS status.
* Nearest active site.
* Distance to site.
* Check-in/check-out button.
* Clear out-of-range explanation.

GPS-only.

---

## Tracking Screen

Admin and manager access.

Displays:

* Currently checked-in employees.
* Last known location.
* Response time.
* Request Location action.

Managers see only their department.

---

## Reports Screen

Features:

* Week/month selector.
* Summary cards.
* Detailed attendance log.
* Site information.
* Review/anomaly badges.

---

## Admin Devices Screen

Displays:

* Employee.
* Bound device label.
* Bound device identifier/fingerprint where appropriate.
* Binding timestamp.
* Unbind button.

Sensitive device information should not be unnecessarily exposed to employees.

---

# 24. Router / Shell

The application should expose:

```text
Login
Attendance
```

based on the current role/access model.

Other features remain implemented but hidden:

* Tasks.
* Tickets.
* Feed.
* Chat.
* Profile.
* Other existing modules.

Do not delete them.

Do not perform unrelated cleanup.

The routing change should be minimal and easily reversible.

---

# 25. State Management

Continue using the existing Cubit/MVVM conventions.

Expected state areas include:

```text
sites
selectedSiteId
trackingRequest
reportData
deviceBinding
```

Follow existing patterns such as:

* `copyWith`
* `BlocBuilder`
* `BlocListener`
* Existing repository/service boundaries
* Existing loading/error/success states

Do not introduce another state-management framework.

---

# 26. Services

## `SiteService`

Responsibilities:

* Create site.
* Update site.
* Activate/deactivate site.
* Watch active sites where required.

---

## `AttendanceService`

Responsibilities:

* Resolve nearest active site.
* Validate radius.
* Check in.
* Check out.
* Preserve existing attendance semantics.
* Preserve duplicate guards.
* Preserve checkout guards.
* Handle `requirePhoto=false`.
* Store check-in/check-out site snapshots.

---

## Tracking Service / Existing Appropriate Service Layer

Responsibilities:

* Create/update location request.
* Read request state.
* Handle request lifecycle.
* Enforce one active request per employee.

The agent should reuse an existing service if the project already has an appropriate abstraction rather than creating unnecessary layers.

---

## `ReportsService`

Responsibilities:

* Fetch bounded attendance records.
* Aggregate summary.
* Produce details.
* Compute anomaly flags.

---

# 27. Testing

## Unit Tests

Required:

* Nearest-site resolution.
* Overlapping-site nearest-site behavior.
* Out-of-range rejection.
* Inactive-site rejection.
* Duplicate check-in prevention.
* Checkout-without-checkin prevention.
* Cross-site checkout.
* Device binding.
* Device mismatch.
* First-device binding.
* Location request state transitions.
* Duplicate request response prevention.
* Report aggregation.
* Anomaly detection.

---

# 28. Widget Tests

Required:

* Site form.
* Site activation/deactivation UI.
* Attendance button states.
* GPS/out-of-range state.
* Tracking list.
* Request location action.
* Reports filters.
* Report summary/details.
* Device binding/unbind UI.

---

# 29. Physical Device Testing

Emulator testing is not sufficient for the final acceptance.

Test on a real physical device.

Required scenarios:

### Attendance

* Valid in-site check-in.
* Valid in-site checkout.
* Out-of-range rejection.
* GPS drift near boundary.
* Duplicate check-in.
* Checkout without check-in.
* Cross-site checkout.
* Inactive site.

### Tracking

* Admin request.
* Employee automatic response.
* Response time.
* App listener reconnect.
* Duplicate request prevention.
* Permission denied.
* Permanently denied permission.

### Device Binding

* First-device binding.
* Same-device login.
* Second-device denial.
* Admin unbind.
* New-device binding after unbind.
* Factory-reset/device-identifier change scenario where practical.

### Access Control

* Admin sees all.
* Manager sees own department.
* Manager cannot access another department.
* Employee sees only own attendance.

---

# 30. Mocking

Extend the existing `MockGeolocator` rather than introducing a new mocking architecture.

Support:

* Multiple site positions.
* In-range position.
* Out-of-range position.
* Overlapping-site scenarios.
* GPS drift scenarios.

---

# 31. Free-Tier Protection Rules

The implementation must continuously respect:

* No continuous location writes.
* No periodic tracking writes.
* No unbounded listeners.
* No unbounded report queries.
* No unnecessary Firestore writes.
* No historical location-request collection.
* Pagination/limits where tracking/report screens could otherwise grow without bound.

The agent must explicitly review Firestore read/write patterns before declaring the feature complete.

---

# 32. Risks and Mitigations

## Privacy

Risk:

Automatic location responses can raise privacy concerns.

Mitigation:

* Explicit consent.
* Persistent notice.
* On-demand only.
* No continuous tracking.

---

## Device Spoofing

Risk:

Rooted/modified devices can potentially spoof identifiers.

Mitigation:

* Device binding.
* Anomaly detection.
* Admin unbind workflow.

This is defense-in-depth, not a perfect anti-spoofing system.

---

## GPS Drift

Risk:

Indoor GPS or poor signal can cause boundary instability.

Mitigation:

* Retry/hysteresis.
* Nearest-site resolution.
* Clear user feedback.

---

## Firestore Quota

Risk:

Tracking/report screens can generate excessive reads.

Mitigation:

* On-demand tracking.
* Bounded queries.
* Pagination/limits.
* Minimal listeners.
* One request document per employee.

---

# 33. Implementation Phases

## Phase 0 — Codebase Audit

Inspect the existing architecture, models, services, rules, router, permissions, packages, and tests.

No unrelated refactoring.

---

## Phase 1 — Attendance Sites

Implement:

* Firestore collection.
* Security rules.
* `SiteService`.
* Admin sites screen.
* Activate/deactivate.
* Site tests.

---

## Phase 2 — GPS Attendance + Feature Visibility

Implement:

* Nearest-site resolution.
* GPS-only check-in/out.
* Site snapshots.
* Cross-site checkout.
* `requirePhoto=false`.
* Attendance UI redesign.
* Router/shell gating.

Then perform the first real-device test.

---

## Phase 3 — Device Binding

Implement:

* User binding fields.
* Platform/device identifier retrieval.
* First-device binding.
* Mismatch rejection.
* Admin unbind.
* Device admin screen.
* Physical-device testing.

---

## Phase 4 — On-Demand Tracking

Implement:

* Location request document.
* Request state machine.
* Employee automatic response.
* Tracking screen.
* Admin/manager permissions.
* Consent/notice UX.
* Permission handling.
* Reconnect/idempotency tests.

---

## Phase 5 — Reports + Anomaly Flags

Implement:

* `ReportsService`.
* Weekly reports.
* Monthly reports.
* Summary.
* Detailed logs.
* Anomaly flags.
* Review badges.
* Bounded queries.

---

## Phase 6 — Final Testing and Acceptance

Run:

* Unit tests.
* Widget tests.
* Security-rule validation.
* Physical-device tests.
* Role/access tests.
* Free-tier query/write review.
* All agreed edge cases.

---

# 34. Definition of Done

The feature is complete only when:

* Attendance sites work correctly.
* Admin can manage sites without hard deletion.
* GPS-only attendance works on a physical device.
* Nearest-site behavior is deterministic.
* Cross-site checkout works.
* Old attendance records remain compatible.
* Device binding prevents unauthorized second-device access.
* Admin can unbind devices.
* On-demand tracking works without continuous streaming.
* Employee location responses are automatic and idempotent.
* Managers are strictly limited to their department.
* Reports work for weekly/monthly ranges.
* Anomaly flags are generated without additional writes.
* Firestore queries are bounded.
* Spark free-tier constraints are respected.
* Existing unrelated features remain intact.
* No unrelated refactoring/deletion has been introduced.
* Unit/widget/security/device tests pass.
* The implementation matches the approved design rather than introducing unapproved architecture changes.

---

# 35. Final Implementation Principle

> **Inspect first. Implement second. Verify continuously.**

The implementation agent must:

1. Understand the existing codebase.
2. Reuse existing conventions.
3. Make the smallest safe changes.
4. Avoid unrelated refactoring.
5. Never invent architecture when an existing project pattern can be reused.
6. Never trade correctness or security for convenience.
7. Never introduce a Firestore usage pattern that threatens the Spark free tier.
8. Never silently change an approved product decision.
9. Flag conflicts between the existing codebase and this design before making major architectural decisions.
10. Validate the final implementation against this document before declaring completion.
