import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vinyl_app/features/onboarding/tracks/track_launcher.dart';
import 'package:vinyl_app/features/onboarding/tracks/tutorial_progress.dart';
import 'package:vinyl_app/features/onboarding/tracks/tutorial_track.dart';
import 'package:vinyl_app/features/onboarding/tracks/widgets/tutorial_visuals.dart';
import 'package:vinyl_app/theme/theme_helpers.dart';

/// How a badge is earned: by playing its track, or by doing the same thing
/// for real anywhere in the app.
String badgeHowTo(TutorialTrack track) => switch (track) {
  TutorialTrack.addRecord =>
    'Add a record to your shelf, by hand or from Discogs.',
  TutorialTrack.logSpin => 'Log a play of a record you’ve listened to.',
  TutorialTrack.stats => 'Look through your Stats, then visit Discover.',
  TutorialTrack.nfc =>
    'Link an NFC tag to a record, then tap the tag to log a play.',
  TutorialTrack.swipe =>
    'Swipe a record to the left in your collection to edit or remove it.',
  TutorialTrack.backup => 'Back up your collection from Settings.',
  TutorialTrack.discogsImport => 'Import your collection from Discogs.',
};

/// Shows what [track]'s badge is, whether it's earned and how to earn it,
/// with a way to play the track. [canPlay] is false where starting a track
/// isn't wanted (the welcome screen has its own start).
Future<void> showBadgeDetails(
  BuildContext context,
  WidgetRef ref,
  TutorialTrack track, {
  bool canPlay = true,
}) async {
  final play = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => _BadgeDetails(track: track, canPlay: canPlay),
  );
  if (play == true && context.mounted) {
    await startTrack(context, ref, track);
  }
}

class _BadgeDetails extends ConsumerWidget {
  const _BadgeDetails({required this.track, required this.canPlay});

  final TutorialTrack track;
  final bool canPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(tutorialViewProvider).value;
    final earned = view?.badges.contains(track) ?? false;
    final status = view?.statusOf(track) ?? TutorialTrackStatus.available;
    final tokens = context.tokens;
    final text = context.theme.textTheme;
    final colors = context.theme.colorScheme;

    return SingleChildScrollView(
      key: Key('badge-details-${track.name}'),
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BadgeMedal(track: track, size: 96, earned: earned, glow: earned),
          const SizedBox(height: 14),
          Text(
            track.badge,
            textAlign: TextAlign.center,
            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                earned ? Icons.check_circle_rounded : Icons.lock_open_rounded,
                size: 18,
                color: earned ? colors.primary : tokens.textMuted,
              ),
              const SizedBox(width: 6),
              Text(
                earned ? 'Earned' : 'Not earned yet',
                key: const Key('badge-details-status'),
                style: text.labelLarge?.copyWith(
                  color: earned ? colors.primary : tokens.textMuted,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'TRACK ${track.number} · ${track.title.toUpperCase()}',
            textAlign: TextAlign.center,
            style: text.labelMedium?.copyWith(
              color: tokens.textMuted,
              letterSpacing: 1.1,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            badgeHowTo(track),
            key: const Key('badge-details-how'),
            textAlign: TextAlign.center,
            style: text.bodyLarge,
          ),
          if (track.optional) ...[
            const SizedBox(height: 8),
            Text(
              'Bonus badge: not needed for the gold record.',
              textAlign: TextAlign.center,
              style: text.bodySmall?.copyWith(color: tokens.textMuted),
            ),
          ],
          const SizedBox(height: 22),
          if (canPlay)
            if (status == TutorialTrackStatus.locked)
              Text(
                'Add a record first to play this track.',
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(color: tokens.textMuted),
              )
            else
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('badge-details-play'),
                  onPressed: () => Navigator.of(context).pop(true),
                  icon: Icon(
                    earned ? Icons.replay_rounded : Icons.play_arrow_rounded,
                  ),
                  label: Text(
                    earned ? 'Play again' : 'Play Track ${track.number}',
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
