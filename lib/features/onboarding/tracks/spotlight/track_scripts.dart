import 'package:vinyl_app/features/onboarding/tracks/spotlight/spotlight_target.dart';
import 'package:vinyl_app/features/onboarding/tracks/tutorial_track.dart';

enum SpotlightGesture { tap, swipe, field, none }

/// How a step moves on to the next one.
enum StepAdvance {
  /// The user taps the spotlighted control.
  tap,

  /// The user presses "Got it" in the bubble (look-only steps).
  gotIt,

  /// Something else happens, reported by the app (for example a swipe).
  event,

  /// The last step: the track's completion event finishes it.
  completion,
}

/// One instruction in a track: which control to spotlight and what to say.
class TrackStep {
  const TrackStep({
    required this.targets,
    required this.title,
    required this.body,
    this.gesture = SpotlightGesture.tap,
    this.advance = StepAdvance.tap,
    this.dim = true,
    this.skippable = false,
    this.padding = 8,
    this.quiet = false,
    this.hidden = false,
  });

  /// The first of these that is on screen is spotlighted (for example the
  /// Add record button, or the empty-shelf button when there are none).
  final List<SpotlightId> targets;
  final String title;
  final String body;
  final SpotlightGesture gesture;
  final StepAdvance advance;

  /// False for steps inside menus or sheets, which dim the screen themselves.
  final bool dim;

  /// If a later step's control is already on screen, move on without this
  /// one (for example the user opened Add record some other way).
  final bool skippable;

  /// Space around the control that's lit and tappable, for controls whose
  /// tappable area is bigger than what's tagged (a tab's label).
  final double padding;

  /// Waiting for something the app shows itself (like the NFC write
  /// dialog): no spotlight, just a small bubble with a way back.
  final bool quiet;

  /// The app is busy with what the user just started (a Discogs import):
  /// show nothing at all until the track's completion event arrives.
  final bool hidden;
}

/// How Track 1 fills the shelf.
enum ShelfPath { byHand, discogs }

/// The steps for [track]. Short on purpose: one idea per step.
const _discogsSteps = [
  TrackStep(
    targets: [SpotlightId.discogsConnect],
    skippable: true,
    title: 'Connect Discogs',
    body:
        'Tap Connect Discogs and approve in your browser. Then come back '
        'here.',
  ),
  TrackStep(
    targets: [SpotlightId.discogsImport],
    title: 'Import your collection',
    body: 'Connected! Tap Import Discogs collection.',
  ),
  TrackStep(
    targets: [SpotlightId.discogsImportSelected],
    title: 'Pick what to bring in',
    body: 'Untick anything you don’t own any more, then tap Import.',
  ),
  // Importing can take minutes and has its own progress and Cancel, so the
  // tutorial steps aside and comes back when the import finishes.
  TrackStep(
    targets: [],
    title: 'Importing your records',
    body: 'This can take a few minutes.',
    gesture: SpotlightGesture.none,
    advance: StepAdvance.completion,
    hidden: true,
  ),
];

/// The steps for [track]. Short on purpose: one idea per step.
List<TrackStep> trackScript(
  TutorialTrack track, {
  ShelfPath path = ShelfPath.byHand,
}) => switch (track) {
  TutorialTrack.addRecord when path == ShelfPath.discogs => _discogsSteps,
  TutorialTrack.discogsImport => _discogsSteps,
  TutorialTrack.addRecord => const [
    TrackStep(
      targets: [SpotlightId.addRecordFab, SpotlightId.addRecordEmpty],
      skippable: true,
      title: 'Add your first record',
      body: 'Tap Add record.',
    ),
    // Typing steps wait for the person to finish: they move on when the
    // field is left with something in it (keyboard Next), or with Next here.
    TrackStep(
      targets: [SpotlightId.addTitle],
      title: 'Type the album title',
      body: 'For example, Kind of Blue. Then tap Next.',
      gesture: SpotlightGesture.field,
      advance: StepAdvance.event,
    ),
    TrackStep(
      targets: [SpotlightId.addArtist],
      title: 'Add the artist',
      body: 'Who made it? A cover photo is optional. Then tap Next.',
      gesture: SpotlightGesture.field,
      advance: StepAdvance.event,
    ),
    TrackStep(
      targets: [SpotlightId.addSave],
      title: 'Tap Save',
      body: 'It goes straight onto your shelf.',
      advance: StepAdvance.completion,
    ),
  ],
  TutorialTrack.logSpin => const [
    TrackStep(
      targets: [SpotlightId.logPickRecord],
      title: 'Pick a record',
      body: 'Choose one you’ve listened to.',
    ),
    TrackStep(
      targets: [SpotlightId.logSide],
      title: 'Which side?',
      body: 'Full album, Side A or Side B.',
    ),
    TrackStep(
      targets: [SpotlightId.logSave],
      title: 'Save play',
      body: 'Your listening history starts here.',
      advance: StepAdvance.completion,
    ),
  ],
  TutorialTrack.stats => const [
    TrackStep(
      targets: [SpotlightId.statsSummary],
      title: 'Your listening, at a glance',
      body:
          'Records played, total plays and plays per week. They update every '
          'time you log a spin.',
      gesture: SpotlightGesture.none,
      advance: StepAdvance.gotIt,
    ),
    TrackStep(
      targets: [SpotlightId.navDiscover],
      padding: 26,
      title: 'Now tap Discover',
      body: 'It suggests what to play next, from your own shelf.',
      advance: StepAdvance.completion,
    ),
  ],
  TutorialTrack.nfc => const [
    TrackStep(
      targets: [SpotlightId.recordMenu],
      title: 'Open the record menu',
      body: 'Every record has one. Tap the three dots.',
    ),
    TrackStep(
      targets: [SpotlightId.linkNfcItem],
      title: 'Tap Link NFC tag',
      body: 'This writes the record onto your tag. Once per record is enough.',
      dim: false,
    ),
    TrackStep(
      targets: [],
      title: 'Hold the tag still',
      body:
          'Lay it flat on the back of your phone, near the top, until '
          'writing finishes.',
      gesture: SpotlightGesture.none,
      advance: StepAdvance.completion,
      quiet: true,
    ),
  ],
  TutorialTrack.swipe => const [
    TrackStep(
      targets: [SpotlightId.firstRecordRow],
      title: 'Swipe for quick actions',
      body: 'Slide the top record to the left.',
      gesture: SpotlightGesture.swipe,
      advance: StepAdvance.event,
    ),
    TrackStep(
      targets: [SpotlightId.swipeDelete],
      title: 'Edit or Delete',
      body:
          'Edit fixes details. Delete removes a record. Try Delete: it’s '
          'practice, so nothing is removed.',
      advance: StepAdvance.completion,
    ),
  ],
  TutorialTrack.backup => const [
    TrackStep(
      targets: [SpotlightId.settingsGear],
      title: 'Back up your shelf',
      body:
          'Your records only live on this phone. A backup keeps them safe. '
          'Open Settings.',
    ),
    TrackStep(
      targets: [SpotlightId.backupTile],
      title: 'Tap Back up collection',
      body:
          'Then pick Share to send it to Google Drive or your email, so '
          'it’s safe even if you lose this phone.',
      advance: StepAdvance.completion,
    ),
  ],
};
