import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiroku/system/desktop.dart';

final _controller = Provider<DesktopController>(DesktopController.new);

void main() {
  test('развёрнутое окно после сворачивания снова считается видимым', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final desktop = container.read(_controller);

    desktop.onWindowEvent('minimize');
    expect(container.read(windowShownProvider), isFalse);

    // Развёрнутое окно Windows возвращает событием «развёрнуто».
    desktop.onWindowEvent('maximize');
    expect(container.read(windowShownProvider), isTrue);
  });
}
