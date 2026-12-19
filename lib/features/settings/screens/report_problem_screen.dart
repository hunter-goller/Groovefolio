import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vinyl_app/services/app_info_service.dart';
import 'package:vinyl_app/services/diagnostics/error_log.dart';
import 'package:vinyl_app/services/diagnostics/problem_report.dart';
import 'package:vinyl_app/theme/theme_helpers.dart';

/// Shows the on-phone error log and lets the user share it, with a note,
/// through any app they choose. Nothing is sent without that choice.
class ReportProblemScreen extends ConsumerStatefulWidget {
  const ReportProblemScreen({super.key, this.now = DateTime.now});

  final DateTime Function() now;

  @override
  ConsumerState<ReportProblemScreen> createState() =>
      _ReportProblemScreenState();
}

class _ReportProblemScreenState extends ConsumerState<ReportProblemScreen> {
  final _note = TextEditingController();
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    // Opening this screen answers the "send a report?" prompt.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(errorLogProvider).markSeen();
    });
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String _report() {
    final info = ref.read(appBuildInfoProvider).value;
    return buildProblemReport(
      entries: ref.read(errorLogProvider).entries,
      now: widget.now(),
      note: _note.text,
      appVersion: info?.label,
      device: info?.device,
    );
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _email() async {
    if (_sharing) return;
    FocusScope.of(context).unfocus();
    setState(() => _sharing = true);
    var opened = false;
    try {
      opened = await ref.read(problemReportEmailLauncherProvider)(
        problemReportEmailUri(_report()),
      );
    } on Object catch (error) {
      // Not logged: a failing share would only add to the report it's for.
      debugPrint('[Groovefolio] email report failed: $error');
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
    if (!opened) {
      _show('No email app found. Use Share another way instead.');
    }
  }

  Future<void> _share() async {
    if (_sharing) return;
    FocusScope.of(context).unfocus();
    setState(() => _sharing = true);
    try {
      final now = widget.now();
      final day =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
      final shared = await ref
          .read(problemReportSharerProvider)
          .share('groovefolio-report-$day.txt', _report());
      if (shared) _show('Report ready. Thanks for sending it.');
    } on Object catch (error) {
      // Not logged: a failing share would only add to the report it's for.
      debugPrint('[Groovefolio] share report failed: $error');
      _show('Couldn’t open the share sheet. Try again.');
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear saved errors?'),
        content: const Text(
          'This removes the error log from this phone. Your records aren’t '
          'affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('report-clear-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    // The list empties straight away; the file follows in the background.
    unawaited(ref.read(errorLogProvider).clear());
    _show('Error log cleared.');
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = context.theme.textTheme;
    final log = ref.watch(errorLogProvider);
    // Keeps the device line in the preview once it has loaded.
    ref.watch(appBuildInfoProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Report a problem')),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([log, _note]),
          builder: (context, _) {
            final entries = log.entries;
            return ListView(
              padding: EdgeInsets.all(tokens.space16),
              children: [
                Text(
                  'Groovefolio keeps a short log of errors on this phone. '
                  'Nothing is sent unless you share it here.',
                  style: textTheme.bodyLarge,
                ),
                SizedBox(height: tokens.space12),
                Text(
                  entries.isEmpty
                      ? 'No errors saved. You can still send a note about '
                            'what went wrong.'
                      : '${entries.length} '
                            '${entries.length == 1 ? 'error' : 'errors'} saved '
                            'since ${formatReportTime(entries.last.time).split(' ').first}.',
                  key: const Key('report-summary'),
                  style: textTheme.bodyMedium?.copyWith(
                    color: tokens.textMuted,
                  ),
                ),
                SizedBox(height: tokens.space16),
                TextField(
                  key: const Key('report-note'),
                  controller: _note,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: 1000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'What were you doing? (optional)',
                    hintText: 'e.g. I tapped Save on a new record',
                    alignLabelWithHint: true,
                  ),
                ),
                SizedBox(height: tokens.space8),
                FilledButton.icon(
                  key: const Key('report-email'),
                  onPressed: _sharing ? null : _email,
                  icon: const Icon(Icons.email_outlined),
                  label: const Text('Email support'),
                ),
                SizedBox(height: tokens.space8),
                OutlinedButton.icon(
                  key: const Key('report-share'),
                  onPressed: _sharing ? null : _share,
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Share another way'),
                ),
                SizedBox(height: tokens.space8),
                Text(
                  'Email support opens your email app addressed to '
                  '$supportEmail with the report filled in. Nothing is sent '
                  'until you tap Send. Share another way sends it as a text '
                  'file through any app. The report includes the app version, '
                  'phone model and Android version. Links, email addresses and '
                  'keys are removed from error text.',
                  style: textTheme.bodySmall?.copyWith(color: tokens.textMuted),
                ),
                SizedBox(height: tokens.space16),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: ExpansionTile(
                    key: const Key('report-preview'),
                    title: const Text('See what will be sent'),
                    childrenPadding: EdgeInsets.all(tokens.space16),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(
                        _report(),
                        key: const Key('report-preview-text'),
                        style: textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                ),
                if (entries.isNotEmpty) ...[
                  SizedBox(height: tokens.space8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('report-clear'),
                      onPressed: _clear,
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('Clear saved errors'),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
