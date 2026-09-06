import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/material.dart' as mat;
import 'package:filter_calculator/ui/dust_screen.dart';
import 'package:filter_calculator/ui/materials_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Виджет-тесты UI примеров (#116, часть 2):
/// - метка «Пример — только для чтения» видна на карточке примера;
/// - кнопки «Редактировать» для примера нет, «Создать на основе» есть;
/// - кнопка удаления примера — «Удалить» с правдивым подтверждением;
/// - «Удалить все примеры» в меню только при наличии примеров.
///
/// Загрузка сторов — реальный файловый IO, поэтому в setUp (вне FakeAsync).
/// Окно теста растянуто по высоте, чтобы кнопки действий карточки реально
/// строились и были тапаемы (ленивый ListView иначе их не строит — и
/// «Редактировать нет» было бы ложно-зелёным).
void main() {
  // Заводской слой из двух записей: при первом запуске обе становятся
  // примерами (побайтное совпадение с каноном).
  const matFactory = '{"version":1,"items":['
      '{"name":"М704","group":"Синтетика","density":180,"t":0.46,"perm":215,'
      '"minParticle":"0,3–0,4","efficiency":"13","cleanClass":"—",'
      '"chemResistant":false,"process":"Окраска","hMax":70},'
      '{"name":"М706","group":"Синтетика","density":200,"t":0.5,"perm":150,'
      '"minParticle":"—","efficiency":"—","cleanClass":"—",'
      '"chemResistant":true,"process":"","hMax":50}'
      ']}';

  const dustFactory = '{"version":1,"items":['
      '{"name":"Порошковая окраска","character":"—","vNorm":1.0,'
      '"provenance":"provisional"},'
      '{"name":"Ручная сварка","character":"—","vNorm":0.9,'
      '"provenance":"provisional"}'
      ']}';

  late CatalogStore<mat.FilterMaterial> matFresh;
  late CatalogStore<mat.FilterMaterial> matNoExamples;
  late CatalogStore<DustType> dustFresh;
  late CatalogStore<DustType> dustNoExamples;

  CatalogStore<mat.FilterMaterial> makeMatStore(String prefix) {
    final dir = Directory.systemTemp.createTempSync(prefix);
    return CatalogStore<mat.FilterMaterial>(
      factoryLoader: () async => matFactory,
      workingFileLoader: () async => File('${dir.path}/m.json'),
      fromJson: mat.FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
  }

  CatalogStore<DustType> makeDustStore(String prefix) {
    final dir = Directory.systemTemp.createTempSync(prefix);
    return CatalogStore<DustType>(
      factoryLoader: () async => dustFactory,
      workingFileLoader: () async => File('${dir.path}/d.json'),
      fromJson: DustType.fromJson,
      toJson: (d) => d.toJson(),
      nameOf: (d) => d.name,
    );
  }

  setUp(() async {
    matFresh = makeMatStore('m_fresh_');
    await matFresh.load();
    matNoExamples = makeMatStore('m_noex_');
    await matNoExamples.load();
    await matNoExamples.removeAllExamples();

    dustFresh = makeDustStore('d_fresh_');
    await dustFresh.load();
    dustNoExamples = makeDustStore('d_noex_');
    await dustNoExamples.load();
    await dustNoExamples.removeAllExamples();
  });

  /// Высокое окно, чтобы весь список карточки строился и был тапаем.
  void setViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('материал-пример: метка видна, «Редактировать» нет, '
      '«Создать на основе» есть', (tester) async {
    setViewport(tester);
    await tester.pumpWidget(MaterialApp(home: MaterialsScreen(catalog: matFresh)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('М704').first);
    await tester.pumpAndSettle();

    expect(find.text('Пример — только для чтения'), findsOneWidget);
    expect(find.text('Редактировать'), findsNothing);
    expect(find.text('Создать на основе'), findsOneWidget);
  });

  testWidgets('кнопка удаления примера: «Удалить» и правдивое подтверждение',
      (tester) async {
    setViewport(tester);
    await tester.pumpWidget(MaterialApp(home: MaterialsScreen(catalog: matFresh)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('М704').first);
    await tester.pumpAndSettle();

    // Для примера кнопка — «Удалить», не «Скрыть».
    expect(find.text('Удалить'), findsOneWidget);
    expect(find.text('Скрыть'), findsNothing);

    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();

    expect(find.text('Удалить материал?'), findsOneWidget);
    expect(find.textContaining('вернуть её через интерфейс нельзя'),
        findsOneWidget);

    // Не подтверждаем: remove() пишет файл (в FakeAsync зависнет).
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
  });

  testWidgets('пыль-пример: метка видна, «Редактировать» нет', (tester) async {
    setViewport(tester);
    await tester.pumpWidget(MaterialApp(home: DustScreen(catalog: dustFresh)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Порошковая окраска').first);
    await tester.pumpAndSettle();

    expect(find.text('Пример — только для чтения'), findsOneWidget);
    expect(find.text('Редактировать'), findsNothing);
    expect(find.text('Создать на основе'), findsOneWidget);
  });

  testWidgets('материалы: «Удалить все примеры» только при наличии примеров',
      (tester) async {
    setViewport(tester);
    await tester.pumpWidget(MaterialApp(home: MaterialsScreen(catalog: matFresh)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Удалить все примеры'), findsOneWidget);
  });

  testWidgets('материалы: без примеров пункта «Удалить все примеры» нет',
      (tester) async {
    setViewport(tester);
    await tester
        .pumpWidget(MaterialApp(home: MaterialsScreen(catalog: matNoExamples)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Удалить все примеры'), findsNothing);
  });

  testWidgets('пыль: «Удалить все примеры» только при наличии примеров',
      (tester) async {
    setViewport(tester);
    await tester.pumpWidget(MaterialApp(home: DustScreen(catalog: dustFresh)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Удалить все примеры'), findsOneWidget);
  });

  testWidgets('пыль: без примеров пункта «Удалить все примеры» нет',
      (tester) async {
    setViewport(tester);
    await tester.pumpWidget(MaterialApp(home: DustScreen(catalog: dustNoExamples)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Удалить все примеры'), findsNothing);
  });
}
