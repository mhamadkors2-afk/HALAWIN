# HALAWIN Admin

The repository contains two separate administration clients:

- `apps/admin`: React + TypeScript administration console.
- `apps/admin_android`: Flutter Android administration application (separate APK).

Both clients use the shared HALAWIN API. They must never connect directly to Neon or embed database credentials.

## Android Admin

The native Android client currently includes:
- Neon Auth email/password sign-in flow and secure session storage.
- Server-side administrator verification through `GET /api/v1/admin/me`.
- Dashboard overview through `GET /api/v1/admin/dashboard`.
- Native top-up queue and manual approve/reject workflow.

The Android app is built independently by GitHub Actions as `halawin-admin-android-debug`. Additional administration modules are being migrated from the React console incrementally.

## Access control

A successful Neon Auth login alone does not grant administrator access. The API must authorize the account and its permissions on every protected request. Never treat a client-side role label as authorization.

## Planned modules

Users, economy, rewards, referrals, subscriptions, wheel and prize inventory, contests, radio and live room, moderation, support, audit logs, roles/permissions, and settings.
