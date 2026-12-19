import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vinyl_app/db/app_database.dart';
import 'package:vinyl_app/features/onboarding/tracks/tutorial_progress.dart';
import 'package:vinyl_app/features/onboarding/tracks/tutorial_progress_store.dart';
import 'package:vinyl_app/features/onboarding/tracks/tutorial_track.dart';
import 'package:vinyl_app/features/settings/backup_reminder.dart';
import 'package:vinyl_app/features/settings/widgets/collection_backup_tiles.dart';
import 'package:vinyl_app/services/artwork_storage_service.dart';
import 'package:vinyl_app/services/backup/backup_file_gateway.dart';
import 'package:vinyl_app/services/backup/collection_backup_service.dart';
import 'package:vinyl_app/types/side_played.dart';

import '../../support/tutorial_test_support.dart';
import 'backup_reminder_test.dart' show MemoryBackupReminderStore;

class _FakeGateway implements BackupFileGateway {
  String? savedName;
  Uint8List? savedBytes;
  Uint8List? toOpen;
  int opens = 0;
  String? sharedName;
  Uint8List? sharedBytes;
  bool shareCompletes = true;

  @override
  Future<bool> share(String fileName, Uint8List bytes) async {
    sharedName = fileName;
    sharedBytes = bytes;
    return shareCompletes;
  }

  @override
  Future<bool> save(String fileName, Uint8List bytes) async {
    savedName = fileName;
    savedBytes = bytes;
    return true;
  }

  @override
  Future<Uint8List?> open() async {
    opens++;
    return toOpen;
  }
}

void main() {
  late Directory docs;
  late AppDatabase db;
  late CollectionBackupService service;
  late _FakeGateway gateway;
  late IntroSeenTutorialStore tutorial;
  late MemoryBackupReminderStore reminders;

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('groovefolio_backup_ui');
    db = AppDatabase(NativeDatabase.memory());
    service = CollectionBackupService(
      database: db,
      artworkStorage: ArtworkStorageService(
        documentsDirectoryResolver: () async => docs,
      ),
      clock: () => DateTime(2026, 11, 22),
    );
    gateway = _FakeGateway();
    reminders = MemoryBackupReminderStore();
  });

  tearDown(() async {
    await db.close();
    await docs.delete(recursive: true);
  });

  Future<void> seedOneRecord() async {
    await db
        .into(db.artists)
        .insert(
          const Artist(id: 'artist-1', name: 'Nina', createdAt: '2026-01-01'),
        );
    await db
        .into(db.albums)
        .insert(
          const Album(
            id: 'album-1',
            title: 'Pastel Blues',
            artistId: 'artist-1',
            createdAt: '2026-01-01',
          ),
        );
    await db
        .into(db.plays)
        .insert(
          const Play(
            id: 'play-1',
            albumId: 'album-1',
            playedAt: '2026-02-01',
            sidePlayed: SidePlayed.full,
            createdAt: '2026-02-01',
          ),
        );
  }

  Future<void> pump(WidgetTester tester) async {
    tutorial = IntroSeenTutorialStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          collectionBackupServiceProvider.overrideWithValue(service),
          backupFileGatewayProvider.overrideWithValue(gateway),
          backupReminderStoreProvider.overrideWithValue(reminders),
          backupClockProvider.overrideWithValue(() => DateTime(2026, 12, 19)),
          tutorialProgressStoreProvider.overrideWithValue(tutorial),
          tutorialEvidenceReaderProvider.overrideWithValue(
            () async =>
                const TutorialEvidence(records: 1, plays: 1, nfcTags: 0),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: CollectionBackupTiles())),
      ),
    );
  }

  Future<void> backUpTo(WidgetTester tester, String option) async {
    await tester.tap(find.byKey(const Key('backup-collection')));
    await tester.pumpAndSettle();
    expect(find.text('Where should the backup go?'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(Key(option)));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
  }

  Future<void> earnedBadge(WidgetTester tester) => tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );

  testWidgets('Save to this phone saves a dated backup file', (tester) async {
    await tester.runAsync(seedOneRecord);
    await pump(tester);
    await backUpTo(tester, 'backup-save-here');

    expect(gateway.savedName, 'groovefolio-backup-2026-11-22.zip');
    expect(gateway.sharedName, isNull);
    final contents = service.readBackup(gateway.savedBytes!);
    expect(contents.summary.albums, 1);
    expect(contents.summary.plays, 1);
    expect(find.textContaining('Backup saved on this phone.'), findsOneWidget);
    // A real backup earns the tutorial's Safe Keeper badge quietly.
    await earnedBadge(tester);
    expect(tutorial.saved.completed, contains(TutorialTrack.backup));
  });

  testWidgets('Share sends the same backup to another app', (tester) async {
    await tester.runAsync(seedOneRecord);
    await pump(tester);
    await backUpTo(tester, 'backup-share');

    expect(gateway.sharedName, 'groovefolio-backup-2026-11-22.zip');
    expect(gateway.savedName, isNull);
    expect(service.readBackup(gateway.sharedBytes!).summary.albums, 1);
    expect(
      find.text('Backup ready. Check it arrived where you sent it.'),
      findsOneWidget,
    );
    await earnedBadge(tester);
    expect(tutorial.saved.completed, contains(TutorialTrack.backup));
    expect(reminders.last, DateTime(2026, 12, 19));
    expect(find.textContaining('Last backed up today.'), findsOneWidget);
  });

  testWidgets('shows when the collection was last backed up', (tester) async {
    reminders.last = DateTime(2026, 11, 28);
    await pump(tester);
    await tester.pump();
    expect(find.textContaining('Last backed up 3 weeks ago.'), findsOneWidget);
  });

  testWidgets('opens the backup choice when asked to from Collection', (
    tester,
  ) async {
    tutorial = IntroSeenTutorialStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          collectionBackupServiceProvider.overrideWithValue(service),
          backupFileGatewayProvider.overrideWithValue(gateway),
          backupReminderStoreProvider.overrideWithValue(reminders),
          tutorialProgressStoreProvider.overrideWithValue(tutorial),
        ],
        child: const MaterialApp(
          home: Scaffold(body: CollectionBackupTiles(startBackup: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Where should the backup go?'), findsOneWidget);
  });

  testWidgets('closing the share sheet earns nothing and says nothing', (
    tester,
  ) async {
    gateway.shareCompletes = false;
    await tester.runAsync(seedOneRecord);
    await pump(tester);
    await backUpTo(tester, 'backup-share');

    expect(find.textContaining('Backup ready'), findsNothing);
    expect(reminders.last, isNull);
    await earnedBadge(tester);
    expect(tutorial.saved.completed, isNot(contains(TutorialTrack.backup)));
  });

  testWidgets('dismissing the choice makes no backup', (tester) async {
    await tester.runAsync(seedOneRecord);
    await pump(tester);
    await tester.tap(find.byKey(const Key('backup-collection')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(gateway.savedName, isNull);
    expect(gateway.sharedName, isNull);
    expect(find.byKey(const Key('backup-collection')), findsOneWidget);
  });

  testWidgets('Restore explains it needs an empty collection', (tester) async {
    await tester.runAsync(seedOneRecord);
    await pump(tester);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('restore-collection')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    expect(find.text('Restore needs an empty collection'), findsOneWidget);
    expect(gateway.opens, 0);
  });

  testWidgets('Restore shows what is in the backup, then restores it', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await seedOneRecord();
      gateway.toOpen = await service.createBackup();
      await db.delete(db.albums).go();
    });
    await pump(tester);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('restore-collection')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.text('Restore this backup?'), findsOneWidget);
    expect(
      find.textContaining('1 record, 1 play and 0 covers'),
      findsOneWidget,
    );

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('confirm-restore')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    expect(find.text('Restored 1 record and 1 play.'), findsOneWidget);
    final albums = await tester.runAsync(() => db.select(db.albums).get());
    expect(
      albums!.single.title,
      'Pastel Blues',
    ); // The restored file counts as a backup, dated when it was made.
    expect(reminders.last?.toLocal().day, 22);
  });

  testWidgets('Restore reports a file that is not a backup', (tester) async {
    gateway.toOpen = Uint8List.fromList([1, 2, 3]);
    await pump(tester);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('restore-collection')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    expect(find.text('That file isn’t a Groovefolio backup.'), findsOneWidget);
  });
}
