# CI/CD

Groovefolio uses GitHub Actions from:

`https://github.com/hunter-goller/Groovefolio`

The project expects CI to catch formatting/analyzer/test/build problems that may not appear in a narrow local test run.

## What runs when

| When | Workflow | What it does | Time |
|---|---|---|---|
| Every pull request | `ci.yml` (check **Flutter CI**) | Version code check, format, analyze, tests, Drift schema check; NFC Kotlin tests only if the PR changes `android/` or the package files | ~4 min (~8 with Kotlin tests) |
| Every merge to `main`, or **Run workflow** | `ci.yml` | All of the above, plus the debug APK and the release App Bundle check | ~11 min |
| A pushed `v*` tag, or **Run workflow** | `release.yml` (**Release check**) | Checks the tag matches `pubspec.yaml` and the version code is higher than the last `v*` tag's, runs the full `ci.yml`, and writes the steps to build the upload | ~12 min |

PRs skip the two app builds because they take most of CI's time. A PR that
changes `android/`, `pubspec.yaml` or `pubspec.lock` also runs the NFC Kotlin
tests, which compile the app's Android code (after
`flutter build apk --debug --config-only`). Every merge to `main` runs
everything, so an Android or release-only failure shows up right after merging
rather than on release day. The required check name stays **Flutter CI**.

Whenever the Android steps run, `gradle/actions/setup-gradle` (basic provider,
MIT) restores the Gradle wrapper and downloaded libraries. Only runs on `main`
save that cache; PRs and tags reuse it. Without it every run downloaded Kotlin
and the Android plugin from Maven Central, whose rate limit ("429 Too Many
Requests") failed several checks in December 2026. If a check still fails that
way, rerun it.

## Releasing a version

1. Bump `version:` in `pubspec.yaml` (for example `1.0.1+2`; the number after
   `+` must go up for every Play upload) and merge it.
2. Tag that commit and push the tag:

   ```powershell
   git checkout main
   git pull
   git tag v1.0.1
   git push origin v1.0.1
   ```

3. Wait for **Release check** on the Actions tab. It fails if the tag doesn't
   match `pubspec.yaml`, or if the version code isn't higher than the previous
   release tag's (Google Play rejects a version code it has already seen).
   When it passes, its summary lists the commands to build
   the signed upload on your computer, as in
   [Android upload signing](../development/android-release-signing.md).

The upload key never goes to GitHub: CI only ever signs with a throwaway key to
prove the bundle builds and signs. Nothing is published automatically.

Both checks use `tool/check_version.sh`. On a pull request it only stops the
version code going down, or a version name change without a new code; run
`tool/check_version.sh origin/main` to check locally.

## Local pre-push verification

```powershell
.\tools\verify_vinylapp_012.ps1
flutter build apk --debug
```

The verification script runs formatting, generated-source regeneration, analyzer, Flutter tests, and Drift schema export.

## Flutter version and lockfile

CI pins Flutter `3.50.3` and installs dependencies with `flutter pub get --enforce-lockfile`, so a build fails instead of silently resolving different package versions. Commit `pubspec.lock` whenever `pubspec.yaml` changes. Upgrade Flutter on purpose, in its own PR, and commit the lockfile it produces in the same change.

## Android SDK note

The current project compiles against Android SDK 36. `flutter_secure_storage` is pinned to stable `10.3.1`; the 11 beta requires SDK 37 and is intentionally not used on this baseline.

## Release compilation

CI creates a disposable upload key, builds the release **App Bundle** (`flutter build appbundle --release`, the format Google Play requires) and checks with `jarsigner` that it is signed with that upload key and never the debug key. Key and AAB are discarded with the runner. CI does not produce a Play upload artifact or use the developer's actual upload key; build the real AAB locally as described in Android upload signing. See [Android upload signing](../development/android-release-signing.md).
