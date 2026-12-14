-- HALAWIN migration 0025: retain each live-room sticker reaction as a session event.
ALTER TABLE public.live_room_reactions
  DROP CONSTRAINT IF EXISTS live_room_reactions_room_id_user_id_reaction_code_key;
CREATE INDEX IF NOT EXISTS live_room_reactions_user_created_idx
  ON public.live_room_reactions(room_id, user_id, created_at DESC);
