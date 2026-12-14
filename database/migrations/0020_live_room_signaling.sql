-- HALAWIN migration 0020: short-lived WebRTC signaling messages for admin-to-listener audio.
CREATE TABLE IF NOT EXISTS public.live_room_signals (
  id bigserial PRIMARY KEY,
  room_id uuid NOT NULL REFERENCES public.live_rooms(id) ON DELETE CASCADE,
  sender_id text NOT NULL,
  sender_role text NOT NULL CHECK (sender_role IN ('admin','customer')),
  target_id text,
  event_type text NOT NULL CHECK (event_type IN ('join','offer','answer','ice','leave')),
  payload jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(payload)='object'),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS live_room_signals_room_id_idx ON public.live_room_signals(room_id,id);
CREATE INDEX IF NOT EXISTS live_room_signals_created_idx ON public.live_room_signals(created_at);