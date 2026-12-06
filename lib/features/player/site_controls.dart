import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/labels.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/select_button.dart';
import '../../data/database/library_repository.dart';
import '../../data/database/watch_status.dart';
import '../../data/providers.dart';
import 'mark_reveal.dart';
import 'shown_marks.dart';
import 'site_catalog.dart';

/// Выбор озвучки, плеера и серии над видео сайта.
class SiteControls extends ConsumerWidget {
  const SiteControls({
    super.key,
    required this.animeId,
    required this.catalog,
    required this.choice,
    required this.onChoose,
    required this.width,
    this.marks,
  });

  /// Высота строки вместе с отступом до видео.
  static const height = _rowHeight + _gap;
  static const _rowHeight = 36.0;
  static const _gap = 12.0;

  final int animeId;
  final SiteCatalog catalog;
  final SiteChoice choice;
  final ValueChanged<SiteChoice> onChoose;

  /// Ширина видео: строка не выходит за его края.
  final double width;

  /// Какие отметки уже показаны: новые плитки показывают анимацией.
  final ShownMarks? marks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dubbings = catalog.dubbings;
    final dubbing = dubbings.contains(choice.dubbing)
        ? choice.dubbing!
        : dubbings.first;
    final players = catalog.players(dubbing);
    final player = players.contains(choice.player)
        ? choice.player!
        : players.first;
    final current = (dubbing: dubbing, player: player, episode: choice.episode);
    final episodes = catalog.episodes(dubbing, player);

    final entryValue = ref.watch(libraryEntryProvider(animeId));
    final entry = entryValue.value;
    final historyValue = entry == null
        ? null
        : ref.watch(titleHistoryProvider(animeId));
    final history = historyValue?.value ?? const <CycleHistory>[];
    final status = entry == null
        ? WatchStatus.planned
        : WatchStatus.fromName(entry.status);
    final watched = CurrentViewing.of(history, status).events.keys.toSet();
    // Пока отметки грузятся, все серии показались бы новыми.
    final loaded =
        entryValue.hasValue && (entry == null || historyValue!.hasValue);
    final reveal = loaded ? marks?.take(watched) ?? const {} : const <int>{};

    return Padding(
      padding: const EdgeInsets.only(bottom: _gap),
      child: Center(
        child: SizedBox(
          width: width,
          height: _rowHeight,
          child: Row(
            children: [
              SelectButton<String>(
                icon: LucideIcons.mic,
                tooltip: 'Озвучка',
                value: dubbing,
                options: dubbings,
                labelOf: (value) =>
                    '${shortDubbing(value)} · '
                    '${episodesLabel(catalog.episodeCount(value))}',
                onChanged: (value) =>
                    onChoose(catalog.withDubbing(current, value)),
              ),
              const SizedBox(width: 8),
              SelectButton<String>(
                icon: LucideIcons.monitorPlay,
                tooltip: 'Плеер',
                value: player,
                options: players,
                labelOf: shortPlayer,
                onChanged: (value) =>
                    onChoose(catalog.withPlayer(current, value)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _EpisodeStrip(
                  episodes: episodes,
                  watched: watched,
                  reveal: reveal,
                  playing: choice.episode,
                  onTap: (episode) => onChoose((
                    dubbing: dubbing,
                    player: player,
                    episode: episode,
                  )),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Один ряд серий; если все не влезают, листается стрелками и колесом.
class _EpisodeStrip extends StatefulWidget {
  const _EpisodeStrip({
    required this.episodes,
    required this.watched,
    required this.reveal,
    required this.playing,
    required this.onTap,
  });

  final List<int> episodes;
  final Set<int> watched;

  /// Только что отмеченные серии: их плитки играют анимацию.
  final Set<int> reveal;
  final int? playing;
  final ValueChanged<int> onTap;

  @override
  State<_EpisodeStrip> createState() => _EpisodeStripState();
}

class _EpisodeStripState extends State<_EpisodeStrip> {
  static const _tile = 48.0;
  static const _gap = 6.0;
  static const _arrow = 34.0;
  static const _wheelStep = 40.0;

  /// Первая видимая серия (индекс); null: встать на текущую.
  int? _start;
  double _wheel = 0;

  /// Серия, к которой встаёт ряд вместо текущей: только что отмеченная.
  int? _anchor;

  @override
  void initState() {
    super.initState();
    _showReveal();
  }

  @override
  void didUpdateWidget(_EpisodeStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing ||
        oldWidget.episodes.length != widget.episodes.length) {
      _start = null;
      _anchor = null;
    }
    _showReveal();
  }

  /// Ряд встаёт так, чтобы новая отметка была видна.
  void _showReveal() {
    if (widget.reveal.isEmpty) return;
    _anchor = widget.reveal.reduce(max);
    _start = null;
  }

  int _fit(double width) => max(0, ((width + _gap) / (_tile + _gap)).floor());

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final episodes = widget.episodes;
        final width = constraints.maxWidth;
        if (episodes.length <= _fit(width)) {
          return Row(
            children: [
              for (var i = 0; i < episodes.length; i++) ...[
                if (i > 0) const SizedBox(width: _gap),
                _tileFor(episodes[i], _tile),
              ],
            ],
          );
        }

        final room = width - 2 * (_arrow + _gap);
        final count = max(1, _fit(room));
        final last = episodes.length - count;
        // Пока серия неизвестна, ряд стоит на первой непросмотренной.
        var playing = episodes.indexOf(_anchor ?? widget.playing ?? -1);
        if (playing < 0) {
          playing = episodes.indexWhere((e) => !widget.watched.contains(e));
        }
        final start = (_start ?? (playing < 0 ? 0 : playing - 2))
            .clamp(0, last)
            .toInt();
        final tileWidth = max(
          _tile,
          ((room - _gap * (count - 1)) / count).floorToDouble(),
        );

        void move(int by) => setState(() {
          _anchor = null;
          _start = (start + by).clamp(0, last).toInt();
        });

        return Listener(
          onPointerSignal: (event) {
            if (event is! PointerScrollEvent) return;
            _wheel += event.scrollDelta.dy + event.scrollDelta.dx;
            final steps = (_wheel / _wheelStep).truncate();
            if (steps == 0) return;
            _wheel -= steps * _wheelStep;
            move(steps);
          },
          child: Row(
            children: [
              _Arrow(
                icon: LucideIcons.chevronLeft,
                tooltip: 'Предыдущие серии',
                onTap: start > 0 ? () => move(-count) : null,
              ),
              const SizedBox(width: _gap),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = start; i < start + count; i++)
                      _tileFor(episodes[i], tileWidth),
                  ],
                ),
              ),
              const SizedBox(width: _gap),
              _Arrow(
                icon: LucideIcons.chevronRight,
                tooltip: 'Следующие серии',
                onTap: start < last ? () => move(count) : null,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _tileFor(int episode, double width) {
    final reveal = (widget.reveal.toList()..sort()).indexOf(episode);
    return _EpisodeTile(
      key: ValueKey(episode),
      episode: episode,
      width: width,
      watched: widget.watched.contains(episode),
      playing: episode == widget.playing,
      reveal: reveal >= 0,
      revealDelay: MarkReveal.step * max(0, reveal),
      onTap: () => widget.onTap(episode),
    );
  }
}

/// Стрелка листания ряда серий.
class _Arrow extends StatelessWidget {
  const _Arrow({required this.icon, required this.tooltip, this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          hoverColor: AppColors.secondaryButtonHover,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(
              icon,
              size: 18,
              color: onTap != null
                  ? AppColors.navIdle
                  : AppColors.navIdle.withValues(alpha: 0.25),
            ),
          ),
        ),
      ),
    );
  }
}

/// Плитка серии. Только что отмеченная играет анимацию «записалось».
class _EpisodeTile extends StatefulWidget {
  const _EpisodeTile({
    super.key,
    required this.episode,
    required this.width,
    required this.watched,
    required this.playing,
    required this.onTap,
    this.reveal = false,
    this.revealDelay = Duration.zero,
  });

  final int episode;
  final double width;
  final bool watched;
  final bool playing;
  final VoidCallback onTap;

  /// Серия только что отмечена.
  final bool reveal;

  /// Задержка, когда отмечено несколько серий сразу.
  final Duration revealDelay;

  @override
  State<_EpisodeTile> createState() => _EpisodeTileState();
}

class _EpisodeTileState extends State<_EpisodeTile>
    with SingleTickerProviderStateMixin {
  late final _mark = AnimationController(
    vsync: this,
    duration: MarkReveal.duration,
  );
  final _sparks = OverlayPortalController();
  final _link = LayerLink();

  /// Анимация ждёт, пока строку станет видно.
  bool _pending = false;
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    _pending = widget.reveal;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _startIfVisible();
  }

  @override
  void didUpdateWidget(_EpisodeTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reveal && !oldWidget.reveal) _pending = true;
    _startIfVisible();
  }

  /// В скрытом разделе или свёрнутом окне анимация проиграла бы впустую.
  void _startIfVisible() {
    if (!_pending || !TickerMode.valuesOf(context).enabled) return;
    _pending = false;
    _delay?.cancel();
    if (widget.revealDelay == Duration.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _play());
    } else {
      _delay = Timer(widget.revealDelay, _play);
    }
  }

  void _play() {
    if (!mounted) return;
    _sparks.show();
    _mark.forward(from: 0).whenCompleteOrCancel(() {
      if (mounted) _sparks.hide();
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _mark.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _sparks,
      overlayChildBuilder: _buildSparks,
      child: CompositedTransformTarget(
        link: _link,
        child: AnimatedBuilder(animation: _mark, builder: _buildTile),
      ),
    );
  }

  Widget _buildTile(BuildContext context, Widget? _) {
    final t = _mark.value;
    final running = _mark.isAnimating;
    final fill = running ? MarkReveal.fill(t) : (widget.watched ? 1.0 : 0.0);
    final filled = widget.watched && fill >= 1;
    final textWhite = widget.watched && fill > 0.6;
    final radius = BorderRadius.circular(8);
    return Transform.scale(
      scale: running ? MarkReveal.scale(t) : 1,
      child: Container(
        width: widget.width,
        height: 34,
        decoration: BoxDecoration(
          color: filled ? AppColors.accent : AppColors.secondaryButton,
          borderRadius: radius,
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: widget.playing
              ? Border.all(color: AppColors.accentText, width: 2)
              : filled
              ? null
              : Border.all(color: AppColors.secondaryButtonBorder),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (running)
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: fill,
                  child: const ColoredBox(color: AppColors.accent),
                ),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: widget.onTap,
                  borderRadius: radius,
                  hoverColor: Colors.white.withValues(alpha: 0.06),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Opacity(
                        opacity: running ? MarkReveal.number(t) : 1,
                        child: Text(
                          '${widget.episode}',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: textWhite
                                ? Colors.white
                                : AppColors.secondaryButtonText,
                          ),
                        ),
                      ),
                      if (running && MarkReveal.checkShown(t))
                        Positioned.fill(
                          child: CustomPaint(
                            key: ValueKey('mark-check-${widget.episode}'),
                            painter: MarkCheckPainter(
                              progress: MarkReveal.checkDraw(t),
                              opacity: MarkReveal.checkOpacity(t),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Искры поверх соседних плиток.
  Widget _buildSparks(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: CompositedTransformFollower(
        link: _link,
        showWhenUnlinked: false,
        targetAnchor: Alignment.center,
        followerAnchor: Alignment.center,
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: _mark,
            builder: (context, _) => CustomPaint(
              size: MarkReveal.sparksSize,
              painter: MarkSparksPainter(
                progress: MarkReveal.sparks(_mark.value),
                seed: widget.episode,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
