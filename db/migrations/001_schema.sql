-- Money is stored as whole paise in BIGINT. Never use FLOAT for money.
CREATE TABLE users (
    id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    email         text NOT NULL,
    full_name     text NOT NULL,
    password_hash text NOT NULL,
    role          text NOT NULL DEFAULT 'student'
                  CHECK (role IN ('student','merchant','admin')),
    created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX users_email_uq ON users (lower(email));

CREATE TABLE accounts (
    id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    owner_id       bigint REFERENCES users(id),          -- NULL for the system cash account
    kind           text NOT NULL CHECK (kind IN ('wallet','merchant','cash')),
    name           text NOT NULL,
    balance_paise  bigint NOT NULL DEFAULT 0,            -- cache of SUM(entries)
    allow_negative boolean NOT NULL DEFAULT false,
    created_at     timestamptz NOT NULL DEFAULT now(),
    CHECK (allow_negative OR balance_paise >= 0)
);
CREATE UNIQUE INDEX one_wallet_per_user ON accounts (owner_id) WHERE kind = 'wallet';

CREATE TABLE transfers (
    id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    idempotency_key uuid   NOT NULL,
    kind            text   NOT NULL CHECK (kind IN ('topup','payment','refund')),
    from_account    bigint NOT NULL REFERENCES accounts(id),
    to_account      bigint NOT NULL REFERENCES accounts(id),
    amount_paise    bigint NOT NULL CHECK (amount_paise > 0),
    refund_of       bigint REFERENCES transfers(id),
    created_by      bigint NOT NULL REFERENCES users(id),
    created_at      timestamptz NOT NULL DEFAULT now(),
    UNIQUE (created_by, idempotency_key),
    CHECK (from_account <> to_account),
    CHECK ((kind = 'refund') = (refund_of IS NOT NULL))
);
CREATE INDEX transfers_refund_of_idx ON transfers (refund_of) WHERE refund_of IS NOT NULL;

CREATE TABLE entries (
    id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    transfer_id  bigint NOT NULL REFERENCES transfers(id),
    account_id   bigint NOT NULL REFERENCES accounts(id),
    amount_paise bigint NOT NULL CHECK (amount_paise <> 0),   -- negative = money out
    created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX entries_account_idx  ON entries (account_id, id);
CREATE INDEX entries_transfer_idx ON entries (transfer_id);

INSERT INTO accounts (kind, name, allow_negative) VALUES ('cash', 'Campus cash desk', true);
