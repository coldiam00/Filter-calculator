import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/calc_screen.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Селектор формы на едином экране расчёта (#88).
///
/// Тесты перебирают kModes циклом, где это осмысленно: новая форма
/// получает покрытие автоматически. Селектор — по ширине (LayoutBuilder +
/// TextPainter), а не по счёту форм; обе ветки (сегменты и список)
/// покрыты, включая textScaler 2.0.
void main() {
  Finder field(String label) => find.widgetWithText(TextField, label);

  TextEditingController ctrlOf(WidgetTester tester, String label) =>
      tester.widget<TextField>(field(label)).controller!;

  Future<void> enter(WidgetTester tester, String label, String text) async {
    final f = field(label);
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.enterText(f, text);
    await tester.pump();
  }

  /// Разворачивает секцию, если ещё не развёрнута: состояние свёртки
  /// живёт в экране формы и переживает переключения (IndexedStack),
  /// поэтому слепой тап может СВЕРНУТЬ уже открытую секцию.
  /// [probe] — подпись поля внутри секции: поле видимо → секция открыта.
  Future<void> expandSection(
      WidgetTester tester, String title, String probe) async {
    if (field(probe).evaluate().isNotEmpty) return;
    await tester.ensureVisible(find.text(title));
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
  }

  Future<void> pumpCalc(
    WidgetTester tester, {
    List<ModeDef>? modes,
    ParamBus? bus,
    double Function(FilterShape)? constructionCFor,
    Size size = const Size(900, 4200),
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: CalcScreen(
            modes: modes ?? kModes,
            bus: bus ?? ParamBus(),
            constructionCFor: constructionCFor ?? (_) => 135,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  group('селектор формы (#88)', () {
    testWidgets('один пункт селектора на каждый ModeDef из kModes',
        (tester) async {
      await pumpCalc(tester);
      for (final m in kModes) {
        expect(find.text(m.shortTitle), findsWidgets, reason: m.title);
      }
    });

    testWidgets('переключение формы меняет набор полей геометрии',
        (tester) async {
      await pumpCalc(tester);
      // Цилиндр: есть D_out, нет конусных полей.
      expect(field('Внешний диаметр гофры (D_out)'), findsOneWidget);
      expect(field('Внешний диаметр ВЕРХ (D_out_top)'), findsNothing);

      await tester.tap(find.text('Конус').first);
      await tester.pumpAndSettle();

      // Конус: конусные поля на месте, цилиндрового D_out нет.
      expect(field('Внешний диаметр ВЕРХ (D_out_top)'), findsOneWidget);
      expect(field('Внешний диаметр гофры (D_out)'), findsNothing);
    });

    testWidgets('смена формы сохраняет условия задачи (через шину)',
        (tester) async {
      await pumpCalc(tester);
      await expandSection(tester, 'Условия эксплуатации',
          'Допустимое ΔP₀ чистого картриджа');
      await enter(tester, 'Допустимое ΔP₀ чистого картриджа', '200');

      await tester.tap(find.text('Конус').first);
      await tester.pumpAndSettle();
      await expandSection(tester, 'Условия эксплуатации',
          'Допустимое ΔP₀ чистого картриджа');

      expect(ctrlOf(tester, 'Допустимое ΔP₀ чистого картриджа').text, '200',
          reason: 'ΔP₀ — условие задачи, переживает смену формы');

      await tester.tap(find.text('Цилиндр').first);
      await tester.pumpAndSettle();
      await expandSection(tester, 'Условия эксплуатации',
          'Допустимое ΔP₀ чистого картриджа');
      expect(ctrlOf(tester, 'Допустимое ΔP₀ чистого картриджа').text, '200');
    });

    testWidgets('размерные поля локальны для формы и не теряются',
        (tester) async {
      await pumpCalc(tester);
      await enter(tester, 'Высота картриджа (L)', '555');

      await tester.tap(find.text('Конус').first);
      await tester.pumpAndSettle();
      // У конуса своё поле высоты — значение цилиндра не перенеслось.
      expect(ctrlOf(tester, 'Высота конуса по оси (L)').text, isNot('555'));
      await enter(tester, 'Высота конуса по оси (L)', '777');

      await tester.tap(find.text('Цилиндр').first);
      await tester.pumpAndSettle();
      expect(ctrlOf(tester, 'Высота картриджа (L)').text, '555',
          reason: 'размеры цилиндра не потерялись при переключении');

      await tester.tap(find.text('Конус').first);
      await tester.pumpAndSettle();
      expect(ctrlOf(tester, 'Высота конуса по оси (L)').text, '777');
    });

    testWidgets('тройка гофрировки локальна для формы', (tester) async {
      await pumpCalc(tester);
      await expandSection(tester, 'Гофрировка', 'Pleat ratio (β)');
      await enter(tester, 'Площадь фильтрации целевая (A)', '12');

      await tester.tap(find.text('Конус').first);
      await tester.pumpAndSettle();
      await expandSection(tester, 'Гофрировка', 'Pleat ratio (β)');
      expect(ctrlOf(tester, 'Площадь фильтрации целевая (A)').text,
          isNot('12'),
          reason: 'A цилиндра не переносится на конус');

      await tester.tap(find.text('Цилиндр').first);
      await tester.pumpAndSettle();
      await expandSection(tester, 'Гофрировка', 'Pleat ratio (β)');
      expect(ctrlOf(tester, 'Площадь фильтрации целевая (A)').text, '12');
    });

    testWidgets('C при смене формы запрашивается для выбранной формы',
        (tester) async {
      final requested = <FilterShape>[];
      await pumpCalc(tester, constructionCFor: (shape) {
        requested.add(shape);
        return 135;
      });
      // Ввод, запускающий пересчёт на цилиндре (не дефолт — иначе
      // текст не меняется и пересчёта нет).
      await enter(tester, 'Высота картриджа (L)', '650');
      expect(requested, contains(FilterShape.cylinder));

      requested.clear();
      await tester.tap(find.text('Конус').first);
      await tester.pumpAndSettle();
      await enter(tester, 'Высота конуса по оси (L)', '1100');
      expect(requested, contains(FilterShape.cone));
      expect(requested, isNot(contains(FilterShape.cylinder)),
          reason: 'после смены формы C берётся только для неё');
    });

    /// Тестовая «третья форма»: отдельный ModeDef вне kModes
    /// (в прод не добавляется). Поля цилиндра — достаточно для проверки
    /// переключения; shape переиспользуется, правок ядра не требуется.
    ModeDef testMode({String title = 'Тест-форма', String short = 'Тест'}) =>
        ModeDef(
          title: title,
          shortTitle: short,
          shape: FilterShape.cylinder,
          mode: CalcMode.byBeta,
          fields: kModes[0].fields,
        );

    testWidgets('«третья форма»: инжектный ModeDef в селекторе без правок экрана',
        (tester) async {
      await pumpCalc(tester, modes: [...kModes, testMode()]);
      // Три пункта селектора — перебором по modes.
      expect(find.text('Тест'), findsOneWidget);

      await tester.tap(find.text('Тест'));
      await tester.pumpAndSettle();
      // Набор полей переключился на поля тестового ModeDef (цилиндрические).
      expect(field('Внешний диаметр гофры (D_out)'), findsOneWidget);
      expect(field('Внешний диаметр ВЕРХ (D_out_top)'), findsNothing);
    });

    testWidgets('широкие ограничения → сегменты с полными подписями',
        (tester) async {
      await pumpCalc(tester, size: const Size(900, 4200));
      expect(find.byType(SegmentedButton<int>), findsOneWidget);
      expect(find.byType(DropdownButton<int>), findsNothing);
      for (final m in kModes) {
        expect(find.text(m.shortTitle), findsOneWidget,
            reason: 'подпись «${m.shortTitle}» не усечена');
      }
    });

    testWidgets('не влезает по ширине → выпадающий список, подписи полные',
        (tester) async {
      // Четыре формы с длинными подписями гарантированно шире экрана —
      // селектор обязан уйти в список (ветка, недостижимая при 2 формах).
      const long1 = 'Асимметричный треугольный';
      const long2 = 'Овальный картридж большой';
      final modes = [
        testMode(title: long1, short: long1),
        testMode(title: long2, short: long2),
        testMode(title: long1, short: long1),
        testMode(title: long2, short: long2),
      ];
      await pumpCalc(tester, modes: modes, size: const Size(900, 4200));
      expect(find.byType(SegmentedButton<int>), findsNothing);
      expect(find.byType(DropdownButton<int>), findsOneWidget);

      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      for (final m in modes) {
        expect(find.text(m.shortTitle), findsWidgets,
            reason: 'подпись «${m.shortTitle}» в списке полная');
      }
    });

    testWidgets('textScaler 2.0: короткие подписи влезают — сегменты полные',
        (tester) async {
      // Две короткие формы при 2.0 влезают в 900 логических px — сегменты,
      // но с полными подписями.
      await pumpCalc(tester, size: const Size(900, 4200), textScale: 2.0);
      expect(find.byType(SegmentedButton<int>), findsOneWidget);
      for (final m in kModes) {
        expect(find.text(m.shortTitle), findsOneWidget,
            reason: 'при textScaler 2.0 подпись «${m.shortTitle}» полная');
      }
    });

    testWidgets('textScaler 2.0: длинные подписи не влезают — список полный',
        (tester) async {
      const long1 = 'Асимметричный треугольный';
      const long2 = 'Овальный картридж большой';
      await pumpCalc(tester,
          modes: [
            testMode(title: long1, short: long1),
            testMode(title: long2, short: long2),
            testMode(title: long1, short: long1),
            testMode(title: long2, short: long2),
          ],
          size: const Size(900, 4200),
          textScale: 2.0);
      expect(find.byType(DropdownButton<int>), findsOneWidget);
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      expect(find.text(long1), findsWidgets);
      expect(find.text(long2), findsWidgets);
    });
  });
}
