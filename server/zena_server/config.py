"""تنظیمات سرور از متغیرهای محیطی. هیچ راز پیش‌فرضی در کد نیست."""

from __future__ import annotations

import os
from dataclasses import dataclass


@dataclass(frozen=True)
class Settings:
    database_url: str
    # اگر پر باشد، ساختن کسب‌وکار تازه فقط با همین رمز ممکن است (سرور خصوصی).
    signup_token: str | None
    # مدل زبانی محلی با رابط سازگار با OpenAI (Ollama، llama.cpp، vLLM ...).
    llm_base_url: str | None
    llm_model: str
    llm_vision_model: str | None
    llm_api_key: str | None
    llm_timeout_s: float
    max_push_changes: int
    max_upload_bytes: int

    @property
    def ai_enabled(self) -> bool:
        return bool(self.llm_base_url)


def load_settings() -> Settings:
    env = os.environ
    return Settings(
        database_url=env.get("ZENA_DATABASE_URL", "postgresql://zena@localhost:5432/zena"),
        signup_token=env.get("ZENA_SIGNUP_TOKEN") or None,
        llm_base_url=(env.get("ZENA_LLM_BASE_URL") or "").rstrip("/") or None,
        llm_model=env.get("ZENA_LLM_MODEL", "qwen2.5:14b"),
        llm_vision_model=env.get("ZENA_LLM_VISION_MODEL") or None,
        llm_api_key=env.get("ZENA_LLM_API_KEY") or None,
        llm_timeout_s=float(env.get("ZENA_LLM_TIMEOUT", "120")),
        max_push_changes=int(env.get("ZENA_MAX_PUSH_CHANGES", "2000")),
        max_upload_bytes=int(env.get("ZENA_MAX_UPLOAD_BYTES", str(8 * 1024 * 1024))),
    )
