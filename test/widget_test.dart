import 'package:flutter_test/flutter_test.dart';

import 'package:souq_albayaa/main.dart';

void main() {
  testWidgets('market opens in Arabic with demo listings', (tester) async {
    await tester.pumpWidget(const SouqApp());
    await tester.pumpAndSettle();

    expect(find.text('سوق البياع'), findsOneWidget);
    expect(find.text('إعلانات قريبة منك'), findsOneWidget);
    expect(find.text('آيفون 14 برو ماكس'), findsOneWidget);
    expect(find.text('850,000 د.ع'), findsOneWidget);
  });
}
