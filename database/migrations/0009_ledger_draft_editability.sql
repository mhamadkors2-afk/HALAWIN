-- HALAWIN migration 0009: draft ledger lines may be corrected; posted lines remain immutable.
CREATE OR REPLACE FUNCTION public.prevent_ledger_entry_mutation()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  transaction_status text;
BEGIN
  SELECT status INTO transaction_status
  FROM public.ledger_transactions
  WHERE id=COALESCE(OLD.transaction_id,NEW.transaction_id);

  IF transaction_status IN ('posted','reversed') THEN
    RAISE EXCEPTION 'ledger entries for posted transactions are immutable';
  END IF;

  IF TG_OP='DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$$;
