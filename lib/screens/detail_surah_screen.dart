import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import '../config.dart';
import '../router/app_router.dart';
import '../services/murottal_service.dart';
import '../services/streak_service.dart';
import '../widgets/responsive_content.dart';

class DetailSurahScreen extends StatefulWidget {
  final int nomorSurah;
  final int? initialAyat;
  // --- [BARU] Buka langsung ke mode & posisi tertentu (dipakai widget
  // "Terakhir Dibaca" supaya bisa lanjut persis dari mode & halaman yang
  // terakhir ditandai, bukan selalu mulai dari mode terjemahan) ---
  final String? initialMode; // 'mushaf' atau null/'translation'
  final int? initialMushafPage;

  const DetailSurahScreen({
    super.key,
    required this.nomorSurah,
    this.initialAyat,
    this.initialMode,
    this.initialMushafPage,
  });

  @override
  State<DetailSurahScreen> createState() => _DetailSurahScreenState();
}

class _DetailSurahScreenState extends State<DetailSurahScreen> {
  Map<String, dynamic>? _surahData;
  bool _isLoading = true;

  // --- REMOTE CONTROL UNTUK SCROLL (MODE TERJEMAHAN) ---
  final ItemScrollController _itemScrollController = ItemScrollController();
  final ItemPositionsListener _itemPositionsListener =
      ItemPositionsListener.create();
  bool _hasScrolled = false;

  // --- [BARU] MAPPING AYAT -> NOMOR HALAMAN MUSHAF (buat surah ini saja) ---
  Map<int, int> _ayahToPageMap = {};

  /// Peta ayat->halaman untuk surah yang SEDANG diputar dari mode mushaf.
  ///
  /// Bisa berbeda dari [_ayahToPageMap]: di mode mushaf pembaca bisa menggeser
  /// jauh sampai masuk ke surah lain, sedangkan [_ayahToPageMap] tetap milik
  /// surah yang pertama kali dibuka.
  Map<int, int> _mapAyatHalamanMurottal = {};

  // --- PENCATATAN PROGRES UNTUK RUNTUTAN HARIAN ---
  // Mencatat berapa ayat / halaman yang TERLEWATI user hari ini. Batas
  // hariannya sendiri diatur di StreakService (10 ayat atau 1 halaman).
  final StreakService _streakService = StreakService();
  int? _ayatTerakhirDihitung;
  int? _halamanTerakhirDihitung;

  // --- VARIABEL KONTROL MODE MUSHAF / TERJEMAHAN ---
  bool _isMushafMode = false; // Default: False (Mode Terjemahan)

  // --- CONTROLLER HALAMAN MUSHAF (MODE BUKU FISIK) ---
  late PageController _pageController;
  int _currentPageIndex = 0;

  // --- [BARU] SERVICE & CACHE UNTUK MODE MUSHAF FONT QCF ---
  // Menembak proxy backend Insyira; client_secret tidak ada di aplikasi lagi.
  final MushafApi _mushafApi = MushafApi();
  final Map<int, MushafPageData> _pageDataCache = {};
  double _mushafFontSize = 30; // bisa diubah user lewat panel pengaturan

  // Database Pemetaan Halaman Awal untuk 114 Surah (Standar Mushaf Madinah)
  final List<int> _surahStartPage = [
    1,
    2,
    50,
    77,
    106,
    128,
    151,
    177,
    187,
    208,
    221,
    235,
    249,
    255,
    262,
    267,
    282,
    293,
    305,
    312,
    322,
    332,
    342,
    350,
    359,
    367,
    377,
    385,
    396,
    404,
    411,
    415,
    418,
    428,
    434,
    440,
    446,
    453,
    458,
    467,
    477,
    483,
    489,
    496,
    499,
    502,
    507,
    511,
    515,
    518,
    520,
    523,
    526,
    528,
    531,
    534,
    537,
    542,
    545,
    549,
    551,
    553,
    554,
    556,
    558,
    560,
    562,
    564,
    566,
    568,
    570,
    572,
    574,
    575,
    577,
    578,
    580,
    582,
    583,
    585,
    586,
    587,
    587,
    589,
    590,
    591,
    591,
    592,
    593,
    594,
    595,
    595,
    596,
    596,
    597,
    597,
    598,
    598,
    599,
    599,
    600,
    600,
    601,
    601,
    601,
    602,
    602,
    602,
    603,
    603,
    603,
    604,
    604,
    604,
  ];

  @override
  void initState() {
    super.initState();
    // Inisialisasi halaman buku: kalau dibuka lewat "Terakhir Dibaca" dalam
    // mode mushaf, langsung ke halaman itu. Kalau tidak, default ke halaman
    // awal Surah yang dipilih.
    _currentPageIndex = widget.initialMode == 'mushaf'
        ? (widget.initialMushafPage ?? _surahStartPage[widget.nomorSurah - 1]) -
              1
        : _surahStartPage[widget.nomorSurah - 1] - 1;
    _pageController = PageController(initialPage: _currentPageIndex);
    _isMushafMode = widget.initialMode == 'mushaf';

    // Progres baca dicatat untuk fitur runtutan harian.
    _itemPositionsListener.itemPositions.addListener(_catatProgresTerjemahan);

    // Layar ikut bergulir saat murottal berpindah ayat.
    MurottalService.instance.sedangDiputar.addListener(_ikutiAyatDiputar);

    _fetchDetailSurah();
    _loadAyahPageMapping();
  }

  /// Menggulir layar mengikuti ayat yang sedang dibunyikan.
  ///
  /// Hanya dilakukan kalau ayatnya memang BELUM terlihat. Kalau pembaca sudah
  /// melihatnya — atau sengaja menggulir sendiri — layar tidak dirampas.
  void _ikutiAyatDiputar() {
    final MurottalService murottal = MurottalService.instance;

    if (!murottal.berbunyi.value) return;

    final int? nomor = murottal.sedangDiputar.value;
    if (nomor == null) return;

    // --- Mode mushaf: yang berpindah adalah HALAMAN ---
    //
    // Di mode ini teksnya bukan per kartu ayat, jadi tidak ada yang bisa
    // digulir per ayat. Yang bisa dipastikan adalah halaman mana yang memuat
    // ayat tersebut — dan itu sudah cukup untuk mengikuti bacaan.
    //
    // Peta yang dipakai HARUS peta surah yang sedang diputar.
    if (_isMushafMode) {
      final int? halaman = _mapAyatHalamanMurottal[nomor];

      if (halaman == null || !_pageController.hasClients) return;

      final int tujuan = halaman - 1;
      final int? sekarang = _pageController.page?.round();

      if (sekarang == tujuan) return;

      _pageController.animateToPage(
        tujuan,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
      return;
    }

    // Mode terjemahan: hanya relevan untuk surah yang sedang terbuka.
    if (murottal.nomorSurah != widget.nomorSurah) return;

    final List<dynamic>? ayat = _surahData?['ayat'] as List<dynamic>?;

    if (ayat == null || ayat.isEmpty) return;
    if (!_itemScrollController.isAttached) return;

    final bool hasBismillah = widget.nomorSurah != 1 && widget.nomorSurah != 9;
    final int indeks = (nomor - 1) + (hasBismillah ? 2 : 1);

    final bool sudahTerlihat = _itemPositionsListener.itemPositions.value.any(
      (ItemPosition posisi) =>
          posisi.index == indeks &&
          posisi.itemLeadingEdge < 0.85 &&
          posisi.itemTrailingEdge > 0.15,
    );

    if (sudahTerlihat) return;

    _itemScrollController.scrollTo(
      index: indeks,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeInOut,
      alignment: 0.12,
    );
  }

  // =====================================================================
  // MUROTTAL (audio per ayat)
  // =====================================================================

  /// Menyalakan / menjeda murottal untuk surah yang sedang dibuka.
  ///
  /// Kalau yang sedang diputar surah lain, pemutaran dimulai dari ayat 1
  /// surah ini — bukan melanjutkan surah lain yang mungkin sudah tidak
  /// relevan dengan yang sedang dibaca.
  Future<void> _toggleMurottal() async {
    final MurottalService murottal = MurottalService.instance;

    // ===== MODE MUSHAF =====
    //
    // Yang menentukan adalah HALAMAN yang sedang terlihat, bukan surah yang
    // dulu dibuka. Halaman mushaf itu satu PageView berisi 604 halaman, jadi
    // pembaca bisa sudah berada di Al-Baqarah padahal halaman ini dibuka
    // untuk Al-Fatihah. Kalau tetap memakai surah awal, audio akan kembali
    // ke Al-Fatihah dan halaman ikut terlempar ke sana.
    if (_isMushafMode) {
      final int halaman = _currentPageIndex + 1;
      final MushafPageData? data = _pageDataCache[halaman];

      final int surahTujuan = data?.primaryChapterNumber ?? widget.nomorSurah;
      final int ayatTujuan = data?.primaryFirstAyahNumber ?? 1;

      if (murottal.aktif && murottal.nomorSurah == surahTujuan) {
        // Jeda hanya dilanjutkan kalau ayat yang tadi berbunyi MEMANG berada
        // di halaman yang sekarang terlihat.
        //
        // Tanpa pemeriksaan ini, orang yang menjeda di halaman 5 lalu bergeser
        // ke halaman 7 tetap mendengar lanjutan dari halaman 5 — padahal yang
        // dia lihat halaman 7. Persis itu yang membuat audio terasa "nyangkut
        // di halaman awal".
        final int? ayatAktif = murottal.sedangDiputar.value;
        final int? halamanAyatAktif = ayatAktif == null
            ? null
            : _mapAyatHalamanMurottal[ayatAktif];

        final bool masihDiHalamanIni =
            halamanAyatAktif != null && halamanAyatAktif == halaman;

        if (masihDiHalamanIni) {
          if (murottal.berbunyi.value) {
            await murottal.jeda();
          } else {
            await murottal.lanjutkan();
          }
          return;
        }
      }

      final List<dynamic>? daftar = await _ambilAyatUntukMurottal(surahTujuan);
      if (daftar == null || daftar.isEmpty) return;

      // Peta halaman harus milik surah TUJUAN, bukan surah yang dulu dibuka.
      _mapAyatHalamanMurottal = surahTujuan == widget.nomorSurah
          ? _ayahToPageMap
          : await _ambilPetaAyatHalaman(surahTujuan);

      await murottal.mulai(
        nomorSurah: surahTujuan,
        daftarAyat: daftar,
        nomorAyat: ayatTujuan,
      );
      return;
    }

    // ===== MODE TERJEMAHAN =====
    if (murottal.aktif && murottal.nomorSurah == widget.nomorSurah) {
      if (murottal.berbunyi.value) {
        await murottal.jeda();
      } else {
        await murottal.lanjutkan();
      }
      return;
    }

    final List<dynamic>? daftar = _surahData?['ayat'] as List<dynamic>?;
    if (daftar == null || daftar.isEmpty) return;

    await murottal.mulai(nomorSurah: widget.nomorSurah, daftarAyat: daftar);
  }

  /// Mengambil daftar ayat sebuah surah untuk murottal.
  ///
  /// Kalau yang diminta surah yang sedang terbuka, datanya sudah dipegang
  /// halaman ini. Kalau bukan (mode mushaf bisa digeser ke surah lain),
  /// datanya diambil dari API yang sama dengan yang dipakai halaman ini.
  Future<List<dynamic>?> _ambilAyatUntukMurottal(int nomorSurah) async {
    if (nomorSurah == widget.nomorSurah && _surahData != null) {
      return _surahData!['ayat'] as List<dynamic>?;
    }

    try {
      final http.Response jawaban = await http
          .get(Uri.parse('https://equran.id/api/v2/surat/$nomorSurah'))
          .timeout(const Duration(seconds: 20));

      if (jawaban.statusCode != 200) return null;

      final dynamic badan = json.decode(jawaban.body);
      final dynamic ayat = badan?['data']?['ayat'];

      return ayat is List ? ayat : null;
    } catch (e) {
      debugPrint('Gagal mengambil ayat surah $nomorSurah: $e');
      return null;
    }
  }

  /// Peta ayat -> halaman untuk surah tertentu. Gagal berarti peta kosong;
  /// murottal tetap jalan, hanya halaman tidak ikut berpindah.
  Future<Map<int, int>> _ambilPetaAyatHalaman(int nomorSurah) async {
    try {
      return await _mushafApi.fetchAyahPageMap(nomorSurah);
    } catch (e) {
      debugPrint('Gagal mengambil peta halaman surah $nomorSurah: $e');
      return <int, int>{};
    }
  }

  /// Tombol putar/jeda di AppBar.
  Widget _buildTombolMurottal() {
    final MurottalService murottal = MurottalService.instance;

    return ValueListenableBuilder<int?>(
      valueListenable: murottal.sedangDiputar,
      builder: (BuildContext context, int? ayatAktif, Widget? _) {
        return ValueListenableBuilder<bool>(
          valueListenable: murottal.berbunyi,
          builder: (BuildContext context, bool bunyi, Widget? __) {
            final bool surahIni =
                murottal.aktif && murottal.nomorSurah == widget.nomorSurah;

            return IconButton(
              tooltip: surahIni && bunyi ? 'Jeda murottal' : 'Putar murottal',
              icon: Icon(
                surahIni && bunyi
                    ? Icons.pause_circle_filled_rounded
                    : Icons.play_circle_filled_rounded,
                color: const Color(0xFF003527),
              ),
              onPressed: _surahData == null ? null : _toggleMurottal,
            );
          },
        );
      },
    );
  }

  /// Tombol kecil di tiap ayat: putar mulai ayat ini.
  Widget _buildTombolPutarAyat(Map<String, dynamic> ayat) {
    final MurottalService murottal = MurottalService.instance;
    final int nomor = (ayat['nomorAyat'] as num?)?.toInt() ?? 0;

    return ValueListenableBuilder<int?>(
      valueListenable: murottal.sedangDiputar,
      builder: (BuildContext context, int? diputar, Widget? _) {
        final bool sedangIni =
            diputar == nomor && murottal.nomorSurah == widget.nomorSurah;

        return IconButton(
          tooltip: sedangIni ? 'Hentikan murottal' : 'Putar ayat ini',
          icon: Icon(
            sedangIni ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded,
            color: sedangIni
                ? const Color(0xFF904D00)
                : const Color(0xFF6B7280),
          ),
          onPressed: () async {
            if (sedangIni) {
              await murottal.berhenti();
              return;
            }

            final List<dynamic>? daftar = _surahData?['ayat'] as List<dynamic>?;
            if (daftar == null || daftar.isEmpty) return;

            await murottal.mulai(
              nomorSurah: widget.nomorSurah,
              daftarAyat: daftar,
              nomorAyat: nomor,
            );
          },
        );
      },
    );
  }

  @override
  void dispose() {
    _itemPositionsListener.itemPositions.removeListener(
      _catatProgresTerjemahan,
    );
    MurottalService.instance.sedangDiputar.removeListener(_ikutiAyatDiputar);
    _pageController.dispose();

    // Audio tidak boleh terus berbunyi setelah halaman ditinggalkan: tanpa
    // ini, murottal jalan terus tanpa satu pun tombol untuk menghentikannya.
    MurottalService.instance.berhenti();

    super.dispose();
  }

  // =====================================================================
  // PENCATATAN PROGRES BACA (untuk runtutan harian)
  // =====================================================================
  /// Mencatat ayat baru yang TERLEWATI saat membaca mode terjemahan.
  ///
  /// Yang dihitung hanya pergerakan MAJU, dan hanya ayat yang belum pernah
  /// dihitung — jadi scroll naik-turun tidak menambah progres berkali-kali.
  ///
  /// Posisi pertama setelah daftar tampil hanya dipakai sebagai titik awal:
  /// sekadar membuka halaman tidak boleh dianggap "sudah membaca".
  void _catatProgresTerjemahan() {
    if (_isMushafMode) return;

    final int? ayat = _getCurrentlyVisibleAyahNumber();
    if (ayat == null) return;

    final int? terakhir = _ayatTerakhirDihitung;
    if (terakhir == null) {
      _ayatTerakhirDihitung = ayat;
      return;
    }

    if (ayat <= terakhir) return;

    _ayatTerakhirDihitung = ayat;
    _streakService.tambahAyatDibaca(ayat - terakhir);
  }

  /// Mencatat halaman mushaf yang baru dibuka.
  ///
  /// Halaman pertama yang tampil (termasuk saat baru masuk mode mushaf)
  /// hanya jadi titik awal. Setelah itu, tiap halaman yang dibuka ke depan
  /// dihitung sebagai halaman yang dibaca.
  void _catatProgresHalaman(int halaman) {
    final int? terakhir = _halamanTerakhirDihitung;

    if (terakhir == null) {
      _halamanTerakhirDihitung = halaman;
      return;
    }

    if (halaman <= terakhir) return;

    _halamanTerakhirDihitung = halaman;
    _streakService.tambahHalamanDibaca(halaman - terakhir);
  }

  // --- FUNGSI MELUNCUR KE AYAT YANG DITANDAI (KHUSUS TERJEMAHAN) ---
  void _jumpToBookmarkedAyah() {
    if (widget.initialAyat == null) return;
    final bool hasBismillah = widget.nomorSurah != 1 && widget.nomorSurah != 9;
    final int headerCount = hasBismillah ? 2 : 1;

    if (_itemScrollController.isAttached) {
      _itemScrollController.scrollTo(
        index: (widget.initialAyat! - 1) + headerCount,
        duration: const Duration(milliseconds: 800),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  Future<void> _fetchDetailSurah() async {
    try {
      final response = await http
          .get(Uri.parse('https://equran.id/api/v2/surat/${widget.nomorSurah}'))
          .timeout(AppConfig.requestTimeout);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        setState(() {
          _surahData = data['data'];
          _isLoading = false;
        });
      } else {
        throw Exception('Gagal memuat detail surah');
      }
    } catch (e) {
      setState(() => _isLoading = false);
      debugPrint("Error: $e");
    }
  }

  // --- [BARU] Ambil mapping "ayat ke berapa -> ada di halaman mushaf berapa"
  // buat surah ini. Dipakai supaya pas pindah ke mode mushaf, langsung
  // lompat ke halaman yang sesuai posisi baca terakhir (bukan dari awal surah).
  Future<void> _loadAyahPageMapping() async {
    try {
      final map = await _mushafApi.fetchAyahPageMap(widget.nomorSurah);
      if (!mounted) return;
      setState(() {
        _ayahToPageMap = map;
        // Peta yang sama dipakai murottal di mode mushaf. Diisi sejak awal
        // supaya pengecekan "ayat ini ada di halaman mana" tidak kosong saat
        // pemutaran pertama kali ditekan.
        _mapAyatHalamanMurottal = map;
      });
    } catch (e) {
      debugPrint('Gagal memuat mapping ayat-halaman: $e');
      // Gagal diam-diam gapapa — nanti fallback ke halaman awal surah.
    }
  }

  // --- [BARU] Deteksi nomor ayat yang lagi paling atas/kelihatan di layar
  // waktu user membaca mode terjemahan.
  int? _getCurrentlyVisibleAyahNumber() {
    if (_surahData == null) return null;
    final positions = _itemPositionsListener.itemPositions.value;
    if (positions.isEmpty) return null;

    final hasBismillah = widget.nomorSurah != 1 && widget.nomorSurah != 9;
    final headerCount = hasBismillah ? 2 : 1;

    final visible =
        positions
            .where((p) => p.itemTrailingEdge > 0 && p.itemLeadingEdge < 1)
            .toList()
          ..sort((a, b) => a.itemLeadingEdge.compareTo(b.itemLeadingEdge));
    if (visible.isEmpty) return null;

    final ayatList = _surahData!['ayat'] as List<dynamic>;
    final ayahIndex = visible.first.index - headerCount;
    if (ayahIndex < 0 || ayahIndex >= ayatList.length) return null;

    return ayatList[ayahIndex]['nomorAyat'] as int;
  }

  // --- [BARU] Pindah ke mode mushaf, otomatis lompat ke halaman yang
  // sesuai dengan ayat terakhir yang lagi dibaca di mode terjemahan.
  void _switchToMushafMode() {
    final currentAyah = _getCurrentlyVisibleAyahNumber();
    int targetPage = _surahStartPage[widget.nomorSurah - 1]; // fallback

    if (currentAyah != null && _ayahToPageMap.containsKey(currentAyah)) {
      targetPage = _ayahToPageMap[currentAyah]!;
    }

    setState(() {
      _isMushafMode = true;
      _currentPageIndex = targetPage - 1;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pageController.hasClients) {
        _pageController.jumpToPage(_currentPageIndex);
      }
    });
  }

  // --- FUNGSI SIMPAN BOOKMARK (TERAKHIR DIBACA) ---
  // --- [BARU] Nama surah yang SEBENARNYA tampil di halaman mushaf yang
  // lagi dibuka (bisa beda dari surah yang pertama kali dibuka, karena user
  // bisa swipe jauh). Fallback ke nama surah awal kalau data belum ke-load.
  String get _currentMushafSurahName {
    final chapter = _pageDataCache[_currentPageIndex + 1]?.primaryChapterNumber;
    if (chapter != null && chapter >= 1 && chapter <= 114) {
      return kSurahLatinNames[chapter - 1];
    }
    return _surahData != null ? _surahData!['namaLatin'] : '';
  }

  Future<void> _saveBookmark(int nomorAyat) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_read_mode', 'translation');
      await prefs.setInt('last_surah_number', widget.nomorSurah);
      await prefs.setString('last_surah_name', _surahData!['namaLatin']);
      await prefs.setInt('last_ayat', nomorAyat);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.bookmark_added, color: Colors.white, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '🔖 Ditandai: ${_surahData!['namaLatin']} Ayat $nomorAyat',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xFF003527),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.only(
            bottom: MediaQuery.of(context).size.height - 200,
            left: 20,
            right: 20,
          ),
          duration: const Duration(seconds: 2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.error_outline, color: Colors.white, size: 20),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Gagal menandai ayat, coba lagi.',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: Colors.red.shade800,
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.only(
            bottom: MediaQuery.of(context).size.height - 200,
            left: 20,
            right: 20,
          ),
          duration: const Duration(seconds: 2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      );
    }
  }

  // --- FUNGSI PINDAH HALAMAN SURAH ---
  void _goToSurah(int nomor) {
    if (nomor >= 1 && nomor <= 114) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.hourglass_top, color: Colors.white, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Memuat Surah ke-$nomor...',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xFF003527),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.only(
            bottom: MediaQuery.of(context).size.height - 200,
            left: 20,
            right: 20,
          ),
          duration: const Duration(milliseconds: 800),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      );

      // `pushReplacement` menjaga riwayat tetap satu halaman, jadi berpindah
      // surah berkali-kali tidak menumpuk banyak halaman di tombol Back.
      context.pushReplacement(AppRoutes.surahDetail(nomorSurah: nomor));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _isMushafMode ? Colors.white : const Color(0xFFF8F9FA),

      // --- APPBAR (DISEMBUNYIKAN SAAT MODE MUSHAF) ---
      appBar: _isMushafMode
          ? null
          : AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              leading: IconButton(
                icon: const Icon(
                  Icons.arrow_back_ios,
                  color: Color(0xFF003527),
                  size: 20,
                ),
                // Kalau halaman dibuka langsung dari URL, tidak ada
                // halaman sebelumnya — jadi diarahkan ke Home.
                onPressed: () => popOrHome(context),
              ),
              title: Text(
                _surahData != null ? _surahData!['namaLatin'] : 'Memuat...',
                style: const TextStyle(
                  color: Color(0xFF003527),
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                ),
              ),
              centerTitle: true,
              actions: [
                _buildTombolMurottal(),
                IconButton(
                  tooltip: 'Ganti Mode Baca',
                  icon: const Icon(
                    Icons.menu_book_rounded,
                    color: Color(0xFF003527),
                  ),
                  onPressed: _switchToMushafMode,
                ),
              ],
            ),

      // --- BODY UTAMA ---
      body: SafeArea(
        child: _isMushafMode
            ? _buildMushafView() // Panggil Tampilan Mushaf Halaman (Font QCF)
            : GestureDetector(
                // SWIPE SURAH HANYA AKTIF DI MODE TERJEMAHAN
                onHorizontalDragEnd: (details) {
                  int sensitivity = 300;
                  if (details.primaryVelocity! > sensitivity) {
                    _goToSurah(widget.nomorSurah - 1);
                  } else if (details.primaryVelocity! < -sensitivity) {
                    _goToSurah(widget.nomorSurah + 1);
                  }
                },
                child: Container(
                  color: Colors.transparent,
                  width: double.infinity,
                  height: double.infinity,
                  child: _isLoading
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: Color(0xFF003527),
                          ),
                        )
                      : _surahData == null
                      ? const Center(child: Text('Gagal memuat data.'))
                      : ResponsiveContent(child: _buildTranslationView()),
                ),
              ),
      ),

      // --- TOMBOL KAPSUL (LOMPAT AYAT) HANYA DI MODE TERJEMAHAN ---
      floatingActionButton: (widget.initialAyat != null && !_isMushafMode)
          ? FloatingActionButton.extended(
              onPressed: _jumpToBookmarkedAyah,
              backgroundColor: const Color(0xFF003527),
              elevation: 4,
              icon: const Icon(
                Icons.bookmark,
                color: Color(0xFF95D3BA),
                size: 18,
              ),
              label: Text(
                'Ke Ayat ${widget.initialAyat}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            )
          : null,

      // --- BAR NAVIGASI BAWAH (Hanya di mode terjemahan) ---
      bottomNavigationBar: (!_isLoading && _surahData != null && !_isMushafMode)
          ? _buildStickyNavigationBar()
          : null,
    );
  }

  // ==========================================
  // TAMPILAN 1: MODE TERJEMAHAN (TIDAK ADA YANG DIUBAH)
  // ==========================================
  Widget _buildTranslationView() {
    final List<dynamic> ayatList = _surahData!['ayat'];
    final bool hasBismillah = widget.nomorSurah != 1 && widget.nomorSurah != 9;
    final int headerCount = hasBismillah ? 2 : 1;

    if (widget.initialAyat != null && !_hasScrolled) {
      _hasScrolled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future.delayed(const Duration(milliseconds: 500), () {
          if (_itemScrollController.isAttached) {
            _itemScrollController.scrollTo(
              index: (widget.initialAyat! - 1) + headerCount,
              duration: const Duration(seconds: 1),
              curve: Curves.easeInOutCubic,
            );
          }
        });
      });
    }

    return ScrollablePositionedList.builder(
      itemScrollController: _itemScrollController,
      itemPositionsListener: _itemPositionsListener,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      itemCount: headerCount + ayatList.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: _buildHeaderCard(),
          );
        }

        if (hasBismillah && index == 1) {
          return const Padding(
            padding: EdgeInsets.only(bottom: 30),
            child: Text(
              "بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ",
              style: TextStyle(
                fontSize: 28,
                color: Color(0xFF003527),
                fontFamily: 'LPMQ',
              ),
              textAlign: TextAlign.center,
            ),
          );
        }

        if (index == headerCount + ayatList.length) {
          return const SizedBox(height: 100);
        }

        final ayatIndex = index - headerCount;
        final ayat = ayatList[ayatIndex];

        return Container(
          margin: const EdgeInsets.only(bottom: 20),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade200),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.02),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // Nomor ayat ikut berubah warna saat ayat ini sedang
                      // diputar — penanda paling jelas tanpa menambah tombol
                      // besar di tengah bacaan.
                      ValueListenableBuilder<int?>(
                        valueListenable: MurottalService.instance.sedangDiputar,
                        builder:
                            (BuildContext context, int? diputar, Widget? _) {
                              final bool sedangIni =
                                  diputar == ayat['nomorAyat'] &&
                                  MurottalService.instance.nomorSurah ==
                                      widget.nomorSurah;

                              return Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: sedangIni
                                      ? const Color(0xFFFDEBD3)
                                      : const Color(0xFFF3F4F5),
                                  borderRadius: BorderRadius.circular(8),
                                  border: sedangIni
                                      ? Border.all(
                                          color: const Color(0xFF904D00),
                                          width: 1.5,
                                        )
                                      : null,
                                ),
                                child: Center(
                                  child: Text(
                                    ayat['nomorAyat'].toString(),
                                    style: TextStyle(
                                      color: sedangIni
                                          ? const Color(0xFF904D00)
                                          : const Color(0xFF003527),
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              );
                            },
                      ),
                      Positioned(
                        top: -4,
                        left: -4,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Color(0xFF904D00),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildTombolPutarAyat(
                        Map<String, dynamic>.from(ayat as Map),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.bookmark_add_outlined,
                          color: Color(0xFF904D00),
                        ),
                        tooltip: 'Tandai Terakhir Dibaca',
                        onPressed: () => _saveBookmark(ayat['nomorAyat']),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                ayat['teksArab'],
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 28,
                  color: Color(0xFF191C1D),
                  fontFamily: 'LPMQ',
                  height: 2.0,
                ),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.only(left: 16, top: 4, bottom: 4),
                decoration: const BoxDecoration(
                  border: Border(
                    left: BorderSide(color: Color(0xFF904D00), width: 3),
                  ),
                ),
                child: Text(
                  ayat['teksIndonesia'],
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey.shade700,
                    fontStyle: FontStyle.italic,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeaderCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFF2B6954),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF003527).withOpacity(0.2),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          const Text(
            'Baca Al-Quran',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 12,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _surahData!['namaLatin'],
            style: const TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _surahData!['arti'].toString().toUpperCase(),
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 2,
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Divider(
              color: Colors.white30,
              thickness: 1,
              endIndent: 40,
              indent: 40,
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.location_on, color: Colors.white, size: 16),
              const SizedBox(width: 4),
              Text(
                _surahData!['tempatTurun'],
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 20),
              const Icon(Icons.menu_book, color: Colors.white, size: 16),
              const SizedBox(width: 4),
              Text(
                '${_surahData!['jumlahAyat']} Ayat',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStickyNavigationBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  side: BorderSide(
                    color: widget.nomorSurah > 1
                        ? Colors.grey.shade400
                        : Colors.grey.shade200,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  backgroundColor: Colors.white,
                ),
                onPressed: widget.nomorSurah > 1
                    ? () => _goToSurah(widget.nomorSurah - 1)
                    : null,
                icon: const Icon(Icons.navigate_before, size: 20),
                label: const Text(
                  'Sebelumnya',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            const SizedBox(width: 15),
            Expanded(
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  backgroundColor: const Color(0xFF003527),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: widget.nomorSurah < 114
                    ? () => _goToSurah(widget.nomorSurah + 1)
                    : null,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const [
                    Text(
                      'Selanjutnya',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(width: 4),
                    Icon(Icons.navigate_next, size: 20),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // TAMPILAN 2: MODE MUSHAF — [DIUPGRADE] SEKARANG PAKAI FONT QCF
  // Bukan lagi gambar network (yang sumbernya 404 / tidak valid).
  // Layout per-baris di-generate dari data resmi Quran Foundation API,
  // dirender pakai font khusus per halaman supaya hasilnya identik
  // dengan mushaf cetak (Madani Mushaf, 604 halaman).
  // ==========================================

  // Cache di memori supaya pindah halaman bolak-balik tidak fetch ulang.
  Future<MushafPageData> _loadMushafPage(int pageNumber) async {
    if (_pageDataCache.containsKey(pageNumber)) {
      return _pageDataCache[pageNumber]!;
    }
    // Font & data diambil paralel biar lebih cepat.
    final results = await Future.wait([
      QcfFontLoader.ensureLoaded(pageNumber),
      _mushafApi.fetchPageWords(pageNumber),
    ]);
    final words = results[1] as List<MushafWord>;
    final pageData = MushafPageData.fromWords(pageNumber, words);
    _pageDataCache[pageNumber] = pageData;

    // Refresh top bar (nama surah) begitu data halaman yang lagi AKTIF
    // dibuka ini selesai di-fetch — biar nama surahnya langsung akurat,
    // bukan nunggu trigger rebuild lain.
    if (mounted && pageNumber == _currentPageIndex + 1) {
      setState(() {});
    }

    return pageData;
  }

  // --- [BARU] Simpan halaman mushaf yang ditandai user ---
  Future<void> _saveMushafBookmark(int pageNumber) async {
    try {
      // Ambil surah yang SEBENARNYA tampil di halaman ini (bisa beda dari
      // widget.nomorSurah kalau user udah swipe jauh ke surah lain).
      final actualChapter =
          _pageDataCache[pageNumber]?.primaryChapterNumber ?? widget.nomorSurah;
      final actualChapterName = (actualChapter >= 1 && actualChapter <= 114)
          ? kSurahLatinNames[actualChapter - 1]
          : (_surahData?['namaLatin'] ?? '');

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_read_mode', 'mushaf');
      await prefs.setInt('last_mushaf_page', pageNumber);
      await prefs.setInt('last_surah_number', actualChapter);
      await prefs.setString('last_surah_name', actualChapterName);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.bookmark_added, color: Colors.white, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '🔖 Halaman $pageNumber ditandai',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xFF003527),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.only(
            bottom: MediaQuery.of(context).size.height - 100,
            left: 20,
            right: 20,
          ),
          duration: const Duration(seconds: 2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.error_outline, color: Colors.white, size: 20),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Gagal menandai halaman, coba lagi.',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: Colors.red.shade800,
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.only(
            bottom: MediaQuery.of(context).size.height - 100,
            left: 20,
            right: 20,
          ),
          duration: const Duration(seconds: 2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      );
    }
  }

  // --- [BARU] Panel buat atur ukuran teks (lingkaran kecil di layar) ---
  void _showMushafFontSizeSheet() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 20),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const Text(
                    'Ukuran Teks',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Color(0xFF003527),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Text('A', style: TextStyle(fontSize: 14)),
                      Expanded(
                        child: Slider(
                          value: _mushafFontSize,
                          // ✅ min diturunkan supaya user bisa mengecilkan lebih jauh
                          min: 10,
                          max: 44,
                          activeColor: const Color(0xFF003527),
                          onChanged: (value) {
                            setSheetState(() {});
                            setState(() => _mushafFontSize = value);
                          },
                        ),
                      ),
                      const Text('A', style: TextStyle(fontSize: 28)),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // --- [BARU] Hitung ukuran font PALING PAS buat 1 halaman, biar semua
  // baris mushaf pasti muat dalam 1 baris (tidak ke-wrap otomatis oleh
  // Flutter, yang bikin ayat keliatan "kepotong" jadi 2 baris visual).
  //
  // PERBAIKAN: ukur lebar baris terpanjang pada ukuran REFERENSI (30pt),
  // bukan pada desiredFontSize. Kalau diukur pada desiredFontSize,
  // rasio (maxWidth / widest) akan selalu menormalkan ke maxWidth,
  // sehingga slider user tidak akan pernah terasa efeknya.
  double _computeFitFontSize({
    required List<String> lineTexts,
    required String fontFamily,
    required double maxWidth,
    required double desiredFontSize,
  }) {
    if (lineTexts.isEmpty || maxWidth <= 0) return desiredFontSize;

    const double referenceSize = 30.0;
    double widest = 0;
    for (final text in lineTexts) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(fontFamily: fontFamily, fontSize: referenceSize),
        ),
        textDirection: TextDirection.rtl,
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
    }

    if (widest == 0) return desiredFontSize;

    // Ukuran font MAKSIMUM yang masih muat untuk baris terpanjang
    // di halaman ini. Nilai ini FIXED per halaman, tidak terpengaruh
    // oleh slider user.
    final maxFitSize = (maxWidth / widest) * referenceSize * 0.98;

    // Hormati pilihan user, tapi cap di maxFitSize supaya baris
    // terpanjang tetap satu baris & layout mushaf tidak rusak.
    if (desiredFontSize <= maxFitSize) return desiredFontSize;
    return maxFitSize;
  }

  // --- [BARU] Render satu item halaman: bisa berupa header nama surah,
  // basmalah dekoratif, atau baris ayat sungguhan (font QCF).
  Widget _buildMushafItem(
    MushafPageItem item,
    String fontFamily,
    double fittedFontSize,
  ) {
    if (item is SurahHeaderItem) {
      final name = (item.chapterNumber >= 1 && item.chapterNumber <= 114)
          ? kSurahArabicNames[item.chapterNumber - 1]
          : '';
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 6, bottom: 2),
        padding: const EdgeInsets.symmetric(vertical: 2),
        decoration: BoxDecoration(
          color: const Color(0xFF003527).withOpacity(0.05),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFF003527).withOpacity(0.15)),
        ),
        child: Text(
          'سورة $name',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'LPMQ',
            fontSize: 18,
            color: Color(0xFF003527),
          ),
        ),
      );
    }

    if (item is BasmalahItem) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 2),
        child: Text(
          'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'LPMQ',
            fontSize: 20,
            color: Color(0xFF003527),
          ),
        ),
      );
    }

    final line = (item as MushafLineItem).line;
    return SizedBox(
      width: double.infinity,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          line.renderedText,
          textAlign: TextAlign.justify,
          textDirection: TextDirection.rtl,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: fittedFontSize,
            color: const Color(0xFF191C1D),
            height: 1.7,
          ),
        ),
      ),
    );
  }

  Widget _buildPageNumberPill(int pageNumber) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF003527).withOpacity(0.05),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFF003527).withOpacity(0.1)),
        ),
        child: Text(
          'Halaman $pageNumber',
          style: const TextStyle(
            color: Color(0xFF003527),
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildMushafView() {
    return Stack(
      children: [
        // 1. AREA BACA — SATU HALAMAN MUSHAF PER LAYAR, TEKS FONT QCF,
        //    dibungkus tampilan kartu ala mushaf (border tipis + shadow lembut)
        Directionality(
          textDirection: TextDirection.rtl,
          child: PageView.builder(
            controller: _pageController,
            // ✅ FIX: 'reverse: true' DIHAPUS.
            // Sekarang swipe ke KIRI = halaman berikutnya (sesuai arah
            // baca mushaf Arab: dari kanan ke kiri).
            itemCount: 604,
            onPageChanged: (index) {
              setState(() {
                _currentPageIndex = index;
              });
              // Dicatat untuk runtutan harian (target: 1 halaman).
              _catatProgresHalaman(index + 1);
            },
            itemBuilder: (context, index) {
              final pageNumber = index + 1;

              return Container(
                margin: const EdgeInsets.fromLTRB(16, 72, 16, 84),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 20,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDFBF7),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFF003527).withOpacity(0.08),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF003527).withOpacity(0.06),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: FutureBuilder<MushafPageData>(
                  future: _loadMushafPage(pageNumber),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: CircularProgressIndicator(
                          color: Color(0xFF003527),
                        ),
                      );
                    }

                    if (snapshot.hasError) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.wifi_off_rounded,
                                color: Color(0xFF904D00),
                                size: 32,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Gagal memuat halaman $pageNumber.\n${snapshot.error}',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.grey.shade700),
                              ),
                              const SizedBox(height: 12),
                              TextButton(
                                onPressed: () => setState(() {
                                  _pageDataCache.remove(pageNumber);
                                }),
                                child: const Text('Coba Lagi'),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final page = snapshot.data!;
                    final fontFamily =
                        'QCF_P${pageNumber.toString().padLeft(3, '0')}';
                    final lineTextsOnly = page.items
                        .whereType<MushafLineItem>()
                        .map((e) => e.line.renderedText)
                        .toList();

                    return LayoutBuilder(
                      builder: (context, constraints) {
                        final fittedFontSize = _computeFitFontSize(
                          lineTexts: lineTextsOnly,
                          fontFamily: fontFamily,
                          maxWidth: constraints.maxWidth,
                          desiredFontSize: _mushafFontSize,
                        );

                        return Column(
                          children: [
                            Expanded(
                              child: IsiHalamanMushaf(
                                children: page.items
                                    .map(
                                      (item) => _buildMushafItem(
                                        item,
                                        fontFamily,
                                        fittedFontSize,
                                      ),
                                    )
                                    .toList(),
                              ),
                            ),
                            const SizedBox(height: 12),
                            _buildPageNumberPill(pageNumber),
                          ],
                        );
                      },
                    );
                  },
                ),
              );
            },
          ),
        ),

        // 2. TOP BAR — menu balik ke mode terjemahan + tombol tandai halaman
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.96),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.arrow_back_ios_new,
                      color: Color(0xFF003527),
                      size: 18,
                    ),
                    tooltip: 'Kembali ke Mode Terjemahan',
                    onPressed: () {
                      setState(() {
                        _isMushafMode = false;
                      });
                    },
                  ),
                  Expanded(
                    child: Text(
                      _currentMushafSurahName,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF003527),
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  // Tombol murottal juga di sini: mode mushaf tidak memakai
                  // AppBar, jadi tombol di AppBar tadi tidak akan terlihat.
                  _buildTombolMurottal(),
                  IconButton(
                    icon: const Icon(
                      Icons.bookmark_add_outlined,
                      color: Color(0xFF904D00),
                    ),
                    tooltip: 'Tandai Halaman Ini',
                    onPressed: () => _saveMushafBookmark(_currentPageIndex + 1),
                  ),
                ],
              ),
            ),
          ),
        ),

        // 3. FAB BULAT KECIL — atur ukuran teks (ramah untuk lansia)
        Positioned(
          right: 16,
          bottom: 92,
          child: FloatingActionButton(
            heroTag: 'mushaf_font_size_fab',
            mini: true,
            backgroundColor: const Color(0xFF003527),
            onPressed: _showMushafFontSizeSheet,
            child: const Icon(Icons.text_fields, color: Colors.white, size: 20),
          ),
        ),

        // 4. BOTTOM BAR — navigasi halaman sebelumnya/selanjutnya
        Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            height: 64,
            decoration: const BoxDecoration(color: Color(0xFF538C61)),
            child: SafeArea(
              top: false,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.chevron_left,
                      color: Colors.white,
                      size: 26,
                    ),
                    tooltip: 'Halaman Sebelumnya',
                    onPressed: _currentPageIndex > 0
                        ? () => _pageController.previousPage(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOut,
                          )
                        : null,
                  ),
                  Text(
                    "Halaman ${_currentPageIndex + 1}",
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      letterSpacing: 1,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.chevron_right,
                      color: Colors.white,
                      size: 26,
                    ),
                    tooltip: 'Halaman Selanjutnya',
                    onPressed: _currentPageIndex < 603
                        ? () => _pageController.nextPage(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOut,
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ==================================================================
// [BARU] KELAS PENDUKUNG MODE MUSHAF FONT QCF
// Sengaja ditaruh di file yang sama (bukan file terpisah) sesuai
// permintaan — supaya tetap satu file yang bisa langsung dipakai.
// ==================================================================

/// Satu kata dalam halaman mushaf, sesuai struktur data dari
/// Quran Foundation Content API (word_fields=code_v2,line_number,page_number).
class MushafWord {
  final int pageNumber;
  final int lineNumber;
  final String verseKey;
  final int position;
  final String codeV2; // glyph khusus untuk font QCF v2 di halaman ini

  MushafWord({
    required this.pageNumber,
    required this.lineNumber,
    required this.verseKey,
    required this.position,
    required this.codeV2,
  });

  factory MushafWord.fromJson(Map<String, dynamic> json) {
    return MushafWord(
      pageNumber: json['page_number'] as int,
      lineNumber: json['line_number'] as int,
      verseKey: json['verse_key'] as String? ?? '',
      position: json['position'] as int? ?? 0,
      codeV2: json['code_v2'] as String? ?? '',
    );
  }

  /// Nomor surah dari verse_key (format "surah:ayat"), contoh "67:1" -> 67.
  int get chapterNumber {
    final parts = verseKey.split(':');
    return parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
  }

  /// Nomor ayat dari verse_key, contoh "67:1" -> 1.
  int get ayahNumber {
    final parts = verseKey.split(':');
    return parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  }
}

/// Satu baris = kumpulan MushafWord dengan line_number sama, sudah terurut.
class MushafLine {
  final int lineNumber;
  final List<MushafWord> words;

  MushafLine({required this.lineNumber, required this.words});

  /// Gabungkan semua glyph kata jadi satu string supaya bisa dirender
  /// dengan SATU Text widget + TextAlign.justify (mirip mushaf cetak).
  String get renderedText => words.map((w) => w.codeV2).join();
}

/// Item yang dirender di halaman mushaf — bisa baris ayat sungguhan,
/// header nama surah, atau basmalah dekoratif (muncul otomatis kalau
/// halaman ini memuat awal sebuah surah baru).
abstract class MushafPageItem {}

class MushafLineItem extends MushafPageItem {
  final MushafLine line;
  MushafLineItem(this.line);
}

class SurahHeaderItem extends MushafPageItem {
  final int chapterNumber;
  SurahHeaderItem(this.chapterNumber);
}

class BasmalahItem extends MushafPageItem {}

/// Satu halaman penuh mushaf, dikelompokkan per baris dari daftar kata,
/// plus disisipi header nama surah + basmalah otomatis kalau ada surah
/// baru yang mulai di halaman ini.
class MushafPageData {
  final int pageNumber;
  final List<MushafPageItem> items;

  MushafPageData({required this.pageNumber, required this.items});

  /// Nomor surah utama yang tampil di halaman ini (diambil dari kata
  /// pertama baris pertama). Dipakai buat nampilin nama surah yang BENAR
  /// di top bar & bookmark mode mushaf, karena user bisa swipe jauh sampai
  /// masuk ke surah lain dari surah yang pertama kali dibuka.
  int get primaryChapterNumber {
    for (final item in items) {
      if (item is MushafLineItem && item.line.words.isNotEmpty) {
        return item.line.words.first.chapterNumber;
      }
    }
    return 0;
  }

  /// Nomor ayat PERTAMA pada halaman ini, untuk [primaryChapterNumber].
  ///
  /// Dipakai murottal: kalau pembaca menggeser ke halaman yang memuat surah
  /// lain, pemutaran harus mulai dari ayat pertama yang TERLIHAT di halaman
  /// itu — bukan dari ayat 1 surah yang dulu dibuka.
  int get primaryFirstAyahNumber {
    for (final item in items) {
      if (item is MushafLineItem) {
        for (final MushafWord kata in item.line.words) {
          if (kata.chapterNumber == primaryChapterNumber) {
            return kata.ayahNumber;
          }
        }
      }
    }
    return 1;
  }

  factory MushafPageData.fromWords(int pageNumber, List<MushafWord> words) {
    final Map<int, List<MushafWord>> grouped = {};
    for (final w in words) {
      grouped.putIfAbsent(w.lineNumber, () => []).add(w);
    }
    final lines = grouped.entries.map((e) {
      e.value.sort((a, b) {
        if (a.chapterNumber != b.chapterNumber) {
          return a.chapterNumber.compareTo(b.chapterNumber);
        }
        if (a.ayahNumber != b.ayahNumber) {
          return a.ayahNumber.compareTo(b.ayahNumber);
        }
        return a.position.compareTo(b.position);
      });
      return MushafLine(lineNumber: e.key, words: e.value);
    }).toList()..sort((a, b) => a.lineNumber.compareTo(b.lineNumber));

    // Sisipkan header nama surah + basmalah SEBELUM baris yang memuat
    // kata pertama (position == 1) dari ayat pertama (ayahNumber == 1)
    // sebuah surah. Al-Fatihah (basmalah-nya sudah jadi ayat 1) dan
    // At-Taubah (memang tidak pakai basmalah) dikecualikan dari basmalah,
    // tapi tetap dapat header nama surah.
    final items = <MushafPageItem>[];
    for (final line in lines) {
      final surahStartWord = line.words.firstWhere(
        (w) => w.ayahNumber == 1 && w.position == 1,
        orElse: () => MushafWord(
          pageNumber: pageNumber,
          lineNumber: -1,
          verseKey: '',
          position: -1,
          codeV2: '',
        ),
      );

      if (surahStartWord.lineNumber != -1) {
        final chapter = surahStartWord.chapterNumber;
        items.add(SurahHeaderItem(chapter));
        if (chapter != 1 && chapter != 9) {
          items.add(BasmalahItem());
        }
      }

      items.add(MushafLineItem(line));
    }

    return MushafPageData(pageNumber: pageNumber, items: items);
  }
}

/// Isi satu halaman mushaf: baris-barisnya disebar rata memenuhi tinggi yang
/// ada. Halaman yang memuat awal beberapa surah (judul + basmalah) bisa lebih
/// tinggi daripada layar; kalau begitu seluruh isinya dikecilkan bersama,
/// supaya tidak ada baris yang saling menimpa atau menabrak nomor halaman.
class IsiHalamanMushaf extends StatelessWidget {
  final List<Widget> children;

  const IsiHalamanMushaf({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => FittedBox(
        fit: BoxFit.scaleDown,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: constraints.maxWidth,
            maxWidth: constraints.maxWidth,
            minHeight: constraints.maxHeight,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// Daftar nama 114 surah dalam huruf Arab, dipakai untuk header dekoratif
/// yang muncul otomatis di awal setiap surah pada mode mushaf.
const List<String> kSurahArabicNames = [
  'الفاتحة',
  'البقرة',
  'آل عمران',
  'النساء',
  'المائدة',
  'الأنعام',
  'الأعراف',
  'الأنفال',
  'التوبة',
  'يونس',
  'هود',
  'يوسف',
  'الرعد',
  'إبراهيم',
  'الحجر',
  'النحل',
  'الإسراء',
  'الكهف',
  'مريم',
  'طه',
  'الأنبياء',
  'الحج',
  'المؤمنون',
  'النور',
  'الفرقان',
  'الشعراء',
  'النمل',
  'القصص',
  'العنكبوت',
  'الروم',
  'لقمان',
  'السجدة',
  'الأحزاب',
  'سبأ',
  'فاطر',
  'يس',
  'الصافات',
  'ص',
  'الزمر',
  'غافر',
  'فصلت',
  'الشورى',
  'الزخرف',
  'الدخان',
  'الجاثية',
  'الأحقاف',
  'محمد',
  'الفتح',
  'الحجرات',
  'ق',
  'الذاريات',
  'الطور',
  'النجم',
  'القمر',
  'الرحمن',
  'الواقعة',
  'الحديد',
  'المجادلة',
  'الحشر',
  'الممتحنة',
  'الصف',
  'الجمعة',
  'المنافقون',
  'التغابن',
  'الطلاق',
  'التحريم',
  'الملك',
  'القلم',
  'الحاقة',
  'المعارج',
  'نوح',
  'الجن',
  'المزمل',
  'المدثر',
  'القيامة',
  'الإنسان',
  'المرسلات',
  'النبأ',
  'النازعات',
  'عبس',
  'التكوير',
  'الانفطار',
  'المطففين',
  'الانشقاق',
  'البروج',
  'الطارق',
  'الأعلى',
  'الغاشية',
  'الفجر',
  'البلد',
  'الشمس',
  'الليل',
  'الضحى',
  'الشرح',
  'التين',
  'العلق',
  'القدر',
  'البينة',
  'الزلزلة',
  'العاديات',
  'القارعة',
  'التكاثر',
  'العصر',
  'الهمزة',
  'الفيل',
  'قريش',
  'الماعون',
  'الكوثر',
  'الكافرون',
  'النصر',
  'المسد',
  'الإخلاص',
  'الفلق',
  'الناس',
];

/// Nama Latin 114 surah (index 0 = surah 1), dipakai supaya mode mushaf bisa
/// menampilkan & menyimpan nama surah yang BENAR sesuai halaman yang lagi
/// dibuka — bukan cuma surah yang pertama kali dibuka user (karena user bisa
/// swipe jauh sampai masuk ke surah lain).
const List<String> kSurahLatinNames = [
  'Al-Fatihah',
  'Al-Baqarah',
  'Ali \'Imran',
  'An-Nisa',
  'Al-Ma\'idah',
  'Al-An\'am',
  'Al-A\'raf',
  'Al-Anfal',
  'At-Taubah',
  'Yunus',
  'Hud',
  'Yusuf',
  'Ar-Ra\'d',
  'Ibrahim',
  'Al-Hijr',
  'An-Nahl',
  'Al-Isra',
  'Al-Kahf',
  'Maryam',
  'Taha',
  'Al-Anbiya',
  'Al-Hajj',
  'Al-Mu\'minun',
  'An-Nur',
  'Al-Furqan',
  'Asy-Syu\'ara',
  'An-Naml',
  'Al-Qasas',
  'Al-\'Ankabut',
  'Ar-Rum',
  'Luqman',
  'As-Sajdah',
  'Al-Ahzab',
  'Saba',
  'Fatir',
  'Yasin',
  'As-Saffat',
  'Sad',
  'Az-Zumar',
  'Ghafir',
  'Fussilat',
  'Asy-Syura',
  'Az-Zukhruf',
  'Ad-Dukhan',
  'Al-Jasiyah',
  'Al-Ahqaf',
  'Muhammad',
  'Al-Fath',
  'Al-Hujurat',
  'Qaf',
  'Az-Zariyat',
  'At-Tur',
  'An-Najm',
  'Al-Qamar',
  'Ar-Rahman',
  'Al-Waqi\'ah',
  'Al-Hadid',
  'Al-Mujadalah',
  'Al-Hasyr',
  'Al-Mumtahanah',
  'As-Saff',
  'Al-Jumu\'ah',
  'Al-Munafiqun',
  'At-Taghabun',
  'At-Talaq',
  'At-Tahrim',
  'Al-Mulk',
  'Al-Qalam',
  'Al-Haqqah',
  'Al-Ma\'arij',
  'Nuh',
  'Al-Jinn',
  'Al-Muzzammil',
  'Al-Muddassir',
  'Al-Qiyamah',
  'Al-Insan',
  'Al-Mursalat',
  'An-Naba',
  'An-Nazi\'at',
  '\'Abasa',
  'At-Takwir',
  'Al-Infitar',
  'Al-Mutaffifin',
  'Al-Insyiqaq',
  'Al-Buruj',
  'At-Tariq',
  'Al-A\'la',
  'Al-Ghasyiyah',
  'Al-Fajr',
  'Al-Balad',
  'Asy-Syams',
  'Al-Lail',
  'Ad-Duha',
  'Asy-Syarh',
  'At-Tin',
  'Al-\'Alaq',
  'Al-Qadr',
  'Al-Bayyinah',
  'Az-Zalzalah',
  'Al-\'Adiyat',
  'Al-Qari\'ah',
  'At-Takasur',
  'Al-\'Asr',
  'Al-Humazah',
  'Al-Fil',
  'Quraisy',
  'Al-Ma\'un',
  'Al-Kausar',
  'Al-Kafirun',
  'An-Nasr',
  'Al-Masad',
  'Al-Ikhlas',
  'Al-Falaq',
  'An-Nas',
];

/// Client mushaf yang menembak **PROXY backend Insyira**
/// (`/api/quran/verses/...`), bukan langsung ke Quran Foundation.
///
/// Alasan:
///  - `client_secret` TIDAK lagi ikut ter-bundle di aplikasi (APK bisa
///    di-decompile dan bundle web bisa dibaca dari source JS),
///  - aplikasi web tetap bisa jalan, karena endpoint token Quran Foundation
///    tidak mengirim header CORS sama sekali.
///
/// Bentuk respons dari proxy sengaja disamakan dengan API aslinya, jadi
/// logika parsing di bawah tidak perlu diubah.
class MushafApi {
  static const int _mushafIdQcfV2 = 1; // layout mushaf Madinah standar

  String get _baseUrl => '${AppConfig.apiBaseUrl}/quran/verses';

  /// Ambil semua kata di satu halaman mushaf (1-604) lengkap dengan
  /// line_number (posisi baris) dan code_v2 (glyph font QCF).
  Future<List<MushafWord>> fetchPageWords(int pageNumber) async {
    final uri = Uri.parse(
      '$_baseUrl/by_page/$pageNumber',
    ).replace(queryParameters: {'mushaf': '$_mushafIdQcfV2'});

    final response = await http
        .get(uri, headers: {'Accept': 'application/json'})
        .timeout(AppConfig.requestTimeout);

    if (response.statusCode != 200) {
      throw Exception(
        'Gagal ambil halaman $pageNumber (${response.statusCode}): ${response.body}',
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final verses = data['verses'] as List<dynamic>? ?? [];

    final words = <MushafWord>[];
    for (final verse in verses) {
      final verseKey = verse['verse_key'] as String? ?? '';
      final wordList = verse['words'] as List<dynamic>? ?? [];
      for (final w in wordList) {
        final map = Map<String, dynamic>.from(w as Map);
        map['verse_key'] = map['verse_key'] ?? verseKey;
        words.add(MushafWord.fromJson(map));
      }
    }
    return words;
  }

  /// Ambil mapping ringan "nomor ayat -> nomor halaman mushaf" untuk satu
  /// surah penuh. Ini cuma minta metadata dasar (bukan words/font), jadi
  /// cepat dan tidak kena batasan permission yang sama seperti fetchPageWords.
  Future<Map<int, int>> fetchAyahPageMap(int chapterNumber) async {
    final uri = Uri.parse(
      '$_baseUrl/by_chapter/$chapterNumber',
    ).replace(queryParameters: {'mushaf': '$_mushafIdQcfV2'});

    final response = await http
        .get(uri, headers: {'Accept': 'application/json'})
        .timeout(AppConfig.requestTimeout);

    if (response.statusCode != 200) {
      throw Exception(
        'Gagal ambil mapping ayat-halaman surah $chapterNumber '
        '(${response.statusCode}): ${response.body}',
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final verses = data['verses'] as List<dynamic>? ?? [];

    final map = <int, int>{};
    for (final v in verses) {
      final ayah = v['verse_number'] as int?;
      final page = v['page_number'] as int?;
      if (ayah != null && page != null) {
        map[ayah] = page;
      }
    }
    return map;
  }
}

/// Loader font QCF per halaman, memakai dart:ui FontLoader supaya TIDAK
/// perlu mendaftarkan 604 font satu-satu di pubspec.yaml.
///
/// Syarat: file font sudah didownload & ditaruh di
/// assets/fonts/QCF/QCF2XXX.ttf (XXX = nomor halaman, 3 digit, contoh
/// QCF2001.ttf untuk halaman 1). Lihat instruksi download di penjelasan.
class QcfFontLoader {
  static final Set<int> _loadedPages = {};

  static Future<void> ensureLoaded(int pageNumber) async {
    if (_loadedPages.contains(pageNumber)) return;

    final padded = pageNumber.toString().padLeft(3, '0');
    final familyName = 'QCF_P$padded';
    final assetPath = 'assets/fonts/QCF/QCF2$padded.ttf';

    try {
      final fontData = await rootBundle.load(assetPath);
      final loader = FontLoader(familyName);
      loader.addFont(Future.value(fontData));
      await loader.load();
      _loadedPages.add(pageNumber);
    } catch (e) {
      throw Exception(
        'Font untuk halaman $pageNumber belum ada di $assetPath. '
        'Pastikan sudah didownload sesuai instruksi. ($e)',
      );
    }
  }
}
