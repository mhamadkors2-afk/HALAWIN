# HALAWIN Economic Architecture

## Launch policy

HALAWIN uses three separate internal units:

- `WALLET`: SYP-denominated internal top-up credit. It is not withdrawable and can only be converted into TOKENS.
- `POINTS`: non-cash activity and competition rewards.
- `TOKENS`: non-cash platform units used for wheel spins and future services.

No user cash withdrawal or external payout API is enabled. A wallet credit is an internal platform liability/credit balance, not a bank account or cash-out promise.

## Sham Cash top-ups

Two manual review input modes are supported, and both issue TOKENS only after approval:

1. Token-quantity mode: the user enters the desired token quantity; the server calculates the required SYP amount using the active rate.
2. SYP-amount mode: the user enters the transfer amount; it must be an exact whole-token multiple of the active rate, and the server calculates the token quantity.

The user submits a Sham Cash transfer reference. A reference is not proof of payment. An administrator must independently confirm receipt before approving. References are unique and cannot be reused. Approval credits TOKENS through the double-entry ledger; it never creates a withdrawable cash balance.

Separately, any WALLET balance earned or otherwise issued inside the platform is an internal non-withdrawable balance. A user may convert it into whole TOKENS at the active rate. Conversion debits only the largest whole-token multiple supported by the requested wallet amount; any remainder stays in WALLET.

Rates are administrator-controlled and are snapshotted on top-up requests. Changing the rate does not rewrite pending or historical requests.

No payment provider integration, automated Sham Cash reconciliation, SMS provider, withdrawal, or real-money payout is enabled.

## Customer identity

Customer accounts use Syrian mobile numbers normalized to E.164 (+9639XXXXXXXX) and password credentials hashed with scrypt. Sessions are signed by a server-side key stored in the restricted `private_auth` schema and are revocable in `app_user_sessions`.

The mobile client stores the bearer token using Android secure storage. Authentication is rate-limited per phone/action.

Phone ownership is not verified by SMS in the zero-budget launch. `phone_verified_at` remains NULL. The UI explicitly informs users that SMS recovery is unavailable; a phone verification and password-recovery provider must be selected before relying on phone ownership for high-risk actions.

Administrator accounts remain separate and continue using Neon Managed Auth. The first-owner claim remains restricted to the configured, verified owner email.

## Ledger invariants

All posted economic movements use double-entry ledger transactions. Every posting must have at least two entries, positive debit and credit totals, and equal debit/credit totals for its unit. Posted entries are immutable. A posted transaction can only be marked reversed through the controlled one-way status transition; corrections require compensating transactions.

User-facing balance totals are derived from the ledger balance view, not mutable balance columns.

## Prize wheel

- Wheel configuration is server-owned.
- Probability versions are immutable historical snapshots.
- Probabilities use basis points; active segments in a version must total exactly 10,000 (100%).
- The server uses a cryptographically secure random draw.
- The mobile client receives the result and only animates the wheel to that segment.
- A per-user idempotency key prevents duplicate spins.
- Inventory-limited prizes are locked and decremented in the same database transaction as the spin.
- When a prize is unavailable, the server excludes it and normalizes the actual probabilities across remaining eligible segments; the public wheel endpoint returns those effective probabilities.
- Free-spin grants, daily free spins, and paid token spins are separate sources.
- Subscription plans are administrator-managed and priced in internal TOKENS. A purchase debits the user's token account through the ledger, creates a time-bounded entitlement, and grants configured free spins in the same transaction. No auto-renewal or external payment is enabled.
- Referral codes are assigned server-side. Referred accounts are attributed at registration, remain pending for manual eligibility review, and can only earn configurable token/free-spin rewards after an administrator approves them. Reward issuance is transactional and audited.
- Token costs and token/point/wallet prizes are posted to the ledger in the same transaction as the spin.
- Physical, coupon, subscription, and cash prizes create claim records with review and delivery states. Cash prizes are manually disbursed outside the app; the administrator must enter a payment/delivery reference before marking the claim delivered. No cash is added to the user's wallet and no automatic payout occurs.

Wallet-credit wheel prizes remain non-withdrawable. No external cash payout is performed.

## Implemented in this milestone

- Syrian phone registration/login and one-time profile onboarding.
- Revocable customer sessions and password hashing.
- Manual Sham Cash token top-ups in token-quantity and SYP-amount modes.
- Direct token top-ups and manual administrator token issuance.
- Wallet-to-token conversion.
- Ledger posting and balance invariants.
- Wheel configuration, probability versions, inventory, spins, free spins, and prize claims APIs.
- Mobile top-up, wallet conversion, and animated wheel screens.
- Admin top-up review, pricing settings, manual token issuance, wheel inventory, probability versions, and prize claim review.

## Not yet implemented

- Automated referral fraud scoring/device graph analysis; the current launch uses manual review and unique account attribution.
- Subscription auto-renewal, external payment billing, and advanced entitlement gating across every content module.
- Token market/catalog orders and fulfillment.
- Sponsorship contracts, campaign invoicing, and ad reporting.
- Full financial statements, accruals, cost allocation, and audited profitability.
- External payment integration, automated transfer verification, SMS verification/recovery, cash withdrawals, and external cash payouts.
- Complete contest engine, radio streaming, live audio infrastructure, gifts, and moderation workflows.

These items remain separate milestones. Existing database foundations for some social/contest modules do not mean their user-facing workflows are complete.
