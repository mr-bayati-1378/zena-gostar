"""اتصال به PostgreSQL و ساخت جدول‌ها."""

from __future__ import annotations

from importlib import resources

from psycopg_pool import ConnectionPool


def make_pool(database_url: str, *, max_size: int = 10) -> ConnectionPool:
    pool = ConnectionPool(
        database_url,
        min_size=1,
        max_size=max_size,
        kwargs={"autocommit": False, "options": "-c statement_timeout=30000"},
        open=False,
    )
    pool.open(wait=True, timeout=30)
    return pool


def migrate(pool: ConnectionPool) -> None:
    sql = resources.files("zena_server").joinpath("schema.sql").read_text(encoding="utf-8")
    with pool.connection() as conn:
        # دو نمونه سرور هم‌زمان بالا بیایند، فقط یکی جدول می‌سازد
        conn.execute("select pg_advisory_xact_lock(7036512001)")
        conn.execute(sql)
