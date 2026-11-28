"""Deploy aplikasi Flutter WEB ke Hostinger.

Mengunggah isi `build/web` ke folder aplikasi di server, setelah:
  * mengisi `config.json` (alamat API + Client ID Google web) — dibaca ulang
    peramban setiap halaman dibuka, jadi bisa diubah tanpa build ulang,
  * MENCADANGKAN folder lama, supaya bisa dikembalikan kalau ada masalah.

Pakai (dari folder proyek Flutter):
    flutter build web --release --dart-define=API_BASE_URL=https://api.pusatoleolehpekanbaru.id/api
    python deploy\\hostinger\\deploy_web.py
"""

import io
import json
import os
import tarfile
import time
import urllib.error
import urllib.request
from datetime import datetime
from pathlib import Path

import paramiko

HOST = "153.92.9.106"
PORT = 65002
USER = "u766922703"
HOME = f"/home/{USER}"
DEPLOY = f"{HOME}/insyira_deploy"
WEB = f"{HOME}/domains/pusatoleolehpekanbaru.id/public_html/insyiramuslimapp"
BASE = "https://insyiramuslimapp.pusatoleolehpekanbaru.id"

API_URL = "https://api.pusatoleolehpekanbaru.id/api"
GOOGLE_ID = "38106971142-9r3vugu4javqak2dnvc0vu3nek2ocmvr.apps.googleusercontent.com"

BUILD = Path(__file__).resolve().parents[2] / "build" / "web"


def sambung():
    c = paramiko.SSHClient()
    c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    kunci = Path.home() / ".ssh" / "id_ed25519"
    c.connect(
        HOST,
        port=PORT,
        username=USER,
        key_filename=str(kunci) if kunci.exists() else None,
        timeout=30,
    )
    return c


def sh(c, cmd, timeout=1200):
    _, o, e = c.exec_command(cmd, timeout=timeout)
    return o.channel.recv_exit_status(), o.read().decode("utf-8", "replace").strip(), e.read().decode("utf-8", "replace").strip()


def main() -> int:
    if not BUILD.is_dir():
        raise SystemExit("build/web tidak ada — jalankan flutter build web dulu")

    cfg = BUILD / "config.json"
    cfg.write_text(
        json.dumps(
            {"apiBaseUrl": API_URL, "googleWebClientId": GOOGLE_ID},
            ensure_ascii=False,
            indent=2,
        ),
        encoding="utf-8",
    )
    print(f"config.json: {API_URL}", flush=True)

    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as tar:
        tar.add(BUILD, arcname=".")
    ukuran = len(buf.getvalue()) / 1048576
    print(f"paket: {ukuran:.1f} MB", flush=True)

    c = sambung()
    sftp = c.open_sftp()
    stempel = datetime.now().strftime("%Y%m%d-%H%M%S")

    try:
        print("mencadangkan versi lama ...", flush=True)
        sh(c, f"mkdir -p {DEPLOY} && tar czf {DEPLOY}/web-{stempel}.tgz -C {WEB} . 2>/dev/null; echo ok")

        print("mengunggah ...", flush=True)
        sftp.putfo(io.BytesIO(buf.getvalue()), f"{DEPLOY}/web-baru-{stempel}.tgz")

        print("memasang ...", flush=True)
        kode, out, err = sh(
            c,
            f"rm -rf {WEB}/* && tar xzf {DEPLOY}/web-baru-{stempel}.tgz -C {WEB} "
            f"&& ls {WEB} | head -8 && du -sh {WEB}",
        )
        print(f"  {out or err}", flush=True)
        if kode != 0:
            raise SystemExit("gagal memasang")
    finally:
        sftp.close()
        c.close()

    print("verifikasi ...", flush=True)
    for jalur in ("/", "/config.json", "/main.dart.js"):
        try:
            with urllib.request.urlopen(f"{BASE}{jalur}", timeout=30) as r:
                isi = r.read(200).decode("utf-8", "replace").replace("\n", " ")
                print(f"  {r.status} {jalur} -> {isi[:80]}", flush=True)
        except urllib.error.HTTPError as ex:
            print(f"  {ex.code} {jalur}", flush=True)
        except Exception as ex:  # noqa: BLE001
            print(f"  0 {jalur} -> {ex}", flush=True)

    print("\nSELESAI. Cadangan: ~/insyira_deploy/web-*.tgz", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
