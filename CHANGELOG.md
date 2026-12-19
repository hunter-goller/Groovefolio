# Changelog

All notable Groovefolio changes are recorded here. Historical ticket IDs retain the `VinylApp-###` prefix.

## Unreleased

### Accessibility
- Orange text is easier to read in light mode. Text buttons (Save, Browse all, Share another way), the selected Stats range, ranking numbers and the selected tab label use a deeper orange, because the brand orange was below the 4.5:1 contrast that small text needs. Orange fills, borders and icons are unchanged.
- Genre pill text is darker in light mode, so it is readable at its small size.
- On Add and Edit record, the removable genre pills and **Add genre** have a 48 dp touch area, which Android recommends for anything tappable. Screen readers now announce a pill as "Remove Jazz" rather than just "Jazz".
- A new test runs Flutter's accessibility checks (touch-target size, labels, text contrast) on every main screen in light and dark mode.

### Polish
- Example text in empty fields is muted, and Add record's examples start with “e.g.”, so they no longer look like something already typed.
- Discover's favourite-artist lines wrap at large text sizes instead of being cut off.
- A record you've just added always shows in Collection: a genre filter or search that would hide it is turned off (sorting is kept).
### CI
- Gradle downloads (Kotlin, the Android plugin) are cached between CI runs, so checks stop failing when Maven Central rate-limits GitHub's runners.

### Toolchain
- Flutter 3.50.3 (Dart 3.14.3), pinned in CI. Imports use `package:material_ui/material_ui.dart`, since `package:flutter/material.dart` is deprecated from Flutter 3.47.
- Android builds use Gradle 9.5.0, the Android Gradle Plugin 9.3.1 and Kotlin 2.4.20, the versions Flutter 3.50.3 expects.
- `drift` 2.35.4, `riverpod` 3.5.0 and `riverpod_generator` 4.0.10, needed for the newer analyzer.
### Problem reports
- New **Settings → Report a problem** (APP-10). Groovefolio keeps a short log of errors on the phone, with links, email addresses and keys removed. You can add a note, see exactly what will be sent, and tap **Email support** to open your email app with the report filled in, addressed to support.groovefolio@gmail.com, or **Share another way** to send it as a text file through any app. Nothing is sent unless you share it, and you can clear the log.
- After an unexpected error, the next launch asks once: “Something went wrong last time. Send a report?”

### Drafts
- Add record and Edit record keep what you've typed if Android closes the app in the background (for example while you pick a photo), it crashes, or you swipe it away. Next time, Collection offers “Pick up where you left off?”, and the form fills itself back in with a Discard option. Saving, or leaving the form normally, clears the draft.

### Privacy
- Disconnect in Settings now also deletes this phone's installation record from the Groovefolio server, so nothing about the phone is left there. The next Connect starts fresh.

### Forms
- Edit record's Save at the top works as soon as the record shows; it used to stay greyed out until something else redrew the screen.
- Edit record waits for a record's genres before showing the form, so they're never missing.
- Error messages under narrow fields wrap instead of being cut off, and the year message is shorter: “Use a year 1900–2027”.

### Backups
- Back up collection now asks where the backup should go: **Share** (Google Drive, email, Quick Share or any other app) or **Save to this phone**. Android's save screen often only offers Downloads, so a backup couldn't reach Drive.

### Tutorial fixes from phone testing
- The spotlight now lands on the right place after a screen slides in (it was off to the side on the Discover tab).
- The tutorial waits behind dialogs, such as swipe practice’s “Nice move!”, instead of drawing its hand and ring over them.
- During a Discogs import the tutorial steps aside, and comes back to celebrate when the import finishes.
- The gold record counts bonus badges separately: “all 4 main tracks and a bonus one”.
- Tracks are suggested in order, so “Tap to log with NFC” comes right after Stats on phones with NFC (it stays optional, with Skip for now). Discogs stays a bonus at the end.
- New Track 6, “Back up your shelf”, now that backups exist: it points at Settings, then Back up collection. Saving a real backup earns its Safe Keeper badge.

### Tutorial tracks (part 3b)
- Scripted the Side B tracks: NFC (record menu, Link NFC tag, then the write dialog) and swipe (swipe, Edit or Delete, then a Practice mode Delete that changes nothing). The backup track is scripted and appears once the backup feature ships.
- Show me now returns to where the track started, at step 1; menu steps outline the item and keep the bubble clear of the menu.

### Tutorial tracks (part 3a)
- Turned on the game-style tutorial for everyone and removed the old 8-step walkthrough.
- Added the spotlight guide: dims all but one real control, a coach bubble with Pause and Skip, a short hand demonstration (still with reduced motion), Show me when off track, and Add by hand instead on the Discogs path. Side A tracks are fully scripted.

### Tutorial tracks (part 2)
- Added the game-style tutorial screens behind `GROOVEFOLIO_NEW_TUTORIAL` (off by default): Welcome, the Track 1 Discogs-or-by-hand choice, the NFC intro, a track hint bar, Track complete celebrations with badges, the Getting started tracklist and the Gold record.

### Tutorial tracks (part 1)
- Added the progress model for the upcoming game-style tutorial: tracks, badges, locking, a gold record, and auto-completion from existing records, plays and NFC tags. Stored on the device only. No visible change yet.
- If first-run status can't be read from secure storage, the collection now opens instead of a full-screen error with only Retry.
### Backup and restore
- Added Settings → Back up collection: a versioned `.zip` with every local table and stored covers, saved wherever the user chooses through the system Save dialog.
- Added **Save a copy of my data** to the startup error screen: copies the raw database and covers to a rescue file without opening the database.
- Added Settings → Restore from backup for an empty collection, with a summary and confirmation, one-transaction restore and validation of damaged, foreign or newer-version files.
### Discover
- New **“Because you played…”** shelf: records you usually play on the same days as something you've played in the last two weeks, e.g. “Played with Kind of Blue on 14 days”.
- New **“Deep cuts from artists you love”** shelf: unplayed or once-played records by artists you play a lot.
- Shelves now rotate daily: each keeps its strongest picks and swaps the rest, so Discover feels fresh from day to day.
### Stats
- New **Insights** card on Stats with plain-English facts from your play history: your listening streak and best streak, listening compared with this time last year, your busiest day of the week, side A vs side B, and how many records have never been played. Each line only appears when it says something real.

### Performance
- Collection search, sort and genre filter work in memory instead of reloading the whole collection on every keystroke, and the genre filter uses one query instead of one per record. It no longer flashes “no results” while genres load. Log Play search reuses the same loaded rows.
- Stats loads about 4× faster on large collections. It now reads albums, plays and genres once per visit instead of reading the whole play history for each figure and querying genres record by record. Discover also loads genres in one query instead of one per record.
### NFC
- You can now move a tag to another record. Writing a tag that's linked to a different record asks “This tag is linked to … Move it to this record?” instead of refusing; moving rewrites the tag and the old record no longer has one. “Use another tag” keeps the old link.
- Writing a tag no longer leaves a stray play behind: if that same tag logged a play in the 10 seconds before (it touched the phone while you were getting it ready), the play is removed and the app says so.

### Fixes
- The **Rewrite NFC tag** switch on Edit record now works: after saving, it asks you to hold the linked tag to the phone and rewrites it. Before, it did nothing.
- Choosing a Discogs release still fills in the details if its cover can't be saved (for example, a full disk), instead of failing silently.
### Data tidiness
- Artist and genre names now match regardless of case for accented letters too, so “BJÖRK” and “Björk” no longer become two artists. Accents still count: “Bjork” and “Björk” stay separate.
- Artists and genres no record uses any more are removed after you edit or delete a record, and cover files left behind by deleted records are cleaned up.
### Performance
- Cover art is decoded at the size it's shown (about 200 px for a list tile) instead of at full size (up to 1600 px). This uses much less memory and scrolls more smoothly through large collections.
### Artwork
- Replacing a record's cover now shows the new picture right away on every screen. Before, the old cover could stay on screen until the app restarted, because the new file reuses the same path.
### Discogs connection
- Opening the app now quietly checks in with the Groovefolio server, at most once a day and only if Discogs is connected, so the connection doesn't silently end after a stretch of not using Discogs. If it has already ended, Settings now says why instead of just showing “Connect Discogs” again.
### Discogs import
- Collection import now waits and retries when Discogs asks it to slow down (up to a minute at a time, 3 retries per record) instead of stopping, and shows that it's waiting.
- Added Cancel import, and Back asks before stopping an import. Records already imported stay.
### Discogs
- Fixed Settings staying on "waiting" after connecting Discogs when returning to the app and the sign-in link arrived at the same time.
### Discogs connection
- “Checking connection…” now gives up after about 10 seconds even when the app has to refresh its server token first. Before, the refresh steps each had their own 30-second limit, so the check could take close to two minutes. Nothing is lost when it gives up; the next check finishes the refresh.
### Server requests
- Request bodies sent to the Groovefolio server are now UTF-8 with `Content-Type: application/json; charset=utf-8`. Before, they were sent as Latin-1, which only worked because every current body is plain ASCII.
### NFC security
- Only real tag taps log plays now. Other apps can no longer log fake plays by sending a `groovefolio://album/…` link to Groovefolio; such links open the app and log nothing.
### Robustness
- One damaged or unknown “side played” value no longer stops Collection, Stats and Discover from loading; it is read as a full-album play.
- Unknown links and paths show a “Page not found” screen with a way back to Collection instead of the router’s default error page.
### CI
- Pull requests now run checks only (about 4 minutes instead of 11); the debug and release builds run after each merge to `main`. The NFC Kotlin tests run on PRs that change Android code or packages, and on every merge.
- New **Release check** workflow: pushing a `v1.2.3` tag verifies the version matches `pubspec.yaml`, runs every check and build for that commit, and lists the commands to build the signed upload locally. The upload key stays off GitHub.

### Release builds
- CI builds the release App Bundle (the format Google Play requires) instead of a release APK, and fails if it isn't signed with the provided upload key.

### Documentation and release preparation
- Organized historical overlay instructions under `docs/archive/apply-notes/` and updated living documentation against the current app.
- Selected the permanent Android application ID `app.groovefolio` before public release and required explicit upload signing for release builds. The developer's real upload key and AAB remain outstanding.

### Branding and documentation
- Adopted **Groovefolio** as the user-facing product name.
- Renamed the GitHub repository to `hunter-goller/Groovefolio`.
- Refreshed architecture, feature, development, roadmap, setup, testing, and design documentation against the current schema-v3 application.
- Preserved the internal Dart package (`vinyl_app`), Android application ID, database filename, verification script name, and historical Trello IDs.

### Discogs foundation — VinylApp-106 Part 1
- Added OAuth 1.0a signing and request/access-token exchange boundaries.
- Added typed Discogs API/auth/network/rate-limit failures.
- Added secure OAuth credential storage using `flutter_secure_storage` 10.3.1.
- Added Riverpod providers for configuration, API client, credential store, auth service, and account state.
- Added deterministic OAuth signer tests.
- Pinned secure storage to the stable 10.3.1 release so Android remains compatible with the project's SDK 36 toolchain.

### Discogs catalog and import — VinylApp-090/107/105
- Added vinyl-only Discogs release search and editable Add Record autofill.
- Added connected-account Discogs collection import with pagination and duplicate protection.
- Added schema v5 tracklists, transactional TrackRepository replacement, Discogs track position/side/duration parsing, and Album Detail tracklist rendering.

### Artwork and development data
- Added reusable artwork picker and persistent artwork storage.
- Added artwork replacement support to Add/Edit Record.
- Added destructive dev reset/seed runner with optional MusicBrainz/Cover Art Archive artwork lookup.
- Default dev reset targets 10 albums; `DEV_SEED_ALBUM_COUNT` supports larger stress datasets.

### Collection and statistics
- Added complete Add/Edit/Detail/Delete record workflows.
- Added many-to-many genre schema/repository/providers and genre UI.
- Added current-year/all-time statistics, monthly/yearly charts, genre breakdown, first vinyl, and most-played rankings.

## Historical milestones

- VinylApp-001–007: Flutter setup, analysis, CI, routing, Riverpod, Drift foundation.
- VinylApp-009–017: Artists/Albums/Plays persistence, repositories, providers, play logging service.
- VinylApp-040–041: NFC schema v2 and repository.
- VinylApp-098–103: schema v3 genres and genre-aware UI/statistics.
- VinylApp-046: production Stats screen.
- VinylApp-039: Edit Record.
- VinylApp-080: coordinated album deletion flow.
- VinylApp-104: all-time yearly plays chart.
- VinylApp-038: ArtworkStorageService.
- VinylApp-060: ArtworkPicker and artwork integration.

Detailed historical notes for selected older tickets remain under `docs/Patch_Notes/`.
