import 'package:flutter_test/flutter_test.dart';
import 'package:vinyl_app/services/diagnostics/error_log.dart';
import 'package:vinyl_app/services/diagnostics/problem_report.dart';

void main() {
  final time = DateTime(2026, 12, 14, 15, 3, 7);

  test('lists the phone, the note and each error, newest first', () {
    final report = buildProblemReport(
      entries: [
        ErrorLogEntry(
          time: time,
          kind: ErrorKind.unexpected,
          where: 'widgets library, building StatsScreen',
          error: 'Bad state: boom',
          stack: '#0 main (package:vinyl_app/main.dart:1:1)',
          screen: '/stats',
          appVersion: 'Version 0.9.0 (build 8)',
          count: 3,
        ),
        ErrorLogEntry(
          time: time.subtract(const Duration(hours: 1)),
          kind: ErrorKind.handled,
          where: 'save record changes',
          error: 'Bad state: disk full',
          stack: '',
          appVersion: 'Version 1.0.0 (build 9)',
        ),
      ],
      now: time,
      note: '  I opened Stats  ',
      appVersion: 'Version 1.0.0 (build 9)',
      device: 'samsung SM-S908U · Android 14 (API 34)',
    );

    expect(report, startsWith('Groovefolio problem report\n'));
    expect(report, contains('App: Version 1.0.0 (build 9)'));
    expect(report, contains('Phone: samsung SM-S908U · Android 14 (API 34)'));
    expect(report, contains('What were you doing?\nI opened Stats\n'));
    expect(report, contains('newest first: 2'));
    expect(
      report,
      contains('--- 1. ${formatReportTime(time)} · Unexpected · 3 times'),
    );
    expect(report, contains('Where: widgets library, building StatsScreen'));
    expect(report, contains('Screen: /stats'));
    // Only entries from an older version say so.
    expect(report, contains('App then: Version 0.9.0 (build 8)'));
    expect('App then:'.allMatches(report), hasLength(1));
    expect(report, contains('· Handled\nWhere: save record changes'));
    expect(report, contains('Screen: unknown'));
  });

  test('works with no errors and no note', () {
    final report = buildProblemReport(entries: const [], now: time);
    expect(report, contains('(not filled in)'));
    expect(report, contains('No errors saved.'));
    expect(report, contains('App: unknown'));
  });

  test('times show the local offset', () {
    expect(
      formatReportTime(time),
      matches(r'^2026-12-14 15:03:07 \(UTC[+-]\d\d:\d\d\)$'),
    );
  });

  test('the email link carries the report as its body', () {
    final uri = problemReportEmailUri('Line one\nSecond line & more');
    expect(uri.toString(), startsWith('mailto:support.groovefolio@gmail.com?'));
    // Spaces as %20, never "+", which some email apps show as-is.
    expect(uri.toString(), isNot(contains('+')));
    expect(uri.queryParameters['body'], 'Line one\nSecond line & more');
    expect(uri.queryParameters['subject'], 'Groovefolio problem report');
  });

  test('a very long report is cut to fit in an email', () {
    final uri = problemReportEmailUri('x' * (maxEmailReportLength + 500));
    final body = uri.queryParameters['body']!;
    expect(body.length, lessThan(maxEmailReportLength + 200));
    expect(body, endsWith('to send the whole report.'));
  });
}
