# HALAWIN Implementation Status

Last updated: 2026-12-14

## Repository and clients
- [x] Dedicated HALAWIN GitHub repository.
- [x] Flutter Android client with welcome, phone/password authentication, one-time profile onboarding, wallet/rewards, token top-up, wallet-to-token conversion, and prize-wheel screens.
- [x] React/TypeScript administration dashboard with secure administrator login, top-up review, token price/payment instructions, manual token issuance, wheel inventory, probability versions, wheel settings, and prize-claim review.
- [x] Hono/TypeScript API source with separate customer phone/password sessions and administrator Neon Managed Auth.
- [x] Shared brand system, Arabic RTL layout, and system light/dark theme.
- [ ] Public production deployment of the latest API and admin web app.
- [ ] End-to-end verification against real customer and owner accounts.

## Database
- [x] Neon PostgreSQL project and main branch.
- [x] Identity, admin RBAC, audit, economy ledger, social/contest foundations, Syrian phone auth, manual Sham Cash top-ups, wallet-to-token conversion, and prize-wheel migrations applied.
- [x] Ledger debit/credit invariants and immutable posted entries.
- [x] Wheel probability versioning, spin history, free-spin grants, inventory, and prize claims tables.
- [x] Safe initial state: no customer accounts, no configured token price, Sham Cash top-ups disabled, wheel disabled, no prize inventory, and no active probability version.
- [x] Referral codes, attribution, user referral dashboard, configurable rewards, and manual approval with transactional token/free-spin issuance.
- [x] Token-funded subscription plans, user entitlement periods, purchase ledger postings, and configurable free-spin bonuses.
- [ ] Token marketplace, sponsor/ad campaign, and full financial-reporting schemas and workflows.
- [x] Cash-prize claims with manual administrator approval and payout-proof reference; no automatic payout.

## Current economy behavior
- WALLET is internal and non-withdrawable; users can convert it into whole TOKENS at the current admin-set rate.
- Sham Cash token top-ups accept either a token quantity or an SYP amount. The backend snapshots the rate and issues TOKENS only after an administrator manually verifies the transfer and approves the request.
- Manual token adjustments require a reason and are posted through the double-entry ledger.
- POINTS and TOKENS remain separate non-cash units.
- No cash withdrawal, automated payment reconciliation, SMS verification/recovery, or payment gateway is enabled.

## Wheel behavior
- The server owns probability selection and uses cryptographically secure randomness.
- Active probability versions must total 10000 basis points.
- The mobile client animates to the result returned by the API; it cannot choose the prize.
- Idempotency keys, transaction locking, limited inventory, free-spin consumption, and ledger posting are handled server-side.
- Physical, coupon, subscription, and cash-prize claims have review/delivery states. Cash prizes are tracked as claims and are only marked delivered after an administrator records an external payment reference.

## Validation
- Neon schema inspection confirms the phone-audit fields, wheel tables, and top-up tables exist.
- CI builds for the API and admin have succeeded in recent runs. The latest Android build is being revalidated after correcting issues found by Flutter analysis; do not treat an earlier APK as the current build.
- The API health URL has not yet been successfully tested from an external client, and the latest API bundle has not yet been confirmed deployed.
- No live Sham Cash transfer, customer signup, admin bootstrap, top-up approval, wheel spin, or prize delivery has been performed.

## Budget and safety controls
- No paid service, paid credit, SMS provider, payment gateway, or external cash-out service has been activated.
- Wheel and top-up settings remain disabled until an administrator configures and verifies them.
- No production money movement is enabled.
