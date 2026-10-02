import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:filter_calculator/ui/base_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Поиск в «Базе» (#191).
///
/// Дефектный (красный на main): поиск → удалить последнюю карточку →
/// новая карточка в базе → она видна, поле поиска пустое. До правки поле
/// уничтожалось вместе с текстом (база пуста → заглушка), а фильтр
/// оставался старым: пустое поле и «Ничего не найдено».
///
/// Охранные: поиск в непустой базе фильтрует; удаление НЕ последней
/// карточки поиск не сбрасывает; «Сбросить поиск» у «Ничего не найдено».
void main() {
  late Directory dir;
  late CatalogStore<ProductCard> store;
  late SizePhotoStore photos;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('base191_');
    photos = SizePhotoStore(dirLoader: () async => dir);
  });
  tearDown(() async => dir.delete(recursive: true));

  ProductCard card(String name) =>
      ProductCard(name: name, modeIndex: 0, values: const {'height': 600});

  Future<void> seed(WidgetTester tester, List<String> names) async {
    store = CatalogStore<ProductCard>(
      factoryLoader: () async => '{"version":1,"sizes":[]}',
      workingFileLoader: () async => File('${dir.path}/cards.json'),
      fromJson: ProductCard.fromJson,
      toJson: (c) => c.toJson(),
      nameOf: (c) => c.name,
      factoryItemsKey: 'sizes',
    );
    await tester.runAsync(() async {
      await store.load();
      for (final n in names) {
        await store.add(card(n));
      }
    });
  }

  Future<void> pumpBase(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BaseScreen(cards: store, photos: photos, onOpen: (_) {}),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Реальная зона (запись файла базы) вперемежку с кадрами.
  Future<void> pumpReal(WidgetTester tester, [int times = 8]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
  }

  Finder searchField() => find.byType(TextField);

  /// Текст, который ВИДИТ пользователь в поле (EditableText — и с
  /// контроллером экрана, и без него, как на main).
  String searchText(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText)).controller.text;

  Future<void> deleteCard(WidgetTester tester, String name) async {
    await tester.tap(find.descendant(
        of: find.widgetWithText(Card, name),
        matching: find.byTooltip('Удалить карточку')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Удалить'));
    await tester.pump();
    await pumpReal(tester);
  }

  testWidgets('поиск → удалена последняя карточка → новая карточка видна, '
      'поле поиска пустое', (tester) async {
    await seed(tester, ['Старая']);
    await pumpBase(tester);
    await tester.enterText(searchField(), 'стар');
    await tester.pump();
    expect(find.text('Старая'), findsOneWidget);

    await deleteCard(tester, 'Старая');
    expect(find.text('База пуста'), findsOneWidget);

    // Новая карточка сохранена на экране расчёта (в тот же store).
    await tester.runAsync(() => store.add(card('Новая')));
    await tester.pumpAndSettle();

    expect(find.text('Новая'), findsOneWidget);
    expect(find.text('Ничего не найдено'), findsNothing);
    expect(searchText(tester), isEmpty);
  });

  testWidgets('поиск в непустой базе фильтрует по имени, регистр не важен',
      (tester) async {
    await seed(tester, ['Альфа', 'Бета']);
    await pumpBase(tester);
    expect(find.text('Альфа'), findsOneWidget);
    expect(find.text('Бета'), findsOneWidget);

    await tester.enterText(searchField(), 'АЛЬФ');
    await tester.pump();
    expect(find.text('Альфа'), findsOneWidget);
    expect(find.text('Бета'), findsNothing);
  });

  testWidgets('удаление НЕ последней карточки поиск не сбрасывает',
      (tester) async {
    await seed(tester, ['Альфа-1', 'Альфа-2', 'Бета']);
    await pumpBase(tester);
    await tester.enterText(searchField(), 'Альфа');
    await tester.pump();

    await deleteCard(tester, 'Альфа-1');
    await tester.pumpAndSettle();

    expect(searchText(tester), 'Альфа');
    expect(find.text('Альфа-1'), findsNothing);
    expect(find.text('Альфа-2'), findsOneWidget);
    expect(find.text('Бета'), findsNothing, reason: 'фильтр остался');
  });

  testWidgets('«Ничего не найдено» → «Сбросить поиск»: поле пустое, '
      'список целиком', (tester) async {
    await seed(tester, ['Альфа', 'Бета']);
    await pumpBase(tester);
    await tester.enterText(searchField(), 'нет такой');
    await tester.pump();
    expect(find.text('Ничего не найдено'), findsOneWidget);

    await tester.tap(find.text('Сбросить поиск'));
    await tester.pump();
    expect(searchText(tester), isEmpty);
    expect(find.text('Альфа'), findsOneWidget);
    expect(find.text('Бета'), findsOneWidget);
    expect(find.text('Ничего не найдено'), findsNothing);
  });
}
