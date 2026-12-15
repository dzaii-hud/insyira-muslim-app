import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insyira_muslim_app/screens/detail_surah_screen.dart';

void main() {
  Future<void> pasang(WidgetTester tester, int jumlahBaris) =>
      tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 300,
              height: 400,
              child: IsiHalamanMushaf(
                children: [
                  for (var i = 0; i < jumlahBaris; i++)
                    SizedBox(key: ValueKey(i), width: 300, height: 50),
                ],
              ),
            ),
          ),
        ),
      );

  testWidgets('isi yang muat disebar rata tanpa dikecilkan', (tester) async {
    await pasang(tester, 3);
    final bingkai = tester.getRect(find.byType(IsiHalamanMushaf));
    final pertama = tester.getRect(find.byKey(const ValueKey(0)));
    final terakhir = tester.getRect(find.byKey(const ValueKey(2)));

    expect(pertama.height, 50);
    expect(pertama.top - bingkai.top, closeTo(62.5, 0.1));
    expect(bingkai.bottom - terakhir.bottom, closeTo(62.5, 0.1));
  });

  testWidgets('isi yang terlalu tinggi dikecilkan, tidak keluar bingkai', (
    tester,
  ) async {
    await pasang(tester, 12);
    final bingkai = tester.getRect(find.byType(IsiHalamanMushaf));
    final pertama = tester.getRect(find.byKey(const ValueKey(0)));
    final terakhir = tester.getRect(find.byKey(const ValueKey(11)));

    expect(tester.takeException(), isNull);
    expect(pertama.top, greaterThanOrEqualTo(bingkai.top - 0.1));
    expect(terakhir.bottom, lessThanOrEqualTo(bingkai.bottom + 0.1));
    expect(pertama.height, lessThan(50));
  });
}
