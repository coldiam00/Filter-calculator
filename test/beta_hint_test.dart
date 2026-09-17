// #131 (п.1): подсказка β без внутренней оговорки «у нас».
//
// Два теста:
// (а) класс целиком — ни одна подсказка в kModes (плюс два глобальных поля
//     условий, тоже идущих в магазинную сборку) не содержит «у нас»;
// (б) производственный путь — шторка «Подсказка» у поля β цилиндра
//     показывает текущий текст дословно.
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  // Текущий текст подсказки β (fields.dart:453) — закреплён дословно.
  const expectedBetaHint = 'Заданное H/W. Для импульсной очистки оптимум '
      '1.5–3; на плотной гофре встречается 6–7';

  test('ни одна подсказка не содержит внутреннюю оговорку «у нас»', () {
    // Все поля всех режимов + глобальные поля условий (не в mode.fields,
    // но тоже выводятся на экран расчёта).
    final fields = <FieldDef>[
      for (final mode in kModes) ...mode.fields,
      kDpAllowedField,
      kGasTemperatureField,
    ];
    for (final field in fields) {
      expect(field.hint.contains('у нас'), isFalse,
          reason: 'подсказка «${field.label}» содержит оговорку «у нас» — '
              'внутренняя записка не должна попадать в магазинную сборку');
    }
  });

  testWidgets('шторка «Подсказка» у β цилиндра показывает текст дословно',
      (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ModeScreen(mode: kModes.first, bus: ParamBus())),
    ));
    await tester.pumpAndSettle();

    // β живёт в секции «Гофрировка» (key 'pleat'), а не «Геометрия».
    final header = find.text('Гофрировка').first;
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    await tester.tap(header);
    await tester.pumpAndSettle();

    // Иконка «Подсказка» (info_outline) у поля β — единственная у этого поля.
    final betaField = find.widgetWithText(TextField, 'Отношение H/W (β)');
    final hintIcon = find.descendant(
        of: betaField, matching: find.byIcon(Icons.info_outline));
    expect(hintIcon, findsOneWidget,
        reason: 'у поля β должна быть иконка «Подсказка»');
    await tester.tap(hintIcon);
    await tester.pumpAndSettle();

    expect(find.text(expectedBetaHint), findsOneWidget,
        reason: 'шторка обязана показывать подсказку β дословно');
  });
}
