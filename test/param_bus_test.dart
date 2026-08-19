import 'package:filter_calculator/data/param_bus.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('update записывает значение и уведомляет', () {
    final bus = ParamBus();
    var notified = 0;
    bus.addListener(() => notified++);
    bus.update('flow', 600, Object());
    expect(bus.get('flow'), 600);
    expect(notified, 1);
  });

  test('повторное значение не уведомляет повторно', () {
    final bus = ParamBus();
    bus.update('flow', 600, Object());
    var notified = 0;
    bus.addListener(() => notified++);
    bus.update('flow', 600, Object());
    expect(notified, 0);
  });

  test('updateAll заменяет условия задачи (открытие из истории)', () {
    final bus = ParamBus();
    bus.update('flow', 600, Object());
    bus.updateAll({'flow': 1000, 'kEff': 0.9}, Object());
    expect(bus.get('flow'), 1000);
    expect(bus.get('kEff'), 0.9);
    expect(bus.snapshot, hasLength(2));
  });

  test('lastSource фиксирует источник изменения', () {
    final bus = ParamBus();
    final src = Object();
    bus.update('flow', 800, src);
    expect(bus.lastSource, same(src));
  });

  // #28: шина синхронизирует только условия задачи; размерные поля
  // (height, β, targetArea, диаметры) между вкладками не ходят —
  // цилиндр и конус разные изделия.
  group('разделение «условия»/«локальные» (#28)', () {
    test('размерные ключи НЕ синхронизируются', () {
      final bus = ParamBus();
      var notified = 0;
      bus.addListener(() => notified++);
      for (final local in [
        'height', 'beta', 'targetArea',
        'dOut', 'dIn', 'dOutTop', 'dOutBottom', 'dInBottom',
      ]) {
        bus.update(local, 600, Object());
        expect(bus.get(local), isNull, reason: local);
      }
      expect(notified, 0);
    });

    test('условия задачи синхронизируются', () {
      final bus = ParamBus();
      for (final shared in [
        'thickness', 'capsHeight', 'kEff', 'gap', 'flow',
        'dpAllowed', 'gasTemperature',
      ]) {
        bus.update(shared, 1.5, Object());
        expect(bus.getNum(shared), 1.5, reason: shared);
      }
      bus.update('material', 'М704', Object());
      bus.update('dustType', 'Порошковая окраска', Object());
      bus.update('aggressive', true, Object());
      expect(bus.get('material'), 'М704');
      expect(bus.get('dustType'), 'Порошковая окраска');
      expect(bus.get('aggressive'), true);
    });

    test('updateAll из истории пропускает только условия', () {
      final bus = ParamBus();
      bus.updateAll({'height': 1000, 'flow': 800, 'dOut': 350}, Object());
      expect(bus.get('height'), isNull); // локальный — не в шине
      expect(bus.get('dOut'), isNull);
      expect(bus.getNum('flow'), 800); // условие — в шине
    });
  });
}
