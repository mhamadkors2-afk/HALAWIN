# Database Migrations

Neon PostgreSQL database: `halawin`.

## Conventions
- Use ordered, immutable migration files, for example `0001_identity_core.sql`.
- Prefer additive schema changes.
- Every migration must be reviewed before execution.
- Test migrations against a disposable branch before applying them to the main branch.
- Do not run destructive SQL or complete a migration without explicit approval for that operation.
- Keep secrets and connection strings out of this directory and out of Git.

## Current migration
- `0001_identity_admin_core.sql`: profiles, devices, admin roles/permissions, audit logs, blocks, notification preferences, and feature flags.
- Requires Neon Managed Better Auth to be enabled.
- It seeds administrator role definitions but does **not** grant any user an administrator role.
- It does not create wallet or ledger tables; those will be added only after the accounting model is reviewed.

The migration file is committed but has not yet been applied to Neon.
