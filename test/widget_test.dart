import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/main.dart';
import 'package:grigoras/widgets/grigoras_mascot.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Welcome loads saved name and mascot', (tester) async {
    SharedPreferences.setMockInitialValues({'username': 'Ana'});
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();
    expect(find.byType(MascotImage), findsOneWidget);
    expect(find.text('Ana'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
