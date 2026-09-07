// #124, часть 1: прочерк «—» на экране справочника — решён по местам.
//
// - фильтр по группе: материал без группы не создаёт пункт «—»;
// - заголовок секции и карточки: «Без группы», а не прочерк;
// - подзаголовок списка: при пустом процессе его нет вовсе (subtitle: null);
// - строки карточки: НЕ трогаем — «Класс очистки: —» честнее дырки, тест
//   закрепляет это ДОСЛОВНО (точное число прочерков), а не «содержит».
//
// Парно к PR-1 (#124, часть 2 — нормализатор записи).
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart' as mat;
import 'package:filter_calculator/ui/materials_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Каталог: два материала без группы («—» и пробелы) и один с группой.
  // У «Прочерк-пусто» процесс пустой, у «Пробелы» — непустой.
  const json = '{"version":1,"items":['
      '{"name":"Прочерк-пусто","group":"—","density":200,"t":0.5,"perm":150,'
      '"minParticle":"—","efficiency":"—","cleanClass":"—","process":""},'
      '{"name":"Пробелы","group":"  ","density":210,"t":0.6,"perm":160,'
      '"minParticle":"—","efficiency":"—","cleanClass":"—","process":"Процесс Б"},'
      '{"name":"Реальная","group":"Синтетика","density":220,"t":0.7,"perm":170,'
      '"minParticle":"5","efficiency":"≥ 99,5","cleanClass":"G4",'
      '"process":"Процесс А"}'
      ']}';

  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('blank124_');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  CatalogStore<mat.FilterMaterial> makeStore() =>
      CatalogStore<mat.FilterMaterial>(
        factoryLoader: () async => json,
        workingFileLoader: () async => File('${dir.path}/materials.json'),
        fromJson: mat.FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
        factoryItemsKey: 'items',
      );

  Future<void> pumpList(
    WidgetTester tester,
    CatalogStore<mat.FilterMaterial> store,
  ) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => store.load());
    await tester.pumpWidget(MaterialApp(home: MaterialsScreen(catalog: store)));
    await tester.pumpAndSettle();
  }

  testWidgets('фильтр по группе: материала без группы нет пункта «—»',
      (tester) async {
    await pumpList(tester, makeStore());

    // Сам список не содержит прочерка: заголовки — «Без группы»/«Синтетика».
    expect(find.text('—'), findsNothing);

    // Открыть фильтр по группе — в пунктах тоже нет «—», есть реальная группа.
    await tester.tap(find.byType(DropdownButton<String?>));
    await tester.pumpAndSettle();
    expect(find.text('—'), findsNothing);
    expect(find.text('Синтетика'), findsWidgets); // пункт фильтра + заголовок
    // «Все» есть в меню (в открытом виде кнопка тоже показывает выбранный пункт).
    expect(find.text('Все'), findsWidgets);
  });

  testWidgets('заголовок секции: «Без группы» словами, а не прочерк',
      (tester) async {
    await pumpList(tester, makeStore());

    // Оба материала без группы («—» и пробелы) — в одной секции «Без группы».
    expect(find.text('Без группы'), findsOneWidget);
    expect(find.text('—'), findsNothing);
    // Реальная группа — заголовком как была.
    expect(find.text('Синтетика'), findsOneWidget);
  });

  testWidgets('пустой процесс: подзаголовок списка отсутствует вовсе',
      (tester) async {
    await pumpList(tester, makeStore());

    // «Прочерк-пусто»: process == '' → subtitle: null.
    final blankTile = tester.widget<ListTile>(
      find.ancestor(of: find.text('Прочерк-пусто'), matching: find.byType(ListTile)),
    );
    expect(blankTile.subtitle, isNull);

    // «Пробелы»: непустой процесс — подзаголовок на месте, дословно.
    final withProcess = tester.widget<ListTile>(
      find.ancestor(of: find.text('Пробелы'), matching: find.byType(ListTile)),
    );
    expect(withProcess.subtitle, isA<Text>());
    expect((withProcess.subtitle! as Text).data, 'Процесс Б');
  });

  testWidgets('строки карточки материала не изменились: «—» на месте, дословно',
      (tester) async {
    final store = makeStore();
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => store.load());
    await tester.pumpWidget(MaterialApp(
      home: MaterialDetailScreen(catalog: store, name: 'Прочерк-пусто'),
    ));
    await tester.pumpAndSettle();

    // «Прочерк-пусто»: tMax/hMax — пусто, chemResistant — пусто, cleanClass/
    // minParticle/efficiency — «—», процесс — пусто. Ровно 6 прочерков
    // (tMax, хим.стойкость, класс очистки, H_max, мин.размер, эффективность).
    // Дословное сравнение: точное число прочерков, а не «содержит».
    expect(find.text('—'), findsNWidgets(6));

    // Подписи строк карточки на месте.
    expect(find.text('Класс очистки'), findsOneWidget);
    expect(find.text('Мин. размер частиц, мкм'), findsOneWidget);
    expect(find.text('Эффективность, %'), findsOneWidget);
    expect(find.text('Процесс применения'), findsOneWidget);

    // Заголовок группы над карточкой — «Без группы», не прочерк.
    expect(find.text('Без группы'), findsOneWidget);
  });
}
