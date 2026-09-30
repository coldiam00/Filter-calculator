// #180: подсказка поля «Допустимое ΔP₀ чистого картриджа» — по коду.
//
// Два теста:
// (а) дефект — подсказка говорила «сопротивление установки целиком» и
//     «а не как ограничитель скорости», хотя подпись и ядро говорят о
//     картридже (с допуском сравнивается pressureDropTotal), а ядро
//     выводит из допуска кандидат скорости velocityByPressure
//     (VelocityLimit.pressure). Красный на main;
// (б) охранный — шторка с подсказкой ΔP₀ на экране расчёта при 320 px в
//     светлой и тёмной темах приложения не переполняется (takeException).
//
// Шрифт: тестовый шрифт по умолчанию рисует каждый глиф квадратом в em —
// кириллица выходит примерно вдвое шире Roboto, и на 320 px переполняется
// всё, включая прежнюю подсказку. Поэтому грузим настоящий Roboto из
// assets/fonts (Material на Android берёт семейство 'Roboto') и пробой
// доказываем, что текст шторки действительно им отрисован.
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/theme.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final loader = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Roboto-Bold.ttf'));
    await loader.load();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('подсказка ΔP₀ — о картридже и ограничении скорости', () {
    final hint = kDpAllowedField.hint;
    expect(hint, contains('картридж'),
        reason: 'допуск — сопротивление картриджа, как в подписи поля');
    expect(hint, contains('скорост'),
        reason: 'из допуска ядро выводит ограничение скорости');
    expect(hint, contains('огранич'),
        reason: 'скорость упомянута именно как ограничение');
    expect(hint, isNot(contains('установки целиком')),
        reason: 'с допуском сравнивается ΔP₀ картриджа, а не установки');
    expect(hint, isNot(contains('не как ограничитель')),
        reason: 'velocityByPressure — одно из ограничений v_доп');
  });

  for (final brightness in Brightness.values) {
    testWidgets('шторка подсказки ΔP₀ на 320 px без переполнения '
        '(${brightness.name})', (tester) async {
      // 320×568 — самый тесный телефон шириной 320: высота шторки
      // ограничена долей высоты экрана, ниже экран — меньше места.
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(brightness),
        home: Scaffold(body: ModeScreen(mode: kModes.first, bus: ParamBus())),
      ));
      await tester.pumpAndSettle();

      final header = find.text('Условия эксплуатации').first;
      await tester.ensureVisible(header);
      await tester.pumpAndSettle();
      await tester.tap(header);
      await tester.pumpAndSettle();

      // Экран до шторки — вне scope #180: на 320 px выпадающий список
      // «Режим работы» (пункт «Статический (без продувки)») на main
      // переполняется на доли пикселя. Допускаем только такое —
      // субпиксельное по горизонтали; всё остальное валит тест.
      final before = tester.takeException();
      if (before != null) {
        final m = RegExp(r'overflowed by ([\d.]+) pixels on the right')
            .firstMatch(before.toString());
        expect(m, isNotNull, reason: 'неожиданное исключение: $before');
        expect(double.parse(m!.group(1)!), lessThan(1.0),
            reason: 'экран на 320 px переполнен сильнее известного: '
                '$before');
      }

      final dpField =
          find.widgetWithText(TextField, kDpAllowedField.label);
      await tester.ensureVisible(dpField);
      await tester.pumpAndSettle();
      final hintIcon = find.descendant(
          of: dpField, matching: find.byIcon(Icons.info_outline));
      expect(hintIcon, findsOneWidget,
          reason: 'у поля ΔP₀ должна быть иконка «Подсказка»');
      await tester.tap(hintIcon);
      await tester.pumpAndSettle();

      // Пробы: шторка открыта и показывает подсказку; тема — нужная;
      // шрифт текста — Roboto, а не квадратный тестовый (у того ширина
      // строки из N глифов ровно N·fontSize).
      final hintText = find.text(kDpAllowedField.hint);
      expect(hintText, findsOneWidget);
      final ctx = tester.element(hintText);
      expect(Theme.of(ctx).brightness, brightness);
      final style = DefaultTextStyle.of(ctx).style;
      final probe = TextPainter(
        text: TextSpan(text: 'ММММММММ', style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      expect(probe.width, lessThan(8 * style.fontSize! * 0.95),
          reason: 'текст отрисован тестовым шрифтом, а не Roboto — '
              'проверка переполнения ничего не доказывает');
      probe.dispose();

      expect(tester.takeException(), isNull,
          reason: 'подсказка ΔP₀ переполнила шторку на 320 px');
    });
  }
}
