import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiroku/data/database/app_database.dart';
import 'package:kiroku/data/database/status_action.dart';
import 'package:kiroku/data/providers.dart';
import 'package:kiroku/data/shikimori/anime_info.dart';
import 'package:kiroku/data/yummy/yummy_client.dart';
import 'package:kiroku/features/player/shown_marks.dart';
import 'package:kiroku/features/player/site_catalog.dart';
import 'package:kiroku/features/player/site_controls.dart';

const _anime = AnimeInfo(
  id: 1377,
  name: 'Made in Abyss',
  russian: 'Созданный в Бездне',
  episodes: 13,
  episodesAired: 13,
  releaseStatus: 'released',
);

final _catalog = SiteCatalog([
  for (var e = 1; e <= 13; e++)
    YummyVideo(
      episode: e,
      dubbing: 'AniLibria',
      player: null,
      siteDubbing: 'Озвучка AniLibria',
      sitePlayer: 'Плеер Kodik',
    ),
]);

Finder _check(int episode) => find.byKey(ValueKey('mark-check-$episode'));

void main() {
  late AppDatabase database;
  late ProviderContainer container;
  final ticking = ValueNotifier(true);

  /// База отвечает в настоящем времени, а не в тестовом: запись, потом
  /// чтение по очереди.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
  }

  Future<void> show(WidgetTester tester, ShownMarks marks) async {
    tester.view.physicalSize = const Size(1200, 200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: ticking,
              builder: (_, enabled, child) =>
                  TickerMode(enabled: enabled, child: child!),
              child: SiteControls(
                animeId: _anime.id,
                catalog: _catalog,
                choice: (dubbing: null, player: null, episode: 3),
                onChoose: (_) {},
                width: 1100,
                marks: marks,
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> mark(WidgetTester tester, int episode) async {
    await tester.runAsync(
      () => container
          .read(libraryRepositoryProvider)
          .toggleEpisode(_anime.id, episode),
    );
    await settle(tester);
  }

  setUp(() {
    ticking.value = true;
    database = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  testWidgets('старые отметки при открытии не анимируются', (tester) async {
    await tester.runAsync(() async {
      final library = container.read(libraryRepositoryProvider);
      await library.add(_anime, StatusAction.watching);
      await library.toggleEpisode(_anime.id, 1);
    });
    await show(tester, ShownMarks());
    // Кадр запуска и первый кадр анимации.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(_check(1), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('новая отметка: галочка, потом снова номер', (tester) async {
    await tester.runAsync(
      () => container
          .read(libraryRepositoryProvider)
          .add(_anime, StatusAction.watching),
    );
    await show(tester, ShownMarks());
    await mark(tester, 3);

    // Кадр запуска и первый кадр анимации.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(_check(3), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(_check(3), findsNothing);
    expect(find.text('3'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('отметка при скрытой строке играет, когда строка видна', (
    tester,
  ) async {
    await tester.runAsync(
      () => container
          .read(libraryRepositoryProvider)
          .add(_anime, StatusAction.watching),
    );
    await show(tester, ShownMarks());
    ticking.value = false;
    await tester.pump();
    await mark(tester, 4);
    await tester.pump(const Duration(seconds: 3));

    ticking.value = true;
    await tester.pump();
    // Кадр запуска и первый кадр анимации.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(_check(4), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
