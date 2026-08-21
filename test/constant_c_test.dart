import 'dart:io';

import 'package:filter_calculator/data/settings_store.dart';
import 'package:filter_calculator/engine/c_calibrator.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter_test/flutter_test.dart';

/// Тесты константы конструкции C и калибратора (#26).
void main() {
  const eps = 1e-9;

  group('калибратор', () {
    test('эталон задания: A=10, Q=600, P=215, ΔP_изм=148', () {
      final r = calibrateConstructionC(
          area: 10, flow: 600, permeability: 215, dpMeasured: 148);
      expect(r.error, isNull);
      expect(r.velocity, closeTo(1.0, eps));
      expect(r.mediaDrop, closeTo(15.503875968992247, eps));
      expect(r.c, closeTo(132.49612403100775, eps));
    });

    test('ΔP_изм ≤ ΔP_полотна → сообщение, результат не сохранить', () {
      // Граница: ΔP_изм == ΔP_полотна (15.503875968992249 в IEEE double).
      final equal = calibrateConstructionC(
          area: 10,
          flow: 600,
          permeability: 215,
          dpMeasured: 15.503875968992249);
      expect(equal.c, isNull);
      expect(equal.error, kCalibrateCLowMeasurementError);
      // Шаги расчёта показываются и при отказе.
      expect(equal.velocity, closeTo(1.0, eps));
      expect(equal.mediaDrop, isNotNull);

      final below = calibrateConstructionC(
          area: 10, flow: 600, permeability: 215, dpMeasured: 15);
      expect(below.c, isNull);
      expect(below.error, kCalibrateCLowMeasurementError);
    });

    test('некорректный ввод → понятное сообщение, не отрицательное C', () {
      expect(calibrateConstructionC(area: 0, flow: 600, permeability: 215, dpMeasured: 148).c, isNull);
      expect(calibrateConstructionC(area: -5, flow: 600, permeability: 215, dpMeasured: 148).c, isNull);
      expect(calibrateConstructionC(area: 10, flow: 0, permeability: 215, dpMeasured: 148).c, isNull);
      expect(calibrateConstructionC(area: 10, flow: 600, permeability: 0, dpMeasured: 148).c, isNull);
      expect(
          calibrateConstructionC(area: 0, flow: 600, permeability: 215, dpMeasured: 148)
              .error,
          isNotNull);
    });
  });

  group('настройка C', () {
    Directory tempDir() => Directory.systemTemp.createTempSync('settings_test_');
    AppSettings makeSettings(Directory dir) => AppSettings(
        fileLoader: () async => File('${dir.path}/settings.json'));

    test('по умолчанию 135 (Excel Материалы!D26)', () async {
      final s = makeSettings(tempDir());
      await s.load();
      expect(s.constructionC, kDefaultConstructionC);
      expect(s.constructionC, 135);
    });

    test('валидация 50 ≤ C ≤ 400, границы включительно', () async {
      final s = makeSettings(tempDir());
      await s.load();
      await s.setConstructionC(50);
      expect(s.constructionC, 50);
      await s.setConstructionC(400);
      expect(s.constructionC, 400);
      expect(() => s.setConstructionC(49.9), throwsArgumentError);
      expect(() => s.setConstructionC(400.1), throwsArgumentError);
      expect(() => s.setConstructionC(0), throwsArgumentError);
      // Невалидное значение не сохраняется.
      expect(s.constructionC, 400);
    });

    test('переживает перезапуск (JSON в документах)', () async {
      final dir = tempDir();
      final s = makeSettings(dir);
      await s.load();
      await s.setConstructionC(132.49612403100775);

      final s2 = makeSettings(dir);
      await s2.load();
      expect(s2.constructionC, closeTo(132.49612403100775, eps));
    });

    test('заложена возможность двух значений по типу изделия', () async {
      final dir = tempDir();
      final s = makeSettings(dir);
      await s.load();
      // По умолчанию — одно значение для всех типов.
      expect(s.cFor(FilterShape.cylinder), 135);
      expect(s.cFor(FilterShape.cone), 135);

      await s.setConstructionCFor(FilterShape.cone, 90);
      expect(s.cFor(FilterShape.cone), 90);
      expect(s.cFor(FilterShape.cylinder), 135);

      // Отдельные значения тоже валидируются и персистятся.
      expect(() => s.setConstructionCFor(FilterShape.cylinder, 30),
          throwsArgumentError);
      final s2 = makeSettings(dir);
      await s2.load();
      expect(s2.cFor(FilterShape.cone), 90);
      expect(s2.cFor(FilterShape.cylinder), 135);

      // Снятие override → снова общее значение.
      await s2.setConstructionCFor(FilterShape.cone, null);
      expect(s2.cFor(FilterShape.cone), 135);
    });
  });

  group('проводка в расчёт', () {
    const values = {
      'height': 600.0,
      'dOut': 400.0,
      'dIn': 260.0,
      // #80: UI-дефолт крышек — 30 (решение заказчика), ядро — 35;
      // проверка C не зависит от дефолта крышек, значение зафиксировано.
      'capsHeight': 35.0,
      'beta': 7.0,
      'flow': 3000.0,
    };

    test('C из настроек доходит до ядра параметром (ядро чистое)', () {
      final mode = kModes.first; // Цилиндр β
      final r135 = FilterCalculator.calculate(mode.buildInputs(values));
      final r200 = FilterCalculator.calculate(
          mode.buildInputs(values, constructionC: 200));

      // ΔP_конструкции = C · v (ядро 2.0).
      expect(r135.filtrationSpeed, isNotNull);
      expect(r135.pressureDropConstruction,
          135 * r135.filtrationSpeed!);
      expect(r200.pressureDropConstruction,
          200 * r200.filtrationSpeed!);
      expect(r200.pressureDropConstruction,
          isNot(r135.pressureDropConstruction));
      // Умолчание buildInputs совпадает с умолчанием ядра (135).
      expect(r135.pressureDropConstruction,
          FilterCalculator.calculate(
                  CalcInputs(
                    shape: FilterShape.cylinder,
                    mode: CalcMode.byBeta,
                    height: 600,
                    dOut: 400,
                    dIn: 260,
                    beta: 7,
                    flow: 3000,
                  ))
              .pressureDropConstruction);
    });

    test('на расчётных экранах поля C нет', () {
      for (final mode in kModes) {
        expect(mode.fields.any((f) => f.key == 'constructionC'), isFalse,
            reason: mode.title);
        expect(
            mode.fields.any(
                (f) => f.label.toLowerCase().contains('конструкц')),
            isFalse,
            reason: mode.title);
      }
    });
  });
}
