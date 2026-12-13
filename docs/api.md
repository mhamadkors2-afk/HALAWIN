# HALAWIN API v1

The API is the only application path to PostgreSQL. Flutter and the browser admin must never receive the database connection string.

## Authentication

Protected routes require a Neon Managed Auth JWT:

`Authorization: Bearer <JWT>`

The backend verifies the token signature against the branch JWKS and validates the issuer before using the subject as the user ID.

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

## First owner bootstrap

The bootstrap endpoint is disabled unless `HALAWIN_OWNER_EMAIL` is set in the private server environment. It requires a valid Neon Auth session, a verified email that matches that exact value, and no existing `super_admin`. The transaction uses an advisory lock and writes an audit event. It can only claim the initial owner once.

## Economy rules

- `WALLET`, `POINTS`, and `TOKENS` are separate non-cash units.
- No cash withdrawal, real payment processing, or cash-equivalent unit exists.
- Balances are derived from posted double-entry ledger entries. Draft entries do not affect balances.
- Reversals are compensating transactions; historical entries are not erased.
- The current API exposes read operations and creates empty user accounts on first balance read. Ledger posting, rewards issuance, spending, and simulated top-ups are not yet exposed.
