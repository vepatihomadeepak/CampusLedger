-- Fake history for query tuning. Use a throwaway database only.
-- psql "$ADMIN_URL" -v n=1000000 -f scripts/bulk_data.sql
\set ON_ERROR_STOP on
BEGIN;
INSERT INTO transfers (idempotency_key, kind, from_account, to_account, amount_paise,
                       created_by, created_at)
SELECT gen_random_uuid(), 'topup', c.id, w.id, 100 + (g % 5000), a.id,
       now() - (:n - g) * interval '10 seconds'
FROM generate_series(1, :n) g
CROSS JOIN (SELECT id FROM accounts WHERE kind = 'cash') c
CROSS JOIN (SELECT id FROM users WHERE role = 'admin' LIMIT 1) a
JOIN (SELECT id, row_number() OVER (ORDER BY id) - 1 AS rn, count(*) OVER () AS total
      FROM accounts WHERE kind = 'wallet') w ON w.rn = g % w.total
ORDER BY g;

INSERT INTO entries (transfer_id, account_id, amount_paise, created_at)
SELECT t.id, x.account_id, x.amount, t.created_at
FROM transfers t
CROSS JOIN LATERAL (VALUES (t.from_account, -t.amount_paise),
                           (t.to_account, t.amount_paise)) x(account_id, amount)
WHERE NOT EXISTS (SELECT 1 FROM entries e WHERE e.transfer_id = t.id)
ORDER BY t.id;

UPDATE accounts a SET balance_paise = s.total
FROM (SELECT account_id, sum(amount_paise) AS total FROM entries GROUP BY 1) s
WHERE s.account_id = a.id;
COMMIT;
ANALYZE;
