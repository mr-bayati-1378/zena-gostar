import json

from fastapi.testclient import TestClient

from zena_server.main import create_app

from .conftest import Biz, make_settings

CTX = {
    "today": "1405/09/19",
    "money_unit": "toman",
    "items": [{"name": "برنج طارم هاشمی", "unit": "کیلو"}],
    "parties": ["خانم احمدی"],
    "facts": {"سود این ماه": "۷٬۸۰۰٬۰۰۰ تومان"},
}


def test_sentence_becomes_a_draft_intent(biz, llm):
    biz.device()
    llm.replies.append(
        json.dumps(
            {
                "kind": "sale",
                "party": "خانم احمدی",
                "lines": [{"item": "برنج طارم هاشمی", "qty": 2.5, "unit_price": 125000}],
                "payment": "credit",
            },
            ensure_ascii=False,
        )
    )
    r = biz.client.post(
        f"{biz.base}/assistant",
        json={"text": "دو کیلو و نیم برنج به خانم احمدی نسیه دادم کیلویی ۱۲۵", "context": CTX},
        headers=biz.auth,
    )
    assert r.status_code == 200, r.text
    out = r.json()
    assert out["kind"] == "sale" and out["payment"] == "credit"
    assert out["lines"] == [{"item": "برنج طارم هاشمی", "qty": 2.5, "unit_price": 125000}]
    # فهرست کالا، طرف حساب و عددهای دفتر به مدل داده شده
    system = llm.calls[0]["system"]
    assert "برنج طارم هاشمی (کیلو)" in system and "خانم احمدی" in system and "سود این ماه" in system
    assert "تومان" in system


def test_bad_model_output_is_retried_once_then_reported(biz, llm):
    biz.device()
    llm.replies += ["متاسفم، نمی‌دانم", '```json\n{"kind": "expense", "amount": "۲۰۰۰۰۰", "expense_category": "rent"}\n```']
    r = biz.client.post(f"{biz.base}/assistant", json={"text": "اجاره دادم", "context": CTX}, headers=biz.auth)
    assert r.status_code == 200 and r.json()["amount"] == 200000
    assert "معتبر نبود" in llm.calls[1]["user"]

    llm.replies += ["nope", '{"kind": "fly"}']
    r = biz.client.post(f"{biz.base}/assistant", json={"text": "؟", "context": CTX}, headers=biz.auth)
    assert r.status_code == 502


def test_negative_or_absurd_numbers_are_rejected(biz, llm):
    biz.device()
    llm.replies += ['{"kind": "expense", "amount": -5}', '{"kind": "expense", "amount": -5}']
    r = biz.client.post(f"{biz.base}/assistant", json={"text": "x", "context": CTX}, headers=biz.auth)
    assert r.status_code == 502


def test_invoice_photo_goes_to_vision_model(biz, llm):
    biz.device()
    llm.replies.append('{"kind": "purchase", "party": "پخش البرز", "lines": [{"item": "روغن", "qty": 24, "unit_price": 210000}]}')
    r = biz.client.post(
        f"{biz.base}/assistant/invoice-photo",
        data={"context": json.dumps(CTX, ensure_ascii=False)},
        files={"file": ("f.jpg", b"\xff\xd8fakejpeg", "image/jpeg")},
        headers=biz.auth,
    )
    assert r.status_code == 200, r.text
    assert r.json()["kind"] == "purchase" and r.json()["lines"][0]["qty"] == 24
    assert llm.calls[0]["image"] == b"\xff\xd8fakejpeg" and llm.calls[0]["mime"] == "image/jpeg"
    # فایل غیرعکس
    r = biz.client.post(
        f"{biz.base}/assistant/invoice-photo",
        data={"context": json.dumps(CTX)},
        files={"file": ("f.txt", b"hi", "text/plain")},
        headers=biz.auth,
    )
    assert r.status_code == 415


def test_statement_text_and_photo(biz, llm):
    biz.device()
    reply = '{"money_unit": "rial", "rows": [{"date": "1405/09/14", "debit": 0, "credit": 25000000, "description": "فاکتور ۱۱۸"}]}'
    llm.replies += [reply, reply]
    r = biz.client.post(
        f"{biz.base}/assistant/statement",
        files={"file": ("s.txt", "تاریخ بدهکار بستانکار\n۱۴۰۵/۰۹/۱۴ ۰ ۲۵۰۰۰۰۰۰".encode(), "text/plain")},
        headers=biz.auth,
    )
    assert r.status_code == 200, r.text
    assert r.json()["rows"][0]["credit"] == 25000000
    assert "۱۴۰۵/۰۹/۱۴" in llm.calls[0]["user"] and llm.calls[0]["image"] is None

    r = biz.client.post(
        f"{biz.base}/assistant/statement",
        files={"file": ("s.png", b"\x89PNGfake", "image/png")},
        headers=biz.auth,
    )
    assert r.status_code == 200 and llm.calls[1]["image"] == b"\x89PNGfake"


def test_upload_size_limit_and_auth(biz, llm):
    biz.device()
    big = b"x" * (1024 * 1024 + 10)
    r = biz.client.post(f"{biz.base}/assistant/statement", files={"file": ("s.txt", big, "text/plain")}, headers=biz.auth)
    assert r.status_code == 413
    r = biz.client.post(f"{biz.base}/assistant", json={"text": "x", "context": CTX})
    assert r.status_code == 401
    assert llm.calls == []


def test_assistant_off_when_no_model_configured(database_url):
    with TestClient(create_app(make_settings(database_url))) as c:
        b = Biz(c)
        b.device()
        assert c.get("/v1/health").json()["ai"] is False
        r = c.post(f"{b.base}/assistant", json={"text": "x", "context": CTX}, headers=b.auth)
        assert r.status_code == 503
