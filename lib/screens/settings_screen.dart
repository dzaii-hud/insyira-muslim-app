import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../main.dart';
import '../app_info.dart';
import '../router/app_router.dart';
import '../services/auth_service.dart';
import '../services/notification_service.dart';
import '../services/sira_pendamping.dart';
import '../services/streak_service.dart';
import '../services/widget_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_shell.dart';
import '../widgets/responsive_content.dart';
import '../widgets/sira_mascot.dart';
import '../widgets/sira_obrolan_sheet.dart';
import '../widgets/sira_pengenalan.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isDarkMode = true;
  bool _enableAzan = true;

  /// Apakah adzan dibunyikan. `false` = notifikasi + getar saja.
  bool _suaraAdzan = true;
  bool _pengingatDzikir = true;
  bool _pengingatKajian = true;
  bool _pengingatRuntutan = true;

  // Widget layar utama — pengguna boleh memilih salah satu atau keduanya.
  bool _widgetSholat = true;
  bool _widgetKajian = true;

  /// Apakah maskot pendamping (Sira) ditampilkan.
  bool _siraAktif = true;
  final NotificationService _notificationService = NotificationService();
  final StreakService _streakService = StreakService();

  /// Ringkasan kesiapan notifikasi (izin, jumlah alarm terdaftar, adzan
  /// berikutnya). Dipakai untuk menampilkan [NotificationStatus] di UI supaya
  /// masalah "adzan tidak berbunyi" bisa dilihat penyebabnya dari sini.
  NotificationStatus? _statusNotifikasi;

  /// Berapa pengingat jadwal kajian yang sedang terpasang. Ikut ditampilkan di
  /// kartu Status Notifikasi supaya user bisa memastikan pengingatnya benar-
  /// benar terpasang tanpa harus menunggu jam kajian tiba.
  int _jumlahPengingatKajian = 0;

  // ===== AKUN =====
  final AuthService _authService = AuthService();
  Map<String, dynamic>? _user;
  bool _isLoggedIn = false;
  bool _isLoggingOut = false;
  bool _isDeletingAccount = false;

  // ===== PLAYER ADZAN MANUAL =====
  final AudioPlayer _adzanPlayer = AudioPlayer();
  bool _isAdzanPlaying = false;
  bool _isAdzanLoading = false;
  Duration _adzanDuration = Duration.zero;
  Duration _adzanPosition = Duration.zero;

  @override
  void initState() {
    super.initState();
    _loadSettings();
    _loadAccount();
    _notificationService.init();
    _loadStatusNotifikasi();
    _setupAdzanPlayer();
  }

  /// Membaca ulang kesiapan notifikasi (izin + alarm yang terdaftar).
  Future<void> _loadStatusNotifikasi() async {
    try {
      final status = await _notificationService.getStatus();
      final jumlahKajian = await _notificationService.jumlahPengingatKajian();
      if (!mounted) return;
      setState(() {
        _statusNotifikasi = status;
        _jumlahPengingatKajian = jumlahKajian;
      });
    } catch (e) {
      debugPrint('Gagal memuat status notifikasi: $e');
    }
  }

  // ===================== AKUN & LOGOUT =====================
  Future<void> _loadAccount() async {
    final user = await _authService.getUser();
    final loggedIn = await _authService.isLoggedIn();
    if (!mounted) return;
    setState(() {
      _user = user;
      _isLoggedIn = loggedIn;
    });
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.getSurfaceContainerLow(dialogContext),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: AppColors.getSurfaceVariant(dialogContext)),
        ),
        title: Text(
          'Keluar Akun',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: AppColors.getTextPrimary(dialogContext),
          ),
        ),
        content: Text(
          'Yakin ingin keluar? Kamu masih bisa memakai aplikasi sebagai tamu.',
          style: TextStyle(
            color: AppColors.getOnSurfaceVariant(dialogContext),
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              'Batal',
              style: TextStyle(
                color: AppColors.getOnSurfaceVariant(dialogContext),
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              'Keluar',
              style: TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isLoggingOut = true);
    await _authService.logout();
    if (!mounted) return;
    setState(() => _isLoggingOut = false);

    // `go` mengganti seluruh riwayat, jadi setelah keluar user tidak bisa
    // menekan Back untuk kembali ke halaman pengaturan.
    context.go(AppRoutes.login);
  }

  /// Konfirmasi lalu hapus akun permanen.
  ///
  /// Dialognya sengaja menyebutkan apa saja yang ikut terhapus: App Review
  /// memeriksa apakah pengguna benar-benar diberi tahu konsekuensinya sebelum
  /// akun dihapus.
  Future<void> _confirmHapusAkun() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.getSurfaceContainerLow(dialogContext),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: AppColors.getSurfaceVariant(dialogContext)),
        ),
        title: Text(
          'Hapus Akun Permanen',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: AppColors.getTextPrimary(dialogContext),
          ),
        ),
        content: Text(
          'Akun dan seluruh data akunmu akan dihapus permanen: nama, email, '
          'runtutan dzikir, serta catatan fawaidh yang tersimpan di server. '
          'Tindakan ini tidak bisa dibatalkan.\n\n'
          'Kamu masih bisa memakai aplikasi sebagai tamu setelahnya.',
          style: TextStyle(
            color: AppColors.getOnSurfaceVariant(dialogContext),
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              'Batal',
              style: TextStyle(
                color: AppColors.getOnSurfaceVariant(dialogContext),
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              'Hapus Akun',
              style: TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isDeletingAccount = true;
      _isLoggingOut = true;
    });

    try {
      await _authService.hapusAkun();
      if (!mounted) return;
      setState(() {
        _isDeletingAccount = false;
        _isLoggingOut = false;
      });
      _showSnackBar('Akunmu sudah dihapus. Terima kasih sudah memakai Insyira.');
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _isDeletingAccount = false;
        _isLoggingOut = false;
      });
      _showSnackBar(e.message, isSuccess: false);
      return;
    } catch (e) {
      debugPrint('Gagal menghapus akun: $e');
      if (!mounted) return;
      setState(() {
        _isDeletingAccount = false;
        _isLoggingOut = false;
      });
      _showSnackBar('Akun gagal dihapus. Coba lagi nanti.', isSuccess: false);
      return;
    }

    if (!mounted) return;
    context.go(AppRoutes.login);
  }

  @override
  void dispose() {
    _adzanPlayer.dispose();
    super.dispose();
  }

  // ===================== MANUAL ADZAN PLAYER =====================
  void _setupAdzanPlayer() {
    _adzanPlayer.onDurationChanged.listen((d) {
      if (mounted) setState(() => _adzanDuration = d);
    });
    _adzanPlayer.onPositionChanged.listen((p) {
      if (mounted) setState(() => _adzanPosition = p);
    });
    _adzanPlayer.onPlayerStateChanged.listen((state) {
      if (mounted) {
        setState(() => _isAdzanPlaying = state == PlayerState.playing);
      }
    });
    _adzanPlayer.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _isAdzanPlaying = false;
          _adzanPosition = Duration.zero;
        });
      }
    });
  }

  Future<void> _toggleAdzanPreview() async {
    if (_isAdzanPlaying) {
      await _adzanPlayer.pause();
      return;
    }

    try {
      setState(() => _isAdzanLoading = true);

      // Kalau posisi sudah di akhir, ulangi dari awal.
      if (_adzanPosition >= _adzanDuration && _adzanDuration > Duration.zero) {
        await _adzanPlayer.stop();
      }

      if (_adzanPlayer.state == PlayerState.paused) {
        await _adzanPlayer.resume();
      } else {
        // File ada di pubspec: assets/audios/adzan.mp3
        await _adzanPlayer.play(AssetSource('audios/adzan.mp3'));
      }

      if (mounted) setState(() => _isAdzanLoading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isAdzanLoading = false;
        _isAdzanPlaying = false;
      });
      _showSnackBar(
        'Gagal memutar adzan: file audio tidak ditemukan.',
        isSuccess: false,
      );
    }
  }

  Future<void> _stopAdzanPreview() async {
    await _adzanPlayer.stop();
    if (mounted) {
      setState(() {
        _isAdzanPlaying = false;
        _adzanPosition = Duration.zero;
      });
    }
  }

  /// Kartu ringkasan kesiapan notifikasi.
  ///
  /// Dibuat karena keluhan "adzan tidak pernah berbunyi" sulit ditelusuri
  /// kalau aplikasi tidak pernah memberi tahu statusnya. Semua penyebab umum
  /// ditampilkan di sini: izin notifikasi, izin alarm presisi, dan berapa
  /// alarm adzan yang benar-benar terdaftar di sistem.
  Widget _buildKartuStatusNotifikasi() {
    if (!NotificationService.isSupported) return const SizedBox.shrink();

    final NotificationStatus? status = _statusNotifikasi;
    if (status == null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.getGoldLeaf(context),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Memeriksa status notifikasi...',
              style: TextStyle(
                color: AppColors.getOnSurfaceVariant(context),
                fontSize: 13,
              ),
            ),
          ],
        ),
      );
    }

    final bool adzanTerpasang = status.jumlahAdzanTerjadwal > 0;
    final bool semuaBeres =
        status.izinNotifikasi && status.izinAlarmPresisi && adzanTerpasang;

    final String? waktuBerikutnya = status.adzanBerikutnya == null
        ? null
        : '${status.adzanBerikutnya!.hour.toString().padLeft(2, '0')}:'
              '${status.adzanBerikutnya!.minute.toString().padLeft(2, '0')}';

    Widget baris({
      required String label,
      required String nilai,
      required bool baik,
    }) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              baik ? Icons.check_circle_rounded : Icons.error_rounded,
              size: 18,
              color: baik ? const Color(0xFF4CAF50) : const Color(0xFFE57373),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.getTextPrimary(context),
                    ),
                  ),
                  Text(
                    nilai,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: AppColors.getOnSurfaceVariant(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.health_and_safety_outlined,
                color: AppColors.getGoldLeaf(context),
                size: 20,
              ),
              const SizedBox(width: 12),
              Text(
                'Status Notifikasi',
                style: TextStyle(
                  color: AppColors.getTextPrimary(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          baris(
            label: 'Izin notifikasi',
            nilai: status.izinNotifikasi
                ? 'Aktif'
                : 'BELUM aktif — notifikasi tidak akan muncul',
            baik: status.izinNotifikasi,
          ),
          baris(
            label: 'Izin alarm presisi',
            nilai: status.izinAlarmPresisi
                ? 'Aktif — adzan tepat waktu'
                : 'Belum aktif — adzan bisa tertunda beberapa menit',
            baik: status.izinAlarmPresisi,
          ),
          baris(
            label: 'Alarm adzan terdaftar',
            nilai: adzanTerpasang
                ? '${status.jumlahAdzanTerjadwal} dari 5 waktu sholat'
                : 'Belum ada — buka halaman Home sekali supaya jadwal dihitung',
            baik: adzanTerpasang,
          ),
          if (waktuBerikutnya != null)
            baris(
              label: 'Adzan berikutnya',
              nilai: 'Perkiraan pukul $waktuBerikutnya',
              baik: true,
            ),

          // Hanya ditampilkan kalau memang ada pengingat terpasang. Kalau
          // tidak ada jadwal kajian dalam 30 hari ke depan, itu keadaan yang
          // NORMAL — bukan masalah yang perlu ditandai merah.
          if (_pengingatKajian && _jumlahPengingatKajian > 0)
            baris(
              label: 'Pengingat jadwal kajian',
              nilai: '$_jumlahPengingatKajian pengingat terpasang',
              baik: true,
            ),

          if (!status.izinNotifikasi || !status.izinAlarmPresisi)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!status.izinNotifikasi)
                    OutlinedButton.icon(
                      onPressed: () async {
                        await openAppSettings();
                        await _loadStatusNotifikasi();
                      },
                      icon: const Icon(Icons.settings_outlined, size: 18),
                      label: const Text('Buka Pengaturan Notifikasi'),
                    ),
                  if (!status.izinAlarmPresisi)
                    OutlinedButton.icon(
                      onPressed: () async {
                        await _notificationService.mintaIzinAlarmPresisi();
                        await _loadStatusNotifikasi();
                      },
                      icon: const Icon(Icons.alarm_on_outlined, size: 18),
                      label: const Text('Izinkan Alarm Presisi'),
                    ),
                ],
              ),
            ),

          // Petunjuk terakhir kalau semua izin sudah benar tapi adzan tetap
          // tidak berbunyi — ini penyebab yang paling sering di HP Xiaomi,
          // Oppo, dan Vivo.
          if (semuaBeres)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Adzan masih tidak berbunyi? Buka Pengaturan HP > Aplikasi > '
                'Insyira Muslim App > Baterai, lalu pilih "Tanpa batasan" '
                '(matikan penghemat baterai). Sambil aplikasi dibuka, adzan '
                'tetap dibunyikan sendiri oleh aplikasi.',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: AppColors.getOnSurfaceVariant(context),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _testAdzanNotification() async {
    // Bedakan "izin notifikasi belum aktif" dari "gagal menampilkan".
    // Dulu status izin diabaikan, jadi pesan yang muncul selalu "gagal"
    // tanpa petunjuk apa pun.
    final siap = await _notificationService.ensureReady();

    if (!siap) {
      if (!mounted) return;
      _showSnackBar(
        'Izin notifikasi belum aktif. Buka Pengaturan HP > Aplikasi > '
        'Insyira Muslim App > Notifikasi, lalu nyalakan.',
        isSuccess: false,
      );
      return;
    }

    final ok = await _notificationService.showTestAzan();

    if (!mounted) return;
    final detail = _notificationService.lastTestAzanError;
    final petunjuk = detail == null
        ? ''
        : ' (${detail.length > 120 ? '${detail.substring(0, 120)}...' : detail})';
    _showSnackBar(
      ok
          ? 'Notifikasi tes adzan dikirim. Cek notification bar HP kamu.'
          : 'Gagal mengirim notifikasi tes adzan.$petunjuk',
      isSuccess: ok,
    );
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _showSnackBar(String message, {bool isSuccess = true}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isSuccess
                  ? Icons.check_circle_outline
                  : Icons.error_outline_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: isSuccess
            ? const Color(0xFF003527)
            : const Color(0xFF904D00),
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.only(
          bottom: MediaQuery.of(context).size.height - 100,
          left: 20,
          right: 20,
        ),
        duration: const Duration(seconds: 3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _isDarkMode = prefs.getBool('is_dark_mode') ?? true;
      _enableAzan = prefs.getBool('enable_azan') ?? true;
      _suaraAdzan = NotificationService.pakaiSuaraAdzan(prefs);
      _pengingatDzikir = prefs.getBool('enable_dzikir_reminder') ?? true;
      _pengingatKajian = prefs.getBool('enable_kajian_reminder') ?? true;
      _pengingatRuntutan = prefs.getBool('enable_streak_reminder') ?? true;
      _widgetSholat = prefs.getBool(WidgetService.prefWidgetSholat) ?? true;
      _widgetKajian = prefs.getBool(WidgetService.prefWidgetKajian) ?? true;
      _siraAktif = prefs.getBool(SiraPendamping.kunciAktif) ?? true;
    });
  }

  /// Menyalakan/mematikan pengingat dzikir pagi (09:00) & sore (17:00).
  Future<void> _togglePengingatDzikir(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('enable_dzikir_reminder', value);
    if (mounted) setState(() => _pengingatDzikir = value);

    // Lewat StreakService supaya sesi yang sudah tuntas hari ini tidak ikut
    // diingatkan walaupun pengingatnya baru dinyalakan kembali.
    await _streakService.perbaruiPengingatDzikir();
    await _loadStatusNotifikasi();

    if (!mounted) return;
    _showSnackBar(
      value
          ? 'Pengingat dzikir pagi & sore diaktifkan'
          : 'Pengingat dzikir dimatikan',
    );
  }

  /// Menyalakan/mematikan pengingat jadwal kajian (H-30 menit & saat mulai).
  Future<void> _togglePengingatKajian(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('enable_kajian_reminder', value);
    if (mounted) setState(() => _pengingatKajian = value);

    if (value) {
      // Dipasang ulang dari jadwal terakhir yang tersimpan, supaya pengingat
      // langsung aktif tanpa harus membuka halaman Home lebih dulu.
      await _notificationService.rescheduleKajianRemindersFromSaved();
    } else {
      await _notificationService.batalPengingatKajian();
    }

    await _loadStatusNotifikasi();

    if (!mounted) return;
    _showSnackBar(
      value
          ? 'Pengingat jadwal kajian diaktifkan'
          : 'Pengingat jadwal kajian dimatikan',
    );
  }

  /// Menyalakan/mematikan widget jadwal sholat di layar utama.
  Future<void> _toggleWidgetSholat(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(WidgetService.prefWidgetSholat, value);
    if (mounted) setState(() => _widgetSholat = value);

    // Saat dimatikan, data lama dihapus supaya widget tidak terus memajang
    // jam sholat yang sudah lewat.
    if (!value) await WidgetService.kosongkanJadwalSholat();

    if (!mounted) return;
    _showSnackBar(
      value
          ? 'Widget jadwal sholat aktif — jadwal terisi saat Home dimuat'
          : 'Widget jadwal sholat dimatikan',
    );
  }

  /// Menyalakan/mematikan widget jadwal kajian terdekat di layar utama.
  Future<void> _toggleWidgetKajian(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(WidgetService.prefWidgetKajian, value);
    if (mounted) setState(() => _widgetKajian = value);

    if (!value) await WidgetService.kosongkanKajian();

    if (!mounted) return;
    _showSnackBar(
      value
          ? 'Widget jadwal kajian aktif — diisi otomatis saat Home dimuat'
          : 'Widget jadwal kajian dimatikan',
    );
  }

  /// Menyalakan/mematikan maskot pendamping Sira.
  Future<void> _toggleSira(bool value) async {
    await SiraPendamping.instance.setAktif(value);
    if (mounted) setState(() => _siraAktif = value);

    if (!mounted) return;
    _showSnackBar(
      value
          ? 'Sira kembali menemanimu di halaman utama'
          : 'Sira disembunyikan dari layar',
    );
  }

  /// Menyalakan/mematikan pengingat penyelamat runtutan (menjelang malam).
  Future<void> _togglePengingatRuntutan(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('enable_streak_reminder', value);
    if (mounted) setState(() => _pengingatRuntutan = value);

    await _streakService.pastikanPengingatStreak();
    await _loadStatusNotifikasi();

    if (!mounted) return;
    _showSnackBar(
      value ? 'Pengingat runtutan diaktifkan' : 'Pengingat runtutan dimatikan',
    );
  }

  Future<void> _toggleTheme(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('is_dark_mode', value);

    setState(() {
      _isDarkMode = value;
    });

    // Update theme secara global pakai GlobalKey
    appKey.currentState?.updateTheme(value);

    // Tampilkan SnackBar di atas
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                value ? Icons.dark_mode : Icons.light_mode,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 12),
              Text(
                value ? 'Mode Gelap diaktifkan' : 'Mode Terang diaktifkan',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          backgroundColor: value
              ? const Color(0xFF003527)
              : const Color(0xFF904D00),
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

  /// Menyalakan/mematikan BUNYI adzan saja.
  ///
  /// Berbeda dari [_toggleAzan]: pengingat sholatnya tetap berjalan, hanya
  /// tanpa suara adzan (notifikasi + getar). Ini yang dipakai jamaah yang
  /// ingin tetap diingatkan tanpa adzan berkumandang dari HP-nya.
  Future<void> _toggleSuaraAdzan(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(NotificationService.kunciSuaraAdzan, value);

    setState(() {
      _suaraAdzan = value;
    });

    // Setelan suara melekat pada tiap notifikasi yang SUDAH terpasang, jadi
    // seluruh jadwal adzan harus dipasang ulang — channel-nya ikut berganti
    // (azan_channel_v2 <-> azan_silent_v1).
    if (_enableAzan) {
      await _notificationService.rescheduleFromSavedPrayerTimes();
    }

    await _loadStatusNotifikasi();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                value ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  value
                      ? 'Suara adzan diaktifkan'
                      : 'Adzan tanpa suara — notifikasi tetap muncul',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: value
              ? const Color(0xFF003527)
              : const Color(0xFF904D00),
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

  Future<void> _toggleAzan(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('enable_azan', value);

    setState(() {
      _enableAzan = value;
    });

    if (!value) {
      // Hanya adzan yang dibatalkan — pengingat dzikir jangan ikut terhapus.
      await _notificationService.cancelAdzanNotifications();
    } else {
      // Jadwalkan ulang adzan dari jadwal sholat terakhir yang tersimpan,
      // supaya adzan langsung aktif tanpa harus buka halaman Home dulu.
      await _notificationService.rescheduleFromSavedPrayerTimes();
    }

    await _loadStatusNotifikasi();

    // Tampilkan SnackBar di atas
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                value ? Icons.notifications_active : Icons.notifications_off,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  value
                      ? 'Adzan otomatis diaktifkan'
                      : 'Adzan otomatis dinonaktifkan',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: value
              ? const Color(0xFF003527)
              : const Color(0xFF904D00),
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

  @override
  Widget build(BuildContext context) {
    // LayoutBuilder dipakai supaya di layar lebar sidebarnya tetap tampil
    // seperti aplikasi desktop, tanpa mengubah tampilan di HP.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints batas) {
        if (batas.maxWidth < kBreakpointDesktop) {
          return _buildHp(context);
        }
        return DesktopSidebarFrame(child: _buildHp(context));
      },
    );
  }

  /// Halaman versi HP — bentuk lama, sengaja tidak diubah.
  Widget _buildHp(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Pengaturan',
          style: TextStyle(color: AppColors.getTextPrimary(context)),
        ),
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back,
            color: AppColors.getTextPrimary(context),
          ),
          onPressed: () => popOrHome(context),
        ),
      ),
      body: ResponsiveContent(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // ===================== AKUN =====================
            if (_isLoggedIn && _user != null) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).cardColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Theme.of(context).dividerColor),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: AppColors.getGoldLeaf(
                            context,
                          ).withValues(alpha: 0.18),
                          child: Text(
                            ((_user!['name'] ?? '?')
                                        .toString()
                                        .trim()
                                        .isNotEmpty
                                    ? _user!['name'].toString().trim()[0]
                                    : '?')
                                .toUpperCase(),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: AppColors.getGoldLeaf(context),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _user!['name']?.toString() ?? 'Pengguna',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.getTextPrimary(context),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _user!['email']?.toString() ?? '-',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.getOnSurfaceVariant(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Divider(height: 1, color: Theme.of(context).dividerColor),
                    const SizedBox(height: 4),
                    SizedBox(
                      width: double.infinity,
                      child: TextButton.icon(
                        onPressed: _isLoggingOut ? null : _confirmLogout,
                        icon: _isLoggingOut && !_isDeletingAccount
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.logout_rounded,
                                size: 18,
                                color: Colors.redAccent,
                              ),
                        label: const Text(
                          'Keluar Akun',
                          style: TextStyle(
                            color: Colors.redAccent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: TextButton.icon(
                        onPressed: _isLoggingOut || _isDeletingAccount
                            ? null
                            : _confirmHapusAkun,
                        icon: _isDeletingAccount
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                Icons.delete_forever_rounded,
                                size: 18,
                                color: Theme.of(context).colorScheme.error,
                              ),
                        label: Text(
                          'Hapus Akun',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ] else ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).cardColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Theme.of(context).dividerColor),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.person_outline,
                      color: AppColors.getGoldLeaf(context),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Mode Tamu',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: AppColors.getTextPrimary(context),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Masuk untuk menyimpan progres ibadahmu.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.getOnSurfaceVariant(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => context.go(AppRoutes.login),
                      child: Text(
                        'Masuk',
                        style: TextStyle(
                          color: AppColors.getGoldLeaf(context),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Dark Mode Toggle
            Container(
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Theme.of(context).dividerColor),
              ),
              child: SwitchListTile(
                title: Row(
                  children: [
                    Icon(
                      _isDarkMode ? Icons.dark_mode : Icons.light_mode,
                      color: _isDarkMode
                          ? AppColors.getGoldLeaf(context)
                          : Colors.orange,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Mode Gelap',
                      style: TextStyle(
                        color: AppColors.getTextPrimary(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  _isDarkMode ? 'Tema gelap aktif' : 'Tema terang aktif',
                  style: TextStyle(
                    color: AppColors.getOnSurfaceVariant(context),
                    fontSize: 12,
                  ),
                ),
                value: _isDarkMode,
                onChanged: _toggleTheme,
                activeThumbColor: AppColors.getGoldLeaf(context),
              ),
            ),

            const SizedBox(height: 16),

            // ===================== SECTION MASKOT =====================
            Container(
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Theme.of(context).dividerColor),
              ),
              child: Column(
                children: [
                  SwitchListTile(
                    title: Row(
                      children: [
                        const SiraMascot(ukuran: 26, animasi: false),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Sira, maskot pendamping',
                            style: TextStyle(
                              color: AppColors.getTextPrimary(context),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    subtitle: Text(
                      'Lentera kecil di layar yang menjelaskan fitur di '
                      'halaman yang sedang kamu buka.',
                      style: TextStyle(
                        color: AppColors.getOnSurfaceVariant(context),
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                    value: _siraAktif,
                    onChanged: _toggleSira,
                    activeThumbColor: AppColors.getGoldLeaf(context),
                  ),
                  Divider(
                    height: 1,
                    color: Theme.of(context).dividerColor,
                    indent: 16,
                    endIndent: 16,
                  ),
                  // Jalan masuk ke obrolan, supaya fitur ini bisa ditemukan
                  // tanpa harus tahu bahwa Sira bisa ditekan.
                  ListTile(
                    leading: Icon(
                      Icons.chat_bubble_outline_rounded,
                      color: AppColors.getGoldLeaf(context),
                    ),
                    title: Text(
                      'Ngobrol dengan Sira',
                      style: TextStyle(
                        color: AppColors.getTextPrimary(context),
                        fontSize: 14,
                      ),
                    ),
                    subtitle: Text(
                      'Tanya apa saja soal aplikasi ini',
                      style: TextStyle(
                        color: AppColors.getOnSurfaceVariant(context),
                        fontSize: 12,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.getOnSurfaceVariant(context),
                    ),
                    onTap: () => bukaObrolanSira(context),
                  ),
                  Divider(
                    height: 1,
                    color: Theme.of(context).dividerColor,
                    indent: 16,
                    endIndent: 16,
                  ),
                  // Perkenalan hanya muncul sekali di awal, jadi harus ada
                  // jalan untuk melihatnya lagi tanpa memasang ulang aplikasi.
                  ListTile(
                    leading: Icon(
                      Icons.auto_awesome,
                      color: AppColors.getGoldLeaf(context),
                    ),
                    title: Text(
                      'Kenalan lagi dengan Sira',
                      style: TextStyle(
                        color: AppColors.getTextPrimary(context),
                        fontSize: 14,
                      ),
                    ),
                    subtitle: Text(
                      'Lihat ulang halaman perkenalan maskot',
                      style: TextStyle(
                        color: AppColors.getOnSurfaceVariant(context),
                        fontSize: 12,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.getOnSurfaceVariant(context),
                    ),
                    onTap: () => bukaPengenalanSira(context),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // ===================== SECTION WIDGET =====================
            // Hanya di Android: widget layar utama belum dibuat untuk platform
            // lain, jadi menampilkan pilihannya di sana cuma membingungkan.
            if (WidgetService.didukung) ...[
              Container(
                decoration: BoxDecoration(
                  color: Theme.of(context).cardColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Theme.of(context).dividerColor),
                ),
                child: Column(
                  children: [
                    // --- Penjelasan singkat cara memasang ---
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.widgets_rounded,
                            size: 18,
                            color: AppColors.getGoldLeaf(context),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Mau jadwal di layar utama? Pilih widget yang '
                              'kamu suka — boleh salah satu, boleh dua-duanya. '
                              'Setelah dinyalakan di sini, tekan lama layar '
                              'utama → Widget → Insyira, lalu tarik widget-nya.',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.5,
                                color: AppColors.getOnSurfaceVariant(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // --- Widget jadwal sholat ---
                    SwitchListTile(
                      title: Row(
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            color: AppColors.getGoldLeaf(context),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            'Widget Jadwal Sholat',
                            style: TextStyle(
                              color: AppColors.getTextPrimary(context),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(
                        'Jam sholat hari ini beserta penanda waktu berikutnya '
                        'di layar utama',
                        style: TextStyle(
                          color: AppColors.getOnSurfaceVariant(context),
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                      value: _widgetSholat,
                      onChanged: _toggleWidgetSholat,
                      activeThumbColor: AppColors.getGoldLeaf(context),
                    ),

                    Divider(
                      height: 1,
                      color: Theme.of(context).dividerColor,
                      indent: 16,
                      endIndent: 16,
                    ),

                    // --- Widget jadwal kajian ---
                    SwitchListTile(
                      title: Row(
                        children: [
                          Icon(
                            Icons.campaign_rounded,
                            color: AppColors.getGoldLeaf(context),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            'Widget Jadwal Kajian',
                            style: TextStyle(
                              color: AppColors.getTextPrimary(context),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(
                        'Kajian mendatang: judul, waktu, ustadz, dan lokasi',
                        style: TextStyle(
                          color: AppColors.getOnSurfaceVariant(context),
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                      value: _widgetKajian,
                      onChanged: _toggleWidgetKajian,
                      activeThumbColor: AppColors.getGoldLeaf(context),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),
            ],

            // ===================== SECTION ADZAN =====================
            Container(
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Theme.of(context).dividerColor),
              ),
              child: Column(
                children: [
                  // --- Catatan khusus web: notifikasi adzan tidak didukung browser ---
                  if (!NotificationService.isSupported)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.getGoldLeaf(
                          context,
                        ).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.getGoldLeaf(
                            context,
                          ).withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: AppColors.getGoldLeaf(context),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Adzan otomatis hanya tersedia di aplikasi '
                              'Android/iOS. Di browser, notifikasi lokal belum '
                              'didukung.',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.5,
                                color: AppColors.getOnSurfaceVariant(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // --- Toggle adzan otomatis ---
                  SwitchListTile(
                    title: Row(
                      children: [
                        Icon(
                          Icons.notifications_active,
                          color: AppColors.getGoldLeaf(context),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Adzan Otomatis',
                          style: TextStyle(
                            color: AppColors.getTextPrimary(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    subtitle: Text(
                      !_enableAzan
                          ? 'Adzan otomatis nonaktif'
                          : _suaraAdzan
                          ? 'Adzan diputar tepat saat masuk waktu sholat'
                          : 'Pengingat sholat aktif — tanpa bunyi adzan',
                      style: TextStyle(
                        color: AppColors.getOnSurfaceVariant(context),
                        fontSize: 12,
                      ),
                    ),
                    value: _enableAzan,
                    onChanged: NotificationService.isSupported
                        ? _toggleAzan
                        : null,
                    activeThumbColor: AppColors.getGoldLeaf(context),
                  ),

                  // --- Sub-sakelar bunyi adzan ---
                  // Hanya muncul saat adzan otomatis menyala: kalau
                  // pengingatnya mati, pilihan suara tidak ada artinya dan
                  // hanya membingungkan.
                  if (_enableAzan && NotificationService.isSupported)
                    SwitchListTile(
                      contentPadding: const EdgeInsets.only(
                        left: 44,
                        right: 16,
                      ),
                      title: Row(
                        children: [
                          Icon(
                            _suaraAdzan
                                ? Icons.volume_up_rounded
                                : Icons.volume_off_rounded,
                            size: 20,
                            color: AppColors.getGoldLeaf(context),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            'Bunyi Adzan',
                            style: TextStyle(
                              color: AppColors.getTextPrimary(context),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(
                        _suaraAdzan
                            ? 'Adzan dikumandangkan dari HP'
                            : 'Notifikasi tetap muncul dan bergetar, '
                                  'hanya tanpa suara adzan',
                        style: TextStyle(
                          color: AppColors.getOnSurfaceVariant(context),
                          fontSize: 12,
                        ),
                      ),
                      value: _suaraAdzan,
                      onChanged: _toggleSuaraAdzan,
                      activeThumbColor: AppColors.getGoldLeaf(context),
                    ),

                  Divider(
                    height: 1,
                    color: Theme.of(context).dividerColor,
                    indent: 16,
                    endIndent: 16,
                  ),

                  // --- Pengingat dzikir pagi & sore ---
                  SwitchListTile(
                    title: Row(
                      children: [
                        Icon(
                          Icons.wb_twilight_rounded,
                          color: AppColors.getGoldLeaf(context),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Pengingat Dzikir',
                          style: TextStyle(
                            color: AppColors.getTextPrimary(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    subtitle: Text(
                      'Notifikasi "sudahkah Anda berdzikir hari ini?" '
                      'pukul 09:00 (pagi) dan 17:00 (sore)',
                      style: TextStyle(
                        color: AppColors.getOnSurfaceVariant(context),
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                    value: _pengingatDzikir,
                    onChanged: NotificationService.isSupported
                        ? _togglePengingatDzikir
                        : null,
                    activeThumbColor: AppColors.getGoldLeaf(context),
                  ),

                  Divider(
                    height: 1,
                    color: Theme.of(context).dividerColor,
                    indent: 16,
                    endIndent: 16,
                  ),

                  // --- Pengingat jadwal kajian ---
                  SwitchListTile(
                    title: Row(
                      children: [
                        Icon(
                          Icons.event_available_rounded,
                          color: AppColors.getGoldLeaf(context),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Pengingat Jadwal Kajian',
                          style: TextStyle(
                            color: AppColors.getTextPrimary(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    subtitle: Text(
                      'Notifikasi jadwal kajian terjadwal: '
                      '30 menit sebelum dimulai dan tepat saat dimulai',
                      style: TextStyle(
                        color: AppColors.getOnSurfaceVariant(context),
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                    value: _pengingatKajian,
                    onChanged: NotificationService.isSupported
                        ? _togglePengingatKajian
                        : null,
                    activeThumbColor: AppColors.getGoldLeaf(context),
                  ),

                  Divider(
                    height: 1,
                    color: Theme.of(context).dividerColor,
                    indent: 16,
                    endIndent: 16,
                  ),

                  // --- Pengingat penyelamat runtutan ---
                  SwitchListTile(
                    title: Row(
                      children: [
                        Icon(
                          Icons.local_fire_department_rounded,
                          color: AppColors.getGoldLeaf(context),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Pengingat Runtutan',
                          style: TextStyle(
                            color: AppColors.getTextPrimary(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    subtitle: Text(
                      'Pengingat pukul 20:00 — hanya kalau dzikir & baca '
                      'Al-Qur\'an hari ini belum tuntas. Runtutan putus kalau '
                      'bolong lebih dari 3 hari.',
                      style: TextStyle(
                        color: AppColors.getOnSurfaceVariant(context),
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                    value: _pengingatRuntutan,
                    onChanged: NotificationService.isSupported
                        ? _togglePengingatRuntutan
                        : null,
                    activeThumbColor: AppColors.getGoldLeaf(context),
                  ),

                  Divider(
                    height: 1,
                    color: Theme.of(context).dividerColor,
                    indent: 16,
                    endIndent: 16,
                  ),

                  // --- Status kesiapan notifikasi ---
                  _buildKartuStatusNotifikasi(),

                  Divider(
                    height: 1,
                    color: Theme.of(context).dividerColor,
                    indent: 16,
                    endIndent: 16,
                  ),

                  // --- Dengarkan adzan manual ---
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.volume_up_rounded,
                              color: AppColors.getGoldLeaf(context),
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Dengarkan Adzan',
                                style: TextStyle(
                                  color: AppColors.getTextPrimary(context),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Putar suara adzan sekarang (tanpa menunggu waktu sholat) '
                          'untuk memastikan volume HP kamu sudah pas.',
                          style: TextStyle(
                            color: AppColors.getOnSurfaceVariant(context),
                            fontSize: 12,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Progress bar
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 14,
                            ),
                          ),
                          child: Slider(
                            value: _adzanPosition.inMilliseconds
                                .toDouble()
                                .clamp(
                                  0,
                                  _adzanDuration.inMilliseconds.toDouble() > 0
                                      ? _adzanDuration.inMilliseconds.toDouble()
                                      : 1,
                                ),
                            min: 0,
                            max: _adzanDuration.inMilliseconds.toDouble() > 0
                                ? _adzanDuration.inMilliseconds.toDouble()
                                : 1,
                            activeColor: AppColors.getGoldLeaf(context),
                            inactiveColor: Theme.of(context).dividerColor,
                            onChanged: (v) => _adzanPlayer.seek(
                              Duration(milliseconds: v.toInt()),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _fmt(_adzanPosition),
                                style: TextStyle(
                                  color: AppColors.getOnSurfaceVariant(context),
                                  fontSize: 11,
                                ),
                              ),
                              Text(
                                _fmt(_adzanDuration),
                                style: TextStyle(
                                  color: AppColors.getOnSurfaceVariant(context),
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),

                        // Tombol play / stop
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.getGoldLeaf(
                                    context,
                                  ),
                                  foregroundColor: const Color(0xFF00120B),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: _isAdzanLoading
                                    ? null
                                    : _toggleAdzanPreview,
                                icon: _isAdzanLoading
                                    ? SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: const Color(0xFF00120B),
                                        ),
                                      )
                                    : Icon(
                                        _isAdzanPlaying
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        size: 20,
                                      ),
                                label: Text(
                                  _isAdzanPlaying ? 'Jeda' : 'Putar Adzan',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                            if (_isAdzanPlaying ||
                                _adzanPosition > Duration.zero) ...[
                              const SizedBox(width: 10),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.getPrimaryText(
                                    context,
                                  ),
                                  side: BorderSide(
                                    color: Theme.of(context).dividerColor,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                    horizontal: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: _stopAdzanPreview,
                                icon: const Icon(Icons.stop_rounded, size: 18),
                                label: const Text(
                                  'Stop',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),

                  Divider(
                    height: 1,
                    color: Theme.of(context).dividerColor,
                    indent: 16,
                    endIndent: 16,
                  ),

                  // --- Tes notifikasi adzan ---
                  ListTile(
                    onTap: _testAdzanNotification,
                    leading: Icon(
                      Icons.notification_add_outlined,
                      color: AppColors.getGoldLeaf(context),
                    ),
                    title: Text(
                      'Tes Notifikasi Adzan',
                      style: TextStyle(
                        color: AppColors.getTextPrimary(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      'Kirim notifikasi adzan sekarang untuk mengecek '
                      'suara & izin notifikasi',
                      style: TextStyle(
                        color: AppColors.getOnSurfaceVariant(context),
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right,
                      color: AppColors.getOnSurfaceVariant(context),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Info — kartu ini sekarang membuka halaman Tentang yang lengkap.
            Container(
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Theme.of(context).dividerColor),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                onTap: () => context.push(AppRoutes.about),
                leading: Icon(
                  Icons.info_outline,
                  color: AppColors.getGoldLeaf(context),
                ),
                title: Text(
                  'Tentang',
                  style: TextStyle(
                    color: AppColors.getTextPrimary(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  // Sengaja memakai versi LENGKAP (termasuk nomor build), bukan
                  // cuma "v1.0.0". Saat menguji beberapa build sekaligus, ini
                  // satu-satunya cara cepat memastikan build mana yang benar-
                  // benar terpasang di HP tanpa membuka halaman Tentang.
                  '${AppInfo.nama} v${AppInfo.versiLengkap}\n'
                  'Aplikasi panduan ibadah sehari-hari',
                  style: TextStyle(
                    color: AppColors.getOnSurfaceVariant(context),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
                trailing: Icon(
                  Icons.chevron_right,
                  color: AppColors.getOnSurfaceVariant(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
