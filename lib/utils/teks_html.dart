/// Alat bantu untuk isi fawaidh yang tersimpan sebagai HTML ringkas
/// (hasil editor WYSIWYG di web).
///
/// Yang dibutuhkan aplikasi hanya dua: **ringkasan teks** untuk daftar, dan
/// **teks bersih** saat pembaca menekan "Salin" — hasil salinannya biasa
/// ditempel ke WhatsApp, jadi tidak boleh ada tag.
///
/// Fungsi ini sengaja sederhana: isi HTML sudah dibersihkan di server
/// (hanya p, br, strong, em, u, ol, ul, li, blockquote, h2, h3), jadi tidak
/// perlu parser HTML penuh.
class TeksHtml {
  TeksHtml._();

  /// Membuang tag dan mengubah batas paragraf menjadi baris baru.
  static String kePolos(String html) {
    var teks = html.replaceAll(
      RegExp(r'<br\s*/?>', caseSensitive: false),
      '\n',
    );

    teks = teks.replaceAll(
      RegExp(r'</(p|li|h2|h3|blockquote|div|ul|ol)>', caseSensitive: false),
      '\n',
    );

    teks = teks.replaceAll(RegExp(r'<[^>]*>'), '');
    teks = _bukaEntitas(teks);

    teks = teks.replaceAll(RegExp(r'[ \t]+\n'), '\n');
    teks = teks.replaceAll(RegExp(r'[ \t]{2,}'), ' ');
    teks = teks.replaceAll(RegExp(r'\n{3,}'), '\n\n');

    return teks.trim();
  }

  /// `true` kalau HTML-nya tidak berisi teks sama sekali.
  static bool kosong(String html) => kePolos(html).isEmpty;

  static String _bukaEntitas(String teks) {
    return teks
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&rsquo;', '’')
        .replaceAll('&lsquo;', '‘');
  }
}
