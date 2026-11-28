import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insyira_muslim_app/widgets/teks_markdown.dart';

const TextStyle _gaya = TextStyle(fontSize: 14);

void main() {
  test('judul markdown dikenali sesuai tingkatnya', () {
    final List<BlokMarkdown> blok = MarkdownRingkas.parse(
      '# Satu\n## Dua\n### Tiga',
    );

    expect(blok.map((BlokMarkdown b) => b.jenis), <JenisBlokMarkdown>[
      JenisBlokMarkdown.judul1,
      JenisBlokMarkdown.judul2,
      JenisBlokMarkdown.judul3,
    ]);
    expect(blok.first.isi, 'Satu');
  });

  test('daftar bernomor & butir dipisah menjadi blok sendiri', () {
    final List<BlokMarkdown> blok = MarkdownRingkas.parse(
      '1. Pertama\n2. Kedua\n\n- Butir A\n- Butir B',
    );

    expect(blok.length, 2);
    expect(blok[0].jenis, JenisBlokMarkdown.nomor);
    expect(blok[0].butir, <String>['Pertama', 'Kedua']);
    expect(blok[1].jenis, JenisBlokMarkdown.butir);
    expect(blok[1].butir, <String>['Butir A', 'Butir B']);
  });

  test('baris tanpa penanda digabung menjadi satu paragraf', () {
    final List<BlokMarkdown> blok = MarkdownRingkas.parse(
      'Baris pertama\nbaris kedua',
    );

    expect(blok.single.jenis, JenisBlokMarkdown.paragraf);
    expect(blok.single.isi, 'Baris pertama baris kedua');
  });

  test('teks tebal dan miring dipecah menjadi span berbeda', () {
    final List<TextSpan> span = MarkdownRingkas.inline(
      'Halo **dunia** dan *akhirat*',
      _gaya,
    );

    final TextSpan tebal = span.firstWhere((TextSpan s) => s.text == 'dunia');
    final TextSpan miring = span.firstWhere(
      (TextSpan s) => s.text == 'akhirat',
    );

    expect(tebal.style?.fontWeight, FontWeight.bold);
    expect(miring.style?.fontStyle, FontStyle.italic);
  });

  test('penanda yang tidak ditutup dibiarkan apa adanya', () {
    final List<BlokMarkdown> blok = MarkdownRingkas.parse('Harga **seratus');

    expect(blok.single.isi, 'Harga **seratus');

    final List<TextSpan> span = MarkdownRingkas.inline(
      'Harga **seratus',
      _gaya,
    );
    // Tidak ada yang hilang: seluruh teks tetap bisa dibaca.
    expect(span.map((TextSpan s) => s.text).join(), 'Harga **seratus');
  });

  test('kePolos membuang penanda untuk ringkasan daftar', () {
    expect(
      MarkdownRingkas.kePolos('## Judul\n\n**Tebal** dan *miring*\n\n1. Satu'),
      'Judul Tebal dan miring Satu',
    );
  });
}
