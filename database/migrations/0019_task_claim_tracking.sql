-- HALAWIN migration 0019: distinguish task completion from reward claim.
ALTER TABLE public.user_task_progress ADD COLUMN IF NOT EXISTS claimed_at timestamptz;
