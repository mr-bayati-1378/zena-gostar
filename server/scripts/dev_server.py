"""راه‌اندازی یک‌مرحله‌ای سرور روی همین کامپیوتر (برای امتحان و شبکه داخلی).

یک PostgreSQL محلی در پوشه ‎.data/‎ بالا می‌آورد و سرور را روی پورت 8080 اجرا
می‌کند. گوشی و کامپیوتر اگر روی یک وای‌فای باشند، با نشانی
‎http://<IP این کامپیوتر>:8080‎ همگام می‌شوند.

    python scripts/dev_server.py [--port 8080] [--host 0.0.0.0]

پوشه bin پستگرس: متغیر ZENA_PG_BIN، یا E:\\dev\\pgsql\\bin، یا PATH.
برای نصب واقعی روی اینترنت، README را ببین (Docker + HTTPS).
"""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PG_PORT = int(os.environ.get("ZENA_PG_PORT", "54329"))
QUIET = dict(stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def pg_bin() -> Path:
    exe = "initdb.exe" if os.name == "nt" else "initdb"
    for cand in (os.environ.get("ZENA_PG_BIN"), r"E:\dev\pgsql\bin"):
        if cand and (Path(cand) / exe).exists():
            return Path(cand)
    found = shutil.which("initdb")
    if found:
        return Path(found).parent
    sys.exit("PostgreSQL پیدا نشد. مسیر پوشه bin آن را در ZENA_PG_BIN بگذار.")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8080)
    args = ap.parse_args()

    bin_dir = pg_bin()
    exe = ".exe" if os.name == "nt" else ""
    data = Path(os.environ.get("ZENA_DATA_DIR", ROOT / ".data")) / "pg"
    fresh = not (data / "PG_VERSION").exists()
    if fresh:
        data.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(
            [str(bin_dir / f"initdb{exe}"), "-D", str(data), "-U", "zena", "-A", "trust", "-E", "UTF8", "--no-locale"],
            check=True,
            capture_output=True,
        )
    # فقط از همین کامپیوتر به دیتابیس می‌شود وصل شد
    subprocess.run(
        [
            str(bin_dir / f"pg_ctl{exe}"), "-D", str(data), "-l", str(data.parent / "pg.log"), "-w",
            "-o", f"-p {PG_PORT} -c listen_addresses=127.0.0.1", "start",
        ],
        check=True,
        timeout=120,
        **QUIET,
    )
    try:
        if fresh:
            subprocess.run(
                [str(bin_dir / f"createdb{exe}"), "-h", "127.0.0.1", "-p", str(PG_PORT), "-U", "zena", "zena"],
                check=True,
                capture_output=True,
            )
        os.environ.setdefault("ZENA_DATABASE_URL", f"postgresql://zena@127.0.0.1:{PG_PORT}/zena")
        sys.path.insert(0, str(ROOT))
        import uvicorn

        print(f"Zena Gostar server: http://{args.host}:{args.port}  (Ctrl+C برای توقف)", flush=True)
        uvicorn.run("zena_server.main:app", factory=True, host=args.host, port=args.port, log_level="warning")
    finally:
        subprocess.run([str(bin_dir / f"pg_ctl{exe}"), "-D", str(data), "-m", "fast", "-w", "stop"], timeout=120, **QUIET)


if __name__ == "__main__":
    main()
