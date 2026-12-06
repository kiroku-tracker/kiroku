import 'package:flutter_test/flutter_test.dart';
import 'package:kiroku/features/player/shown_marks.dart';

void main() {
  test('первый показ только запоминает отметки', () {
    final marks = ShownMarks();
    expect(marks.take({1, 2, 3}), isEmpty);
    expect(marks.take({1, 2, 3}), isEmpty);
  });

  test('новая отметка показывается один раз', () {
    final marks = ShownMarks()..take({1, 2});
    expect(marks.take({1, 2, 3, 4}), {3, 4});
    expect(marks.take({1, 2, 3, 4}), isEmpty);
  });

  test('снятая отметка не показывается, повторная показывается', () {
    final marks = ShownMarks()..take({1, 2, 3});
    expect(marks.take({1, 2}), isEmpty);
    expect(marks.take({1, 2, 3}), {3});
  });
}
