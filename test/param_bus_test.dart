import 'package:filter_calculator/data/param_bus.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('update записывает значение и уведомляет', () {
    final bus = ParamBus();
    var notified = 0;
    bus.addListener(() => notified++);
    bus.update('height', 600, Object());
    expect(bus.get('height'), 600);
    expect(notified, 1);
  });

  test('повторное значение не уведомляет повторно', () {
    final bus = ParamBus();
    bus.update('height', 600, Object());
    var notified = 0;
    bus.addListener(() => notified++);
    bus.update('height', 600, Object());
    expect(notified, 0);
  });

  test('updateAll заменяет все значения (открытие из истории)', () {
    final bus = ParamBus();
    bus.update('height', 600, Object());
    bus.updateAll({'height': 1000, 'dOutTop': 338}, Object());
    expect(bus.get('height'), 1000);
    expect(bus.get('dOutTop'), 338);
    expect(bus.snapshot, hasLength(2));
  });

  test('lastSource фиксирует источник изменения', () {
    final bus = ParamBus();
    final src = Object();
    bus.update('flow', 800, src);
    expect(bus.lastSource, same(src));
  });
}
