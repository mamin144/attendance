# 11-Point Improvement Plan — Attendance

## Standing constraints (unchanged)
- No deployment of hosting/functions/data. (Rules already deployed 2026-11-12 for polygon.)
- No data deletion. No silent attendance-policy changes. No weakening of guards.
- TDD where feasible; verify with real command output.

## Items (priority order)

### Item 1 — Mock-location security audit (007 skill)
**Status:** [x] completed — report: mock-location-audit.md

### Item 5 — Per-user site binding (foundational)
**Status:** [x] completed — UserModel.assignedSiteIds + enforcement (online + offline)

### Item 4 — GPS accuracy improvement + report
**Status:** [x] completed — multi-reading provider (best-of-5) + accuracy percent in UI

### Item 2 — Admin approve pending sync requests
**Status:** [x] completed — admin accept/reject (existing txn) + "Show on map" evidence preview (frozen zone, no auto-verdict) + employee verdict counts in queue sheet

### Item 3 — Mock-location admin warning
**Status:** [x] completed — silent fraud detection: no UI rejection shown to employee; fire-and-forget `mockLocationAlerts` alert to admin with reported (fake) fix + accuracy; admin review screen `/mockAlerts`; rules pending deploy approval

### Item 6 — Verify polygon + UI polish
**Status:** [x] completed — polygon verified (31/31 + 50/50); clickable site card + zone line + zone map preview

### Item 7 — Loading state + Lottie animation
**Status:** [x] completed — lottie 3.1.0 + check-in/out overlay + location-loading overlay

### Item 8 — Simplify inside/outside container
**Status:** [x] completed — verdict text simplified + show-on-map button

### Item 9 — Profile drawer (name/email/dept/job title)
**Status:** [x] completed — drawer header updated

### Item 10 — Team members + linked devices + search
**Status:** [x] completed — search by name/email/id/department/title (+ device label) on both pages; profile fields on device rows

### Item 11 — Reports per-site + Excel export
**Status:** [x] completed — per-site filter dropdown (in-memory) + filtered summary + Excel export of the filtered view

## Execution order
1 → 5 → 4 → 2 → 3 → 6 → 7 → 8 → 9 → 10 → 11

## Skills
- 007 (security audit) — Item 1
- ui-ux-pro-max — Items 6-11 (UI)
- plan-writing — this plan
