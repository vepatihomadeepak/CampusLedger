import psycopg
import pytest

from conftest import ADMIN_URL, key, login


def balance(client, headers):
    return client.get("/me/accounts", headers=headers).json()[0]["balance_paise"]


def pay(client, world, amount, headers=None):
    return client.post("/payments", json={"merchant_id": world["shop"], "amount_paise": amount},
                       headers=headers or key(world["student"]))


def test_payment_moves_money(client, world):
    assert pay(client, world, 2500).status_code == 201
    assert balance(client, world["student"]) == 7500
    assert balance(client, world["shop_owner"]) == 2500


def test_cannot_overspend(client, world):
    assert pay(client, world, 10_001).status_code == 409
    assert balance(client, world["student"]) == 10_000


@pytest.mark.parametrize("amount", [0, -5, 10.5])
def test_bad_amounts_rejected(client, world, amount):
    assert pay(client, world, amount).status_code == 422


def test_retry_charges_once(client, world):
    headers = key(world["student"])
    first, second = pay(client, world, 100, headers), pay(client, world, 100, headers)
    assert first.json() == second.json()
    assert balance(client, world["student"]) == 9900
    assert pay(client, world, 200, headers).status_code == 422     # same key, new data


def test_partial_refunds_cannot_exceed_payment(client, world):
    payment = pay(client, world, 1000).json()["transfer_id"]

    def refund(amount):
        return client.post("/refunds", json={"payment_id": payment, "amount_paise": amount},
                           headers=key(world["shop_owner"])).status_code

    assert refund(600) == 201
    assert refund(600) == 403
    assert refund(400) == 201
    assert balance(client, world["student"]) == 10_000


def test_student_cannot_top_up(client, world):
    r = client.post("/topups", json={"wallet_id": world["wallet"], "amount_paise": 500},
                    headers=key(world["student"]))
    assert r.status_code == 403


def test_cannot_read_someone_elses_statement(client, world):
    client.post("/auth/register", json={"email": f"x-{world['tag']}@t.test", "full_name": "Other",
                                        "password": "password-123"})
    other = login(client, f"x-{world['tag']}@t.test")
    url = f"/accounts/{world['wallet']}/statement"
    assert client.get(url, headers=other).status_code == 404
    assert client.get(url, headers=world["student"]).json()[0]["balance_after_paise"] == 10_000


def test_history_cannot_be_edited(world):
    with psycopg.connect(ADMIN_URL) as db, pytest.raises(psycopg.errors.RaiseException):
        db.execute("DELETE FROM entries WHERE account_id = %s", (world["wallet"],))
