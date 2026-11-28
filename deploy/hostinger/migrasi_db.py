"""Pindahkan isi database Insyira dari Postgres (Railway) ke MySQL (Hostinger).

Dua tahap, sengaja dipisah supaya dump bisa diambil lebih dulu sebagai cadangan:

    python migrasi_db.py dump --pg-url <URL> --out dump
    python migrasi_db.py load --mysql-url <URL> --in dump

Skema tabel TIDAK dibuat di sini. Di MySQL, skema dibuat oleh migrasi Laravel
(`php artisan migrate --force`) supaya hasilnya sama persis dengan yang
diharapkan kode. Skrip ini hanya menyalin barisnya.

Catatan: untuk dump, pakai DATABASE_PUBLIC_URL dari layanan Postgres di
Railway (alamat *.proxy.rlwy.net), bukan alamat internal.
"""

import argparse
import base64
import datetime
import json
import os
import sys
from decimal import Decimal

# Urutan induk -> anak supaya foreign key tidak protes.
URUTAN = [
    "users",
    "kajians",
    "fawaidhs",
    "password_reset_tokens",
    "sessions",
    "personal_access_tokens",
    "cache",
    "cache_locks",
    "jobs",
    "job_batches",
    "failed_jobs",
    "migrations",
]


def normal(v):
    if isinstance(v, bool):
        return v
    if isinstance(v, datetime.datetime):
        return v.isoformat(sep=" ")
    if isinstance(v, (datetime.date, datetime.time)):
        return v.isoformat()
    if isinstance(v, Decimal):
        return str(v)
    if isinstance(v, (bytes, memoryview)):
        return {"__bytes__": base64.b64encode(bytes(v)).decode()}
    if isinstance(v, (dict, list)):
        return json.dumps(v)
    return v


def table_order(names):
    dikenal = [t for t in URUTAN if t in names]
    sisa = sorted(t for t in names if t not in URUTAN)
    return dikenal + sisa


def cmd_dump(args):
    import psycopg2
    import psycopg2.extras

    os.makedirs(args.out, exist_ok=True)
    conn = psycopg2.connect(args.pg_url)
    conn.set_session(readonly=True)
    cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
    cur.execute(
        "select table_name from information_schema.tables "
        "where table_schema='public' and table_type='BASE TABLE' order by table_name"
    )
    names = [r["table_name"] for r in cur.fetchall()]
    ringkas = {}
    for t in table_order(names):
        cur.execute(f'select * from "{t}"')
        rows = [{k: normal(v) for k, v in r.items()} for r in cur.fetchall()]
        with open(os.path.join(args.out, f"{t}.json"), "w", encoding="utf-8") as f:
            json.dump(rows, f, ensure_ascii=False)
        ringkas[t] = len(rows)
        print(f"  {t}: {len(rows)} baris")
    with open(os.path.join(args.out, "_manifest.json"), "w", encoding="utf-8") as f:
        json.dump({"tabel": list(ringkas), "jumlah": ringkas}, f, indent=2)
    conn.close()
    print(f"OK. Dump tersimpan di {args.out}")


def cmd_load(args):
    import pymysql

    with open(os.path.join(args.input, "_manifest.json"), encoding="utf-8") as f:
        manifest = json.load(f)

    # format: mysql://user:pass@host:port/dbname
    tanpa_skema = args.mysql_url.split("://", 1)[1]
    akun, dbname = tanpa_skema.rsplit("/", 1)
    kredensial, hostport = akun.rsplit("@", 1)
    user, password = kredensial.split(":", 1)
    host, _, port = hostport.partition(":")

    conn = pymysql.connect(
        host=host,
        port=int(port or 3306),
        user=user,
        password=password,
        database=dbname,
        charset="utf8mb4",
        autocommit=False,
    )
    cur = conn.cursor()
    cur.execute("SET FOREIGN_KEY_CHECKS=0")

    for t in manifest["tabel"]:
        path = os.path.join(args.input, f"{t}.json")
        if not os.path.exists(path):
            continue
        with open(path, encoding="utf-8") as f:
            rows = json.load(f)
        if not rows:
            print(f"  {t}: kosong, dilewati")
            continue

        cur.execute(
            "select column_name from information_schema.columns "
            "where table_schema=database() and table_name=%s",
            (t,),
        )
        kolom_mysql = {r[0] for r in cur.fetchall()}
        if not kolom_mysql:
            print(f"  {t}: tabel tidak ada di MySQL, dilewati (cek migrasi)")
            continue

        kolom = [k for k in rows[0] if k in kolom_mysql]
        hilang = [k for k in rows[0] if k not in kolom_mysql]
        if hilang:
            print(f"  {t}: kolom tidak ada di MySQL dilewati -> {', '.join(hilang)}")

        tempat = ", ".join(["%s"] * len(kolom))
        sql = f"insert into `{t}` ({', '.join('`' + k + '`' for k in kolom)}) values ({tempat})"
        isi = []
        for r in rows:
            baris = []
            for k in kolom:
                v = r.get(k)
                if isinstance(v, dict) and "__bytes__" in v:
                    v = base64.b64decode(v["__bytes__"])
                baris.append(v)
            isi.append(tuple(baris))

        cur.executemany(sql, isi)
        conn.commit()
        print(f"  {t}: {len(isi)} baris dimasukkan")

    cur.execute("SET FOREIGN_KEY_CHECKS=1")
    conn.commit()
    conn.close()
    print("OK. Data masuk ke MySQL.")


def main():
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)

    d = sub.add_parser("dump", help="ambil isi Postgres ke folder JSON")
    d.add_argument("--pg-url", default=os.environ.get("PG_URL"))
    d.add_argument("--out", default="dump")
    d.set_defaults(func=cmd_dump)

    l = sub.add_parser("load", help="masukkan folder JSON ke MySQL")
    l.add_argument("--mysql-url", default=os.environ.get("MYSQL_URL"))
    l.add_argument("--in", dest="input", default="dump")
    l.set_defaults(func=cmd_load)

    args = p.parse_args()
    # DSN kosong = psycopg2 memakai variabel lingkungan PGHOST/PGUSER/PGPASSWORD
    # (dipakai saat dump lewat terowongan SSH).
    if getattr(args, "pg_url", None) is None:
        args.pg_url = ""
    args.func(args)


if __name__ == "__main__":
    sys.exit(main())
