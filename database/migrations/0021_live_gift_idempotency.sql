-- HALAWIN migration 0021: prevent duplicate gift charges on network retries.
ALTER TABLE public.live_room_gifts ADD COLUMN IF NOT EXISTS idempotency_key text;
UPDATE public.live_room_gifts SET idempotency_key='legacy-'||id::text WHERE idempotency_key IS NULL;
ALTER TABLE public.live_room_gifts ALTER COLUMN idempotency_key SET NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS live_room_gifts_sender_idempotency_idx ON public.live_room_gifts(sender_user_id,idempotency_key);