import 'package:flutter_test/flutter_test.dart';
import 'package:egg_incubator/play_preview.dart';

void main() {
  testWidgets('preview renders in absence of hardware without network', (tester) async {
    await tester.pumpWidget(const IncubatorPreview());
    expect(find.textContaining('معاينة محاكاة فقط'), findsOneWidget);
    expect(find.text('37.3°'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.textContaining('SIMULATION ONLY'), findsOneWidget);
  });
}
