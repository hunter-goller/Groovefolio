import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:vinyl_app/providers/album_providers.dart';

/// Remembers when the collection was last backed up, and until when the
/// Collection reminder is snoozed. Both are kept on this phone only.
abstract interface class BackupReminderStore {
  Future<DateTime?> readLastBackup();
  Future<void> writeLastBackup(DateTime at);
  Future<DateTime?> readSnoozedUntil();
  Future<void> writeSnoozedUntil(DateTime until);
}

class SecureBackupReminderStore implements BackupReminderStore {
  const SecureBackupReminderStore();
  static const _storage = FlutterSecureStorage();
  static const _lastKey = 'groovefolio.backup.last';
  static const _snoozeKey = 'groovefolio.backup.reminderSnoozedUntil';

  Future<DateTime?> _read(String key) async {
    final value = await _storage.read(key: key);
    return value == null ? null : DateTime.tryParse(value)?.toLocal();
  }

  Future<void> _write(String key, DateTime at) =>
      _storage.write(key: key, value: at.toUtc().toIso8601String());

  @override
  Future<DateTime?> readLastBackup() => _read(_lastKey);
  @override
  Future<void> writeLastBackup(DateTime at) => _write(_lastKey, at);
  @override
  Future<DateTime?> readSnoozedUntil() => _read(_snoozeKey);
  @override
  Future<void> writeSnoozedUntil(DateTime until) => _write(_snoozeKey, until);
}

final backupReminderStoreProvider = Provider<BackupReminderStore>(
  (ref) => const SecureBackupReminderStore(),
);

/// Overridden in tests.
final backupClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

class BackupStatus {
  const BackupStatus({this.lastBackup, this.snoozedUntil});
  final DateTime? lastBackup;
  final DateTime? snoozedUntil;
}

/// Null while loading, or if storage can't be read: then Settings shows no
/// date and Collection never nags.
class BackupStatusController extends AsyncNotifier<BackupStatus?> {
  /// How long Not now hides the Collection reminder.
  static const snooze = Duration(days: 14);

  @override
  Future<BackupStatus?> build() async {
    try {
      final store = ref.read(backupReminderStoreProvider);
      return BackupStatus(
        lastBackup: await store.readLastBackup(),
        snoozedUntil: await store.readSnoozedUntil(),
      );
    } on Object {
      return null;
    }
  }

  /// After a backup was saved or shared. [at] defaults to now; a restore
  /// passes the restored backup's own date, which is only kept if newer.
  Future<void> recordBackup([DateTime? at]) async {
    final when = at ?? ref.read(backupClockProvider)();
    final current = state.value;
    final previous = current?.lastBackup;
    if (previous != null && !when.isAfter(previous)) return;
    state = AsyncData(
      BackupStatus(lastBackup: when, snoozedUntil: current?.snoozedUntil),
    );
    try {
      await ref.read(backupReminderStoreProvider).writeLastBackup(when);
    } on Object {
      // Shown for now; the next launch may not remember it.
    }
  }

  Future<void> snoozeReminder() async {
    final until = ref.read(backupClockProvider)().add(snooze);
    state = AsyncData(
      BackupStatus(lastBackup: state.value?.lastBackup, snoozedUntil: until),
    );
    try {
      await ref.read(backupReminderStoreProvider).writeSnoozedUntil(until);
    } on Object {
      // Hidden for now; it may come back after a restart.
    }
  }
}

final backupStatusProvider =
    AsyncNotifierProvider<BackupStatusController, BackupStatus?>(
      BackupStatusController.new,
    );

/// "Last backed up 3 weeks ago" for the Settings row.
String lastBackupLabel(DateTime? last, DateTime now) {
  if (last == null) return 'Not backed up yet';
  final days = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(last.year, last.month, last.day)).inDays;
  return 'Last backed up ${agoLabel(days)}';
}

/// "today", "yesterday", "5 days ago", "3 weeks ago", "2 months ago".
String agoLabel(int days) {
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 14) return '$days days ago';
  if (days < 60) return '${days ~/ 7} weeks ago';
  if (days < 730) return '${days ~/ 30} months ago';
  return '${days ~/ 365} years ago';
}

/// The Collection reminder: worth showing once there's something to lose.
abstract final class BackupNudge {
  /// Fewer records than this are quick to add again.
  static const minRecords = 5;

  /// With no backup yet, wait until the collection has been in use this long.
  static const firstReminderAfter = Duration(days: 7);

  /// Remind again when the last backup is this old.
  static const remindAfter = Duration(days: 30);

  static bool shouldShow({
    required BackupStatus? status,
    required List<CollectionAlbum>? albums,
    required DateTime now,
  }) {
    if (status == null || albums == null) return false;
    if (albums.length < minRecords) return false;
    final snoozed = status.snoozedUntil;
    if (snoozed != null && now.isBefore(snoozed)) return false;
    final last = status.lastBackup;
    if (last != null) return now.difference(last) >= remindAfter;
    final firstAdded = albums
        .map((row) => DateTime.tryParse(row.album.createdAt))
        .whereType<DateTime>()
        .fold<DateTime?>(
          null,
          (earliest, at) =>
              earliest == null || at.isBefore(earliest) ? at : earliest,
        );
    return firstAdded != null &&
        now.difference(firstAdded.toLocal()) >= firstReminderAfter;
  }
}

/// Whether Collection should show the backup reminder right now.
final showBackupNudgeProvider = Provider.autoDispose<bool>((ref) {
  return BackupNudge.shouldShow(
    status: ref.watch(backupStatusProvider).value,
    albums: ref.watch(albumsProvider).value,
    now: ref.watch(backupClockProvider)(),
  );
});
