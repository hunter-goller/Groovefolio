import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vinyl_app/db/app_database.dart';
import 'package:vinyl_app/features/albums/drafts/record_draft.dart';
import 'package:vinyl_app/features/albums/drafts/record_draft_keeper.dart';
import 'package:vinyl_app/providers/album_providers.dart';
import 'package:vinyl_app/providers/genre_providers.dart';
import 'package:vinyl_app/routing/app_routes.dart';
import 'package:vinyl_app/services/artwork_storage_service.dart';
import 'package:vinyl_app/services/nfc/nfc_platform_adapter.dart';
import 'package:vinyl_app/services/nfc/nfc_service.dart';
import 'package:vinyl_app/services/record_write_service.dart';
import 'package:vinyl_app/theme/theme_helpers.dart';
import 'package:vinyl_app/utils/error_reporting.dart';
import 'package:vinyl_app/widgets/shared/artwork_picker.dart';
import 'package:vinyl_app/widgets/shared/genre_chip_input.dart';
import 'package:vinyl_app/widgets/shared/nfc_write_dialog.dart';
import 'package:vinyl_app/widgets/ui/app_error_state.dart';
import 'package:vinyl_app/widgets/ui/empty_state.dart';
import 'package:vinyl_app/widgets/ui/labeled_text_field.dart';
import 'package:vinyl_app/widgets/ui/primary_button.dart';

/// Edits a saved local record while preserving its identity and purchase
/// history. Artwork replacement and optional NFC rewrite are separate steps
/// from the transactional metadata/genre update.
class EditAlbumScreen extends ConsumerStatefulWidget {
  const EditAlbumScreen({required this.albumId, super.key});

  final String albumId;

  @override
  ConsumerState<EditAlbumScreen> createState() => _EditAlbumScreenState();
}

class _EditAlbumScreenState extends ConsumerState<EditAlbumScreen>
    with RecordDraftKeeper<EditAlbumScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;
  late final TextEditingController _yearController;
  late final TextEditingController _labelController;

  Album? _loadedAlbum;
  List<String> _selectedGenres = const [];
  File? _selectedArtwork;
  bool _initialized = false;
  bool _isSubmitting = false;
  bool _rewriteNfc = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController();
    _artistController = TextEditingController();
    _yearController = TextEditingController();
    _labelController = TextEditingController();
    initDrafts();
  }

  @override
  RecordDraftKind get draftKind => RecordDraftKind.edit;

  @override
  Listenable get draftFields => Listenable.merge([
    _titleController,
    _artistController,
    _yearController,
    _labelController,
  ]);

  @override
  RecordDraft captureDraft() => RecordDraft(
    albumId: widget.albumId,
    title: _titleController.text,
    artist: _artistController.text,
    year: _yearController.text,
    label: _labelController.text,
    genres: _selectedGenres,
    artworkPath: _selectedArtwork?.path,
    nfc: _rewriteNfc,
  );

  @override
  void applyDraft(RecordDraft draft) {
    _titleController.text = draft.title;
    _artistController.text = draft.artist;
    _yearController.text = draft.year;
    _labelController.text = draft.label;
    _selectedGenres = draft.genres;
    final artwork = draft.artworkPath;
    _selectedArtwork = artwork == null ? null : File(artwork);
    _rewriteNfc = draft.nfc;
  }

  @override
  void applyRecoveredArtwork(File file) => _selectedArtwork = file;

  @override
  void dispose() {
    disposeDrafts();
    _titleController.dispose();
    _artistController.dispose();
    _yearController.dispose();
    _labelController.dispose();
    super.dispose();
  }

  void _initialize(AlbumDetailData detail, List<Genre> genres) {
    if (_initialized) return;
    _loadedAlbum = detail.album;
    _titleController.text = detail.album.title;
    _artistController.text = detail.artist.name;
    _yearController.text = detail.album.releaseYear?.toString() ?? '';
    _labelController.text = detail.album.label ?? '';
    _selectedGenres = genres.map((genre) => genre.name).toList(growable: false);
    _initialized = true;
    markDraftReady(captureDraft());
  }

  Future<void> _pickArtwork() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 92,
        maxWidth: 1600,
      );
      if (picked == null || !mounted) return;
      setState(() => _selectedArtwork = File(picked.path));
    } catch (error, stackTrace) {
      logAppError('choose album artwork', error, stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Couldn’t open your photos. Check photo access and try again.',
          ),
        ),
      );
    }
  }

  /// Runs after the record is saved when "Rewrite NFC tag" is on. Skipping
  /// or failing the tag never undoes the saved changes.
  Future<void> _rewriteTagIfRequested(String albumId) async {
    if (!_rewriteNfc) return;
    final availability = await ref.read(nfcAvailabilityProvider.future);
    if (!mounted) return;
    if (availability != NfcAvailabilityState.available) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Changes saved. Turn on NFC to rewrite the tag from the record.',
          ),
        ),
      );
      return;
    }
    final outcome = await showNfcWriteDialog(
      context,
      albumId: albumId,
      replaceExisting: true,
    );
    ref.invalidate(albumNfcTagProvider(albumId));
    if (!mounted || outcome != NfcWriteOutcome.written) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Changes saved and NFC tag rewritten.')),
    );
  }

  /// Stages artwork before the metadata transaction and restores old bytes
  /// if the metadata write fails. A later UI failure must not undo artwork.
  /// The image path is reused, so its string alone cannot undo a replacement.
  Future<void> _save() async {
    if (_isSubmitting) return;
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    final existing = _loadedAlbum;
    if (existing == null) return;

    setState(() => _isSubmitting = true);
    File? previousArtworkFile;
    List<int>? previousArtworkBytes;
    String? writtenArtworkPath;
    var wroteArtwork = false;
    var metadataSaved = false;
    var restoreFailed = false;
    late final ArtworkStorageService artworkStorage;

    try {
      artworkStorage = ref.read(artworkStorageServiceProvider);
      final yearText = _yearController.text.trim();
      final labelText = _labelController.text.trim();

      var artworkPath = existing.artworkPath;
      if (_selectedArtwork != null) {
        previousArtworkFile = artworkStorage.artworkFile(existing.artworkPath);
        if (previousArtworkFile != null) {
          previousArtworkBytes = await previousArtworkFile.readAsBytes();
        }

        artworkPath = await artworkStorage.saveArtwork(
          _selectedArtwork!,
          existing.id,
        );
        writtenArtworkPath = artworkPath;
        wroteArtwork = true;
      }

      await ref
          .read(recordWriteServiceProvider)
          .updateRecord(
            existing: existing,
            title: _titleController.text,
            artistName: _artistController.text,
            releaseYear: yearText.isEmpty ? null : int.parse(yearText),
            label: labelText.isEmpty ? null : labelText,
            artworkPath: artworkPath,
            genreNames: _selectedGenres,
          );

      metadataSaved = true;
      finishDraft();
      if (!mounted) return;
      await _rewriteTagIfRequested(existing.id);
      if (!mounted) return;
      ref.invalidate(genresProvider);
      ref.invalidate(albumGenresProvider(existing.id));
      ref.invalidate(albumDetailProvider(existing.id));
      ref.invalidate(albumProvider(existing.id));
      ref.invalidate(albumsProvider);

      if (!mounted) return;
      context.go(AppRoutes.albumDetailPath(existing.id));
    } catch (error, stackTrace) {
      logAppError('save record changes', error, stackTrace);
      if (!metadataSaved && wroteArtwork && writtenArtworkPath != null) {
        try {
          if (previousArtworkFile != null &&
              previousArtworkBytes != null &&
              previousArtworkFile.path == writtenArtworkPath) {
            await artworkStorage.restoreArtworkBytes(
              previousArtworkFile.path,
              previousArtworkBytes,
            );
          } else {
            await artworkStorage.deleteArtwork(writtenArtworkPath);
          }
        } catch (rollbackError, rollbackStackTrace) {
          restoreFailed = true;
          logAppError(
            'restore artwork after failed record update',
            rollbackError,
            rollbackStackTrace,
          );
        }
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            metadataSaved
                ? 'Changes saved, but the next screen could not open. Reopen the record from your collection.'
                : restoreFailed
                ? 'Couldn’t save these changes or restore the artwork. Reopen the record and check its cover before retrying.'
                : 'Couldn’t save these changes. Check the details and try again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(albumDetailProvider(widget.albumId));
    final genresAsync = ref.watch(albumGenresProvider(widget.albumId));
    final allGenresAsync = ref.watch(genresProvider);
    final nfcAsync = ref.watch(albumNfcTagProvider(widget.albumId));
    final mutationState = ref.watch(albumMutationsProvider);
    final isSaving = mutationState.isLoading || _isSubmitting;
    // Fill the form before building the app bar, so its Save is enabled on
    // the same frame the record appears. Wait for the genres too, or the
    // editor would start without them and never pick them up.
    final loaded = detailAsync.value;
    if (loaded != null && (genresAsync.hasValue || genresAsync.hasError)) {
      _initialize(loaded, genresAsync.value ?? const <Genre>[]);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit record'),
        actions: [
          TextButton(
            onPressed: isSaving || !_initialized ? null : _save,
            child: const Text('Save'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: detailAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => AppErrorState(
            key: const Key('edit-record-error-state'),
            title: 'Couldn’t load this record',
            message:
                'Something went wrong while preparing the editor. Try again.',
            error: error,
            stackTrace: stackTrace,
            operation: 'load record editor',
            onRetry: () => ref.invalidate(albumDetailProvider(widget.albumId)),
            retryButtonKey: const Key('edit-record-error-retry'),
          ),
          data: (detail) {
            if (detail == null) {
              return EmptyState(
                icon: Icons.album_outlined,
                title: 'Record not found',
                subtitle:
                    'This record may have been removed from your collection.',
                ctaLabel: 'Back to collection',
                onCtaTap: () => context.go(AppRoutes.collection),
              );
            }

            if (!_initialized) {
              return const Center(child: CircularProgressIndicator());
            }
            final suggestions =
                allGenresAsync.value
                    ?.map((genre) => genre.name)
                    .toList(growable: false) ??
                const <String>[];
            final existingArtwork = ref
                .read(artworkStorageServiceProvider)
                .artworkFile(detail.album.artworkPath);
            final displayArtwork = _selectedArtwork ?? existingArtwork;

            return Form(
              key: _formKey,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  context.tokens.space16,
                  context.tokens.space8,
                  context.tokens.space16,
                  context.tokens.space32,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ArtworkPicker(
                          key: const Key('edit-record-artwork'),
                          image: displayArtwork,
                          size: 102,
                          height: 132,
                          enabled: !isSaving,
                          onTap: _pickArtwork,
                        ),
                        SizedBox(width: context.tokens.space12),
                        Expanded(
                          child: Column(
                            children: [
                              LabeledTextField(
                                key: const Key('edit-record-title'),
                                label: 'TITLE *',
                                controller: _titleController,
                                enabled: !isSaving,
                                textInputAction: TextInputAction.next,
                                validator: _requiredValidator('Title'),
                              ),
                              SizedBox(height: context.tokens.space12),
                              LabeledTextField(
                                key: const Key('edit-record-artist'),
                                label: 'ARTIST *',
                                controller: _artistController,
                                enabled: !isSaving,
                                textInputAction: TextInputAction.next,
                                validator: _requiredValidator('Artist'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: context.tokens.space16),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: LabeledTextField(
                            key: const Key('edit-record-year'),
                            label: 'YEAR',
                            controller: _yearController,
                            enabled: !isSaving,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            validator: _yearValidator,
                          ),
                        ),
                        SizedBox(width: context.tokens.space12),
                        Expanded(
                          child: LabeledTextField(
                            key: const Key('edit-record-label'),
                            label: 'LABEL',
                            controller: _labelController,
                            enabled: !isSaving,
                            textInputAction: TextInputAction.done,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: context.tokens.space16),
                    _SectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'GENRE',
                            style: context.theme.textTheme.labelSmall?.copyWith(
                              color: context.tokens.textMuted,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                            ),
                          ),
                          SizedBox(height: context.tokens.space8),
                          IgnorePointer(
                            ignoring: isSaving,
                            child: Opacity(
                              opacity: isSaving ? 0.55 : 1,
                              child: GenreChipInput(
                                key: const Key('edit-record-genres'),
                                genres: _selectedGenres,
                                suggestions: suggestions,
                                onChanged: (genres) =>
                                    setState(() => _selectedGenres = genres),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (nfcAsync.value != null) ...[
                      SizedBox(height: context.tokens.space16),
                      _SectionCard(
                        child: SwitchListTile.adaptive(
                          key: const Key('edit-record-rewrite-nfc'),
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Rewrite NFC tag'),
                          subtitle: const Text(
                            'After saving, hold the linked tag to your phone '
                            'to rewrite it for this record.',
                          ),
                          value: _rewriteNfc,
                          onChanged: isSaving
                              ? null
                              : (value) => setState(() => _rewriteNfc = value),
                        ),
                      ),
                    ],
                    SizedBox(height: context.tokens.space24),
                    PrimaryButton(
                      key: const Key('edit-record-save'),
                      label: 'Save changes',
                      icon: Icons.save_outlined,
                      isLoading: isSaving,
                      onPressed: isSaving ? null : _save,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  FormFieldValidator<String> _requiredValidator(String fieldName) {
    return (value) =>
        value == null || value.trim().isEmpty ? '$fieldName is required' : null;
  }

  String? _yearValidator(String? value) {
    final normalized = value?.trim() ?? '';
    if (normalized.isEmpty) return null;
    final year = int.tryParse(normalized);
    if (year == null) return 'Enter a valid year';
    final maxYear = DateTime.now().year + 1;
    if (year < 1900 || year > maxYear) {
      return 'Use a year 1900–$maxYear';
    }
    return null;
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radiusMedium),
        side: BorderSide(color: tokens.textMuted.withValues(alpha: 0.16)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: EdgeInsets.all(tokens.space12), child: child),
    );
  }
}
