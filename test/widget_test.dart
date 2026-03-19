import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:offline_sync_demo/main.dart';

void main() {
  testWidgets('App boots with offline-first title', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: OfflineSyncApp()));
    // Avoid pumpAndSettle: connectivity/async work can keep scheduling frames in tests.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Offline-first Notes'), findsOneWidget);
  });
}
