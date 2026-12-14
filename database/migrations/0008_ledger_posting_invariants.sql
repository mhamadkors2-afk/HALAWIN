-- HALAWIN migration 0008: enforce balanced postings and safe reversal status changes.
CREATE OR REPLACE FUNCTION public.prevent_posted_ledger_transaction_mutation()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF OLD.status IN ('posted','reversed') THEN
    IF TG_OP='UPDATE'
       AND OLD.status='posted'
       AND NEW.status='reversed'
       AND (to_jsonb(NEW) - 'status') = (to_jsonb(OLD) - 'status') THEN
      RETURN NEW;
    END IF;
    RAISE EXCEPTION 'posted ledger transactions are immutable except one-way reversal marking';
  END IF;
  IF TG_OP='DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.ensure_balanced_ledger_posting()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  debit_total numeric;
  credit_total numeric;
  entry_count bigint;
BEGIN
  IF OLD.status='draft' AND NEW.status='posted' THEN
    SELECT
      COALESCE(SUM(amount) FILTER (WHERE side='debit'),0),
      COALESCE(SUM(amount) FILTER (WHERE side='credit'),0),
      COUNT(*)
    INTO debit_total,credit_total,entry_count
    FROM public.ledger_entries
    WHERE transaction_id=NEW.id AND unit_code=NEW.unit_code;

    IF entry_count < 2 OR debit_total <= 0 OR debit_total <> credit_total THEN
      RAISE EXCEPTION 'ledger transaction % is not balanced', NEW.id;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS ledger_transactions_balanced_posting ON public.ledger_transactions;
CREATE TRIGGER ledger_transactions_balanced_posting
BEFORE UPDATE OF status ON public.ledger_transactions
FOR EACH ROW EXECUTE FUNCTION public.ensure_balanced_ledger_posting();
