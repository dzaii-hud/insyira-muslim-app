import 'package:flutter_test/flutter_test.dart';
import 'package:insyira_muslim_app/utils/teks_html.dart';

void main() {
  test('membuang tag dan memisahkan paragraf dengan baris baru', () {
    expect(TeksHtml.kePolos('<p>Satu</p><p>Dua</p>'), 'Satu\nDua');
  });

  test('daftar bernomor menjadi baris terpisah', () {
    expect(
      TeksHtml.kePolos('<ol><li>Pertama</li><li>Kedua</li></ol>'),
      'Pertama\nKedua',
    );
  });

  test('br menjadi baris baru', () {
    expect(TeksHtml.kePolos('a<br>b'), 'a\nb');
  });

  test('membuka entitas umum', () {
    expect(TeksHtml.kePolos('<p>A &amp; B &nbsp; C</p>'), 'A & B C');
  });

  test('HTML tanpa teks dianggap kosong', () {
    expect(TeksHtml.kosong('<p><br></p>'), isTrue);
    expect(TeksHtml.kosong('<p>ada</p>'), isFalse);
  });
}
