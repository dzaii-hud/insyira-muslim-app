import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// Satu ayat beserta teks yang bisa dicari.
class AyatCari {
  final int surah;
  final int nomor;
  final String arab;
  final String latin;
  final String arti;

  /// Kata per kata: (Arab ejaan baku, arti).
  final List<(String, String)> kata;

  late final String _arabBersih = QuranCari.bersihkanArab(
    kata.map((k) => k.$1).join(' '),
  );
  late final String _latinBersih = QuranCari.bersihkanLatin(latin);
  late final String _artiKecil = arti.toLowerCase();

  AyatCari({
    required this.surah,
    required this.nomor,
    required this.arab,
    required this.latin,
    required this.arti,
    required this.kata,
  });
}

/// Satu mufrodat (kata Arab) hasil pencarian, dengan semua ayat pemuatnya.
class Mufrodat {
  final String arab;
  final Set<String> arti = {};
  final List<AyatCari> ayat = [];
  int jumlah = 0;
  bool persis = false;

  Mufrodat(this.arab);
}

/// Pencarian ayat dan mufrodat, seluruhnya dari data di dalam aplikasi.
class QuranCari {
  final List<AyatCari> semua;

  QuranCari(this.semua);

  static Future<QuranCari>? _muatan;

  static Future<QuranCari> muat() {
    return _muatan ??= _baca().catchError((Object e) {
      _muatan = null; // supaya bisa dicoba lagi
      throw e;
    });
  }

  static Future<QuranCari> _baca() async {
    final ayat = await rootBundle.loadString('assets/quran/ayat.json');
    final kata = await rootBundle.loadString('assets/quran/kata.json');
    return QuranCari.dariJson(ayat, kata);
  }

  factory QuranCari.dariJson(String ayatJson, String kataJson) {
    final ayat = jsonDecode(ayatJson) as List;
    final kata = jsonDecode(kataJson) as List;
    return QuranCari([
      for (var s = 0; s < ayat.length; s++)
        for (var a = 0; a < (ayat[s] as List).length; a++)
          AyatCari(
            surah: s + 1,
            nomor: a + 1,
            arab: ayat[s][a][0] as String,
            latin: ayat[s][a][1] as String,
            arti: ayat[s][a][2] as String,
            kata: [
              for (final k in kata[s][a] as List)
                (k[0] as String, k[1] as String),
            ],
          ),
    ]);
  }

  // --- Penyeragaman teks ---------------------------------------------

  static final _hurufArab = RegExp('[ء-يٱ]');
  static final _harakat = RegExp('[ؐ-ًؚ-ٰٟۖ-ۭـ]');

  static bool adalahArab(String teks) => _hurufArab.hasMatch(teks);

  /// Membuang harakat dan menyamakan bentuk huruf, supaya ketikan tanpa
  /// harakat tetap ketemu.
  static String bersihkanArab(String teks) => teks
      .replaceAll(_harakat, '')
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ئ', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ة', 'ه')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static const _tandaLatin = {
    'ā': 'a',
    'ī': 'i',
    'ū': 'u',
    'ḥ': 'h',
    'ṣ': 's',
    'ḍ': 'd',
    'ṭ': 't',
    'ẓ': 'z',
    'ż': 'z',
    'ṡ': 's',
  };

  static String bersihkanLatin(String teks) {
    var hasil = teks.toLowerCase();
    _tandaLatin.forEach((dari, ke) => hasil = hasil.replaceAll(dari, ke));
    return hasil
        .replaceAll(RegExp('[^a-z0-9 ]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  // --- Pencarian -------------------------------------------------------

  /// Ayat yang memuat [kueri] pada teks Arab, Latin, atau terjemahannya.
  List<AyatCari> cariAyat(String kueri) {
    final q = kueri.trim();
    if (adalahArab(q)) {
      final arab = bersihkanArab(q);
      if (arab.length < 2) return const [];
      return semua.where((a) => a._arabBersih.contains(arab)).toList();
    }
    final kecil = q.toLowerCase();
    if (kecil.length < 3) return const [];
    final latin = bersihkanLatin(q);
    return semua
        .where(
          (a) =>
              a._artiKecil.contains(kecil) ||
              (latin.length >= 3 && a._latinBersih.contains(latin)),
        )
        .toList();
  }

  /// Kata Al-Quran yang cocok dengan [kueri]: sebagian tulisan Arabnya, atau
  /// kata utuh pada artinya.
  List<Mufrodat> cariMufrodat(String kueri) {
    final q = kueri.trim();
    final pakaiArab = adalahArab(q);
    final kunci = pakaiArab ? bersihkanArab(q) : q.toLowerCase();
    if (kunci.length < 2) return const [];

    final kataUtuh = pakaiArab
        ? null
        : RegExp('(^|[^a-z])${RegExp.escape(kunci)}([^a-z]|\$)');

    final hasil = <String, Mufrodat>{};
    for (final ayat in semua) {
      for (final (arab, arti) in ayat.kata) {
        final bersih = bersihkanArab(arab);
        final artiKecil = arti.toLowerCase();
        final cocok = pakaiArab
            ? bersih.contains(kunci)
            : kataUtuh!.hasMatch(artiKecil);
        if (!cocok) continue;

        final m = hasil.putIfAbsent(bersih, () => Mufrodat(arab));
        m.jumlah++;
        m.arti.add(artiKecil);
        if (m.ayat.isEmpty || !identical(m.ayat.last, ayat)) m.ayat.add(ayat);
        if (pakaiArab ? bersih == kunci : artiKecil == kunci) m.persis = true;
      }
    }

    // Yang persis sama didahulukan, lalu yang paling sering muncul.
    return hasil.values.toList()..sort((a, b) {
      if (a.persis != b.persis) return a.persis ? -1 : 1;
      return b.jumlah.compareTo(a.jumlah);
    });
  }
}

/// Nama surah dalam huruf Latin (ejaan equran.id), urut dari surah 1.
const List<String> kNamaSurahLatin = [
  "Al-Fatihah",
  "Al-Baqarah",
  "Ali 'Imran",
  "An-Nisa'",
  "Al-Ma'idah",
  "Al-An'am",
  "Al-A'raf",
  "Al-Anfal",
  "At-Taubah",
  "Yunus",
  "Hud",
  "Yusuf",
  "Ar-Ra'd",
  "Ibrahim",
  "Al-Hijr",
  "An-Nahl",
  "Al-Isra'",
  "Al-Kahf",
  "Maryam",
  "Taha",
  "Al-Anbiya'",
  "Al-Hajj",
  "Al-Mu'minun",
  "An-Nur",
  "Al-Furqan",
  "Asy-Syu'ara'",
  "An-Naml",
  "Al-Qasas",
  "Al-'Ankabut",
  "Ar-Rum",
  "Luqman",
  "As-Sajdah",
  "Al-Ahzab",
  "Saba'",
  "Fatir",
  "Yasin",
  "As-Saffat",
  "Sad",
  "Az-Zumar",
  "Ghafir",
  "Fussilat",
  "Asy-Syura",
  "Az-Zukhruf",
  "Ad-Dukhan",
  "Al-Jasiyah",
  "Al-Ahqaf",
  "Muhammad",
  "Al-Fath",
  "Al-Hujurat",
  "Qaf",
  "Az-Zariyat",
  "At-Tur",
  "An-Najm",
  "Al-Qamar",
  "Ar-Rahman",
  "Al-Waqi'ah",
  "Al-Hadid",
  "Al-Mujadilah",
  "Al-Hasyr",
  "Al-Mumtahanah",
  "As-Saff",
  "Al-Jumu'ah",
  "Al-Munafiqun",
  "At-Tagabun",
  "At-Talaq",
  "At-Tahrim",
  "Al-Mulk",
  "Al-Qalam",
  "Al-Haqqah",
  "Al-Ma'arij",
  "Nuh",
  "Al-Jinn",
  "Al-Muzzammil",
  "Al-Muddassir",
  "Al-Qiyamah",
  "Al-Insan",
  "Al-Mursalat",
  "An-Naba'",
  "An-Nazi'at",
  "'Abasa",
  "At-Takwir",
  "Al-Infitar",
  "Al-Mutaffifin",
  "Al-Insyiqaq",
  "Al-Buruj",
  "At-Tariq",
  "Al-A'la",
  "Al-Gasyiyah",
  "Al-Fajr",
  "Al-Balad",
  "Asy-Syams",
  "Al-Lail",
  "Ad-Duha",
  "Al-Insyirah",
  "At-Tin",
  "Al-'Alaq",
  "Al-Qadr",
  "Al-Bayyinah",
  "Az-Zalzalah",
  "Al-'Adiyat",
  "Al-Qari'ah",
  "At-Takasur",
  "Al-'Asr",
  "Al-Humazah",
  "Al-Fil",
  "Quraisy",
  "Al-Ma'un",
  "Al-Kausar",
  "Al-Kafirun",
  "An-Nasr",
  "Al-Lahab",
  "Al-Ikhlas",
  "Al-Falaq",
  "An-Nas",
];
