# HALAWIN Delivery Roadmap

## Phase 0 — Foundation
- [x] Create dedicated public GitHub repository.
- [x] Record approved architecture and product constraints.
- [x] Establish initial Flutter, React admin, and Hono API scaffolds.
- [x] Add environment variable templates with no secrets.
- [x] Apply and verify identity/admin migration through a temporary Neon branch.

## Phase 1 — Identity and administration
- [x] Provision Neon Managed Better Auth and configure the React admin client.
- [x] Create identity/profile, admin role, permission, and audit-log schema.
- [ ] Complete and test JWT verification and admin authorization end-to-end.
- [ ] Complete admin bootstrap and user-management screens.

## Phase 2 — Economy core
- [x] Create non-cash economy units, user/system accounts, ledger entries, and balance view.
- [x] Add separate WALLET, POINTS, and TOKENS account units.
- [ ] Implement ledger posting, reversal, idempotency, and concurrency tests.
- [ ] Simulated top-up flows only; no real payment processing.

## Phase 3 — Engagement
- [ ] Referrals and reward rules.
- [ ] Quizzes, tasks, achievements, leaderboards.
- [ ] Prize wheel with server-side outcome generation and auditability.
- [ ] Radio schedule and notifications.

## Phase 4 — Audio room
- [ ] Evaluate a zero-cost-compatible audio provider.
- [ ] Keep the room closed until explicitly enabled.
- [ ] Enforce administrator-only audio publishing.
- [ ] Add comments, reactions, virtual gifts, and moderation.

## Phase 5 — Clients and release
- [ ] Flutter Android application.
- [ ] React/TypeScript admin console.
- [ ] Automated tests and security review.
- [ ] Public deployment within verified free-tier quotas.
- [ ] Android APK build and release workflow.

## Release gate
No paid service, paid credits, billing upgrade, or real-money payment integration may be enabled without explicit owner approval.
