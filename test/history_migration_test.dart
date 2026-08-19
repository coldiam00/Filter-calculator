import 'package:filter_calculator/data/history_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/share/report.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter_test/flutter_test.dart';

/// Миграция истории 1.1.0 → схема 2 и отчёты с условиями (#29).
void main() {
  /// JSON записи версии 1.1.0: нет schemaVersion и полей условий,
  /// значения содержат удалённые из ядра 2.0 поля.
  Map<String, dynamic> legacyJson() => {
        'id': 'old-1',
        'createdAt': '2024-05-01T12:00:00.000',
        'name': 'Старый расчёт',
        'modeTitle': 'Цилиндр · по β',
        'modeIndex': 0,
        'values': {
          'height': 600,
          'dOut': 400,
          'dIn': 260,
          'beta': 7,
          'capsHeight': 0, // ноль должен остаться нулём
          'flow': 600,
          'vTarget': 1.0,
          'vMax': 1.2,
          'radialTolerance': 5,
        },
      };

  group('миграция 1.1.0', () {
    test('дефолты: М704, pulse, «Ручной ввод», ΔP₀ 150, C 135, флаг 1.x', () {
      final e = HistoryEntry.fromJson(legacyJson());
      expect(e.legacy, isTrue);
      // Снимок М704 — из справочника материалов (kFactoryM704Snapshot).
      expect(e.material, kFactoryM704Snapshot);
      expect(e.material.name, 'М704');
      expect(e.material.t, 0.46);
      expect(e.material.perm, 215);
      expect(e.material.density, 180);
      expect(e.material.tMax, 80);
      expect(e.material.chemResistant, isFalse);
      expect(e.material.hMax, 70);
      expect(e.workMode, WorkMode.pulse);
      expect(e.dustType, 'Ручной ввод');
      expect(e.dpAllowed, 150);
      expect(e.constructionC, 135);
      expect(e.aggressive, isFalse);
      expect(e.gasTemperature, isNull);
      expect(e.sizeName, isNull);
    });

    test('поля 1.1.0 выбрасываются, capsHeight = 0 сохраняется', () {
      final e = HistoryEntry.fromJson(legacyJson());
      expect(e.values.containsKey('vTarget'), isFalse);
      expect(e.values.containsKey('vMax'), isFalse);
      expect(e.values.containsKey('radialTolerance'), isFalse);
      expect(e.values['capsHeight'], 0);
      expect(e.values['height'], 600);
    });

    test('мигрированная запись сериализуется уже схемой 2', () {
      final e = HistoryEntry.fromJson(legacyJson());
      final j = e.toJson();
      expect(j['schemaVersion'], HistoryEntry.kSchemaVersion);
      // Повторная загрузка — не legacy.
      expect(HistoryEntry.fromJson(j).legacy, isFalse);
    });
  });

  group('схема 2: снимок условий', () {
    test('round-trip: все условия сохраняются', () {
      final entry = HistoryEntry(
        id: 'x1',
        createdAt: DateTime(2025, 1, 2, 3, 4),
        name: 'Объект А',
        modeTitle: 'Конус · по площади',
        modeIndex: 3,
        values: const {'height': 1000, 'targetArea': 12},
        material: const MaterialSnapshot(
            name: 'Номекс', density: 250, t: 0.6, perm: 130, tMax: 200,
            chemResistant: true, hMax: 40),
        dustType: 'Ручная сварка',
        workMode: WorkMode.static_,
        dpAllowed: 250,
        gasTemperature: 140,
        aggressive: true,
        sizeName: 'ФВ-450',
        constructionC: 132.5,
      );
      final e = HistoryEntry.fromJson(entry.toJson());
      expect(e.legacy, isFalse);
      expect(e.material.name, 'Номекс');
      expect(e.material.chemResistant, isTrue);
      expect(e.dustType, 'Ручная сварка');
      expect(e.workMode, WorkMode.static_);
      expect(e.dpAllowed, 250);
      expect(e.gasTemperature, 140);
      expect(e.aggressive, isTrue);
      expect(e.sizeName, 'ФВ-450');
      expect(e.constructionC, 132.5);
    });
  });

  group('создать на основе', () {
    test('значения для открытия: поля ввода + C и ΔP₀ на момент расчёта', () {
      final entry = HistoryEntry(
        id: 'x2',
        createdAt: DateTime(2025),
        modeTitle: 'Цилиндр · по β',
        modeIndex: 0,
        values: const {'height': 600, 'flow': 600},
        dpAllowed: 250,
        gasTemperature: 140,
        constructionC: 132.5,
      );
      final open = entryValuesForOpen(entry);
      expect(open['height'], 600);
      expect(open['constructionC'], 132.5);
      expect(open['dpAllowed'], 250);
      expect(open['gasTemperature'], 140);
    });

    test('без температуры — ключа нет (поле остаётся пустым, легально)', () {
      final entry = HistoryEntry(
        id: 'x3',
        createdAt: DateTime(2025),
        modeTitle: 'Цилиндр · по β',
        modeIndex: 0,
        values: const {'height': 600},
      );
      final open = entryValuesForOpen(entry);
      expect(open.containsKey('gasTemperature'), isFalse);
      expect(open['dpAllowed'], 150); // дефолт миграции/схемы
      expect(open['constructionC'], 135);
    });
  });

  group('отчёт с условиями', () {
    ReportBuilder report() => ReportBuilder(
          mode: kModes[0],
          values: const {
            'height': 600, 'dOut': 400, 'dIn': 260, 'beta': 7,
            'capsHeight': 35, 'gap': 2, 'flow': 600, 'thickness': 0.46,
          },
          result: FilterCalculator.calculate(const CalcInputs(
            shape: FilterShape.cylinder,
            mode: CalcMode.byBeta,
            height: 600,
            dOut: 400,
            dIn: 260,
            beta: 7,
            capsHeight: 35,
            gap: 2,
            flow: 600,
            thickness: 0.46,
            permeability: 215,
            constructionC: 132.5,
          )),
          material: kFactoryM704Snapshot,
          dustTypeName: 'Ручная сварка',
          workMode: WorkMode.pulse,
          dpAllowed: 150,
          gasTemperature: 60,
          aggressive: true,
          sizeName: 'ФВ-450',
          constructionC: 132.5,
        );

    test('заголовок v4.11, без v4.2', () {
      final text = report().buildText();
      expect(text, contains('v4.11'));
      expect(text, isNot(contains('v4.2')));
    });

    test('блок условий: материал, пыль/режим, типоразмер, температура/среда',
        () {
      final text = report().buildText();
      expect(text, contains('Материал: М704'));
      expect(text, contains('химстойкость: нет'));
      expect(text, contains('Пыль / режим работы: Ручная сварка · Импульсная продувка'));
      expect(text, contains('Типоразмер: ФВ-450'));
      expect(text, contains('Температура газа: 60 °C'));
      expect(text, contains('Среда: агрессивная'));
    });

    test('трёхстрочная расшифровка ΔP₀ с использованным C и допуском', () {
      final text = report().buildText();
      expect(text, contains('ΔP₀ полотна:'));
      expect(text, contains('ΔP₀ конструкции (C=132.5):'));
      expect(text, contains('ΔP₀ картриджа — итого:'));
      expect(text, contains('Допуск ΔP₀: 150 Па'));
    });

    test('масса полотна и все статусы контролей', () {
      final text = report().buildText();
      expect(text, contains('Масса полотна:'));
      expect(text, contains('Контроль скорости:'));
      expect(text, contains('Контроль гофрировки:'));
      expect(text, contains('Контроль сопротивления:'));
      expect(text, contains('Контроль температуры:'));
      expect(text, contains('Контроль химстойкости:'));
      expect(text, contains('Контроль высоты гофры:'));
    });

    test('без условий — дефолты ΔP₀ 150 и C 135, пыль «Ручной ввод»', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
      ));
      final text = ReportBuilder(
              mode: kModes[0], values: const {'height': 600}, result: r)
          .buildText();
      expect(text, contains('Допуск ΔP₀: 150 Па'));
      expect(text, contains('Константа C: 135'));
      expect(text, contains('Ручной ввод · Импульсная продувка'));
      expect(text, contains('Температура газа: —'));
    });
  });
}
