/// Отметки серий, которые строка серий плеера уже показала.
///
/// Живёт в сессии просмотра: строка серий в полном экране убирается
/// и своё состояние теряет.
class ShownMarks {
  Set<int>? _shown;

  /// Серии, отмеченные с прошлого раза. В первый раз только запоминает:
  /// старые отметки новыми не считаются.
  Set<int> take(Set<int> watched) {
    final shown = _shown;
    _shown = {...watched};
    return shown == null ? const {} : watched.difference(shown);
  }
}
