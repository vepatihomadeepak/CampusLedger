"""Fires payments at a running API and reports speed.
Usage: python scripts/load_test.py [total] [parallel]
Needs: the API running and scripts/seed.py already run."""
import os
import sys
import time
import uuid
from concurrent.futures import ThreadPoolExecutor

import httpx

BASE = os.environ.get("BASE_URL", "http://127.0.0.1:8000")
TOTAL = int(sys.argv[1]) if len(sys.argv) > 1 else 1000
PARALLEL = int(sys.argv[2]) if len(sys.argv) > 2 else 20


def auth(http, email, password):
    r = http.post("/auth/login", json={"email": email, "password": password})
    r.raise_for_status()
    return {"Authorization": f"Bearer {r.json()['token']}"}


with httpx.Client(base_url=BASE, timeout=30) as http:
    email = f"load-{uuid.uuid4().hex[:8]}@campus.test"
    http.post("/auth/register", json={"email": email, "full_name": "Load",
                                      "password": "password-123"}).raise_for_status()
    student = auth(http, email, "password-123")
    admin = auth(http, "admin@campus.test", os.environ.get("SEED_PASSWORD", "change-me-123"))
    wallet = http.get("/me/accounts", headers=student).json()[0]["id"]
    shop = http.get("/merchants", headers=student).json()[0]["id"]
    http.post("/topups", json={"wallet_id": wallet, "amount_paise": TOTAL},
              headers={**admin, "Idempotency-Key": str(uuid.uuid4())}).raise_for_status()

    def one(_):
        start = time.perf_counter()
        r = http.post("/payments", json={"merchant_id": shop, "amount_paise": 1},
                      headers={**student, "Idempotency-Key": str(uuid.uuid4())})
        return r.status_code, (time.perf_counter() - start) * 1000

    began = time.perf_counter()
    with ThreadPoolExecutor(PARALLEL) as pool:
        results = list(pool.map(one, range(TOTAL)))
    seconds = time.perf_counter() - began

times = sorted(ms for _, ms in results)
print(f"ok={sum(c == 201 for c, _ in results)}/{TOTAL}  {TOTAL / seconds:.0f} req/s  "
      f"p50={times[len(times) // 2]:.0f} ms  p95={times[int(len(times) * .95)]:.0f} ms")
