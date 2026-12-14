import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinyl_app/services/diagnostics/error_log.dart';
import 'package:vinyl_app/utils/error_reporting.dart';

void main() {
  late DateTime clock;
  DateTime now() => clock;

  setUp(() => clock = DateTime(2026, 12, 14, 10));
  tearDown(() => ErrorLog.current = null);

  ErrorLog newLog(ErrorLogStore store, {int maxEntries = 50}) =>
      ErrorLog(store: store, now: now, maxEntries: maxEntries);

  test('keeps entries newest first and reloads them next launch', () async {
    final store = MemoryErrorLogStore();
    final log = newLog(store)
      ..currentScreen = (() =>
          '/album/0b6f7d1e-3c1a-4d2e-9f00-1234567890ab/edit')
      ..appVersion = 'Version 1.0.0 (build 1)';
    await log.ready;
    log.record(ErrorKind.handled, 'save record', StateError('first'));
    clock = clock.add(const Duration(minutes: 1));
    log.record(
      ErrorKind.unexpected,
      'widgets library',
      StateError('second'),
      StackTrace.current,
    );
    await log.flush();

    expect(log.entries.map((e) => e.error), [
      'Bad state: second',
      'Bad state: first',
    ]);
    expect(log.entries.first.screen, '/album/:id/edit');
    expect(log.entries.first.stack, contains('error_log_test.dart'));

    final reopened = newLog(store);
    await reopened.ready;
    expect(reopened.entries.map((e) => e.error), [
      'Bad state: second',
      'Bad state: first',
    ]);
    expect(reopened.entries.first.kind, ErrorKind.unexpected);
    expect(reopened.entries.last.appVersion, 'Version 1.0.0 (build 1)');
  });

  test('keeps only the newest entries', () async {
    final log = newLog(MemoryErrorLogStore(), maxEntries: 3);
    for (var i = 0; i < 5; i++) {
      log.record(ErrorKind.handled, 'step $i', StateError('$i'));
    }
    await log.flush();
    expect(log.entries.map((e) => e.where), ['step 4', 'step 3', 'step 2']);
  });

  test('counts the same error repeating instead of filling the log', () async {
    final log = newLog(MemoryErrorLogStore());
    for (var i = 0; i < 30; i++) {
      clock = clock.add(const Duration(milliseconds: 16));
      log.record(ErrorKind.unexpected, 'rendering', StateError('overflow'));
    }
    log.record(ErrorKind.unexpected, 'rendering', StateError('other'));
    await log.flush();
    expect(log.entries, hasLength(2));
    expect(log.entries.last.count, 30);
    expect(log.entries.last.time, DateTime(2026, 12, 14, 10, 0, 0, 480));
  });

  test('offers only unexpected errors from earlier launches, once', () async {
    final store = MemoryErrorLogStore();
    final first = newLog(store);
    first.record(ErrorKind.handled, 'save record', StateError('handled'));
    expect(first.unseenFromEarlierLaunches, 0);
    clock = clock.add(const Duration(seconds: 1));
    first.record(ErrorKind.unexpected, 'widgets library', StateError('boom'));
    // Never offered during the launch that hit it.
    expect(first.unseenFromEarlierLaunches, 0);
    await first.flush();

    clock = clock.add(const Duration(hours: 1));
    final second = newLog(store);
    await second.ready;
    expect(second.unseenFromEarlierLaunches, 1);
    second.markSeen();
    expect(second.unseenFromEarlierLaunches, 0);
    await second.flush();

    clock = clock.add(const Duration(hours: 1));
    final third = newLog(store);
    await third.ready;
    expect(third.unseenFromEarlierLaunches, 0);
    expect(third.entries, hasLength(2));
  });

  test('a damaged log is dropped without breaking anything', () async {
    final store = MemoryErrorLogStore()..contents = '{not json';
    final log = newLog(store);
    await log.ready;
    expect(log.entries, isEmpty);
    log.record(ErrorKind.handled, 'save', StateError('after'));
    await log.flush();
    expect(jsonDecode(store.contents!)['entries'], hasLength(1));
  });

  test('errors recorded while loading are kept after saved ones', () async {
    final store = MemoryErrorLogStore();
    final earlier = newLog(store)
      ..record(ErrorKind.handled, 'old', StateError('old'));
    await earlier.flush();

    final log = newLog(store)
      ..record(ErrorKind.handled, 'new', StateError('new'));
    await log.flush();
    expect(log.entries.map((e) => e.where), ['new', 'old']);
  });

  test('clear empties the log on the phone', () async {
    final store = MemoryErrorLogStore();
    final log = newLog(store)
      ..record(ErrorKind.unexpected, 'x', StateError('x'));
    await log.clear();
    expect(log.entries, isEmpty);
    expect(jsonDecode(store.contents!)['entries'], isEmpty);
  });

  test('a clear while loading keeps the earlier entries away', () async {
    final store = MemoryErrorLogStore();
    final earlier = newLog(store)
      ..record(ErrorKind.handled, 'old', StateError('old'));
    await earlier.flush();

    final log = newLog(store);
    final cleared = log.clear();
    expect(log.entries, isEmpty);
    await cleared;
    await log.flush();
    expect(log.entries, isEmpty);
    expect(jsonDecode(store.contents!)['entries'], isEmpty);
  });

  test('file store writes to the app support folder', () async {
    final folder = await Directory.systemTemp.createTemp('error_log_test');
    addTearDown(() => folder.delete(recursive: true));
    final store = FileErrorLogStore(directory: () async => folder);
    final log = newLog(store)
      ..record(ErrorKind.handled, 'save', StateError('saved'));
    await log.flush();
    expect(File('${folder.path}/error_log.json').existsSync(), isTrue);
    final reopened = newLog(store);
    await reopened.ready;
    expect(reopened.entries.single.error, 'Bad state: saved');
    await store.delete();
    expect(File('${folder.path}/error_log.json').existsSync(), isFalse);
  });

  test('logAppError adds handled errors to the app log', () async {
    final log = newLog(MemoryErrorLogStore());
    ErrorLog.current = log;
    logAppError('import Discogs collection', StateError('rate limited'));
    await log.flush();
    expect(log.entries.single.kind, ErrorKind.handled);
    expect(log.entries.single.where, 'import Discogs collection');
  });

  group('scrubDiagnosticText', () {
    test('removes links, email addresses and secrets', () {
      final scrubbed = scrubDiagnosticText(
        'GET https://api.discogs.com/users/hunter/collection failed for '
        'someone@example.com. Authorization: Bearer abc.def.ghi '
        'token=s3cr3t installation 4f9c2b7e1a8d4c6f9e0b3a5d7c1f2e8a '
        'callback groovefolio://discogs/callback?code=xyz',
      );
      expect(scrubbed, isNot(contains('hunter')));
      expect(scrubbed, isNot(contains('example.com')));
      expect(scrubbed, isNot(contains('abc.def')));
      expect(scrubbed, isNot(contains('s3cr3t')));
      expect(scrubbed, isNot(contains('4f9c2b7e1a8d')));
      expect(scrubbed, isNot(contains('xyz')));
      expect(scrubbed, contains('<link>'));
      expect(scrubbed, contains('<email>'));
    });

    test('keeps stack frames and Dart names readable', () {
      const frame =
          '#0      _DiscogsCollectionImportScreenState._import '
          '(package:vinyl_app/features/settings/screens/'
          'discogs_collection_import_screen.dart:130:7)';
      expect(scrubDiagnosticText(frame), frame);
      expect(
        scrubDiagnosticText('Duplicate key value in albums'),
        'Duplicate key value in albums',
      );
    });
  });

  test('screenName hides record IDs', () {
    expect(
      screenName('/album/0b6f7d1e-3c1a-4d2e-9f00-1234567890ab'),
      '/album/:id',
    );
    expect(screenName('/settings/report-problem'), '/settings/report-problem');
    expect(screenName('/play/log?album=42'), '/play/log');
  });
}
