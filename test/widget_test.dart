// ignore_for_file: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:castiron/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('shows onboarding and navigates to Recipe Box on skip', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: App()));
    await tester.pumpAndSettle();

    expect(find.text('Welcome to Castiron'), findsOneWidget);

    // Tap Skip in top nav bar to finish onboarding
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(find.text('Recipes'), findsOneWidget);
  });
}
