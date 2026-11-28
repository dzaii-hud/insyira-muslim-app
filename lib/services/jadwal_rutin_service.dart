import 'dart:convert';

import 'package:adhan/adhan.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../config.dart';

/// Satu slot jadwal kajian rutin (pola mingguan), mis. "Senin 09.00 — Ust. Ade".
class KajianRutinItem {
  const KajianRutinItem({
    required this.id,
    required this.hari,
    required this.sesi,
    required this.acuan,
    required this.jamMulai,
    required this.menitSetelah,
    required this.ustadz,
    this.namaSingkat,
    this.doa,
    this.tema,
    this.lokasi = 'Musholla Insyira',
  });

  final int id;

  /// 0 = Ahad, 1 = Senin, ... 6 = Sabtu (sama dengan DateTime di Dart).
  final int hari;
  final String sesi;

  /// `tetap`, `subuh`, atau `maghrib`.
  final String acuan;

  /// `HH:mm` — hanya dipakai kalau [acuan] = `tetap`.
  final String? jamMulai;

  /// Selang menit setelah adzan, untuk acuan `subuh`/`maghrib`.
  final int menitSetelah;

  final String ustadz;
  final String? namaSingkat;
  final String? doa;
  final String? tema;
  final String lokasi;

  /// Nama yang dipakai di kartu beranda (pendek), jatuh ke nama lengkap.
  String get namaKartu =>
      (namaSingkat?.trim().isNotEmpty ?? false) ? namaSingkat!.trim() : ustadz;

  /// Label waktu: "09.00", "Ba'da Subuh", atau "Ba'da Maghrib".
  ///
  /// Untuk acuan waktu sholat, labelnya TIDAK memakai jam hasil hitung —
  /// jamaah mengenalnya sebagai "ba'da Maghrib", dan jamnya bergeser beberapa
  /// menit tiap hari.
  String get waktuLabel {
    switch (acuan) {
      case 'subuh':
        return "Ba'da Subuh";
      case 'maghrib':
        return "Ba'da Maghrib";
      default:
        final List<String> bagian = (jamMulai ?? '').split(':');
        if (bagian.length < 2) return '--.--';
        return '${bagian[0].padLeft(2, '0')}.'
            '${bagian[1].padLeft(2, '0').substring(0, 2)}';
    }
  }

  factory KajianRutinItem.fromJson(Map<String, dynamic> json) {
    return KajianRutinItem(
      id: _keInt(json['id']),
      hari: _keInt(json['hari']),
      sesi: (json['sesi'] ?? '').toString(),
      acuan: (json['acuan'] ?? 'tetap').toString(),
      jamMulai: _teksAtauNull(json['jam_mulai']),
      menitSetelah: _keInt(json['menit_setelah']),
      ustadz: (json['ustadz'] ?? '').toString(),
      namaSingkat: _teksAtauNull(json['nama_singkat']),
      doa: _teksAtauNull(json['doa']),
      tema: _teksAtauNull(json['tema']),
      lokasi: _teksAtauNull(json['lokasi']) ?? 'Musholla Insyira',
    );
  }
}

/// Pengecualian satu tanggal: libur atau diganti.
class PengecualianRutin {
  const PengecualianRutin({
    required this.kajianRutinId,
    required this.tanggal,
    required this.jenis,
    this.ustadz,
    this.tema,
    this.jamMulai,
    this.catatan,
  });

  final int kajianRutinId;
  final DateTime tanggal;

  /// `libur` atau `ganti`.
  final String jenis;
  final String? ustadz;
  final String? tema;
  final String? jamMulai;
  final String? catatan;

  factory PengecualianRutin.fromJson(Map<String, dynamic> json) {
    return PengecualianRutin(
      kajianRutinId: _keInt(json['kajian_rutin_id']),
      tanggal: _keTanggal(json['tanggal']) ?? DateTime(1970),
      jenis: (json['jenis'] ?? 'libur').toString(),
      ustadz: _teksAtauNull(json['ustadz']),
      tema: _teksAtauNull(json['tema']),
      jamMulai: _teksAtauNull(json['jam_mulai']),
      catatan: _teksAtauNull(json['catatan']),
    );
  }
}

/// Kajian bertanggal (spesial) dari tabel `kajians`.
class KajianSpesial {
  const KajianSpesial({
    required this.id,
    required this.judul,
    required this.ustadz,
    required this.tanggal,
    this.jamMulai,
    this.lokasi,
    this.fotoUstadzUrl,
  });

  final int id;
  final String judul;
  final String ustadz;
  final DateTime tanggal;
  final String? jamMulai;
  final String? lokasi;
  final String? fotoUstadzUrl;

  factory KajianSpesial.fromJson(Map<String, dynamic> json) {
    return KajianSpesial(
      id: _keInt(json['id']),
      judul: (json['judul'] ?? '').toString(),
      ustadz: (json['ustadz'] ?? '').toString(),
      tanggal: _keTanggal(json['tanggal']) ?? DateTime(1970),
      jamMulai: _teksAtauNull(json['jam_mulai']),
      lokasi: _teksAtauNull(json['lokasi']),
      fotoUstadzUrl:
          _teksAtauNull(json['foto_ustadz_url']) ??
          _teksAtauNull(json['foto_ustadz']),
    );
  }
}

/// Satu pertemuan yang sudah ditempelkan ke tanggal tertentu (hasil gabungan
/// rutin + pengecualian + kajian spesial).
class PertemuanKajian {
  const PertemuanKajian({
    required this.ustadz,
    required this.waktuLabel,
    this.waktu,
    this.ustadzLengkap,
    this.doa,
    this.tema,
    this.spesial = false,
    this.libur = false,
    this.catatan,
    this.digantikanDari,
  });

  /// Nama pendek untuk kartu.
  final String ustadz;

  /// "09.00", "Ba'da Maghrib", dst.
  final String waktuLabel;

  /// Waktu sebenarnya (untuk pengurutan & pengingat). `null` kalau belum bisa
  /// dihitung — mis. jadwal sholat belum tersedia.
  final DateTime? waktu;

  /// Nama lengkap + gelar (halaman detail).
  final String? ustadzLengkap;
  final String? doa;
  final String? tema;

  /// Berasal dari tabel `kajians` (bertanggal), bukan pola mingguan.
  final bool spesial;

  /// Pertemuan ini libur — tetap ditampilkan, tapi redup + alasannya.
  final bool libur;
  final String? catatan;

  /// Nama ustadz yang digantikan, kalau pertemuan ini hasil "ganti".
  final String? digantikanDari;
}

/// Mengambil & menyusun jadwal kajian untuk kartu beranda.
///
/// Sumbernya satu endpoint `/api/jadwal-kajian` yang mengirim tiga hal
/// sekaligus: pola rutin, pengecualian per tanggal, dan kajian spesial.
///
/// ⚠️ Jam untuk "ba'da Maghrib/Subuh" dihitung DI SINI, memakai parameter
/// hisab yang sama dengan adzan ([NotificationService.parameterSholat]).
/// Kalau dihitung di server dengan rumus lain, jamnya bisa beda 1–2 menit
/// dari adzan yang didengar jamaah.
class JadwalRutinService {
  JadwalRutinService._();

  static final JadwalRutinService instance = JadwalRutinService._();

  static const Duration _masaBerlaku = Duration(minutes: 10);

  List<KajianRutinItem> _rutin = const <KajianRutinItem>[];
  List<PengecualianRutin> _pengecualian = const <PengecualianRutin>[];
  List<KajianSpesial> _spesial = const <KajianSpesial>[];

  double? _latitudeMusholla;
  double? _longitudeMusholla;
  String namaLokasi = 'Musholla Insyira';

  DateTime? _dimuatPada;

  List<KajianRutinItem> get rutin => _rutin;
  List<KajianSpesial> get spesial => _spesial;

  bool get adaData => _rutin.isNotEmpty || _spesial.isNotEmpty;

  /// Apakah koordinat musholla sudah diisi admin. Kalau tidak, perhitungan
  /// "ba'da Maghrib" memakai jadwal sholat pengguna sendiri.
  bool get punyaKoordinatMusholla =>
      _latitudeMusholla != null && _longitudeMusholla != null;

  Future<void> muat({bool paksa = false}) async {
    if (!paksa && _dimuatPada != null) {
      final umur = DateTime.now().difference(_dimuatPada!);
      if (umur < _masaBerlaku) return;
    }

    try {
      final jawaban = await http
          .get(Uri.parse('${AppConfig.apiBaseUrl}/jadwal-kajian'))
          .timeout(const Duration(seconds: 12));

      if (jawaban.statusCode != 200 || jawaban.body.isEmpty) {
        debugPrint('[Jadwal] Gagal memuat (${jawaban.statusCode}).');
        return;
      }

      final data = json.decode(jawaban.body) as Map<String, dynamic>;

      _rutin = _daftarDari(data['rutin'], KajianRutinItem.fromJson);
      _pengecualian = _daftarDari(
        data['pengecualian'],
        PengecualianRutin.fromJson,
      );
      _spesial = _daftarDari(data['spesial'], KajianSpesial.fromJson);

      final lokasi = data['lokasi'];
      if (lokasi is Map) {
        namaLokasi = (lokasi['nama'] ?? namaLokasi).toString();
        _latitudeMusholla = _keDouble(lokasi['latitude']);
        _longitudeMusholla = _keDouble(lokasi['longitude']);
      }

      _dimuatPada = DateTime.now();
    } catch (e) {
      debugPrint('[Jadwal] Gagal memuat jadwal kajian: $e');
    }
  }

  /// Jadwal sholat untuk [tanggal] — memakai koordinat musholla kalau ada,
  /// kalau tidak memakai koordinat pengguna.
  PrayerTimes jadwalSholat(
    DateTime tanggal, {
    required Coordinates koordinatPengguna,
    required CalculationParameters parameter,
  }) {
    final koordinat = punyaKoordinatMusholla
        ? Coordinates(_latitudeMusholla!, _longitudeMusholla!)
        : koordinatPengguna;

    return PrayerTimes(koordinat, DateComponents.from(tanggal), parameter);
  }

  /// Semua pertemuan pada [tanggal], sudah digabung & diurutkan.
  ///
  /// [jadwalSholatTanggal] hanya dipakai untuk acuan `subuh`/`maghrib`.
  List<PertemuanKajian> pertemuanPada(
    DateTime tanggal, {
    PrayerTimes? jadwalSholatTanggal,
  }) {
    return susunPertemuan(
      rutin: _rutin,
      pengecualian: _pengecualian,
      spesial: _spesial,
      tanggal: tanggal,
      jadwalSholat: jadwalSholatTanggal,
    );
  }

  /// Fungsi murni (tanpa jaringan) — dipakai juga oleh tes.
  ///
  /// `hari` dihitung sebagai `DateTime.weekday % 7`, sehingga Ahad = 0 dan
  /// Sabtu = 6. Ini harus sama dengan kolom `hari` di server.
  static List<PertemuanKajian> susunPertemuan({
    required List<KajianRutinItem> rutin,
    required List<PengecualianRutin> pengecualian,
    required List<KajianSpesial> spesial,
    required DateTime tanggal,
    PrayerTimes? jadwalSholat,
  }) {
    final hasil = <PertemuanKajian>[];
    final hari = tanggal.weekday % 7;

    for (final item in rutin.where((k) => k.hari == hari)) {
      final acuan = _cariPengecualian(pengecualian, item.id, tanggal);

      var waktu = _waktuRutin(item, tanggal, jadwalSholat);
      var ustadzKartu = item.namaKartu;
      var ustadzLengkap = item.ustadz;
      var tema = item.tema;

      if (acuan != null && acuan.jenis == 'ganti') {
        if ((acuan.ustadz ?? '').trim().isNotEmpty) {
          ustadzKartu = acuan.ustadz!.trim();
          ustadzLengkap = acuan.ustadz!.trim();
        }
        if ((acuan.tema ?? '').trim().isNotEmpty) {
          tema = acuan.tema!.trim();
        }
        if (acuan.jamMulai != null) {
          waktu = _waktuDariTeks(tanggal, acuan.jamMulai!);
        }
      }

      final labelGanti =
          acuan != null && acuan.jenis == 'ganti' && acuan.jamMulai != null;

      hasil.add(
        PertemuanKajian(
          ustadz: ustadzKartu,
          ustadzLengkap: ustadzLengkap,
          doa: item.doa,
          tema: tema,
          waktu: waktu,
          waktuLabel: labelGanti ? _jam(waktu) : _labelRutin(item),
          libur: acuan?.jenis == 'libur',
          catatan: acuan?.catatan,
          digantikanDari: acuan?.jenis == 'ganti' ? item.namaKartu : null,
        ),
      );
    }

    for (final k in spesial.where((s) => _hariSama(s.tanggal, tanggal))) {
      final waktu = k.jamMulai == null
          ? null
          : _waktuDariTeks(tanggal, k.jamMulai!);

      hasil.add(
        PertemuanKajian(
          ustadz: k.ustadz,
          ustadzLengkap: k.ustadz,
          tema: k.judul,
          waktu: waktu,
          waktuLabel: k.jamMulai == null ? 'Kajian' : _jam(waktu),
          spesial: true,
        ),
      );
    }

    hasil.sort((a, b) {
      if (a.waktu == null && b.waktu == null) {
        return a.waktuLabel.compareTo(b.waktuLabel);
      }
      if (a.waktu == null) return 1;
      if (b.waktu == null) return -1;
      return a.waktu!.compareTo(b.waktu!);
    });

    return hasil;
  }

  /// Semua pertemuan mulai sekarang sampai [hari] hari ke depan.
  ///
  /// Dipakai penjadwalan pengingat. Yang libur tidak ikut (pengingatnya harus
  /// batal, bukan berbunyi untuk kajian yang tidak ada).
  ///
  /// **Penjaga dobel:** kalau ada kajian SPESIAL dengan jam mulai yang sama
  /// persis dengan slot rutin, hanya yang spesial yang dipakai. Ini bisa
  /// terjadi kalau pengurus memasukkan kajian bertanggal untuk slot yang
  /// sebenarnya sudah rutin — tanpa penjaga ini pengingatnya berbunyi dua kali
  /// untuk satu kajian.
  List<PertemuanKajian> pertemuanKeDepan({
    required int hari,
    required PrayerTimes Function(DateTime tanggal) jadwalSholat,
    DateTime? sekarang,
  }) {
    final saat = sekarang ?? DateTime.now();
    final awalHari = DateTime(saat.year, saat.month, saat.day);

    final kunciSpesial = <String>{
      for (final s in _spesial)
        if (s.jamMulai != null)
          '${tanggalKunci(s.tanggal)} ${_jamTeks(s.jamMulai!)}',
    };

    final hasil = <PertemuanKajian>[];

    for (var i = 0; i < hari; i++) {
      final tanggal = awalHari.add(Duration(days: i));
      final pertemuan = pertemuanPada(
        tanggal,
        jadwalSholatTanggal: jadwalSholat(tanggal),
      );

      for (final p in pertemuan) {
        if (p.libur || p.waktu == null || !p.waktu!.isAfter(saat)) continue;

        if (!p.spesial) {
          final kunci = '${tanggalKunci(tanggal)} ${_jamHhMm(p.waktu!)}';
          if (kunciSpesial.contains(kunci)) continue;
        }

        hasil.add(p);
      }
    }

    return hasil;
  }

  /// Kajian spesial terdekat (untuk baris teaser di kartu).
  ///
  /// `null` kalau tidak ada, atau kalau yang terdekat jatuh di minggu yang
  /// sedang ditampilkan — teaser hanya untuk yang di luar minggu itu.
  KajianSpesial? spesialTerdekatDiLuar(DateTime awalMinggu) {
    final akhirMinggu = awalMinggu.add(const Duration(days: 6));

    for (final s in _spesial) {
      if (s.tanggal.isAfter(akhirMinggu)) return s;
    }
    return null;
  }

  /// Awal minggu (Ahad) dari [tanggal], jam 00.00.
  static DateTime awalMinggu(DateTime tanggal) {
    final hari = DateTime(tanggal.year, tanggal.month, tanggal.day);
    return hari.subtract(Duration(days: tanggal.weekday % 7));
  }

  static String tanggalKunci(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}-'
      '${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';

  // ==================================================================

  static PengecualianRutin? _cariPengecualian(
    List<PengecualianRutin> daftar,
    int kajianRutinId,
    DateTime tanggal,
  ) {
    for (final p in daftar) {
      if (p.kajianRutinId == kajianRutinId && _hariSama(p.tanggal, tanggal)) {
        return p;
      }
    }
    return null;
  }

  static DateTime? _waktuRutin(
    KajianRutinItem item,
    DateTime tanggal,
    PrayerTimes? jadwalSholat,
  ) {
    if (item.acuan == 'tetap') {
      final jam = item.jamMulai;
      return jam == null ? null : _waktuDariTeks(tanggal, jam);
    }

    if (jadwalSholat == null) return null;

    final dasar = item.acuan == 'subuh'
        ? jadwalSholat.fajr
        : jadwalSholat.maghrib;

    return dasar.add(Duration(minutes: item.menitSetelah));
  }

  static String _labelRutin(KajianRutinItem item) => item.waktuLabel;

  static String _jam(DateTime? waktu) =>
      waktu == null ? '--.--' : DateFormat('HH.mm').format(waktu);

  /// `HH:mm` — bentuk yang sama dengan `jam_mulai` dari server, dipakai untuk
  /// membandingkan kajian spesial dengan slot rutin.
  static String _jamTeks(String teks) {
    final bagian = teks.split(':');
    if (bagian.length < 2) return teks;
    return '${bagian[0].padLeft(2, '0')}:${bagian[1].padLeft(2, '0')}';
  }

  static String _jamHhMm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';

  static DateTime? _waktuDariTeks(DateTime tanggal, String teks) {
    final bagian = teks.split(':');
    if (bagian.length < 2) return null;

    final jam = int.tryParse(bagian[0]);
    final menit = int.tryParse(bagian[1].padLeft(2, '0').substring(0, 2));
    if (jam == null || menit == null) return null;

    return DateTime(tanggal.year, tanggal.month, tanggal.day, jam, menit);
  }

  static bool _hariSama(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static List<T> _daftarDari<T>(
    Object? nilai,
    T Function(Map<String, dynamic>) bikin,
  ) {
    if (nilai is! List) return const [];

    return nilai
        .whereType<Map>()
        .map((e) => bikin(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }
}

// ======================================================================
// Pembaca JSON
// ======================================================================
// Dibuat sebagai fungsi tingkat-atas, bukan `static` di dalam kelas, supaya
// bisa dipakai juga oleh konstruktor [KajianRutinItem] dan kawan-kawan di
// berkas yang sama tanpa harus menulis nama kelasnya.

int _keInt(Object? nilai) {
  if (nilai is int) return nilai;
  if (nilai is num) return nilai.toInt();
  return int.tryParse((nilai ?? '').toString()) ?? 0;
}

double? _keDouble(Object? nilai) {
  if (nilai is num) return nilai.toDouble();
  return double.tryParse((nilai ?? '').toString());
}

String? _teksAtauNull(Object? nilai) {
  final teks = (nilai ?? '').toString().trim();
  return teks.isEmpty ? null : teks;
}

DateTime? _keTanggal(Object? nilai) {
  final teks = (nilai ?? '').toString();
  if (teks.isEmpty) return null;
  // Server mengirim `YYYY-MM-DD`.
  return DateTime.tryParse(teks.length > 10 ? teks.substring(0, 10) : teks);
}
