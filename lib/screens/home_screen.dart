import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:convert';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:adhan/adhan.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;
import 'quran_screen.dart';
import 'qibla_screen.dart';
import 'kajian_screen.dart';
import 'dzikir_screen.dart';
import '../config.dart';
import '../router/app_router.dart';
import '../theme/app_theme.dart';
import '../services/auth_service.dart';
import '../services/notification_navigator.dart';
import '../services/widget_service.dart';
import '../services/notification_service.dart';
import '../services/sira_pendamping.dart';
import '../services/streak_service.dart';
import '../services/jadwal_rutin_service.dart';
import '../services/youtube_service.dart';
import '../widgets/kajian_card_background.dart';
import '../widgets/kajian_detail_sheet.dart';
import '../widgets/app_shell.dart';
import '../widgets/jadwal_sholat_row.dart';
import '../widgets/kartu_jadwal_beranda.dart';
import '../widgets/notification_center.dart';
import '../widgets/responsive_content.dart';
import '../widgets/streak_card.dart';

/// Satu item menu navigasi utama.
///
/// Dipakai bersama oleh BottomNavigationBar (HP) dan NavigationRail
/// (layar lebar), supaya keduanya tidak pernah beda urutan atau ikon.
class NavDestination {
  const NavDestination({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

const List<NavDestination> kNavDestinations = <NavDestination>[
  NavDestination(icon: Icons.home_filled, label: 'Home'),
  NavDestination(icon: Icons.menu_book, label: 'Quran'),
  NavDestination(icon: Icons.explore, label: 'Qibla'),
  NavDestination(icon: Icons.calendar_month, label: 'Kajian'),
  NavDestination(icon: Icons.auto_awesome, label: 'Dzikir'),
];

/// Lebar sidebar pada layar lebar.
///
/// 250 px cukup untuk memuat label menu terpanjang tanpa terpotong,
/// dan masih menyisakan ruang lega untuk isi halaman.
const double kLebarSidebar = 250;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.initialTab = 0});

  /// Tab yang dibuka pertama kali.
  ///
  /// Di web nilainya bisa datang dari URL, mis. `/#/home?tab=2`,
  /// supaya satu tab bisa dibagikan lewat tautan langsung.
  final int initialTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  /// Tab yang sedang dibuka. Diisi di [initState] karena nilainya bisa
  /// datang dari URL (lihat [HomeScreen.initialTab]).
  late int _selectedIndex;

  final NotificationService _notificationService = NotificationService();

  /// Jadwal kajian rutin mingguan (Musholla Insyira).
  ///
  /// Disimpan di service supaya kartu beranda dan penjadwalan pengingat
  /// memakai data yang sama — kalau masing-masing mengambil sendiri, bisa
  /// terjadi kartu sudah menampilkan jadwal baru sementara pengingatnya masih
  /// memakai jadwal lama.
  final JadwalRutinService _jadwalRutin = JadwalRutinService.instance;

  // --- VARIABEL DATA ASLI (JADWAL SHOLAT & GPS) ---
  String _locationName = "Mencari lokasi...";
  PrayerTimes? _prayerTimes;
  Prayer? _nextPrayer;
  Timer? _timer;
  String _countdownText = "--:--:--";
  String _activePrayer = "Dzuhur";

  /// Lokasi/GPS benar-benar tidak bisa dipakai — BUKAN sekadar masih memuat.
  /// Dipakai supaya kartu jadwal tidak selamanya menampilkan "Memuat...".
  bool _lokasiBermasalah = false;

  /// Koordinat & parameter perhitungan disimpan supaya jadwal untuk BESOK (dan
  /// jadwal hari baru setelah lewat tengah malam) bisa dihitung tanpa meminta
  /// GPS lagi.
  Coordinates? _koordinatSholat;
  CalculationParameters? _parameterSholat;

  /// Waktu PASTI sholat berikutnya.
  ///
  /// Dulu layar ini hanya menyimpan JENIS sholatnya ([_nextPrayer]) lalu mencari
  /// waktunya lewat `_prayerTimes!.timeForPrayer(...)`. Cara itu gagal setelah
  /// Isya: `nextPrayer()` mengembalikan [Prayer.none] begitu seluruh sholat hari
  /// ini terlewat, sehingga kartu "SHALAT SELANJUTNYA" macet di tulisan
  /// "Memuat..." sampai tanggal berganti.
  DateTime? _waktuSholatBerikutnya;

  /// Sholat berikutnya jatuh BESOK (Subuh), bukan hari ini.
  bool _berikutnyaBesok = false;

  /// Penjaga supaya pemuatan ulang jadwal saat tanggal berganti tidak dijalankan
  /// berkali-kali oleh timer 1 detik.
  bool _sedangMuatUlangJadwal = false;

  /// Toleransi adzan jalur "aplikasi sedang dibuka".
  ///
  /// Adzan hanya dibunyikan sendiri kalau waktunya baru saja lewat — bukan
  /// berjam-jam kemudian saat user kebetulan membuka aplikasi.
  static const Duration _toleransiAdzan = Duration(minutes: 15);

  /// Sejak kapan aplikasi berada di depan (dipakai user).
  ///
  /// Dipakai supaya adzan jalur "aplikasi dibuka" hanya berbunyi kalau waktu
  /// sholat benar-benar masuk SAAT aplikasi sedang dipakai, bukan karena user
  /// membuka aplikasi sesaat setelah adzan sudah lewat.
  DateTime _sejakKapanDiDepan = DateTime.now();

  /// Waktu sholat yang sudah ditangani jalur "aplikasi sedang dibuka" hari ini.
  /// Dikosongkan kembali setiap kali tanggal berganti.
  final Set<String> _adzanSudahDikirim = <String>{};

  // ====== VARIABEL MEMORI BACAAN ======
  String? lastReadSurah;
  int? lastReadSurahNumber;
  int? lastReadAyat;
  String? lastReadMode;
  int? lastReadMushafPage;

  // YouTube data
  List<YouTubeVideo> _latestVideos = [];
  List<YouTubeVideo> _liveVideos = [];
  bool _isLoadingVideos = false;

  /// Pemeriksa berkala "apakah Insyira TV sedang live".
  ///
  /// Server menyimpan hasil pengecekan live selama 30 menit, jadi memeriksa
  /// lebih sering dari itu hanya membuang kuota tanpa menambah kesegaran data.
  Timer? _liveCheckTimer;
  static const Duration _jedaPeriksaLive = Duration(minutes: 15);

  // ===== KAJIAN WIDGET DI HOME =====
  List<Kajian> _homeKajianList = [];

  /// Kajian bertanggal dalam bentuk ringkas, dipakai penjadwalan pengingat.
  /// Disimpan terpisah supaya pengingat bisa dipasang ulang tanpa memanggil API.
  List<KajianRingkas> _kajianRingkas = const <KajianRingkas>[];

  bool _isLoadingKajianHome = true;

  // ===== RUNTUTAN HARIAN =====
  final StreakService _streakService = StreakService();
  RingkasanStreak? _ringkasanStreak;

  // ===== FAWAIDH WIDGET DI HOME (data real dari API) =====
  List<Map<String, dynamic>> _homeFawaidhList = [];
  bool _isLoadingFawaidhHome = true;
  String _errorFawaidhHome = '';

  // Warna aksen untuk teks di atas foto
  static const Color _accentOnPhoto = Color(0xFF8BD6B6);
  static const Color _softWhite = Color(0xFFBEC9C2);

  @override
  void initState() {
    super.initState();
    // Dijepit ke rentang yang sah supaya URL yang salah (mis. `?tab=99`)
    // tidak membuat aplikasi error.
    _selectedIndex = widget.initialTab.clamp(0, kNavDestinations.length - 1);
    // Sira perlu tahu tab mana yang terbuka; ini tidak terbaca dari URL karena
    // berpindah tab tidak mengubah alamat.
    SiraPendamping.instance.laporkanTabHome(_selectedIndex);
    WidgetsBinding.instance.addObserver(this);
    _notificationService.init();

    // Pengingat dzikir pagi (09:00) & sore (17:00). Lewat StreakService
    // supaya sesi yang sudah tuntas hari ini tidak ikut diingatkan lagi.
    _streakService.perbaruiPengingatDzikir();

    _getLocationAndPrayerTimes();

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _updateCountdown();
    });

    _loadLastRead();
    _loadYouTubeData();
    _loadKajianHome();
    _loadJadwalRutin();
    _loadFawaidhHome();
    _loadRingkasanStreak();

    // Pengingat penyelamat runtutan (menjelang malam, hanya kalau belum
    // tuntas). Sekaligus memperbarui cakupannya tiap kali aplikasi dibuka.
    _streakService.pastikanPengingatStreak();

    // Kalau aplikasi dibuka DARI sebuah notifikasi, buka halaman yang
    // dimaksud. Ditunda satu frame supaya navigator benar-benar siap dulu.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NotificationNavigator.tanganiTertunda();
    });

    // Periksa kabar kajian live secara berkala selama aplikasi terbuka.
    // Pemeriksaan pertama ikut lewat baris _loadYouTubeData() di atas.
    _liveCheckTimer = Timer.periodic(_jedaPeriksaLive, (_) {
      _loadYouTubeData();
    });
  }

  Future<void> _loadLastRead() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      lastReadSurahNumber = prefs.getInt('last_surah_number');
      lastReadSurah = prefs.getString('last_surah_name');
      lastReadAyat = prefs.getInt('last_ayat');
      lastReadMode = prefs.getString('last_read_mode');
      lastReadMushafPage = prefs.getInt('last_mushaf_page');
    });
  }

  /// Membaca ulang runtutan harian (dzikir & baca Al-Qur'an).
  ///
  /// Dipanggil saat aplikasi dibuka dan setiap kali tab berpindah — user bisa
  /// saja baru menyelesaikan dzikir atau membaca beberapa ayat di tab lain,
  /// jadi angkanya harus ikut segar.
  Future<void> _loadRingkasanStreak() async {
    final RingkasanStreak ringkasan = await _streakService.ringkasan();
    if (!mounted) return;
    setState(() => _ringkasanStreak = ringkasan);
  }

  /// Memuat pola kajian rutin mingguan + kajian spesial untuk kartu beranda.
  ///
  /// Tidak menampilkan pesan error saat gagal: kartu tetap menampilkan jadwal
  /// sholat, dan slide kajian akan tampil kosong. Mengganggu layar utama
  /// dengan peringatan jaringan untuk bagian yang sifatnya pelengkap bukan
  /// pilihan yang baik.
  Future<void> _loadJadwalRutin() async {
    await _jadwalRutin.muat();
    if (mounted) setState(() {});
    unawaited(_jadwalkanPengingatKajian());
  }

  /// Memasang pengingat untuk kajian BERTANGGAL **dan** kajian RUTIN.
  ///
  /// Sebelumnya hanya kajian bertanggal yang dipasangi pengingat, sehingga
  /// kajian mingguan di musholla — yang justru paling sering — tidak pernah
  /// diingatkan. Sekarang keduanya digabung di sini.
  ///
  /// Aman dipanggil berkali-kali: [NotificationService.scheduleKajianReminders]
  /// membatalkan jadwal lama lebih dulu.
  Future<void> _jadwalkanPengingatKajian() async {
    final koordinat = _koordinatSholat;
    final parameter = _parameterSholat;
    if (koordinat == null || parameter == null) return;

    // Kajian spesial sudah ada di [_kajianRingkas] (dari `/api/kajian`), jadi
    // yang diambil dari jadwal rutin hanya pertemuan rutinnya saja.
    final gabungan = List<KajianRingkas>.from(_kajianRingkas);

    for (final p in _jadwalRutin.pertemuanKeDepan(
      hari: NotificationService.hariKajianKeDepan,
      jadwalSholat: (DateTime tanggal) => _jadwalRutin.jadwalSholat(
        tanggal,
        koordinatPengguna: koordinat,
        parameter: parameter,
      ),
    )) {
      if (p.spesial) continue;

      gabungan.add(
        KajianRingkas(
          mulai: p.waktu!,
          judul: p.tema ?? 'Kajian Rutin di ${_jadwalRutin.namaLokasi}',
          ustadz: p.ustadzLengkap ?? p.ustadz,
          lokasi: _jadwalRutin.namaLokasi,
        ),
      );
    }

    await _notificationService.scheduleKajianReminders(gabungan);
  }

  /// Menyusun tujuh hari (Ahad–Sabtu) beserta pertemuan kajiannya.
  ///
  /// Jam "ba'da Maghrib/Subuh" dihitung per tanggal memakai parameter hisab
  /// yang sama dengan adzan, dan koordinat musholla kalau admin mengisinya.
  List<KajianHari> _susunHariKajian() {
    const List<String> label = <String>[
      'Ahd',
      'Sen',
      'Sel',
      'Rab',
      'Kam',
      'Jum',
      'Sab',
    ];
    const List<String> labelPanjang = <String>[
      'Ahad',
      'Senin',
      'Selasa',
      'Rabu',
      'Kamis',
      'Jumat',
      'Sabtu',
    ];

    final DateTime awal = JadwalRutinService.awalMinggu(DateTime.now());
    final Coordinates? koordinat = _koordinatSholat;
    final CalculationParameters? parameter = _parameterSholat;

    return List<KajianHari>.generate(7, (int i) {
      final DateTime tanggal = awal.add(Duration(days: i));

      final PrayerTimes? jadwal = (koordinat != null && parameter != null)
          ? _jadwalRutin.jadwalSholat(
              tanggal,
              koordinatPengguna: koordinat,
              parameter: parameter,
            )
          : null;

      return KajianHari(
        tanggal: tanggal,
        label: label[i],
        labelPanjang: labelPanjang[i],
        pertemuan: _jadwalRutin.pertemuanPada(
          tanggal,
          jadwalSholatTanggal: jadwal,
        ),
      );
    });
  }

  Future<void> _loadKajianHome() async {
    try {
      final response = await http
          .get(Uri.parse('${AppConfig.apiBaseUrl}/kajian'))
          .timeout(AppConfig.requestTimeout);
      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);

        // Pengingat kajian ikut diperbarui setiap kali daftar jadwal berhasil
        // diambil. Admin bisa menambah / mengubah / menghapus jadwal kapan
        // saja, dan penjadwalan ini yang membuat pengingat lama tidak
        // tertinggal. Diletakkan di luar pemeriksaan `mounted` karena
        // jadwalnya tidak berhubungan dengan tampilan.
        _kajianRingkas = data
            .whereType<Map<String, dynamic>>()
            .map(KajianRingkas.dariMap)
            .whereType<KajianRingkas>()
            .toList();
        unawaited(_jadwalkanPengingatKajian());

        if (mounted) {
          setState(() {
            _homeKajianList = data.map((e) => Kajian.fromJson(e)).toList();
            _isLoadingKajianHome = false;
          });

          // Simpan kajian terdekat untuk widget layar utama.
          unawaited(_simpanKajianUntukWidget());
        }
      } else {
        if (mounted) setState(() => _isLoadingKajianHome = false);
      }
    } catch (e) {
      debugPrint('Gagal load kajian home: $e');
      if (mounted) setState(() => _isLoadingKajianHome = false);
    }
  }

  /// Menyimpan kajian TERDEKAT ke widget layar utama.
  ///
  /// "Terdekat" = waktunya paling dekat DAN belum lewat. Kalau semua sudah
  /// lewat, widget diberi tahu bahwa tidak ada — supaya tidak menampilkan
  /// kajian lama seolah masih akan datang.
  Future<void> _simpanKajianUntukWidget() async {
    final DateTime sekarang = DateTime.now();

    Kajian? terdekat;
    DateTime? waktuTerdekat;

    for (final Kajian kajian in _homeKajianList) {
      // Tanggal dari API berbentuk "yyyy-MM-dd" dan jam "HH:mm".
      final DateTime? waktu = DateTime.tryParse(
        '${kajian.tanggal} ${kajian.jamMulai}:00',
      );

      if (waktu == null || !waktu.isAfter(sekarang)) continue;

      if (waktuTerdekat == null || waktu.isBefore(waktuTerdekat)) {
        waktuTerdekat = waktu;
        terdekat = kajian;
      }
    }

    if (terdekat == null || waktuTerdekat == null) {
      await WidgetService.simpanKajianTerdekat();
      return;
    }

    await WidgetService.simpanKajianTerdekat(
      judul: terdekat.judul,
      waktu: _teksWaktuKajian(waktuTerdekat),
      ustadz: terdekat.ustadz,
      lokasi: terdekat.lokasi,
    );
  }

  /// Contoh hasil: "Sen, 21 Okt · 19:30".
  ///
  /// Ditulis manual, bukan memakai paket tambahan, karena hanya butuh satu
  /// bentuk seperti ini.
  String _teksWaktuKajian(DateTime waktu) {
    const List<String> namaHari = <String>[
      'Sen',
      'Sel',
      'Rab',
      'Kam',
      'Jum',
      'Sab',
      'Min',
    ];
    const List<String> namaBulan = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];

    final String jam =
        '${waktu.hour.toString().padLeft(2, '0')}:'
        '${waktu.minute.toString().padLeft(2, '0')}';

    return '${namaHari[waktu.weekday - 1]}, ${waktu.day} '
        '${namaBulan[waktu.month - 1]} · $jam';
  }

  Future<void> _loadFawaidhHome() async {
    if (mounted) setState(() => _errorFawaidhHome = '');
    try {
      final response = await http
          .get(Uri.parse('${AppConfig.apiBaseUrl}/fawaidh'))
          .timeout(AppConfig.requestTimeout);
      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        if (mounted) {
          setState(() {
            _homeFawaidhList = data
                .map<Map<String, dynamic>>(
                  (e) => Map<String, dynamic>.from(e as Map),
                )
                .toList();
            _isLoadingFawaidhHome = false;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _isLoadingFawaidhHome = false;
            _errorFawaidhHome = 'Gagal memuat fawaidh (${response.statusCode})';
          });
        }
      }
    } catch (e) {
      debugPrint('Gagal load fawaidh home: $e');
      if (mounted) {
        setState(() {
          _isLoadingFawaidhHome = false;
          _errorFawaidhHome = 'Tidak bisa terhubung ke server';
        });
      }
    }
  }

  Future<void> _loadYouTubeData() async {
    final service = YouTubeService();
    setState(() => _isLoadingVideos = true);
    try {
      final latest = await service.getLatestVideos(maxResults: 4);
      final live = await service.getLiveVideos();
      if (mounted) {
        setState(() {
          _latestVideos = latest;
          _liveVideos = live;
          _isLoadingVideos = false;
        });
      }
      await _beritahuKalauLive(live);
    } catch (e) {
      debugPrint('Error load YouTube: $e');
      if (mounted) {
        setState(() => _isLoadingVideos = false);
      }
    }
  }

  /// Mengirim notifikasi "kajian sedang live" — SATU KALI per siaran.
  ///
  /// Dipanggil setiap kali daftar video live diperbarui. Siaran yang sama
  /// tidak akan memberitahu dua kali, karena ID videonya dicatat di
  /// perangkat. Begitu siaran berakhir dan mulai siaran baru dengan ID
  /// berbeda, notifikasi muncul lagi.
  Future<void> _beritahuKalauLive(List<YouTubeVideo> live) async {
    if (live.isEmpty) return;

    // Kepala daftar = siaran yang paling relevan saat ini.
    final YouTubeVideo siaran = live.first;
    if (siaran.id.trim().isEmpty) return;

    final String? sudahDiberitahu = await _notificationService
        .lastNotifiedLiveVideoId();
    if (sudahDiberitahu == siaran.id) return;

    await _notificationService.showKajianLiveNotification(
      judul: siaran.title,
      videoId: siaran.id,
    );
    await _notificationService.setLastNotifiedLiveVideoId(siaran.id);
  }

  Future<void> _openYouTubeChannel() async {
    final Uri url = Uri.parse(
      'https://www.youtube.com/channel/UCxYY8T_y2mAgQQCjYvWwZdw',
    );
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Tidak dapat membuka YouTube'),
            backgroundColor: Colors.red.shade800,
          ),
        );
      }
    }
  }

  /// Memutar video/live yang dipilih DI DALAM aplikasi.
  ///
  /// Dulu fungsi ini melempar user keluar ke aplikasi YouTube. Sekarang
  /// videonya dibuka di halaman TontonScreen memakai pemutar resmi YouTube,
  /// jadi user tidak kehilangan tempatnya di Insyira. Dari halaman itu user
  /// masih bisa pindah ke aplikasi YouTube kalau memang mau.
  void _openYouTubeVideo(YouTubeVideo video) {
    final String videoId = video.id.trim();

    // Kalau ID video kosong (data aneh dari API), baru fallback ke channel.
    if (videoId.isEmpty) {
      unawaited(_openYouTubeChannel());
      return;
    }

    context.push(
      AppRoutes.tontonVideo(
        videoId: videoId,
        judul: video.title,
        kanal: video.channelTitle,
        siaranLangsung: video.liveBroadcastContent == 'live',
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _liveCheckTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Aplikasi baru dipakai lagi: mulai hitungan "waktu sholat masuk saat
      // aplikasi dipakai" dari titik ini, bukan dari sebelumnya.
      _sejakKapanDiDepan = DateTime.now();
      _streakService.perbaruiPengingatDzikir();
      if (_locationName == "GPS belum aktif" ||
          _locationName == "Izin lokasi ditolak") {
        _getLocationAndPrayerTimes();
      }
      _loadLastRead();
      _loadKajianHome();
      _loadFawaidhHome();
      _loadRingkasanStreak();
      // Cakupan pengingat runtutan diperbarui begitu aplikasi dipakai lagi.
      _streakService.pastikanPengingatStreak();
      // Begitu aplikasi dibuka lagi, langsung cek kabar live — jangan tunggu
      // timer 15 menit berikutnya.
      _loadYouTubeData();
    }
  }

  Future<void> _getLocationAndPrayerTimes() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();

    if (!serviceEnabled) {
      setState(() {
        _locationName = "GPS belum aktif";
        _lokasiBermasalah = true;
      });

      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (BuildContext context) {
          return AlertDialog(
            backgroundColor: AppColors.getSurfaceContainerLow(context),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: AppColors.getSurfaceVariant(context)),
            ),
            title: Text(
              'GPS Tidak Aktif',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            content: Text(
              'Jadwal sholat membutuhkan lokasi. Mohon aktifkan GPS di pengaturan HP kamu.',
              style: TextStyle(color: AppColors.getOnSurfaceVariant(context)),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Batal',
                  style: TextStyle(
                    color: AppColors.getOnSurfaceVariant(context),
                  ),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.getGoldLeaf(context),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () async {
                  Navigator.of(context).pop();
                  await Geolocator.openLocationSettings();
                },
                child: Text(
                  'Aktifkan GPS',
                  style: TextStyle(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF00120B)
                        : Colors.white,
                  ),
                ),
              ),
            ],
          );
        },
      );
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        setState(() {
          _locationName = "Izin lokasi ditolak";
          _lokasiBermasalah = true;
        });
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      setState(() {
        _locationName = "Izin lokasi diblokir";
        _lokasiBermasalah = true;
      });
      return;
    }

    Position position = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );

    try {
      final Geocoding geocoding = Geocoding();
      List<Placemark> placemarks = await geocoding.placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );
      if (placemarks.isNotEmpty) {
        setState(() {
          _locationName = "${placemarks[0].locality}, ${placemarks[0].country}";
        });
      }
    } catch (e) {
      setState(() => _locationName = "Koordinat ditemukan");
    }

    final coordinates = Coordinates(position.latitude, position.longitude);
    // Parameter hisab dipusatkan di NotificationService supaya perhitungan di
    // sini dan saat memasang ulang jadwal adzan (tanpa GPS) tidak berbeda.
    final params = NotificationService.parameterSholat();

    final sekarang = DateTime.now();
    setState(() {
      _lokasiBermasalah = false;
      _koordinatSholat = coordinates;
      _parameterSholat = params;
      _prayerTimes = PrayerTimes.today(coordinates, params);
      _hitungSholatBerikutnya(sekarang: sekarang);
      _activePrayer = _getPrayerName(
        _prayerTimes?.currentPrayerByDateTime(sekarang) ?? Prayer.fajr,
      );
    });

    if (_prayerTimes != null) {
      await _notificationService.schedulePrayerNotifications(_prayerTimes!);

      // Pengingat kajian butuh parameter hisab (untuk jam "ba'da Maghrib"),
      // jadi dipasang ulang begitu jadwal sholat tersedia.
      unawaited(_jadwalkanPengingatKajian());

      // Jadwal untuk widget layar utama. Disimpan 7 hari sekaligus supaya
      // widget tetap benar walau aplikasi tidak dibuka setiap hari.
      await WidgetService.simpanJadwalSholat(
        koordinat: coordinates,
        parameter: params,
        namaKota: _locationName,
      );
    }
  }

  /// Menghitung sholat berikutnya SEKALIGUS menyimpan waktu pastinya.
  ///
  /// `PrayerTimes.nextPrayer()` mengembalikan [Prayer.none] setelah Isya, karena
  /// seluruh sholat hari itu sudah terlewat. Kalau itu terjadi, jadwal BESOK
  /// dihitung lalu Subuh dipakai sebagai sholat berikutnya — supaya hitungan
  /// mundur tetap hidup sepanjang malam, tidak berhenti di "Memuat...".
  void _hitungSholatBerikutnya({DateTime? sekarang}) {
    final jadwalHariIni = _prayerTimes;
    final koordinat = _koordinatSholat;
    final parameter = _parameterSholat;
    if (jadwalHariIni == null || koordinat == null || parameter == null) return;

    final saat = sekarang ?? DateTime.now();

    var berikutnya = jadwalHariIni.nextPrayerByDateTime(saat);
    var sumberJadwal = jadwalHariIni;
    var besok = false;

    if (berikutnya == Prayer.none) {
      sumberJadwal = PrayerTimes(
        koordinat,
        DateComponents.from(saat.add(const Duration(days: 1))),
        parameter,
      );
      berikutnya = Prayer.fajr;
      besok = true;
    }

    _nextPrayer = berikutnya;
    _berikutnyaBesok = besok;
    _waktuSholatBerikutnya = sumberJadwal.timeForPrayer(berikutnya);
  }

  /// Menghitung ulang jadwal sholat untuk tanggal HARI INI memakai koordinat
  /// yang sudah tersimpan (tanpa meminta GPS lagi). Dijalankan otomatis begitu
  /// tanggal berganti supaya jam sholat tidak tertinggal sehari.
  Future<void> _muatUlangJadwalSholat() async {
    if (_sedangMuatUlangJadwal) return;

    final koordinat = _koordinatSholat;
    final parameter = _parameterSholat;
    if (koordinat == null || parameter == null || !mounted) return;

    _sedangMuatUlangJadwal = true;
    try {
      final jadwalBaru = PrayerTimes.today(koordinat, parameter);
      setState(() {
        _prayerTimes = jadwalBaru;
        _hitungSholatBerikutnya();
        _activePrayer = _getPrayerName(jadwalBaru.currentPrayer());
      });
      // Hari baru: penjaga adzan harian dikosongkan lagi.
      _adzanSudahDikirim.clear();
      await _notificationService.schedulePrayerNotifications(jadwalBaru);
    } finally {
      _sedangMuatUlangJadwal = false;
    }
  }

  void _updateCountdown() {
    final sekarang = DateTime.now();
    final jadwal = _prayerTimes;

    // Lewat tengah malam -> jadwal "hari ini" sudah basi, hitung ulang dulu.
    if (jadwal != null && !DateUtils.isSameDay(sekarang, jadwal.fajr)) {
      unawaited(_muatUlangJadwalSholat());
      return;
    }

    // Adzan jalur "aplikasi sedang dibuka".
    _cekAdzanSaatAplikasiDibuka(sekarang);

    final target = _waktuSholatBerikutnya;
    if (target == null) return;

    final diff = target.difference(sekarang);

    if (diff.isNegative) {
      // Waktunya baru saja lewat -> maju ke sholat berikutnya.
      setState(() {
        _hitungSholatBerikutnya(sekarang: sekarang);
        if (jadwal != null) {
          _activePrayer = _getPrayerName(
            jadwal.currentPrayerByDateTime(sekarang),
          );
        }
      });
      return;
    }

    final hours = diff.inHours.toString().padLeft(2, '0');
    final minutes = (diff.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (diff.inSeconds % 60).toString().padLeft(2, '0');

    setState(() {
      _countdownText = "$hours:$minutes:$seconds";
    });
  }

  /// Membunyikan adzan sendiri saat aplikasi sedang dibuka.
  ///
  /// Kenapa perlu: alarm sistem (`flutter_local_notifications`) bisa diblokir
  /// penghemat baterai HP (kebiasaan Xiaomi/HyperOS, Oppo, Vivo), sehingga
  /// adzan tidak pernah berbunyi walaupun aplikasi sedang dibuka dan waktunya
  /// sudah masuk. Timer 1 detik yang sudah ada di halaman ini dipakai untuk
  /// memastikan adzan tetap berbunyi.
  ///
  /// Syaratnya dua: waktu sholat harus masuk SAAT aplikasi sudah dipakai
  /// ([_sejakKapanDiDepan]), dan tidak lebih lama dari [_toleransiAdzan].
  void _cekAdzanSaatAplikasiDibuka(DateTime sekarang) {
    if (!NotificationService.isSupported) return;

    final jadwal = _prayerTimes;
    if (jadwal == null) return;

    for (final entry in NotificationService.petaWaktuSholat(jadwal).entries) {
      final nama = entry.key;
      final waktu = entry.value;

      // Pemeriksaan murah dulu, supaya timer 1 detik tidak memicu pekerjaan
      // async setiap detik.
      if (waktu.isBefore(_sejakKapanDiDepan)) continue;
      final selisih = sekarang.difference(waktu);
      if (selisih.isNegative || selisih > _toleransiAdzan) continue;
      if (_adzanSudahDikirim.contains(nama)) continue;

      _adzanSudahDikirim.add(nama);
      unawaited(_kirimAdzanSekarang(nama));
    }
  }

  Future<void> _kirimAdzanSekarang(String nama) async {
    try {
      if (!await _notificationService.isAzanEnabled()) return;
      if (await _notificationService.sudahDiadzankanHariIni(nama)) return;

      // ⚠️ URUTAN PENTING. Pemasangan ulang diperiksa LEBIH DULU, karena
      // kalau cakupan jadwal sudah menipis, pemasangan ulang bisa memasukkan
      // kembali waktu sholat hari ini. Kalau pembatalan dilakukan sebelum ini,
      // alarm hari ini akan hidup lagi dan adzan berbunyi dua kali.
      //
      // Jadwal 30 hari ke depan sudah terpasang sejak awal; ini hanya
      // memastikan cakupannya belum habis (kalau masih utuh: tidak ada kerja).
      await _notificationService.pastikanJadwalAdzanUtuh();

      // Baru setelah itu alarm sistem hari ini dibatalkan, supaya tidak
      // berbunyi dua kali di saat yang hampir bersamaan.
      await _notificationService.batalkanAdzanTertunda(nama);
      await _notificationService.showAdzanNow(nama);
      await _notificationService.tandaiSudahDiadzankan(nama);
    } catch (e) {
      debugPrint('Gagal mengirim adzan $nama: $e');
    }
  }

  String _getPrayerName(Prayer prayer) {
    switch (prayer) {
      case Prayer.fajr:
        return "Subuh";
      case Prayer.sunrise:
        return "Terbit";
      case Prayer.dhuhr:
        return "Dzuhur";
      case Prayer.asr:
        return "Ashar";
      case Prayer.maghrib:
        return "Maghrib";
      case Prayer.isha:
        return "Isya";
      default:
        return "Subuh";
    }
  }

  String _getBackgroundMap() {
    switch (_activePrayer.toLowerCase()) {
      case 'subuh':
        return 'assets/images/bg_subuh.webp';
      case 'dzuhur':
        return 'assets/images/bg_zuhur.webp';
      case 'ashar':
        return 'assets/images/bg_ashar.webp';
      case 'maghrib':
        return 'assets/images/bg_maghrib.webp';
      case 'isya':
        return 'assets/images/bg_isya.webp';
      default:
        return 'assets/images/bg_zuhur.webp';
    }
  }

  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });

    // Tips Sira berbeda untuk tiap tab, jadi perpindahan tab ikut dilaporkan.
    SiraPendamping.instance.laporkanTabHome(index);

    // Angka runtutan disegarkan setiap kali tab berpindah: user bisa saja
    // baru menyelesaikan dzikir atau membaca beberapa ayat di tab lain.
    _loadRingkasanStreak();
  }

  void _openSettings() {
    context.push(AppRoutes.settings);
  }

  void _openAbout() {
    context.push(AppRoutes.about);
  }

  // ===== Fawaidh dibuka sebagai layar baru (bukan tab lagi) =====
  void _openFawaidhScreen() {
    context.push(AppRoutes.fawaidh).then((_) {
      // Segarkan daftar fawaidh di home setelah user kembali.
      _loadFawaidhHome();
    });
  }

  /// Membuka halaman BACA langsung dari kartu di beranda.
  ///
  /// Sebelumnya kartu ini membuka daftar, sehingga pembaca yang sudah tertarik
  /// pada satu judul masih harus mencarinya lagi di daftar. Datanya sudah ada
  /// di tangan, jadi langsung saja dibuka.
  void _bukaFawaidhDariHome(Map<String, dynamic> item) {
    final Object? id = item['id'];

    if (id == null) {
      _openFawaidhScreen();
      return;
    }

    context.push(AppRoutes.bacaFawaidh(id), extra: item);
  }

  // =====================================================================
  // LOGIKA KAJIAN WIDGET DI HOME
  // =====================================================================
  Kajian? _getFeaturedKajianHome() {
    final now = DateTime.now();
    final todayStr =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';

    final todayKajian =
        _homeKajianList.where((k) => k.tanggal == todayStr).toList()
          ..sort((a, b) => a.jamMulai.compareTo(b.jamMulai));

    if (todayKajian.isEmpty) return null;

    // 1. Cek yang sedang LIVE
    for (final k in todayKajian) {
      if (_isKajianOngoingHome(k)) return k;
    }

    // 2. Cek yang belum mulai
    final nowTime =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}';
    for (final k in todayKajian) {
      if (k.jamMulai.compareTo(nowTime) > 0) return k;
    }

    return null;
  }

  // 👇 FIX: Filter out kajian yang sudah lewat
  List<Kajian> _getOtherKajianHome(Kajian? featured) {
    final now = DateTime.now();
    final todayStr =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';

    final list = _homeKajianList.where((k) {
      // 1. Buang kajian yang tanggal-nya sudah lewat
      if (k.tanggal.compareTo(todayStr) < 0) return false;

      // 2. Buang featured dari list
      if (featured != null &&
          k.tanggal == featured.tanggal &&
          k.jamMulai == featured.jamMulai &&
          k.judul == featured.judul) {
        return false;
      }

      // 3. Kalau kajian hari ini, tapi jam selesai sudah lewat → skip
      if (k.tanggal == todayStr) {
        final nowTime =
            '${now.hour.toString().padLeft(2, '0')}:'
            '${now.minute.toString().padLeft(2, '0')}';
        if (k.jamSelesai.compareTo(nowTime) <= 0) return false;
      }

      return true;
    }).toList();

    // Sort ascending: tanggal dulu, lalu jam mulai
    list.sort((a, b) {
      final cmp = a.tanggal.compareTo(b.tanggal);
      if (cmp != 0) return cmp;
      return a.jamMulai.compareTo(b.jamMulai);
    });

    return list;
  }

  bool _hasKajianHariIniHome() {
    final now = DateTime.now();
    final todayStr =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    return _homeKajianList.any((k) => k.tanggal == todayStr);
  }

  bool _isKajianOngoingHome(Kajian kajian) {
    final now = DateTime.now();
    final today =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    if (kajian.tanggal != today) return false;

    final nowTime =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}';
    return nowTime.compareTo(kajian.jamMulai) >= 0 &&
        nowTime.compareTo(kajian.jamSelesai) <= 0;
  }

  /// Apakah kajian ini bisa langsung ditonton sekarang?
  ///
  /// Dua syarat, dan keduanya harus terpenuhi: jadwalnya sedang berlangsung
  /// DAN Insyira TV benar-benar sedang mengudara. Syarat kedua penting —
  /// jam jadwal yang sudah masuk belum tentu berarti siarannya ada, dan
  /// tanpa pemeriksaan itu pengguna akan dibawa ke pemutar yang kosong.
  bool _sedangLiveHome(Kajian kajian) =>
      _isKajianOngoingHome(kajian) && _liveVideos.isNotEmpty;

  /// Aksi saat kartu kajian di Home diketuk.
  ///
  /// Dua perilaku yang sengaja dibedakan:
  /// * Sedang live → langsung putar siarannya. Orang yang mengetuk kartu
  ///   bertanda LIVE memang mau menonton, jadi rincian hanya menambah satu
  ///   ketukan lagi.
  /// * Belum/sudah lewat/tidak ada siaran → buka rincian, sama seperti
  ///   perilaku kartu di halaman Kajian.
  void _bukaKajianHome(Kajian kajian) {
    if (_sedangLiveHome(kajian)) {
      _openYouTubeVideo(_liveVideos.first);
      return;
    }

    unawaited(bukaRincianKajian(context, kajian));
  }

  /// Membungkus kartu kajian dengan area ketuk.
  ///
  /// Dipisah dari kartunya supaya tampilan kartu tidak perlu diubah hanya
  /// untuk menambahkan ketukan — pola yang sama dipakai halaman Kajian.
  Widget _beriKetukKajianHome(Kajian kajian, Widget kartu) {
    final bool live = _sedangLiveHome(kajian);

    return Semantics(
      button: true,
      label: live
          ? 'Tonton siaran langsung ${kajian.judul}'
          : 'Buka rincian ${kajian.judul}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _bukaKajianHome(kajian),
        child: kartu,
      ),
    );
  }

  String _getMonthShortHome(String tanggal) {
    final bulan = [
      'JAN',
      'FEB',
      'MAR',
      'APR',
      'MEI',
      'JUN',
      'JUL',
      'AGU',
      'SEP',
      'OKT',
      'NOV',
      'DES',
    ];
    if (tanggal.length < 7) return '';
    final month = int.tryParse(tanggal.substring(5, 7)) ?? 1;
    return bulan[month - 1];
  }

  // =====================================================================
  // KOMPONEN SECTION HOME
  //
  // Semua section di halaman Home memakai komponen di bawah ini supaya
  // tampilannya seragam dengan halaman Kajian & Fawaidh (aksen bar emas,
  // tombol "Lihat Semua" berbentuk pill, loading & empty state sejenis).
  // =====================================================================

  /// Jarak antar section di halaman Home.
  static const double _sectionGap = 28;

  /// Jarak antara judul section dan kontennya.
  static const double _sectionHeaderGap = 14;

  /// Header section standar.
  ///
  /// [onSeeAll] opsional — kalau diisi, tombol "Lihat Semua" muncul sebagai
  /// pill yang seragam di sisi kanan.
  Widget _buildSectionHeader({
    required String title,
    IconData? icon,
    String? badge,
    VoidCallback? onSeeAll,
    bool highlight = false,
  }) {
    final goldColor = AppColors.getGoldLeaf(context);
    final textColor = AppColors.getTextPrimary(context);
    final subTextColor = AppColors.getOnSurfaceVariant(context);

    return Row(
      children: [
        // Aksen bar (motif yang sama dengan halaman Kajian/Fawaidh).
        Container(
          width: 4,
          height: 18,
          decoration: BoxDecoration(
            color: highlight ? goldColor : AppColors.getPrimaryText(context),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 10),
        if (icon != null) ...[
          Icon(icon, size: 17, color: highlight ? goldColor : subTextColor),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: highlight ? goldColor : textColor,
            ),
          ),
        ),
        if (badge != null) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: goldColor.withOpacity(0.15),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: goldColor.withOpacity(0.4)),
            ),
            child: Text(
              badge,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.bold,
                color: goldColor,
              ),
            ),
          ),
        ],
        if (onSeeAll != null) ...[
          const SizedBox(width: 8),
          _buildSeeAllButton(onSeeAll),
        ],
      ],
    );
  }

  /// Tombol "Lihat Semua" yang seragam di semua section Home.
  Widget _buildSeeAllButton(VoidCallback onPressed) {
    final goldColor = AppColors.getGoldLeaf(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: goldColor.withOpacity(0.12),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: goldColor.withOpacity(0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Lihat Semua',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: goldColor,
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 16, color: goldColor),
            ],
          ),
        ),
      ),
    );
  }

  /// Loading state yang seragam untuk section Home.
  Widget _buildSectionLoader(String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 26),
      child: Column(
        children: [
          SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(
              color: AppColors.getGoldLeaf(context),
              strokeWidth: 2.6,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.getOnSurfaceVariant(context),
            ),
          ),
        ],
      ),
    );
  }

  /// Empty state yang seragam untuk section Home.
  Widget _buildSectionEmptyNote(String text, {IconData? icon}) {
    final goldColor = AppColors.getGoldLeaf(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 18),
      decoration: BoxDecoration(
        color: AppColors.getSurfaceContainerLow(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.getSurfaceVariant(context)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon ?? Icons.info_outline_rounded,
            size: 18,
            color: goldColor.withOpacity(0.85),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: AppColors.getOnSurfaceVariant(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // =====================================================================
  // WIDGET: KAJIAN DI HOME
  // =====================================================================
  Widget _buildKajianHomeWidget() {
    final featured = _getFeaturedKajianHome();
    final others = _getOtherKajianHome(featured);
    final hasToday = _hasKajianHariIniHome();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          title: 'Jadwal Kajian',
          icon: Icons.event_note_rounded,
          onSeeAll: () => _onItemTapped(3),
        ),
        const SizedBox(height: _sectionHeaderGap),

        if (_isLoadingKajianHome)
          _buildSectionLoader('Memuat jadwal kajian...')
        else ...[
          if (featured != null)
            _beriKetukKajianHome(
              featured,
              _buildKajianHomeFeaturedCard(featured),
            )
          else
            _buildKajianHomeEmptyState(hasToday),

          if (others.isNotEmpty) ...[
            const SizedBox(height: 12),
            ...others
                .take(2)
                .map(
                  (k) =>
                      _beriKetukKajianHome(k, _buildKajianHomeRegularCard(k)),
                ),
          ],
        ],
      ],
    );
  }

  Widget _buildKajianHomeEmptyState(bool hasToday) {
    final surfaceColor = AppColors.getSurfaceContainerLow(context);
    final borderColor = AppColors.getSurfaceVariant(context);
    final goldColor = AppColors.getGoldLeaf(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          Icon(
            hasToday ? Icons.check_circle_outline : Icons.event_busy_outlined,
            size: 32,
            color: goldColor.withOpacity(0.7),
          ),
          const SizedBox(height: 10),
          Text(
            hasToday
                ? 'Tidak ada lagi kajian di hari ini'
                : 'Tidak ada kajian hari ini',
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildKajianHomeFeaturedCard(Kajian kajian) {
    final hasPhoto = kajian.fotoUstadz != null && kajian.fotoUstadz!.isNotEmpty;
    final isLive = _isKajianOngoingHome(kajian);

    final surfaceColor = AppColors.getSurfaceContainerLow(context);
    final borderColor = AppColors.getSurfaceVariant(context);
    final goldColor = AppColors.getGoldLeaf(context);
    final textColor = AppColors.getTextPrimary(context);
    final subTextColor = AppColors.getOnSurfaceVariant(context);
    final primaryColor = AppColors.getPrimaryText(context);
    final shadowOpacity = Theme.of(context).brightness == Brightness.dark
        ? 0.25
        : 0.1;

    final titleColor = hasPhoto ? Colors.white : textColor;
    final ustadzColor = hasPhoto ? _accentOnPhoto : primaryColor;
    final metaColor = hasPhoto ? _softWhite : subTextColor;
    final cardRadius = BorderRadius.circular(20);

    return Container(
      height: 200,
      decoration: BoxDecoration(
        borderRadius: cardRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(shadowOpacity),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: cardRadius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // BACKGROUND (dijamin full-bleed, tidak ada sisa kosong/putih)
            if (hasPhoto)
              KajianCardBackground(photoUrl: kajian.fotoUstadz)
            else
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [borderColor, surfaceColor],
                  ),
                ),
              ),

            // OVERLAY GELAP
            if (hasPhoto)
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withOpacity(0.1),
                      Colors.black.withOpacity(0.85),
                    ],
                  ),
                ),
              ),

            // CONTENT
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: isLive
                              ? goldColor
                              : (hasPhoto
                                    ? Colors.black.withOpacity(0.55)
                                    : goldColor.withOpacity(0.15)),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isLive
                                  ? Icons.play_arrow_rounded
                                  : Icons.schedule,
                              color: isLive
                                  ? const Color(0xFF00120B)
                                  : (hasPhoto ? _accentOnPhoto : goldColor),
                              size: 14,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isLive ? 'LIVE' : 'SEGERA',
                              style: TextStyle(
                                color: isLive
                                    ? const Color(0xFF00120B)
                                    : (hasPhoto ? _accentOnPhoto : goldColor),
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: hasPhoto
                              ? Colors.black.withOpacity(0.4)
                              : Colors.black.withOpacity(0.15),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.bookmark_add_outlined,
                          color: hasPhoto ? _accentOnPhoto : textColor,
                          size: 16,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    kajian.judul,
                    style: TextStyle(
                      color: titleColor,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      height: 1.2,
                      shadows: hasPhoto
                          ? const [
                              Shadow(
                                color: Colors.black54,
                                blurRadius: 4,
                                offset: Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.person_outline, color: ustadzColor, size: 14),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          kajian.ustadz,
                          style: TextStyle(
                            color: ustadzColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.schedule, color: metaColor, size: 12),
                      const SizedBox(width: 4),
                      Text(
                        '${kajian.jamMulai} - ${kajian.jamSelesai}',
                        style: TextStyle(color: metaColor, fontSize: 11),
                      ),
                      const SizedBox(width: 10),
                      Icon(
                        Icons.location_on_outlined,
                        color: metaColor,
                        size: 12,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          kajian.lokasi,
                          style: TextStyle(color: metaColor, fontSize: 11),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // 👇 BORDER OVERLAY (di atas gambar, biar gambar full-bleed)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: cardRadius,
                    border: Border.all(color: borderColor),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKajianHomeRegularCard(Kajian kajian) {
    final hasPhoto = kajian.fotoUstadz != null && kajian.fotoUstadz!.isNotEmpty;

    final borderColor = AppColors.getSurfaceVariant(context);
    final goldColor = AppColors.getGoldLeaf(context);
    final textColor = AppColors.getTextPrimary(context);
    final subTextColor = AppColors.getOnSurfaceVariant(context);
    final primaryColor = AppColors.getPrimaryText(context);
    final shadowOpacity = Theme.of(context).brightness == Brightness.dark
        ? 0.25
        : 0.1;

    final titleColor = hasPhoto ? Colors.white : textColor;
    final ustadzColor = hasPhoto ? _accentOnPhoto : subTextColor;
    final metaColor = hasPhoto ? _softWhite : subTextColor;
    final cardRadius = BorderRadius.circular(14);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      height: 90,
      decoration: BoxDecoration(
        borderRadius: cardRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(shadowOpacity),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: cardRadius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // BACKGROUND (dijamin full-bleed, tidak ada sisa kosong/putih)
            KajianCardBackground(
              photoUrl: hasPhoto ? kajian.fotoUstadz : null,
              overlayOpacity: hasPhoto ? 0.6 : 0,
              plainBaseColor: AppColors.getSurfaceContainerLow(context),
            ),

            // CONTENT
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: hasPhoto
                          ? Colors.black.withOpacity(0.5)
                          : borderColor,
                      borderRadius: BorderRadius.circular(10),
                      border: hasPhoto
                          ? Border.all(color: Colors.white.withOpacity(0.2))
                          : null,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          kajian.tanggal.length >= 10
                              ? kajian.tanggal.substring(8, 10)
                              : '--',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: hasPhoto ? Colors.white : textColor,
                          ),
                        ),
                        Text(
                          _getMonthShortHome(kajian.tanggal),
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: goldColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          kajian.judul,
                          style: TextStyle(
                            color: titleColor,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            height: 1.2,
                            shadows: hasPhoto
                                ? const [
                                    Shadow(
                                      color: Colors.black45,
                                      blurRadius: 3,
                                    ),
                                  ]
                                : null,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          kajian.ustadz,
                          style: TextStyle(color: ustadzColor, fontSize: 11),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(Icons.schedule, color: goldColor, size: 11),
                            const SizedBox(width: 3),
                            Text(
                              '${kajian.jamMulai} - ${kajian.jamSelesai}',
                              style: TextStyle(
                                color: metaColor,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.bookmark_border,
                    color: hasPhoto
                        ? _accentOnPhoto.withOpacity(0.7)
                        : primaryColor,
                    size: 20,
                  ),
                ],
              ),
            ),

            // 👇 BORDER OVERLAY
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: cardRadius,
                    border: Border.all(color: borderColor),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =====================================================================
  // BUILD
  // =====================================================================
  @override
  Widget build(BuildContext context) {
    // LayoutBuilder dipakai supaya tata letak bisa menyesuaikan lebar
    // jendela — di browser lebarnya bisa berubah kapan saja (resize atau
    // memutar layar), beda dengan HP yang lebarnya tetap.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints batas) => _buildScaffold(
        context,
        layarLebar: batas.maxWidth >= kBreakpointDesktop,
      ),
    );
  }

  /// Kerangka utama: AppBar + menu (samping di layar lebar, bawah di HP).
  Widget _buildScaffold(BuildContext context, {required bool layarLebar}) {
    return layarLebar
        ? _buildScaffoldLayarLebar(context)
        : _buildScaffoldHp(context);
  }

  /// Kerangka untuk layar lebar.
  ///
  /// Dipakai bentuk aplikasi desktop: sidebar sendiri di kiri (memuat nama
  /// aplikasi + menu), dan bilah judul di atas isi. AppBar bawaan tidak
  /// dipakai karena nama aplikasi sudah ada di sidebar — kalau keduanya
  /// dipakai, namanya tampil dobel.
  Widget _buildScaffoldLayarLebar(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Row(
        children: <Widget>[
          AppSidebar(selectedIndex: _selectedIndex, onPilihTab: _onItemTapped),
          Expanded(
            child: Column(
              children: <Widget>[
                DesktopTopBar(
                  judul: kNavDestinations[_selectedIndex].label,
                  aksi: <Widget>[
                    IconButton(
                      tooltip: 'Notifikasi',
                      icon: Icon(
                        Icons.notifications_none,
                        color: AppColors.getPrimaryText(context),
                        size: 26,
                      ),
                      onPressed: () => showNotificationCenter(context),
                    ),
                  ],
                ),
                Expanded(child: _buildTabContent()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Kerangka untuk HP — bentuk lama, sengaja tidak diubah.
  Widget _buildScaffoldHp(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(
          context,
        ).scaffoldBackgroundColor.withOpacity(0.95),
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        leading: IconButton(
          icon: Icon(
            Icons.menu,
            color: AppColors.getPrimaryText(context),
            size: 28,
          ),
          onPressed: () {
            _scaffoldKey.currentState?.openDrawer();
          },
        ),
        leadingWidth: 56,
        title: Text(
          'Insyira',
          style: TextStyle(
            color: AppColors.getPrimaryText(context),
            fontWeight: FontWeight.bold,
            fontSize: 24,
            letterSpacing: -0.5,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Notifikasi',
            icon: Icon(
              Icons.notifications_none,
              color: AppColors.getPrimaryText(context),
              size: 28,
            ),
            onPressed: () => showNotificationCenter(context),
          ),
          const SizedBox(width: 8),
        ],
      ),
      drawer: Drawer(
        // Sudut kanan dibulatkan supaya panelnya terlihat seperti lembaran yang
        // menyembul dari tepi, bukan kotak penuh yang mentok ke tepi layar.
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(20)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _buildKepalaDrawer(context),

            // Bagian tengah dibiarkan bisa digulir, dan kakinya ditempel di
            // bawah. Dulu isinya hanya `ListView`, sehingga setelah dua baris
            // menu sisanya jadi ruang kosong panjang yang menggantung.
            Expanded(
              child: Stack(
                children: <Widget>[
                  // Hiasan samar di tengah ruang kosong.
                  //
                  // Isi panel ini memang cuma dua menu, jadi sisanya lapang.
                  // Tanpa hiasan, lapang itu terbaca sebagai "belum selesai";
                  // dengan hiasan samar, ruangnya terlihat sengaja dibiarkan
                  // lega — sama seperti sampul dalam sebuah buku.
                  Center(
                    child: Icon(
                      Icons.mosque,
                      size: 130,
                      color: AppColors.getPrimaryText(
                        context,
                      ).withValues(alpha: 0.07),
                    ),
                  ),
                  ListView(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
                    children: <Widget>[
                      // Menu ini HANYA muncul untuk akun yang terdaftar sebagai
                      // ustadz. Pemeriksaannya dari data lokal (bukan ke server),
                      // jadi tidak menambah waktu buka panel.
                      FutureBuilder<bool>(
                        future: AuthService().isUstadz(),
                        builder:
                            (
                              BuildContext context,
                              AsyncSnapshot<bool> keadaan,
                            ) {
                              if (keadaan.data != true) {
                                return const SizedBox.shrink();
                              }

                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _buildBarisDrawer(
                                  context,
                                  ikon: Icons.edit_note_rounded,
                                  label: 'Fawaidh Saya',
                                  onTap: () {
                                    // Router diambil LEBIH DULU. Setelah
                                    // `Navigator.pop`, panelnya sedang ditutup
                                    // dan konteks di dalamnya belum tentu masih
                                    // bisa dipakai untuk mencari router.
                                    final GoRouter router = GoRouter.of(
                                      context,
                                    );
                                    Navigator.pop(context);
                                    router.push(AppRoutes.fawaidhSaya);
                                  },
                                ),
                              );
                            },
                      ),
                      _buildBarisDrawer(
                        context,
                        ikon: Icons.settings_rounded,
                        label: 'Pengaturan',
                        onTap: () {
                          Navigator.pop(context);
                          _openSettings();
                        },
                      ),
                      const SizedBox(height: 8),
                      _buildBarisDrawer(
                        context,
                        ikon: Icons.info_rounded,
                        label: 'Tentang',
                        onTap: () {
                          Navigator.pop(context);
                          _openAbout();
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),

            _buildKakiDrawer(context),
          ],
        ),
      ),
      body: _buildTabContent(),
      bottomNavigationBar: _buildBottomNav(context),
    );
  }

  /// Isi tab — dibatasi lebarnya supaya tidak melar di monitor lebar.
  ///
  /// Catatan: `_buildBodyContent()` HARUS tetap menjadi anak langsung
  /// dari AnimatedSwitcher, karena kunci (ValueKey) di dalamnya yang
  /// membuat animasi perpindahan tab jalan.
  Widget _buildTabContent() {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kMaxContentWidth),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          transitionBuilder: (Widget child, Animation<double> animation) {
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0.0, 0.05),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: _buildBodyContent(),
        ),
      ),
    );
  }

  /// Menu bawah untuk HP.
  /// Kepala panel hamburger: logo, nama aplikasi, dan garis emas pemisah.
  Widget _buildKepalaDrawer(BuildContext context) {
    final bool modeGelap = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        // Di mode gelap kepala ini TIDAK boleh memakai hijau yang terlalu tua:
        // warnanya jadi nyaris sama dengan badan panelnya, sehingga batas
        // antara kepala dan isinya tidak terlihat.
        color: modeGelap ? const Color(0xFF0A4635) : const Color(0xFF00695C),
        // Garis emas tipis sebagai pemisah — sekaligus warna khas aplikasi.
        border: Border(
          bottom: BorderSide(
            color: AppColors.getGoldLeaf(context).withValues(alpha: 0.55),
            width: 3,
          ),
        ),
      ),
      // Panel ini menutupi bagian paling atas layar, jadi isinya harus diberi
      // jarak supaya tidak tertutup bilah status di HP.
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.18),
                ),
                child: const Icon(Icons.mosque, color: Colors.white, size: 28),
              ),
              const SizedBox(height: 14),
              const Text(
                'Insyira',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                  letterSpacing: -0.4,
                ),
              ),
              const Text(
                'Muslim App',
                style: TextStyle(color: Colors.white70, fontSize: 13.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Satu baris menu di panel hamburger, berbentuk kartu seperti kartu di
  /// halaman lain — bukan baris polos tanpa bentuk.
  Widget _buildBarisDrawer(
    BuildContext context, {
    required IconData ikon,
    required String label,
    required VoidCallback onTap,
  }) {
    final Color aksen = AppColors.getPrimaryText(context);
    final Color teks = AppColors.getTextPrimary(context);
    final Color redup = AppColors.getOnSurfaceVariant(context);

    return Material(
      color: AppColors.getSurfaceVariant(context),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          child: Row(
            children: <Widget>[
              Icon(ikon, size: 21, color: aksen),
              const SizedBox(width: 15),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: teks,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 20, color: redup),
            ],
          ),
        ),
      ),
    );
  }

  /// Kaki panel hamburger.
  ///
  /// Bukan hiasan kosong: tanpa ini, sisa ruang di bawah menu tergantung jadi
  /// bidang kosong memanjang dan panelnya terlihat belum selesai.
  Widget _buildKakiDrawer(BuildContext context) {
    final Color redup = AppColors.getOnSurfaceVariant(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Divider(color: Theme.of(context).dividerColor, height: 1),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Icon(
                Icons.auto_awesome,
                size: 15,
                color: AppColors.getGoldLeaf(context),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Sahabat ibadah kaum muslimin',
                  style: TextStyle(color: redup, fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNav(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: BottomNavigationBar(
        backgroundColor: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF00120B)
            : Colors.white,
        type: BottomNavigationBarType.fixed,
        currentIndex: _selectedIndex,
        onTap: _onItemTapped,
        selectedItemColor: AppColors.getGoldLeaf(context),
        unselectedItemColor: AppColors.getOnSurfaceVariant(context),
        showUnselectedLabels: true,
        items: <BottomNavigationBarItem>[
          for (final NavDestination tujuan in kNavDestinations)
            BottomNavigationBarItem(
              icon: Icon(tujuan.icon),
              label: tujuan.label,
            ),
        ],
      ),
    );
  }

  Widget _buildBodyContent() {
    switch (_selectedIndex) {
      case 0:
        return SingleChildScrollView(
          key: const ValueKey(0),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildPrayerTimeHeader(),
              const SizedBox(height: 22),
              // Pengumuman dari pengurus sudah tidak dipakai (Okt 2026) — Sira
              // yang kini menyapa pengguna di halaman ini. Komponennya masih
              // tersimpan di `widgets/pengumuman_banner.dart` kalau nanti
              // diperlukan lagi.
              _buildMenuGrid(),
              const SizedBox(height: _sectionGap),
              _buildRuntutanHarian(),
              const SizedBox(height: _sectionGap),
              _buildKajianHomeWidget(),
              const SizedBox(height: _sectionGap),
              _buildFawaidhHome(),
              const SizedBox(height: _sectionGap),
              _buildLanjutMembaca(),
              const SizedBox(height: _sectionGap),
              _buildKajianOnline(),
              const SizedBox(height: _sectionGap),
              _buildSaluranLive(),
              const SizedBox(height: 40),
            ],
          ),
        );
      case 1:
        return const QuranScreen(key: ValueKey(1));
      case 2:
        return const QiblaScreen(key: ValueKey(2));
      case 3:
        return const KajianScreen(key: ValueKey(3));
      case 4:
        return const DzikirScreen(key: ValueKey(4));
      default:
        return Center(
          key: const ValueKey('error'),
          child: Text(
            'Halaman tidak ditemukan',
            style: TextStyle(color: AppColors.getTextPrimary(context)),
          ),
        );
    }
  }

  // --- WIDGET RUNTUTAN HARIAN ---
  /// Kartu runtutan dzikir 🔥 & baca Al-Qur'an 📖.
  ///
  /// Selama datanya belum selesai dibaca, kartunya tidak ditampilkan sama
  /// sekali — lebih baik tidak muncul sekejap lalu berubah, daripada
  /// menampilkan "0 hari" yang belum tentu benar.
  Widget _buildRuntutanHarian() {
    final RingkasanStreak? ringkasan = _ringkasanStreak;
    if (ringkasan == null) return const SizedBox.shrink();

    return StreakCard(
      ringkasan: ringkasan,
      padaKetuk: (bool keDzikir) => _onItemTapped(keDzikir ? 4 : 1),
    );
  }

  // --- WIDGET HEADER SHOLAT ---
  Widget _buildPrayerTimeHeader() {
    String nextPrayerTimeString = "--:--";
    String nextPrayerNameString = "Memuat...";

    final target = _waktuSholatBerikutnya;
    if (target != null && _nextPrayer != null && _nextPrayer != Prayer.none) {
      nextPrayerTimeString = DateFormat('HH:mm').format(target);
      nextPrayerNameString = _getPrayerName(_nextPrayer!);
      // Setelah Isya, sholat berikutnya adalah Subuh BESOK. Diberi tanda supaya
      // tidak dikira jadwal hari ini.
      if (_berikutnyaBesok) {
        nextPrayerNameString = "$nextPrayerNameString (besok)";
      }
    } else if (_prayerTimes == null && _lokasiBermasalah) {
      // Bukan "sedang memuat" — GPS/lokasi memang belum bisa dipakai.
      nextPrayerNameString = "Jadwal tidak tersedia";
    }

    return KartuJadwalBeranda(
      onLihatSemua: () => _onItemTapped(3),
      namaLokasi: _jadwalRutin.namaLokasi,
      teaser: _jadwalRutin.spesialTerdekatDiLuar(
        JadwalRutinService.awalMinggu(DateTime.now()),
      ),
      hari: _susunHariKajian(),
      slideSholat: SingleChildScrollView(
        // Sama seperti slide kajian: kalau isinya sedikit lebih tinggi dari
        // jatah (huruf sistem besar, baris waktu sholat yang tinggi), isinya
        // bisa digulir — bukan terpotong.
        physics: const ClampingScrollPhysics(),
        child: Column(
          children: [
            Container(
              // `minHeight`, bukan `height` tetap: saat GPS belum aktif,
              // keterangan "Jadwal tidak tersedia" + nama lokasi lebih panjang
              // sehingga isi melebihi 160 dan memunculkan garis overflow.
              constraints: const BoxConstraints(minHeight: 160),
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(20),
                  topRight: Radius.circular(20),
                ),
                image: DecorationImage(
                  image: AssetImage(_getBackgroundMap()),
                  fit: BoxFit.cover,
                ),
              ),
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.5),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              'SHALAT SELANJUTNYA',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            nextPrayerNameString,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                              shadows: [
                                Shadow(
                                  color: Colors.black,
                                  blurRadius: 4,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            nextPrayerTimeString,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                              shadows: [
                                Shadow(
                                  color: Colors.black,
                                  blurRadius: 4,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            _countdownText,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              shadows: [
                                Shadow(
                                  color: Colors.black,
                                  blurRadius: 4,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on,
                        color: Colors.white,
                        size: 16,
                        shadows: [
                          Shadow(
                            color: Colors.black,
                            blurRadius: 4,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _locationName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          shadows: [
                            Shadow(
                              color: Colors.black,
                              blurRadius: 4,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            JadwalSholatRow(waktu: _prayerTimes, aktif: _activePrayer),
          ],
        ),
      ),
    );
  }

  // --- MENU GRID (4 BUTTON) ---
  Widget _buildMenuGrid() {
    final List<Widget> menu = <Widget>[
      _buildMenuItem(Icons.menu_book, 'Al-Quran', () => _onItemTapped(1)),
      _buildMenuItem(Icons.explore, 'Qibla', () => _onItemTapped(2)),
      _buildMenuItem(Icons.event_note, 'Kajian', () => _onItemTapped(3)),
      _buildMenuItem(Icons.auto_awesome, 'Dhikr', () => _onItemTapped(4)),
    ];

    // Jumlah kolom mengikuti lebar yang tersedia. Di HP dua kolom sudah
    // pas, tapi di laptop dua kotak selebar itu hanya berisi satu ikon
    // kecil sehingga terlihat kosong — di sana dipakai empat kolom.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints batas) {
        const double jarak = 15;
        final int kolom = batas.maxWidth >= 700 ? 4 : 2;

        return Column(
          children: <Widget>[
            for (int mulai = 0; mulai < menu.length; mulai += kolom)
              Padding(
                padding: EdgeInsets.only(top: mulai == 0 ? 0 : jarak),
                child: Row(
                  children: <Widget>[
                    for (int i = mulai; i < mulai + kolom; i++) ...<Widget>[
                      if (i > mulai) const SizedBox(width: jarak),
                      // Slot kosong pada baris terakhir dibiarkan
                      // transparan supaya lebarnya tetap sejajar.
                      Expanded(
                        child: i < menu.length
                            ? menu[i]
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildMenuItem(IconData icon, String title, VoidCallback onTap) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.getSurfaceContainerLow(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.getSurfaceVariant(context)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.2),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.getSurfaceVariant(context),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    color: AppColors.getGoldLeaf(context),
                    size: 28,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  style: TextStyle(
                    color: AppColors.getTextPrimary(context),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // --- SECTION FAWAIDH ASATIDZ (data real dari API /fawaidh) ---
  Widget _buildFawaidhHome() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          title: 'Fawaidh Asatidz',
          icon: Icons.auto_stories_rounded,
          badge: _homeFawaidhList.isEmpty ? null : '${_homeFawaidhList.length}',
          onSeeAll: _openFawaidhScreen,
        ),
        const SizedBox(height: _sectionHeaderGap),
        if (_isLoadingFawaidhHome)
          _buildFawaidhHomeLoading()
        else if (_homeFawaidhList.isEmpty)
          _buildFawaidhHomeEmpty()
        else
          ..._homeFawaidhList.take(3).map(_buildFawaidhHomeCard),
      ],
    );
  }

  Widget _buildFawaidhHomeCard(Map<String, dynamic> item) {
    final goldColor = AppColors.getGoldLeaf(context);
    final textColor = AppColors.getTextPrimary(context);
    final subTextColor = AppColors.getOnSurfaceVariant(context);

    final judul = (item['judul'] ?? 'Tanpa Judul').toString();
    final penulis = (item['penulis'] ?? 'Anonim').toString();
    final isi = (item['isi'] ?? '').toString().trim();

    return GestureDetector(
      onTap: () => _bukaFawaidhDariHome(item),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: AppColors.getSurfaceContainerLow(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.getSurfaceVariant(context)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(
                Theme.of(context).brightness == Brightness.dark ? 0.2 : 0.06,
              ),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Aksen emas di sisi kiri
                Container(width: 4, color: goldColor),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.getSurfaceVariant(context),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                Icons.auto_stories_outlined,
                                size: 18,
                                color: goldColor,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                judul,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  height: 1.3,
                                  color: textColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (isi.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            isi,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: subTextColor,
                              height: 1.5,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 10,
                              backgroundColor: goldColor.withOpacity(0.18),
                              child: Text(
                                penulis.isNotEmpty
                                    ? penulis.characters.first.toUpperCase()
                                    : '?',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: goldColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                penulis,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: subTextColor,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right,
                              size: 18,
                              color: subTextColor,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFawaidhHomeLoading() {
    return Column(
      children: List.generate(
        2,
        (i) => Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.getSurfaceContainerLow(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.getSurfaceVariant(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _skeletonBar(width: 160, height: 14),
              const SizedBox(height: 12),
              _skeletonBar(width: double.infinity, height: 10),
              const SizedBox(height: 8),
              _skeletonBar(width: 220, height: 10),
            ],
          ),
        ),
      ),
    );
  }

  Widget _skeletonBar({required double width, required double height}) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppColors.getSurfaceVariant(context),
        borderRadius: BorderRadius.circular(6),
      ),
    );
  }

  Widget _buildFawaidhHomeEmpty() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.getSurfaceContainerLow(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.getSurfaceVariant(context)),
      ),
      child: Column(
        children: [
          Icon(
            _errorFawaidhHome.isEmpty
                ? Icons.menu_book_outlined
                : Icons.cloud_off_rounded,
            color: AppColors.getGoldLeaf(context),
            size: 32,
          ),
          const SizedBox(height: 12),
          Text(
            _errorFawaidhHome.isEmpty
                ? 'Belum ada fawaidh yang dibagikan'
                : _errorFawaidhHome,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.getOnSurfaceVariant(context),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () {
              setState(() => _isLoadingFawaidhHome = true);
              _loadFawaidhHome();
            },
            icon: Icon(
              Icons.refresh,
              size: 18,
              color: AppColors.getGoldLeaf(context),
            ),
            label: Text(
              'Muat ulang',
              style: TextStyle(color: AppColors.getGoldLeaf(context)),
            ),
          ),
        ],
      ),
    );
  }

  // --- WIDGET LANJUT MEMBACA ---
  Widget _buildLanjutMembaca() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          title: 'Lanjut Membaca',
          icon: Icons.bookmark_outline_rounded,
          onSeeAll: () => _onItemTapped(1),
        ),
        const SizedBox(height: _sectionHeaderGap),
        FutureBuilder<SharedPreferences>(
          future: SharedPreferences.getInstance(),
          builder: (context, snapshot) {
            String? freshSurah = lastReadSurah;
            int? freshNumber = lastReadSurahNumber;
            int? freshAyat = lastReadAyat;
            String? freshMode = lastReadMode;
            int? freshPage = lastReadMushafPage;

            if (snapshot.hasData) {
              freshSurah =
                  snapshot.data!.getString('last_surah_name') ?? lastReadSurah;
              freshNumber =
                  snapshot.data!.getInt('last_surah_number') ??
                  lastReadSurahNumber;
              freshAyat = snapshot.data!.getInt('last_ayat') ?? lastReadAyat;
              freshMode =
                  snapshot.data!.getString('last_read_mode') ?? lastReadMode;
              freshPage =
                  snapshot.data!.getInt('last_mushaf_page') ??
                  lastReadMushafPage;
            }

            final bool isMushaf = freshMode == 'mushaf';
            final bool hasBookmark =
                freshNumber != null &&
                (isMushaf ? freshPage != null : freshAyat != null);

            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                if (hasBookmark) {
                  // Alamatnya ikut berubah jadi /surah/{nomor} sehingga bisa
                  // dibagikan dan tahan refresh.
                  context
                      .push(
                        AppRoutes.surahDetail(
                          nomorSurah: freshNumber!,
                          ayat: isMushaf ? null : freshAyat,
                          mode: isMushaf ? 'mushaf' : null,
                          mushafPage: isMushaf ? freshPage : null,
                        ),
                      )
                      .then((_) => _loadLastRead());
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: const Text(
                        'Belum ada ayat yang ditandai 🔖',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      backgroundColor: const Color(0xFF904D00),
                      behavior: SnackBarBehavior.floating,
                      margin: EdgeInsets.only(
                        bottom: MediaQuery.of(context).size.height - 100,
                        left: 20,
                        right: 20,
                      ),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.getSurfaceContainerLow(context),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.getSurfaceVariant(context),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.2),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 45,
                      height: 45,
                      decoration: BoxDecoration(
                        color: AppColors.getSurfaceVariant(context),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Center(
                        child: Text(
                          isMushaf && hasBookmark
                              ? freshPage.toString()
                              : (freshNumber != null
                                    ? freshNumber.toString()
                                    : '-'),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.getTextPrimary(context),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isMushaf && hasBookmark
                                ? 'Halaman $freshPage'
                                : (freshSurah ?? 'Belum ada bacaan'),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.getTextPrimary(context),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            !hasBookmark
                                ? 'Mulai membaca Al-Quran'
                                : (isMushaf
                                      ? (freshSurah ?? '')
                                      : 'Ayat $freshAyat'),
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.getOnSurfaceVariant(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_ios,
                      color: AppColors.getGoldLeaf(context),
                      size: 16,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  // --- WIDGET KAJIAN ONLINE (4 VIDEO TERBARU) ---
  Widget _buildKajianOnline() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          title: 'Kajian Online',
          icon: Icons.play_circle_outline_rounded,
          badge: _latestVideos.isEmpty ? null : '${_latestVideos.length}',
          onSeeAll: () => _onItemTapped(3),
        ),
        const SizedBox(height: _sectionHeaderGap),
        if (_isLoadingVideos)
          _buildSectionLoader('Memuat video kajian...')
        else if (_latestVideos.isEmpty)
          _buildSectionEmptyNote(
            'Belum ada video kajian terbaru.',
            icon: Icons.video_library_outlined,
          )
        else
          SizedBox(
            height: 200,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _latestVideos.length,
              separatorBuilder: (context, index) => const SizedBox(width: 16),
              itemBuilder: (context, index) {
                final video = _latestVideos[index];
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _openYouTubeVideo(video),
                  child: Container(
                    width: 260,
                    decoration: BoxDecoration(
                      color: AppColors.getSurfaceContainerLow(context),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.getSurfaceVariant(context),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.2),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Stack(
                          children: [
                            Container(
                              height: 110,
                              width: double.infinity,
                              decoration: BoxDecoration(
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(16),
                                ),
                                image: video.thumbnailUrl.isNotEmpty
                                    ? DecorationImage(
                                        image: NetworkImage(video.thumbnailUrl),
                                        fit: BoxFit.cover,
                                      )
                                    : null,
                                color: AppColors.getSurfaceVariant(context),
                              ),
                              child: video.thumbnailUrl.isEmpty
                                  ? Center(
                                      child: Icon(
                                        Icons.video_library,
                                        color: AppColors.getGoldLeaf(context),
                                        size: 40,
                                      ),
                                    )
                                  : null,
                            ),
                            // Badge tombol play: penanda kalau di-tap langsung
                            // membuka video ini di YouTube.
                            Positioned.fill(
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.all(7),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.55),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white.withOpacity(0.7),
                                      width: 1.5,
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 22,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                video.title,
                                style: TextStyle(
                                  color: AppColors.getTextPrimary(context),
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  height: 1.2,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                video.channelTitle,
                                style: TextStyle(
                                  color: AppColors.getOnSurfaceVariant(context),
                                  fontSize: 12,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  // --- WIDGET SALURAN LIVE ---
  Widget _buildSaluranLive() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          title: 'Saluran Live',
          icon: Icons.podcasts_rounded,
          highlight: _liveVideos.isNotEmpty,
          onSeeAll: _openYouTubeChannel,
        ),
        const SizedBox(height: _sectionHeaderGap),
        if (_isLoadingVideos)
          _buildSectionLoader('Memuat siaran langsung...')
        else if (_liveVideos.isEmpty)
          _buildSectionEmptyNote(
            'Tidak ada siaran langsung saat ini.',
            icon: Icons.podcasts_outlined,
          )
        else
          SizedBox(
            height: 140,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _liveVideos.length,
              separatorBuilder: (context, index) => const SizedBox(width: 16),
              itemBuilder: (context, index) {
                final video = _liveVideos[index];
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _openYouTubeVideo(video),
                  child: Container(
                    width: 220,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.getSurfaceVariant(context),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.2),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                      image: video.thumbnailUrl.isNotEmpty
                          ? DecorationImage(
                              image: NetworkImage(video.thumbnailUrl),
                              fit: BoxFit.cover,
                              colorFilter: ColorFilter.mode(
                                Colors.black.withOpacity(0.5),
                                BlendMode.darken,
                              ),
                            )
                          : null,
                      color: AppColors.getSurfaceVariant(context),
                    ),
                    child: Stack(
                      children: [
                        Positioned(
                          top: 12,
                          left: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.redAccent,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.circle,
                                  color: Colors.white,
                                  size: 8,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Live',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 40,
                          left: 12,
                          right: 12,
                          child: Text(
                            video.title,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              shadows: [
                                Shadow(
                                  color: Colors.black,
                                  blurRadius: 4,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
