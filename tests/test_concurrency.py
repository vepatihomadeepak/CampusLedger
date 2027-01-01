from concurrent.futures import ThreadPoolExecutor

import psycopg

from conftest import ADMIN_URL, key


def run(client, world, headers_for, amount, n):
    def one(i):
        return client.post("/payments", headers=headers_for(i),
                           json={"merchant_id": world["shop"], "amount_paise": amount})
    with ThreadPoolExecutor(20) as pool:
        return list(pool.map(one, range(n)))


def assert_books_balance():
    with psycopg.connect(ADMIN_URL) as db:
        assert db.execute("SELECT * FROM reconciliation_errors").fetchall() == []
        assert db.execute("SELECT coalesce(sum(amount_paise),0) FROM entries").fetchone()[0] == 0


def test_100_payments_but_money_for_only_10(client, world):
    results = run(client, world, lambda i: key(world["student"]), 1000, 100)
    codes = [r.status_code for r in results]
    assert codes.count(201) == 10 and codes.count(409) == 90
    assert_books_balance()


def test_50_copies_of_one_request_charge_once(client, world):
    headers = key(world["student"])
    results = run(client, world, lambda i: headers, 1000, 50)
    assert {r.status_code for r in results} == {201}
    assert len({r.json()["transfer_id"] for r in results}) == 1
    assert_books_balance()
