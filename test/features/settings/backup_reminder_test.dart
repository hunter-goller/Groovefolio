import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vinyl_app/db/app_database.dart';
import 'package:vinyl_app/db/database_provider.dart';
import 'package:vinyl_app/features/albums/screens/collection_screen.dart';
import 'package:vinyl_app/features/settings/backup_reminder.dart';
import 'package:vinyl_app/providers/album_providers.dart';
import 'package:vinyl_app/routing/app_routes.dart';
import 'package:vinyl_app/theme/app_theme.dart';

import '../../support/tutorial_test_support.dart';

class MemoryBackupReminderStore implements BackupReminderStore {
  DateTime? last;
  DateTime? snoozed;

  @override
  Future<DateTime?> readLastBackup() async => last;
  @override
  Future<void> writeLastBackup(DateTime at) async => last = at;
  @override
  Future<DateTime?> readSnoozedUntil() async => snoozed;
  @override
  Future<void> writeSnoozedUntil(DateTime until) async => snoozed = until;
}

class _BrokenStore implements BackupReminderStore {
  @override
  Future<DateTime?> readLastBackup() => throw StateError('locked');
  @override
  Future<void> writeLastBackup(DateTime at) => throw StateError('locked');
  @override
  Future<DateTime?> readSnoozedUntil() => throw StateError('locked');
  @override
  Future<void> writeSnoozedUntil(DateTime until) => throw StateError('locked');
}

final now = DateTime(2026, 12, 19, 10);

List<CollectionAlbum> rows(int count, {DateTime? added}) => [
  for (var i = 0; i < count; i++)
    CollectionAlbum(
      album: Album(
        id: 'a$i',
        title: 'Record $i',
        artistId: 'ar',
        createdAt: (added ?? now.subtract(const Duration(days: 30)))
            .toUtc()
            .toIso8601String(),
      ),
      artist: const Artist(id: 'ar', name: 'Artist', createdAt: '2026-01-01'),
      playCount: 0,
      lastPlayedAt: null,
    ),
];

void main() {
  group('labels', () {
    test('say how long ago in plain words', () {
      expect(lastBackupLabel(null, now), 'Not backed up yet');
      expect(lastBackupLabel(now, now), 'Last backed up today');
      expect(
        lastBackupLabel(DateTime(2026, 12, 18, 23), now),
        'Last backed up yesterday',
      );
      expect(agoLabel(5), '5 days ago');
      expect(agoLabel(21), '3 weeks ago');
      expect(agoLabel(75), '2 months ago');
      expect(agoLabel(800), '2 years ago');
    });
  });

  group('when to remind', () {
    bool show(BackupStatus? status, List<CollectionAlbum>? albums) =>
        BackupNudge.shouldShow(status: status, albums: albums, now: now);

    test('never with unreadable storage or a tiny collection', () {
      expect(show(null, rows(50)), isFalse);
      expect(show(const BackupStatus(), rows(4)), isFalse);
      expect(show(const BackupStatus(), null), isFalse);
    });

    test('first reminder once the collection has been used a week', () {
      expect(show(const BackupStatus(), rows(5)), isTrue);
      expect(
        show(
          const BackupStatus(),
          rows(5, added: now.subtract(const Duration(days: 3))),
        ),
        isFalse,
      );
    });

    test('again when the last backup is a month old', () {
      expect(
        show(
          BackupStatus(lastBackup: now.subtract(const Duration(days: 29))),
          rows(5),
        ),
        isFalse,
      );
      expect(
        show(
          BackupStatus(lastBackup: now.subtract(const Duration(days: 30))),
          rows(5),
        ),
        isTrue,
      );
    });

    test('not while snoozed', () {
      expect(
        show(
          BackupStatus(snoozedUntil: now.add(const Duration(days: 1))),
          rows(5),
        ),
        isFalse,
      );
      expect(
        show(
          BackupStatus(snoozedUntil: now.subtract(const Duration(days: 1))),
          rows(5),
        ),
        isTrue,
      );
    });
  });

  group('BackupStatusController', () {
    ProviderContainer container(BackupReminderStore store) {
      final c = ProviderContainer(
        overrides: [
          backupReminderStoreProvider.overrideWithValue(store),
          backupClockProvider.overrideWithValue(() => now),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('records a backup and keeps only newer dates', () async {
      final store = MemoryBackupReminderStore();
      final c = container(store);
      await c.read(backupStatusProvider.future);
      await c.read(backupStatusProvider.notifier).recordBackup();
      expect(store.last, now);
      // An older restored backup doesn't move the date back.
      await c
          .read(backupStatusProvider.notifier)
          .recordBackup(DateTime(2026, 1, 1));
      expect(c.read(backupStatusProvider).value?.lastBackup, now);
    });

    test('Not now hides the reminder for two weeks', () async {
      final store = MemoryBackupReminderStore();
      final c = container(store);
      await c.read(backupStatusProvider.future);
      await c.read(backupStatusProvider.notifier).snoozeReminder();
      expect(store.snoozed, now.add(const Duration(days: 14)));
    });

    test('unreadable storage means unknown, not an error', () async {
      final c = container(_BrokenStore());
      expect(await c.read(backupStatusProvider.future), isNull);
      await c.read(backupStatusProvider.notifier).recordBackup();
      expect(c.read(backupStatusProvider).value?.lastBackup, now);
    });
  });

  group('Collection reminder', () {
    late AppDatabase db;
    late MemoryBackupReminderStore store;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = MemoryBackupReminderStore();
    });
    tearDown(() => db.close());

    Future<void> pumpCollection(WidgetTester tester, {int records = 6}) async {
      await tester.runAsync(() async {
        await db
            .into(db.artists)
            .insert(
              const Artist(id: 'ar', name: 'Nina', createdAt: '2026-01-01'),
            );
        for (var i = 0; i < records; i++) {
          await db
              .into(db.albums)
              .insert(
                Album(
                  id: 'a$i',
                  title: 'Record $i',
                  artistId: 'ar',
                  createdAt: '2026-11-01T00:00:00.000Z',
                ),
              );
        }
      });
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const CollectionScreen()),
          GoRoute(
            path: AppRoutes.settings,
            builder: (_, state) =>
                Text('settings backup=${state.uri.queryParameters['backup']}'),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            skipTutorialWelcome(),
            backupReminderStoreProvider.overrideWithValue(store),
            backupClockProvider.overrideWithValue(() => now),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }

    testWidgets('asks for a first backup and opens Settings to do it', (
      tester,
    ) async {
      await pumpCollection(tester);
      expect(find.byKey(const Key('collection-backup-nudge')), findsOneWidget);
      expect(
        find.textContaining('Your 6 records are only on this phone'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('collection-backup-nudge-go')));
      await tester.pumpAndSettle();
      expect(find.text('settings backup=now'), findsOneWidget);
    });

    testWidgets('Not now hides it and remembers', (tester) async {
      await pumpCollection(tester);
      await tester.tap(find.byKey(const Key('collection-backup-nudge-later')));
      await tester.pump();
      expect(find.byKey(const Key('collection-backup-nudge')), findsNothing);
      expect(store.snoozed, now.add(const Duration(days: 14)));
    });

    testWidgets('says how old the last backup is', (tester) async {
      store.last = DateTime(2026, 11, 7);
      await pumpCollection(tester);
      expect(
        find.textContaining('Your last backup was 6 weeks ago'),
        findsOneWidget,
      );
    });

    testWidgets('stays away after a recent backup', (tester) async {
      store.last = DateTime(2026, 12, 10);
      await pumpCollection(tester);
      expect(find.byKey(const Key('collection-backup-nudge')), findsNothing);
    });
  });
}
