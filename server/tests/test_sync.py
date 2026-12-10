import uuid
from concurrent.futures import ThreadPoolExecutor

from fastapi.testclient import TestClient

from zena_server.main import create_app

from .conftest import Biz, make_settings


def ch(table, id, **data):
    return {"table": table, "id": id, "data": {"id": id, **data}}


def test_health(client):
    assert client.get("/v1/health").json()["ok"] is True


def test_first_device_creates_business_and_second_needs_same_key(client, biz):
    d1 = biz.device()
    assert d1
    # همان کلید: دستگاه دوم هم ثبت می‌شود
    biz.device()
    # کلید دیگر: رد می‌شود
    r = client.post(
        f"{biz.base}/devices",
        json={"device_id": str(uuid.uuid4())},
        headers={"Authorization": "Bearer " + "x" * 64},
    )
    assert r.status_code == 403
    # بدون کلید
    assert client.get(f"{biz.base}/pull").status_code == 401
    # کسب‌وکار ناشناخته
    other = Biz(client)
    assert client.get(f"{other.base}/pull", headers=other.auth).status_code == 404


def test_push_then_pull_in_order(biz):
    d1, d2 = biz.device(), biz.device()
    r = biz.push(d1, [ch("parties", "p1", name="علی"), ch("events", "e1", kind="sale", amount=1000)])
    assert r.status_code == 200 and r.json()["last_seq"] == 2
    r = biz.push(d2, [ch("journal_lines", "j1", event_id="e1", debit=1000)])
    assert r.json()["last_seq"] == 3

    got = biz.pull()
    assert [c["id"] for c in got["changes"]] == ["p1", "e1", "j1"]
    assert got["changes"][0]["data"]["name"] == "علی"
    assert got["changes"][0]["device_id"] == d1
    assert got["next"] == 3 and got["more"] is False
    assert biz.pull(after=3)["changes"] == []
    assert [c["id"] for c in biz.pull(after=2)["changes"]] == ["j1"]


def test_same_batch_twice_is_ignored(biz):
    d = biz.device()
    batch = str(uuid.uuid4())
    assert biz.push(d, [ch("events", "e1", kind="sale")], batch).json() == {"last_seq": 1, "duplicate": False}
    again = biz.push(d, [ch("events", "e1", kind="sale")], batch).json()
    assert again == {"last_seq": 1, "duplicate": True}
    assert len(biz.pull()["changes"]) == 1


def test_ledger_rows_are_accepted_once_master_rows_keep_latest(biz):
    d1, d2 = biz.device(), biz.device()
    biz.push(d1, [ch("events", "e1", amount=1000), ch("items", "i1", name="برنج")])
    # دستگاه دیگر همان رویداد را با محتوای دیگر می‌فرستد: نادیده گرفته می‌شود
    biz.push(d2, [ch("events", "e1", amount=999999), ch("items", "i1", name="برنج طارم")])
    changes = biz.pull()["changes"]
    events = [c for c in changes if c["table"] == "events"]
    assert len(events) == 1 and events[0]["data"]["amount"] == 1000
    items = [c["data"]["name"] for c in changes if c["table"] == "items"]
    assert items == ["برنج", "برنج طارم"]  # به ترتیب؛ آخری برنده است


def test_unknown_table_rejected(biz):
    d = biz.device()
    assert biz.push(d, [ch("sqlite_master", "x")]).status_code == 422
    assert biz.push(d, [ch("stock_balances", "x")]).status_code == 422


def test_businesses_are_isolated(client, biz):
    d = biz.device()
    biz.push(d, [ch("parties", "p1", name="علی")])
    other = Biz(client)
    other.device()
    assert other.pull()["changes"] == []
    # کلید کسب‌وکار دیگر روی این یکی کار نمی‌کند
    assert client.get(f"{biz.base}/pull", headers=other.auth).status_code == 403


def test_pull_never_splits_a_batch(biz):
    d = biz.device()
    biz.push(d, [ch("parties", f"a{i}") for i in range(3)])
    biz.push(d, [ch("events", "e1")] + [ch("journal_lines", f"j{i}") for i in range(5)])
    biz.push(d, [ch("parties", "z")])
    got = biz.pull(limit=4)
    # چهارمی وسط دسته دوم است؛ دسته باید کامل بیاید
    assert [c["id"] for c in got["changes"]] == ["a0", "a1", "a2", "e1", "j0", "j1", "j2", "j3", "j4"]
    assert got["more"] is True
    rest = biz.pull(after=got["next"], limit=4)
    assert [c["id"] for c in rest["changes"]] == ["z"] and rest["more"] is False


def test_concurrent_pushes_get_gapless_ordered_seqs(biz):
    devices = [biz.device() for _ in range(4)]

    def work(n):
        d = devices[n % 4]
        return biz.push(d, [ch("parties", f"p{n}-{i}") for i in range(5)]).status_code

    with ThreadPoolExecutor(8) as ex:
        assert set(ex.map(work, range(40))) == {200}
    seqs = []
    after = 0
    while True:
        got = biz.pull(after=after, limit=37)
        seqs += [c["seq"] for c in got["changes"]]
        after = got["next"]
        if not got["more"]:
            break
    assert seqs == list(range(1, 201))


def test_push_size_limit(database_url):
    with TestClient(create_app(make_settings(database_url, max_push_changes=3))) as c:
        b = Biz(c)
        d = b.device()
        assert b.push(d, [ch("parties", f"p{i}") for i in range(4)]).status_code == 413


def test_private_server_needs_signup_token(database_url):
    with TestClient(create_app(make_settings(database_url, signup_token="s3cret"))) as c:
        b = Biz(c)
        body = {"device_id": str(uuid.uuid4())}
        assert c.post(f"{b.base}/devices", json=body, headers=b.auth).status_code == 403
        ok = c.post(f"{b.base}/devices", json=body, headers={**b.auth, "X-Signup-Token": "s3cret"})
        assert ok.status_code == 200 and ok.json()["created"] is True
        # بعد از ساخته شدن، دستگاه‌های بعدی فقط کلید کسب‌وکار را می‌خواهند
        assert c.post(f"{b.base}/devices", json={"device_id": str(uuid.uuid4())}, headers=b.auth).status_code == 200
