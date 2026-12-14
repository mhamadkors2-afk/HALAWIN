-- HALAWIN migration 0024: session-scoped live activity, premium frames, and sticker reactions.
ALTER TABLE public.subscription_plans
  ADD COLUMN IF NOT EXISTS profile_frame_key text NOT NULL DEFAULT 'none',
  ADD COLUMN IF NOT EXISTS comment_frame_key text NOT NULL DEFAULT 'standard';
ALTER TABLE public.user_subscriptions
  ADD COLUMN IF NOT EXISTS profile_frame_key_snapshot text NOT NULL DEFAULT 'none',
  ADD COLUMN IF NOT EXISTS comment_frame_key_snapshot text NOT NULL DEFAULT 'standard';
ALTER TABLE public.subscription_plans DROP CONSTRAINT IF EXISTS subscription_plans_profile_frame_key_check;
ALTER TABLE public.subscription_plans ADD CONSTRAINT subscription_plans_profile_frame_key_check
  CHECK (profile_frame_key IN ('none','amethyst','royal','aurora','gold'));
ALTER TABLE public.subscription_plans DROP CONSTRAINT IF EXISTS subscription_plans_comment_frame_key_check;
ALTER TABLE public.subscription_plans ADD CONSTRAINT subscription_plans_comment_frame_key_check
  CHECK (comment_frame_key IN ('standard','ornate','royal','crystal','neon'));
ALTER TABLE public.user_subscriptions DROP CONSTRAINT IF EXISTS user_subscriptions_profile_frame_key_snapshot_check;
ALTER TABLE public.user_subscriptions ADD CONSTRAINT user_subscriptions_profile_frame_key_snapshot_check
  CHECK (profile_frame_key_snapshot IN ('none','amethyst','royal','aurora','gold'));
ALTER TABLE public.user_subscriptions DROP CONSTRAINT IF EXISTS user_subscriptions_comment_frame_key_snapshot_check;
ALTER TABLE public.user_subscriptions ADD CONSTRAINT user_subscriptions_comment_frame_key_snapshot_check
  CHECK (comment_frame_key_snapshot IN ('standard','ornate','royal','crystal','neon'));
CREATE INDEX IF NOT EXISTS live_room_reactions_room_created_idx ON public.live_room_reactions(room_id, created_at DESC);
CREATE INDEX IF NOT EXISTS user_notifications_user_id_id_idx ON public.user_notifications(user_id, id DESC);
