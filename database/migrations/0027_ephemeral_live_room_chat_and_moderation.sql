-- HALAWIN migration 0027:
-- Live-room comments are transient Realtime broadcasts and must never be persisted.
-- Moderation bans are durable and independent from comment messages.

ALTER TABLE public.live_rooms
  ADD COLUMN IF NOT EXISTS question_enabled boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS question_text text;

CREATE TABLE IF NOT EXISTS public.live_room_comment_bans (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  room_id uuid NOT NULL REFERENCES public.live_rooms(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE CASCADE,
  banned_by uuid NOT NULL REFERENCES auth.users(id),
  reason text NOT NULL CHECK (char_length(reason) BETWEEN 3 AND 500),
  created_at timestamptz NOT NULL DEFAULT now(),
  revoked_at timestamptz,
  revoked_by uuid REFERENCES auth.users(id)
);

ALTER TABLE public.live_room_comment_bans ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.live_room_comment_bans FROM anon, authenticated;

CREATE UNIQUE INDEX IF NOT EXISTS live_room_comment_bans_active_unique
  ON public.live_room_comment_bans(room_id, user_id)
  WHERE revoked_at IS NULL;

CREATE INDEX IF NOT EXISTS live_room_comment_bans_user_active_idx
  ON public.live_room_comment_bans(user_id, room_id)
  WHERE revoked_at IS NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.live_room_comment_bans'::regclass
      AND conname = 'live_room_comment_bans_banned_by_fkey'
  ) THEN
    ALTER TABLE public.live_room_comment_bans
      ADD CONSTRAINT live_room_comment_bans_banned_by_fkey
      FOREIGN KEY (banned_by) REFERENCES auth.users(id);
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.live_room_comment_bans'::regclass
      AND conname = 'live_room_comment_bans_revoked_by_fkey'
  ) THEN
    ALTER TABLE public.live_room_comment_bans
      ADD CONSTRAINT live_room_comment_bans_revoked_by_fkey
      FOREIGN KEY (revoked_by) REFERENCES auth.users(id);
  END IF;
END $$;

DROP TABLE IF EXISTS public.live_room_comments;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'realtime'
      AND tablename = 'messages'
      AND policyname = 'halawin_live_room_broadcast_receive'
  ) THEN
    CREATE POLICY halawin_live_room_broadcast_receive
      ON realtime.messages
      FOR SELECT
      TO anon
      USING (
        extension = 'broadcast'
        AND realtime.topic() = 'halawin:live:main'
      );
  END IF;
END $$;
