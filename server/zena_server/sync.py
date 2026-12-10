"""همگام‌سازی: ثبت دستگاه، فرستادن تغییرها (push) و گرفتن تغییرها (pull).

قرارداد:
- هر کسب‌وکار یک «کلید همگام‌سازی» تصادفی دارد که روی دستگاه اول ساخته می‌شود
  و با کد اتصال به دستگاه‌های بعدی می‌رسد. سرور فقط SHA-256 آن را نگه می‌دارد.
- push یک دسته تغییر را در یک تراکنش می‌نویسد و به هر کدام شماره ترتیبی می‌دهد.
- pull تغییرهای بعد از یک شماره را به همان ترتیب برمی‌گرداند و هیچ دسته‌ای را
  نصفه نمی‌دهد.
- ردیف‌های دفتر (رویداد، سند، حرکت انبار ...) فقط یک بار پذیرفته می‌شوند؛
  اطلاعات پایه (کالا، طرف حساب ...) با هر push نسخه تازه می‌گیرد و آخرین برنده است.
"""

from __future__ import annotations

import hashlib
import hmac
from typing import Annotated, Any
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request
from psycopg.types.json import Jsonb
from pydantic import BaseModel, Field

LEDGER_TABLES = (
    "events",
    "event_lines",
    "journal_lines",
    "stock_moves",
    "bank_statements",
    "reconciled_lines",
    "audit_log",
)
MASTER_TABLES = (
    "accounts",
    "parties",
    "warehouses",
    "item_groups",
    "items",
    "item_units",
    "cheques",
    "saved_drafts",
    "settings",
)
ALLOWED_TABLES = frozenset(LEDGER_TABLES + MASTER_TABLES)

router = APIRouter(prefix="/v1/businesses/{business_id}", tags=["sync"])


class DeviceIn(BaseModel):
    device_id: UUID
    name: str | None = Field(default=None, max_length=80)


class DeviceOut(BaseModel):
    created: bool
    last_seq: int


class Change(BaseModel):
    table: str
    id: str = Field(min_length=1, max_length=120)
    data: dict[str, Any]


class PushIn(BaseModel):
    device_id: UUID
    batch_id: UUID
    changes: list[Change]


class PushOut(BaseModel):
    last_seq: int
    duplicate: bool = False


class ChangeOut(BaseModel):
    seq: int
    device_id: UUID
    table: str
    id: str
    data: dict[str, Any]


class PullOut(BaseModel):
    changes: list[ChangeOut]
    next: int
    more: bool


def _hash(key: str) -> bytes:
    return hashlib.sha256(key.encode("utf-8")).digest()


def bearer_key(authorization: Annotated[str | None, Header()] = None) -> str:
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(401, "کلید همگام‌سازی فرستاده نشده است.")
    key = authorization[7:].strip()
    if len(key) < 32:
        raise HTTPException(401, "کلید همگام‌سازی نامعتبر است.")
    return key


def _check_key(stored: bytes, key: str) -> None:
    if not hmac.compare_digest(bytes(stored), _hash(key)):
        raise HTTPException(403, "کلید همگام‌سازی با این کسب‌وکار نمی‌خواند.")


def authorize(conn, business_id: UUID, key: str, *, lock: bool = False) -> int:
    """کلید را می‌سنجد و آخرین شماره تغییر را برمی‌گرداند."""
    row = conn.execute(
        "select key_hash, last_seq from businesses where id = %s" + (" for update" if lock else ""),
        (business_id,),
    ).fetchone()
    if row is None:
        raise HTTPException(404, "این کسب‌وکار روی سرور ثبت نشده است.")
    _check_key(row[0], key)
    return row[1]


@router.post("/devices", response_model=DeviceOut)
def register_device(
    business_id: UUID,
    body: DeviceIn,
    request: Request,
    key: Annotated[str, Depends(bearer_key)],
    x_signup_token: Annotated[str | None, Header()] = None,
) -> DeviceOut:
    """دستگاه را ثبت می‌کند. اولین دستگاه، خود کسب‌وکار را هم می‌سازد."""
    settings = request.app.state.settings
    with request.app.state.pool.connection() as conn:
        exists = conn.execute("select 1 from businesses where id = %s", (business_id,)).fetchone()
        created = False
        if exists is None:
            if settings.signup_token and not hmac.compare_digest(
                (x_signup_token or "").encode(), settings.signup_token.encode()
            ):
                raise HTTPException(403, "ساختن کسب‌وکار تازه روی این سرور رمز می‌خواهد.")
            created = (
                conn.execute(
                    "insert into businesses (id, key_hash) values (%s, %s) on conflict (id) do nothing",
                    (business_id, _hash(key)),
                ).rowcount
                == 1
            )
        last_seq = authorize(conn, business_id, key)
        conn.execute(
            """
            insert into devices (business_id, id, name) values (%s, %s, %s)
            on conflict (business_id, id)
            do update set name = coalesce(excluded.name, devices.name), last_seen_at = now()
            """,
            (business_id, body.device_id, body.name),
        )
        return DeviceOut(created=created, last_seq=last_seq)


@router.post("/push", response_model=PushOut)
def push(
    business_id: UUID,
    body: PushIn,
    request: Request,
    key: Annotated[str, Depends(bearer_key)],
) -> PushOut:
    settings = request.app.state.settings
    if len(body.changes) > settings.max_push_changes:
        raise HTTPException(413, f"در هر بار حداکثر {settings.max_push_changes} تغییر بفرست.")
    for ch in body.changes:
        if ch.table not in ALLOWED_TABLES:
            raise HTTPException(422, f"جدول ناشناخته: {ch.table}")

    with request.app.state.pool.connection() as conn:
        # قفل ردیف کسب‌وکار: push های هم‌زمان یک کسب‌وکار پشت سر هم می‌شوند
        last_seq = authorize(conn, business_id, key, lock=True)
        seen = conn.execute(
            "select 1 from push_batches where business_id = %s and id = %s",
            (business_id, body.batch_id),
        ).fetchone()
        if seen is not None:
            return PushOut(last_seq=last_seq, duplicate=True)
        if not body.changes:
            return PushOut(last_seq=last_seq)

        first = last_seq + 1
        rows = [
            (business_id, first + i, body.batch_id, body.device_id, ch.table, ch.id, Jsonb(ch.data))
            for i, ch in enumerate(body.changes)
        ]
        with conn.cursor() as cur:
            cur.executemany(
                """
                insert into changes (business_id, seq, batch_id, device_id, tbl, row_id, data)
                values (%s, %s, %s, %s, %s, %s, %s)
                on conflict (business_id, tbl, row_id)
                  where tbl in ('events', 'event_lines', 'journal_lines', 'stock_moves',
                                'bank_statements', 'reconciled_lines', 'audit_log')
                do nothing
                """,
                rows,
            )
        last = first + len(rows) - 1
        conn.execute("update businesses set last_seq = %s where id = %s", (last, business_id))
        conn.execute(
            "insert into push_batches (business_id, id, device_id, first_seq, last_seq) values (%s, %s, %s, %s, %s)",
            (business_id, body.batch_id, body.device_id, first, last),
        )
        conn.execute(
            "update devices set last_seen_at = now() where business_id = %s and id = %s",
            (business_id, body.device_id),
        )
        return PushOut(last_seq=last)


@router.get("/pull", response_model=PullOut)
def pull(
    business_id: UUID,
    request: Request,
    key: Annotated[str, Depends(bearer_key)],
    after: Annotated[int, Query(ge=0)] = 0,
    limit: Annotated[int, Query(ge=1, le=5000)] = 1000,
) -> PullOut:
    with request.app.state.pool.connection() as conn:
        last_seq = authorize(conn, business_id, key)
        rows = conn.execute(
            """
            select seq, device_id, tbl, row_id, data, batch_id
            from changes
            where business_id = %s and seq > %s
            order by seq
            limit %s
            """,
            (business_id, after, limit),
        ).fetchall()
        if len(rows) == limit:
            # دسته آخر را کامل کن تا هیچ رویدادی نصفه به دستگاه نرسد
            batch_end = conn.execute(
                "select last_seq from push_batches where business_id = %s and id = %s",
                (business_id, rows[-1][5]),
            ).fetchone()
            if batch_end is not None and batch_end[0] > rows[-1][0]:
                rows += conn.execute(
                    """
                    select seq, device_id, tbl, row_id, data, batch_id
                    from changes
                    where business_id = %s and seq > %s and seq <= %s
                    order by seq
                    """,
                    (business_id, rows[-1][0], batch_end[0]),
                ).fetchall()
        nxt = rows[-1][0] if rows else max(after, last_seq)
        return PullOut(
            changes=[ChangeOut(seq=r[0], device_id=r[1], table=r[2], id=r[3], data=r[4]) for r in rows],
            next=nxt,
            more=nxt < last_seq,
        )
