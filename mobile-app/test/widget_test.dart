import 'package:flutter_test/flutter_test.dart';
import 'package:watt_monitor/main.dart';

void main() {
  testWidgets('WattMonitorApp builds cleanly', (WidgetTester tester) async {
    await tester.pumpWidget(const WattMonitorApp());
    expect(find.text('WattMonitor'), findsOneWidget);
  });
}
