import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insyira_muslim_app/services/jadwal_rutin_service.dart';
import 'package:insyira_muslim_app/widgets/jadwal_sholat_row.dart';
import 'package:insyira_muslim_app/widgets/kartu_jadwal_beranda.dart';

const List<String> _namaHari = <String>[
  'Ahad',
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
];
const List<String> _singkat = <String>[
  'Ahd',
  'Sen',
  'Sel',
  'Rab',
  'Kam',
  'Jum',
  'Sab',
];

List<KajianHari> _hariMinggu() {
  // Minggu berjalan (Ahad–Sabtu) dan posisi HARI INI — kartu memilih hari ini
  // sebagai hari pertama yang ditampilkan, jadi data contoh harus ditaruh di
  // hari itu supaya tesnya tidak bergantung pada tanggal dijalankannya.
  final DateTime sekarang = DateTime.now();
  final DateTime awal = JadwalRutinService.awalMinggu(sekarang);
  final int hariIni = sekarang.weekday % 7;

  return List<KajianHari>.generate(7, (int i) {
    final DateTime tanggal = DateTime(
      awal.year,
      awal.month,
      awal.day,
    ).add(Duration(days: i));

    // Hari ini sengaja dibuat empat pertemuan: nama terpanjang yang mungkin
    // muncul sekaligus, untuk menguji pemotongan teks + "+N lagi".
    final List<PertemuanKajian> pertemuan = i == hariIni
        ? const <PertemuanKajian>[
            PertemuanKajian(
              ustadz: 'Ust. Ade Agustian',
              waktuLabel: '09.00',
              ustadzLengkap: 'Ustadz Ade Agustian, Lc.',
            ),
            PertemuanKajian(
              ustadz: 'Ust. Abdurrahman Abu Utsman',
              waktuLabel: "Ba'da Maghrib",
              digantikanDari: 'Ust. Abdurrahman',
            ),
            PertemuanKajian(
              ustadz: 'Ust. Tamu',
              waktuLabel: '20.00',
              tema: 'Adab Menuntut Ilmu',
              spesial: true,
            ),
            PertemuanKajian(ustadz: 'Ust. Keempat', waktuLabel: '21.00'),
          ]
        : const <PertemuanKajian>[];

    return KajianHari(
      tanggal: tanggal,
      label: _singkat[i],
      labelPanjang: _namaHari[i],
      pertemuan: pertemuan,
    );
  });
}

Widget _bungkus({double lebar = 360, double skala = 1.0}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(lebar, 900),
        textScaler: TextScaler.linear(skala),
      ),
      child: Scaffold(
        body: Center(
          child: SizedBox(
            width: lebar,
            child: KartuJadwalBeranda(
              slideSholat: Container(height: 160, color: Colors.black),
              hari: _hariMinggu(),
              onLihatSemua: () {},
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  // Slide kedua tidak dibangun sebelum benar-benar ditampilkan (PageView
  // membangun halaman yang terlihat saja), jadi setiap tes yang memeriksa isi
  // kajian harus menggeser dulu.
  Future<void> geserKeKajian(WidgetTester tester) async {
    await tester.drag(find.byType(PageView), const Offset(-400, 0));
    await tester.pumpAndSettle();
  }

  Future<void> bersihkan(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 12));
  }

  testWidgets('tidak meluber di layar sempit, termasuk huruf besar', (
    WidgetTester tester,
  ) async {
    for (final double skala in <double>[1.0, 1.5, 2.0, 3.0]) {
      await tester.pumpWidget(_bungkus(lebar: 320, skala: skala));
      await tester.pump();
      await geserKeKajian(tester);

      expect(
        tester.takeException(),
        isNull,
        reason: 'kartu meluber pada skala huruf $skala',
      );
    }

    await bersihkan(tester);
  });

  testWidgets('slide jadwal sholat tidak meluber (penyebab garis kuning)', (
    WidgetTester tester,
  ) async {
    for (final double skala in <double>[1.0, 1.3, 2.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(342, 900),
              textScaler: TextScaler.linear(skala),
            ),
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 342,
                  child: KartuJadwalBeranda(
                    slideSholat: Column(
                      children: const <Widget>[
                        // Tinggi yang sama dengan header asli di beranda.
                        SizedBox(height: 160),
                        JadwalSholatRow(waktu: null),
                      ],
                    ),
                    hari: _hariMinggu(),
                    onLihatSemua: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
        tester.takeException(),
        isNull,
        reason: 'slide jadwal sholat meluber pada skala $skala',
      );
    }

    await bersihkan(tester);
  });

  testWidgets('slide kajian menampilkan maksimal tiga baris + "lagi"', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_bungkus());
    await tester.pump();
    await geserKeKajian(tester);

    expect(find.text('KAJIAN RUTIN'), findsOneWidget);
    expect(find.text('Musholla Insyira'), findsOneWidget);
    expect(find.text('Ust. Ade Agustian'), findsOneWidget);
    expect(find.text('Ust. Keempat'), findsNothing);
    expect(find.text('+1 kajian lagi'), findsOneWidget);

    await bersihkan(tester);
  });

  testWidgets('pertemuan yang diganti menampilkan keterangan pengganti', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_bungkus());
    await tester.pump();
    await geserKeKajian(tester);

    expect(find.text('Menggantikan Ust. Abdurrahman'), findsOneWidget);

    await bersihkan(tester);
  });

  testWidgets('geser otomatis berpindah slide setelah 6 detik', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_bungkus());

    final PageView awal = tester.widget<PageView>(find.byType(PageView));
    expect(awal.controller?.page?.round(), 0);

    await tester.pump(const Duration(seconds: 6));
    // Animasi geser 420 ms.
    await tester.pump(const Duration(milliseconds: 500));

    final PageView halaman = tester.widget<PageView>(find.byType(PageView));
    expect(halaman.controller?.page?.round(), 1);

    // Timer periodik harus dimatikan saat widget dibuang, kalau tidak
    // flutter_test menganggap ada timer yang tertinggal.
    await bersihkan(tester);
  });
}
