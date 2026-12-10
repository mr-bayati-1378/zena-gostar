"""ساخت برنامه FastAPI.  اجرا:  uvicorn zena_server.main:app --host 0.0.0.0 --port 8080"""

from __future__ import annotations

from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse

from . import __version__, ai, sync
from .config import Settings, load_settings
from .db import make_pool, migrate

MAX_BODY_BYTES = 32 * 1024 * 1024


def create_app(settings: Settings | None = None, *, llm: "ai.LlmClient | None" = None) -> FastAPI:
    settings = settings or load_settings()

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        pool = make_pool(settings.database_url)
        migrate(pool)
        app.state.pool = pool
        try:
            yield
        finally:
            pool.close()

    app = FastAPI(title="Zena Gostar Server", version=__version__, lifespan=lifespan)
    app.state.settings = settings
    app.state.llm = llm or (ai.HttpLlmClient(settings) if settings.ai_enabled else None)

    @app.middleware("http")
    async def limit_body(request: Request, call_next):
        size = request.headers.get("content-length")
        if size is not None and size.isdigit() and int(size) > MAX_BODY_BYTES:
            return JSONResponse({"detail": "درخواست خیلی بزرگ است."}, status_code=413)
        return await call_next(request)

    @app.get("/v1/health")
    def health() -> dict:
        return {"ok": True, "version": __version__, "ai": app.state.llm is not None}

    app.include_router(sync.router)
    app.include_router(ai.router)
    return app


def app() -> FastAPI:  # uvicorn --factory zena_server.main:app
    return create_app()
