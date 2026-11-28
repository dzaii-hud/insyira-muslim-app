# Deploy Insyira di Hostinger (menggantikan Railway)

Berlaku sejak 2026-11-05. Domain tetap **pusatoleolehpekanbaru.id** (satu "h").

## Alamat

| Untuk apa | Alamat |
| --------- | ------ |
| Aplikasi (Flutter web) | https://insyiramuslimapp.pusatoleolehpekanbaru.id |
| API + panel admin | https://api.pusatoleolehpekanbaru.id |
| Tulis fawaidh (asatidz) | https://tulis.pusatoleolehpekanbaru.id |

> **Halaman asatidz** ada di `/tulis` pada aplikasi Laravel yang sama. Buat
> subdomain `tulis` di hPanel → *Domains → Subdomains*, lalu arahkan document
> root-nya ke folder `public_html/api` (docroot yang sama dengan API). Tidak
> perlu hosting baru — SSL gratis dari hPanel. Tanpa subdomain pun bisa
> diakses lewat `https://api.pusatoleolehpekanbaru.id/tulis`.

## Letak berkas di server (SSH `u766922703@153.92.9.106`, port 65002)

| Isi | Lokasi |
| --- | ------ |
| Kode Laravel | `/home/u766922703/insyira_api` |
| Dokumen root API | `domains/pusatoleolehpekanbaru.id/public_html/api` (`index.php` + `.htaccess` yang mengarah ke `insyira_api`, plus salinan berkas statis dari `insyira_api/public/`) |
| Aplikasi web | `domains/pusatoleolehpekanbaru.id/public_html/insyiramuslimapp` |
| Foto ustadz | `insyira_api/storage/app/public/foto_ustadz` (disajikan lewat `/api/foto/<nama>`, bukan symlink) |
| Cadangan data saat pindahan | `/home/u766922703/data.sql` |

## Hal yang khas Hostinger

* **PHP 8.4** dipilih lewat hPanel → *Advanced → PHP Configuration*. Versi CLI-nya `/opt/alt/php84/usr/bin/php`; `php` biasa masih 8.3 dan akan menolak `vendor/` (butuh ≥ 8.4.1).
* Tidak ada Docker. Migrasi/optimasi dijalankan manual:
  ```sh
  cd ~/insyira_api && /opt/alt/php84/usr/bin/php artisan migrate --force
  ```
* Database **MySQL/MariaDB** (bukan Postgres). Postgres lama tidak bisa dipakai lagi.
* `.env` disimpan di `~/insyira_api/.env` (mode 600).

## Skrip di folder ini

| Berkas | Fungsi |
| ------ | ------ |
| `migrasi_db.py` | `dump` = ambil isi Postgres ke JSON; `load` = masukkan ke MySQL (butuh `psycopg2` + `pymysql`) |
| `buat_sql.py` | ubah hasil `dump` jadi `data.sql` untuk diimpor di server (`mysql < data.sql`) |
| `upload_statis.py` | salin berkas statis `insyira_backend/public/` ke docroot API (butuh `HSTG_PASS`) |

Catatan saat pindahan: kolom `email` harus memakai collation `utf8mb4_bin` karena di Postgres dua email yang beda huruf besar/kecil dianggap berbeda, sedangkan MySQL default menganggapnya sama.

## Setelah pembaruan 25 November 2026

Pembaruan ini menambah **jadwal kajian rutin**, **halaman tulis fawaidh** untuk
asatidz, dan kolom `format` + `daftar_pustaka` pada tabel fawaidh.

```sh
cd ~/insyira_api
/opt/alt/php84/usr/bin/php artisan migrate --force
/opt/alt/php84/usr/bin/php artisan db:seed --class=KajianRutinSeeder
/opt/alt/php84/usr/bin/php artisan optimize:clear
```

* `KajianRutinSeeder` aman dijalankan berulang (kuncinya hari + sesi), jadi
  memperbaiki ejaan nama ustadz cukup dengan mengubah seeder di repo lokal,
  unggah, lalu jalankan ulang.
* Isi `KAJIAN_LATITUDE` dan `KAJIAN_LONGITUDE` di `.env` dengan koordinat
  Musholla Insyira. Tanpa itu, jam "ba'da Maghrib" dihitung dari jadwal sholat
  HP masing-masing pengguna — jamaah luar kota akan melihat jam berbeda.
* Folder `public/build` **wajib ikut terunggah**. Di komputer jalankan
  `npm ci && npm run build` lebih dulu. Tanpa manifest-nya, halaman `/tulis`
  dan panel admin gagal dengan `Vite manifest not found`.
  **Setiap kali tampilan (Blade) atau kelas Tailwind berubah, jalankan
  `npm run build` lagi lalu unggah ulang `public/build`** — kalau tidak,
  peramban memakai CSS lama dan tata letaknya terlihat berantakan.
* Editor fawaidh di `/tulis` adalah editor kaya (WYSIWYG): ustadz mengetik
  seperti di Word, hasilnya tersimpan sebagai HTML yang sudah dibersihkan
  server. Tidak ada lagi penanda Markdown yang harus diketik manual.
* Tambahkan subdomain `tulis` di hPanel (document root sama dengan API) supaya
  alamatnya mudah dibagikan ke asatidz.

## Rilis aplikasi Android (Play Store)

```powershell
.\deploy\android\build-rilis.ps1
```

Hasilnya: `build\app\outputs\bundle\release\app-release.aab` (ditandatangani
kunci rilis dari `android/key.properties`). Unggah berkas itu ke Play Console.

> ⚠️ Skrip itu memakai `D:\gradle-home` sebagai cache Gradle. Build rilis
> butuh beberapa GB di folder cache, sedangkan drive **C:** di komputer ini
> hampir penuh — tanpa pemindahan itu build gagal dengan
> `There is not enough space on the disk` (bukan error kode).
>
> ⚠️ Naikkan `version: 1.0.0+N` di `pubspec.yaml` **dan** `nomorBuild` di
> `lib/app_info.dart` sebelum mengunggah. Play menolak versionCode yang sudah
> pernah dipakai.

Build **debug** (`flutter run`) sengaja memakai package
`id.insyira.muslimapp.dev` dengan nama "Insyira Dev", sehingga aplikasi yang
sudah terpasang dari Play Store tidak pernah tertimpa atau terhapus.

## Cara memperbarui aplikasi web

```powershell
flutter build web --release --dart-define=API_BASE_URL=https://api.pusatoleolehpekanbaru.id/api
```

Lalu isi `build/web/config.json` (`apiBaseUrl` + `googleWebClientId`) dan unggah isi `build/web` ke folder `insyiramuslimapp` di server.

## Cara memperbarui halaman statis API

Halaman seperti `pengenalan.html`, `privacy.html`, `hapus-akun.html`, `robots.txt`, dan
`favicon.ico` **tidak** ikut terpasang saat kode Laravel diunggah ke `~/insyira_api`:
docroot API hanya berisi `index.php` dan `.htaccess`. Berkas-berkas itu harus disalin
sendiri, kalau tidak Laravel menjawab **404 Not Found**.

```powershell
$env:HSTG_PASS = "password-ssh"
python deploy\hostinger\upload_statis.py
```

Skrip menyalin semua berkas top-level di `insyira_backend/public/` (kecuali `index.php`
dan `.htaccess`), menampilkan isi docroot, lalu memeriksa tiap berkas lewat HTTPS
(harus `200`).
