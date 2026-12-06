import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_windows/webview_windows.dart';

import '../../app_section.dart';
import '../../core/theme/app_colors.dart';
import '../party/party_chip.dart';
import 'player_next.dart';
import 'player_session.dart';
import 'site_controls.dart';

/// Страница встроенного просмотра.
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key, required this.session});

  final PlayerSession session;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  late final PlayerSessionNotifier _sessions;
  Route<void>? _route;

  @override
  void initState() {
    super.initState();
    _sessions = ref.read(playerSessionProvider.notifier);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route ??= ModalRoute.of(context);
  }

  @override
  void dispose() {
    final session = widget.session;
    final route = _route;
    unawaited(Future.microtask(() => _sessions.pageClosed(session, route)));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final fullScreen = ref.watch(playerFullScreenProvider);
    final visible = ref.watch(appSectionProvider) == session.section;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final error = session.error;
        return Scaffold(
          body: Column(
            children: [
              if (!fullScreen) _topBar(session),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => Column(
                    children: [
                      if (!fullScreen && session.focus && session.native)
                        SiteControls(
                          animeId: session.animeId!,
                          catalog: session.catalog!,
                          choice: session.site.episode == null
                              ? (
                                  dubbing: session.site.dubbing,
                                  player: session.site.player,
                                  episode: session.episode,
                                )
                              : session.site,
                          onChoose: session.choose,
                          width: _videoWidth(constraints),
                          marks: session.shownMarks,
                        ),
                      Expanded(
                        child: _body(session, error, visible, fullScreen),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Ширина видео в рамке 16:9 под строкой выбора серии.
  double _videoWidth(BoxConstraints constraints) {
    const padding = 16.0;
    final height = constraints.maxHeight - SiteControls.height - padding;
    return min(constraints.maxWidth - padding * 2, height * 16 / 9);
  }

  Widget _body(
    PlayerSession session,
    String? error,
    bool visible,
    bool fullScreen,
  ) {
    return error != null
        ? Center(
            child: Text(
              'Встроенный просмотр недоступен: $error',
              style: const TextStyle(color: AppColors.muted),
            ),
          )
        : session.ready && visible
        ? LayoutBuilder(
            builder: (context, constraints) =>
                _view(session, constraints, framed: !fullScreen),
          )
        : const Center(child: CircularProgressIndicator());
  }

  /// Сайт с отступами и скруглением; «только плеер» в пропорциях 16:9.
  Widget _view(
    PlayerSession session,
    BoxConstraints constraints, {
    required bool framed,
  }) {
    final padding = framed ? 16.0 : 0.0;
    var width = constraints.maxWidth - padding * 2;
    var height = constraints.maxHeight - padding;
    if (framed && session.focus && session.native) {
      if (width / height > 16 / 9) {
        width = height * 16 / 9;
      } else {
        height = width * 9 / 16;
      }
    }
    session.viewWidth = width;
    return Padding(
      padding: EdgeInsets.fromLTRB(padding, 0, padding, padding),
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: width,
          height: height,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(framed ? 12 : 0),
            child: Stack(
              children: [
                MouseRegion(
                  opaque: false,
                  onExit: (_) => session.pointerLeft(),
                  child: Listener(
                    onPointerHover: (_) => session.pointerMoved(),
                    onPointerMove: (_) => session.pointerMoved(),
                    onPointerDown: (_) => session.pointerMoved(),
                    child: Webview(session.controller),
                  ),
                ),
                if (session.showNext && !session.cover)
                  Positioned(
                    right: 24,
                    bottom: 72,
                    child: PlayerNextCard(session: session),
                  ),
                if (session.cover && session.focus)
                  const Positioned.fill(
                    child: ColoredBox(
                      color: AppColors.background,
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  )
                else if (session.stalled && session.focus)
                  Positioned.fill(
                    child: PlayerStalled(onReload: session.reload),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar(PlayerSession session) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Row(
        children: [
          TextButton.icon(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(LucideIcons.arrowLeft, size: 18),
            label: const Text('Назад'),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              session.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const PartyChip(),
          IconButton(
            tooltip: session.focus ? 'Вся страница' : 'Только плеер',
            onPressed: session.ready ? session.toggleFocus : null,
            icon: Icon(
              session.focus
                  ? LucideIcons.layoutTemplate
                  : LucideIcons.monitorPlay,
              size: 18,
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Обновить',
            onPressed: session.ready ? session.reload : null,
            icon: const Icon(LucideIcons.refreshCw, size: 18),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Открыть в браузере',
            onPressed: () => launchUrl(
              Uri.parse(session.url ?? session.uri.toString()),
              mode: LaunchMode.externalApplication,
            ),
            icon: const Icon(LucideIcons.externalLink, size: 18),
          ),
        ],
      ),
    );
  }
}

/// Вместо всей страницы сайта, если плеер долго не появляется. Пропадает
/// сам, как только плеер загрузится.
class PlayerStalled extends StatelessWidget {
  const PlayerStalled({super.key, required this.onReload});

  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    // Крутилка на том же месте, что и у заглушки загрузки.
    return ColoredBox(
      color: AppColors.background,
      child: Stack(
        children: [
          const Center(child: CircularProgressIndicator()),
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 150),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Плеер долго загружается',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: onReload,
                    icon: const Icon(LucideIcons.refreshCw, size: 16),
                    label: const Text('Обновить'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
