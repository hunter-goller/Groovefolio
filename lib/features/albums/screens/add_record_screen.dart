import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:vinyl_app/db/app_database.dart';
import 'package:vinyl_app/features/albums/drafts/record_draft.dart';
import 'package:vinyl_app/features/albums/drafts/record_draft_keeper.dart';
import 'package:vinyl_app/features/onboarding/tracks/spotlight/spotlight_target.dart';
import 'package:vinyl_app/features/onboarding/tracks/tutorial_session.dart';
import 'package:vinyl_app/providers/album_providers.dart';
import 'package:vinyl_app/providers/genre_providers.dart';
import 'package:vinyl_app/providers/repository_providers.dart';
import 'package:vinyl_app/providers/track_providers.dart';
import 'package:vinyl_app/routing/app_routes.dart';
import 'package:vinyl_app/services/artwork_storage_service.dart';
import 'package:vinyl_app/services/discogs/discogs_models.dart';
import 'package:vinyl_app/services/discogs/discogs_providers.dart';
import 'package:vinyl_app/services/nfc/nfc_platform_adapter.dart';
import 'package:vinyl_app/services/nfc/nfc_service.dart';
import 'package:vinyl_app/services/record_write_service.dart';
import 'package:vinyl_app/theme/theme_helpers.dart';
import 'package:vinyl_app/utils/error_reporting.dart';
import 'package:vinyl_app/widgets/shared/artwork_picker.dart';
import 'package:vinyl_app/widgets/shared/discogs_banner.dart';
import 'package:vinyl_app/widgets/shared/genre_chip_input.dart';
import 'package:vinyl_app/widgets/shared/nfc_write_dialog.dart';
import 'package:vinyl_app/widgets/shared/resilient_image.dart';
import 'package:vinyl_app/widgets/ui/labeled_text_field.dart';
import 'package:vinyl_app/widgets/ui/primary_button.dart';

/// Creates a local record from manual fields or editable Discogs autofill.
/// Database metadata is written through RecordWriteService; artwork and an
/// optional NFC tag are handled afterward without discarding the saved record.
class AddRecordScreen extends ConsumerStatefulWidget {
  const AddRecordScreen({super.key});

  @override
  ConsumerState<AddRecordScreen> createState() => _AddRecordScreenState();
}

class _AddRecordScreenState extends ConsumerState<AddRecordScreen>
    with RecordDraftKeeper<AddRecordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;
  late final TextEditingController _yearController;
  late final TextEditingController _labelController;
  List<String> _selectedGenres = const [];
  File? _selectedArtwork;
  File? _discogsTempArtwork;
  int? _selectedDiscogsReleaseId;
  List<DiscogsTrack> _selectedDiscogsTracks = const [];
  bool _isSubmitting = false;
  bool _writeNfcAfterSave = false;
  String? _savedAlbumId;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController();
    _artistController = TextEditingController();
    _yearController = TextEditingController();
    _labelController = TextEditingController();
    _titleController.addListener(_refreshDiscogsPrefill);
    _artistController.addListener(_refreshDiscogsPrefill);
    initDrafts();
    markDraftReady();
  }

  @override
  RecordDraftKind get draftKind => RecordDraftKind.add;

  @override
  Listenable get draftFields => Listenable.merge([
    _titleController,
    _artistController,
    _yearController,
    _labelController,
  ]);

  @override
  RecordDraft captureDraft() => RecordDraft(
    title: _titleController.text,
    artist: _artistController.text,
    year: _yearController.text,
    label: _labelController.text,
    genres: _selectedGenres,
    artworkPath: _discogsTempArtwork == null ? _selectedArtwork?.path : null,
    discogsArtworkPath: _discogsTempArtwork?.path,
    discogsReleaseId: _selectedDiscogsReleaseId,
    discogsTracks: _selectedDiscogsTracks,
    nfc: _writeNfcAfterSave,
  );

  @override
  void applyDraft(RecordDraft draft) {
    _titleController.text = draft.title;
    _artistController.text = draft.artist;
    _yearController.text = draft.year;
    _labelController.text = draft.label;
    _selectedGenres = draft.genres;
    final discogsArtwork = draft.discogsArtworkPath;
    final artwork = draft.artworkPath;
    _discogsTempArtwork = discogsArtwork == null ? null : File(discogsArtwork);
    _selectedArtwork = discogsArtwork != null
        ? File(discogsArtwork)
        : artwork == null
        ? null
        : File(artwork);
    _selectedDiscogsReleaseId = draft.discogsReleaseId;
    _selectedDiscogsTracks = draft.discogsTracks;
    _writeNfcAfterSave = draft.nfc;
  }

  @override
  void applyRecoveredArtwork(File file) {
    _discogsTempArtwork = null;
    _selectedArtwork = file;
  }

  void _refreshDiscogsPrefill() {
    if (mounted) setState(() {});
  }

  /// Tells the tutorial a typing step is done once the person leaves the
  /// field (usually with the keyboard's Next) with something typed in it.
  Widget _tutorialField(
    SpotlightId id,
    TextEditingController controller,
    Widget field,
  ) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (focused) {
      if (!focused && controller.text.trim().isNotEmpty) {
        ref.read(tutorialSessionProvider.notifier).stepEvent(id);
      }
    },
    child: field,
  );

  @override
  void dispose() {
    disposeDrafts();
    _titleController.removeListener(_refreshDiscogsPrefill);
    _artistController.removeListener(_refreshDiscogsPrefill);
    _titleController.dispose();
    _artistController.dispose();
    _yearController.dispose();
    _labelController.dispose();
    final tempArtwork = _discogsTempArtwork;
    if (tempArtwork != null && tempArtwork.existsSync()) {
      tempArtwork.deleteSync();
    }
    super.dispose();
  }

  /// Turns off the Collection genre filter or search if it would hide the
  /// record just added, so the person sees it when they get back. Sorting
  /// is kept.
  void _showInCollection(String title, String artist, List<String> genres) {
    final filters = ref.read(collectionFiltersProvider.notifier);
    final current = ref.read(collectionFiltersProvider);
    final genre = current.genre?.toLowerCase();
    if (genre != null && !genres.any((g) => g.trim().toLowerCase() == genre)) {
      filters.setGenre(null);
    }
    final query = current.normalizedSearchQuery.toLowerCase();
    if (query.isNotEmpty &&
        !title.toLowerCase().contains(query) &&
        !artist.toLowerCase().contains(query)) {
      filters.setSearchQuery('');
    }
  }

  Future<void> _pickArtwork() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 92,
        maxWidth: 1600,
      );
      if (picked == null || !mounted) {
        return;
      }
      await _deleteDiscogsTempArtwork();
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

  Future<bool> _canUseDiscogs(String message) async {
    try {
      final account = await ref.read(discogsAccountProvider.future);
      if (!mounted) {
        return false;
      }
      if (account != null) {
        return true;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          action: SnackBarAction(
            label: 'Settings',
            onPressed: () => context.push(AppRoutes.settings),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return false;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is DiscogsFailure
                ? error.message
                : 'Could not check the Discogs connection. Try again.',
          ),
        ),
      );
    }
    return false;
  }

  Future<void> _openDiscogsSearch() async {
    FocusScope.of(context).unfocus();
    if (!await _canUseDiscogs(
      'Connect Discogs in Settings to search releases.',
    )) {
      return;
    }

    if (!mounted) {
      return;
    }
    final details = await showModalBottomSheet<DiscogsReleaseDetails>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _DiscogsSearchSheet(
        initialArtist: _artistController.text,
        initialTitle: _titleController.text,
      ),
    );
    if (details == null || !mounted) {
      return;
    }
    await _applyDiscogsRelease(details);
  }

  Future<void> _scanBarcode() async {
    FocusScope.of(context).unfocus();
    if (!await _canUseDiscogs(
      'Connect Discogs in Settings before scanning a barcode.',
    )) {
      return;
    }

    if (!mounted) {
      return;
    }
    final barcode = await context.push<String>(AppRoutes.barcodeScan);
    if (barcode == null || !mounted) {
      return;
    }

    final details = await showModalBottomSheet<DiscogsReleaseDetails>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _DiscogsBarcodeResultsSheet(barcode: barcode),
    );
    if (details == null || !mounted) {
      return;
    }
    await _applyDiscogsRelease(details);
  }

  Future<void> _applyDiscogsRelease(DiscogsReleaseDetails details) async {
    File? downloadedArtwork;
    if (details.artworkUrl != null) {
      try {
        final bytes = await ref
            .read(discogsCatalogServiceProvider)
            .downloadArtwork(details.artworkUrl!);
        final file = File(
          '${Directory.systemTemp.path}/groovefolio-discogs-${details.releaseId}.jpg',
        );
        await file.writeAsBytes(bytes, flush: true);
        downloadedArtwork = file;
      } on Object catch (error, stackTrace) {
        // Any failure here (network, a full disk, an unwritable temp folder)
        // only costs the cover: the release details are still applied.
        if (error is! DiscogsFailure) {
          logAppError('save Discogs artwork', error, stackTrace);
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                error is DiscogsFailure
                    ? 'Metadata applied, but artwork could not be downloaded: '
                          '${error.message}'
                    : 'Metadata applied, but artwork could not be saved.',
              ),
            ),
          );
        }
      }
    }

    try {
      await _deleteDiscogsTempArtwork();
    } catch (error, stackTrace) {
      // A leftover temp file is harmless; applying the release matters more.
      logAppError('delete temporary Discogs artwork', error, stackTrace);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _titleController.text = details.title;
      _artistController.text = details.artist;
      _yearController.text = details.year?.toString() ?? '';
      _labelController.text = details.label ?? '';
      _selectedGenres = details.genreNames;
      _selectedDiscogsReleaseId = details.releaseId;
      _selectedDiscogsTracks = details.tracks;
      if (downloadedArtwork != null) {
        _discogsTempArtwork = downloadedArtwork;
        _selectedArtwork = downloadedArtwork;
      }
    });
  }

  Future<void> _deleteDiscogsTempArtwork() async {
    final file = _discogsTempArtwork;
    _discogsTempArtwork = null;
    if (file != null && _selectedArtwork?.path == file.path) {
      _selectedArtwork = null;
    }
    if (file != null && await file.exists()) {
      await file.delete();
    }
  }

  /// Commits record metadata first, then attaches artwork and optionally NFC.
  /// A later integration failure does not roll back the saved record; inspect
  /// its ID before retrying the whole create operation after an error.
  Future<void> _save() async {
    if (_isSubmitting) return;
    final savedId = _savedAlbumId;
    if (savedId != null) {
      context.go(AppRoutes.albumDetailPath(savedId));
      return;
    }
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final shouldWriteNfc =
        _writeNfcAfterSave &&
        ref.read(nfcAvailabilityProvider).value ==
            NfcAvailabilityState.available;

    setState(() => _isSubmitting = true);
    try {
      final yearText = _yearController.text.trim();
      final labelText = _labelController.text.trim();
      final createdAlbum = await ref
          .read(recordWriteServiceProvider)
          .createRecord(
            title: _titleController.text,
            artistName: _artistController.text,
            releaseYear: yearText.isEmpty ? null : int.parse(yearText),
            label: labelText.isEmpty ? null : labelText,
            discogsReleaseId: _selectedDiscogsReleaseId,
            genreNames: _selectedGenres,
            tracks: _selectedDiscogsTracks.map(
              (track) => TrackDraft(
                title: track.title,
                sequence: track.sequence,
                position: track.position,
                side: track.side,
                durationSeconds: track.durationSeconds,
              ),
            ),
          );

      _savedAlbumId = createdAlbum.id;
      finishDraft();
      if (!mounted) return;

      String? artworkWarning;
      if (_selectedArtwork != null) {
        String? storedArtworkPath;
        try {
          storedArtworkPath = await ref
              .read(artworkStorageServiceProvider)
              .saveArtwork(_selectedArtwork!, createdAlbum.id);
          final albumWithArtwork = Album(
            id: createdAlbum.id,
            title: createdAlbum.title,
            artistId: createdAlbum.artistId,
            releaseYear: createdAlbum.releaseYear,
            label: createdAlbum.label,
            artworkPath: storedArtworkPath,
            purchaseDate: createdAlbum.purchaseDate,
            purchasePriceCents: createdAlbum.purchasePriceCents,
            createdAt: createdAlbum.createdAt,
          );
          final updated = await ref
              .read(albumMutationsProvider.notifier)
              .update(albumWithArtwork);
          if (!updated) {
            throw StateError('Artwork could not be linked to the record.');
          }
        } catch (error, stackTrace) {
          logAppError('attach record artwork', error, stackTrace);
          if (storedArtworkPath != null && mounted) {
            try {
              await ref
                  .read(artworkStorageServiceProvider)
                  .deleteArtwork(storedArtworkPath);
            } catch (cleanupError, cleanupStack) {
              logAppError(
                'clean up unattached artwork',
                cleanupError,
                cleanupStack,
              );
            }
          }
          artworkWarning =
              'Record added, but its artwork could not be saved. You can add it again from Edit record.';
        }
      }

      _showInCollection(
        _titleController.text,
        _artistController.text,
        _selectedGenres,
      );
      ref.invalidate(albumsProvider);
      ref.invalidate(albumProvider(createdAlbum.id));
      ref.invalidate(albumDetailProvider(createdAlbum.id));
      ref.invalidate(albumGenresProvider(createdAlbum.id));
      ref.invalidate(albumTracksProvider(createdAlbum.id));
      ref.invalidate(genresProvider);

      try {
        await _deleteDiscogsTempArtwork();
      } catch (error, stackTrace) {
        logAppError('delete temporary Discogs artwork', error, stackTrace);
        // Temporary artwork cleanup is best-effort and must not undo a valid
        // database commit.
      }

      if (!mounted) {
        return;
      }
      NfcWriteOutcome? nfcOutcome;
      if (shouldWriteNfc) {
        nfcOutcome = await showNfcWriteDialog(
          context,
          albumId: createdAlbum.id,
        );
      }

      if (!mounted) {
        return;
      }
      final messenger = ScaffoldMessenger.of(context);
      ref.tutorialEvent(TutorialEvent.recordAdded);
      if (GoRouterState.of(context).uri.queryParameters['onboarding'] ==
              'true' &&
          context.canPop()) {
        context.pop();
      } else {
        context.go(AppRoutes.collection);
      }
      if (nfcOutcome == NfcWriteOutcome.written) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Record added and NFC tag linked.')),
        );
      } else if (nfcOutcome == NfcWriteOutcome.skipped) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Record added. You can link an NFC tag later.'),
          ),
        );
      }
      if (artworkWarning != null) {
        messenger.showSnackBar(SnackBar(content: Text(artworkWarning)));
      }
    } catch (error, stackTrace) {
      logAppError('add record', error, stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _savedAlbumId == null
                ? 'Couldn’t add this record. Check the details and try again.'
                : 'Record added, but a follow-up step failed. View the record before making more changes.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final mutationState = ref.watch(albumMutationsProvider);
    final genresState = ref.watch(genresProvider);
    final nfcAvailability = ref.watch(nfcAvailabilityProvider);
    final isSaving = mutationState.isLoading || _isSubmitting;
    final canWriteNfc = nfcAvailability.value == NfcAvailabilityState.available;
    final genreSuggestions =
        genresState.value?.map((genre) => genre.name).toList(growable: false) ??
        const <String>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Add a record'),
        actions: [
          SpotlightTarget(
            id: SpotlightId.addSave,
            child: TextButton(
              onPressed: isSaving ? null : _save,
              child: Text(_savedAlbumId == null ? 'Save' : 'View record'),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              tokens.space16,
              tokens.space8,
              tokens.space16,
              tokens.space32,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ArtworkPicker(
                      key: const Key('add-record-artwork'),
                      image: _selectedArtwork,
                      size: 102,
                      height: 132,
                      enabled: !isSaving,
                      onTap: _pickArtwork,
                    ),
                    SizedBox(width: tokens.space12),
                    Expanded(
                      child: Column(
                        children: [
                          SpotlightTarget(
                            id: SpotlightId.addTitle,
                            child: _tutorialField(
                              SpotlightId.addTitle,
                              _titleController,
                              LabeledTextField(
                                key: const Key('add-record-title'),
                                label: 'TITLE *',
                                controller: _titleController,
                                hint: 'e.g. Blue Train',
                                enabled: !isSaving,
                                textInputAction: TextInputAction.next,
                                validator: _requiredValidator('Title'),
                              ),
                            ),
                          ),
                          SizedBox(height: tokens.space12),
                          SpotlightTarget(
                            id: SpotlightId.addArtist,
                            child: _tutorialField(
                              SpotlightId.addArtist,
                              _artistController,
                              LabeledTextField(
                                key: const Key('add-record-artist'),
                                label: 'ARTIST *',
                                controller: _artistController,
                                hint: 'e.g. John Coltrane',
                                enabled: !isSaving,
                                textInputAction: TextInputAction.next,
                                validator: _requiredValidator('Artist'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: tokens.space16),
                DiscogsBanner(
                  prefillQuery: [
                    _artistController.text.trim(),
                    _titleController.text.trim(),
                  ].where((value) => value.isNotEmpty).join(' — '),
                  onTap: isSaving ? () {} : _openDiscogsSearch,
                ),
                SizedBox(height: tokens.space8),
                OutlinedButton.icon(
                  key: const Key('scan-barcode-button'),
                  onPressed: isSaving ? null : _scanBarcode,
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: const Text('Scan barcode'),
                ),
                SizedBox(height: tokens.space16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: LabeledTextField(
                        key: const Key('add-record-year'),
                        label: 'YEAR',
                        controller: _yearController,
                        hint: 'e.g. 1957',
                        enabled: !isSaving,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.next,
                        validator: _yearValidator,
                      ),
                    ),
                    SizedBox(width: tokens.space12),
                    Expanded(
                      child: LabeledTextField(
                        key: const Key('add-record-label'),
                        label: 'LABEL',
                        controller: _labelController,
                        hint: 'e.g. Blue Note',
                        enabled: !isSaving,
                        textInputAction: TextInputAction.done,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: tokens.space16),
                _SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'GENRE',
                        style: context.theme.textTheme.labelSmall?.copyWith(
                          color: tokens.textMuted,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                      SizedBox(height: tokens.space8),
                      IgnorePointer(
                        ignoring: isSaving,
                        child: Opacity(
                          opacity: isSaving ? 0.55 : 1,
                          child: GenreChipInput(
                            key: const Key('add-record-genres'),
                            genres: _selectedGenres,
                            suggestions: genreSuggestions,
                            onChanged: (genres) =>
                                setState(() => _selectedGenres = genres),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (canWriteNfc) ...[
                  SizedBox(height: tokens.space16),
                  _SectionCard(
                    child: SwitchListTile.adaptive(
                      key: const Key('add-record-write-nfc'),
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.nfc_rounded),
                      title: const Text('Write NFC tag after saving'),
                      subtitle: const Text(
                        'After the record is saved, hold your phone near a '
                        'writable NFC tag.',
                      ),
                      value: _writeNfcAfterSave,
                      onChanged: isSaving
                          ? null
                          : (value) =>
                                setState(() => _writeNfcAfterSave = value),
                    ),
                  ),
                ],
                SizedBox(height: tokens.space24),
                PrimaryButton(
                  label: _savedAlbumId == null
                      ? 'Add to collection'
                      : 'View record',
                  icon: Icons.add_rounded,
                  isLoading: isSaving,
                  onPressed: isSaving ? null : _save,
                ),
              ],
            ),
          ),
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
    if (normalized.isEmpty) {
      return null;
    }
    final year = int.tryParse(normalized);
    if (year == null) {
      return 'Enter a valid year';
    }
    final maxYear = DateTime.now().year + 1;
    if (year < 1900 || year > maxYear) {
      return 'Use a year 1900–$maxYear';
    }
    return null;
  }
}

class _DiscogsBarcodeResultsSheet extends ConsumerStatefulWidget {
  const _DiscogsBarcodeResultsSheet({required this.barcode});

  final String barcode;

  @override
  ConsumerState<_DiscogsBarcodeResultsSheet> createState() =>
      _DiscogsBarcodeResultsSheetState();
}

class _DiscogsBarcodeResultsSheetState
    extends ConsumerState<_DiscogsBarcodeResultsSheet> {
  List<DiscogsReleaseSearchResult> _results = const [];
  DiscogsFailure? _failure;
  bool _loading = true;
  int? _loadingReleaseId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _lookup());
  }

  Future<void> _lookup() async {
    setState(() {
      _loading = true;
      _failure = null;
    });
    try {
      final results = await ref
          .read(discogsCatalogServiceProvider)
          .searchReleasesByBarcode(widget.barcode);
      if (!mounted) {
        return;
      }
      setState(() => _results = results);
    } on DiscogsFailure catch (failure) {
      if (!mounted) {
        return;
      }
      setState(() {
        _failure = failure;
        _results = const [];
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _select(DiscogsReleaseSearchResult result) async {
    setState(() {
      _loadingReleaseId = result.releaseId;
      _failure = null;
    });
    try {
      final details = await ref
          .read(discogsCatalogServiceProvider)
          .release(result.releaseId);
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(details);
    } on DiscogsFailure catch (failure) {
      if (!mounted) {
        return;
      }
      setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _loadingReleaseId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        tokens.space16,
        tokens.space16,
        tokens.space16,
        tokens.space16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Barcode results', style: context.theme.textTheme.headlineSmall),
          SizedBox(height: tokens.space4),
          Text(
            'Barcode ${widget.barcode}',
            style: context.theme.textTheme.bodySmall?.copyWith(
              color: tokens.textMuted,
            ),
          ),
          SizedBox(height: tokens.space4),
          Text(
            'Choose the exact vinyl release or pressing.',
            style: context.theme.textTheme.bodySmall?.copyWith(
              color: tokens.textMuted,
            ),
          ),
          if (_loading) ...[
            SizedBox(height: tokens.space24),
            const Center(child: CircularProgressIndicator()),
            SizedBox(height: tokens.space24),
          ],
          if (!_loading && _failure != null) ...[
            SizedBox(height: tokens.space16),
            _DiscogsFailurePanel(failure: _failure!, onRetry: _lookup),
          ],
          if (!_loading && _failure == null && _results.isEmpty) ...[
            SizedBox(height: tokens.space24),
            Icon(Icons.search_off_rounded, size: 42, color: tokens.textMuted),
            SizedBox(height: tokens.space12),
            Text(
              'No vinyl release found for this barcode.',
              textAlign: TextAlign.center,
              style: context.theme.textTheme.titleMedium,
            ),
            SizedBox(height: tokens.space8),
            Text(
              'Discogs does not have barcodes for every pressing. You can still search by artist and title.',
              textAlign: TextAlign.center,
              style: context.theme.textTheme.bodySmall?.copyWith(
                color: tokens.textMuted,
              ),
            ),
            SizedBox(height: tokens.space16),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Back to Add Record'),
            ),
          ],
          if (!_loading && _results.isNotEmpty) ...[
            SizedBox(height: tokens.space12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.56,
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _results.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final result = _results[index];
                  final loading = _loadingReleaseId == result.releaseId;
                  return ListTile(
                    key: Key('barcode-result-${result.releaseId}'),
                    contentPadding: EdgeInsets.zero,
                    leading: _DiscogsCover(url: result.coverImageUrl),
                    title: Text(result.title, maxLines: 2),
                    subtitle: Text(
                      [
                        result.artist,
                        if (result.subtitleParts.isNotEmpty)
                          result.subtitleParts,
                      ].join('\n'),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: loading
                        ? const SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.chevron_right_rounded),
                    onTap: _loadingReleaseId == null
                        ? () => _select(result)
                        : null,
                  );
                },
              ),
            ),
          ],
          SizedBox(height: tokens.space8),
          Text(
            'Metadata provided by Discogs.',
            textAlign: TextAlign.center,
            style: context.theme.textTheme.labelSmall?.copyWith(
              color: tokens.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _DiscogsSearchSheet extends ConsumerStatefulWidget {
  const _DiscogsSearchSheet({
    required this.initialArtist,
    required this.initialTitle,
  });

  final String initialArtist;
  final String initialTitle;

  @override
  ConsumerState<_DiscogsSearchSheet> createState() =>
      _DiscogsSearchSheetState();
}

class _DiscogsSearchSheetState extends ConsumerState<_DiscogsSearchSheet> {
  late final TextEditingController _artistController;
  late final TextEditingController _titleController;
  List<DiscogsReleaseSearchResult> _results = const [];
  DiscogsFailure? _failure;
  bool _searching = false;
  bool _hasSearched = false;
  int? _loadingReleaseId;

  @override
  void initState() {
    super.initState();
    _artistController = TextEditingController(text: widget.initialArtist);
    _titleController = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _artistController.dispose();
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final artist = _artistController.text.trim();
    final title = _titleController.text.trim();
    if (artist.isEmpty && title.isEmpty) {
      setState(() {
        _failure = const DiscogsApiFailure(
          'Enter an artist or title to search Discogs.',
        );
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _failure = null;
    });
    try {
      final results = await ref
          .read(discogsCatalogServiceProvider)
          .searchReleases(artist: artist, title: title);
      if (!mounted) {
        return;
      }
      setState(() {
        _results = results;
        _hasSearched = true;
      });
    } on DiscogsFailure catch (failure) {
      if (!mounted) {
        return;
      }
      setState(() {
        _failure = failure;
        _results = const [];
        _hasSearched = true;
      });
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _select(DiscogsReleaseSearchResult result) async {
    setState(() {
      _loadingReleaseId = result.releaseId;
      _failure = null;
    });
    try {
      final details = await ref
          .read(discogsCatalogServiceProvider)
          .release(result.releaseId);
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(details);
    } on DiscogsFailure catch (failure) {
      if (!mounted) {
        return;
      }
      setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _loadingReleaseId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: EdgeInsets.only(
        left: tokens.space16,
        right: tokens.space16,
        top: tokens.space16,
        bottom: MediaQuery.viewInsetsOf(context).bottom + tokens.space16,
      ),
      child: SingleChildScrollView(
        key: const Key('discogs-search-scroll'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Search Discogs',
              style: context.theme.textTheme.headlineSmall,
            ),
            SizedBox(height: tokens.space4),
            Text(
              'Choose the exact release or pressing. Nothing is saved until you add the record.',
              style: context.theme.textTheme.bodySmall?.copyWith(
                color: tokens.textMuted,
              ),
            ),
            SizedBox(height: tokens.space16),
            TextField(
              key: const Key('discogs-search-artist'),
              controller: _artistController,
              decoration: const InputDecoration(labelText: 'Artist'),
              textInputAction: TextInputAction.next,
            ),
            SizedBox(height: tokens.space12),
            TextField(
              key: const Key('discogs-search-title'),
              controller: _titleController,
              decoration: const InputDecoration(labelText: 'Title'),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
            ),
            SizedBox(height: tokens.space12),
            FilledButton.icon(
              key: const Key('discogs-search-submit'),
              onPressed: _searching ? null : _search,
              icon: _searching
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.search_rounded),
              label: const Text('Search releases'),
            ),
            if (_failure != null) ...[
              SizedBox(height: tokens.space12),
              _DiscogsFailurePanel(failure: _failure!, onRetry: _search),
            ],
            if (!_searching &&
                _failure == null &&
                _results.isEmpty &&
                !_hasSearched) ...[
              SizedBox(height: tokens.space16),
              Text(
                'Search Discogs to see up to 5 matching releases.',
                textAlign: TextAlign.center,
                style: context.theme.textTheme.bodyMedium?.copyWith(
                  color: tokens.textMuted,
                ),
              ),
            ],
            if (!_searching &&
                _failure == null &&
                _results.isEmpty &&
                _hasSearched) ...[
              SizedBox(height: tokens.space16),
              Text(
                'No matching Discogs releases found.',
                textAlign: TextAlign.center,
                style: context.theme.textTheme.bodyMedium?.copyWith(
                  color: tokens.textMuted,
                ),
              ),
            ],
            if (_results.isNotEmpty) ...[
              SizedBox(height: tokens.space12),
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _results.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final result = _results[index];
                  final loading = _loadingReleaseId == result.releaseId;
                  return ListTile(
                    key: Key('discogs-result-${result.releaseId}'),
                    contentPadding: EdgeInsets.zero,
                    leading: _DiscogsCover(url: result.coverImageUrl),
                    title: Text(result.title, maxLines: 2),
                    subtitle: Text(
                      [
                        result.artist,
                        if (result.subtitleParts.isNotEmpty)
                          result.subtitleParts,
                      ].join('\n'),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: loading
                        ? const SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.chevron_right_rounded),
                    onTap: _loadingReleaseId == null
                        ? () => _select(result)
                        : null,
                  );
                },
              ),
            ],
            SizedBox(height: tokens.space8),
            Text(
              'Metadata provided by Discogs.',
              textAlign: TextAlign.center,
              style: context.theme.textTheme.labelSmall?.copyWith(
                color: tokens.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DiscogsCover extends ConsumerStatefulWidget {
  const _DiscogsCover({required this.url});
  final String? url;

  @override
  ConsumerState<_DiscogsCover> createState() => _DiscogsCoverState();
}

class _DiscogsCoverState extends ConsumerState<_DiscogsCover> {
  Future<Uint8List>? _future;

  @override
  void initState() {
    super.initState();
    final url = widget.url;
    if (url != null && url.isNotEmpty) {
      _future = ref.read(discogsCatalogServiceProvider).downloadArtwork(url);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SizedBox.square(
      dimension: 52,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(tokens.radiusSmall),
        child: _future == null
            ? _placeholder(context)
            : FutureBuilder<Uint8List>(
                future: _future,
                builder: (context, snapshot) {
                  if (!snapshot.hasData) return _placeholder(context);
                  return ResilientImage.memory(
                    bytes: snapshot.data!,
                    fallback: _placeholder(context),
                    operation: 'decode Discogs album artwork',
                    fit: BoxFit.cover,
                  );
                },
              ),
      ),
    );
  }

  Widget _placeholder(BuildContext context) {
    final tokens = context.tokens;
    return ColoredBox(
      color: tokens.surfaceElevated,
      child: Icon(Icons.album_outlined, color: tokens.textMuted),
    );
  }
}

class _DiscogsFailurePanel extends StatelessWidget {
  const _DiscogsFailurePanel({required this.failure, required this.onRetry});

  final DiscogsFailure failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.surfaceElevated,
        borderRadius: BorderRadius.circular(tokens.radiusMedium),
      ),
      child: Padding(
        padding: EdgeInsets.all(tokens.space12),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, color: tokens.textMuted),
            SizedBox(width: tokens.space8),
            Expanded(child: Text(failure.message)),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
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
