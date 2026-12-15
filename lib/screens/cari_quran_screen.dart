import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../router/app_router.dart';
import '../services/quran_cari_service.dart';
import 'detail_surah_screen.dart' show kSurahArabicNames;

const _hijau = Color(0xFF003527);
const _hijauMuda = Color(0xFF0B5A43);
const _emas = Color(0xFFFBBF24);
const _cokelat = Color(0xFF904D00);
const _latar = Color(0xFFF8F9FA);
const _teks = Color(0xFF191C1D);

/// Tema yang ditawarkan saat kotak cari masih kosong:
/// (kata yang dicari, tulisan Arab, ikon).
const _tema = [
  ('sabar', 'صَبْر', Icons.hourglass_bottom_rounded),
  ('syukur', 'شُكْر', Icons.volunteer_activism_rounded),
  ('rahmat', 'رَحْمَة', Icons.favorite_rounded),
  ('taubat', 'تَوْبَة', Icons.autorenew_rounded),
  ('surga', 'جَنَّة', Icons.park_rounded),
  ('rezeki', 'رِزْق', Icons.spa_rounded),
];

/// Pencarian ayat (terjemahan, Latin, Arab) dan mufrodat.
class CariQuranScreen extends StatefulWidget {
  /// Nama surah dalam huruf Latin, urut dari surah 1.
  final List<String> namaSurah;

  /// Kata kunci awal (mis. dari kotak cari di tab Quran).
  final String kueriAwal;

  const CariQuranScreen({
    super.key,
    this.namaSurah = const [],
    this.kueriAwal = '',
  });

  @override
  State<CariQuranScreen> createState() => _CariQuranScreenState();
}

class _CariQuranScreenState extends State<CariQuranScreen>
    with SingleTickerProviderStateMixin {
  late final TextEditingController _kotak = TextEditingController(
    text: widget.kueriAwal,
  );
  late final TabController _tab = TabController(length: 2, vsync: this);
  Timer? _tunda;

  QuranCari? _data;
  bool _gagal = false;
  List<AyatCari> _ayat = const [];
  List<Mufrodat> _mufrodat = const [];

  @override
  void initState() {
    super.initState();
    _muat();
  }

  @override
  void dispose() {
    _tunda?.cancel();
    _kotak.dispose();
    _tab.dispose();
    super.dispose();
  }

  Future<void> _muat() async {
    setState(() => _gagal = false);
    try {
      final data = await QuranCari.muat();
      if (!mounted) return;
      _data = data;
      _cari();
    } catch (_) {
      if (mounted) setState(() => _gagal = true);
    }
  }

  void _ketik(String _) {
    _tunda?.cancel();
    _tunda = Timer(const Duration(milliseconds: 400), _cari);
  }

  void _cari() {
    final data = _data;
    if (data == null || !mounted) return;
    setState(() {
      _ayat = data.cariAyat(_kotak.text);
      _mufrodat = data.cariMufrodat(_kotak.text);
    });
  }

  String _namaSurah(int nomor) => nomor <= widget.namaSurah.length
      ? widget.namaSurah[nomor - 1]
      : kNamaSurahLatin[nomor - 1];

  String _judul(AyatCari a) => '${_namaSurah(a.surah)} • Ayat ${a.nomor}';

  void _buka(AyatCari a) =>
      context.push(AppRoutes.surahDetail(nomorSurah: a.surah, ayat: a.nomor));

  @override
  Widget build(BuildContext context) {
    // Layar ini terang seperti tab Quran, jadi warna teksnya tidak boleh
    // mengikuti tema gelap aplikasi.
    return Theme(
      data: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: _hijau)),
      child: _halaman(),
    );
  }

  void _pakaiSaran(String kata) {
    _kotak.text = kata;
    _cari();
  }

  Widget _halaman() {
    return Scaffold(
      backgroundColor: _latar,
      body: Column(
        children: [
          _kepala(),
          Expanded(
            child: _gagal
                ? Center(
                    child: TextButton(
                      onPressed: _muat,
                      child: const Text('Data gagal dimuat. Coba lagi'),
                    ),
                  )
                : _data == null
                ? const Center(child: CircularProgressIndicator(color: _hijau))
                : TabBarView(
                    controller: _tab,
                    children: [_daftarAyat(), _daftarMufrodat()],
                  ),
          ),
        ],
      ),
    );
  }

  /// Kepala hijau berisi judul, kotak cari, dan pilihan Ayat / Mufrodat.
  Widget _kepala() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_hijau, _hijauMuda],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        painter: _PolaBintang(),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.arrow_back_ios_new,
                        color: Colors.white,
                        size: 18,
                      ),
                      tooltip: 'Kembali',
                      onPressed: () => context.canPop()
                          ? context.pop()
                          : context.go(AppRoutes.home),
                    ),
                    const Expanded(
                      child: Column(
                        children: [
                          Text(
                            'Cari di Al-Qur\'an',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Ayat dan mufrodat dalam 114 surah',
                            style: TextStyle(
                              color: Colors.white60,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 48),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _kotak,
                  autofocus: widget.kueriAwal.isEmpty,
                  onChanged: _ketik,
                  textInputAction: TextInputAction.search,
                  style: const TextStyle(fontSize: 14, color: _teks),
                  cursorColor: _hijau,
                  decoration: InputDecoration(
                    hintText: 'Arti, bacaan Latin, atau Arab…',
                    hintStyle: TextStyle(
                      color: Colors.grey.shade500,
                      fontSize: 13,
                    ),
                    prefixIcon: const Icon(Icons.search, color: _cokelat),
                    suffixIcon: ValueListenableBuilder(
                      valueListenable: _kotak,
                      builder: (context, nilai, _) => nilai.text.isEmpty
                          ? const SizedBox.shrink()
                          : IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              tooltip: 'Hapus',
                              onPressed: () => _pakaiSaran(''),
                            ),
                    ),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  height: 40,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: TabBar(
                    controller: _tab,
                    dividerColor: Colors.transparent,
                    indicatorSize: TabBarIndicatorSize.tab,
                    indicator: BoxDecoration(
                      color: _emas,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    labelColor: _hijau,
                    unselectedLabelColor: Colors.white70,
                    labelStyle: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                    tabs: [
                      Tab(text: 'Ayat (${_ayat.length})'),
                      Tab(text: 'Mufrodat (${_mufrodat.length})'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _kosong() {
    if (_kotak.text.trim().isEmpty) return _beranda();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(40),
      child: Column(
        children: [
          Icon(
            Icons.search_off_rounded,
            color: _hijau.withValues(alpha: 0.35),
            size: 56,
          ),
          const SizedBox(height: 14),
          const Text(
            'Belum ketemu',
            style: TextStyle(
              color: _hijau,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Coba kata lain yang lebih panjang atau lebih pendek.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade600, height: 1.4),
          ),
        ],
      ),
    );
  }

  /// Isi layar sebelum mengetik: ayat ajakan dan pilihan tema.
  Widget _beranda() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
          decoration: _kartu,
          child: Column(
            children: [
              const Text(
                'وَلَقَدْ يَسَّرْنَا الْقُرْاٰنَ لِلذِّكْرِ',
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'LPMQ',
                  fontSize: 22,
                  height: 2,
                  color: _hijau,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '"Sungguh, Kami telah memudahkan Al-Qur\'an untuk peringatan."',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.grey.shade700,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'QS. Al-Qamar: 17',
                style: TextStyle(
                  color: _cokelat,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const Text(
          'Jelajahi tema',
          style: TextStyle(
            color: _hijau,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < _tema.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Expanded(child: _ubinTema(_tema[i])),
                const SizedBox(width: 12),
                Expanded(child: _ubinTema(_tema[i + 1])),
              ],
            ),
          ),
      ],
    );
  }

  Widget _ubinTema((String, String, IconData) tema) {
    final (kata, arab, ikon) = tema;
    return Container(
      decoration: _kartu,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _pakaiSaran(kata),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [_hijau, _hijauMuda],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(ikon, color: _emas, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${kata[0].toUpperCase()}${kata.substring(1)}',
                        style: const TextStyle(
                          color: _teks,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        arab,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(
                          fontFamily: 'LPMQ',
                          fontSize: 15,
                          height: 1.8,
                          color: _cokelat,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Baris ringkasan di atas daftar hasil.
  Widget _ringkasan(String isi) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
    child: Text(
      isi,
      style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
    ),
  );

  Future<void> _salin(AyatCari a) async {
    await Clipboard.setData(
      ClipboardData(text: '${a.arab}\n\n${a.arti}\n(QS. ${_judul(a)})'),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Ayat disalin')));
  }

  Widget _kartuAyat(AyatCari a) {
    final latin = _namaSurah(a.surah);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: _kartu,
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _buka(a),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: _hijau.withValues(alpha: 0.045),
                padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
                child: Row(
                  children: [
                    _nomor('${a.nomor}'),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            latin,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: _hijau,
                            ),
                          ),
                          Text(
                            'Surah ${a.surah} • Ayat ${a.nomor}',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      kSurahArabicNames[a.surah - 1],
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontFamily: 'LPMQ',
                        fontSize: 18,
                        color: _hijau,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      a.arab,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontFamily: 'LPMQ',
                        fontSize: 23,
                        height: 2.1,
                        color: _teks,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _sorot(a.arti),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: () => _salin(a),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Salin'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.grey.shade700,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _buka(a),
                      icon: const Icon(Icons.menu_book_rounded, size: 16),
                      label: const Text('Baca ayat'),
                      style: TextButton.styleFrom(foregroundColor: _cokelat),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  BoxDecoration get _kartu => BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: _hijau.withValues(alpha: 0.08)),
    boxShadow: [
      BoxShadow(
        color: _hijau.withValues(alpha: 0.06),
        blurRadius: 16,
        offset: const Offset(0, 6),
      ),
    ],
  );

  /// Lencana bintang delapan untuk nomor ayat.
  Widget _nomor(String isi) => SizedBox(
    width: 40,
    height: 40,
    child: Stack(
      alignment: Alignment.center,
      children: [
        for (final sudut in const [0.0, 0.785398])
          Transform.rotate(
            angle: sudut,
            child: Container(
              width: 27,
              height: 27,
              decoration: BoxDecoration(
                color: _hijau,
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          ),
        Text(
          isi,
          style: const TextStyle(
            color: _emas,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    ),
  );

  /// Terjemahan dengan kata yang dicari diberi warna.
  Widget _sorot(String teks, {int? maksBaris}) {
    final kunci = _kotak.text.trim();
    final bagian = <TextSpan>[];
    var mulai = 0;
    if (kunci.length >= 2) {
      for (final cocok in RegExp(
        RegExp.escape(kunci),
        caseSensitive: false,
      ).allMatches(teks)) {
        bagian.add(TextSpan(text: teks.substring(mulai, cocok.start)));
        bagian.add(
          TextSpan(
            text: cocok[0],
            style: TextStyle(
              backgroundColor: _emas.withValues(alpha: 0.35),
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        mulai = cocok.end;
      }
    }
    bagian.add(TextSpan(text: teks.substring(mulai)));
    return Text.rich(
      TextSpan(children: bagian),
      maxLines: maksBaris,
      overflow: maksBaris == null ? null : TextOverflow.ellipsis,
      style: TextStyle(color: Colors.grey.shade800, height: 1.5, fontSize: 13),
    );
  }

  Widget _daftarAyat() {
    if (_ayat.isEmpty) return _kosong();
    final jumlahSurah = {for (final a in _ayat) a.surah}.length;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      itemCount: _ayat.length + 1,
      itemBuilder: (context, i) => i == 0
          ? _ringkasan('${_ayat.length} ayat ditemukan di $jumlahSurah surah')
          : _kartuAyat(_ayat[i - 1]),
    );
  }

  Widget _daftarMufrodat() {
    if (_mufrodat.isEmpty) return _kosong();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      itemCount: _mufrodat.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return _ringkasan(
            '${_mufrodat.length} bentuk kata • ketuk untuk melihat ayatnya',
          );
        }
        final m = _mufrodat[i - 1];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: _kartu,
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            child: ExpansionTile(
              key: ValueKey(m.arab),
              shape: const Border(),
              collapsedShape: const Border(),
              iconColor: _cokelat,
              collapsedIconColor: _cokelat,
              tilePadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ),
              title: Text(
                m.arab,
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontFamily: 'LPMQ',
                  fontSize: 26,
                  height: 1.8,
                  color: _hijau,
                ),
              ),
              subtitle: Row(
                children: [
                  Expanded(
                    child: Text(
                      m.arti.take(3).join(', '),
                      style: const TextStyle(color: _teks, fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: _emas.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${m.jumlah}×',
                      style: const TextStyle(
                        color: _cokelat,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              children: [
                // Kata yang sangat umum muncul ribuan kali; daftar di dalam
                // kartu ini dibatasi supaya tidak macet saat dibuka.
                for (final a in m.ayat.take(50)) ...[
                  Divider(height: 1, color: _hijau.withValues(alpha: 0.08)),
                  ListTile(
                    dense: true,
                    title: Text(
                      _judul(a),
                      style: const TextStyle(
                        color: _hijau,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: _sorot(a.arti, maksBaris: 2),
                    trailing: const Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: _cokelat,
                    ),
                    onTap: () => _buka(a),
                  ),
                ],
                if (m.ayat.length > 50)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      '+${m.ayat.length - 50} ayat lain',
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Pola bintang delapan yang samar di kepala layar.
class _PolaBintang extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final kuas = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: 0.06);
    const jarak = 56.0, sisi = 30.0;
    final persegi = Rect.fromCenter(
      center: Offset.zero,
      width: sisi,
      height: sisi,
    );
    for (var y = 0.0; y < size.height + jarak; y += jarak) {
      for (var x = 0.0; x < size.width + jarak; x += jarak) {
        canvas.save();
        canvas.translate(x, y);
        canvas.drawRect(persegi, kuas);
        canvas.rotate(0.785398);
        canvas.drawRect(persegi, kuas);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_PolaBintang lama) => false;
}
