# HALAWIN API v1

The API is the only application path to PostgreSQL. Flutter and the browser admin must never receive the database connection string.

## Authentication

Customer routes use a separate HALAWIN phone/password session token signed by a server-side key stored in the restricted `private_auth` schema. Administrator routes continue to require a verified Neon Managed Auth JWT. Both token types are checked server-side; customer tokens are revocable through `app_user_sessions`.

## Implemented routes

| Method | Route | Purpose |
|---|---|---|
| GET | `/health` | API process health |
| GET | `/health/database` | Database connectivity check |
| GET | `/api/v1/me` | Current authenticated account and profile |
| PUT | `/api/v1/me/profile` | Update the caller's own profile |
| GET | `/api/v1/admin/me` | Resolve admin roles and permissions server-side |
| POST | `/api/v1/admin/bootstrap/claim-first-owner` | One-time first-owner bootstrap |
| GET | `/api/v1/economy/balances` | Current user's internal wallet, points, and token balances |
| GET | `/api/v1/economy/transactions` | Current user's posted ledger history |
| POST | `/api/v1/auth/register` | Register with Syrian phone and password |
| POST | `/api/v1/auth/login` | Sign in with Syrian phone and password |
| GET | `/api/v1/auth/session` | Restore customer session and onboarding state |
| POST | `/api/v1/auth/logout` | Revoke customer session |
| POST | `/api/v1/me/onboarding` | Save full name, birth date, and gender once |
| GET | `/api/v1/referrals/me` | Current user's referral code, counts, and invited users |
| GET | `/api/v1/subscriptions` | Active subscription plans and current entitlement |
| POST | `/api/v1/subscriptions/subscribe` | Purchase a subscription with internal TOKENS |
| GET/POST/PUT | `/api/v1/admin/subscriptions/plans` | Admin subscription plan management |
| GET/PUT | `/api/v1/admin/referrals` | Admin referral queue and reward rules |
| POST | `/api/v1/admin/referrals/:id/review` | Manually approve/reject referral and issue configured rewards |
| GET/POST | `/api/v1/economy/topups` | Submit/list Sham Cash token top-up requests |
| POST | `/api/v1/economy/wallet/convert` | Convert internal wallet balance into tokens |
| GET | `/api/v1/wheel` | Public wheel config and effective odds for user |
| POST | `/api/v1/wheel/spin` | Server-side idempotent wheel spin |
| GET | `/api/v1/wheel/history` | User spin history |
| GET | `/api/v1/prizes/claims` | User prize claims |
| GET/PUT | `/api/v1/admin/economy/topup-settings` | Admin token price and Sham Cash instructions |
| GET/POST | `/api/v1/admin/topups` | Review Sham Cash top-ups |
| POST | `/api/v1/admin/tokens/adjust` | Manually issue tokens with a reason |
| GET/POST | `/api/v1/admin/wheel/*` | Wheel, inventory, probability-version administration |
| GET/POST | `/api/v1/admin/prize-claims/*` | Prize claim review and delivery state |

## First owner bootstrap

The bootstrap endpoint is disabled unless `HALAWIN_OWNER_EMAIL` is set in the private server environment. It requires a valid Neon Auth session, a verified email that matches that exact value, and no existing `super_admin`. The transaction uses an advisory lock and writes an audit event. It can only claim the initial owner once.

## Economy rules

- `WALLET`, `POINTS`, and `TOKENS` are separate internal units; none is withdrawable.
- Sham Cash transfers are reviewed manually. Both amount mode and token-quantity mode issue TOKENS only after approval.
- A transfer reference is not proof of payment; an administrator must verify receipt before approval.
- WALLET balances may be converted into whole TOKENS at the current admin-set rate; no cash-out route exists.
- Balances are derived from posted double-entry ledger entries. Draft entries do not affect balances.
- Posted entries are immutable; reversals require compensating transactions.
- Wheel odds are versioned, server-controlled, and drawn with cryptographically secure randomness. Inventory reservation and ledger posting happen in one database transaction.
- SMS phone verification/recovery, automatic Sham Cash reconciliation, external payment processing, withdrawals, and external cash payouts are not enabled.
