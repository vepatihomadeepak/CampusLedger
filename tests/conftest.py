import os
import uuid

import psycopg
import pytest

os.environ.setdefault("JWT_SECRET", "test-secret-that-is-at-least-32-bytes-long")
ADMIN_URL = os.environ.get("ADMIN_URL",
                           "postgresql://postgres:postgres@localhost:5432/campusledger")
os.environ["ADMIN_URL"] = ADMIN_URL

from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402
from app.security import hasher  # noqa: E402


def login(client, email, password="password-123"):
    token = client.post("/auth/login", json={"email": email, "password": password}).json()["token"]
    return {"Authorization": f"Bearer {token}"}


def key(headers):
    return {**headers, "Idempotency-Key": str(uuid.uuid4())}


@pytest.fixture(scope="session")
def client():
    with TestClient(app) as c:
        yield c


@pytest.fixture
def world(client):
    """A fresh admin, shop and funded student for every test."""
    tag = uuid.uuid4().hex[:10]
    made = {}
    with psycopg.connect(ADMIN_URL) as db:
        for role in ("admin", "merchant"):
            made[role] = db.execute(
                "INSERT INTO users (email, full_name, password_hash, role) "
                "VALUES (%s,%s,%s,%s) RETURNING id",
                (f"{role}-{tag}@t.test", role, hasher.hash("password-123"), role)).fetchone()[0]
        shop = db.execute("INSERT INTO accounts (owner_id, kind, name) "
                          "VALUES (%s,'merchant','Shop') RETURNING id",
                          (made["merchant"],)).fetchone()[0]
    client.post("/auth/register", json={"email": f"s-{tag}@t.test", "full_name": "Student",
                                        "password": "password-123"})
    student = login(client, f"s-{tag}@t.test")
    admin = login(client, f"admin-{tag}@t.test")
    wallet = client.get("/me/accounts", headers=student).json()[0]["id"]
    client.post("/topups", json={"wallet_id": wallet, "amount_paise": 10_000}, headers=key(admin))
    return {"student": student, "admin": admin, "shop_owner": login(client, f"merchant-{tag}@t.test"),
            "shop": shop, "wallet": wallet, "tag": tag}
