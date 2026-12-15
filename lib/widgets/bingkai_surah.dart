import 'dart:math' as math;

import 'package:flutter/material.dart';

const _hijau = Color(0xFF003527);
const _sedang = Color(0xFF0B5A43);
const _muda = Color(0xFF8CC3AD);
const _pucat = Color(0xFFF7FBF9);

/// Judul surah berbingkai ukiran seperti di mushaf cetak: kartus di tengah
/// untuk nama surah, diapit roset dan sulur di kedua sisi.
class BingkaiSurah extends StatelessWidget {
  /// Nama surah dalam huruf Arab, tanpa kata "سورة".
  final String nama;

  const BingkaiSurah({super.key, required this.nama});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: CustomPaint(
        painter: const _Ukiran(),
        child: Center(
          child: Text(
            'سورة $nama',
            textDirection: TextDirection.rtl,
            style: const TextStyle(
              fontFamily: 'LPMQ',
              fontSize: 18,
              height: 1.5,
              color: _hijau,
            ),
          ),
        ),
      ),
    );
  }
}

/// Semua ukiran digambar langsung (bukan gambar), supaya tetap tajam di
/// layar mana pun. Sisi kanan adalah cermin sisi kiri.
class _Ukiran extends CustomPainter {
  const _Ukiran();

  static Paint _garis(Color warna, double tebal) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = tebal
    ..strokeCap = StrokeCap.round
    ..color = warna;

  static Paint _isi(Color warna) => Paint()..color = warna;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final luar = Offset.zero & size;

    // Bingkai berlapis: hijau sedang - hijau tua - hijau muda.
    canvas.drawRect(luar.deflate(0.8), _isi(_hijau));
    canvas.drawRect(luar.deflate(0.8), _garis(_sedang, 1.6));
    canvas.drawRect(luar.deflate(3.6), _garis(_muda, 0.8));

    // Manik-manik di jalur hijau atas dan bawah.
    for (var x = 8.0; x < w - 4; x += 7) {
      canvas.drawCircle(Offset(x, 2.2), 0.7, _isi(_muda));
      canvas.drawCircle(Offset(x, h - 2.2), 0.7, _isi(_muda));
    }

    final lebarKartus = math.min(w * 0.56, 210.0);
    _sisi(canvas, size, (w - lebarKartus) / 2);
    canvas.save();
    canvas.translate(w, 0);
    canvas.scale(-1, 1);
    _sisi(canvas, size, (w - lebarKartus) / 2);
    canvas.restore();

    // Kartus tengah dengan ujung meruncing.
    final kiri = (w - lebarKartus) / 2, kanan = w - kiri;
    final kartus = _kartus(kiri, kanan, 6, h - 6);
    canvas.drawPath(kartus, _isi(_pucat));
    canvas.drawPath(kartus, _garis(_sedang, 1.6));
    canvas.drawPath(
      _kartus(kiri + 6, kanan - 6, 9, h - 9),
      _garis(_sedang.withValues(alpha: 0.6), 0.7),
    );
  }

  Path _kartus(double kiri, double kanan, double atas, double bawah) {
    final tengah = (atas + bawah) / 2;
    const ujung = 16.0;
    return Path()
      ..moveTo(kiri + ujung, atas)
      ..lineTo(kanan - ujung, atas)
      ..quadraticBezierTo(kanan - ujung + 2, tengah - 5, kanan, tengah)
      ..quadraticBezierTo(kanan - ujung + 2, tengah + 5, kanan - ujung, bawah)
      ..lineTo(kiri + ujung, bawah)
      ..quadraticBezierTo(kiri + ujung - 2, tengah + 5, kiri, tengah)
      ..quadraticBezierTo(kiri + ujung - 2, tengah - 5, kiri + ujung, atas)
      ..close();
  }

  /// Panel kiri: krem, berisi roset besar, sulur, dan daun.
  void _sisi(Canvas canvas, Size size, double lebar) {
    final h = size.height, tengah = h / 2;
    final panel = Rect.fromLTRB(5, 5, lebar + 10, h - 5);
    canvas.save();
    canvas.clipRect(panel);
    canvas.drawRect(panel, _isi(const Color(0xFFDDEDE5)));

    final pusat = Offset(math.min(24, lebar * 0.45), tengah);

    // Sulur melengkung dari roset ke arah kartus, atas dan bawah.
    for (final arah in const [-1.0, 1.0]) {
      double y(double d) => tengah + arah * d;
      final sulur = Path()
        ..moveTo(pusat.dx + 8, y(7))
        ..cubicTo(pusat.dx + 20, y(20), lebar - 4, y(17), lebar + 4, y(5));
      canvas.drawPath(sulur, _garis(_hijau, 1.1));

      // Ikal kecil di ujung luar.
      canvas.drawPath(
        Path()
          ..moveTo(pusat.dx - 8, y(9))
          ..cubicTo(8, y(18), 2, y(10), 9, y(8))
          ..cubicTo(13, y(8), 12, y(12), 10, y(12)),
        _garis(_hijau, 1),
      );

      // Daun di sepanjang sulur.
      for (final t in const [0.4, 0.72]) {
        final x = pusat.dx + 8 + (lebar - pusat.dx - 4) * t;
        _daun(canvas, Offset(x, y(14 - t * 4)), arah * 0.7);
      }
      canvas.drawCircle(Offset(lebar - 6, y(4)), 1.6, _isi(_sedang));
    }

    _roset(canvas, pusat, 13);
    canvas.restore();
    canvas.drawRect(panel, _garis(_sedang, 0.8));
  }

  void _daun(Canvas canvas, Offset pangkal, double sudut) {
    canvas.save();
    canvas.translate(pangkal.dx, pangkal.dy);
    canvas.rotate(sudut);
    final daun = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(4, -4, 9, 0)
      ..quadraticBezierTo(4, 4, 0, 0);
    canvas.drawPath(daun, _isi(_sedang));
    canvas.drawPath(daun, _garis(_hijau, 0.6));
    canvas.restore();
  }

  /// Bunga delapan kelopak.
  void _roset(Canvas canvas, Offset pusat, double r) {
    canvas.drawCircle(pusat, r + 1.5, _isi(_hijau));
    canvas.drawCircle(pusat, r + 1.5, _garis(_sedang, 1.2));
    for (var i = 0; i < 8; i++) {
      canvas.save();
      canvas.translate(pusat.dx, pusat.dy);
      canvas.rotate(i * math.pi / 4);
      final kelopak = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(r * 0.75, -r * 0.42, r, 0)
        ..quadraticBezierTo(r * 0.75, r * 0.42, 0, 0);
      canvas.drawPath(kelopak, _isi(i.isEven ? _muda : _sedang));
      canvas.restore();
    }
    canvas.drawCircle(pusat, r * 0.28, _isi(_pucat));
    canvas.drawCircle(pusat, r * 0.13, _isi(_hijau));
  }

  @override
  bool shouldRepaint(_Ukiran lama) => false;
}
