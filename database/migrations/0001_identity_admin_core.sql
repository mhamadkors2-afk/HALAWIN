-- HALAWIN migration 0001: identity, administration, and account safety.
-- Requires Neon Managed Better Auth to be enabled on this branch.
-- This migration intentionally does not create wallet/ledger tables. Those are
-- introduced after the accounting invariants and posting flow are implemented.

CREATE TABLE IF NOT EXISTS public.user_profiles (
  user_id uuid PRIMARY KEY REFERENCES neon_auth."user"(id) ON DELETE CASCADE,
  username varchar(24) NOT NULL,
  display_name varchar(60) NOT NULL,
  bio varchar(280),
  avatar_object_key text,
  locale varchar(10) NOT NULL DEFAULT 'ar',
  profile_visibility text NOT NULL DEFAULT 'public'
    CHECK (profile_visibility IN ('public', 'private')),
  account_status text NOT NULL DEFAULT 'active'
    CHECK (account_status IN ('active', 'restricted', 'suspended', 'closed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT user_profiles_username_format
    CHECK (username ~ '^[a-zA-Z0-9_]{3,24}$')
);

CREATE UNIQUE INDEX IF NOT EXISTS user_profiles_username_lower_uq
  ON public.user_profiles (lower(username));

CREATE TABLE IF NOT EXISTS public.user_devices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE CASCADE,
  device_fingerprint_hash text,
  platform text NOT NULL CHECK (platform IN ('android', 'ios', 'web', 'other')),
  device_label varchar(80),
  last_seen_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS user_devices_user_last_seen_idx
  ON public.user_devices (user_id, last_seen_at DESC);

CREATE TABLE IF NOT EXISTS public.admin_roles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code varchar(40) NOT NULL UNIQUE,
  name varchar(80) NOT NULL,
  description text,
  is_system boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.admin_permissions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code varchar(80) NOT NULL UNIQUE,
  description text NOT NULL
);

CREATE TABLE IF NOT EXISTS public.admin_role_permissions (
  role_id uuid NOT NULL REFERENCES public.admin_roles(id) ON DELETE CASCADE,
  permission_id uuid NOT NULL REFERENCES public.admin_permissions(id) ON DELETE CASCADE,
  PRIMARY KEY (role_id, permission_id)
);

CREATE TABLE IF NOT EXISTS public.admin_user_roles (
  user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE CASCADE,
  role_id uuid NOT NULL REFERENCES public.admin_roles(id) ON DELETE RESTRICT,
  granted_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  granted_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, role_id)
);

CREATE INDEX IF NOT EXISTS admin_user_roles_role_idx
  ON public.admin_user_roles (role_id);

CREATE TABLE IF NOT EXISTS public.audit_logs (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  actor_user_id uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  action_code varchar(100) NOT NULL,
  target_type varchar(60),
  target_id text,
  request_id text,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS audit_logs_actor_created_idx
  ON public.audit_logs (actor_user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS audit_logs_target_idx
  ON public.audit_logs (target_type, target_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.user_blocks (
  blocker_user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE CASCADE,
  blocked_user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (blocker_user_id, blocked_user_id),
  CONSTRAINT user_blocks_no_self CHECK (blocker_user_id <> blocked_user_id)
);

CREATE TABLE IF NOT EXISTS public.notification_preferences (
  user_id uuid PRIMARY KEY REFERENCES neon_auth."user"(id) ON DELETE CASCADE,
  push_enabled boolean NOT NULL DEFAULT true,
  in_app_enabled boolean NOT NULL DEFAULT true,
  marketing_enabled boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.feature_flags (
  key varchar(80) PRIMARY KEY,
  enabled boolean NOT NULL DEFAULT false,
  rollout_percent smallint NOT NULL DEFAULT 0
    CHECK (rollout_percent BETWEEN 0 AND 100),
  description text,
  updated_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO public.admin_roles (code, name, description, is_system)
VALUES
  ('super_admin', 'المدير الأعلى', 'Full platform administration', true),
  ('finance_admin', 'مدير الاقتصاد', 'Wallet and economy operations', true),
  ('content_admin', 'مدير المحتوى', 'Radio, events, and platform content', true),
  ('community_moderator', 'مشرف المجتمع', 'User reports and moderation', true),
  ('support_agent', 'موظف الدعم', 'Support ticket handling', true),
  ('read_only_auditor', 'مراجع للقراءة فقط', 'Read-only operational audit access', true)
ON CONFLICT (code) DO NOTHING;

INSERT INTO public.admin_permissions (code, description)
VALUES
  ('dashboard.read', 'Read the administration dashboard'),
  ('users.read', 'Read user accounts'),
  ('users.manage', 'Manage user account status'),
  ('economy.read', 'Read economy and ledger information'),
  ('economy.manage', 'Manage approved economy rules'),
  ('content.manage', 'Manage radio and platform content'),
  ('events.manage', 'Manage quizzes and prize events'),
  ('rooms.manage', 'Manage audio room settings'),
  ('moderation.manage', 'Moderate users and room activity'),
  ('support.manage', 'Handle support tickets'),
  ('reports.read', 'Read operational reports'),
  ('audit.read', 'Read audit logs'),
  ('admins.manage', 'Manage administrator roles and permissions'),
  ('settings.manage', 'Manage platform settings')
ON CONFLICT (code) DO NOTHING;

INSERT INTO public.admin_role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM public.admin_roles r
CROSS JOIN public.admin_permissions p
WHERE r.code = 'super_admin'
ON CONFLICT DO NOTHING;

INSERT INTO public.admin_role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM public.admin_roles r
JOIN public.admin_permissions p
  ON p.code IN ('dashboard.read', 'users.read', 'economy.read', 'economy.manage',
                'reports.read', 'audit.read')
WHERE r.code = 'finance_admin'
ON CONFLICT DO NOTHING;

INSERT INTO public.admin_role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM public.admin_roles r
JOIN public.admin_permissions p
  ON p.code IN ('dashboard.read', 'content.manage', 'events.manage', 'rooms.manage')
WHERE r.code = 'content_admin'
ON CONFLICT DO NOTHING;

INSERT INTO public.admin_role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM public.admin_roles r
JOIN public.admin_permissions p
  ON p.code IN ('dashboard.read', 'users.read', 'moderation.manage', 'rooms.manage')
WHERE r.code = 'community_moderator'
ON CONFLICT DO NOTHING;

INSERT INTO public.admin_role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM public.admin_roles r
JOIN public.admin_permissions p
  ON p.code IN ('dashboard.read', 'support.manage', 'users.read')
WHERE r.code = 'support_agent'
ON CONFLICT DO NOTHING;

INSERT INTO public.admin_role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM public.admin_roles r
JOIN public.admin_permissions p
  ON p.code IN ('dashboard.read', 'users.read', 'economy.read', 'reports.read', 'audit.read')
WHERE r.code = 'read_only_auditor'
ON CONFLICT DO NOTHING;
