import 'package:flutter/material.dart';

/// Satu blok hasil pembacaan Markdown.
enum JenisBlokMarkdown { judul1, judul2, judul3, paragraf, butir, nomor, kutip }

/// Blok Markdown yang sudah dipisahkan dari teksnya.
class BlokMarkdown {
  const BlokMarkdown(
    this.jenis, {
    this.isi = '',
    this.butir = const <String>[],
  });

  final JenisBlokMarkdown jenis;
  final String isi;
  final List<String> butir;
}

/// Penampil teks Markdown sederhana untuk isi fawaidh.
///
/// Kenapa tidak memakai paket Markdown pihak ketiga?
/// Yang dibutuhkan hanya: judul, tebal, miring, poin bernomor, butir, dan
/// kutipan. Penulis sendiri (parser di bawah) membuat perilakunya bisa diuji
/// tanpa widget, tidak menambah dependensi, dan — yang penting — **tidak
/// pernah melempar error**: penanda yang tidak ditutup ditampilkan apa adanya,
/// bukan membuat halaman baca gagal.
///
/// Isi HTML mentah sengaja TIDAK didukung. Server juga sudah membuangnya saat
/// pratinjau, jadi tidak ada jalur HTML masuk ke aplikasi.
class TeksMarkdown extends StatelessWidget {
  const TeksMarkdown({
    super.key,
    required this.teks,
    required this.gayaDasar,
    this.warnaButir,
    this.jarakAntarBlok = 10,
  });

  final String teks;
  final TextStyle gayaDasar;
  final Color? warnaButir;
  final double jarakAntarBlok;

  @override
  Widget build(BuildContext context) {
    final List<BlokMarkdown> blok = MarkdownRingkas.parse(teks);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (int i = 0; i < blok.length; i++)
          Padding(
            padding: EdgeInsets.only(
              bottom: i == blok.length - 1 ? 0 : jarakAntarBlok,
            ),
            child: _buildBlok(context, blok[i]),
          ),
      ],
    );
  }

  Widget _buildBlok(BuildContext context, BlokMarkdown blok) {
    switch (blok.jenis) {
      case JenisBlokMarkdown.judul1:
        return _teks(
          blok.isi,
          gayaDasar.copyWith(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            height: 1.35,
          ),
        );
      case JenisBlokMarkdown.judul2:
        return _teks(
          blok.isi,
          gayaDasar.copyWith(
            fontSize: 19,
            fontWeight: FontWeight.bold,
            height: 1.4,
          ),
        );
      case JenisBlokMarkdown.judul3:
        return _teks(
          blok.isi,
          gayaDasar.copyWith(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            height: 1.4,
          ),
        );
      case JenisBlokMarkdown.paragraf:
        return _teks(blok.isi, gayaDasar.copyWith(height: 1.75));
      case JenisBlokMarkdown.kutip:
        return Container(
          padding: const EdgeInsets.only(left: 12),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: (warnaButir ?? gayaDasar.color ?? Colors.grey)
                    .withValues(alpha: 0.6),
                width: 3,
              ),
            ),
          ),
          child: _teks(
            blok.isi,
            gayaDasar.copyWith(height: 1.7, fontStyle: FontStyle.italic),
          ),
        );
      case JenisBlokMarkdown.butir:
      case JenisBlokMarkdown.nomor:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (int i = 0; i < blok.butir.length; i++)
              Padding(
                padding: EdgeInsets.only(
                  bottom: i == blok.butir.length - 1 ? 0 : 6,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SizedBox(
                      width: 24,
                      child: Text(
                        blok.jenis == JenisBlokMarkdown.nomor
                            ? '${i + 1}.'
                            : '•',
                        style: gayaDasar.copyWith(
                          height: 1.7,
                          fontWeight: FontWeight.w600,
                          color: warnaButir ?? gayaDasar.color,
                        ),
                      ),
                    ),
                    Expanded(
                      child: _teks(
                        blok.butir[i],
                        gayaDasar.copyWith(height: 1.7),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
    }
  }

  Widget _teks(String isi, TextStyle gaya) {
    return Text.rich(TextSpan(children: MarkdownRingkas.inline(isi, gaya)));
  }
}

/// Pembaca Markdown ringkas — fungsi murni, dipakai juga oleh tes.
class MarkdownRingkas {
  MarkdownRingkas._();

  /// Memecah teks menjadi blok. Tidak pernah melempar error.
  static List<BlokMarkdown> parse(String teks) {
    final String rata = teks.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final List<String> baris = rata.split('\n');

    final List<BlokMarkdown> hasil = <BlokMarkdown>[];
    final List<String> paragraf = <String>[];
    List<String>? daftar;
    JenisBlokMarkdown? jenisDaftar;

    void tutupParagraf() {
      if (paragraf.isEmpty) return;
      hasil.add(
        BlokMarkdown(
          JenisBlokMarkdown.paragraf,
          isi: _rapikan(paragraf.join(' ')),
        ),
      );
      paragraf.clear();
    }

    void tutupDaftar() {
      if (daftar == null || daftar!.isEmpty) {
        daftar = null;
        jenisDaftar = null;
        return;
      }
      hasil.add(
        BlokMarkdown(
          jenisDaftar ?? JenisBlokMarkdown.butir,
          butir: List<String>.from(daftar!),
        ),
      );
      daftar = null;
      jenisDaftar = null;
    }

    void tutupSemua() {
      tutupParagraf();
      tutupDaftar();
    }

    for (final String barisMentah in baris) {
      final String b = barisMentah.trimRight();

      if (b.trim().isEmpty) {
        tutupSemua();
        continue;
      }

      final RegExpMatch? judul = RegExp(
        r'^(#{1,3})\s+(.*)$',
      ).firstMatch(b.trim());
      if (judul != null) {
        tutupSemua();
        final int level = judul.group(1)!.length;
        hasil.add(
          BlokMarkdown(
            level == 1
                ? JenisBlokMarkdown.judul1
                : level == 2
                ? JenisBlokMarkdown.judul2
                : JenisBlokMarkdown.judul3,
            isi: _rapikan(judul.group(2)!),
          ),
        );
        continue;
      }

      final RegExpMatch? butir = RegExp(r'^\s*[-*+]\s+(.*)$').firstMatch(b);
      if (butir != null) {
        tutupParagraf();
        if (jenisDaftar != null && jenisDaftar != JenisBlokMarkdown.butir) {
          tutupDaftar();
        }
        jenisDaftar = JenisBlokMarkdown.butir;
        (daftar ??= <String>[]).add(_rapikan(butir.group(1)!));
        continue;
      }

      final RegExpMatch? nomor = RegExp(r'^\s*\d+[.)]\s+(.*)$').firstMatch(b);
      if (nomor != null) {
        tutupParagraf();
        if (jenisDaftar != null && jenisDaftar != JenisBlokMarkdown.nomor) {
          tutupDaftar();
        }
        jenisDaftar = JenisBlokMarkdown.nomor;
        (daftar ??= <String>[]).add(_rapikan(nomor.group(1)!));
        continue;
      }

      final RegExpMatch? kutip = RegExp(r'^\s*>\s?(.*)$').firstMatch(b);
      if (kutip != null) {
        tutupSemua();
        hasil.add(
          BlokMarkdown(JenisBlokMarkdown.kutip, isi: _rapikan(kutip.group(1)!)),
        );
        continue;
      }

      // Baris biasa: gabungkan ke paragraf yang sedang berjalan. Daftar yang
      // sedang terbuka ditutup lebih dulu supaya teks setelah daftar tidak
      // ikut masuk ke butir terakhir.
      tutupDaftar();
      paragraf.add(b.trim());
    }

    tutupSemua();
    return hasil;
  }

  /// Memecah teks menjadi potongan tebal/miring.
  ///
  /// Penanda yang tidak ditutup (mis. satu `*` tunggal) dibiarkan apa adanya —
  /// lebih baik terlihat sebagai karakter daripada seluruh isi menghilang.
  static List<TextSpan> inline(String teks, TextStyle gaya) {
    final List<TextSpan> hasil = <TextSpan>[];
    final RegExp pola = RegExp(r'\*\*(.+?)\*\*|__(.+?)__|\*(.+?)\*|_(.+?)_');
    int posisi = 0;

    for (final RegExpMatch m in pola.allMatches(teks)) {
      if (m.start > posisi) {
        hasil.add(TextSpan(text: teks.substring(posisi, m.start), style: gaya));
      }

      final String isiTebal = m.group(1) ?? m.group(2) ?? '';
      final String isiMiring = m.group(3) ?? m.group(4) ?? '';

      if (isiTebal.isNotEmpty) {
        hasil.add(
          TextSpan(
            text: isiTebal,
            style: gaya.copyWith(fontWeight: FontWeight.bold),
          ),
        );
      } else if (isiMiring.isNotEmpty) {
        hasil.add(
          TextSpan(
            text: isiMiring,
            style: gaya.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      } else {
        hasil.add(TextSpan(text: m.group(0), style: gaya));
      }

      posisi = m.end;
    }

    if (posisi < teks.length) {
      hasil.add(TextSpan(text: teks.substring(posisi), style: gaya));
    }

    if (hasil.isEmpty) {
      hasil.add(TextSpan(text: teks, style: gaya));
    }

    return hasil;
  }

  /// Membuang penanda Markdown — dipakai untuk ringkasan di daftar tulisan.
  static String kePolos(String teks) {
    String buka(RegExp pola, String asal) =>
        asal.replaceAllMapped(pola, (Match m) => m.group(1) ?? '');

    String hasil = teks
        .replaceAll(RegExp(r'^\s*#{1,6}\s*', multiLine: true), '')
        .replaceAll(RegExp(r'^\s*>\s?', multiLine: true), '')
        .replaceAll(RegExp(r'^\s*[-*+]\s+', multiLine: true), '')
        .replaceAll(RegExp(r'^\s*\d+[.)]\s+', multiLine: true), '');

    hasil = buka(RegExp(r'\*\*(.+?)\*\*'), hasil);
    hasil = buka(RegExp(r'__(.+?)__'), hasil);
    hasil = buka(RegExp(r'\*(.+?)\*'), hasil);
    hasil = buka(RegExp(r'_(.+?)_'), hasil);

    return hasil.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _rapikan(String teks) =>
      teks.trim().replaceAll(RegExp(r'\s+'), ' ');
}
