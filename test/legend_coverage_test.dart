// #137: легенда величин — покрытие и единый источник.
//
//  - у каждого поля расчёта (все формы и режимы + ΔP₀ + температура газа)
//    есть статья;
//  - подписи полей не продублированы строками в legend.dart: легенда
//    берёт их из FieldDef;
//  - у каждой строки результата отчёта (все формы, все режимы, овал
//    с измеренным периметром и без) есть статья;
//  - числа умолчаний — из констант.
import 'dart:io';

import 'package:filter_calculator/data/settings_store.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/share/report.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/legend.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('у каждого поля расчёта есть статья в легенде', () {
    expect(missingLegendKeys(legendInputFields), isEmpty);
    // Самопроверка: поле без статьи обязано найтись.
    const fake = FieldDef(
        key: 'fakeField',
        label: 'Фиктивное',
        unit: 'мм',
        hint: '',
        defaultValue: 0);
    expect(missingLegendKeys([...legendInputFields, fake]), ['fakeField']);
  });

  test('заголовок статьи поля — подпись и единица из FieldDef', () {
    for (final f in legendInputFields) {
      final article = [for (final s in buildLegend()) ...s.articles]
          .firstWhere((a) => a.fieldKey == f.key);
      expect(article.title, contains(f.label), reason: f.key);
      if (f.unit != '—') {
        expect(article.title, endsWith('· ${f.unit}'), reason: f.key);
      }
    }
  });

  test('подписи полей не продублированы строками в legend.dart', () {
    final source = File('lib/ui/legend.dart').readAsStringSync();
    // Подпись как строковый литерал (целиком или заголовком статьи
    // «подпись · единица»); те же слова внутри текста статьи — не повтор.
    for (final f in legendInputFields) {
      final literal = RegExp("'${RegExp.escape(f.label)}(' |'|,| ·)");
      expect(literal.hasMatch(source), isFalse,
          reason: 'подпись «${f.label}» набрана в легенде заново — '
              'брать её из FieldDef');
    }
  });

  group('строки результата отчёта', () {
    const drivingValues = {
      'beta': null,
      'targetArea': null,
      'pleatCount': 100.0,
      'pleatDensity': 10.0,
    };
    const calcModes = {
      'beta': CalcMode.byBeta,
      'targetArea': CalcMode.byArea,
      'pleatCount': CalcMode.byN,
      'pleatDensity': CalcMode.byDensity,
    };

    List<String> labelsFor(ModeDef mode, String driving,
        {double? pOutMeasured}) {
      final values = <String, double>{
        for (final f in mode.fields) f.key: f.defaultValue,
        kDpAllowedField.key: kDpAllowedField.defaultValue,
        if (drivingValues[driving] != null) driving: drivingValues[driving]!,
        if (pOutMeasured != null) 'pOutMeasured': pOutMeasured,
      };
      final result = FilterCalculator.calculate(
          mode.buildInputs(values, driving: driving));
      return ReportBuilder(
        mode: mode,
        calcMode: calcModes[driving]!,
        values: values,
        result: result,
        dpAllowed: values['dpAllowed'],
      ).resultRowLabels();
    }

    for (final mode in kModes) {
      for (final driving in drivingValues.keys) {
        test('${mode.title}, водящее $driving', () {
          final labels = labelsFor(mode, driving);
          expect(labels, isNotEmpty);
          expect(uncoveredReportLabels(labels), isEmpty);
        });
      }
    }

    test('Овал с измеренным периметром', () {
      final oval = kModes.firstWhere((m) => m.shape == FilterShape.oval);
      final labels = labelsFor(oval, 'beta', pOutMeasured: 1000);
      expect(labels, contains('Наружный периметр (P_out, измеренный)'));
      expect(uncoveredReportLabels(labels), isEmpty);
    });

    test('самопроверка: незнакомая строка отчёта находится', () {
      expect(uncoveredReportLabels(['Новая строка отчёта']),
          ['Новая строка отчёта']);
    });
  });

  test('числа умолчаний в тексте — из констант', () {
    String n(double v) =>
        v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
    final text = [
      for (final s in buildLegend())
        for (final a in s.articles) '${a.title}\n${a.origin}\n${a.effect}'
    ].join('\n');
    expect(
        text, contains('По умолчанию ${n(kDefaultConstructionC)} Па на м/мин'));
    expect(text, contains('k_eff = ${n(kDefaultKEff)}'));
    expect(
        text,
        contains('По умолчанию ${n(kDefaultKEff)} — из того же '
            'замера, что C = ${n(kDefaultConstructionC)}'));
    expect(text, contains('по умолчанию ${n(kDefaultDpAllowed)} Па'));
    expect(
        text,
        contains(
            'запасная норма ${kDustNormFallback.toStringAsFixed(1)} м/мин'));
    expect(
        text,
        contains('Диапазон ${kMinVelocityCeiling.toStringAsFixed(1)}–'
            '${kMaxVelocityCeiling.toStringAsFixed(1)} м/мин, по умолчанию '
            '${kDefaultVelocityCeiling.toStringAsFixed(1)}'));
  });
}
