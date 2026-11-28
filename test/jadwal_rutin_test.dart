import 'package:adhan/adhan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insyira_muslim_app/services/jadwal_rutin_service.dart';

/// Jadwal contoh: Senin 09.00 (jam tetap) dan Senin ba'da Maghrib.
KajianRutinItem _seninPagi() => const KajianRutinItem(
  id: 1,
  hari: 1,
  sesi: 'pagi',
  acuan: 'tetap',
  jamMulai: '09:00',
  menitSetelah: 0,
  ustadz: 'Ustadz Ade Agustian, Lc.',
  namaSingkat: 'Ust. Ade Agustian',
  doa: 'حفظه اللّه',
);

KajianRutinItem _seninMalam() => const KajianRutinItem(
  id: 2,
  hari: 1,
  sesi: 'malam',
  acuan: 'maghrib',
  jamMulai: null,
  menitSetelah: 5,
  ustadz: 'Ustadz Abdurrahman Abu Utsman',
  namaSingkat: 'Ust. Abdurrahman Abu Utsman',
);

void main() {
  // 23 November 2026 = Senin (weekday 1 -> hari 1).
  final DateTime senin = DateTime(2026, 11, 23);

  test('awalMinggu mengembalikan Ahad', () {
    // 25 November 2026 = Rabu.
    final DateTime rabu = DateTime(2026, 11, 25);
    final DateTime awal = JadwalRutinService.awalMinggu(rabu);

    expect(awal.weekday, DateTime.sunday);
    expect(awal, DateTime(2026, 11, 22));
  });

  test('jam tetap tampil sebagai 09.00 dan urut sebelum ba\'da Maghrib', () {
    final List<PertemuanKajian> hasil = JadwalRutinService.susunPertemuan(
      rutin: <KajianRutinItem>[_seninMalam(), _seninPagi()],
      pengecualian: const <PengecualianRutin>[],
      spesial: const <KajianSpesial>[],
      tanggal: senin,
    );

    expect(hasil.length, 2);
    expect(hasil.first.waktuLabel, '09.00');
    expect(hasil.first.ustadz, 'Ust. Ade Agustian');
    // Tanpa jadwal sholat, acuan maghrib belum bisa dihitung, tapi labelnya
    // tetap benar dan tidak hilang dari daftar.
    expect(hasil.last.waktuLabel, "Ba'da Maghrib");
    expect(hasil.last.waktu, isNull);
  });

  test('acuan ba\'da Maghrib dihitung dari jadwal sholat + selang menit', () {
    final Coordinates koordinat = Coordinates(-6.2, 106.8);
    final CalculationParameters parameter = CalculationMethod.singapore
        .getParameters();

    final PrayerTimes sholat = PrayerTimes(
      koordinat,
      DateComponents.from(senin),
      parameter,
    );

    final List<PertemuanKajian> hasil = JadwalRutinService.susunPertemuan(
      rutin: <KajianRutinItem>[_seninMalam()],
      pengecualian: const <PengecualianRutin>[],
      spesial: const <KajianSpesial>[],
      tanggal: senin,
      jadwalSholat: sholat,
    );

    expect(hasil.single.waktu, isNotNull);
    expect(hasil.single.waktu!.difference(sholat.maghrib).inMinutes, 5);
  });

  test('pengecualian libur menandai pertemuan dan membawa alasannya', () {
    final List<PertemuanKajian> hasil = JadwalRutinService.susunPertemuan(
      rutin: <KajianRutinItem>[_seninMalam()],
      pengecualian: <PengecualianRutin>[
        PengecualianRutin(
          kajianRutinId: 2,
          tanggal: senin,
          jenis: 'libur',
          catatan: 'Ustadz berhalangan',
        ),
      ],
      spesial: const <KajianSpesial>[],
      tanggal: senin,
    );

    expect(hasil.single.libur, isTrue);
    expect(hasil.single.catatan, 'Ustadz berhalangan');
  });

  test('pengecualian ganti memakai ustadz & tema pengganti', () {
    final List<PertemuanKajian> hasil = JadwalRutinService.susunPertemuan(
      rutin: <KajianRutinItem>[_seninMalam()],
      pengecualian: <PengecualianRutin>[
        PengecualianRutin(
          kajianRutinId: 2,
          tanggal: senin,
          jenis: 'ganti',
          ustadz: 'Ust. Pengganti',
          tema: 'Adab Menuntut Ilmu',
          jamMulai: '20:00',
        ),
      ],
      spesial: const <KajianSpesial>[],
      tanggal: senin,
    );

    expect(hasil.single.ustadz, 'Ust. Pengganti');
    expect(hasil.single.tema, 'Adab Menuntut Ilmu');
    expect(hasil.single.digantikanDari, 'Ust. Abdurrahman Abu Utsman');
    expect(hasil.single.waktuLabel, '20.00');
    expect(hasil.single.libur, isFalse);
  });

  test('kajian spesial digabung dan diurutkan menurut jam', () {
    final List<PertemuanKajian> hasil = JadwalRutinService.susunPertemuan(
      rutin: <KajianRutinItem>[_seninPagi()],
      pengecualian: const <PengecualianRutin>[],
      spesial: <KajianSpesial>[
        KajianSpesial(
          id: 9,
          judul: 'Kajian Sore',
          ustadz: 'Ust. Tamu',
          tanggal: senin,
          jamMulai: '16:00',
        ),
      ],
      tanggal: senin,
    );

    expect(hasil.length, 2);
    expect(hasil.first.waktuLabel, '09.00');
    expect(hasil.last.spesial, isTrue);
    expect(hasil.last.tema, 'Kajian Sore');
    expect(hasil.last.waktuLabel, '16.00');
  });

  test('kajian spesial di tanggal lain tidak ikut', () {
    final List<PertemuanKajian> hasil = JadwalRutinService.susunPertemuan(
      rutin: const <KajianRutinItem>[],
      pengecualian: const <PengecualianRutin>[],
      spesial: <KajianSpesial>[
        KajianSpesial(
          id: 9,
          judul: 'Besok',
          ustadz: 'Ust. Tamu',
          tanggal: senin.add(const Duration(days: 1)),
          jamMulai: '16:00',
        ),
      ],
      tanggal: senin,
    );

    expect(hasil, isEmpty);
  });
}
