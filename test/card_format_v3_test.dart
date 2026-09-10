import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/atomic_write.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Формат карточки v3 (#106, часть 1 — идентичность): несущий
/// formatVersion (читается и пишется обратно не ниже исходного),
/// незнакомые ключи не теряются, стабильный id: выдаётся один раз,
/// не меняется при переименовании и перезаписи.
///
/// Проверки — на ЛИТЕРАЛАХ, не на константах прода: тест, сверяющий
/// kFormatVersion с kFormatVersion, не проверяет ничего.
void main() {
  group('formatVersion — несущий (#106)', () {
    test('toJson пишет версию 3 (литерал) и id', () {
      final c = ProductCard(name: 'ФВ', modeIndex: 0, values: const {});
      final json = c.toJson();
      expect(json['formatVersion'], 3); // литерал, не kFormatVersion
      expect(json['id'], c.id);
    });

    test('чужой JSON формата 2 (литеральная карта, без id): читается, '
        'получает id, sourceFormatVersion == 2', () {
      final c = ProductCard.fromJson({
        'formatVersion': 2,
        'name': 'ФВ-450',
        'modeIndex': 1,
        'shape': 'cone',
        'entry': 'count',
        'values': <String, dynamic>{'height': 1000},
        'photos': <String>['ph_1.jpg'],
        'createdAt': '2026-08-30T12:00:00.000',
      });
      expect(c.name, 'ФВ-450');
      expect(c.shapeEnum, FilterShape.cone);
      expect(c.entryEnum, CardEntry.count);
      expect(c.id, isNotEmpty); // id выдан при чтении
      expect(c.sourceFormatVersion, 2);
      // Обратная запись — уже с id и версией 3.
      final json = c.toJson();
      expect(json['formatVersion'], 3);
      expect(json['id'], c.id);
    });

    test('JSON формата 1 (без formatVersion): sourceFormatVersion == 1',
        () {
      final c = ProductCard.fromJson({
        'name': 'Старая',
        'modeIndex': 0,
        'values': <String, dynamic>{},
      });
      expect(c.sourceFormatVersion, 1);
      expect(c.id, isNotEmpty);
      expect(c.toJson()['formatVersion'], 3);
    });

    test('карточка из будущей версии: обратная запись пишет ЕЁ версию, '
        'а не свою; незнакомые ключи не теряются', () {
      final c = ProductCard.fromJson({
        'formatVersion': 9,
        'name': 'Будущая',
        'modeIndex': 0,
        'shape': 'obround',
        'values': <String, dynamic>{},
        'futureField': {'nested': true},
      });
      expect(c.sourceFormatVersion, 9);
      final json = c.toJson();
      // Сборка 2.3 не штампует «3» на карточке, несущей поля версии 9.
      expect(json['formatVersion'], 9);
      expect(json['futureField'], {'nested': true});
    });

    test('незнакомый ключ переживает fromJson → toJson', () {
      final c = ProductCard.fromJson({
        'name': 'X',
        'modeIndex': 0,
        'values': <String, dynamic>{},
        'foo': 1,
      });
      expect(c.extra, {'foo': 1});
      expect(c.toJson()['foo'], 1);
    });
  });

  group('стабильный id (#106)', () {
    test('две новые карточки получают разные id', () {
      final a = ProductCard(name: 'A', modeIndex: 0, values: const {});
      final b = ProductCard(name: 'B', modeIndex: 0, values: const {});
      expect(a.id, isNot(b.id));
    });

    test('переименование не меняет id; фото и комментарий сохраняются',
        () {
      final c = ProductCard(
        name: 'ФВ-450',
        modeIndex: 0,
        values: const {},
        photos: const ['ph_1.jpg'],
        comment: 'Завод «Север»',
      );
      final renamed = c.copyWith(name: 'ФВ-450М');
      expect(renamed.id, c.id);
      expect(renamed.name, 'ФВ-450М');
      expect(renamed.photos, ['ph_1.jpg']);
      expect(renamed.comment, 'Завод «Север»');
    });

    test('round-trip сохраняет id', () {
      final c = ProductCard(name: 'ФВ', modeIndex: 0, values: const {});
      final restored = ProductCard.fromJson(
          jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
      expect(restored.id, c.id);
      expect(restored.sourceFormatVersion, 3);
    });
  });

  group('миграция при загрузке (#106): id выдаётся один раз', () {
    late Directory dir;
    late File file;
    var writes = 0;

    CatalogStore<ProductCard> store({AtomicWriter? writer}) =>
        CatalogStore<ProductCard>(
          factoryLoader: () async => '{"version":1,"sizes":[]}',
          workingFileLoader: () async => file,
          fromJson: ProductCard.fromJson,
          toJson: (c) => c.toJson(),
          nameOf: (c) => c.name,
          factoryItemsKey: 'sizes',
          needsWorkingResave: (j) => j['id'] == null,
          writer: writer ??
              (f, contents) async {
                writes++;
                await writeTextFileAtomic(f, contents);
              },
        );

    setUp(() {
      dir = Directory.systemTemp.createTempSync('cfv3_');
      file = File('${dir.path}/cards.json');
      writes = 0;
    });
    tearDown(() async => dir.delete(recursive: true));

    test('файл формата 2: загрузка выдаёт id и сохраняет (ровно одна '
        'запись); повторная загрузка id не меняет (идемпотентно)',
        () async {
      file.writeAsStringSync(jsonEncode({
        'baseVersion': 1,
        'items': [
          {
            'formatVersion': 2,
            'name': 'ФВ-450',
            'modeIndex': 0,
            'shape': 'cylinder',
            'entry': 'beta',
            'values': <String, dynamic>{},
            'createdAt': '2026-08-30T12:00:00.000',
          },
        ],
        'hidden': <String>[],
      }));
      final s1 = store();
      await s1.load();
      expect(s1.loadError, isNull);
      final id1 = s1.items.single.id;
      expect(id1, isNotEmpty);
      // Факт записи, а не содержимое (ревью #112): перезапись
      // идентичным содержимым не считается отсутствием миграции.
      expect(writes, 1);
      // Файл перезаписан с id и версией 3.
      final onDisk = (jsonDecode(file.readAsStringSync())
          as Map<String, dynamic>)['items'] as List<dynamic>;
      expect((onDisk.single as Map<String, dynamic>)['id'], id1);
      expect((onDisk.single as Map<String, dynamic>)['formatVersion'], 3);
      // Повторная загрузка — тот же id, новых не выдаётся.
      final s2 = store();
      await s2.load();
      expect(s2.items.single.id, id1);
      expect(writes, 1); // вторая загрузка не писала
    });

    test('файл с id: загрузка ничего не перезаписывает (0 записей)',
        () async {
      final c = ProductCard(name: 'ФВ', modeIndex: 0, values: const {});
      file.writeAsStringSync(jsonEncode({
        'baseVersion': 1,
        'items': [c.toJson()],
        'hidden': <String>[],
      }));
      final s = store();
      await s.load();
      expect(s.items.single.id, c.id);
      expect(writes, 0); // факт: writer не вызывался
    });

    test('отказ записи при миграции id (ревью #112): load() завершается '
        'штатно, ошибка — в saveError (loadError не тронут), данные '
        'в памяти', () async {
      file.writeAsStringSync(jsonEncode({
        'baseVersion': 1,
        'items': [
          {
            'formatVersion': 2,
            'name': 'ФВ-450',
            'modeIndex': 0,
            'values': <String, dynamic>{},
          },
        ],
        'hidden': <String>[],
      }));
      final s = store(writer: (f, contents) async =>
          throw const FileSystemException('диск переполнен'));
      await s.load(); // не отклоняется
      expect(s.isLoaded, isTrue);
      expect(s.items, isNotEmpty); // карточки прочитаны в память
      expect(s.items.single.id, isNotEmpty);
      // Поля разведены: «не читается» ≠ «не записался» (ревью #112).
      expect(s.loadError, isNull);
      expect(s.saveError, isNotNull);
      expect(s.saveError, contains('Идентификаторы карточек будут '
          'выданы заново при следующем запуске'));
    });
  });
}
