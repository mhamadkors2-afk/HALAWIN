# HALAWIN API

The backend is the trusted boundary between clients and Neon PostgreSQL.

Responsibilities:
- Authenticate requests and authorize every protected action.
- Validate ownership and role permissions.
- Enforce rate limits and idempotency.
- Execute wallet/points/token mutations atomically.
- Write audit records for privileged actions.
- Issue short-lived, permission-scoped credentials for approved realtime services.

No API implementation or production secrets are present yet.
