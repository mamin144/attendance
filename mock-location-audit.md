# Mock Location Security Audit — Attendance

**Date:** 2026-11-12
**Skill:** 007 (Security Audit)
**Scope:** `lib/features/attendance/location/location_trust.dart`, `offline_capture.dart`, `attendance_cubit.dart`, `attendance_service.dart`, `mock_geolocator.dart`

## 1. System Summary

The attendance system captures GPS fixes during check-in/check-out. A mock-location guard (WP-01) rejects fixes that the platform positively flags as simulated. The guard runs both online (attendance_cubit) and offline (offline_capture). Web/iOS-below-15 fall back to "signal unavailable" (accepted, not evidence of spoofing).

## 2. Attack Surface Map

| Entry point | Signal | Decision |
|---|---|---|
| Online check-in/out | `Position.isMocked` (Android) | `LocationTrustEvaluator.evaluate()` |
| Offline capture (3 readings) | same | `selectBestAcceptedFix()` + per-reading trust |
| Web PWA | hardcoded `isMocked: false` | signalUnavailable (accepted) |
| iOS < 15 | `isMocked` unreliable | signalUnavailable (accepted) |

Trust boundary: client-side only. No server-side verification of location plausibility.

## 3. Vulnerabilities Found

| # | Severity | Vulnerability | Vector | Impact | Mitigation |
|---|----------|---------------|--------|--------|------------|
| 1 | HIGH | `Position.isMocked` is client-reported; bypassable on rooted devices (Xposed/LSPosed modules, custom ROMs) | Rooted Android + mock module that doesn't use standard mock provider | Spoofed attendance accepted | Server-side impossible-travel / cell-tower cross-check |
| 2 | HIGH | Web `geolocator_web` hardcodes `isMocked: false` — no mock detection on PWA | Browser location spoofing extensions | Spoofed attendance accepted on web | Disable web attendance or add server-side IP/Wi-Fi fingerprint |
| 3 | MEDIUM | iOS < 15: `isMocked` not populated; false treated as signalUnavailable (accepted) | iOS simulator/spoof on old OS | Spoofed attendance accepted on old iOS | Raise deployment target to iOS 15+ or server-side check |
| 4 | MEDIUM | Modified client can patch `isMocked` to always false | Reverse-engineered APK | All platform checks bypassed | Server-side verification (only defense) |
| 5 | LOW | No server-side location plausibility check (impossible travel, geo-fence consistency) | Any of the above | Spoofed attendance persists | Implement server-side anomaly detection |

## 4. Threat Model (STRIDE)

- **Spoofing:** Attacker poses as employee at site via mock location. Partially mitigated (Android API 18+). Not mitigated on Web/iOS<15/rooted.
- **Tampering:** Attacker modifies APK to skip `isMocked` check. Not mitigated (client-side only).
- **Repudiation:** Mock rejection logged locally + server-side `mockLocationRejected` status. Partial.
- **Information Disclosure:** Location coordinates stored in events — acceptable (needed for audit).
- **Denial of Service:** Mock rejection prevents write (fail-closed). Good.
- **Elevation of Privilege:** Mock location does not grant admin. N/A.

## 5. Verdict

**Status: Partially closed (client-side only).**

The client-side guard correctly rejects positively-flagged mock fixes on Android (API 18+) and offline. However, it is bypassable on rooted devices, Web, iOS < 15, and modified clients. The code honestly documents these limits ("outside this work package").

**Recommendations (prioritized):**
1. **Server-side verification** (highest impact): implement impossible-travel detection (compare consecutive check-ins' speed vs. max plausible speed), cell-tower/Wi-Fi fingerprint cross-check, and anomaly alerting.
2. **Disable web attendance** or gate it behind a stronger signal (device-bound WebAuthn).
3. **Raise iOS deployment target** to 15+ to get reliable `isMocked`.
4. **Admin alerting** (Item 3 in plan): when mock detected, notify admin with real location + map (hidden from user).
5. **Audit trail:** log mock-rejection events to a security log for admin review.

## 6. Residual Risk Score

| Domain | Score | Notes |
|---|---|---|
| Secrets & Credentials | 90 | No secrets in code |
| Input Validation | 75 | Coordinates validated; no server-side check |
| Auth & Authorization | 80 | Device binding enforced |
| Data Protection | 70 | Location data stored; no encryption at rest beyond platform |
| Resilience | 85 | Fail-closed on mock; crash recovery |
| Monitoring | 60 | No admin alerting yet (Item 3) |
| Supply Chain | 80 | Dependencies audited |
| Compliance | 75 | OWASP partial |

**Overall: 77/100 — Approved with reservations.**

The mock-location guard is a reasonable client-side defense but cannot be the sole control. Server-side verification is required for production-grade assurance.
