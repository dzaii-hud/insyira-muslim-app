import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:insyira_muslim_app/services/quran_cari_service.dart';

void main() {
  late QuranCari data;

  setUpAll(() {
    data = QuranCari.dariJson(
      File('assets/quran/ayat.json').readAsStringSync(),
      File('assets/quran/kata.json').readAsStringSync(),
    );
  });

  bool memuat(List<AyatCari> daftar, int surah, int ayat) =>
      daftar.any((a) => a.surah == surah && a.nomor == ayat);

  test('data lengkap 6236 ayat', () {
    expect(data.semua.length, 6236);
  });

  test('mencari ayat lewat terjemahan', () {
    expect(memuat(data.cariAyat('sabar'), 2, 153), isTrue);
  });

  test('mencari ayat lewat Arab tanpa harakat', () {
    expect(memuat(data.cariAyat('الصلاة'), 2, 3), isTrue);
    expect(memuat(data.cariAyat('قل هو الله احد'), 112, 1), isTrue);
  });

  test('mencari mufrodat dari Arab dan dari arti', () {
    final dariArab = data.cariMufrodat('الصبر');
    expect(dariArab.first.ayat, isNotEmpty);

    final dariArti = data.cariMufrodat('beriman');
    expect(dariArti, isNotEmpty);
    expect(dariArti.any((m) => memuat(m.ayat, 2, 3)), isTrue);
  });

  test('kata kunci terlalu pendek tidak menghasilkan apa-apa', () {
    expect(data.cariAyat('a'), isEmpty);
    expect(data.cariMufrodat(''), isEmpty);
  });
}
