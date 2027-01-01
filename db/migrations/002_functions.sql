-- Who is making the request? The API sets this per transaction.
CREATE FUNCTION app_user_id() RETURNS bigint LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('app.user_id', true), '')::bigint $$;

-- The ONLY way money moves.
-- Errors: CL001 insufficient funds, CL002 not allowed or invalid, CL003 key reused.
CREATE FUNCTION post_transfer(
    p_key uuid, p_kind text, p_from bigint, p_to bigint,
    p_amount bigint, p_refund_of bigint DEFAULT NULL
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
    v_actor   bigint := app_user_id();
    v_role    text;
    v_id      bigint;
    v_old     transfers%ROWTYPE;
    v_orig    transfers%ROWTYPE;
    v_from    accounts%ROWTYPE;
    v_to      accounts%ROWTYPE;
    v_already bigint;
BEGIN
    SELECT role INTO v_role FROM users WHERE id = v_actor;
    IF v_role IS NULL THEN
        RAISE EXCEPTION 'unknown user' USING ERRCODE = 'CL002';
    END IF;
    IF p_amount IS NULL OR p_amount <= 0 THEN
        RAISE EXCEPTION 'amount must be positive' USING ERRCODE = 'CL002';
    END IF;

    -- 1. Claim the idempotency key. A concurrent duplicate waits here.
    INSERT INTO transfers (idempotency_key, kind, from_account, to_account,
                           amount_paise, refund_of, created_by)
    VALUES (p_key, p_kind, p_from, p_to, p_amount, p_refund_of, v_actor)
    ON CONFLICT (created_by, idempotency_key) DO NOTHING
    RETURNING id INTO v_id;

    IF v_id IS NULL THEN                       -- a retry
        SELECT * INTO v_old FROM transfers
         WHERE created_by = v_actor AND idempotency_key = p_key;
        IF (v_old.kind, v_old.from_account, v_old.to_account, v_old.amount_paise, v_old.refund_of)
           IS DISTINCT FROM (p_kind, p_from, p_to, p_amount, p_refund_of) THEN
            RAISE EXCEPTION 'key reused with different data' USING ERRCODE = 'CL003';
        END IF;
        RETURN v_old.id;
    END IF;

    -- 2. Lock both accounts in id order, so two transfers cannot deadlock.
    --    NO KEY UPDATE does not clash with the locks foreign keys take.
    PERFORM 1 FROM accounts WHERE id IN (p_from, p_to) ORDER BY id FOR NO KEY UPDATE;
    SELECT * INTO v_from FROM accounts WHERE id = p_from;
    SELECT * INTO v_to   FROM accounts WHERE id = p_to;

    -- 3. Rules for each kind.
    IF p_kind = 'topup' THEN
        IF v_role <> 'admin' OR v_from.kind <> 'cash' OR v_to.kind <> 'wallet' THEN
            RAISE EXCEPTION 'top-up not allowed' USING ERRCODE = 'CL002';
        END IF;
    ELSIF p_kind = 'payment' THEN
        IF v_from.owner_id IS DISTINCT FROM v_actor
           OR v_from.kind <> 'wallet' OR v_to.kind <> 'merchant' THEN
            RAISE EXCEPTION 'payment not allowed' USING ERRCODE = 'CL002';
        END IF;
    ELSIF p_kind = 'refund' THEN
        SELECT * INTO v_orig FROM transfers WHERE id = p_refund_of;
        IF v_from.owner_id IS DISTINCT FROM v_actor
           OR v_orig.kind IS DISTINCT FROM 'payment'
           OR v_orig.to_account <> p_from OR v_orig.from_account <> p_to THEN
            RAISE EXCEPTION 'refund not allowed' USING ERRCODE = 'CL002';
        END IF;
        SELECT coalesce(sum(amount_paise), 0) INTO v_already
          FROM transfers WHERE refund_of = p_refund_of AND id <> v_id;
        IF v_already + p_amount > v_orig.amount_paise THEN
            RAISE EXCEPTION 'refund is larger than the payment' USING ERRCODE = 'CL002';
        END IF;
    ELSE
        RAISE EXCEPTION 'unknown kind' USING ERRCODE = 'CL002';
    END IF;

    IF NOT v_from.allow_negative AND v_from.balance_paise < p_amount THEN
        RAISE EXCEPTION 'insufficient funds' USING ERRCODE = 'CL001';
    END IF;

    -- 4. Double entry plus cached balances, all in one transaction.
    INSERT INTO entries (transfer_id, account_id, amount_paise)
    VALUES (v_id, p_from, -p_amount), (v_id, p_to, p_amount);
    UPDATE accounts SET balance_paise = balance_paise - p_amount WHERE id = p_from;
    UPDATE accounts SET balance_paise = balance_paise + p_amount WHERE id = p_to;
    RETURN v_id;
END $$;

-- Safety net: every transfer must sum to zero at commit time.
-- SECURITY DEFINER matters: without it, row-level security hides one side of
-- the transfer from this check and every payment fails.
CREATE FUNCTION check_balanced() RETURNS trigger LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
    IF (SELECT sum(amount_paise) FROM entries WHERE transfer_id = NEW.transfer_id) <> 0 THEN
        RAISE EXCEPTION 'transfer % is unbalanced', NEW.transfer_id;
    END IF;
    RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER entries_balanced AFTER INSERT ON entries
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_balanced();

-- History is append-only. Mistakes are fixed with a refund, never an edit.
CREATE FUNCTION forbid_change() RETURNS trigger LANGUAGE plpgsql AS
$$ BEGIN RAISE EXCEPTION '% is append-only', TG_TABLE_NAME; END $$;
CREATE TRIGGER transfers_append_only BEFORE UPDATE OR DELETE ON transfers
    FOR EACH ROW EXECUTE FUNCTION forbid_change();
CREATE TRIGGER entries_append_only BEFORE UPDATE OR DELETE ON entries
    FOR EACH ROW EXECUTE FUNCTION forbid_change();
