import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Тесты справочника пыли (#23).
///
/// Заводской слой — настоящий asset assets/dust_factory.json
/// (13 записей Excel 4.11, лист «Пыль»); рабочий файл — во временном каталоге.
void main() {
  const eps = 1e-9;
  const factoryAssetPath = 'assets/dust_factory.json';

  Directory tempDir() => Directory.systemTemp.createTempSync('dust_test_');

  CatalogStore<DustType> makeStore(Directory dir, {String? factoryJson}) =>
      CatalogStore<DustType>(
        factoryLoader: () async =>
            factoryJson ?? File(factoryAssetPath).readAsStringSync(),
        workingFileLoader: () async => File('${dir.path}/dust.json'),
        fromJson: DustType.fromJson,
        toJson: (d) => d.toJson(),
        nameOf: (d) => d.name,
      );

  group('загрузка', () {
    test('13 записей из Excel 4.11', () async {
      final store = makeStore(tempDir());
      await store.load();

      expect(store.items, hasLength(13));
      expect(store.find('Порошковая окраска')!.vNorm, closeTo(1.0, eps));
      expect(store.find('Роботизированная сварка, непрерывно')!.vNorm,
          closeTo(0.55, eps));
      expect(store.find('Лазер / плазма / газовая резка')!.vNorm,
          closeTo(0.75, eps));
      expect(store.find('Ручная сварка')!.vNorm, closeTo(0.9, eps));
      expect(store.find('Ручной ввод')!.vNorm, closeTo(1.0, eps));
      for (final d in store.items) {
        expect(store.isBuiltin(d.name), isTrue, reason: d.name);
        expect(store.isModified(d.name), isFalse, reason: d.name);
      }
    });

    test('метки достоверности: сварка/резка — документированный источник, '
        'остальные — предварительные', () async {
      final store = makeStore(tempDir());
      await store.load();

      const documented = {
        'Ручная сварка',
        'Роботизированная сварка, непрерывно',
        'Лазер / плазма / газовая резка',
      };
      var passportCount = 0;
      var provisionalCount = 0;
      for (final d in store.items) {
        if (documented.contains(d.name)) {
          // Отраслевые публикации (Camfil, PORVOO — источники в note)
          // НЕ provisional: passport как «документированный источник».
          expect(d.provenance!.tag, Provenance.passport, reason: d.name);
          expect(d.note, isNotNull, reason: d.name); // источник указан
          passportCount++;
        } else {
          expect(d.provenance!.tag, Provenance.provisional, reason: d.name);
          provisionalCount++;
        }
      }
      expect(passportCount, 3);
      expect(provisionalCount, 10);
    });
  });

  group('норма и режимы расчёта', () {
    // Геометрия эталона Цилиндр_β 4.11 (#21), материал М704.
    CalcInputs inputs(WorkMode mode, double? dustNorm) => CalcInputs(
          shape: FilterShape.cylinder,
          mode: CalcMode.byBeta,
          height: 600,
          dOut: 400,
          dIn: 260,
          beta: 7,
          capsHeight: 35,
          gap: 2,
          flow: 600,
          workMode: mode,
          dustNorm: dustNorm,
          thickness: 0.46,
          permeability: 215,
          constructionC: 135,
        );

    test('норма применяется только в импульсном режиме', () async {
      final store = makeStore(tempDir());
      await store.load();
      final norm =
          dustNormOr(store.items, 'Роботизированная сварка, непрерывно');
      expect(norm, closeTo(0.55, eps));

      // Импульс: v_доп = min(byPressure 0.9967, норма 0.55) = 0.55.
      final pulse = FilterCalculator.calculate(inputs(WorkMode.pulse, norm));
      expect(pulse.velocityAllowed, closeTo(0.55, eps));
      expect(pulse.velocityStatus, CheckStatus.notApplicable);

      // Статика: норма игнорируется, v_доп = byPressure.
      final static_ =
          FilterCalculator.calculate(inputs(WorkMode.static_, norm));
      expect(static_.velocityAllowed, closeTo(0.9966520731393252, eps));
      expect(static_.velocityStatus, CheckStatus.ok);
    });

    test('тип не найден → 1.2, а не снятие ограничения', () async {
      final store = makeStore(tempDir());
      await store.load();

      expect(dustNormOr(store.items, 'Несуществующая пыль'),
          closeTo(kDustNormFallback, eps));
      expect(dustNormOr(store.items, null), closeTo(1.2, eps));

      // Скрытая (удалённая) запись — тоже «не найдена».
      await store.remove('Порошковая окраска');
      expect(dustNormOr(store.items, 'Порошковая окраска'),
          closeTo(1.2, eps));

      // Через движок: dustNorm null → подставляется 1.2 (поведение #21).
      // byPressure 0.9967 < 1.2 → лимит по ΔP₀.
      final r = FilterCalculator.calculate(inputs(WorkMode.pulse, null));
      expect(r.velocityAllowed, closeTo(0.9966520731393252, eps));
      // С высоким допуском ΔP₀ (byPressure 2.6577) → потолок 1.2.
      final r2 = FilterCalculator.calculate(CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        flow: 600,
        workMode: WorkMode.pulse,
        dpAllowed: 400,
        permeability: 215,
        constructionC: 135,
      ));
      expect(r2.velocityAllowed, closeTo(1.2, eps));
    });
  });

  group('валидация', () {
    DustType base() => DustType(name: 'Тест', character: '—', vNorm: 1.0);

    test('диапазон v_норма 0.2–3.0 включительно', () {
      bool valid(DustType d) =>
          validateDustType(d, nameTaken: (_) => false).errors.isEmpty;
      expect(valid(base()..vNorm = 0.2), isTrue);
      expect(valid(base()..vNorm = 3.0), isTrue);
      expect(valid(base()..vNorm = 0.19), isFalse);
      expect(valid(base()..vNorm = 3.01), isFalse);
      expect(valid(base()..vNorm = -1), isFalse);
      expect(valid(base()..name = '  '), isFalse);
    });

    test('дубль имени без учёта регистра и пробелов отклоняется', () async {
      final store = makeStore(tempDir());
      await store.load();
      for (final dup in ['порошковая окраска', ' Порошковая окраска ']) {
        final d = base()..name = dup;
        expect(
            validateDustType(d, nameTaken: (n) => store.nameExists(n))
                .errors
                .isEmpty,
            isFalse,
            reason: dup);
      }
      final dup = base()..name = 'ПОРОШКОВАЯ ОКРАСКА ';
      expect(() => store.add(dup), throwsArgumentError);
    });
  });

  group('переиспользование хранилища', () {
    test('CRUD/скрытие/сброс/merge — тем же CatalogStore, что у материалов',
        () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();

      // Variant A: раньше update() правил заводскую запись напрямую.
      // По #116 заводская запись-пример read-only → правка = вытеснение:
      // remove + add → пользовательская запись, asset не тронут.
      final assetBefore = File(factoryAssetPath).readAsStringSync();
      await store.remove('Порошковая окраска');
      await store.add(
          DustType(name: 'Порошковая окраска', character: '—', vNorm: 0.9));
      expect(store.isModified('Порошковая окраска'), isTrue);
      expect(File(factoryAssetPath).readAsStringSync(), assetBefore);

      // Правка переживает перезагрузку.
      final store2 = makeStore(dir);
      await store2.load();
      expect(store2.find('Порошковая окраска')!.vNorm, closeTo(0.9, eps));
      expect(store2.isModified('Порошковая окраска'), isTrue);

      // Сброс к заводскому: имя в заводском наборе → канон + метка примера.
      await store2.resetToFactory('Порошковая окраска');
      expect(store2.find('Порошковая окраска')!.vNorm, closeTo(1.0, eps));
      expect(store2.isModified('Порошковая окраска'), isFalse);

      // Custom удаляется насовсем, builtin скрывается.
      await store2.add(DustType(name: 'Своя пыль', character: '—', vNorm: 1.5));
      await store2.remove('Своя пыль');
      expect(store2.find('Своя пыль'), isNull);
      await store2.remove('Сажа / уголь / возгоны');
      // Variant A: раньше isHidden был true (builtin скрывался).
      // По #116 example при remove() вытесняется из _items и помечается
      // в _hidden — find() возвращает null.
      expect(store2.isHidden('Сажа / уголь / возгоны'), isTrue);
      expect(store2.items, hasLength(12));

      // Merge по baseVersion: подхват новой заводской записи.
      final factoryV2 = jsonDecode(assetBefore) as Map<String, dynamic>;
      factoryV2['version'] = 2;
      (factoryV2['items'] as List<dynamic>).add(
          DustType(name: 'Новая пыль', character: '—', vNorm: 0.7).toJson());
      final store3 = makeStore(dir, factoryJson: jsonEncode(factoryV2));
      await store3.load();
      expect(store3.baseVersion, 2);
      expect(store3.find('Новая пыль'), isNotNull);
      // Скрытие и правки не затёрты.
      expect(store3.isHidden('Сажа / уголь / возгоны'), isTrue);
      expect(store3.find('Порошковая окраска')!.vNorm, closeTo(1.0, eps));
    });

    test('round-trip экспорт-импорт', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      // Variant A: раньше update() правил заводскую запись напрямую.
      // По #116 пример read-only → правка = вытеснение (remove + add).
      await store.remove('Ручная сварка');
      await store.add(
          DustType(name: 'Ручная сварка', character: '—', vNorm: 0.65));
      await store.remove('Зерно / мука / пищевая');
      final exported = store.exportJson();

      final store2 = makeStore(tempDir());
      await store2.load();
      await store2.importJson(exported);

      final a = jsonDecode(exported) as Map<String, dynamic>;
      final b = jsonDecode(store2.exportJson()) as Map<String, dynamic>;
      expect(b['items'], a['items']);
      expect((b['hidden'] as List).toSet(), (a['hidden'] as List).toSet());
      expect(store2.isModified('Ручная сварка'), isTrue);
      expect(store2.isHidden('Зерно / мука / пищевая'), isTrue);
    });
  });
}
