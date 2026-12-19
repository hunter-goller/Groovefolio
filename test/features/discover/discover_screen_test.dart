import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vinyl_app/db/app_database.dart';
import 'package:vinyl_app/features/discover/screens/discover_screen.dart';
import 'package:vinyl_app/routing/app_routes.dart';
import 'package:vinyl_app/services/recommendation_service.dart';
import 'package:vinyl_app/theme/app_theme.dart';

void main() {
  const album = Album(
    id: 'album-blue-train',
    title: 'Blue Train',
    artistId: 'artist-coltrane',
    releaseYear: 1957,
    createdAt: '2026-01-01T00:00:00.000Z',
  );
  const jazz = Genre(
    id: 'genre-jazz',
    name: 'Jazz',
    createdAt: '2026-01-01T00:00:00.000Z',
  );

  testWidgets('populated Discover shows explanations and opens Album Detail', (
    tester,
  ) async {
    const data = DiscoverRecommendations(
      collectionSize: 4,
      tasteProfile: TasteProfile(
        totalPlays: 12,
        playedAlbums: 3,
        topGenres: [TasteGenre(genre: jazz, playCount: 8, share: 0.67)],
        favoriteDecade: 1950,
        favoriteDecadePlayCount: 7,
        recentPlayCount: 5,
        recentTopGenres: [TasteGenre(genre: jazz, playCount: 4, share: 0.8)],
        topArtists: [
          TasteArtist(
            artistId: 'artist-coltrane',
            name: 'John Coltrane',
            playCount: 7,
            recentPlayCount: 3,
          ),
        ],
      ),
      rediscover: [
        AlbumRecommendation(
          album: album,
          artistName: 'John Coltrane',
          genres: ['Jazz'],
          reason: '4 plays logged • Last played Mar 1, 2026 (6 months ago)',
          kind: RecommendationKind.rediscover,
          playCount: 4,
          score: 150,
          evidence: [
            RecommendationEvidence(
              title: 'Play history',
              detail: '4 plays logged',
            ),
            RecommendationEvidence(
              title: 'Time away',
              detail: 'Last played Mar 1, 2026 (6 months ago)',
            ),
          ],
        ),
      ],
      genrePicks: [],
      eraPicks: [],
    );

    final router = _router();
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recommendationServiceProvider.overrideWithValue(
            const _FakeRecommendationService(data),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Your taste profile'), findsOneWidget);
    expect(find.text('Jazz · 8 plays'), findsOneWidget);
    expect(
      find.text('Recent listening · 5 plays in the last 90 days'),
      findsOneWidget,
    );
    expect(find.text('Jazz · 4 plays'), findsOneWidget);
    expect(find.text('Favorite artist signals'), findsOneWidget);
    expect(find.text('John Coltrane · 7 total · 3 recent'), findsOneWidget);
    expect(find.text('Most-played era: 1950s · 7 plays'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Rediscover your shelf'), 300);
    expect(find.text('Rediscover your shelf'), findsOneWidget);
    expect(find.text('Blue Train'), findsOneWidget);
    expect(find.textContaining('Last played Mar 1, 2026'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const Key('discover-why-album-blue-train')),
    );
    await tester.tap(find.byKey(const Key('discover-why-album-blue-train')));
    await tester.pumpAndSettle();

    expect(find.text('Why Blue Train?'), findsOneWidget);
    expect(find.text('Signals used'), findsOneWidget);
    expect(find.text('Play history'), findsOneWidget);
    expect(find.text('4 plays logged'), findsOneWidget);
    expect(find.text('Time away'), findsOneWidget);
    expect(
      find.textContaining('No external recommendation server'),
      findsOneWidget,
    );

    await tester.ensureVisible(
      find.byKey(const Key('discover-why-open-record')),
    );
    await tester.tap(find.byKey(const Key('discover-why-open-record')));
    await tester.pumpAndSettle();

    expect(find.text('Album detail: album-blue-train'), findsOneWidget);
  });

  testWidgets('collection with no plays shows useful low-data state', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const data = DiscoverRecommendations(
      collectionSize: 1,
      tasteProfile: null,
      rediscover: [],
      genrePicks: [],
      eraPicks: [],
      underplayed: [
        AlbumRecommendation(
          album: album,
          artistName: 'John Coltrane',
          genres: [],
          reason: 'No plays logged yet — give this record a first spin',
          kind: RecommendationKind.underplayed,
          playCount: 0,
          score: 2,
        ),
      ],
    );

    final router = _router();
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recommendationServiceProvider.overrideWithValue(
            const _FakeRecommendationService(data),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('discover-low-data')), findsOneWidget);
    expect(find.text('Build your taste profile'), findsOneWidget);
    expect(find.textContaining('Log a few plays'), findsOneWidget);
    expect(find.byKey(const Key('discover-log-play')), findsOneWidget);
    expect(find.textContaining('placeholder'), findsNothing);
    expect(find.text('Give these a spin'), findsOneWidget);
    expect(find.text('Why this record?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('discover-log-play')));
    await tester.pumpAndSettle();

    expect(find.text('Log play'), findsOneWidget);
  });
}

GoRouter _router() {
  return GoRouter(
    initialLocation: AppRoutes.discover,
    routes: [
      GoRoute(
        path: AppRoutes.collection,
        builder: (context, state) => const Scaffold(body: Text('Collection')),
      ),
      GoRoute(
        path: AppRoutes.stats,
        builder: (context, state) => const Scaffold(body: Text('Stats')),
      ),
      GoRoute(
        path: AppRoutes.discover,
        builder: (context, state) => const DiscoverScreen(),
      ),
      GoRoute(
        path: AppRoutes.addAlbum,
        builder: (context, state) => const Scaffold(body: Text('Add record')),
      ),
      GoRoute(
        path: AppRoutes.logPlay,
        builder: (context, state) => const Scaffold(body: Text('Log play')),
      ),
      GoRoute(
        path: AppRoutes.albumDetail,
        builder: (context, state) =>
            Scaffold(body: Text('Album detail: ${state.pathParameters['id']}')),
      ),
    ],
  );
}

class _FakeRecommendationService implements IRecommendationService {
  const _FakeRecommendationService(this.data);

  final DiscoverRecommendations data;

  @override
  Future<DiscoverRecommendations> getRecommendations({
    Duration rediscoverThreshold = const Duration(days: 90),
    Duration recentSuppression = const Duration(days: 30),
    Duration recentTasteWindow = const Duration(days: 90),
    int sectionLimit = 6,
  }) async {
    return data;
  }
}
