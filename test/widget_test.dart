import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vinyl_app/db/app_database.dart';
import 'package:vinyl_app/db/database_provider.dart';
import 'package:vinyl_app/main.dart';
import 'package:vinyl_app/services/discogs/discogs_providers.dart';
import 'package:vinyl_app/services/nfc/nfc_platform_adapter.dart';
import 'package:vinyl_app/services/nfc/nfc_service.dart';

import 'support/tutorial_test_support.dart';

void main() {
  testWidgets('App boots and resolves to the Collection screen', (
    WidgetTester tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var nfcAvailabilityChecks = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          appLinksEnabledProvider.overrideWithValue(false),
          skipTutorialWelcome(),
          nfcAvailabilityProvider.overrideWith((ref) async {
            nfcAvailabilityChecks += 1;
            return NfcAvailabilityState.unsupported;
          }),
        ],
        child: const MyApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.widgetWithText(AppBar, 'My collection'), findsOneWidget);
    expect(find.byKey(const Key('collection-empty-state')), findsOneWidget);
    expect(find.byKey(const Key('collection-search-field')), findsNothing);
    expect(find.text('Recent'), findsNothing);
    expect(find.text('A–Z'), findsNothing);
    expect(find.text('Most played'), findsNothing);
    expect(nfcAvailabilityChecks, 1);
  });
}
