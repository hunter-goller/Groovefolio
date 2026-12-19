# Errors and recovery

An error message should explain what failed and what the user can do next. It must not expose a raw exception, promise that damaged data is safe, or claim a saved operation was rolled back.

## Where to look

| Boundary | Implementation | Recovery |
|---|---|---|
| Database opening/migration | `main.dart`, `AppStartup` | Show loading, then a friendly retry screen on failure, with **Save a copy of my data** ([rescue copy](backup.md#rescue-copy-startup-failure)). Retry creates a fresh provider container and is ignored while a copy is saving; no automatic reset or migration bypass. App links are created before the first attempt. |
| Collection, record, editor, Stats, Discover, onboarding | `AppErrorState` | Replace the failed view with a message and invalidate the relevant provider on Retry. |
| Onboarding status (secure storage) | `OnboardingGate` | If first-run status can't be read, open the collection instead of an error. Onboarding never blocks access to records. |
| Log Play picker and Discogs identity | `AppErrorState.inline` | Keep the surrounding screen usable; retry the failed read. A failed identity lookup does not prove the user disconnected. |
| Artwork loading/decoding | `ResilientImage` | Show a local placeholder and an accessible unavailable label. A changed image gets a new load attempt. |
| Add / Log Play | Screen save handler | Record completion immediately after persistence. A later failure says the operation was saved; the same form's next action opens/exits instead of inserting again. |
| Edit artwork compensation | `EditAlbumScreen._save` | Restore old bytes only when metadata did not commit. If restoration also fails, say that the cover needs checking; never undo artwork because navigation failed after a successful save. |
| Discogs batch import | Import screen/service | Previously committed records remain. Refresh cached collection reads on success and failure; Retry refreshes identity and preview before another import. |
| Physical NFC writing | `NfcWriteDialog` / `NfcService` | Keep the current typed device messages, retry and Skip behavior. The old `NFCPrompt` prototype is gone. |

`logAppError` prints exception/stack details in debug builds. Friendly UI copy is separate. Do not add credentials, callback URLs, authorization headers, or personal records to diagnostic messages.

## Error log and Report a problem (APP-10)

Groovefolio keeps a short log of errors **on the phone only**, so testers can send it when something goes wrong. Play Console's Android vitals only shows crashes that kill the app; most Flutter errors (a broken screen, a failed save the app explains) never reach it.

| Part | Implementation |
|---|---|
| Unexpected errors | `main.dart` `_keepErrorLog()` sets `FlutterError.onError` (build, layout and paint errors) and `PlatformDispatcher.instance.onError` (errors in async work nothing awaited). Flutter's own handling still runs afterwards. |
| Handled errors | Every `logAppError` call also adds an entry, with its operation name as **Where**. |
| Storage | `ErrorLog` in `lib/services/diagnostics/error_log.dart`: `error_log.json` in the app's private support folder. Newest 50 entries; the same error repeating is one entry with a count. Each entry has the time, kind, where, scrubbed error text, the first 25 stack lines, the screen (`/album/:id`, IDs removed) and the app version. A damaged file is dropped. |
| Scrubbing | `scrubDiagnosticText` replaces links (keeping `package:`/`file:` stack locations), email addresses, `Bearer …`/`token=…`-style values and long token-like strings before anything is saved. |
| Sending | **Settings → Report a problem** (`ReportProblemScreen`): a note box, **Email support**, **Share another way**, a preview that is exactly the text that's sent, and **Clear saved errors**. The report adds the app version, phone maker/model and Android version from the `app.groovefolio/app_info` channel. **Email support** opens a `mailto:` link to `support.groovefolio@gmail.com` (`supportEmail`) with the report as the message body, cut at 30,000 characters; nothing is sent until the user taps Send in their email app. **Share another way** sends the full report as a `.txt` file through Android's share sheet (`ProblemReportSharer`). |
| Prompt | If an earlier launch had an unexpected error, the next launch shows one snackbar, “Something went wrong last time. Send a report?”, with **Report**. Errors from the current launch never prompt, and opening the screen counts as seeing it. |

Nothing is sent automatically, and there is no crash-reporting SDK. Native (Kotlin) crashes still appear only in Play Console's Android vitals. Uninstalling or clearing storage removes the log; Android backup is off.

To check it on a phone, run a debug or profile build with `--dart-define=GROOVEFOLIO_SIMULATE_UNEXPECTED_ERROR=true`: it throws an uncaught error five seconds after launch (release builds ignore the flag). Settings → Report a problem then shows one error. Close the app fully, start it again (with or without the flag) and confirm “Something went wrong last time” appears once; **Report** opens the screen. Share the report to yourself and read it. For a handled error, try **Restore** with a file that isn't a backup.

## Debugging

Start with the [developer guide's debugging checklist](../developer-guide.md#debugging-checklist). Identify whether persistence completed before troubleshooting feedback/navigation. Reproduce using a small development collection. Never clear storage or reinstall as the first response to a startup failure. Save a rescue copy first; it can't be restored in the app, but it keeps the data safe for support.

Regression tests cover startup retry/repeated taps, collection provider retry, an Add follow-up failure without a duplicate save, failed play insertion followed by retry, partial import refresh, and broken artwork. Existing NFC tests remain the source of truth for tag behavior.

## Phone review before approval

1. Open Collection, Detail, Edit, Log Play, Stats and Discover, including empty states. Confirm ordinary navigation and onboarding still work.
2. Disconnect networking while checking a connected Discogs account. Retry after reconnecting; the local collection must remain usable.
3. Test a failed import in an isolated development setup. Previously imported records should appear, and a fresh preview should identify their exact release IDs as duplicates.
4. Use a missing/corrupt artwork file in a development build. Confirm a stable placeholder instead of an exception screen.
5. Exercise Add/Edit/Log Play failure cases with injected dependencies or test fixtures. Confirm messages distinguish persistence from follow-up failure and Retry does not create a second saved item.
6. Exercise startup failure with `--dart-define=GROOVEFOLIO_SIMULATE_STARTUP_FAILURE=true` (debug/profile only), a test dependency, or a preserved copy of a test database. Retry must not delete, reset, or downgrade the database. Save a copy of my data must produce a zip with the database and covers.
7. Check error layouts at narrow width and large text. Retry should remain reachable by scrolling.
8. On a real phone, write/replace/skip a tag and exercise cold/warm NFC taps. Automated widgets cannot verify antenna or OS intent delivery.
