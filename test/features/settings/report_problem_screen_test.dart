import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vinyl_app/features/settings/screens/report_problem_screen.dart';
import 'package:vinyl_app/services/app_info_service.dart';
import 'package:vinyl_app/services/diagnostics/error_log.dart';
import 'package:vinyl_app/services/diagnostics/problem_report.dart';
import 'package:vinyl_app/theme/app_theme.dart';

class _FakeSharer implements ProblemReportSharer {
  final shared = <(String, String)>[];
  bool result = true;

  @override
  Future<bool> share(String fileName, String report) async {
    shared.add((fileName, report));
    return result;
  }
}

void main() {
  final now = DateTime(2026, 12, 14, 15);
  late ErrorLog log;
  late _FakeSharer sharer;
  late List<Uri> emailed;
  late bool emailOpens;

  setUp(() {
    log = ErrorLog(
      store: MemoryErrorLogStore(),
      now: () => DateTime(2026, 12, 14, 9),
    );
    sharer = _FakeSharer();
    emailed = [];
    emailOpens = true;
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          errorLogProvider.overrideWithValue(log),
          problemReportSharerProvider.overrideWithValue(sharer),
          problemReportEmailLauncherProvider.overrideWithValue((uri) async {
            emailed.add(uri);
            return emailOpens;
          }),
          appBuildInfoProvider.overrideWithValue(
            const AsyncData(
              AppBuildInfo(
                '1.0.0',
                '9',
                device: 'samsung SM-S908U · Android 14 (API 34)',
              ),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: ReportProblemScreen(now: () => now),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('shares the note, phone details and saved errors', (
    tester,
  ) async {
    log
      ..record(ErrorKind.handled, 'save record changes', StateError('disk'))
      ..record(ErrorKind.unexpected, 'widgets library', StateError('boom'));
    await pumpScreen(tester);

    expect(find.text('2 errors saved since 2026-12-14.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('report-note')),
      'Saving an edit',
    );
    await tester.tap(find.byKey(const Key('report-share')));
    await tester.pumpAndSettle();

    final (fileName, report) = sharer.shared.single;
    expect(fileName, 'groovefolio-report-2026-12-14.txt');
    expect(report, contains('App: Version 1.0.0 (build 9)'));
    expect(report, contains('Phone: samsung SM-S908U · Android 14 (API 34)'));
    expect(report, contains('Saving an edit'));
    expect(report, contains('Bad state: boom'));
    expect(report, contains('Bad state: disk'));
    expect(find.text('Report ready. Thanks for sending it.'), findsOneWidget);
  });

  testWidgets('Email support opens a filled-in email to support', (
    tester,
  ) async {
    log.record(ErrorKind.unexpected, 'widgets library', StateError('boom'));
    await pumpScreen(tester);
    await tester.enterText(find.byKey(const Key('report-note')), 'It froze');
    await tester.tap(find.byKey(const Key('report-email')));
    await tester.pumpAndSettle();

    final uri = emailed.single;
    expect(uri.scheme, 'mailto');
    expect(uri.path, 'support.groovefolio@gmail.com');
    expect(uri.queryParameters['subject'], 'Groovefolio problem report');
    final body = uri.queryParameters['body']!;
    expect(body, contains('It froze'));
    expect(body, contains('Bad state: boom'));
    expect(body, contains('Phone: samsung SM-S908U'));
    expect(find.byType(SnackBar), findsNothing);
    expect(sharer.shared, isEmpty);
  });

  testWidgets('without an email app it points to Share another way', (
    tester,
  ) async {
    emailOpens = false;
    await pumpScreen(tester);
    await tester.tap(find.byKey(const Key('report-email')));
    await tester.pumpAndSettle();
    expect(
      find.text('No email app found. Use Share another way instead.'),
      findsOneWidget,
    );
  });

  testWidgets('the preview is exactly what gets shared', (tester) async {
    log.record(ErrorKind.unexpected, 'widgets library', StateError('boom'));
    await pumpScreen(tester);
    await tester.enterText(find.byKey(const Key('report-note')), 'Hi');
    await tester.tap(find.text('See what will be sent'));
    await tester.pumpAndSettle();
    final preview = tester
        .widget<SelectableText>(find.byKey(const Key('report-preview-text')))
        .data!;

    await tester.ensureVisible(find.byKey(const Key('report-share')));
    await tester.tap(find.byKey(const Key('report-share')));
    await tester.pumpAndSettle();
    expect(sharer.shared.single.$2, preview);
  });

  testWidgets('closing the share sheet says nothing', (tester) async {
    sharer.result = false;
    await pumpScreen(tester);
    expect(
      find.text(
        'No errors saved. You can still send a note about what went '
        'wrong.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('report-clear')), findsNothing);
    await tester.tap(find.byKey(const Key('report-share')));
    await tester.pumpAndSettle();
    expect(sharer.shared, hasLength(1));
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('opening the screen counts as seeing the prompt', (tester) async {
    final store = MemoryErrorLogStore();
    await tester.runAsync(() async {
      final earlier = ErrorLog(store: store, now: () => DateTime(2026, 12, 13))
        ..record(ErrorKind.unexpected, 'widgets library', StateError('boom'));
      await earlier.flush();
      log = ErrorLog(store: store, now: () => DateTime(2026, 12, 14));
      await log.ready;
    });
    expect(log.unseenFromEarlierLaunches, 1);

    await pumpScreen(tester);
    expect(log.unseenFromEarlierLaunches, 0);
  });

  testWidgets('clear asks first, then empties the log', (tester) async {
    log.record(ErrorKind.unexpected, 'widgets library', StateError('boom'));
    await pumpScreen(tester);

    await tester.scrollUntilVisible(
      find.byKey(const Key('report-clear')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('report-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(log.entries, hasLength(1));

    await tester.tap(find.byKey(const Key('report-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('report-clear-confirm')));
    await tester.pumpAndSettle();
    expect(log.entries, isEmpty);
    expect(find.text('Error log cleared.'), findsOneWidget);
    expect(find.byKey(const Key('report-clear')), findsNothing);
  });
}
