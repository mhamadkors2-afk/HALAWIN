-- HALAWIN migration 0028:
-- Add provider-neutral live-room audio delivery state for Cloudflare Realtime SFU.
-- The existing legacy WebRTC path remains the default until an SFU publication is active.

ALTER TABLE public.live_rooms
  ADD COLUMN IF NOT EXISTS audio_delivery_provider text NOT NULL DEFAULT 'legacy_webrtc',
  ADD COLUMN IF NOT EXISTS audio_publisher_session_id text,
  ADD COLUMN IF NOT EXISTS audio_track_name text,
  ADD COLUMN IF NOT EXISTS audio_publisher_mid text,
  ADD COLUMN IF NOT EXISTS audio_published_at timestamptz;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.live_rooms'::regclass
      AND conname = 'live_rooms_audio_delivery_provider_check'
  ) THEN
    ALTER TABLE public.live_rooms
      ADD CONSTRAINT live_rooms_audio_delivery_provider_check
      CHECK (audio_delivery_provider IN ('legacy_webrtc', 'cloudflare_realtime_sfu'));
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS live_rooms_audio_publisher_session_idx
  ON public.live_rooms(audio_publisher_session_id)
  WHERE audio_publisher_session_id IS NOT NULL;
