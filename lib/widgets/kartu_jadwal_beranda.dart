import 'dart:async';

import 'package:flutter/material.dart';

import '../services/jadwal_rutin_service.dart';
import '../theme/app_theme.dart';

/// Kajian pada satu hari di strip Ahad–Sabtu.
class KajianHari {
  const KajianHari({
    required this.tanggal,
    required this.label,
    required this.labelPanjang,
    required this.pertemuan,
  });

  final DateTime tanggal;

  /// Tiga huruf untuk chip, mis. "Sen".
  final String label;

  /// Nama penuh untuk keterangan, mis. "Senin".
  final String labelPanjang;

  final List<PertemuanKajian> pertemuan;

  bool get adaKajian => pertemuan.isNotEmpty;

  bool get adaSpesial => pertemuan.any((p) => p.spesial);
}

/// Kartu beranda yang bisa digeser: slide 1 jadwal sholat, slide 2 kajian
/// rutin di Musholla Insyira.
///
/// Kenapa tinggi isinya DIPATOK, bukan mengikuti isi?
/// `PageView` wajib punya tinggi yang pasti. Kalau tiap slide boleh
/// menentukan tingginya sendiri, kartu akan "melompat" setiap kali digeser —
/// dan itu justru membuat orang salah tekan. Karena itu kedua slide dirancang
/// muat di tinggi yang sama, dan kalau huruf sistem diperbesar isinya bisa
/// digulir sendiri-sendiri.
///
/// Geser otomatis berhenti saat disentuh lalu LANJUT LAGI 10 detik setelah
/// sentuhan terakhir (permintaan pengurus). Kalau setelan HP "kurangi animasi"
/// aktif, geser otomatis dimatikan sama sekali.
class KartuJadwalBeranda extends StatefulWidget {
  const KartuJadwalBeranda({
    super.key,
    required this.slideSholat,
    required this.hari,
    required this.onLihatSemua,
    this.teaser,
    this.namaLokasi = 'Musholla Insyira',
    this.intervalGeser = const Duration(seconds: 6),
    this.jedaSetelahSentuh = const Duration(seconds: 10),
  });

  /// Isi slide pertama (header sholat + baris lima waktu), tanpa dekorasi —
  /// dekorasi kartu disediakan oleh widget ini supaya kedua slide identik.
  final Widget slideSholat;

  /// Tujuh hari Ahad–Sabtu.
  final List<KajianHari> hari;

  /// Baris ajakan ke halaman Kajian.
  final VoidCallback onLihatSemua;

  /// Kajian spesial di luar minggu ini (opsional).
  final KajianSpesial? teaser;

  /// Nama tempat, ditampilkan di kepala slide kajian.
  final String namaLokasi;

  final Duration intervalGeser;
  final Duration jedaSetelahSentuh;

  @override
  State<KartuJadwalBeranda> createState() => _KartuJadwalBerandaState();
}

class _KartuJadwalBerandaState extends State<KartuJadwalBeranda>
    with WidgetsBindingObserver {
  static const int _jumlahHalaman = 2;

  /// Hijau tua untuk teks di atas chip emas (kontras tinggi, senada tema).
  static const Color _diAtasEmas = Color(0xFF10251C);

  late final PageController _controller;
  late DateTime _hariTerpilih;

  Timer? _timerAuto;
  Timer? _timerLanjut;
  int _halaman = 0;
  bool _aplikasiAktif = true;
  bool _siapMulai = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = PageController();
    _hariTerpilih = _tanggalHariIni();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // Geser otomatis baru boleh dimulai di sini, BUKAN di initState:
    // [_geserOtomatisDiizinkan] membaca MediaQuery (setelan "kurangi
    // animasi"), dan membaca inherited widget di initState melempar error.
    if (!_siapMulai) {
      _siapMulai = true;
      _mulaiGeserOtomatis();
    }
  }

  @override
  void didUpdateWidget(covariant KartuJadwalBeranda oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!widget.hari.any((h) => _hariSama(h.tanggal, _hariTerpilih))) {
      _hariTerpilih = _tanggalHariIni();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _aplikasiAktif = state == AppLifecycleState.resumed;
    if (_aplikasiAktif) {
      _mulaiGeserOtomatis();
    } else {
      _hentikanTimer();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hentikanTimer();
    _controller.dispose();
    super.dispose();
  }

  void _hentikanTimer() {
    _timerAuto?.cancel();
    _timerLanjut?.cancel();
    _timerAuto = null;
    _timerLanjut = null;
  }

  bool get _geserOtomatisDiizinkan {
    if (_jumlahHalaman < 2) return false;
    if (!_aplikasiAktif) return false;
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) return false;
    return true;
  }

  void _mulaiGeserOtomatis() {
    _timerAuto?.cancel();
    if (!_geserOtomatisDiizinkan) return;

    _timerAuto = Timer.periodic(widget.intervalGeser, (_) {
      if (!mounted || !_controller.hasClients) return;

      final berikutnya = (_halaman + 1) % _jumlahHalaman;
      _controller.animateToPage(
        berikutnya,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeInOut,
      );
    });
  }

  /// Dipanggil setiap kali pengguna menyentuh kartu.
  void _tundaGeser() {
    _hentikanTimer();
    _timerLanjut = Timer(widget.jedaSetelahSentuh, () {
      if (mounted) _mulaiGeserOtomatis();
    });
  }

  void _pindahHalaman(int target) {
    _tundaGeser();
    if (!_controller.hasClients) return;

    _controller.animateToPage(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOut,
    );
  }

  DateTime _tanggalHariIni() {
    final sekarang = DateTime.now();
    return DateTime(sekarang.year, sekarang.month, sekarang.day);
  }

  bool _hariSama(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  KajianHari? get _hariDipilih {
    for (final h in widget.hari) {
      if (_hariSama(h.tanggal, _hariTerpilih)) return h;
    }
    return null;
  }

  /// Pertemuan berikutnya setelah hari yang dipilih — dipakai saat hari itu
  /// kosong, supaya jamaah tetap tahu kapan kajian terdekat.
  PertemuanKajian? get _berikutnya {
    final acuan = _hariDipilih?.tanggal ?? _tanggalHariIni();

    for (var i = 1; i <= 7; i++) {
      final cari = acuan.add(Duration(days: i));
      for (final h in widget.hari) {
        if (_hariSama(h.tanggal, cari) && h.pertemuan.isNotEmpty) {
          return h.pertemuan.first;
        }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    // Tinggi isi ikut membesar terbatas saat huruf sistem diperbesar. Batas
    // atasnya tidak terlalu tinggi: kalau masih tidak muat, tiap slide bisa
    // digulir sendiri.
    final double skala = MediaQuery.textScalerOf(context).scale(1);
    final double tinggiIsi = (252 * skala).clamp(252.0, 360.0);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.getSurfaceContainerLow(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.getSurfaceVariant(context)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          SizedBox(
            height: tinggiIsi,
            // `Listener` (bukan GestureDetector) supaya sentuhan apa pun —
            // termasuk yang cuma menempel lalu dilepas — tetap menunda
            // geser otomatis tanpa merebut gestur geser dari PageView.
            child: Listener(
              onPointerDown: (_) => _tundaGeser(),
              child: PageView(
                controller: _controller,
                onPageChanged: (i) => setState(() => _halaman = i),
                children: [widget.slideSholat, _buildSlideKajian(context)],
              ),
            ),
          ),
          _buildTitikHalaman(context),
        ],
      ),
    );
  }

  // ===================================================================
  // INDIKATOR HALAMAN
  // ===================================================================
  Widget _buildTitikHalaman(BuildContext context) {
    final emas = AppColors.getGoldLeaf(context);
    final redup = AppColors.getOnSurfaceVariant(context);

    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 9),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < _jumlahHalaman; i++)
            GestureDetector(
              onTap: () => _pindahHalaman(i),
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: i == _halaman ? 18 : 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: i == _halaman ? emas : redup.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ===================================================================
  // SLIDE 2 — KAJIAN RUTIN
  // ===================================================================
  Widget _buildSlideKajian(BuildContext context) {
    final daftarHari = _hariDipilih;
    final pertemuan = daftarHari?.pertemuan ?? const <PertemuanKajian>[];

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
      child: Column(
        children: [
          // Bagian atas bisa digulir kalau huruf sistem sangat besar; kaki
          // (tombol "lihat semua") selalu menempel di bawah.
          Expanded(
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildKepala(context),
                  const SizedBox(height: 14),
                  _buildStripHari(context),
                  const SizedBox(height: 12),
                  if (pertemuan.isEmpty)
                    _buildKosong(context)
                  else
                    _buildDaftarPertemuan(context, pertemuan),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          _buildKaki(context),
        ],
      ),
    );
  }

  Widget _buildKepala(BuildContext context) {
    final emas = AppColors.getGoldLeaf(context);
    final teks = AppColors.getTextPrimary(context);

    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: emas.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(Icons.mosque_rounded, size: 17, color: emas),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'KAJIAN RUTIN',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.3,
                  color: emas,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                widget.namaLokasi,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                  color: teks,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStripHari(BuildContext context) {
    final hariIni = _tanggalHariIni();

    // `Center` + `IntrinsicWidth`: kalau tujuh chip masih muat, deretannya
    // berada di tengah kartu — bukan menempel ke kiri dengan sisa ruang di
    // kanan. Kalau tidak muat (layar sempit / huruf besar), tetap bisa digeser.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const ClampingScrollPhysics(),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final h in widget.hari)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _ChipHari(
                  label: h.label,
                  tanggal: h.tanggal,
                  terpilih: _hariSama(h.tanggal, _hariTerpilih),
                  hariIni: _hariSama(h.tanggal, hariIni),
                  adaKajian: h.adaKajian,
                  adaSpesial: h.adaSpesial,
                  onTap: () => setState(() => _hariTerpilih = h.tanggal),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDaftarPertemuan(
    BuildContext context,
    List<PertemuanKajian> pertemuan,
  ) {
    // Paling banyak tiga baris. Sisanya diringkas jadi "+N kajian lagi"
    // supaya kartu tidak mendorong bagian lain di beranda keluar layar.
    const int maksimal = 3;
    final ditampilkan = pertemuan.take(maksimal).toList();
    final sisa = pertemuan.length - ditampilkan.length;

    // Baris pertama yang belum lewat diberi sorotan halus — supaya mata
    // langsung tahu mana yang "berikutnya", tanpa perlu badge ramai.
    final sekarang = DateTime.now();
    var indeksBerikutnya = -1;
    for (var i = 0; i < ditampilkan.length; i++) {
      final waktu = ditampilkan[i].waktu;
      if (!ditampilkan[i].libur && waktu != null && waktu.isAfter(sekarang)) {
        indeksBerikutnya = i;
        break;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < ditampilkan.length; i++)
          _BarisPertemuan(
            pertemuan: ditampilkan[i],
            berikutnya: i == indeksBerikutnya,
          ),
        if (sisa > 0)
          Padding(
            padding: const EdgeInsets.only(top: 2, left: 2),
            child: Text(
              '+$sisa kajian lagi',
              style: TextStyle(
                fontSize: 11,
                color: AppColors.getOnSurfaceVariant(context),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildKosong(BuildContext context) {
    final redup = AppColors.getOnSurfaceVariant(context);
    final teks = AppColors.getTextPrimary(context);
    final berikutnya = _berikutnya;

    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
          children: [
            Icon(
              Icons.event_busy_rounded,
              size: 22,
              color: redup.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 8),
            Text(
              'Tidak ada kajian rutin hari ini',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: redup),
            ),
            if (berikutnya != null) ...[
              const SizedBox(height: 6),
              Text(
                'Berikutnya · ${berikutnya.waktuLabel} · ${berikutnya.ustadz}',
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                  color: teks,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildKaki(BuildContext context) {
    final emas = AppColors.getGoldLeaf(context);
    final redup = AppColors.getOnSurfaceVariant(context);
    final teaser = widget.teaser;
    final warna = teaser != null ? redup : emas;

    return Container(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: AppColors.getSurfaceVariant(context).withValues(alpha: 0.7),
          ),
        ),
      ),
      padding: const EdgeInsets.only(top: 8),
      child: InkWell(
        onTap: widget.onLihatSemua,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Icon(
                teaser != null
                    ? Icons.star_rounded
                    : Icons.calendar_month_rounded,
                size: 14,
                color: warna,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  teaser != null
                      ? 'Spesial: ${teaser.judul} · ${_tanggalPendek(teaser.tanggal)}'
                      : 'Lihat semua jadwal',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: warna,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: warna),
            ],
          ),
        ),
      ),
    );
  }

  static String _tanggalPendek(DateTime t) =>
      '${_namaHariPanjang(t)} ${t.day}/${t.month}';

  static String _namaHariPanjang(DateTime t) {
    const nama = <String>[
      'Ahad',
      'Senin',
      'Selasa',
      'Rabu',
      'Kamis',
      'Jumat',
      'Sabtu',
    ];
    return nama[t.weekday % 7];
  }
}

/// Chip satu hari di strip Ahad–Sabtu: nama hari + tanggal, dengan penanda
/// kecil di bawahnya kalau hari itu ada kajian.
class _ChipHari extends StatelessWidget {
  const _ChipHari({
    required this.label,
    required this.tanggal,
    required this.terpilih,
    required this.hariIni,
    required this.adaKajian,
    required this.adaSpesial,
    required this.onTap,
  });

  final String label;
  final DateTime tanggal;
  final bool terpilih;
  final bool hariIni;
  final bool adaKajian;
  final bool adaSpesial;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final emas = AppColors.getGoldLeaf(context);
    final redup = AppColors.getOnSurfaceVariant(context);
    final teks = AppColors.getTextPrimary(context);

    final Color warnaLabel = terpilih
        ? emas
        : hariIni
        ? emas
        : adaKajian
        ? redup
        : redup.withValues(alpha: 0.45);

    final Color warnaAngka = terpilih
        ? _KartuJadwalBerandaState._diAtasEmas
        : adaKajian
        ? teks
        : redup.withValues(alpha: 0.5);

    final Color warnaTitik = terpilih
        ? (adaSpesial ? emas : Colors.transparent)
        : adaSpesial
        ? emas
        : Colors.transparent;

    // Gaya pemilih tanggal kalender: nama hari kecil di atas, angka tanggal
    // di dalam lingkaran. Yang dipilih = lingkaran emas penuh. Tanpa kotak
    // berbingkai — versi sebelumnya terlihat seperti tombol, bukan tanggal.
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.3,
                color: warnaLabel,
              ),
            ),
            const SizedBox(height: 6),
            AnimatedContainer(
              duration: const Duration(milliseconds: 170),
              curve: Curves.easeOut,
              width: 33,
              height: 31,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: terpilih ? emas : Colors.transparent,
                border: Border.all(
                  width: 1.4,
                  color: terpilih
                      ? emas
                      : hariIni
                      ? emas.withValues(alpha: 0.65)
                      : Colors.transparent,
                ),
              ),
              child: Text(
                '${tanggal.day}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  height: 1,
                  color: warnaAngka,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Container(
              width: 3.5,
              height: 3.5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: warnaTitik,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Satu baris pertemuan: jam, garis aksen, nama ustadz, dan keterangan kecil.
class _BarisPertemuan extends StatelessWidget {
  const _BarisPertemuan({required this.pertemuan, this.berikutnya = false});

  final PertemuanKajian pertemuan;

  /// Baris ini pertemuan terdekat yang belum lewat — diberi latar halus.
  final bool berikutnya;

  @override
  Widget build(BuildContext context) {
    final emas = AppColors.getGoldLeaf(context);
    final redup = AppColors.getOnSurfaceVariant(context);
    final teks = AppColors.getTextPrimary(context);

    final libur = pertemuan.libur;
    final warnaUtama = libur ? redup.withValues(alpha: 0.55) : teks;

    final String? keterangan = libur
        ? (pertemuan.catatan == null ? 'Libur' : 'Libur — ${pertemuan.catatan}')
        : pertemuan.digantikanDari != null
        ? 'Menggantikan ${pertemuan.digantikanDari}'
        : pertemuan.spesial
        ? (pertemuan.tema == null
              ? 'Kajian spesial'
              : 'Spesial · ${pertemuan.tema}')
        : pertemuan.tema;

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: berikutnya ? emas.withValues(alpha: 0.08) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: berikutnya ? emas.withValues(alpha: 0.32) : Colors.transparent,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              pertemuan.waktuLabel,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.25,
                fontWeight: FontWeight.w700,
                color: libur
                    ? warnaUtama
                    : berikutnya
                    ? emas
                    : teks,
              ),
            ),
          ),
          Container(
            width: 2.5,
            height: 26,
            margin: const EdgeInsets.only(right: 10),
            decoration: BoxDecoration(
              color: (berikutnya ? emas : redup).withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // Penanda "spesial" dibuat ikon di depan nama, bukan
                    // lencana di kanan: lencana berlebar tetap bisa meluber
                    // saat huruf sistem diperbesar 3x, sedangkan ikon tidak.
                    if (pertemuan.spesial) ...[
                      Icon(Icons.star_rounded, size: 12, color: emas),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        pertemuan.ustadz,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                          color: warnaUtama,
                          decoration: libur ? TextDecoration.lineThrough : null,
                        ),
                      ),
                    ),
                  ],
                ),
                if (keterangan != null && keterangan.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(
                      keterangan,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.3,
                        color: libur ? warnaUtama : redup,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
