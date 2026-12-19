import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vinyl_app/features/albums/album_delete_flow.dart';
import 'package:vinyl_app/features/albums/drafts/draft_resume_offer.dart';
import 'package:vinyl_app/features/albums/widgets/genre_filter_sheet.dart';
import 'package:vinyl_app/features/onboarding/tracks/spotlight/spotlight_target.dart';
import 'package:vinyl_app/features/onboarding/tracks/tutorial_session.dart';
import 'package:vinyl_app/features/onboarding/tracks/widgets/practice_delete.dart';
import 'package:vinyl_app/features/plays/screens/log_play_screen.dart';
import 'package:vinyl_app/features/settings/backup_reminder.dart';
import 'package:vinyl_app/providers/album_providers.dart';
import 'package:vinyl_app/providers/genre_providers.dart';
import 'package:vinyl_app/routing/app_routes.dart';
import 'package:vinyl_app/theme/theme_helpers.dart';
import 'package:vinyl_app/theme/tokens.dart';
import 'package:vinyl_app/widgets/shared/album_list_tile.dart';
import 'package:vinyl_app/widgets/shared/bottom_nav_bar.dart';
import 'package:vinyl_app/widgets/ui/app_error_state.dart';
import 'package:vinyl_app/widgets/ui/empty_state.dart';
import 'package:vinyl_app/widgets/ui/filter_chip_row.dart';
import 'package:vinyl_app/widgets/ui/section_header.dart';

const List<FilterChipOption<CollectionSort>> _sortOptions = [
  FilterChipOption(value: CollectionSort.recent, label: 'Recent'),
  FilterChipOption(value: CollectionSort.alphabetical, label: 'A–Z'),
  FilterChipOption(value: CollectionSort.mostPlayed, label: 'Most played'),
];

/// Main local collection view. Search/sort filters live in Riverpod so they
/// survive widget rebuilds; swipe actions reuse the canonical edit/delete
/// flows rather than writing directly from a list row.
class CollectionScreen extends ConsumerStatefulWidget {
  const CollectionScreen({super.key});

  @override
  ConsumerState<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends ConsumerState<CollectionScreen> {
  late final TextEditingController _searchController;
  late final ValueNotifier<String?> _openSwipeAlbumId;
  bool _showSearch = false;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(collectionFiltersProvider).searchQuery,
    );
    _openSwipeAlbumId = ValueNotifier<String?>(null);
    _showSearch = _searchController.text.trim().isNotEmpty;
    offerToResumeRecordDraft(context, ref);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _openSwipeAlbumId.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(albumsProvider);
    ref.invalidate(albumGenresProvider);
    await ref.read(visibleCollectionProvider.future);
  }

  void _clearSearch() {
    _searchController.clear();
    ref.read(collectionFiltersProvider.notifier).setSearchQuery('');
  }

  void _toggleSearch() {
    setState(() => _showSearch = !_showSearch);
    if (!_showSearch) _clearSearch();
  }

  Future<void> _showGenreFilter() async {
    final genres = await ref.read(genresProvider.future);
    final rows = await ref.read(albumsProvider.future);
    final genresByAlbum = await ref.read(collectionGenresProvider.future);
    if (!mounted) return;

    final currentGenre = ref.read(collectionFiltersProvider).genre;
    final options = rankGenreFilterOptions(
      genres: genres,
      genresByAlbum: genresByAlbum,
      albumIds: [for (final row in rows) row.album.id],
      selected: currentGenre,
    );
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) => GenreFilterSheet(
        options: options,
        totalRecords: rows.length,
        selected: currentGenre,
      ),
    );

    if (selected == null || !mounted) return;
    ref
        .read(collectionFiltersProvider.notifier)
        .setGenre(selected.isEmpty ? null : selected);
  }

  Future<void> _openLogPlaySheet(BuildContext context) async {
    final tokens = context.tokens;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: tokens.background,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: const FractionallySizedBox(
          heightFactor: 0.92,
          child: LogPlayScreen(isBottomSheet: true),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Keep the search box in step when the search is cleared elsewhere (for
    // example after adding a record it would have hidden).
    ref.listen(collectionFiltersProvider.select((f) => f.searchQuery), (
      _,
      query,
    ) {
      if (_searchController.text == query) return;
      _searchController.text = query;
      if (query.trim().isEmpty && _showSearch) {
        setState(() => _showSearch = false);
      }
    });
    final albumsAsync = ref.watch(visibleCollectionProvider);
    final filters = ref.watch(collectionFiltersProvider);
    // Whole collection, so Log a play and Add record stay available while a
    // search or genre filter matches nothing.
    final hasAlbums = ref.watch(albumsProvider).value?.isNotEmpty ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('My collection'),
        actions: [
          if (hasAlbums)
            IconButton(
              tooltip: 'Log a play',
              onPressed: () => _openLogPlaySheet(context),
              icon: const Icon(Icons.play_circle_outline_rounded),
            ),
          IconButton(
            tooltip: _showSearch ? 'Close search' : 'Search collection',
            onPressed: _toggleSearch,
            icon: Icon(
              _showSearch ? Icons.close_rounded : Icons.search_rounded,
            ),
          ),
          SpotlightTarget(
            id: SpotlightId.settingsGear,
            child: IconButton(
              tooltip: 'Settings',
              onPressed: () => context.push(AppRoutes.settings),
              icon: const Icon(Icons.settings_outlined),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: albumsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => AppErrorState(
            key: const Key('collection-error-state'),
            title: 'Couldn’t load your collection',
            message:
                'Something went wrong while reading your local collection. '
                'Try loading it again.',
            error: error,
            stackTrace: stackTrace,
            operation: 'load collection',
            onRetry: () => ref.invalidate(albumsProvider),
            retryButtonKey: const Key('collection-error-retry'),
          ),
          data: (albums) {
            return _CollectionBody(
              albums: albums,
              openSwipeAlbumId: _openSwipeAlbumId,
              filters: filters,
              showSearch: _showSearch,
              searchController: _searchController,
              selectedGenre: filters.genre,
              onSearchChanged: (query) => ref
                  .read(collectionFiltersProvider.notifier)
                  .setSearchQuery(query),
              onClearSearch: _clearSearch,
              onSortChanged: (sort) =>
                  ref.read(collectionFiltersProvider.notifier).setSort(sort),
              onGenreFilterPressed: _showGenreFilter,
              onRefresh: _refresh,
            );
          },
        ),
      ),
      floatingActionButton: hasAlbums && !_showSearch
          ? SpotlightTarget(
              id: SpotlightId.addRecordFab,
              child: FloatingActionButton.extended(
                onPressed: () => context.push(
                  GoRouterState.of(context).uri.queryParameters['onboarding'] ==
                          'true'
                      ? '${AppRoutes.addAlbum}?onboarding=true'
                      : AppRoutes.addAlbum,
                ),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add record'),
              ),
            )
          : null,
      bottomNavigationBar: BottomNavBar(
        currentIndex: 0,
        onTap: (index) {
          const routes = [
            AppRoutes.collection,
            AppRoutes.stats,
            AppRoutes.discover,
          ];
          if (GoRouterState.of(context).uri.queryParameters['onboarding'] ==
              'true') {
            context.push('${routes[index]}?onboarding=true');
          } else {
            context.go(routes[index]);
          }
        },
      ),
    );
  }
}

class _CollectionAlbumTile extends ConsumerStatefulWidget {
  const _CollectionAlbumTile({
    required this.album,
    required this.openSwipeAlbumId,
    this.guideExample = false,
  });

  final bool guideExample;
  final CollectionAlbum album;
  final ValueNotifier<String?> openSwipeAlbumId;

  @override
  ConsumerState<_CollectionAlbumTile> createState() =>
      _CollectionAlbumTileState();
}

class _CollectionAlbumTileState extends ConsumerState<_CollectionAlbumTile> {
  static const double _actionWidth = 88;
  static const double _revealedOffset = -(_actionWidth * 2);

  double _offset = 0;
  bool _isDragging = false;

  CollectionAlbum get album => widget.album;

  @override
  void initState() {
    super.initState();
    widget.openSwipeAlbumId.addListener(_handleOpenRowChanged);
  }

  @override
  void didUpdateWidget(covariant _CollectionAlbumTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.openSwipeAlbumId != widget.openSwipeAlbumId) {
      oldWidget.openSwipeAlbumId.removeListener(_handleOpenRowChanged);
      widget.openSwipeAlbumId.addListener(_handleOpenRowChanged);
    }
  }

  @override
  void dispose() {
    widget.openSwipeAlbumId.removeListener(_handleOpenRowChanged);
    super.dispose();
  }

  void _handleOpenRowChanged() {
    if (widget.openSwipeAlbumId.value != album.id && _offset != 0) {
      setState(() => _offset = 0);
    }
  }

  void _open() {
    widget.openSwipeAlbumId.value = album.id;
    setState(() => _offset = _revealedOffset);
    ref.tutorialEvent(TutorialEvent.swiped);
  }

  void _close() {
    if (widget.openSwipeAlbumId.value == album.id) {
      widget.openSwipeAlbumId.value = null;
    }
    setState(() => _offset = 0);
  }

  Future<void> _edit() async {
    _close();
    await context.push(AppRoutes.editAlbumPath(album.id));
  }

  Future<void> _delete() async {
    _close();
    // During the swipe track, Delete is practice: explain, change nothing.
    if (ref.read(tutorialSessionProvider.notifier).practisingDelete) {
      await showPracticeDelete(context, title: album.title);
      ref.tutorialEvent(TutorialEvent.practiceDelete);
      return;
    }
    await confirmAndDeleteAlbum(context, ref, album.id);
  }

  @override
  Widget build(BuildContext context) {
    final genres =
        ref
            .watch(
              collectionGenresProvider.select((all) => all.value?[album.id]),
            )
            ?.map((genre) => genre.name)
            .toList(growable: false) ??
        const <String>[];

    final actionsAreVisible = _offset < -1;

    return ClipRect(
      child: Stack(
        children: [
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerRight,
              child: ExcludeSemantics(
                excluding: !actionsAreVisible,
                child: IgnorePointer(
                  ignoring: !actionsAreVisible,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _SwipeAction(
                        key: const Key('collection-swipe-edit'),
                        width: _actionWidth,
                        icon: Icons.edit_outlined,
                        label: 'Edit',
                        color: AppThemeTokens.accent,
                        foregroundColor: Colors.black,
                        onPressed: () {
                          _edit();
                        },
                      ),
                      SpotlightTarget(
                        id: SpotlightId.swipeDelete,
                        enabled: widget.guideExample,
                        child: _SwipeAction(
                          key: const Key('collection-swipe-delete'),
                          width: _actionWidth,
                          icon: Icons.delete_outline_rounded,
                          label: 'Delete',
                          color: context.theme.colorScheme.error,
                          foregroundColor: context.theme.colorScheme.onError,
                          onPressed: () {
                            _delete();
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedContainer(
            duration: _isDragging
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(_offset, 0, 0),
            child: GestureDetector(
              key: Key('collection-album-swipe-${album.id}'),
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) => setState(() => _isDragging = true),
              onHorizontalDragUpdate: (details) {
                setState(() {
                  _offset = (_offset + details.delta.dx)
                      .clamp(_revealedOffset, 0)
                      .toDouble();
                });
              },
              onHorizontalDragEnd: (details) {
                setState(() => _isDragging = false);
                final shouldOpen =
                    (details.primaryVelocity != null &&
                        details.primaryVelocity! < -300) ||
                    _offset < _revealedOffset / 2;
                shouldOpen ? _open() : _close();
              },
              onHorizontalDragCancel: () {
                setState(() => _isDragging = false);
                _offset < _revealedOffset / 2 ? _open() : _close();
              },
              child: Semantics(
                customSemanticsActions: {
                  const CustomSemanticsAction(label: 'Edit record'): () {
                    _edit();
                  },
                  const CustomSemanticsAction(label: 'Delete record'): () {
                    _delete();
                  },
                },
                child: ColoredBox(
                  color: context.theme.scaffoldBackgroundColor,
                  child: SpotlightTarget(
                    id: SpotlightId.firstRecordRow,
                    enabled: widget.guideExample,
                    child: AlbumListTile(
                      title: album.title,
                      artist: album.artistName,
                      releaseYear: album.album.releaseYear,
                      artworkPath: album.album.artworkPath,
                      playCount: album.playCount,
                      lastPlayedAt: album.lastPlayedAt,
                      genres: genres,
                      onTap: () {
                        if (actionsAreVisible) {
                          _close();
                        } else {
                          context.push(AppRoutes.albumDetailPath(album.id));
                        }
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SwipeAction extends StatelessWidget {
  const _SwipeAction({
    super.key,
    required this.width,
    required this.icon,
    required this.label,
    required this.color,
    required this.foregroundColor,
    required this.onPressed,
  });

  final double width;
  final IconData icon;
  final String label;
  final Color color;
  final Color foregroundColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Material(
        color: color,
        child: InkWell(
          onTap: onPressed,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: foregroundColor),
              const SizedBox(height: 4),
              Text(
                label,
                style: context.theme.textTheme.labelMedium?.copyWith(
                  color: foregroundColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CollectionBody extends StatelessWidget {
  const _CollectionBody({
    required this.albums,
    required this.openSwipeAlbumId,
    required this.filters,
    required this.showSearch,
    required this.searchController,
    required this.selectedGenre,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onSortChanged,
    required this.onGenreFilterPressed,
    required this.onRefresh,
  });

  final List<CollectionAlbum> albums;
  final ValueNotifier<String?> openSwipeAlbumId;
  final CollectionFilterState filters;
  final bool showSearch;
  final TextEditingController searchController;
  final String? selectedGenre;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final ValueChanged<CollectionSort> onSortChanged;
  final VoidCallback onGenreFilterPressed;
  final RefreshCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final hasSearch = filters.normalizedSearchQuery.isNotEmpty;
    final totalPlays = albums.fold<int>(
      0,
      (sum, album) => sum + album.playCount,
    );

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        key: const PageStorageKey<String>('collection-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          tokens.space16,
          tokens.space4,
          tokens.space16,
          104,
        ),
        children: [
          if (showSearch) ...[
            _CollectionSearchField(
              controller: searchController,
              hasSearch: hasSearch,
              onChanged: onSearchChanged,
              onClear: onClearSearch,
            ),
            SizedBox(height: tokens.space12),
          ],
          const _BackupNudgeCard(),
          if (albums.isNotEmpty || hasSearch || selectedGenre != null) ...[
            _CollectionSummaryPills(
              recordCount: albums.length,
              totalPlays: totalPlays,
            ),
            SizedBox(height: tokens.space12),
            _CollectionFilterControls(
              selectedSort: filters.sort,
              selectedGenre: selectedGenre,
              onSortChanged: onSortChanged,
              onGenrePressed: onGenreFilterPressed,
            ),
            SizedBox(height: tokens.space16),
          ],
          if (albums.isNotEmpty) ...[
            SectionHeader(
              title: _sectionTitle(filters.sort),
              trailing: albums.length == 1
                  ? '1 record'
                  : '${albums.length} records',
            ),
            for (var index = 0; index < albums.length; index++) ...[
              _CollectionAlbumTile(
                album: albums[index],
                guideExample: index == 0,
                openSwipeAlbumId: openSwipeAlbumId,
              ),
              if (index != albums.length - 1)
                Divider(
                  indent: 70,
                  color: tokens.textMuted.withValues(alpha: 0.14),
                ),
            ],
          ] else if (selectedGenre != null)
            EmptyState(
              key: const Key('collection-no-genre-matches'),
              icon: Icons.filter_alt_off_rounded,
              title: 'No $selectedGenre records',
              subtitle: 'Choose another genre to see more of your collection.',
              ctaLabel: 'Choose another genre',
              onCtaTap: onGenreFilterPressed,
            )
          else if (hasSearch)
            EmptyState(
              key: const Key('collection-no-matches'),
              icon: Icons.search_off_rounded,
              title: 'No matching records',
              subtitle:
                  'Try a different title or artist, or clear your search.',
              ctaLabel: 'Clear search',
              onCtaTap: onClearSearch,
            )
          else
            EmptyState(
              key: const Key('collection-empty-state'),
              ctaSpotlight: SpotlightId.addRecordEmpty,
              icon: Icons.album_outlined,
              title: 'Your collection is empty',
              subtitle: 'Add your first record and Groovefolio will start building your listening history.',
              ctaLabel: 'Add your first record',
              onCtaTap: () => context.push(
                GoRouterState.of(context).uri.queryParameters['onboarding'] ==
                        'true'
                    ? '${AppRoutes.addAlbum}?onboarding=true'
                    : AppRoutes.addAlbum,
              ),
            ),
        ],
      ),
    );
  }

  String _sectionTitle(CollectionSort sort) => switch (sort) {
    CollectionSort.recent => 'Recently played',
    CollectionSort.alphabetical => 'Albums A–Z',
    CollectionSort.mostPlayed => 'Most played',
  };
}

/// Asks for a backup once there's a collection worth keeping and no recent
/// backup. Not now hides it for two weeks.
class _BackupNudgeCard extends ConsumerWidget {
  const _BackupNudgeCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(showBackupNudgeProvider)) return const SizedBox.shrink();
    final tokens = context.tokens;
    final last = ref.watch(backupStatusProvider).value?.lastBackup;
    final now = ref.watch(backupClockProvider)();
    final count = ref.watch(albumsProvider).value?.length ?? 0;
    final message = last == null
        ? 'Your $count records are only on this phone. A backup keeps them '
              'safe if it’s lost or reset.'
        : 'Your last backup was '
              '${agoLabel(DateTime(now.year, now.month, now.day).difference(DateTime(last.year, last.month, last.day)).inDays)}'
              '. Back up again to keep your newer records and plays.';
    return Padding(
      padding: EdgeInsets.only(bottom: tokens.space12),
      child: Card(
        key: const Key('collection-backup-nudge'),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            tokens.space16,
            tokens.space16,
            tokens.space8,
            tokens.space8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.save_alt_outlined,
                    color: AppThemeTokens.accent,
                  ),
                  SizedBox(width: tokens.space12),
                  Expanded(
                    child: Text(
                      'Back up your collection',
                      style: context.theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: tokens.space8),
              Padding(
                padding: EdgeInsets.only(right: tokens.space8),
                child: Text(message),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: tokens.space8,
                children: [
                  TextButton(
                    key: const Key('collection-backup-nudge-later'),
                    onPressed: () => ref
                        .read(backupStatusProvider.notifier)
                        .snoozeReminder(),
                    child: const Text('Not now'),
                  ),
                  FilledButton(
                    key: const Key('collection-backup-nudge-go'),
                    onPressed: () => context.push(AppRoutes.settingsBackUpNow),
                    child: const Text('Back up'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CollectionFilterControls extends StatelessWidget {
  const _CollectionFilterControls({
    required this.selectedSort,
    required this.selectedGenre,
    required this.onSortChanged,
    required this.onGenrePressed,
  });

  final CollectionSort selectedSort;
  final String? selectedGenre;
  final ValueChanged<CollectionSort> onSortChanged;
  final VoidCallback onGenrePressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    // Keep the primary sort controls anchored at the left. The row remains
    // horizontally scrollable on narrower phones, but changing the genre must
    // never auto-scroll Recent/A-Z/Most played off-screen.
    return SingleChildScrollView(
      key: const Key('collection-filter-scroll'),
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final option in _sortOptions) ...[
            ChoiceChip(
              selected: option.value == selectedSort,
              showCheckmark: false,
              onSelected: (_) => onSortChanged(option.value),
              label: Text(option.label),
              selectedColor: AppThemeTokens.accent,
              backgroundColor: tokens.surface,
              side: BorderSide(
                color: option.value == selectedSort
                    ? AppThemeTokens.accent
                    : tokens.textMuted.withValues(alpha: 0.24),
              ),
              labelStyle: context.theme.textTheme.labelLarge?.copyWith(
                color: option.value == selectedSort
                    ? Colors.black
                    : tokens.textMuted,
                fontWeight: option.value == selectedSort
                    ? FontWeight.w600
                    : FontWeight.w500,
              ),
            ),
            SizedBox(width: tokens.space8),
          ],
          ChoiceChip(
            key: const Key('collection-genre-filter'),
            selected: selectedGenre != null,
            showCheckmark: false,
            onSelected: (_) => onGenrePressed(),
            label: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 104),
              child: Text(
                selectedGenre ?? 'Genre',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            selectedColor: AppThemeTokens.accent,
            backgroundColor: tokens.surface,
            side: BorderSide(
              color: selectedGenre != null
                  ? AppThemeTokens.accent
                  : tokens.textMuted.withValues(alpha: 0.24),
            ),
            labelStyle: context.theme.textTheme.labelLarge?.copyWith(
              color: selectedGenre != null ? Colors.black : tokens.textMuted,
              fontWeight: selectedGenre != null
                  ? FontWeight.w600
                  : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _CollectionSummaryPills extends StatelessWidget {
  const _CollectionSummaryPills({
    required this.recordCount,
    required this.totalPlays,
  });

  final int recordCount;
  final int totalPlays;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Wrap(
      spacing: tokens.space8,
      runSpacing: tokens.space8,
      children: [
        _SummaryPill(
          icon: Icons.album_outlined,
          text: '$recordCount ${recordCount == 1 ? 'record' : 'records'}',
        ),
        _SummaryPill(
          icon: Icons.play_circle_outline_rounded,
          text: '$totalPlays ${totalPlays == 1 ? 'play' : 'plays'}',
        ),
      ],
    );
  }
}

class _SummaryPill extends StatelessWidget {
  const _SummaryPill({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(tokens.radiusXLarge),
        border: Border.all(color: tokens.textMuted.withValues(alpha: 0.18)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: context.theme.colorScheme.primary),
            const SizedBox(width: 6),
            Text(
              text,
              style: context.theme.textTheme.labelMedium?.copyWith(
                color: tokens.text,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CollectionSearchField extends StatelessWidget {
  const _CollectionSearchField({
    required this.controller,
    required this.hasSearch,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool hasSearch;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const Key('collection-search-field'),
      controller: controller,
      autofocus: true,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search records or artists',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: hasSearch
            ? IconButton(
                tooltip: 'Clear search',
                onPressed: onClear,
                icon: const Icon(Icons.close_rounded),
              )
            : null,
      ),
    );
  }
}
