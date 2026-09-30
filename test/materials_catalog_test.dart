import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Тесты справочника материалов (#22).
///
/// Заводской слой в тестах — настоящий asset assets/materials_factory.json
/// (18 записей Excel 4.11); рабочий файл — во временном каталоге.
void main() {
  const factoryAssetPath = 'assets/materials_factory.json';

  Directory tempDir() =>
      Directory.systemTemp.createTempSync('materials_test_');

  CatalogStore<FilterMaterial> makeStore(Directory dir, {String? factoryJson}) =>
      CatalogStore<FilterMaterial>(
        factoryLoader: () async =>
            factoryJson ?? File(factoryAssetPath).readAsStringSync(),
        workingFileLoader: () async => File('${dir.path}/materials.json'),
        fromJson: FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
      );

  FilterMaterial m704() => FilterMaterial.fromJson(
      (jsonDecode(File(factoryAssetPath).readAsStringSync())
              as Map<String, dynamic>)['items'][0] as Map<String, dynamic>);

  group('первый запуск', () {
    test('рабочий файл — копия заводского, 18 записей', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();

      expect(store.items, hasLength(18));
      expect(
          store.baseVersion,
          (jsonDecode(File(factoryAssetPath).readAsStringSync())
              as Map<String, dynamic>)['version']);
      expect(File('${dir.path}/materials.json').existsSync(), isTrue);

      // Каждая запись рабочего слоя совпадает с заводской.
      for (final m in store.items) {
        expect(store.isBuiltin(m.name), isTrue, reason: m.name);
        expect(store.isModified(m.name), isFalse, reason: m.name);
      }
    });
  });

  group('редактирование заводской записи', () {
    test('пример read-only: update() бросает ArgumentError, asset не тронут',
        () async {
      final dir = tempDir();
      final assetBefore = File(factoryAssetPath).readAsStringSync();
      final store = makeStore(dir);
      await store.load();

      // Variant A: раньше update('М704') правил запись и ставил isModified.
      // По #116 пример нельзя редактировать — update() бросает ArgumentError.
      expect(() => store.update('М704', m704()..perm = 300),
          throwsArgumentError);
      // Значение не изменилось.
      expect(store.find('М704')!.perm, 215);
      // Заводской asset не изменился.
      expect(File(factoryAssetPath).readAsStringSync(), assetBefore);
    });

    test('сброс правленой пользовательской записи с заводским именем '
        'возвращает каноническое значение и метку примера', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();

      // Variant A: раньше update('М704') правил пример напрямую.
      // По #116 правка = вытеснение: remove + add → пользовательская запись.
      await store.remove('М704');
      await store.add(m704()
        ..perm = 300
        ..density = 999);
      expect(store.isExample('М704'), isFalse);
      expect(store.isModified('М704'), isTrue);

      // resetToFactory: имя есть в заводском наборе → каноническое значение
      // И возврат метки примера (#116: «обратная операция к Создать копию»).
      await store.resetToFactory('М704');
      expect(store.isModified('М704'), isFalse);
      expect(store.isExample('М704'), isTrue);
      expect(store.find('М704')!.perm, 215);
      expect(store.find('М704')!.density, 180);
    });

    test('сброс пользовательской записи — ошибка', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      await store.add(FilterMaterial(
          name: 'Свой материал', group: '—', density: 200, t: 0.5, perm: 100));
      expect(() => store.resetToFactory('Свой материал'),
          throwsArgumentError);
    });
  });

  group('дубли имён', () {
    test('дубль без учёта регистра и с пробелами отклоняется валидацией',
        () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();

      for (final dup in ['м704', ' М704', 'М704  ', 'М704 ']) {
        final m = m704()..name = dup;
        final issues = validateMaterial(m,
            nameTaken: (n) => store.nameExists(n, except: null));
        expect(issues.isValid, isFalse, reason: dup);
      }
      // А такое имя — не дубль (другие символы внутри).
      final ok = m704()..name = 'М704 новый';
      expect(
          validateMaterial(ok, nameTaken: (n) => store.nameExists(n)).isValid,
          isTrue);
    });

    test('дубль имени при добавлении — ArgumentError', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final dup = m704()..name = 'м704 ';
      expect(() => store.add(dup), throwsArgumentError);
    });

    test('редактирование без смены имени — не дубль', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final same = m704()..perm = 300;
      final issues = validateMaterial(same,
          nameTaken: (n) => store.nameExists(n, except: 'М704'));
      expect(issues.isValid, isTrue);
    });
  });

  group('валидация диапазонов', () {
    bool valid(FilterMaterial m) =>
        validateMaterial(m, nameTaken: (_) => false).isValid;
    List<String> soft(FilterMaterial m) =>
        validateMaterial(m, nameTaken: (_) => false).warnings;

    FilterMaterial base() => FilterMaterial(
        name: 'Тест', group: '—', density: 200, t: 0.6, perm: 150);

    test('жёсткая: границы включительно, выход — ошибка', () {
      expect(valid(base()..density = 0), isTrue);
      expect(valid(base()..density = 2000), isTrue);
      expect(valid(base()..density = 2001), isFalse);
      expect(valid(base()..density = -1), isFalse);
      expect(valid(base()..t = 5), isTrue);
      expect(valid(base()..t = 5.1), isFalse);
      expect(valid(base()..perm = 2000), isTrue);
      expect(valid(base()..perm = 2001), isFalse);
      expect(valid(base()..tMax = 400), isTrue);
      expect(valid(base()..tMax = 401), isFalse);
      expect(valid(base()..tMax = null), isTrue);
      expect(valid(base()..hMax = 500), isTrue);
      expect(valid(base()..hMax = 501), isFalse);
      expect(valid(base()..hMax = null), isTrue);
      expect(valid(base()..name = '  '), isFalse);
    });

    test('мягкая: подсказка не блокирует сохранение', () {
      expect(soft(base()..t = 2.0), isNotEmpty);
      expect(valid(base()..t = 2.0), isTrue);
      expect(soft(base()..density = 50), isNotEmpty);
      expect(soft(base()..perm = 40), isNotEmpty);
      expect(soft(base()..hMax = 100), isNotEmpty);
      // Типовые значения — без подсказок.
      expect(soft(base()..hMax = 70), isEmpty);
    });
  });

  group('экспорт / импорт', () {
    test('round-trip «заменить полностью» даёт идентичный справочник',
        () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      // Немного «жизни»: правка (вытеснение), скрытие, пользовательская запись.
      // Variant A: раньше update('М704') правил пример напрямую.
      // По #116 пример read-only → правка = вытеснение (remove + add).
      await store.remove('М704');
      await store.add(m704()..perm = 300);
      await store.remove('М706'); // example → вытеснить (удалить из _items)
      await store.add(FilterMaterial(
          name: 'Свой', group: '—', density: 200, t: 0.5, perm: 100));
      final exported = store.exportJson();

      final dir2 = tempDir();
      final store2 = makeStore(dir2);
      await store2.load();
      await store2.importJson(exported);

      final a = jsonDecode(exported) as Map<String, dynamic>;
      final b = jsonDecode(store2.exportJson()) as Map<String, dynamic>;
      expect(b['items'], a['items']);
      expect((b['hidden'] as List).toSet(), (a['hidden'] as List).toSet());
      expect(store2.isModified('М704'), isTrue);
      // Variant A: раньше isHidden('М706') был true (builtin скрывался).
      // По #116 example при remove() вытесняется из _items и помечается
      // в _hidden — запись удалена из списка, но имя занято (hidden).
      expect(store2.isHidden('М706'), isTrue);
      expect(store2.find('М706'), isNull);
      expect(store2.find('Свой'), isNotNull);
    });
  });

  group('обновление приложения (baseVersion)', () {
    test('новые заводские записи подхватываются, правки не затираются, '
        'нетронутые примеры обновляются до канона', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      // Variant A: раньше update('М706') правил пример напрямую.
      // По #116 правка = вытеснение: remove + add → пользовательская запись.
      await store.remove('М706');
      await store.add(m704()
        ..name = 'М706'
        ..perm = 500); // правка пользователя
      await store.remove('М709'); // пример → вытеснен (удалён из _items)

      // «Обновление»: заводской слой версии 2 — изменён М704 и добавлен новый.
      final factoryV2 =
          jsonDecode(File(factoryAssetPath).readAsStringSync())
              as Map<String, dynamic>;
      final nextVersion = (factoryV2['version'] as int) + 1;
      factoryV2['version'] = nextVersion;
      final items = factoryV2['items'] as List<dynamic>;
      (items[0] as Map<String, dynamic>)['perm'] = 999; // М704 в заводском
      items.add(m704()
          .copy()
          .toJson()
        ..['name'] = 'НовыйЗаводской');

      final store2 = makeStore(dir, factoryJson: jsonEncode(factoryV2));
      await store2.load();

      expect(store2.baseVersion, nextVersion);
      // Новая запись появилась.
      expect(store2.find('НовыйЗаводской'), isNotNull);
      // Variant A: было hasLength(18) = 19 − 1 скрытый.
      // По #116 вытесненный пример помечается в _hidden и не воскресает
      // при обновлении: 18 − М709 (вытеснен, скрыт) + НовыйЗаводской = 18.
      expect(store2.items, hasLength(18));
      // Правка пользователя не затёрта.
      expect(store2.find('М706')!.perm, 500);
      expect(store2.isModified('М706'), isTrue);
      // Variant A: было expect(perm, 215) — «изменение заводского М704 НЕ
      // подтягивается автоматически». По #116 нетронутый пример ОБЯЗАН стать
      // 999 — исправления справочника доезжают до пользователя (главный
      // выигрыш задачи).
      expect(store2.find('М704')!.perm, 999);
      // Вытесненный пример не воскресает при обновлении.
      expect(store2.find('М709'), isNull);
      expect(store2.isHidden('М709'), isTrue);
    });
  });

  group('удаление', () {
    test('custom — насовсем, builtin — скрыть, сброс раскрывает', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();

      await store.add(FilterMaterial(
          name: 'Временный', group: '—', density: 200, t: 0.5, perm: 100));
      await store.remove('Временный');
      expect(store.find('Временный'), isNull);

      await store.remove('М704');
      expect(store.items.where((m) => m.name == 'М704'), isEmpty);
      expect(store.isHidden('М704'), isTrue);
      // Заводской слой не тронут: сброс возвращает запись.
      await store.resetToFactory('М704');
      expect(store.find('М704'), isNotNull);
      expect(store.isHidden('М704'), isFalse);
      expect(store.isModified('М704'), isFalse);
    });
  });

  group('типы полей', () {
    test('minParticle и efficiency остаются строками после load/save/load',
        () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      // Variant A: раньше update('М704') форсировал save.
      // По #116 пример read-only — save форсируем добавлением/удалением
      // пользовательской записи.
      await store.add(FilterMaterial(
          name: 'Временный', group: '—', density: 200, t: 0.5, perm: 100));
      await store.remove('Временный');

      final store2 = makeStore(dir);
      await store2.load();
      final aramid = store2.find('Арамид')!;
      expect(aramid.minParticle, isA<String>());
      expect(aramid.minParticle, '5');
      expect(aramid.efficiency, isA<String>());
      expect(aramid.efficiency, '≥ 99,5');
      expect(store2.find('М704')!.efficiency, '13');
      expect(store2.find('М704')!.minParticle, '0,3–0,4');
      // chemResistant: «—» → null (Ручной ввод).
      expect(store2.find('Ручной ввод')!.chemResistant, isNull);
    });

    test('метки достоверности: hMax — fieldVerified с объектом и датой',
        () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final m = store.find('М704')!;
      expect(m.provenance['hMax']!.tag, Provenance.fieldVerified);
      expect(m.provenance['hMax']!.object, isNotNull);
      expect(m.provenance['hMax']!.date, isNotNull);
      expect(m.provenance['perm']!.tag, Provenance.passport);
    });
  });

  group('снимок материала и воспроизводимость расчёта', () {
    CalcInputs inputsFromSnapshot(MaterialSnapshot s) => CalcInputs(
          shape: FilterShape.cylinder,
          mode: CalcMode.byBeta,
          height: 600,
          dOut: 400,
          dIn: 260,
          beta: 7,
          capsHeight: 35,
          gap: 2,
          flow: 600,
          workMode: WorkMode.pulse,
          dustNorm: 1.0,
          thickness: s.t,
          permeability: s.perm,
          mediaDensity: s.density,
          hMax: s.hMax,
          tMax: s.tMax,
          chemResistant: s.chemResistant,
        );

    test('расчёт из снимка воспроизводится после правки материала', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();

      final snapshot = store.find('М704')!.snapshot();
      final r1 = FilterCalculator.calculate(inputsFromSnapshot(snapshot));
      // Снимок заводского М704 даёт эталон ядра 2.0 (Excel Цилиндр_β 4.11).
      expect(r1.pressureDropTotal, closeTo(30.828193865530036, 1e-9));
      expect(r1.mediaMass, closeTo(1.78433262026065, 1e-9));

      // Правка справочника не влияет на расчёт из снимка.
      // Variant A: раньше update('М704') правил пример напрямую.
      // По #116 правка = вытеснение: remove + add → пользовательская запись.
      await store.remove('М704');
      await store.add(m704()
        ..perm = 300
        ..density = 999);
      final r2 = FilterCalculator.calculate(inputsFromSnapshot(snapshot));
      expect(r2.pressureDropTotal, r1.pressureDropTotal);
      expect(r2.mediaMass, r1.mediaMass);

      // А новый снимок правленой записи даёт другой результат.
      final r3 = FilterCalculator.calculate(
          inputsFromSnapshot(store.find('М704')!.snapshot()));
      expect(r3.pressureDropTotal, isNot(r1.pressureDropTotal));
    });

    test('снимок сериализуется (для истории/отчёта)', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final s = store.find('Super Material GF0913')!.snapshot();
      final restored = MaterialSnapshot.fromJson(
          jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
      expect(restored, s);
    });
  });
}
