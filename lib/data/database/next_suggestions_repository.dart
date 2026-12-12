import 'package:drift/drift.dart';

import 'app_database.dart';

/// Предложенная следующая часть франшизы.
class NextSuggestionItem {
  const NextSuggestionItem({
    required this.suggestion,
    required this.anime,
    this.entry,
  });

  final NextSuggestion suggestion;

  final Anime anime;

  /// Запись библиотеки, если часть уже там.
  final LibraryEntry? entry;
}

/// Предложения следующих частей для блока «Продолжить просмотр».
class NextSuggestionsRepository {
  NextSuggestionsRepository(this._db);

  final AppDatabase _db;

  /// Предложения, сначала новые. Триггеры базы снимают предложение при
  /// отметке серии или смене статуса, поэтому поток следит и за ними.
  Stream<List<NextSuggestionItem>> watchAll() async* {
    yield await _read();
    await for (final _ in _db.tableUpdates(
      TableUpdateQuery.onAllTables([
        _db.nextSuggestions,
        _db.libraryEntries,
        _db.watchEvents,
        _db.animes,
      ]),
    )) {
      yield await _read();
    }
  }

  Future<List<NextSuggestionItem>> _read() async {
    final query = _db.select(_db.nextSuggestions).join([
      innerJoin(
        _db.animes,
        _db.animes.id.equalsExp(_db.nextSuggestions.animeId),
      ),
      leftOuterJoin(
        _db.libraryEntries,
        _db.libraryEntries.animeId.equalsExp(_db.nextSuggestions.animeId) &
            _db.libraryEntries.deletedAt.isNull(),
      ),
    ])..orderBy([OrderingTerm.desc(_db.nextSuggestions.createdAt)]);
    return [
      for (final row in await query.get())
        NextSuggestionItem(
          suggestion: row.readTable(_db.nextSuggestions),
          anime: row.readTable(_db.animes),
          entry: row.readTableOrNull(_db.libraryEntries),
        ),
    ];
  }

  /// Предлагает часть [animeId] после досмотренной [afterAnimeId].
  Future<Future<void> Function()> suggest(int animeId, int afterAnimeId) async {
    final before = await _row(animeId);
    await _db
        .into(_db.nextSuggestions)
        .insertOnConflictUpdate(
          NextSuggestionsCompanion.insert(
            animeId: Value(animeId),
            afterAnimeId: afterAnimeId,
            createdAt: DateTime.now(),
          ),
        );
    return () => _put(animeId, before);
  }

  /// Убирает предложение.
  Future<Future<void> Function()> dismiss(int animeId) async {
    final before = await _row(animeId);
    await _put(animeId, null);
    return () => _put(animeId, before);
  }

  Future<NextSuggestion?> _row(int animeId) => (_db.select(
    _db.nextSuggestions,
  )..where((row) => row.animeId.equals(animeId))).getSingleOrNull();

  Future<void> _put(int animeId, NextSuggestion? row) async {
    if (row == null) {
      await (_db.delete(
        _db.nextSuggestions,
      )..where((r) => r.animeId.equals(animeId))).go();
    } else {
      await _db.into(_db.nextSuggestions).insertOnConflictUpdate(row);
    }
  }
}
