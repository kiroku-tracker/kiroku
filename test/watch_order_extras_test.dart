import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiroku/data/database/app_database.dart';
import 'package:kiroku/data/database/franchise_rules.dart';
import 'package:kiroku/data/database/library_repository.dart';
import 'package:kiroku/data/database/watch_status.dart';
import 'package:kiroku/data/providers.dart';
import 'package:kiroku/features/franchise/watch_order_list.dart';

Anime _anime(int id, String title) => Anime(
  id: id,
  name: 'n$id',
  russian: title,
  kind: 'special',
  episodes: 11,
  episodesAired: 11,
  releaseStatus: 'released',
  airedOn: '2016-01-01',
  updatedAt: DateTime(2026),
);

FranchisePart _owned(Anime anime) => FranchisePart(
  anime: anime,
  item: LibraryItem(
    entry: LibraryEntry(
      id: 'e${anime.id}',
      animeId: anime.id,
      status: WatchStatus.watching.name,
      note: '',
      addedAt: DateTime(2026),
      updatedAt: DateTime(2026),
      muted: false,
      alertsOn: false,
      favorite: false,
    ),
    anime: anime,
  ),
);

void main() {
  late AppDatabase database;
  setUp(() => database = AppDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  testWidgets('побочная история и пересказ в порядке, остальное в сетке', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final main = [
      FranchisePart(anime: _anime(1, 'Сезон 1')),
      FranchisePart(anime: _anime(2, 'Сезон 2')),
    ];
    final extra = [
      FranchisePart(anime: _anime(10, 'Снежные воспоминания')),
      FranchisePart(anime: _anime(11, 'Пересказ сезона')),
      _owned(_anime(12, 'Перерыв с нуля')),
      FranchisePart(anime: _anime(13, 'Без места')),
    ];
    final order = WatchOrder(
      main: [for (final part in main) part.anime],
      extra: [for (final part in extra) part.anime],
      anchors: const {10: 1, 11: 1, 12: 1},
      roles: const {
        10: ExtraRole.side,
        11: ExtraRole.recap,
        12: ExtraRole.bonus,
        13: ExtraRole.side,
      },
    );
    final extras = splitExtras(main, extra, order);
    expect(extras.inline.keys, [1]);
    expect([for (final part in extras.inline[1]!) part.anime.id], [10, 11]);
    expect([for (final part in extras.more) part.anime.id], [12, 13]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  WatchOrderList(
                    parts: main,
                    attached: extras.inline,
                    roles: order.roles,
                    backLabel: '',
                  ),
                  FranchiseMore(
                    parts: extras.more,
                    numberOf: const {12: 1},
                    backLabel: '',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Побочная история'), findsOneWidget);
    expect(find.text('Пересказ'), findsOneWidget);
    expect(find.text('Ещё во франшизе · 2'), findsOneWidget);
    expect(
      find.text('к части 1 · Спецвыпуск · 2016 · 11 серий'),
      findsOneWidget,
    );
    expect(find.text('Смотрю'), findsOneWidget);

    // Запросы к базе завершаются в настоящем времени.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
