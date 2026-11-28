"""Ubah hasil `migrasi_db.py dump` menjadi satu berkas .sql untuk MySQL.

Dipakai karena server Hostinger tidak punya driver Python: cukup unggah
data.sql lalu jalankan dengan klien `mysql` di server.

    python buat_sql.py --in dump --out data.sql

Tabel `migrations` sengaja dilewati: barisnya sudah dibuat oleh
`php artisan migrate` di server, jadi mengimpornya hanya akan bentrok.
"""

import argparse
import base64
import json
import os

LEWATI = {"migrations"}


def nilai(v):
    if v is None:
        return "NULL"
    if isinstance(v, bool):
        return "1" if v else "0"
    if isinstance(v, (int, float)):
        return str(v)
    if isinstance(v, dict) and "__bytes__" in v:
        v = base64.b64decode(v["__bytes__"]).decode("utf-8", "replace")
    s = str(v)
    s = s.replace("\\", "\\\\").replace("'", "\\'").replace("\x00", "")
    return "'" + s + "'"


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--in", dest="input", default="dump")
    p.add_argument("--out", default="data.sql")
    a = p.parse_args()

    with open(os.path.join(a.input, "_manifest.json"), encoding="utf-8") as f:
        manifest = json.load(f)

    baris_keluar = ["SET NAMES utf8mb4;", "SET FOREIGN_KEY_CHECKS=0;"]
    for t in manifest["tabel"]:
        if t in LEWATI:
            continue
        path = os.path.join(a.input, f"{t}.json")
        if not os.path.exists(path):
            continue
        with open(path, encoding="utf-8") as f:
            rows = json.load(f)
        if not rows:
            continue
        kolom = list(rows[0].keys())
        kepala = "INSERT INTO `{}` ({}) VALUES\n".format(t, ", ".join("`%s`" % k for k in kolom))
        potong = []
        for r in rows:
            potong.append("(" + ", ".join(nilai(r.get(k)) for k in kolom) + ")")
        baris_keluar.append(kepala + ",\n".join(potong) + ";")
        print(f"  {t}: {len(rows)} baris")
    baris_keluar.append("SET FOREIGN_KEY_CHECKS=1;")

    with open(a.out, "w", encoding="utf-8") as f:
        f.write("\n".join(baris_keluar) + "\n")
    print(f"OK: {a.out} ({os.path.getsize(a.out)} byte)")


if __name__ == "__main__":
    main()
