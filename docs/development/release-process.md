# Release process

Groovefolio has not shipped a public Play Store release yet.

Before the first public release:
- verify final branding/icon/splash and the permanent `app.groovefolio` application ID
- create and back up the upload key, then build the signed AAB with
  [Android release signing](android-release-signing.md)
- compare the published privacy policy to the actual build and complete Play Data Safety
- review Discogs production credential architecture and API terms/attribution
- run full verification and release builds
- test migration paths using preserved Drift schema snapshots
- verify offline collection/play/stats behavior
- verify any enabled account integration can be disconnected cleanly

Once an application ID is published, changing it creates a different Play Store app; treat that identifier separately from the Groovefolio display name.

## Every release

The full steps are in [CI/CD → Releasing a version](../architecture/ci-cd.md#releasing-a-version). In order:

1. **Version.** In `pubspec.yaml`, raise the version code (the number after
   `+`) by one, and the name if users should see a new version, for example
   `1.0.0+1` → `1.0.1+2`. Google Play rejects an upload whose version code it
   has seen before. `tool/check_version.sh` checks this in CI.
2. **Changelog.** Move the `## Unreleased` entries under a heading for the new
   version and date.
3. **Merge** both in one pull request, then **tag** the merge commit
   (`git tag v1.0.1`, `git push origin v1.0.1`) and wait for **Release check**.
4. **Build** the App Bundle on your computer with the upload key
   ([Android release signing](android-release-signing.md)). The key never goes
   to GitHub.
5. **Phone check** before uploading: a release build can't install over a
   debug build (different signing key), so back up with **Share** first,
   uninstall, install the release build and **Restore**. Then check NFC,
   Discogs, the barcode scanner, Stats and Report a problem.
6. **Upload** `build/app/outputs/bundle/release/app-release.aab` to the
   testing track in Play Console. Look at the pre-launch report once it's
   ready (crashes, accessibility, screenshots on other phones).

