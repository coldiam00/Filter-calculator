import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/settings_store.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Предельная удельная нагрузка (потолок скорости) — параметр производства
/// в настройках (#117, шаг 3) и уборка машинерии константы C (шаг 6).
void main() {
  const eps = 1e-9;

  Directory tempDir() => Directory.systemTemp.createTempSync('ceiling_test_');
  AppSettings makeSettings(Directory dir) => AppSettings(
      fileLoader: () async => File('${dir.path}/settings.json'));

  group('предельная удельная нагрузка (#117, шаг 3)', () {
    test('умолчание 1.2 (kDefaultVelocityCeiling)', () async {
      final s = makeSettings(tempDir());
      await s.load();
      expect(s.velocityCeiling, kDefaultVelocityCeiling);
      expect(s.velocityCeiling, 1.2);
    });

    test('редактируется и переживает перезапуск', () async {
      final dir = tempDir();
      final s = makeSettings(dir);
      await s.load();
      await s.setVelocityCeiling(0.8);

      final s2 = makeSettings(dir);
      await s2.load();
      expect(s2.velocityCeiling, closeTo(0.8, eps));
    });

    test('валидация 0.2 ≤ нагрузка ≤ 3.0, границы включительно', () async {
      final s = makeSettings(tempDir());
      await s.load();
      await s.setVelocityCeiling(0.2);
      expect(s.velocityCeiling, 0.2);
      await s.setVelocityCeiling(3.0);
      expect(s.velocityCeiling, 3.0);
      expect(() => s.setVelocityCeiling(0.19), throwsArgumentError);
      expect(() => s.setVelocityCeiling(3.1), throwsArgumentError);
      expect(() => s.setVelocityCeiling(0), throwsArgumentError);
      expect(s.velocityCeiling, 3.0); // невалидное значение не сохранилось
    });
  });

  group('константа C больше не настройка (#117, шаг 6)', () {
    test('настроек C нет: сохранённое значение не применяется в расчёт',
        () async {
      final dir = tempDir();
      // Старый settings.json (до #117): пользователь откалибровал C = 200.
      File('${dir.path}/settings.json').writeAsStringSync(jsonEncode({
        'version': 1,
        'constructionC': 200.0,
        'constructionCCylinder': 210.0,
        'constructionCCone': 190.0,
      }));
      final s = makeSettings(dir);
      await s.load();
      // Ключи C игнорируются — осталось только умолчание нагрузки.
      expect(s.velocityCeiling, kDefaultVelocityCeiling);
      // Ядро берёт фиксированное умолчание C = kDefaultConstructionC (12),
      // а не сохранённые 200.
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        flow: 3000,
        permeability: 215,
      ));
      expect(
          r.pressureDropConstruction,
          kDefaultConstructionC * r.filtrationSpeed!);
      expect(r.pressureDropConstruction,
          isNot(200 * r.filtrationSpeed!));
    });
  });
}
