# Database Migrations

Neon PostgreSQL database: `halawin`.

## Conventions
- Use ordered, immutable migration files, for example `0001_identity_core.sql`.
- Prefer additive schema changes.
- Every migration must be reviewed before execution.
- Test migrations against a disposable branch before production where possible.
- Do not run destructive SQL or complete a migration without explicit approval for that operation.
- Keep secrets and connection strings out of this directory and out of Git.

No application tables have been created in Neon yet. This directory currently documents the migration process only.
