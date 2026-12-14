-- HALAWIN migration 0022: public member IDs, configurable premium styling, and radio playlists.
ALTER TABLE public.user_profiles
  ADD COLUMN IF NOT EXISTS public_id text;
UPDATE public.user_profiles
SET public_id='HW'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))
WHERE public_id IS NULL OR btrim(public_id)='';
ALTER TABLE public.user_profiles
  ALTER COLUMN public_id SET DEFAULT ('HW'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))),
  ALTER COLUMN public_id SET NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS user_profiles_public_id_uidx ON public.user_profiles(public_id);

ALTER TABLE public.subscription_plans
  ADD COLUMN IF NOT EXISTS badge_key text NOT NULL DEFAULT 'member',
  ADD COLUMN IF NOT EXISTS badge_color text NOT NULL DEFAULT '#7548E8',
  ADD COLUMN IF NOT EXISTS comment_style text NOT NULL DEFAULT 'standard',
  ADD COLUMN IF NOT EXISTS discount_percent integer NOT NULL DEFAULT 0;
ALTER TABLE public.subscription_plans DROP CONSTRAINT IF EXISTS subscription_plans_comment_style_check;
ALTER TABLE public.subscription_plans ADD CONSTRAINT subscription_plans_comment_style_check
  CHECK (comment_style IN ('standard','highlight','premium_glow','royal'));
ALTER TABLE public.subscription_plans DROP CONSTRAINT IF EXISTS subscription_plans_discount_percent_check;
ALTER TABLE public.subscription_plans ADD CONSTRAINT subscription_plans_discount_percent_check
  CHECK (discount_percent BETWEEN 0 AND 90);
ALTER TABLE public.subscription_plans DROP CONSTRAINT IF EXISTS subscription_plans_badge_color_check;
ALTER TABLE public.subscription_plans ADD CONSTRAINT subscription_plans_badge_color_check
  CHECK (badge_color ~ '^#[0-9A-Fa-f]{6}$');

ALTER TABLE public.user_subscriptions
  ADD COLUMN IF NOT EXISTS benefits_snapshot jsonb NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS badge_key_snapshot text NOT NULL DEFAULT 'member',
  ADD COLUMN IF NOT EXISTS badge_color_snapshot text NOT NULL DEFAULT '#7548E8',
  ADD COLUMN IF NOT EXISTS comment_style_snapshot text NOT NULL DEFAULT 'standard',
  ADD COLUMN IF NOT EXISTS discount_percent_snapshot integer NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS public.radio_tracks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  channel_id uuid NOT NULL REFERENCES public.radio_channels(id) ON DELETE CASCADE,
  title varchar(180) NOT NULL,
  object_key text NOT NULL UNIQUE,
  mime_type text NOT NULL,
  file_size_bytes bigint NOT NULL CHECK(file_size_bytes BETWEEN 1 AND 52428800),
  duration_seconds integer,
  sort_order integer NOT NULL DEFAULT 0 CHECK(sort_order BETWEEN 0 AND 100000),
  is_active boolean NOT NULL DEFAULT true,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS radio_tracks_channel_order_idx
  ON public.radio_tracks(channel_id,is_active,sort_order,created_at);

CREATE TABLE IF NOT EXISTS public.radio_playback_state (
  channel_id uuid PRIMARY KEY REFERENCES public.radio_channels(id) ON DELETE CASCADE,
  current_track_id uuid REFERENCES public.radio_tracks(id) ON DELETE SET NULL,
  started_at timestamptz,
  is_live boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.radio_tracks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.radio_playback_state ENABLE ROW LEVEL SECURITY;

INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES('radio-audio','radio-audio',true,52428800,
  ARRAY['audio/mpeg','audio/mp4','audio/aac','audio/ogg','audio/wav','audio/x-wav'])
ON CONFLICT(id) DO UPDATE SET public=true,file_size_limit=52428800,allowed_mime_types=EXCLUDED.allowed_mime_types;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='HALAWIN public radio audio read') THEN
    CREATE POLICY "HALAWIN public radio audio read" ON storage.objects
      FOR SELECT TO anon, authenticated USING (bucket_id='radio-audio');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='HALAWIN admins upload radio audio') THEN
    CREATE POLICY "HALAWIN admins upload radio audio" ON storage.objects
      FOR INSERT TO authenticated WITH CHECK (
        bucket_id='radio-audio' AND EXISTS (
          SELECT 1 FROM public.admin_user_roles ur
          JOIN public.admin_role_permissions rp ON rp.role_id=ur.role_id
          JOIN public.admin_permissions p ON p.id=rp.permission_id
          WHERE ur.user_id=(SELECT auth.uid()) AND p.code='content.manage'
        )
      );
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='HALAWIN admins update radio audio') THEN
    CREATE POLICY "HALAWIN admins update radio audio" ON storage.objects
      FOR UPDATE TO authenticated USING (
        bucket_id='radio-audio' AND EXISTS (
          SELECT 1 FROM public.admin_user_roles ur
          JOIN public.admin_role_permissions rp ON rp.role_id=ur.role_id
          JOIN public.admin_permissions p ON p.id=rp.permission_id
          WHERE ur.user_id=(SELECT auth.uid()) AND p.code='content.manage'
        )
      ) WITH CHECK (
        bucket_id='radio-audio' AND EXISTS (
          SELECT 1 FROM public.admin_user_roles ur
          JOIN public.admin_role_permissions rp ON rp.role_id=ur.role_id
          JOIN public.admin_permissions p ON p.id=rp.permission_id
          WHERE ur.user_id=(SELECT auth.uid()) AND p.code='content.manage'
        )
      );
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='HALAWIN admins delete radio audio') THEN
    CREATE POLICY "HALAWIN admins delete radio audio" ON storage.objects
      FOR DELETE TO authenticated USING (
        bucket_id='radio-audio' AND EXISTS (
          SELECT 1 FROM public.admin_user_roles ur
          JOIN public.admin_role_permissions rp ON rp.role_id=ur.role_id
          JOIN public.admin_permissions p ON p.id=rp.permission_id
          WHERE ur.user_id=(SELECT auth.uid()) AND p.code='content.manage'
        )
      );
  END IF;
END $$;
