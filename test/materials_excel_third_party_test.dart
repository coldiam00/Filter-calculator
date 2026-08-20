import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/material_excel.dart';
import 'package:flutter_test/flutter_test.dart';

/// Импорт .xlsx от сторонних писателей (#65): абсолютные Target в rels
/// (openpyxl-стиль) и пустые inline-строки. Фикстуры собраны вручную
/// (Python zipfile), НЕ пакетом excel.
void main() {
  const factoryAssetPath = 'assets/materials_factory.json';

  Directory tempDir() =>
      Directory.systemTemp.createTempSync('materials_xlsx_3rd_');

  CatalogStore<FilterMaterial> makeStore(Directory dir) =>
      CatalogStore<FilterMaterial>(
        factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
        workingFileLoader: () async => File('${dir.path}/materials.json'),
        fromJson: FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
      );

  group('сторонние писатели (#65)', () {
    test('абсолютные Target в rels — импортируется, данные совпадают',
        () async {
      final store = makeStore(tempDir());
      await store.load();
      final bytes = File('test/fixtures/materials_import_abs_target.xlsx')
          .readAsBytesSync();
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.errors, isEmpty);
      expect(preview.items, hasLength(2));
      final m704 = preview.items[0];
      expect(m704.name, 'М704');
      expect(m704.density, 180);
      expect(m704.t, 0.46);
      expect(m704.perm, 999);
      expect(m704.tMax, 80);
      expect(m704.note, isNull);
      final newer = preview.items[1];
      expect(newer.name, 'Новый материал Y');
      expect(newer.chemResistant, isTrue);
      expect(newer.note, 'проверить');
    });

    test('пустые inline-строки — импортируются, пустое = null', () async {
      final store = makeStore(tempDir());
      await store.load();
      final bytes = File('test/fixtures/materials_import_empty_inline.xlsx')
          .readAsBytesSync();
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.errors, isEmpty);
      expect(preview.items, hasLength(2));
      final m705 = preview.items[0];
      expect(m705.name, 'М705');
      expect(m705.density, 190);
      expect(m705.perm, 150);
      // Пустые inline-ячейки обеих форм — опциональные поля = null.
      expect(m705.tMax, isNull);
      expect(m705.note, isNull);
      expect(preview.items[1].name, 'Новый материал Z');
    });

    test('битый файл (не zip) — понятная FormatException, не краш',
        () async {
      final store = makeStore(tempDir());
      await store.load();
      expect(() => parseMaterialsExcel([0, 1, 2, 3, 4, 5], store),
          throwsA(isA<FormatException>()));
    });

    test('zip без xlsx-структуры — понятная FormatException, не краш',
        () async {
      final store = makeStore(tempDir());
      await store.load();
      // Пустой zip (только EOCD-запись): декодеру нечего читать.
      final zip = File('${tempDir().path}/not_xlsx.zip');
      final sink = zip.openWrite();
      sink.add([0x50, 0x4B, 0x05, 0x06]); // EOCD пустого архива
      await sink.close();
      expect(() => parseMaterialsExcel(zip.readAsBytesSync(), store),
          throwsA(isA<FormatException>()));
    });

    test('нормализация идемпотентна: файл нашего экспорта не меняется',
        () async {
      final store = makeStore(tempDir());
      await store.load();
      final bytes = exportMaterialsExcel(store.allItems);
      expect(normalizeXlsx(bytes), bytes);
      // …и круговой импорт работает без нормализации.
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.errors, isEmpty);
    });
  });
}
