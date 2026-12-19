import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vinyl_app/db/app_database.dart';
import 'package:vinyl_app/db/database_provider.dart';
import 'package:vinyl_app/main.dart';
import 'package:vinyl_app/routing/router.dart';
import 'package:vinyl_app/services/discogs/discogs_providers.dart';
import 'package:vinyl_app/services/nfc/nfc_platform_adapter.dart';
import 'package:vinyl_app/services/nfc/nfc_service.dart';
import 'package:vinyl_app/types/side_played.dart';

import '../support/tutorial_test_support.dart';

/// Runs Flutter's accessibility checks on every main screen, in light and
/// dark mode: tap targets at least 48 dp, tappable things have a label, and
/// text contrast at least 4.5:1 (3:1 for large text). The barcode scanner
/// (camera) and the walk-through overlay are not covered.
///
/// A small collection with plays, so Stats, Discover and Album detail show
/// their real content rather than empty states.
Future<AppDatabase> seed() async {
  final db = AppDatabase(NativeDatabase.memory());
  final t = DateTime.utc(2026, 1, 1).toIso8601String();
  await db.batch((b) {
    for (var a = 0; a < 6; a++) {
      b.insert(
        db.artists,
        ArtistsCompanion.insert(id: 'ar$a', name: 'Artist $a', createdAt: t),
      );
    }
    for (var g = 0; g < 4; g++) {
      b.insert(
        db.genres,
        GenresCompanion.insert(id: 'g$g', name: 'Genre $g', createdAt: t),
      );
    }
    for (var i = 0; i < 12; i++) {
      b.insert(
        db.albums,
        AlbumsCompanion.insert(
          id: 'a$i',
          title: 'Title $i',
          artistId: 'ar${i % 6}',
          createdAt: DateTime.utc(2025, 1 + i % 12, 1).toIso8601String(),
        ),
      );
      b.insert(
        db.albumGenres,
        AlbumGenresCompanion.insert(albumId: 'a$i', genreId: 'g${i % 4}'),
      );
    }
    for (var p = 0; p < 60; p++) {
      b.insert(
        db.plays,
        PlaysCompanion.insert(
          id: 'p$p',
          albumId: 'a${(p * 5) % 12}',
          playedAt: DateTime.utc(
            2025 + p % 2,
            1 + p % 12,
            1 + p % 28,
            20,
          ).toIso8601String(),
          sidePlayed: SidePlayed.full,
          createdAt: t,
        ),
      );
    }
  });
  return db;
}

const routes = [
  '/',
  '/stats',
  '/discover',
  '/album/a0',
  '/album/a0/edit',
  '/album/new',
  '/play/log',
  '/settings',
  '/settings/nfc-help',
  '/settings/report-problem',
];

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'main screens meet accessibility guidelines in ${dark ? 'dark' : 'light'} mode',
      (tester) async {
        final handle = tester.ensureSemantics();
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        late AppDatabase db;
        await tester.runAsync(() async => db = await seed());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              appLinksEnabledProvider.overrideWithValue(false),
              skipTutorialWelcome(),
              nfcAvailabilityProvider.overrideWith(
                (ref) async => NfcAvailabilityState.unsupported,
              ),
            ],
            child: const MyApp(),
          ),
        );
        Future<void> settle() async {
          for (var i = 0; i < 10; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 30)),
            );
            await tester.pump(const Duration(milliseconds: 300));
          }
        }

        await settle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MyApp)),
        );
        for (final route in routes) {
          container.read(routerProvider).go(route);
          await settle();
          for (final guideline in [
            androidTapTargetGuideline,
            labeledTapTargetGuideline,
            textContrastGuideline,
          ]) {
            await expectLater(
              tester,
              meetsGuideline(guideline),
              reason: '$route (${dark ? 'dark' : 'light'})',
            );
          }
        }
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(db.close);
        handle.dispose();
      },
    );
  }
}
