import 'package:flutter/foundation.dart';
import 'package:vinyl_app/services/diagnostics/error_log.dart';

/// Notes an error the app caught and explained to the user.
///
/// Debug builds print the details. Every build also adds a scrubbed copy to
/// the on-phone [ErrorLog], which leaves the phone only if the user shares it
/// from Settings → Report a problem. User-facing widgets should always
/// provide their own friendly copy and must not render [error] directly.
void logAppError(String operation, Object error, [StackTrace? stackTrace]) {
  ErrorLog.current?.record(ErrorKind.handled, operation, error, stackTrace);
  if (!kDebugMode) return;

  debugPrint('[Groovefolio] $operation failed: $error');
  if (stackTrace != null) {
    debugPrintStack(stackTrace: stackTrace);
  }
}
