import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/cartridge_size.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Тесты библиотеки типоразмеров (#27).
///
/// Заводской слой — настоящий asset assets/sizes_factory.json
/// (ПУСТАЯ библиотека: номенклатура компании неизвестна);
/// рабочий файл — во временном каталоге.
void main() {
  const factoryAssetPath = 'assets/sizes_factory.json';

  Directory tempDir() => Directory.systemTemp.createTempSync('sizes_test_');

  CatalogStore<CartridgeSize> makeStore(Directory dir,
          {String? factoryJson}) =>
      CatalogStore<CartridgeSize>(
        factoryLoader: () async =>
            factoryJson ?? File(factoryAssetPath).readAsStringSync(),
        workingFileLoader: () async => File('${dir.path}/sizes.json'),
        fromJson: CartridgeSize.fromJson,
        toJson: (s) => s.toJson(),
        nameOf: (s) => s.name,
        factoryItemsKey: 'sizes',
      );

  CartridgeSize cyl() => const CartridgeSize(
        name: 'ФВ-450',
        shape: FilterShape.cylinder,
        height: 600,
        capsHeight: 35,
        dOut: 400,
        dIn: 260,
      );

  CartridgeSize cone() => const CartridgeSize(
        name: 'ФК-300',
        shape: FilterShape.cone,
        height: 1000,
        capsHeight: 35,
        dOutTop: 338,
        dOutBottom: 225,
        dInBottom: 135.47,
      );

  group('заводская библиотека', () {
    test('действительно пуста: {"version":1,"sizes":[]}', () async {
      // Ассет на диске — пустая библиотека, ничего не выдумано.
      final raw = jsonDecode(File(factoryAssetPath).readAsStringSync())
          as Map<String, dynamic>;
      expect(raw['version'], 1);
      expect(raw['sizes'], isEmpty);

      final store = makeStore(tempDir());
      await store.load();
      expect(store.items, isEmpty);
      expect(store.baseVersion, 1);
    });
  });

  group('сохранение / загрузка', () {
    test('типоразмер сохраняется и переживает перезагрузку', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      await store.add(cyl());
      await store.add(cone());

      final store2 = makeStore(dir);
      await store2.load();
      expect(store2.items, hasLength(2));
      final s = store2.find('ФВ-450')!;
      expect(s.shape, FilterShape.cylinder);
      expect(s.height, 600);
      expect(s.capsHeight, 35);
      expect(s.dOut, 400);
      expect(s.dIn, 260);
      expect(s.dOutTop, isNull); // поля другой формы не заполняются
      final k = store2.find('ФК-300')!;
      expect(k.dOutTop, 338);
      expect(k.dOutBottom, 225);
      expect(k.dInBottom, 135.47);
    });

    test('дубль имени без учёта регистра и пробелов отклоняется', () async {
      final store = makeStore(tempDir());
      await store.load();
      await store.add(cyl());
      for (final dup in ['фв-450', ' ФВ-450 ']) {
        expect(
            validateCartridgeSize(
                const CartridgeSize(
                    name: 'фв-450',
                    shape: FilterShape.cylinder,
                    height: 600,
                    capsHeight: 35,
                    dOut: 400,
                    dIn: 260)
                    .copyWith(name: dup),
                nameTaken: (n) => store.nameExists(n)),
            isNotEmpty,
            reason: dup);
      }
    });
  });

  group('фильтр по форме', () {
    test('на вкладках цилиндра конусные не показываются', () async {
      final store = makeStore(tempDir());
      await store.load();
      await store.add(cyl());
      await store.add(cone());

      // Та же логика фильтра, что в _ModeScreenState._shapeSizes.
      List<CartridgeSize> shapeSizes(FilterShape shape) =>
          store.items.where((s) => s.shape == shape).toList();

      expect(shapeSizes(FilterShape.cylinder).map((s) => s.name), ['ФВ-450']);
      expect(shapeSizes(FilterShape.cone).map((s) => s.name), ['ФК-300']);
    });
  });

  group('маркер «изменён»', () {
    test('чистая логика сравнения значений полей', () {
      final values = sizeValues(cyl());
      // Подстановка типоразмера → совпадение, метки нет.
      expect(sizeMatchesValues(cyl(), values), isTrue);

      // Ручная правка ЛЮБОГО размерного поля → «изменён».
      expect(sizeMatchesValues(cyl(), {...values, 'height': 660}), isFalse);
      expect(
          sizeMatchesValues(cyl(), {...values, 'capsHeight': 40}), isFalse);
      expect(sizeMatchesValues(cyl(), {...values, 'dOut': 450}), isFalse);
      expect(sizeMatchesValues(cyl(), {...values, 'dIn': 300}), isFalse);

      // Возврат к значениям типоразмера снимает метку.
      expect(sizeMatchesValues(cyl(), values), isTrue);

      // Неразмерные поля (расход, толщина) на метку не влияют.
      expect(
          sizeMatchesValues(
              cyl(), {...values, 'flow': 3000, 'thickness': 0.6}),
          isTrue);
    });

    test('конусный типоразмер сравнивается по своим полям', () {
      final values = sizeValues(cone());
      expect(sizeMatchesValues(cone(), values), isTrue);
      expect(sizeMatchesValues(cone(), {...values, 'dOutTop': 340}), isFalse);
      expect(sizeMatchesValues(cone(), {...values, 'dInBottom': 140}),
          isFalse);
    });
  });

  group('валидация', () {
    bool valid(CartridgeSize s) =>
        validateCartridgeSize(s, nameTaken: (_) => false).isEmpty;

    test('обязательность и диапазоны по заданию', () {
      // Корректные записи.
      expect(valid(cyl()), isTrue);
      expect(valid(cone()), isTrue);

      // Имя.
      expect(valid(cyl().copyWith(name: '  ')), isFalse);

      // Высота и крышки.
      expect(valid(cyl().copyWith(height: 0)), isFalse);
      expect(valid(cyl().copyWith(height: -10)), isFalse);
      expect(valid(cyl().copyWith(capsHeight: -1)), isFalse);
      expect(valid(cyl().copyWith(capsHeight: 0)), isTrue);
      expect(valid(cyl().copyWith(capsHeight: 600)), isFalse); // == height
      expect(
          valid(cyl().copyWith(height: 500, capsHeight: 500)), isFalse);
      expect(valid(cyl().copyWith(height: 500, capsHeight: 499)), isTrue);

      // Цилиндр: dOut/dIn обязательны, dIn < dOut.
      expect(valid(const CartridgeSize(
          name: 'X',
          shape: FilterShape.cylinder,
          height: 600,
          capsHeight: 35)), isFalse);
      expect(valid(cyl().copyWith(dOut: 260, dIn: 260)), isFalse);
      expect(valid(cyl().copyWith(dOut: 260, dIn: 400)), isFalse);

      // Конус: dOutTop/dOutBottom/dInBottom обязательны.
      expect(valid(const CartridgeSize(
          name: 'Y',
          shape: FilterShape.cone,
          height: 1000,
          capsHeight: 35)), isFalse);
      expect(valid(const CartridgeSize(
          name: 'Y1',
          shape: FilterShape.cone,
          height: 1000,
          capsHeight: 35,
          dOutTop: 338,
          dOutBottom: 225)), isFalse); // нет dInBottom
      expect(valid(const CartridgeSize(
          name: 'Y2',
          shape: FilterShape.cone,
          height: 1000,
          capsHeight: 35,
          dOutBottom: 225,
          dInBottom: 135.47)), isFalse); // нет dOutTop
      expect(valid(const CartridgeSize(
          name: 'Y3',
          shape: FilterShape.cone,
          height: 1000,
          capsHeight: 35,
          dOutTop: 338,
          dInBottom: 135.47)), isFalse); // нет dOutBottom
    });
  });

  group('JSON', () {
    test('round-trip сохраняет форму, размеры и примечание', () {
      final s = cyl().copyWith(note: 'Стандартный');
      final restored = CartridgeSize.fromJson(
          jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
      expect(restored.name, s.name);
      expect(restored.shape, s.shape);
      expect(restored.note, 'Стандартный');
      expect(sizeMatchesValues(restored, sizeValues(s)), isTrue);
    });
  });
}

/// Копия с заменой полей (только для тестов валидации).
extension on CartridgeSize {
  CartridgeSize copyWith({
    String? name,
    double? height,
    double? capsHeight,
    double? dOut,
    double? dIn,
    double? dOutTop,
    double? dOutBottom,
    double? dInBottom,
    String? note,
  }) =>
      CartridgeSize(
        name: name ?? this.name,
        shape: shape,
        height: height ?? this.height,
        capsHeight: capsHeight ?? this.capsHeight,
        dOut: dOut ?? this.dOut,
        dIn: dIn ?? this.dIn,
        dOutTop: dOutTop ?? this.dOutTop,
        dOutBottom: dOutBottom ?? this.dOutBottom,
        dInBottom: dInBottom ?? this.dInBottom,
        note: note ?? this.note,
      );
}
