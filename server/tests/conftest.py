"""تست‌ها روی یک PostgreSQL واقعی و موقت اجرا می‌شوند.

پوشه bin پستگرس را با ZENA_TEST_PG_BIN بده (پیش‌فرض: E:\\dev\\pgsql\\bin یا هر
initdb که در PATH باشد)، یا یک دیتابیس آماده با ZENA_TEST_DATABASE_URL.
"""

from __future__ import annotations

import os
import shutil
import socket
import subprocess
import uuid
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from zena_server.config import Settings
from zena_server.main import create_app


def _pg_bin() -> Path | None:
    for cand in (os.environ.get("ZENA_TEST_PG_BIN"), r"E:\dev\pgsql\bin"):
        if cand and (Path(cand) / ("initdb.exe" if os.name == "nt" else "initdb")).exists():
            return Path(cand)
    found = shutil.which("initdb")
    return Path(found).parent if found else None


def _free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


@pytest.fixture(scope="session")
def database_url(tmp_path_factory) -> str:
    ready = os.environ.get("ZENA_TEST_DATABASE_URL")
    if ready:
        yield ready
        return
    bin_dir = _pg_bin()
    if bin_dir is None:
        pytest.skip("PostgreSQL پیدا نشد؛ ZENA_TEST_PG_BIN یا ZENA_TEST_DATABASE_URL را تنظیم کن")
    data = tmp_path_factory.mktemp("pg") / "data"
    port = _free_port()
    exe = ".exe" if os.name == "nt" else ""
    subprocess.run(
        [str(bin_dir / f"initdb{exe}"), "-D", str(data), "-U", "zena", "-A", "trust", "-E", "UTF8", "--no-locale"],
        check=True,
        capture_output=True,
    )
    log = data.parent / "pg.log"
    # خروجی pg_ctl را نگیر: سرور پس‌زمینه همان لوله را به ارث می‌برد و run هیچ‌وقت برنمی‌گردد
    quiet = dict(stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.run(
        [str(bin_dir / f"pg_ctl{exe}"), "-D", str(data), "-l", str(log), "-w", "-o", f"-p {port} -c listen_addresses=127.0.0.1", "start"],
        check=True,
        timeout=120,
        **quiet,
    )
    try:
        subprocess.run(
            [str(bin_dir / f"createdb{exe}"), "-h", "127.0.0.1", "-p", str(port), "-U", "zena", "zena"],
            check=True,
            capture_output=True,
        )
        yield f"postgresql://zena@127.0.0.1:{port}/zena"
    finally:
        subprocess.run([str(bin_dir / f"pg_ctl{exe}"), "-D", str(data), "-m", "fast", "-w", "stop"], timeout=120, **quiet)


class FakeLlm:
    """به جای مدل واقعی: پاسخ‌های از پیش آماده، و ثبت آنچه از آن پرسیده شد."""

    def __init__(self) -> None:
        self.replies: list[str] = []
        self.calls: list[dict] = []

    def chat(self, system, user, *, image=None, image_mime="image/jpeg"):
        self.calls.append({"system": system, "user": user, "image": image, "mime": image_mime})
        return self.replies.pop(0)


def make_settings(database_url: str, **over) -> Settings:
    base = dict(
        database_url=database_url,
        signup_token=None,
        llm_base_url=None,
        llm_model="test",
        llm_vision_model=None,
        llm_api_key=None,
        llm_timeout_s=5,
        max_push_changes=2000,
        max_upload_bytes=1024 * 1024,
    )
    base.update(over)
    return Settings(**base)


@pytest.fixture()
def llm() -> FakeLlm:
    return FakeLlm()


@pytest.fixture()
def client(database_url, llm):
    with TestClient(create_app(make_settings(database_url), llm=llm)) as c:
        yield c


class Biz:
    def __init__(self, client: TestClient) -> None:
        self.client = client
        self.id = str(uuid.uuid4())
        self.key = uuid.uuid4().hex + uuid.uuid4().hex
        self.auth = {"Authorization": f"Bearer {self.key}"}
        self.base = f"/v1/businesses/{self.id}"

    def device(self) -> str:
        d = str(uuid.uuid4())
        r = self.client.post(f"{self.base}/devices", json={"device_id": d, "name": "تست"}, headers=self.auth)
        assert r.status_code == 200, r.text
        return d

    def push(self, device: str, changes: list[dict], batch: str | None = None):
        return self.client.post(
            f"{self.base}/push",
            json={"device_id": device, "batch_id": batch or str(uuid.uuid4()), "changes": changes},
            headers=self.auth,
        )

    def pull(self, after: int = 0, limit: int = 1000):
        r = self.client.get(f"{self.base}/pull", params={"after": after, "limit": limit}, headers=self.auth)
        assert r.status_code == 200, r.text
        return r.json()


@pytest.fixture()
def biz(client) -> Biz:
    return Biz(client)
