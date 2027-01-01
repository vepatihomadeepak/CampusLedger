from contextlib import asynccontextmanager
from uuid import UUID

import psycopg
from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import JSONResponse

from . import schemas
from .db import pool, transaction
from .security import check_password, current_user, hasher, make_token


@asynccontextmanager
async def lifespan(_app):
    pool.open()
    yield
    pool.close()


app = FastAPI(title="CampusLedger", lifespan=lifespan)
STATUS = {"CL001": 409, "CL002": 403, "CL003": 422}


@app.exception_handler(psycopg.Error)
async def database_error(_req: Request, exc: psycopg.Error):
    code = STATUS.get(exc.sqlstate)
    if code:
        return JSONResponse({"detail": exc.diag.message_primary}, status_code=code)
    raise exc


@app.get("/health")
def health():
    with transaction() as db:
        db.execute("SELECT 1")
    return {"ok": True}


@app.post("/auth/register", status_code=201)
def register(body: schemas.Register):
    try:
        with transaction() as db:
            user = db.execute(
                "INSERT INTO users (email, full_name, password_hash) "
                "VALUES (%s, %s, %s) RETURNING id",
                (body.email, body.full_name, hasher.hash(body.password))).fetchone()
            db.execute("SELECT set_config('app.user_id', %s, true)", (str(user["id"]),))
            db.execute("INSERT INTO accounts (owner_id, kind, name) VALUES (%s, 'wallet', %s)",
                       (user["id"], body.full_name))
    except psycopg.errors.UniqueViolation:
        raise HTTPException(409, "email already registered")
    return {"id": user["id"]}


@app.post("/auth/login")
def login(body: schemas.Login):
    with transaction() as db:
        user = db.execute("SELECT id, password_hash FROM users WHERE lower(email) = lower(%s)",
                          (body.email,)).fetchone()
    if not user or not check_password(user["password_hash"], body.password):
        raise HTTPException(401, "wrong email or password")
    return {"token": make_token(user["id"])}


@app.get("/me/accounts")
def my_accounts(uid: int = Depends(current_user)):
    with transaction(uid) as db:
        return db.execute("SELECT id, kind, name, balance_paise FROM accounts "
                          "WHERE owner_id = %s ORDER BY id", (uid,)).fetchall()


@app.get("/merchants")
def merchants(uid: int = Depends(current_user)):
    with transaction(uid) as db:
        return db.execute("SELECT id, name FROM merchants ORDER BY name").fetchall()


def post(db, key, kind, source, target, amount, refund_of=None):
    row = db.execute("SELECT post_transfer(%s, %s, %s, %s, %s, %s) AS id",
                     (key, kind, source, target, amount, refund_of)).fetchone()
    return {"transfer_id": row["id"]}


@app.post("/topups", status_code=201)
def top_up(body: schemas.TopUp, uid: int = Depends(current_user),
           idempotency_key: UUID = Header()):
    with transaction(uid) as db:
        cash = db.execute("SELECT id FROM accounts WHERE kind = 'cash'").fetchone()
        if not cash:                      # RLS hides it from everyone but admins
            raise HTTPException(403, "admins only")
        return post(db, idempotency_key, "topup", cash["id"], body.wallet_id, body.amount_paise)


@app.post("/payments", status_code=201)
def pay(body: schemas.Payment, uid: int = Depends(current_user),
        idempotency_key: UUID = Header()):
    with transaction(uid) as db:
        wallet = db.execute("SELECT id FROM accounts WHERE owner_id = %s AND kind = 'wallet'",
                            (uid,)).fetchone()
        if not wallet:
            raise HTTPException(403, "you have no wallet")
        return post(db, idempotency_key, "payment", wallet["id"], body.merchant_id,
                    body.amount_paise)


@app.post("/refunds", status_code=201)
def refund(body: schemas.Refund, uid: int = Depends(current_user),
           idempotency_key: UUID = Header()):
    with transaction(uid) as db:
        original = db.execute("SELECT from_account, to_account FROM transfers "
                              "WHERE id = %s AND kind = 'payment'", (body.payment_id,)).fetchone()
        if not original:
            raise HTTPException(404, "payment not found")
        return post(db, idempotency_key, "refund", original["to_account"],
                    original["from_account"], body.amount_paise, body.payment_id)


@app.get("/accounts/{account_id}/statement")
def statement(account_id: int, limit: int = 50, before: int | None = None,
              uid: int = Depends(current_user)):
    limit = max(1, min(limit, 100))
    with transaction(uid) as db:
        if not db.execute("SELECT 1 FROM accounts WHERE id = %s", (account_id,)).fetchone():
            raise HTTPException(404, "account not found")
        return db.execute(
            "SELECT entry_id, transfer_id, kind, amount_paise, balance_after_paise, created_at "
            "FROM account_statement WHERE account_id = %s "
            "AND (%s::bigint IS NULL OR entry_id < %s) ORDER BY entry_id DESC LIMIT %s",
            (account_id, before, before, limit)).fetchall()
