// #115: двухстрочный пункт списка материалов — имя + подпись
// «группа · ρ = … г/м² · класс …», собранная из непустых кусков.
//
// Проверки на переполнение — через tester.takeException(), а не
// find.text: find.text матчит поле data и про отрисовку не знает
// (пустой тест из #95). Проверка обрезки по высоте — сравнением
// фактических прямоугольников пункта и его содержимого.
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart' as mat;
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('mat115_');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  CatalogStore<mat.FilterMaterial> makeStore({String? factoryJson}) =>
      CatalogStore<mat.FilterMaterial>(
        factoryLoader: () async =>
            factoryJson ??
            File('assets/materials_factory.json').readAsStringSync(),
        workingFileLoader: () async => File('${dir.path}/m.json'),
        fromJson: mat.FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
        factoryItemsKey: 'items',
      );

  /// Памп по образцу mode_screen_resilience_test.dart:29–51,
  /// с точкой матрицы #56: 360×640 + textScaler 1.3 (text_overflow_test.dart:19–32).
  Future<void> pumpScreen(
    WidgetTester tester,
    CatalogStore<mat.FilterMaterial> store, {
    Size size = const Size(900, 2400),
    double scale = 1.0,
    ParamBus? bus,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => store.load());
    await tester.pumpWidget(MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: MaterialApp(
        home: Scaffold(
          body: ModeScreen(
            mode: kModes.first,
            bus: bus ?? ParamBus(),
            materials: store,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openMaterialList(WidgetTester tester) async {
    // Секции — ExpansionTile, по умолчанию свёрнуты: сначала разворачиваем
    // «Материал», потом тапаем сам селектор.
    final header = find.text('Материал').first;
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    await tester.tap(header);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
  }

  testWidgets('пункт списка содержит группу, плотность и класс очистки',
      (tester) async {
    await pumpScreen(tester, makeStore());
    await openMaterialList(tester);
    // М704: Полиэстер, 180 г/м², G4 (assets/materials_factory.json).
    expect(find.text('Полиэстер · ρ = 180 г/м² · класс G4'), findsOneWidget);
    expect(find.text('М704'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('прочерки и пустые строки пропускаются — без висящих «·»',
      (tester) async {
    // group/cleanClass: '—' (так пишет Excel-импортёр), '' и пробелы
    // (карточка из .fcards или ручной ввод, мимо импортёра).
    const json = '{"version":1,"items":['
        '{"name":"Тест-прочерк","group":"—","density":250,"t":0.6,"perm":130,'
        '"minParticle":"—","efficiency":"—","cleanClass":"—","process":""},'
        '{"name":"Тест-пусто","group":"  ","density":250,"t":0.6,"perm":130,'
        '"minParticle":"—","efficiency":"—","cleanClass":"","process":""}'
        ']}';
    await pumpScreen(tester, makeStore(factoryJson: json));
    await openMaterialList(tester);
    // Оба материала дают строку из одной плотности — без прочерков,
    // без висящих разделителей и пустых скобок.
    expect(find.text('ρ = 250 г/м²'), findsNWidgets(2));
    expect(find.textContaining('· —'), findsNothing);
    expect(find.textContaining('— ·'), findsNothing);
    expect(find.textContaining('класс —'), findsNothing);
    expect(find.textContaining('· ·'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('переполнения нет: 360×640, textScaler 1.3, самое длинное имя',
      (tester) async {
    // Самое длинное имя справочника — 'Super Material GF0913'; выбираем
    // его через шину до пампа: пункт в конце списка меню лениво не
    // отстраивается, и тап по нему в открытом меню невозможен.
    final bus = ParamBus()..update('material', 'Super Material GF0913', 'test');
    await pumpScreen(tester, makeStore(),
        size: const Size(360, 640), scale: 1.3, bus: bus);
    // Разворачиваем секцию: закрытый селектор с длинным именем (#56).
    final header = find.text('Материал').first;
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Открытый список: двухстрочные пункты при крупном шрифте.
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('закрытый селектор показывает только имя', (tester) async {
    await pumpScreen(tester, makeStore());
    await openMaterialList(tester);
    await tester.tap(find.text('М704').last);
    await tester.pumpAndSettle();
    // Подписи пункта в закрытом виде нет (строка под селектором собирается
    // иначе: «Полиэстер · P = … л/(м²·с) · …» — полного совпадения нет).
    expect(find.text('Полиэстер · ρ = 180 г/м² · класс G4'), findsNothing);
    expect(find.text('М704'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('пункт не обрезан по высоте: подпись целиком внутри пункта',
      (tester) async {
    await pumpScreen(tester, makeStore(),
        size: const Size(360, 640), scale: 1.3);
    await openMaterialList(tester);
    final subtitle = find.text('Полиэстер · ρ = 180 г/м² · класс G4');
    expect(subtitle, findsOneWidget);
    final item = find
        .ancestor(
            of: subtitle, matching: find.byType(DropdownMenuItem<String>))
        .first;
    final itemRect = tester.getRect(item);
    final subRect = tester.getRect(subtitle);
    final nameRect = tester.getRect(find.text('М704').first);
    // Содержимое не вылезает за фактические границы отрисованного пункта.
    expect(subRect.top, greaterThanOrEqualTo(itemRect.top));
    expect(subRect.bottom, lessThanOrEqualTo(itemRect.bottom + 0.01));
    // Две строки друг над другом, имя выше подписи.
    expect(nameRect.bottom, lessThanOrEqualTo(subRect.top + 0.01));
    // При textScaler 1.3 две строки заведомо выше kMinInteractiveDimension —
    // фиксированная высота 48 pt обрезала бы пункт (#76).
    expect(itemRect.height, greaterThan(48));
    expect(tester.takeException(), isNull);
  });
}
