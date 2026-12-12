import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/labels.dart';
import '../../core/theme/app_colors.dart';
import '../../core/toast.dart';
import '../../core/widgets/status_menu.dart';
import '../../core/widgets/context_menu_area.dart';
import '../../core/widgets/interactive_card.dart';
import '../../core/widgets/poster.dart';
import '../../data/database/app_database.dart';
import '../../data/database/library_repository.dart';
import '../../data/database/next_suggestions_repository.dart';
import '../../data/database/watch_status.dart';
import '../../data/providers.dart';
import '../title/title_screen.dart';
import '../watch/watch_actions.dart';
import '../watch/watch_next_button.dart';
import 'library_filter.dart';
import 'next_season.dart';

/// Блок «Продолжить просмотр»: один ряд целых карточек, остальные
/// листаются стрелками.
class ContinueWatching extends StatefulWidget {
  const ContinueWatching({
    super.key,
    required this.items,
    this.suggestions = const [],
  });

  final List<LibraryItem> items;

  /// Предложенные следующие части: стоят в ряду по времени досмотра.
  final List<NextSuggestionItem> suggestions;

  @override
  State<ContinueWatching> createState() => _ContinueWatchingState();
}

class _ContinueWatchingState extends State<ContinueWatching> {
  static const _gap = 12.0;
  /// Ширина карточки, как до стрелок: ряд не растягивает их.
  static const _cardWidth = 340.0;

  /// Первая видимая карточка.
  int _first = 0;

  @override
  Widget build(BuildContext context) {
    final cards = <(DateTime, Widget)>[
      for (final item in widget.items)
        (
          item.entry.updatedAt,
          _ContinueCard(key: ValueKey(item.anime.id), item: item),
        ),
      for (final suggestion in widget.suggestions)
        (
          suggestion.suggestion.createdAt,
          _SuggestionCard(
            key: ValueKey('next${suggestion.anime.id}'),
            item: suggestion,
          ),
        ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final perRow = ((width + _gap) / (_cardWidth + _gap)).floor().clamp(
          1,
          cards.length,
        );
        final cardWidth = width < _cardWidth ? width : _cardWidth;
        final last = cards.length - perRow;
        final first = _first.clamp(0, last);
        void show(int index) => setState(() => _first = index.clamp(0, last));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 40,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Продолжить просмотр',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (last > 0) ...[
                    IconButton(
                      tooltip: 'Назад',
                      onPressed: first > 0 ? () => show(first - perRow) : null,
                      icon: const Icon(LucideIcons.chevronLeft),
                    ),
                    IconButton(
                      tooltip: 'Дальше',
                      onPressed: first < last
                          ? () => show(first + perRow)
                          : null,
                      icon: const Icon(LucideIcons.chevronRight),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(
              height: 128,
              child: Row(
                children: [
                  for (final (index, card)
                      in cards.skip(first).take(perRow).indexed) ...[
                    if (index > 0) const SizedBox(width: _gap),
                    SizedBox(width: cardWidth, child: card.$2),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ContinueCard extends ConsumerWidget {
  const _ContinueCard({super.key, required this.item});

  final LibraryItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final anime = item.anime;
    final left = unwatchedAired(item);
    final release = anime.release;
    final status = release.isOngoing
        ? (left == 1 ? 'Вышла новая серия' : 'Вышло новых: $left')
        : episodesLeftLabel(left);

    return SizedBox(
      child: ContextMenuArea(
        items: () => titleCardMenu(ref, item),
        child: _CardLayout(
          anime: anime,
          details: _progressText(anime, item.progress.watched),
          status: status,
          accent: release.isOngoing,
          button: WatchNextButton(
            anime: anime,
            status: item.status,
            next: item.progress.nextEpisode,
            watched: item.progress.watched,
            height: 32,
          ),
        ),
      ),
    );
  }

  static String _progressText(Anime anime, int watched) {
    final release = anime.release;
    return release.isOngoing
        ? 'Просмотрено $watched из ${release.availableEpisodes} вышедших'
        : 'Просмотрено $watched из ${release.availableEpisodes}';
  }
}

/// Следующая часть франшизы после досмотренной.
class _SuggestionCard extends ConsumerStatefulWidget {
  const _SuggestionCard({super.key, required this.item});

  final NextSuggestionItem item;

  @override
  ConsumerState<_SuggestionCard> createState() => _SuggestionCardState();
}

class _SuggestionCardState extends ConsumerState<_SuggestionCard> {
  bool _hovered = false;

  Future<void> _dismiss() async {
    final anime = widget.item.anime;
    final toast = ref.read(toastProvider.notifier);
    try {
      final undo = await ref
          .read(nextSuggestionsRepositoryProvider)
          .dismiss(anime.id);
      toast.show(
        '«${anime.title}» убрано из «Продолжить просмотр»',
        undo: undo,
      );
    } catch (error) {
      toast.show('Не удалось убрать предложение: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final anime = widget.item.anime;
    final release = anime.release;
    final entry = widget.item.entry;
    final watched =
        entry != null &&
        WatchStatus.fromName(entry.status) == WatchStatus.completed;
    final summary = anime.kind == 'movie'
        ? kindLabel(anime.kind)
        : releaseSummary(release);
    return SizedBox(
      child: ContextMenuArea(
        items: () => [
          AppMenuItem(
            label: 'Смотреть в Kiroku',
            icon: LucideIcons.monitorPlay,
            color: AppColors.menuItemText,
            onPressed: () => watchOnSite(ref, anime, inApp: true, episode: 1),
          ),
          AppMenuItem(
            label: 'Открыть в браузере',
            icon: LucideIcons.globe,
            color: AppColors.menuItemText,
            onPressed: () => watchOnSite(ref, anime, inApp: false),
          ),
          AppMenuItem(
            label: 'Не предлагать',
            icon: LucideIcons.x,
            color: AppColors.menuItemText,
            onPressed: _dismiss,
          ),
        ],
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Stack(
            children: [
              _CardLayout(
                anime: anime,
                titleGap: 22,
                details: [
                  if (watched) 'Уже просмотрено',
                  if (summary.isNotEmpty) summary,
                ].join(' · '),
                status: nextPartLabel(anime),
                accent: true,
                button: WatchNextButton(
                  anime: anime,
                  status: watched ? WatchStatus.completed : WatchStatus.planned,
                  next: 1,
                  watched: watched ? release.availableEpisodes : 0,
                  height: 32,
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: AnimatedOpacity(
                  opacity: _hovered ? 1 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: IconButton(
                    onPressed: _dismiss,
                    tooltip: 'Не предлагать',
                    color: AppColors.muted,
                    iconSize: 16,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(LucideIcons.x),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Постер, название, две строки и кнопка просмотра.
class _CardLayout extends StatelessWidget {
  const _CardLayout({
    required this.anime,
    required this.details,
    required this.status,
    required this.accent,
    required this.button,
    this.titleGap = 0,
  });

  final Anime anime;
  final String details;
  final String status;

  /// Строка статуса цветом новых серий.
  final bool accent;
  final Widget button;

  /// Место справа от названия под кнопку закрытия.
  final double titleGap;

  @override
  Widget build(BuildContext context) {
    return InteractiveCard(
      onTap: () => openTitle(
        context,
        animeId: anime.id,
        backLabel: 'Назад в библиотеку',
      ),
      semanticLabel: 'Открыть: ${anime.title}',
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            SizedBox(
              width: 72,
              child: Poster(
                url: anime.posterUrl,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(right: titleGap),
                    child: Text(
                      anime.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    details,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    status,
                    maxLines: 1,
                    style: TextStyle(
                      color: accent ? const Color(0xFFCBBFFF) : AppColors.muted,
                      fontSize: 12,
                      fontWeight: accent ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  const Spacer(),
                  button,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
