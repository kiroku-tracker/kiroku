import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kiroku/data/database/app_database.dart';
import 'package:kiroku/data/database/library_repository.dart';
import 'package:kiroku/data/database/next_suggestions_repository.dart';
import 'package:kiroku/data/database/status_action.dart';
import 'package:kiroku/features/franchise/watch_order_list.dart';
import 'package:kiroku/features/library/next_season.dart';

Anime _anime(int id, {String status = 'released', String kind = 'tv'}) => Anime(
  id: id,
  name: 'Name $id',
  russian: 'Часть $id',
  kind: kind,
  episodes: 12,
  episodesAired: status == 'anons' ? 0 : 12,
  releaseStatus: status,
  updatedAt: DateTime(2026),
);

FranchisePart _part(int id, {String? status, String release = 'released'}) =>
    FranchisePart(
      anime: _anime(id, status: release),
      item: status == null
          ? null
          : LibraryItem(
              entry: LibraryEntry(
                id: 'e$id',
                animeId: id,
                status: status,
                note: '',
                addedAt: DateTime(2026),
                updatedAt: DateTime(2026),
                muted: false,
                alertsOn: false,
                favorite: false,
              ),
              anime: _anime(id, status: release),
            ),
    );

void main() {
  group('какую часть предложить', () {
    test('следующая часть, которой нет в библиотеке', () {
      final main = [_part(1, status: 'completed'), _part(2)];
      expect(nextSeasonPick(main, 1)?.anime.id, 2);
    });

    test('часть из «Хочу посмотреть»', () {
      final main = [_part(1, status: 'completed'), _part(2, status: 'planned')];
      expect(nextSeasonPick(main, 1)?.anime.id, 2);
    });

    test('просмотренная часть: для пересмотра', () {
      final main = [
        _part(1, status: 'completed'),
        _part(2, status: 'completed'),
      ];
      expect(nextSeasonPick(main, 1)?.anime.id, 2);
    });

    test('часть в «Смотрю» или «Брошено» не предлагается', () {
      for (final status in ['watching', 'dropped']) {
        final main = [_part(1, status: 'completed'), _part(2, status: status)];
        expect(nextSeasonPick(main, 1), isNull, reason: status);
      }
    });

    test('анонс пропускается, последняя часть без предложения', () {
      final main = [_part(1, status: 'completed'), _part(2, release: 'anons')];
      expect(nextSeasonPick(main, 1), isNull);
      expect(nextSeasonPick([_part(1, status: 'completed')], 1), isNull);
      expect(nextSeasonPick(main, 99), isNull);
    });

    test('подпись по типу части', () {
      expect(nextPartLabel(_anime(2)), 'Следующий сезон');
      expect(nextPartLabel(_anime(2, kind: 'ona')), 'Следующий сезон');
      expect(nextPartLabel(_anime(2, kind: 'movie')), 'Следующая часть');
    });
  });

  group('предложение в базе', () {
    late AppDatabase db;
    late LibraryRepository library;
    late NextSuggestionsRepository suggestions;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      library = LibraryRepository(db);
      suggestions = NextSuggestionsRepository(db);
      for (final id in [1, 2]) {
        await db
            .into(db.animes)
            .insert(
              AnimesCompanion.insert(
                id: Value(id),
                name: Value('Name $id'),
                kind: const Value('tv'),
                episodes: const Value(12),
                episodesAired: const Value(12),
                releaseStatus: const Value('released'),
                updatedAt: DateTime(2026),
              ),
            );
      }
    });

    tearDown(() => db.close());

    Future<List<int>> suggested() async => [
      for (final item in await suggestions.watchAll().first) item.anime.id,
    ];

    test('предложение и его отмена', () async {
      final undo = await suggestions.suggest(2, 1);
      expect(await suggested(), [2]);
      await undo();
      expect(await suggested(), isEmpty);
    });

    test('убрать предложение и вернуть', () async {
      await suggestions.suggest(2, 1);
      final undo = await suggestions.dismiss(2);
      expect(await suggested(), isEmpty);
      await undo();
      expect(await suggested(), [2]);
    });

    test('добавление части в библиотеку снимает предложение', () async {
      await suggestions.suggest(2, 1);
      final anime = await (db.select(
        db.animes,
      )..where((a) => a.id.equals(2))).getSingle();
      final change = await library.add(anime.toInfo(), StatusAction.watching);
      expect(await suggested(), isEmpty);
      await change.undo();
      expect(await suggested(), [2]);
    });

    test('отмеченная серия снимает, отмена возвращает', () async {
      final anime = await (db.select(
        db.animes,
      )..where((a) => a.id.equals(2))).getSingle();
      await library.add(anime.toInfo(), StatusAction.planned);
      await suggestions.suggest(2, 1);

      final change = await library.toggleEpisode(2, 1);
      expect(await suggested(), isEmpty);
      await change.undo();
      expect(await suggested(), [2]);
    });

    test('смена статуса снимает предложение', () async {
      final anime = await (db.select(
        db.animes,
      )..where((a) => a.id.equals(2))).getSingle();
      await library.add(anime.toInfo(), StatusAction.completed);
      await suggestions.suggest(2, 1);
      expect(await suggested(), [2]);

      await library.applyAction(2, StatusAction.watching);
      expect(await suggested(), isEmpty);
    });

    test('поток замечает снятие триггером', () async {
      final anime = await (db.select(
        db.animes,
      )..where((a) => a.id.equals(2))).getSingle();
      await library.add(anime.toInfo(), StatusAction.planned);
      await suggestions.suggest(2, 1);

      final stream = suggestions.watchAll();
      final done = expectLater(
        stream.map((items) => items.length),
        emitsThrough(0),
      );
      await library.toggleEpisode(2, 1);
      await done;
    });
  });
}
