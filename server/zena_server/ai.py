"""دستیار هوشمند: متن، عکس فاکتور یا صورتحساب طرف حساب ← «پیش‌نویس».

اصل: مدل زبانی هیچ‌وقت چیزی ثبت نمی‌کند و هیچ عدد نهایی نمی‌سازد. فقط قصد
کاربر را به یک ساختار ساده تبدیل می‌کند؛ برنامه آن را در فرم نشان می‌دهد، موتور
حسابداری محاسبه می‌کند و کاربر تأیید می‌کند.

مدل روی سرور خودمان اجرا می‌شود (Ollama / llama.cpp / vLLM با رابط سازگار با
OpenAI). هیچ سرویس پولی بیرونی صدا زده نمی‌شود.
"""

from __future__ import annotations

import base64
import io
import json
import re
from typing import Annotated, Any, Literal, Protocol
from uuid import UUID

import httpx
from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, UploadFile
from pydantic import BaseModel, Field, ValidationError

from .config import Settings
from .sync import authorize, bearer_key

router = APIRouter(prefix="/v1/businesses/{business_id}/assistant", tags=["assistant"])

EventKind = Literal["sale", "purchase", "service", "receive", "pay", "expense"]
Payment = Literal["cash", "bank", "credit", "cheque"]
ExpenseCategory = Literal["rent", "utilities", "salaries", "transport", "bankFees", "other"]


# ───────────── مدل زبانی ─────────────


class LlmClient(Protocol):
    def chat(self, system: str, user: str, *, image: bytes | None = None, image_mime: str = "image/jpeg") -> str:
        """یک پاسخ JSON (به صورت متن) برمی‌گرداند."""
        ...


class LlmUnavailable(Exception):
    pass


class HttpLlmClient:
    """رابط سازگار با OpenAI: ‎POST {base}/chat/completions‎."""

    def __init__(self, settings: Settings) -> None:
        self._s = settings

    def chat(self, system: str, user: str, *, image: bytes | None = None, image_mime: str = "image/jpeg") -> str:
        s = self._s
        content: Any = user
        model = s.llm_model
        if image is not None:
            if not s.llm_vision_model:
                raise LlmUnavailable("مدل تصویری روی سرور تنظیم نشده است.")
            model = s.llm_vision_model
            url = f"data:{image_mime};base64,{base64.b64encode(image).decode()}"
            content = [{"type": "text", "text": user}, {"type": "image_url", "image_url": {"url": url}}]
        headers = {"Authorization": f"Bearer {s.llm_api_key}"} if s.llm_api_key else {}
        try:
            r = httpx.post(
                f"{s.llm_base_url}/chat/completions",
                headers=headers,
                timeout=s.llm_timeout_s,
                json={
                    "model": model,
                    "temperature": 0,
                    "response_format": {"type": "json_object"},
                    "messages": [
                        {"role": "system", "content": system},
                        {"role": "user", "content": content},
                    ],
                },
            )
            r.raise_for_status()
            return r.json()["choices"][0]["message"]["content"] or ""
        except (httpx.HTTPError, KeyError, IndexError, ValueError) as e:
            raise LlmUnavailable(f"مدل زبانی جواب نداد: {e}") from e


# ───────────── ساختار ورودی و خروجی ─────────────


class ItemRef(BaseModel):
    name: str = Field(max_length=120)
    unit: str = Field(default="", max_length=30)


class Context(BaseModel):
    """چیزهایی که مدل برای فهم جمله لازم دارد. فقط اسم‌ها؛ نه مبلغ و نه شناسه."""

    today: str = Field(description="تاریخ شمسی امروز، مثل 1405/09/19", max_length=20)
    money_unit: Literal["toman", "rial"] = "toman"
    items: list[ItemRef] = Field(default_factory=list, max_length=400)
    parties: list[str] = Field(default_factory=list, max_length=400)
    # عددهایی که موتور حسابداری حساب کرده؛ مدل برای جواب دادن فقط از همین‌ها نقل می‌کند
    facts: dict[str, str] = Field(default_factory=dict)


class AssistantIn(BaseModel):
    text: str = Field(min_length=1, max_length=2000)
    context: Context


class Line(BaseModel):
    item: str = Field(min_length=1, max_length=120)
    qty: float = Field(gt=0, le=1e9)
    unit_price: int | None = Field(default=None, ge=0, le=10**15)


class Cheque(BaseModel):
    number: str | None = Field(default=None, max_length=30)
    bank: str | None = Field(default=None, max_length=40)
    due_date: str | None = Field(default=None, max_length=20)


class Intent(BaseModel):
    """پیش‌نویس به زبان ساده. مبلغ‌ها به همان واحدی که کاربر گفته (context.money_unit)."""

    kind: EventKind | Literal["answer", "unclear"]
    party: str | None = Field(default=None, max_length=120)
    lines: list[Line] = Field(default_factory=list, max_length=200)
    amount: int | None = Field(default=None, ge=0, le=10**15)
    discount: int | None = Field(default=None, ge=0, le=10**15)
    payment: Payment | None = None
    cheque: Cheque | None = None
    expense_category: ExpenseCategory | None = None
    note: str | None = Field(default=None, max_length=200)
    # برای kind = answer یا unclear
    answer: str | None = Field(default=None, max_length=2000)


class StatementRow(BaseModel):
    date: str = Field(max_length=20)
    debit: int = Field(default=0, ge=0, le=10**15)
    credit: int = Field(default=0, ge=0, le=10**15)
    description: str | None = Field(default=None, max_length=200)


class StatementOut(BaseModel):
    """سطرهای صورتحساب به زبان دفتر خود طرف حساب (بدهکار/بستانکارِ حساب ما نزد او)."""

    money_unit: Literal["toman", "rial"] = "rial"
    rows: list[StatementRow] = Field(max_length=2000)


# ───────────── دستورها برای مدل ─────────────

_INTENT_SCHEMA = """\
فقط یک شیء JSON برگردان، بدون هیچ متن دیگر، با این کلیدها:
{
  "kind": "sale" | "purchase" | "service" | "receive" | "pay" | "expense" | "answer" | "unclear",
  "party": اسم طرف حساب یا null,
  "lines": [{"item": اسم کالا, "qty": عدد, "unit_price": عدد صحیح یا null}],
  "amount": عدد صحیح یا null,
  "discount": عدد صحیح یا null,
  "payment": "cash" | "bank" | "credit" | "cheque" | null,
  "cheque": {"number": متن یا null, "bank": متن یا null, "due_date": "سال/ماه/روز شمسی" یا null} یا null,
  "expense_category": "rent" | "utilities" | "salaries" | "transport" | "bankFees" | "other" | null,
  "note": متن کوتاه یا null,
  "answer": متن یا null
}
معنی kind:
- sale: کاربر جنس فروخته.  purchase: جنس خریده.  service: کاری انجام داده و دستمزد گرفته.
- receive: از کسی پول گرفته (بابت طلب).  pay: به کسی پول داده (بابت بدهی).
- expense: خرج کرده (اجاره، قبض، حقوق، کرایه ...).
- answer: کاربر سؤال پرسیده؛ جواب کوتاه فارسی را در answer بنویس.
- unclear: نفهمیدی؛ در answer یک سؤال کوتاه بپرس که چه چیزی کم است.
قاعده‌ها:
- مبلغ‌ها را همان‌طور که کاربر گفته بنویس، به «{unit}»، عدد صحیح، بدون جداکننده. «۲ میلیون» یعنی 2000000. «۵۰۰ تومن» یعنی 500 اگر واحد تومان است.
- هیچ عددی را خودت حساب یا حدس نزن. اگر قیمت نگفته، unit_price را null بگذار.
- برای sale و purchase کالاها را در lines بگذار و amount را null بگذار.
- برای service، receive، pay، expense مبلغ را در amount بگذار و lines را خالی بگذار.
- payment: «نقد» cash، «کارت/کارت به کارت/واریز/پوز» bank، «نسیه/بعداً/حسابش باشه» credit، «چک» cheque. اگر نگفته null.
- اسم کالا و طرف حساب: اگر در فهرست زیر مورد مشابهی هست، دقیقاً همان نوشته فهرست را بنویس؛ وگرنه همان که کاربر گفته.
- برای سؤال‌ها فقط از «عددهای دفتر» زیر نقل کن. اگر جواب در آن‌ها نیست، بگو این را هنوز نمی‌دانم.
"""

_STATEMENT_SCHEMA = """\
این صورتحساب (ریز حساب) را یک طرف حساب از دفتر خودش داده است. همه سطرهای جدول را بخوان.
فقط یک شیء JSON برگردان:
{"money_unit": "rial" | "toman", "rows": [{"date": "سال/ماه/روز", "debit": عدد صحیح, "credit": عدد صحیح, "description": متن یا null}]}
قاعده‌ها:
- هر سطر جدول یک عضو rows است، به همان ترتیب. سطر «جمع» و «مانده از قبل» را نیاور.
- ستون بدهکار را در debit و ستون بستانکار را در credit بنویس؛ هر کدام خالی بود 0.
- عددها را دقیقاً همان‌طور که نوشته شده بنویس، بدون جداکننده. هیچ عددی را حساب یا اصلاح نکن.
- تاریخ را همان‌طور که هست بنویس (شمسی یا میلادی)، با رقم انگلیسی.
- اگر واحد پول نوشته نشده، money_unit را "rial" بگذار.
- اگر عددی خوانا نیست، آن سطر را نیاور.
"""

_INVOICE_PHOTO = """\
این عکس یک فاکتور است. کاربر یک مغازه‌دار است که این فاکتور را از فروشنده گرفته (پس معمولاً kind = "purchase").
اسم فروشنده را در party، سطرهای کالا را در lines (اسم، تعداد، قیمت واحد)، و تخفیف کل را در discount بگذار.
عددها را دقیقاً همان‌طور که روی فاکتور نوشته بخوان؛ اگر عددی خوانا نیست null بگذار. جمع را خودت حساب نکن.
"""


def _intent_system(ctx: Context) -> str:
    unit = "تومان" if ctx.money_unit == "toman" else "ریال"
    parts = [
        "تو دستیار یک برنامه حسابداری ساده فارسی هستی. کاربر مغازه‌دار است و با زبان روزمره حرف می‌زند.",
        _INTENT_SCHEMA.replace("{unit}", unit),
        f"تاریخ امروز: {ctx.today}",
    ]
    if ctx.items:
        parts.append("کالاهای تعریف‌شده:\n" + "\n".join(f"- {i.name}" + (f" ({i.unit})" if i.unit else "") for i in ctx.items))
    if ctx.parties:
        parts.append("طرف حساب‌ها:\n" + "\n".join(f"- {p}" for p in ctx.parties))
    if ctx.facts:
        parts.append("عددهای دفتر (محاسبه‌شده توسط برنامه):\n" + "\n".join(f"- {k}: {v}" for k, v in ctx.facts.items()))
    return "\n\n".join(parts)


# ───────────── گرفتن JSON معتبر از مدل ─────────────

_FENCE = re.compile(r"^\s*```(?:json)?\s*|\s*```\s*$", re.IGNORECASE)
_FA_DIGITS = str.maketrans("۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩", "01234567890123456789")


def _parse_json(text: str) -> Any:
    t = _FENCE.sub("", text.strip())
    start, end = t.find("{"), t.rfind("}")
    if start < 0 or end <= start:
        raise ValueError("پاسخ مدل JSON نبود")
    return json.loads(t[start : end + 1].translate(_FA_DIGITS))


def _ask[T: BaseModel](llm: LlmClient, model: type[T], system: str, user: str, **kw: Any) -> T:
    """مدل را صدا می‌زند و خروجی را با [model] می‌سنجد؛ اگر خراب بود یک بار دیگر با توضیح خطا."""
    error = ""
    for _ in range(2):
        try:
            raw = llm.chat(system, user + error, **kw)
        except LlmUnavailable as e:
            raise HTTPException(503, str(e)) from e
        try:
            return model.model_validate(_parse_json(raw))
        except (ValueError, ValidationError) as e:
            error = f"\n\nپاسخ قبلی تو معتبر نبود ({str(e)[:300]}). فقط JSON درست با همان کلیدها برگردان."
    raise HTTPException(502, "دستیار جواب قابل‌فهمی نداد. دوباره بگو یا خودت ثبت کن.")


def _llm(request: Request) -> LlmClient:
    llm = request.app.state.llm
    if llm is None:
        raise HTTPException(503, "دستیار هوشمند روی این سرور روشن نیست.")
    return llm


def _auth(request: Request, business_id: UUID, key: str) -> None:
    with request.app.state.pool.connection() as conn:
        authorize(conn, business_id, key)


async def _read_upload(request: Request, file: UploadFile) -> bytes:
    limit = request.app.state.settings.max_upload_bytes
    data = await file.read(limit + 1)
    if len(data) > limit:
        raise HTTPException(413, "فایل خیلی بزرگ است.")
    if not data:
        raise HTTPException(422, "فایل خالی است.")
    return data


def _context(raw: str) -> Context:
    try:
        return Context.model_validate_json(raw)
    except ValidationError as e:
        raise HTTPException(422, f"context نامعتبر است: {str(e)[:200]}") from e


# ───────────── مسیرها ─────────────


@router.post("", response_model=Intent)
def assistant(
    business_id: UUID,
    body: AssistantIn,
    request: Request,
    key: Annotated[str, Depends(bearer_key)],
) -> Intent:
    """جمله کاربر ← پیش‌نویس رویداد، یا جواب یک سؤال."""
    _auth(request, business_id, key)
    return _ask(_llm(request), Intent, _intent_system(body.context), body.text)


@router.post("/invoice-photo", response_model=Intent)
async def invoice_photo(
    business_id: UUID,
    request: Request,
    key: Annotated[str, Depends(bearer_key)],
    file: Annotated[UploadFile, File()],
    context: Annotated[str, Form()],
) -> Intent:
    """عکس فاکتور ← پیش‌نویس خرید (یا فروش)."""
    _auth(request, business_id, key)
    ctx = _context(context)
    mime = file.content_type or "image/jpeg"
    if not mime.startswith("image/"):
        raise HTTPException(415, "فقط عکس فاکتور را بفرست.")
    data = await _read_upload(request, file)
    llm = _llm(request)
    from starlette.concurrency import run_in_threadpool

    return await run_in_threadpool(
        _ask, llm, Intent, _intent_system(ctx), _INVOICE_PHOTO, image=data, image_mime=mime
    )


@router.post("/statement", response_model=StatementOut)
async def statement(
    business_id: UUID,
    request: Request,
    key: Annotated[str, Depends(bearer_key)],
    file: Annotated[UploadFile, File()],
) -> StatementOut:
    """عکس، PDF یا متن صورتحساب طرف حساب ← سطرهای آن برای مغایرت‌گیری."""
    _auth(request, business_id, key)
    mime = (file.content_type or "").lower()
    name = (file.filename or "").lower()
    data = await _read_upload(request, file)
    llm = _llm(request)
    from starlette.concurrency import run_in_threadpool

    if mime.startswith("image/"):
        return await run_in_threadpool(
            _ask, llm, StatementOut, _STATEMENT_SCHEMA, "صورتحساب در عکس است.", image=data, image_mime=mime
        )
    if mime == "application/pdf" or name.endswith(".pdf"):
        text = _pdf_text(data)
    else:
        text = data.decode("utf-8", errors="replace")
    if not text.strip():
        raise HTTPException(422, "متنی در این فایل پیدا نشد. از صفحه عکس بگیر و عکس را بفرست.")
    return await run_in_threadpool(_ask, llm, StatementOut, _STATEMENT_SCHEMA, text[:60000])


def _pdf_text(data: bytes) -> str:
    try:
        from pypdf import PdfReader
    except ImportError as e:  # pragma: no cover
        raise HTTPException(501, "خواندن PDF روی این سرور نصب نیست.") from e
    try:
        reader = PdfReader(io.BytesIO(data))
        return "\n".join((page.extract_text() or "") for page in reader.pages[:30])
    except Exception as e:  # noqa: BLE001 - هر PDF خراب
        raise HTTPException(422, "این PDF خوانده نشد.") from e
