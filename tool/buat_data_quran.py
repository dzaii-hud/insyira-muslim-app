"""Menyusun data pencarian Al-Quran ke assets/quran/.

  ayat.json  : [surah][ayat] = [arab, latin, terjemahan]   (equran.id)
  kata.json  : [surah][ayat] = [[arab, arti], ...]         (Quran Foundation, ejaan imla'i)

Pakai dari akar proyek:  python tool/buat_data_quran.py
"""

import json
import time
import urllib.request
from pathlib import Path

KELUARAN = Path(__file__).resolve().parents[1] / "assets" / "quran"


def ambil(url):
    for percobaan in range(5):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "quran-data-builder"})
            with urllib.request.urlopen(req, timeout=60) as r:
                return json.load(r)
        except Exception:
            if percobaan == 4:
                raise
            time.sleep(3 * (percobaan + 1))


def main():
    ayat, kata = [], []
    for surah in range(1, 115):
        data = ambil(f"https://equran.id/api/v2/surat/{surah}")["data"]
        ayat.append(
            [[a["teksArab"], a["teksLatin"], a["teksIndonesia"]] for a in data["ayat"]]
        )

        per_ayat, halaman = [], 1
        while halaman:
            d = ambil(
                f"https://api.quran.com/api/v4/verses/by_chapter/{surah}"
                f"?words=true&language=id&word_fields=text_imlaei&per_page=50&page={halaman}"
            )
            for v in d["verses"]:
                per_ayat.append(
                    [
                        [w["text_imlaei"], w["translation"]["text"] or ""]
                        for w in v["words"]
                        if w["char_type_name"] == "word"
                    ]
                )
            halaman = d["pagination"]["next_page"]

        assert len(per_ayat) == len(ayat[-1]) == data["jumlahAyat"], surah
        kata.append(per_ayat)
        print(surah, data["namaLatin"], len(per_ayat), flush=True)

    assert sum(map(len, ayat)) == 6236
    KELUARAN.mkdir(parents=True, exist_ok=True)
    for nama, isi in (("ayat.json", ayat), ("kata.json", kata)):
        berkas = KELUARAN / nama
        berkas.write_text(
            json.dumps(isi, ensure_ascii=False, separators=(",", ":")), encoding="utf-8"
        )
        print(nama, berkas.stat().st_size, "byte")


if __name__ == "__main__":
    main()
