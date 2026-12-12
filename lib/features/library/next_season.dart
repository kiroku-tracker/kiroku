import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database/app_database.dart';
import '../../data/database/franchise_rules.dart';
import '../../data/database/watch_status.dart';
import '../../data/providers.dart';
import '../franchise/watch_order_list.dart';
import '../notifications/release_watcher.dart';
import '../player/player_next.dart';

/// Часть основной линии, которую предложить после досмотренной [animeId]:
/// следующая вышедшая. Не предлагается, если её уже смотрят или бросили.
FranchisePart? nextSeasonPick(List<FranchisePart> main, int animeId) {
  final part = nextFranchisePart(main, animeId);
  final status = part?.item?.status;
  if (status == WatchStatus.watching || status == WatchStatus.dropped) {
    return null;
  }
  return part;
}

/// «Следующий сезон» у сериала, «Следующая часть» у фильма и прочего.
String nextPartLabel(Anime anime) {
  final kind = anime.kind;
  return kind == null || kind == 'tv' || kind == 'ona'
      ? 'Следующий сезон'
      : 'Следующая часть';
}

/// Предложенная часть: приписка к подсказке и отмена.
typedef NextSeasonStep = ({String note, Future<void> Function() undo});

/// Предлагает следующую часть франшизы после досмотра.
class NextSeasonSuggester {
  NextSeasonSuggester(this._ref);

  final Ref _ref;

  /// Предлагает часть после досмотренной [animeId], если очередь франшизы
  /// не запущена. Ошибки не мешают досмотру: тогда предложения нет.
  Future<NextSeasonStep?> afterFinished(int animeId) async {
    try {
      return await _suggest(animeId);
    } catch (_) {
      return null;
    }
  }

  Future<NextSeasonStep?> _suggest(int animeId) async {
    final prefs = await _ref.read(appPrefsProvider.future);
    if (!prefs.suggestNext || !prefs.showContinue) return null;

    final items = await _ref.read(libraryRepositoryProvider).watchItems().first;
    final item = items.where((item) => item.anime.id == animeId).firstOrNull;
    if (item == null || item.status != WatchStatus.completed) return null;
    final key = franchiseKeyOf(item.entry, item.anime);
    if (key == null) return null;

    final queues = await _ref.read(queueRepositoryProvider).watchActive().first;
    if (queues.containsKey(key)) return null;

    try {
      await _ref
          .read(releaseWatcherProvider)
          .loadFranchise(key)
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      // Без сети предложение строится по уже сохранённым частям.
    }
    final franchises = _ref.read(franchiseRepositoryProvider);
    final order = buildWatchOrder(
      await franchises.watchParts(key).first,
      await franchises.watchRelations(key).first,
    );
    final pick = nextSeasonPick(
      franchiseParts(key, order, items).main,
      animeId,
    );
    if (pick == null) return null;

    final undo = await _ref
        .read(nextSuggestionsRepositoryProvider)
        .suggest(pick.anime.id, animeId);
    return (
      note:
          ' · ${nextPartLabel(pick.anime).toLowerCase()} в «Продолжить '
          'просмотр»',
      undo: undo,
    );
  }
}

final nextSeasonSuggesterProvider = Provider<NextSeasonSuggester>(
  NextSeasonSuggester.new,
);
