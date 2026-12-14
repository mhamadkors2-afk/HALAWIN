-- HALAWIN migration 0018: operational audio source configuration.
-- Stream URLs are supplied by the platform operator; no paid streaming provider is provisioned.
ALTER TABLE public.live_rooms
  ADD COLUMN IF NOT EXISTS stream_url text;

ALTER TABLE public.live_rooms
  ADD CONSTRAINT live_rooms_stream_url_https
  CHECK (stream_url IS NULL OR stream_url ~* '^https://')
  NOT VALID;

ALTER TABLE public.radio_channels
  ADD CONSTRAINT radio_channels_stream_url_https
  CHECK (stream_url IS NULL OR stream_url ~* '^https://')
  NOT VALID;

ALTER TABLE public.radio_programs
  ADD COLUMN IF NOT EXISTS cover_url text;

CREATE INDEX IF NOT EXISTS radio_programs_published_schedule_idx
  ON public.radio_programs(channel_id, starts_at)
  WHERE is_published = true;
