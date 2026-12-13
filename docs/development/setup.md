# Development setup

## Clone

```powershell
git clone https://github.com/hunter-goller/Groovefolio.git
cd Groovefolio
```

## Flutter
Use Flutter `3.50.3` (Dart `3.14.3`), the version CI pins; `pubspec.yaml` requires at least that. Newer Flutter releases change Flutter-pinned packages and are not yet supported by this lockfile. Android builds use Gradle `9.5.0`, the Android Gradle Plugin `9.3.1` and Kotlin `2.4.20`, Flutter 3.50.3's defaults.

```powershell
flutter doctor
flutter pub get
dart run build_runner build --delete-conflicting-outputs
```

## Run

```powershell
flutter run
```

Android is the primary development target. A physical Android device is supported and recommended for later NFC testing.

## Verify

```powershell
.\tools\verify_vinylapp_012.ps1
flutter build apk --debug
```

## Discogs backend connection

Do not place real Discogs credentials in source files or commit them.

```powershell
flutter run
```

The app uses `https://api.groovefolio.app` by default. No Discogs consumer credentials are required to build or run it. The backend handles the HTTPS OAuth callback; after authorizing, the callback page attempts to reopen the app and provides an **Open Groovefolio** fallback. Returning to the waiting Settings screen checks the connection automatically; **Check connection** remains available for retry.

## Technical identifiers

The product/repository is Groovefolio, while these remain intentionally unchanged:
- Dart package `vinyl_app`
- Android application ID `app.groovefolio`
- SQLite file `vinyl_app_db.sqlite`

Android builds created before the permanent application ID was selected used
`com.huntergoller.vinyl_app`. Android treats `app.groovefolio` as a separate
application, so those development installs are not upgraded and their local
collection is not migrated. This is intentional before the first public release.
See [notes for testers](testers.md) for what to tell people who have an old build.

Discogs now uses the Groovefolio backend without consumer-key defines. See [connection and device tests](../integrations/discogs.md).
