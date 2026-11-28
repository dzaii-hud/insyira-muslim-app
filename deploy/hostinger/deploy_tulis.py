"""Deploy halaman "Tulis Fawaidh" + jadwal kajian rutin ke Hostinger.

Yang dikirim:
  * kode Laravel  : app/, config/insyira.php, routes/, resources/views/,
                    database/migrations/, database/seeders/
  * aset tampilan : public/build/  (CSS hasil `npm run build`)

Lalu di server dijalankan:
  migrate  -> menambah tabel jadwal rutin + kolom format fawaidh
  seed     -> mengisi 7 jadwal kajian rutin (aman dijalankan berulang)
  optimize:clear -> membuang cache config/route supaya kode baru terbaca

Sebelum menimpa apa pun, isi folder aplikasi DICADANGKAN lebih dulu ke
~/insyira_deploy/backup-<waktu>.tgz, jadi kalau ada yang salah bisa
dikembalikan.

Pakai:
    $env:HSTG_PASS = "password-ssh"
    python deploy\\hostinger\\deploy_tulis.py

Kalau HSTG_PASS tidak diisi, skrip menanyakannya sekali (tanpa ditampilkan).
"""

import io
import os
import posixpath
import sys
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
APP = f"{HOME}/insyira_api"
DEPLOY = f"{HOME}/insyira_deploy"
DOCROOT_API = f"{HOME}/domains/pusatoleolehpekanbaru.id/public_html/api"
PHP = "/opt/alt/php84/usr/bin/php"
BASE_URL = "https://api.pusatoleolehpekanbaru.id"

BACKEND = Path(__file__).resolve().parents[3] / "insyira_backend"

# Yang ikut dikirim (relatif terhadap folder backend).
# `vendor/` TIDAK dikirim: sudah ada di server dan butuh puluhan MB.
ISI = [
    "app",
    "config/insyira.php",
    "routes",
    "resources/views",
    "database/migrations",
    "database/seeders",
    "composer.json",
    "composer.lock",
]

# Berkas yang TIDAK perlu ikut (sisa percobaan, cache lokal).
LEWATI = {".DS_Store", "Thumbs.db", "__pycache__"}


def password() -> str | None:
    """Password SSH. Kosong = pakai kunci SSH di ~/.ssh (cara yang dipakai)."""
    pw = os.environ.get("HSTG_PASS")
    if pw:
        return pw
    kunci = Path.home() / ".ssh" / "id_ed25519"
    if kunci.exists():
        return None
    import getpass

    pw = getpass.getpass("Password SSH Hostinger: ")
    if not pw:
        raise SystemExit("password kosong")
    return pw


def sambung(pw: str | None) -> paramiko.SSHClient:
    c = paramiko.SSHClient()
    c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    terakhir = None
    for _ in range(4):
        try:
            kunci = Path.home() / ".ssh" / "id_ed25519"
            c.connect(
                HOST,
                port=PORT,
                username=USER,
                password=pw,
                key_filename=str(kunci) if pw is None and kunci.exists() else None,
                timeout=30,
            )
            return c
        except Exception as ex:  # Hostinger kadang menolak sambungan beruntun
            terakhir = ex
            print(f"  sambung ulang ({type(ex).__name__}) ...", flush=True)
            time.sleep(8)
    raise terakhir


def sh(c, cmd, timeout=900):
    _, o, e = c.exec_command(cmd, timeout=timeout)
    out = o.read().decode("utf-8", "replace")
    err = e.read().decode("utf-8", "replace")
    code = o.channel.recv_exit_status()
    return code, out.strip(), err.strip()


def buat_tar() -> bytes:
    """Menggabungkan berkas yang berubah menjadi satu .tar.gz."""
    buf = io.BytesIO()
    jumlah = 0

    with tarfile.open(fileobj=buf, mode="w:gz") as tar:
        for rel in ISI:
            sumber = BACKEND / rel
            if not sumber.exists():
                print(f"  ! tidak ada: {rel}")
                continue

            if sumber.is_file():
                tar.add(sumber, arcname=rel)
                jumlah += 1
                continue

            for akar, folder, berkas in os.walk(sumber):
                folder[:] = [f for f in folder if f not in LEWATI]

                for nama in berkas:
                    if nama in LEWATI:
                        continue

                    penuh = Path(akar) / nama
                    tar.add(penuh, arcname=str(penuh.relative_to(BACKEND)))
                    jumlah += 1

    print(f"  {jumlah} berkas, {len(buf.getvalue())/1024:.0f} KB", flush=True)
    return buf.getvalue()


def buat_tar_build() -> bytes:
    """Aset CSS/JS hasil `npm run build`."""
    buf = io.BytesIO()
    sumber = BACKEND / "public" / "build"
    if not sumber.exists():
        raise SystemExit("public/build tidak ada — jalankan `npm run build` dulu")

    with tarfile.open(fileobj=buf, mode="w:gz") as tar:
        for akar, folder, berkas in os.walk(sumber):
            folder[:] = [f for f in folder if f not in LEWATI]
            for nama in berkas:
                penuh = Path(akar) / nama
                tar.add(penuh, arcname=str(penuh.relative_to(sumber)))

    print(f"  build: {len(buf.getvalue())/1024:.0f} KB", flush=True)
    return buf.getvalue()


def kode_http(jalur: str):
    try:
        with urllib.request.urlopen(f"{BASE_URL}{jalur}", timeout=30) as r:
            return r.status, r.read(400).decode("utf-8", "replace")
    except urllib.error.HTTPError as ex:
        return ex.code, ex.read(400).decode("utf-8", "replace")
    except Exception as ex:  # noqa: BLE001
        return 0, str(ex)


def main() -> int:
    if not (BACKEND / "artisan").exists():
        raise SystemExit(f"folder backend tidak ditemukan: {BACKEND}")

    print("[1/6] menyiapkan paket ...", flush=True)
    paket = buat_tar()
    build = buat_tar_build()

    print("[2/6] menyambung ke server ...", flush=True)
    c = sambung(password())
    sftp = c.open_sftp()
    stempel = datetime.now().strftime("%Y%m%d-%H%M%S")

    try:
        print("[3/6] mencadangkan versi yang sedang berjalan ...", flush=True)
        sh(c, f"mkdir -p {DEPLOY}")
        kode, out, err = sh(
            c,
            f"cd {APP} && tar czf {DEPLOY}/backup-{stempel}.tgz "
            f"app config routes resources database 2>/dev/null; "
            f"ls -lh {DEPLOY}/backup-{stempel}.tgz",
        )
        print(f"  {out or err}", flush=True)

        print("[4/6] mengunggah kode ...", flush=True)
        sftp.putfo(io.BytesIO(paket), f"{DEPLOY}/kode-{stempel}.tgz")
        sftp.putfo(io.BytesIO(build), f"{DEPLOY}/build-{stempel}.tgz")

        kode, out, err = sh(
            c,
            f"cd {APP} && tar xzf {DEPLOY}/kode-{stempel}.tgz && echo BONGKAR-OK",
        )
        print(f"  kode: {out or err}", flush=True)
        if kode != 0:
            raise SystemExit("gagal membongkar kode")

        # public/build dipakai Laravel untuk membaca manifest Vite, dan harus
        # ada juga di docroot supaya peramban bisa mengunduh CSS-nya.
        kode, out, err = sh(
            c,
            f"mkdir -p {APP}/public/build {DOCROOT_API}/build && "
            f"tar xzf {DEPLOY}/build-{stempel}.tgz -C {APP}/public/build && "
            f"tar xzf {DEPLOY}/build-{stempel}.tgz -C {DOCROOT_API}/build && "
            f"ls {DOCROOT_API}/build/assets && echo BUILD-OK",
        )
        print(f"  aset: {out or err}", flush=True)

        print("[5/6] migrasi & pengisian jadwal ...", flush=True)
        langkah = [
            ("migrasi", f"cd {APP} && {PHP} artisan migrate --force --no-interaction 2>&1 | tail -25"),
            ("isi jadwal", f"cd {APP} && {PHP} artisan db:seed --class=KajianRutinSeeder --force 2>&1 | tail -8"),
            ("buang cache", f"cd {APP} && {PHP} artisan optimize:clear 2>&1 | tail -8"),
            ("cek jumlah slot", f"cd {APP} && {PHP} artisan tinker --execute=\"echo \\App\\Models\\KajianRutin::count();\""),
        ]
        for label, cmd in langkah:
            kode, out, err = sh(c, cmd)
            print(f"  [{label}] exit={kode}\n    {out[:600] or err[:400]}", flush=True)
            if kode != 0 and label in ("migrasi", "isi jadwal"):
                raise SystemExit(f"berhenti: {label} gagal")
    finally:
        sftp.close()
        c.close()

    print("[6/6] memeriksa hasil lewat internet ...", flush=True)
    for jalur in ("/api/jadwal-kajian", "/tulis", "/build/manifest.json"):
        kode, isi = kode_http(jalur)
        ringkas = isi[:120].replace("\n", " ")
        print(f"  {kode} {jalur} -> {ringkas}", flush=True)

    print("\nSELESAI. Cadangan: ~/insyira_deploy/backup-*.tgz", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
