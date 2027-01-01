-- Statement with running balance (window function). security_invoker keeps RLS on.
CREATE VIEW account_statement WITH (security_invoker = true) AS
SELECT e.account_id, e.id AS entry_id, t.id AS transfer_id, t.kind,
       e.amount_paise,
       sum(e.amount_paise) OVER (PARTITION BY e.account_id ORDER BY e.id) AS balance_after_paise,
       e.created_at
FROM entries e JOIN transfers t ON t.id = e.transfer_id;

-- Public shop list: names only, no balances.
CREATE VIEW merchants AS SELECT id, name FROM accounts WHERE kind = 'merchant';

-- Daily sales per shop in Indian time, ranked within each day.
CREATE VIEW merchant_daily_sales WITH (security_invoker = true) AS
WITH daily AS (
    SELECT to_account AS account_id,
           (created_at AT TIME ZONE 'Asia/Kolkata')::date AS day,
           count(*) AS payments, sum(amount_paise) AS gross_paise
    FROM transfers WHERE kind = 'payment' GROUP BY 1, 2
)
SELECT *, rank() OVER (PARTITION BY day ORDER BY gross_paise DESC) AS rank_that_day
FROM daily;

-- Must ALWAYS return zero rows.
CREATE VIEW reconciliation_errors AS
SELECT a.id, a.balance_paise, coalesce(sum(e.amount_paise), 0) AS ledger_paise
FROM accounts a LEFT JOIN entries e ON e.account_id = a.id
GROUP BY a.id HAVING a.balance_paise <> coalesce(sum(e.amount_paise), 0);

GRANT SELECT ON account_statement, merchants, merchant_daily_sales TO campus_api;
