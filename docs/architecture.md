# HALAWIN System Architecture

## Approved client direction
- Mobile client: Flutter, Android first.
- Administration client: React + TypeScript.
- Backend: independently deployed API/service layer.
- Database: Supabase PostgreSQL.

## Trust boundaries
1. Flutter and the admin web client are untrusted clients.
2. All authorization, wallet mutations, reward issuance, and moderation decisions are validated by the backend.
3. Database credentials and service secrets must never be embedded in the Android application or browser bundle.
4. The backend uses least-privilege database access and validates user/admin identity on every protected operation.

## Logical request flow
Client (Flutter or Admin Web) -> Supabase Edge API -> Supabase PostgreSQL

Realtime audio/chat services, if approved later, are separate integrations. The backend must issue short-lived room credentials and enforce publish/subscribe permissions.

## Data principles
- PostgreSQL is the source of truth.
- Wallet and token changes are recorded as immutable ledger transactions.
- Financial-style mutations must be atomic and idempotent.
- Correct posted ledger entries using reversing entries; do not edit historical posted entries.
- Store timestamps in UTC.
- Use integer minor units for balances and token quantities.

## Authentication
Supabase Auth is used for administrator identity; customer phone/password sessions are issued by the trusted API and stored in private database tables. The API remains responsible for authorization and resource ownership checks.

## Initial audio-room policy
- Exactly one room record for the initial release.
- Room starts closed.
- Only an authorized administrator may publish audio.
- Users may subscribe/listen and, subject to room settings, post text reactions/comments and send virtual gifts.
- The backend validates gift balances and records each gift transaction.
- No user microphone publishing or speaker queue in the first release.

## Cost controls
- Use free tiers only unless the owner explicitly approves a paid service.
- Do not enable paid add-ons, paid credits, or billing upgrades.
- Add application-level quotas and graceful degradation before public launch.
- Never promise unlimited or permanently free capacity.
