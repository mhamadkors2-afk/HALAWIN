-- HALAWIN migration 0012: manual cash-prize claims (no wallet withdrawal or automatic payout).
ALTER TABLE public.wheel_segments
  DROP CONSTRAINT IF EXISTS wheel_segments_prize_type_check;
ALTER TABLE public.wheel_segments
  ADD CONSTRAINT wheel_segments_prize_type_check
  CHECK (prize_type = ANY (ARRAY[
    'TOKENS','POINTS','WALLET_CREDIT','CASH_REWARD','PHYSICAL',
    'COUPON','SUBSCRIPTION','FREE_SPIN','NO_PRIZE'
  ]::text[]));

ALTER TABLE public.wheel_prize_claims
  DROP CONSTRAINT IF EXISTS wheel_prize_claims_prize_type_check;
ALTER TABLE public.wheel_prize_claims
  ADD CONSTRAINT wheel_prize_claims_prize_type_check
  CHECK (prize_type = ANY (ARRAY[
    'CASH_REWARD','PHYSICAL','COUPON','SUBSCRIPTION'
  ]::text[]));

ALTER TABLE public.wheel_prize_claims
  ADD COLUMN IF NOT EXISTS currency_code text NOT NULL DEFAULT 'SYP';

ALTER TABLE public.wheel_prize_claims
  ADD CONSTRAINT wheel_cash_reward_currency_check
  CHECK (prize_type <> 'CASH_REWARD' OR currency_code = 'SYP');

CREATE INDEX IF NOT EXISTS wheel_cash_reward_pending_idx
  ON public.wheel_prize_claims(created_at DESC)
  WHERE prize_type='CASH_REWARD' AND status IN ('pending_review','approved','ready_for_delivery');
