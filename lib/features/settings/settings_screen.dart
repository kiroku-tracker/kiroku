import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/toast.dart';
import '../../core/widgets/page_header.dart';
import '../../core/widgets/panel.dart';
import '../../core/widgets/select_button.dart';
import '../../core/widgets/setting_rows.dart';
import '../../data/database/settings_repository.dart';
import '../../data/providers.dart';
import '../../system/autostart.dart';
import '../../system/discord_presence.dart';
import '../../system/updates.dart';
import '../autotrack/auto_marker.dart';
import '../import/import_sources.dart';
import '../party/party_address.dart';
import '../updates/update_dialog.dart';
import '../welcome/welcome_dialog.dart';
import 'data_transfer.dart';
import 'feedback_links.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool? _autostart;
  bool _checkingUpdates = false;

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        _autostart = Autostart.isEnabled();
      } catch (_) {
        _autostart = null;
      }
    }
  }

  void _setAutostart(bool value) {
    try {
      Autostart.setEnabled(value);
      setState(() => _autostart = value);
    } catch (error) {
      ref
          .read(toastProvider.notifier)
          .show('Не удалось изменить автозапуск: $error');
    }
  }

  Future<void> _checkUpdatesNow() async {
    setState(() => _checkingUpdates = true);
    final toast = ref.read(toastProvider.notifier);
    try {
      final releases = await ref.read(updatesProvider.notifier).check();
      if (!mounted) return;
      if (releases.isEmpty) {
        toast.show('Установлена последняя версия');
      } else {
        await showUpdateDialog(context, releases);
      }
    } on Object catch (error) {
      toast.show('Не удалось проверить обновления: $error');
    } finally {
      if (mounted) setState(() => _checkingUpdates = false);
    }
  }

  /// Включает или выключает проверку обновлений.
  Future<void> _setCheckUpdates(bool value) async {
    if (!value) {
      final confirmed = await confirmAction(
        context,
        title: 'Не проверять обновления?',
        message:
            'Kiroku не сообщит о новых версиях, в том числе с '
            'исправлениями ошибок. Проверить можно будет только вручную, '
            'кнопкой «Проверить сейчас».',
        confirmLabel: 'Не проверять',
      );
      if (!confirmed) return;
    }
    await ref
        .read(appPrefsProvider.notifier)
        .change((prefs) => prefs.copyWith(checkUpdates: value));
    await ref.read(updatesProvider.notifier).checkIfEnabled();
  }

  @override
  Widget build(BuildContext context) {
    final version = ref.watch(appVersionProvider).value;
    final prefs = ref.watch(appPrefsProvider).value ?? const AppPrefs();
    void change(AppPrefs Function(AppPrefs) edit) =>
        ref.read(appPrefsProvider.notifier).change(edit);

    return SingleChildScrollView(
      padding: pagePadding(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageHeader(
            title: 'Настройки',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton.icon(
                  onPressed: () => showWelcome(context),
                  icon: const Icon(LucideIcons.sparkles, size: 16),
                  label: const Text('Знакомство с Kiroku'),
                ),
                if (version != null) ...[
                  const SizedBox(width: 12),
                  Text(
                    'Версия $version',
                    style: TextStyle(
                      color: AppColors.muted.withValues(alpha: 0.6),
                      fontSize: 13,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Panel(
            title: 'Автоотметка серий',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SettingRow(
                  title: 'Отмечать досмотренные серии',
                  text:
                      'Плеер Kiroku и браузеры Chrome, Edge, Яндекс, Opera, '
                      'Vivaldi',
                  value: prefs.autoMark,
                  onChanged: (value) =>
                      change((prefs) => prefs.copyWith(autoMark: value)),
                ),
                SettingRow(
                  title: 'Добавлять тайтл в «Смотрю»',
                  text: 'Когда начат просмотр тайтла не из библиотеки',
                  value: prefs.autoAdd,
                  enabled: prefs.autoMark,
                  sub: true,
                  onChanged: (value) =>
                      change((prefs) => prefs.copyWith(autoAdd: value)),
                ),
                ChoiceRow(
                  title: 'Отмечать после',
                  enabled: prefs.autoMark,
                  sub: true,
                  control: SelectButton<int>(
                    icon: LucideIcons.gauge,
                    tooltip: 'Отмечать после',
                    value: prefs.autoMarkThreshold,
                    options: const [70, 75, 80, 85, 90, 95],
                    labelOf: (value) => '$value% серии',
                    onChanged: (value) => change(
                      (prefs) => prefs.copyWith(autoMarkThreshold: value),
                    ),
                  ),
                ),
                if (prefs.autoMark) ...[
                  const SizedBox(height: 6),
                  _NowPlayingLine(threshold: prefs.autoMarkThreshold),
                  const SettingNote(
                    'Нераспознанную серию Kiroku предложит отметить в '
                    'уведомлении',
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          Panel(
            title: 'Библиотека',
            child: Column(
              children: [
                SettingRow(
                  title: 'Блок «Продолжить просмотр»',
                  text: 'Над вкладками библиотеки',
                  value: prefs.showContinue,
                  onChanged: (value) =>
                      change((prefs) => prefs.copyWith(showContinue: value)),
                ),
                SettingRow(
                  title: 'Предлагать следующий сезон',
                  text: 'После досмотра части франшизы',
                  value: prefs.suggestNext,
                  enabled: prefs.showContinue,
                  sub: true,
                  onChanged: (value) =>
                      change((prefs) => prefs.copyWith(suggestNext: value)),
                ),
                SettingRow(
                  title: 'Постеры в полном размере',
                  text: 'Чётче, но первая загрузка дольше',
                  value: prefs.posterOriginals,
                  onChanged: (value) =>
                      change((prefs) => prefs.copyWith(posterOriginals: value)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Panel(
            title: 'Просмотр',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SettingRow(
                  title: 'Встроенный плеер',
                  text: 'Серии открываются в Kiroku, а не в браузере',
                  value: prefs.watchInApp,
                  onChanged: (value) =>
                      change((prefs) => prefs.copyWith(watchInApp: value)),
                ),
                SettingRow(
                  title: 'Скрывать спойлеры',
                  text: 'Кадры серии скрыты до её запуска',
                  value: prefs.hideSpoilers,
                  onChanged: (value) =>
                      change((prefs) => prefs.copyWith(hideSpoilers: value)),
                ),
                ChoiceRow(
                  title: 'Сайт для просмотра',
                  text: 'Тайтл со своей ссылкой открывается по ней',
                  control: SelectButton<String>(
                    icon: LucideIcons.globe,
                    tooltip: 'Сайт для просмотра',
                    value: 'YummyAnime',
                    options: const ['YummyAnime'],
                    labelOf: (site) => site,
                    onChanged: (_) {},
                  ),
                ),
                ChoiceRow(
                  title: 'Дизайн YummyAnime',
                  control: SelectButton<YummyHost>(
                    icon: LucideIcons.layoutTemplate,
                    tooltip: 'Дизайн YummyAnime',
                    value: prefs.effectiveYummyHost,
                    options: YummyHost.values,
                    labelOf: (host) => host.label,
                    onChanged: (host) =>
                        change((prefs) => prefs.copyWith(yummyHost: host)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Panel(
            title: 'Совместный просмотр',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ChoiceRow(
                  title: 'Сеть',
                  text: prefs.partyNetwork == PartyNetwork.vpn
                      ? partyVpns
                      : 'Адрес, который видят гости',
                  control: SelectButton<PartyNetwork>(
                    icon: LucideIcons.network,
                    tooltip: 'Сеть',
                    value: prefs.partyNetwork,
                    options: PartyNetwork.values,
                    labelOf: (network) => network.label,
                    onChanged: (network) => change(
                      (prefs) => prefs.copyWith(partyNetwork: network),
                    ),
                  ),
                ),
                ChoiceRow(
                  title: 'Адрес комнаты',
                  text: 'Порт можно не писать, по умолчанию $partyPort',
                  enabled: prefs.partyNetwork == PartyNetwork.custom,
                  sub: true,
                  control: _PrefField(
                    value: prefs.partyAddress,
                    hint: '100.64.0.5:$partyPort',
                    onSave: (value) =>
                        change((prefs) => prefs.copyWith(partyAddress: value)),
                  ),
                ),
                const SettingSection('Гости могут'),
                for (final (right, title) in const [
                  (PartyRight.pause, 'Ставить паузу и менять скорость'),
                  (PartyRight.seek, 'Перематывать'),
                  (PartyRight.episode, 'Выбирать серию и озвучку'),
                ])
                  SettingRow(
                    title: title,
                    value: prefs.partyGuestRights.contains(right),
                    onChanged: (value) => change(
                      (prefs) => prefs.copyWith(
                        partyGuestRights: {
                          for (final other in prefs.partyGuestRights)
                            if (other != right) other,
                          if (value) right,
                        },
                      ),
                    ),
                  ),
                const SettingNote('Права отдельного гостя меняются в комнате'),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Panel(
            title: 'Discord',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SettingRow(
                  title: 'Показывать просмотр в статусе',
                  text: 'Тайтл и серия, пока идёт видео',
                  value: prefs.discord,
                  onChanged: (value) =>
                      change((prefs) => prefs.copyWith(discord: value)),
                ),
                for (final site in discordSites)
                  SettingRow(
                    title: site,
                    value: !prefs.discordSitesOff.contains(site),
                    enabled: prefs.discord,
                    sub: true,
                    onChanged: (value) => change(
                      (prefs) => prefs.copyWith(
                        discordSitesOff: value
                            ? (prefs.discordSitesOff.toSet()..remove(site))
                            : {...prefs.discordSitesOff, site},
                      ),
                    ),
                  ),
                if (prefs.discord)
                  const SettingNote(
                    'Скрыть тайтл, франшизу или группу: меню «…» на их '
                    'странице',
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Panel(title: 'Импорт', child: ImportSources()),
          const SizedBox(height: 18),
          Panel(
            title: 'Данные',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ChoiceRow(
                  title: 'Резервные копии',
                  text: 'Создаются раз в день при запуске',
                  control: OutlinedButton.icon(
                    onPressed: () => showBackupsDialog(context),
                    icon: const Icon(LucideIcons.archiveRestore),
                    label: const Text('Копии…'),
                  ),
                ),
                ChoiceRow(
                  title: 'Перенос данных',
                  text:
                      'Библиотека, история и настройки одним файлом. '
                      'Загрузка заменяет текущие данные',
                  control: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => exportData(ref),
                        icon: const Icon(LucideIcons.fileDown),
                        label: const Text('Сохранить…'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () => importData(context, ref),
                        icon: const Icon(LucideIcons.fileUp),
                        label: const Text('Загрузить…'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Panel(
            title: 'Запуск и трей',
            child: Column(
              children: [
                if (_autostart != null)
                  SettingRow(
                    title: 'Запускать вместе с Windows',
                    text: 'Сразу в трее, без окна',
                    value: _autostart!,
                    onChanged: _setAutostart,
                  ),
                SettingRow(
                  title: 'Сворачивать в трей при закрытии',
                  text: 'Выход через значок в трее',
                  value: prefs.closeToTray,
                  onChanged: (value) =>
                      change((prefs) => prefs.copyWith(closeToTray: value)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Panel(
            title: 'Обновления',
            trailing: OutlinedButton.icon(
              onPressed: _checkingUpdates ? null : _checkUpdatesNow,
              icon: _checkingUpdates
                  ? const SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(LucideIcons.refreshCw),
              label: const Text('Проверить сейчас'),
            ),
            child: SettingRow(
              title: 'Проверять обновления',
              text: 'О новой версии сообщит кнопка в боковом меню',
              value: prefs.checkUpdates,
              onChanged: _setCheckUpdates,
            ),
          ),
          const SizedBox(height: 18),
          Panel(
            title: 'Обратная связь',
            child: Column(
              children: [
                ChoiceRow(
                  title: 'Ошибка в программе',
                  text: 'Форма на GitHub, нужен аккаунт',
                  control: OutlinedButton.icon(
                    onPressed: () => launchUrl(
                      bugReportUri(version),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(LucideIcons.bug),
                    label: const Text('Сообщить…'),
                  ),
                ),
                ChoiceRow(
                  title: 'Идея или пожелание',
                  control: OutlinedButton.icon(
                    onPressed: () => launchUrl(
                      ideaUri(),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(LucideIcons.lightbulb),
                    label: const Text('Предложить…'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Поле настройки, сохраняется по Enter или при уходе из поля.
class _PrefField extends StatefulWidget {
  const _PrefField({
    required this.value,
    required this.hint,
    required this.onSave,
  });

  final String value;
  final String hint;
  final ValueChanged<String> onSave;

  @override
  State<_PrefField> createState() => _PrefFieldState();
}

class _PrefFieldState extends State<_PrefField> {
  late final _controller = TextEditingController(text: widget.value);
  final _focus = FocusNode();

  @override
  void didUpdateWidget(_PrefField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && !_focus.hasFocus) {
      _controller.text = widget.value;
    }
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _save() {
    final value = _controller.text.trim();
    if (value != widget.value) widget.onSave(value);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 220,
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        decoration: InputDecoration(hintText: widget.hint, isDense: true),
        onSubmitted: (_) => _save(),
      ),
    );
  }
}

/// Что сейчас играет.
class _NowPlayingLine extends ConsumerWidget {
  const _NowPlayingLine({required this.threshold});

  final int threshold;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowPlayingProvider);
    final String text;
    if (now == null) {
      text = 'Сейчас на YummyAnime ничего не играет';
    } else {
      final percent = (now.ratio * 100).floor();
      text = [
        'Сейчас: «${now.title}»',
        now.episode == null ? 'серия не определена' : 'серия ${now.episode}',
        '$percent%${now.playing ? '' : ', пауза'}',
        percent >= threshold ? 'досмотрена' : 'отметится на $threshold%',
      ].join(' · ');
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.panelBorder),
      ),
      child: Row(
        children: [
          Icon(
            now == null ? LucideIcons.monitorPause : LucideIcons.monitorPlay,
            size: 16,
            color: now == null ? AppColors.muted : AppColors.accentText,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: now == null ? AppColors.muted : AppColors.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
