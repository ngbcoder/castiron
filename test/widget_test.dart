// ignore_for_file: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:castiron/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'castiron_onboarding_complete': false,
      'castiron_permission_gate_done': true,
    });
  });

  testWidgets('shows onboarding and navigates to Recipe Box on skip', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: App()));
    await tester.pumpAndSettle();

    expect(find.text('Connect Your Vercel Backend'), findsOneWidget);

    // Tap skip for now (scroll it into view: onboarding is taller
    // than the default 800x600 test surface with the account card)
    await tester.ensureVisible(find.text('Skip for now (Local Only)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip for now (Local Only)'));
    await tester.pumpAndSettle();

    expect(find.text('Recipes'), findsOneWidget);
    expect(find.text('No recipes yet'), findsOneWidget);
    expect(find.text('Add recipe'), findsOneWidget);
  });
}
