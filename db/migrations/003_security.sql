-- The API logs in as this limited role, never as the database owner.
-- The password is for local development only. Change it before deploying.
CREATE ROLE campus_api LOGIN PASSWORD 'dev_only_password';

CREATE FUNCTION is_admin() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS
$$ SELECT EXISTS (SELECT 1 FROM users WHERE id = app_user_id() AND role = 'admin') $$;

GRANT USAGE ON SCHEMA public TO campus_api;
GRANT SELECT ON users, accounts, transfers, entries TO campus_api;
GRANT INSERT (email, full_name, password_hash) ON users TO campus_api;
GRANT INSERT (owner_id, kind, name) ON accounts TO campus_api;
REVOKE EXECUTE ON FUNCTION post_transfer FROM PUBLIC;
GRANT EXECUTE ON FUNCTION post_transfer TO campus_api;

ALTER TABLE accounts  ENABLE ROW LEVEL SECURITY;
ALTER TABLE transfers ENABLE ROW LEVEL SECURITY;
ALTER TABLE entries   ENABLE ROW LEVEL SECURITY;

CREATE POLICY accounts_read ON accounts FOR SELECT TO campus_api
    USING (owner_id = app_user_id() OR is_admin());
CREATE POLICY accounts_signup ON accounts FOR INSERT TO campus_api
    WITH CHECK (owner_id = app_user_id() AND kind = 'wallet');
CREATE POLICY transfers_read ON transfers FOR SELECT TO campus_api
    USING (is_admin() OR EXISTS (SELECT 1 FROM accounts a
           WHERE a.owner_id = app_user_id() AND a.id IN (from_account, to_account)));
CREATE POLICY entries_read ON entries FOR SELECT TO campus_api
    USING (is_admin() OR EXISTS (SELECT 1 FROM accounts a
           WHERE a.owner_id = app_user_id() AND a.id = account_id));
