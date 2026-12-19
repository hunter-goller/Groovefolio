import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:vinyl_app/services/diagnostics/error_log.dart';

/// Builds the plain-text report a tester can share. It holds exactly what the
/// Report a problem screen shows: nothing is added after the preview.
String buildProblemReport({
  required List<ErrorLogEntry> entries,
  required DateTime now,
  String? note,
  String? appVersion,
  String? device,
}) {
  final buffer = StringBuffer()
    ..writeln('Groovefolio problem report')
    ..writeln('Created: ${formatReportTime(now)}')
    ..writeln('App: ${appVersion ?? 'unknown'}')
    ..writeln('Phone: ${device ?? 'unknown'}')
    ..writeln()
    ..writeln('What were you doing?')
    ..writeln(
      (note?.trim().isNotEmpty ?? false) ? note!.trim() : '(not filled in)',
    )
    ..writeln()
    ..writeln(
      entries.isEmpty
          ? 'No errors saved.'
          : 'Errors saved on the phone, newest first: ${entries.length}',
    );
  for (final (index, entry) in entries.indexed) {
    buffer
      ..writeln()
      ..writeln(
        '--- ${index + 1}. ${formatReportTime(entry.time)} · '
        '${entry.kind == ErrorKind.unexpected ? 'Unexpected' : 'Handled'}'
        '${entry.count > 1 ? ' · ${entry.count} times' : ''}',
      )
      ..writeln('Where: ${entry.where}')
      ..writeln('Screen: ${entry.screen ?? 'unknown'}');
    if (entry.appVersion != null && entry.appVersion != appVersion) {
      buffer.writeln('App then: ${entry.appVersion}');
    }
    buffer.writeln(entry.error);
    if (entry.stack.isNotEmpty) buffer.writeln(entry.stack);
  }
  return buffer.toString();
}

/// `2026-12-14 15:03:07 (UTC-05:00)`: local time with its offset, so the
/// report lines up with what the tester remembers.
String formatReportTime(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  final local = time.toLocal();
  final offset = local.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final minutes = offset.inMinutes.abs();
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}:${two(local.second)} '
      '(UTC$sign${two(minutes ~/ 60)}:${two(minutes % 60)})';
}

/// Where Email support sends reports.
const supportEmail = 'support.groovefolio@gmail.com';

/// Email apps cope with long bodies, but the Android intent that carries the
/// link has a size limit. Longer reports are cut; Share sends the whole file.
const maxEmailReportLength = 30000;

/// A `mailto:` link that opens the user's email app addressed to support,
/// with the report as the message body so it can be read without opening an
/// attachment. Nothing is sent until the user taps Send there.
Uri problemReportEmailUri(String report) {
  final body = report.length <= maxEmailReportLength
      ? report
      : '${report.substring(0, maxEmailReportLength)}\n\n'
            '… Cut short to fit in an email. Use “Share another way” to send '
            'the whole report.';
  // Encoded by hand: Uri's query encoding turns spaces into "+", which some
  // email apps show as-is.
  return Uri.parse(
    'mailto:$supportEmail'
    '?subject=${Uri.encodeComponent('Groovefolio problem report')}'
    '&body=${Uri.encodeComponent(body)}',
  );
}

/// Opens a link in another app; false if no app could open it.
final problemReportEmailLauncherProvider = Provider<Future<bool> Function(Uri)>(
  (ref) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);

/// Hands a report to an app the user picks.
abstract interface class ProblemReportSharer {
  /// Returns false if the user closed the share sheet without picking an app.
  Future<bool> share(String fileName, String report);
}

class SharePlusProblemReportSharer implements ProblemReportSharer {
  const SharePlusProblemReportSharer();

  @override
  Future<bool> share(String fileName, String report) async {
    // A private temporary folder: the receiving app reads the file through a
    // share link. Earlier reports there are cleared first.
    final folder = Directory(
      p.join((await getTemporaryDirectory()).path, 'report_share'),
    );
    if (await folder.exists()) await folder.delete(recursive: true);
    await folder.create(recursive: true);
    final file = File(p.join(folder.path, fileName));
    await file.writeAsString(report, flush: true);
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/plain')],
        subject: 'Groovefolio problem report',
        title: 'Send your problem report',
      ),
    );
    // Some Android versions can't report the choice: count that as shared.
    return result.status != ShareResultStatus.dismissed;
  }
}

final problemReportSharerProvider = Provider<ProblemReportSharer>(
  (ref) => const SharePlusProblemReportSharer(),
);
