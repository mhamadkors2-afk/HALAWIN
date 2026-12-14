# HALAWIN

**HALAWIN (هلا وين)** is an independent social entertainment and rewards platform.

## Product direction
- Android-first native-feeling mobile application built with Flutter.
- Web-based administration console built with React and TypeScript.
- Separate backend/API; mobile and admin clients never connect directly to PostgreSQL.
- Supabase PostgreSQL and Supabase Edge Functions are the active backend for both Android apps. The legacy Neon project is not connected to either app and remains untouched as a rollback/migration reference.

## Initial release principles
- Public online launch, developed against free tiers only.
- No paid service activation, paid credits, or billing without explicit owner approval.
- Internal wallet only; no cash withdrawals in the first release.
- Points are rewards; tokens are non-cash platform units.
- One initially closed audio room. Only an authorized administrator can publish audio; users are listen-only.
- No real payment processing in the initial release.

## Repository layout
- `apps/mobile`: Flutter Android application.
- `apps/admin`: React/TypeScript administration console.
- `services/api`: backend API and authorization layer.
- `database/migrations`: versioned PostgreSQL schema migrations.
- `docs`: product, architecture, security, and delivery decisions.

## Current infrastructure
- Supabase project: `etiyqwwqyvhchyvdneme` (Frankfurt)
- Supabase Edge Function: `halawin-api`
- Legacy Neon project: disconnected from the apps; retained untouched and not used by current builds.
- GitHub repository: https://github.com/mhamadkors2-afk/HALAWIN

## Status
Current backend: Supabase Auth, Supabase PostgreSQL, and the `halawin-api` Edge Function. Flutter mobile and admin Android clients target the Supabase project. The API build has passed CI once; the admin and Android builds are being validated. No public deployment or production release has been completed. See [docs/architecture.md](docs/architecture.md) and [docs/roadmap.md](docs/roadmap.md).

## Non-goals for the first release
- Cash withdrawals or cash-equivalent rewards.
- Real-money top-ups or payment gateway integration.
- Multiple public audio rooms.
- User microphone publishing.
