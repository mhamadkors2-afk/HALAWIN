# HALAWIN

**HALAWIN (هلا وين)** is an independent social entertainment and rewards platform.

## Product direction
- Android-first native-feeling mobile application built with Flutter.
- Web-based administration console built with React and TypeScript.
- Separate backend/API; mobile and admin clients never connect directly to PostgreSQL.
- Neon PostgreSQL is the primary database.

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
- Neon project: `HALAWIN`
- PostgreSQL database: `halawin`
- Region: AWS Europe (Frankfurt)
- GitHub repository: https://github.com/mhamadkors2-afk/HALAWIN

## Status
Repository initialized. The application code, database schema, authentication, and deployment have not yet been implemented. See [docs/architecture.md](docs/architecture.md) and [docs/roadmap.md](docs/roadmap.md).

## Non-goals for the first release
- Cash withdrawals or cash-equivalent rewards.
- Real-money top-ups or payment gateway integration.
- Multiple public audio rooms.
- User microphone publishing.
