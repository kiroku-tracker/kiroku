import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'app_section.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/toast.dart';
import 'core/widgets/app_menu_anchor.dart';
import 'data/providers.dart';
import 'features/calendar/calendar_screen.dart';
import 'features/discover/discover_screen.dart';
import 'features/journal/journal_screen.dart';
import 'features/library/library_screen.dart';
import 'features/party/party_controller.dart';
import 'features/party/party_screen.dart';
import 'features/player/player_pip.dart';
import 'features/player/player_session.dart';
import 'features/search/search_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/updates/update_dialog.dart';
import 'features/welcome/welcome_dialog.dart';
import 'features/welcome/welcome_state.dart';
import 'system/backups.dart';
import 'system/desktop.dart';
import 'system/updates.dart';

class KirokuApp extends StatelessWidget {
  const KirokuApp({super.key, this.desktop = false});

  final bool desktop;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kiroku',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: AppShell(desktop: desktop),
    );
  }
}

/// Главное окно: боковое меню и открытый раздел.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, this.desktop = false});

  final bool desktop;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  @override
  void initState() {
    super.initState();
    if (widget.desktop) {
      ref.read(desktopControllerProvider).start();
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final welcome = await ref.read(welcomeProvider.future);
        if (welcome.seen.isEmpty && mounted) await showWelcome(context);
      });
    }
    if (Backups.restoredAtStart) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => ref
            .read(toastProvider.notifier)
            .show('Данные восстановлены из копии'),
      );
    }
  }

  static const _sectionRoots = {
    AppSection.library: LibraryScreen(),
    AppSection.party: PartyScreen(),
    AppSection.calendar: CalendarScreen(),
    AppSection.journal: JournalScreen(),
    AppSection.search: SearchScreen(),
    AppSection.discover: DiscoverScreen(),
    AppSection.settings: SettingsScreen(),
  };

  @override
  Widget build(BuildContext context) {
    final section = ref.watch(appSectionProvider);
    void back() {
      if (ref.read(playerSessionProvider)?.exitFullScreen() ?? false) return;
      sectionNavigatorKeys[section]?.currentState?.maybePop();
    }

    void open(AppSection section) =>
        ref.read(appSectionProvider.notifier).open(section);
    return Scaffold(
      body: TickerMode(
        enabled: ref.watch(windowShownProvider),
        child: ToastHost(child: _shortcuts(back, open)),
      ),
    );
  }

  /// Обработка Esc: закрыть меню, убрать курсор из поля или вернуться назад.
  static void _escape(VoidCallback back) {
    final focus = FocusManager.instance.primaryFocus;
    if (OpenMenus.any) {
      OpenMenus.closeAll();
    } else if (focus?.context?.findAncestorWidgetOfExactType<EditableText>() !=
        null) {
      focus!.unfocus();
    } else {
      back();
    }
  }

  /// Горячие клавиши всего окна.
  Widget _shortcuts(VoidCallback back, void Function(AppSection section) open) {
    final section = ref.watch(appSectionProvider);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => _escape(back),
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          open(AppSection.search);
          ref.read(searchFocusProvider.notifier).request();
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): back,
        for (final (index, section) in _numbered.indexed)
          SingleActivator(_digits[index], control: true): () => open(section),
        const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
            open(AppSection.settings),
      },
      child: Focus(
        autofocus: true,
        child: Listener(
          onPointerDown: (event) {
            if (event.buttons & kBackMouseButton != 0) back();
          },
          child: Row(
            children: [
              if (!ref.watch(playerFullScreenProvider)) ...[
                const _Sidebar(),
                const VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: AppColors.divider,
                ),
              ],
              Expanded(
                child: Stack(
                  children: [
                    IndexedStack(
                      index: section.index,
                      children: [
                        // Анимации только в открытом разделе: значок
                        // «загружаю ещё» в скрытом поиске крутился
                        // бесконечно и рисовал 60 кадров в секунду.
                        for (final entry in _sectionRoots.entries)
                          TickerMode(
                            enabled: entry.key == section,
                            child: _SectionNavigator(
                              navigatorKey: sectionNavigatorKeys[entry.key]!,
                              root: entry.value,
                            ),
                          ),
                      ],
                    ),
                    const Positioned.fill(child: PlayerPip()),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const _numbered = [
    AppSection.library,
    AppSection.search,
    AppSection.discover,
    AppSection.party,
    AppSection.calendar,
    AppSection.journal,
  ];
  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
  ];
}

class _SectionNavigator extends StatelessWidget {
  const _SectionNavigator({required this.navigatorKey, required this.root});

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget root;

  @override
  Widget build(BuildContext context) {
    return Navigator(
      key: navigatorKey,
      onGenerateRoute: (_) =>
          PageRouteBuilder<void>(pageBuilder: (_, _, _) => root),
    );
  }
}

/// Боковое меню с разделами.
class _Sidebar extends ConsumerWidget {
  const _Sidebar();

  static const _top = [
    (AppSection.library, LucideIcons.library, 'Библиотека'),
    (AppSection.search, LucideIcons.search, 'Поиск'),
    (AppSection.discover, LucideIcons.compass, 'Что посмотреть'),
    (AppSection.party, LucideIcons.users, 'Совместный просмотр · бета'),
    (AppSection.calendar, LucideIcons.calendarDays, 'Календарь'),
    (AppSection.journal, LucideIcons.history, 'Журнал отметок'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(appSectionProvider);
    void open(AppSection section) =>
        ref.read(appSectionProvider.notifier).open(section);
    final party = ref.watch(partyProvider);
    final session = ref.watch(playerSessionProvider);
    final partyTarget = party.target;
    final partyWaits =
        party.role == PartyRole.guest &&
        partyTarget != null &&
        '${session?.uri}' != partyTarget.uri;

    return Container(
      width: 60,
      color: AppColors.sidebar,
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        children: [
          for (final (section, icon, label) in _top)
            _SidebarItem(
              icon: icon,
              label: label,
              active: section == current,
              dot: section == AppSection.party && partyWaits,
              onTap: () => open(section),
            ),
          const Spacer(),
          const _WelcomeNews(),
          const _UpdateButton(),
          _SidebarItem(
            icon: LucideIcons.settings,
            label: 'Настройки',
            active: current == AppSection.settings,
            onTap: () => open(AppSection.settings),
          ),
        ],
      ),
    );
  }
}

/// Значок знакомства: продолжить его или открыть шаги, которые появились
/// после прошлого раза.
class _WelcomeNews extends ConsumerWidget {
  const _WelcomeNews();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(welcomeProvider).value;
    final owned = ref.watch(libraryItemsProvider).value?.length ?? 0;
    if (progress == null || progress.seen.isEmpty) {
      return const SizedBox.shrink();
    }
    final fresh = newWelcomeSteps(progress.seen);
    if (fresh.isNotEmpty) {
      return _SidebarItem(
        icon: LucideIcons.sparkles,
        label: 'Новое в Kiroku: ${fresh.length}',
        active: false,
        dot: true,
        onTap: () => showWelcome(context, onlyNew: true),
      );
    }
    if (!welcomeUnfinished(progress, owned: owned)) {
      return const SizedBox.shrink();
    }
    return _SidebarItem(
      icon: LucideIcons.listChecks,
      label: 'Продолжить знакомство с Kiroku',
      active: false,
      dot: true,
      onTap: () => showWelcome(context),
    );
  }
}

/// Кнопка обновления над настройками.
class _UpdateButton extends ConsumerWidget {
  const _UpdateButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final releases = ref.watch(updatesProvider);
    if (releases.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Tooltip(
        message: 'Обновить до ${releases.first.version}',
        positionDelegate: _besideIcon,
        child: IconButton(
          onPressed: () => showUpdateDialog(context, releases),
          style: ButtonStyle(
            fixedSize: const WidgetStatePropertyAll(Size.square(32)),
            minimumSize: const WidgetStatePropertyAll(Size.square(32)),
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            shape: const WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(11)),
              ),
            ),
            side: WidgetStatePropertyAll(
              BorderSide(color: AppColors.update.withValues(alpha: 0.4)),
            ),
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) => AppColors.update.withValues(
                alpha: states.contains(WidgetState.hovered) ? 0.2 : 0.1,
              ),
            ),
            foregroundColor: const WidgetStatePropertyAll(AppColors.updateText),
          ),
          icon: const Icon(LucideIcons.arrowUp, size: 16),
        ),
      ),
    );
  }
}

/// Положение подсказки справа от иконки.
Offset _besideIcon(TooltipPositionContext context) => Offset(
  context.target.dx + context.targetSize.width / 2 + 10,
  context.target.dy - context.tooltipSize.height / 2,
);

class _SidebarItem extends StatefulWidget {
  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.dot = false,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  /// Точка на иконке: в разделе есть что-то новое.
  final bool dot;

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = widget.active || _hovered;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Tooltip(
        message: widget.label,
        positionDelegate: _besideIcon,
        child: Semantics(
          button: true,
          selected: widget.active,
          label: widget.label,
          child: Material(
            color: highlighted ? AppColors.navActive : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            child: InkWell(
              onTap: widget.onTap,
              onHover: (value) => setState(() => _hovered = value),
              borderRadius: BorderRadius.circular(9),
              hoverColor: Colors.transparent,
              highlightColor: Colors.transparent,
              child: SizedBox.square(
                dimension: 42,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      widget.icon,
                      size: 20,
                      color: highlighted ? Colors.white : AppColors.navIdle,
                    ),
                    if (widget.dot)
                      const Positioned(
                        top: 9,
                        right: 8,
                        child: SizedBox.square(
                          dimension: 8,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: AppColors.accentText,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
