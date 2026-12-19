import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// What kind of problem an [ErrorLogEntry] records.
enum ErrorKind {
  /// Nothing caught it: a broken screen, or a failure in background work.
  unexpected,

  /// The app caught it and showed its own message (for example "Couldn't
  /// save"). Still worth knowing about when a tester reports a problem.
  handled,
}

/// One saved problem. [where] is the failed operation for handled errors, or
/// the library that reported an unexpected one.
@immutable
class ErrorLogEntry {
  const ErrorLogEntry({
    required this.time,
    required this.kind,
    required this.where,
    required this.error,
    required this.stack,
    this.screen,
    this.appVersion,
    this.count = 1,
  });

  final DateTime time;
  final ErrorKind kind;
  final String where;
  final String error;
  final String stack;
  final String? screen;
  final String? appVersion;

  /// How many times in a row the same error happened. A broken list item can
  /// fail on every frame; that's one entry, not fifty.
  final int count;

  bool sameProblemAs(ErrorLogEntry other) =>
      kind == other.kind &&
      where == other.where &&
      error == other.error &&
      screen == other.screen;

  ErrorLogEntry repeatedAt(DateTime at) => ErrorLogEntry(
    time: at,
    kind: kind,
    where: where,
    error: error,
    stack: stack,
    screen: screen,
    appVersion: appVersion,
    count: count + 1,
  );

  Map<String, Object?> toJson() => {
    'time': time.toUtc().toIso8601String(),
    'kind': kind.name,
    'where': where,
    'error': error,
    'stack': stack,
    if (screen != null) 'screen': screen,
    if (appVersion != null) 'appVersion': appVersion,
    if (count != 1) 'count': count,
  };

  static ErrorLogEntry? fromJson(Object? json) {
    if (json case {
      'time': final String time,
      'kind': final String kind,
      'where': final String where,
      'error': final String error,
      'stack': final String stack,
    }) {
      final parsedTime = DateTime.tryParse(time);
      final parsedKind = ErrorKind.values.asNameMap()[kind];
      if (parsedTime == null || parsedKind == null) return null;
      return ErrorLogEntry(
        time: parsedTime.toLocal(),
        kind: parsedKind,
        where: where,
        error: error,
        stack: stack,
        screen: json['screen'] as String?,
        appVersion: json['appVersion'] as String?,
        count: json['count'] as int? ?? 1,
      );
    }
    return null;
  }
}

/// Where the log is kept between launches.
abstract interface class ErrorLogStore {
  Future<String?> read();
  Future<void> write(String contents);
  Future<void> delete();
}

/// A small JSON file in the app's private support folder. Uninstalling the
/// app or clearing its storage removes it; Android backup is off.
class FileErrorLogStore implements ErrorLogStore {
  FileErrorLogStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;

  Future<File> _file() async =>
      File(p.join((await _directory()).path, 'error_log.json'));

  @override
  Future<String?> read() async {
    final file = await _file();
    return await file.exists() ? file.readAsString() : null;
  }

  @override
  Future<void> write(String contents) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    // Write then rename, so a crash mid-write never leaves half a log.
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(contents, flush: true);
    await temp.rename(file.path);
  }

  @override
  Future<void> delete() async {
    final file = await _file();
    if (await file.exists()) await file.delete();
  }
}

/// Keeps nothing between launches. Used by tests and as a fallback.
class MemoryErrorLogStore implements ErrorLogStore {
  String? contents;

  @override
  Future<String?> read() async => contents;

  @override
  Future<void> write(String contents) async => this.contents = contents;

  @override
  Future<void> delete() async => contents = null;
}

/// A short log of the problems Groovefolio ran into, kept only on this phone.
///
/// Nothing here is sent anywhere. The tester sees the log in Settings →
/// Report a problem and can choose to share it. Error text is scrubbed of
/// links, email addresses and token-like strings before it is saved, and only
/// the newest [maxEntries] entries are kept.
class ErrorLog extends ChangeNotifier {
  ErrorLog({
    required this.store,
    DateTime Function()? now,
    this.maxEntries = 50,
  }) : _now = now ?? DateTime.now {
    _sessionStart = _now();
    _ready = _load();
  }

  /// The app's log, set up in `main()`. Null in tests and before startup,
  /// where recording does nothing.
  static ErrorLog? current;

  static const maxErrorLength = 1500;
  static const maxStackLines = 25;

  /// Where the log is kept between launches.
  final ErrorLogStore store;
  final DateTime Function() _now;
  final int maxEntries;
  late final DateTime _sessionStart;
  late final Future<void> _ready;
  Future<void> _saving = Future.value();

  List<ErrorLogEntry> _entries = const [];
  bool _cleared = false;
  DateTime? _seenUpTo;

  /// Tells the log which screen is open, for example `/album/:id`.
  String? Function()? currentScreen;

  /// Tells the log which app version is running.
  String? appVersion;

  /// Completes once entries saved by earlier launches are loaded.
  Future<void> get ready => _ready;

  /// Newest first.
  List<ErrorLogEntry> get entries => List.unmodifiable(_entries.reversed);

  /// Unexpected errors from an earlier launch that haven't been offered to
  /// the tester yet. Errors from this launch wait for the next one, so the
  /// app never interrupts with a prompt while something is going wrong.
  int get unseenFromEarlierLaunches => _entries
      .where(
        (entry) =>
            entry.kind == ErrorKind.unexpected &&
            entry.time.isBefore(_sessionStart) &&
            (_seenUpTo == null || entry.time.isAfter(_seenUpTo!)),
      )
      .length;

  Future<void> _load() async {
    try {
      final contents = await store.read();
      if (contents == null) return;
      final json = jsonDecode(contents);
      if (json is! Map) return;
      final loaded = [
        for (final item in json['entries'] as List? ?? const [])
          ?ErrorLogEntry.fromJson(item),
      ];
      // Anything recorded while loading comes after the saved entries, and a
      // clear that happened while loading wins.
      if (!_cleared) _entries = _trim([...loaded, ..._entries]);
      final seen = json['seenUpTo'];
      _seenUpTo = seen is String ? DateTime.tryParse(seen)?.toLocal() : null;
      notifyListeners();
    } on Object catch (error) {
      // A damaged log is dropped; it must never get in the way of the app.
      debugPrint('[Groovefolio] error log unreadable, starting fresh: $error');
    }
  }

  /// Saves one problem. Never throws, and never waits on the disk.
  void record(
    ErrorKind kind,
    String where,
    Object error, [
    StackTrace? stackTrace,
  ]) {
    try {
      final entry = ErrorLogEntry(
        time: _now(),
        kind: kind,
        where: scrubDiagnosticText(where),
        error: _shorten(scrubDiagnosticText('$error'), maxErrorLength),
        stack: _stack(stackTrace),
        screen: _screen(),
        appVersion: appVersion,
      );
      final last = _entries.isEmpty ? null : _entries.last;
      _entries = _trim(
        last != null && last.sameProblemAs(entry)
            ? [
                ..._entries.take(_entries.length - 1),
                last.repeatedAt(entry.time),
              ]
            : [..._entries, entry],
      );
      notifyListeners();
      _save();
    } on Object catch (error) {
      debugPrint('[Groovefolio] could not record an error: $error');
    }
  }

  /// Notes that the tester has been offered the earlier errors.
  void markSeen() {
    _seenUpTo = _now();
    notifyListeners();
    _save();
  }

  /// Empties the log straight away; the returned future completes once the
  /// file on the phone is updated too.
  Future<void> clear() {
    _entries = const [];
    _cleared = true;
    _seenUpTo = _now();
    notifyListeners();
    _save();
    return _saving;
  }

  /// Waits for pending writes. For tests.
  @visibleForTesting
  Future<void> flush() async {
    await _ready;
    await _saving;
  }

  void _save() {
    _saving = _saving.then((_) async {
      await _ready;
      try {
        await store.write(
          jsonEncode({
            'version': 1,
            if (_seenUpTo != null)
              'seenUpTo': _seenUpTo!.toUtc().toIso8601String(),
            'entries': [for (final entry in _entries) entry.toJson()],
          }),
        );
      } on Object catch (error) {
        debugPrint('[Groovefolio] could not save the error log: $error');
      }
    });
  }

  List<ErrorLogEntry> _trim(List<ErrorLogEntry> entries) =>
      entries.length <= maxEntries
      ? entries
      : entries.sublist(entries.length - maxEntries);

  String? _screen() {
    try {
      final path = currentScreen?.call();
      return path == null ? null : screenName(path);
    } on Object {
      return null;
    }
  }

  static String _stack(StackTrace? stackTrace) {
    if (stackTrace == null) return '';
    final lines = const LineSplitter()
        .convert(scrubDiagnosticText(stackTrace.toString()))
        .where((line) => line.trim().isNotEmpty)
        .toList();
    if (lines.length <= maxStackLines) return lines.join('\n');
    return [
      ...lines.take(maxStackLines),
      '… ${lines.length - maxStackLines} more lines',
    ].join('\n');
  }

  static String _shorten(String text, int max) =>
      text.length <= max ? text : '${text.substring(0, max)}…';
}

/// Replaces record IDs in a route with `:id`, so a report says which kind of
/// screen was open without naming the record.
String screenName(String path) => path
    .split('?')
    .first
    .split('/')
    .map(
      (segment) => RegExp(r'^[0-9a-fA-F-]{8,}$|^\d+$').hasMatch(segment)
          ? ':id'
          : segment,
    )
    .join('/');

final _url = RegExp(r'\b[a-zA-Z][a-zA-Z0-9+.-]*://[^\s)>\]"]+');
final _email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.-]+');
final _authHeader = RegExp(r'\b(Bearer|Basic)\s+\S+');
final _namedSecret = RegExp(
  r'\b(token|key|secret|password|code)(\s*[:=]\s*)\S+',
  caseSensitive: false,
);
// 24+ characters of a token alphabet with at least one digit and one letter.
// Dart names in stack traces ("_CollectionScreenState") have no digits.
final _tokenLike = RegExp(
  r'(?=[A-Za-z0-9_+=-]*\d)(?=[A-Za-z0-9_+=-]*[A-Za-z])[A-Za-z0-9_+=-]{24,}',
);

/// Strips things that shouldn't leave the phone from error text: links
/// (which can hold a Discogs username or a callback code), email addresses,
/// and anything that looks like a token or key. Stack frames such as
/// `package:vinyl_app/…` don't match and are kept.
String scrubDiagnosticText(String text) => text
    .replaceAllMapped(_url, (match) {
      final scheme = match[0]!.split('://').first;
      // Keep Dart's own file locations: they are what makes a stack useful.
      return scheme == 'package' || scheme == 'dart' || scheme == 'file'
          ? match[0]!
          : '<link>';
    })
    .replaceAll(_email, '<email>')
    .replaceAllMapped(_authHeader, (match) => '${match[1]} <hidden>')
    .replaceAllMapped(_namedSecret, (match) => '${match[1]}${match[2]}<hidden>')
    .replaceAll(_tokenLike, '<hidden>');

/// The app's error log. Widgets listen to it directly (it's a
/// [ChangeNotifier]); tests override it with a [MemoryErrorLogStore] log.
final errorLogProvider = Provider<ErrorLog>(
  (ref) => ErrorLog.current ?? ErrorLog(store: MemoryErrorLogStore()),
);
