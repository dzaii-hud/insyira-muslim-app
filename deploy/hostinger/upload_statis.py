"""Unggah berkas statis `public/` Laravel ke docroot API di Hostinger.

Docroot api.pusatoleolehpekanbaru.id hanya berisi `index.php` + `.htaccess`
(lihat README di folder ini), jadi halaman statis seperti `pengenalan.html`,
`privacy.html`, dan `hapus-akun.html` tidak ikut terpasang saat kode Laravel
diunggah ke `~/insyira_api`. Skrip ini menyalin seluruh berkas statis
top-level di `public/` ke docroot tersebut, lalu memeriksa hasilnya lewat HTTPS.

Pakai:
    $env:HSTG_PASS = "password-ssh"
    python deploy\\hostinger\\upload_statis.py [folder_public]
"""

import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

import paramiko

HOST = "153.92.9.106"
PORT = 65002
USER = "u766922703"
REMOTE_DIR = f"/home/{USER}/domains/pusatoleolehpekanbaru.id/public_html/api"
BASE_URL = "https://api.pusatoleolehpekanbaru.id"

DEFAULT_PUBLIC = Path(__file__).resolve().parents[3] / "insyira_backend" / "public"
# Dijalankan Laravel sendiri, bukan berkas statis.
DIKECUALIKAN = {"index.php", ".htaccess"}


def daftar_berkas(public: Path):
    return sorted(
        p.name
        for p in public.iterdir()
        if p.is_file() and p.name not in DIKECUALIKAN and not p.name.startswith(".")
    )


def sambung():
    if "HSTG_PASS" not in os.environ:
        raise SystemExit("variabel lingkungan HSTG_PASS belum diisi")
    c = paramiko.SSHClient()
    c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    terakhir = None
    for _ in range(4):
        try:
            c.connect(
                HOST,
                port=PORT,
                username=USER,
                password=os.environ["HSTG_PASS"],
                timeout=30,
            )
            return c
        except Exception as ex:  # Hostinger kadang menolak sambungan beruntun
            terakhir = ex
            print("sambung ulang:", type(ex).__name__, flush=True)
            time.sleep(8)
    raise terakhir


def kode_http(nama):
    try:
        with urllib.request.urlopen(f"{BASE_URL}/{nama}", timeout=30) as r:
            return r.status
    except urllib.error.HTTPError as ex:
        return ex.code


def main():
    public = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_PUBLIC
    if not public.is_dir():
        raise SystemExit(f"folder public tidak ditemukan: {public}")
    berkas = daftar_berkas(public)

    c = sambung()
    sftp = c.open_sftp()
    try:
        for nama in berkas:
            lokal = public / nama
            sftp.put(str(lokal), f"{REMOTE_DIR}/{nama}")
            print(f"unggah {nama} ({lokal.stat().st_size} byte)", flush=True)
        print("--- isi docroot ---")
        for attr in sorted(sftp.listdir_attr(REMOTE_DIR), key=lambda a: a.filename):
            print(f"  {attr.filename} {attr.st_size}", flush=True)
    finally:
        sftp.close()
        c.close()

    print("--- verifikasi HTTPS ---")
    gagal = 0
    for nama in berkas:
        kode = kode_http(nama)
        print(f"  {kode} /{nama}", flush=True)
        gagal += kode != 200
    return 1 if gagal else 0


if __name__ == "__main__":
    sys.exit(main())
