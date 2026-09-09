/// Находка №1 аудита #104: NaN через вставку из буфера в поля без
/// строгого форматтера (справочники материалов/пыли, настройки).
///
/// `double.tryParse('NaN')` возвращает NaN; сравнения с NaN всегда false,
/// поэтому диапазонные проверки его пропускали. Дальше значение ложилось
/// в `_items` хранилища, `jsonEncode(NaN)` бросал при сохранении — запись
/// оставалась в памяти, а `isModified()` ронял build списка: порча данных
/// + падение экрана.
///
/// Каждый тест красный до правки валидаторов (#104).
library;

import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';

FilterMaterial _material(double density) => FilterMaterial(
    name: 'Тест', group: '—', density: density, t: 0.5, perm: 200);

void main() {
  group('validateMaterial отклоняет нефинитные значения', () {
    test('NaN в плотности', () {
      final issues =
          validateMaterial(_material(double.nan), nameTaken: (_) => false);
      expect(issues.isValid, isFalse);
    });
    test('Infinity в плотности', () {
      final issues = validateMaterial(_material(double.infinity),
          nameTaken: (_) => false);
      expect(issues.isValid, isFalse);
    });
    test('NaN в опциональных tMax / hMax', () {
      final m = _material(180)
        ..tMax = double.nan
        ..hMax = double.nan;
      final issues = validateMaterial(m, nameTaken: (_) => false);
      expect(issues.isValid, isFalse);
    });
    test('конечные значения по-прежнему проходят', () {
      final issues =
          validateMaterial(_material(180), nameTaken: (_) => false);
      expect(issues.isValid, isTrue);
    });
  });

  group('validateDustType отклоняет нефинитную норму', () {
    test('NaN', () {
      final d = DustType(name: 'Пыль', character: '—', vNorm: double.nan);
      final (errors: e, warnings: _) =
          validateDustType(d, nameTaken: (_) => false);
      expect(e, isNotEmpty);
    });
    test('Infinity', () {
      final d =
          DustType(name: 'Пыль', character: '—', vNorm: double.infinity);
      final (errors: e, warnings: _) =
          validateDustType(d, nameTaken: (_) => false);
      expect(e, isNotEmpty);
    });
  });

  group('validateVelocityCeiling отклоняет нефинитную нагрузку', () {
    test('NaN не проходит валидацию', () {
      expect(validateVelocityCeiling(double.nan), isNotNull);
    });
    test('Infinity не проходит валидацию', () {
      expect(validateVelocityCeiling(double.infinity), isNotNull);
    });
  });

  group('хранилище не портится нефинитной записью (#104)', () {
    late Directory tmp;
    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('nonfinite_test');
    });
    tearDown(() async {
      await tmp.delete(recursive: true);
    });

    CatalogStore<FilterMaterial> store() => CatalogStore(
          factoryLoader: () async => '{"version": 1, "items": []}',
          workingFileLoader: () async => File('${tmp.path}/materials.json'),
          fromJson: FilterMaterial.fromJson,
          toJson: (m) => m.toJson(),
          nameOf: (m) => m.name,
        );

    test('AppSettings.setVelocityCeiling(NaN) — ArgumentError, файл цел',
        () async {
      final s = AppSettings(
          fileLoader: () async => File('${tmp.path}/settings.json'));
      await s.setVelocityCeiling(1.5);
      // До правки: validateVelocityCeiling(NaN) == null → NaN ложился в
      // состояние, jsonEncode(NaN) бросал JsonUnsupportedObjectError.
      expect(() => s.setVelocityCeiling(double.nan), throwsArgumentError);
      expect(s.velocityCeiling, 1.5); // состояние не отравлено
    });

    test('catalog.add с NaN-записью отклоняется ДО мутации _items', () async {
      // До правки: запись ложилась в _items, jsonEncode(NaN) бросал уже
      // в _save — справочник нельзя было сохранить вовсе (порча данных).
      final c = store();
      await c.load();
      await c.add(_material(180)); // контрольная валидная запись
      expect(() => c.add(_material(double.nan)), throwsArgumentError);
      expect(c.items.length, 1); // NaN-запись не попала в хранилище
      expect(c.items.single.name, 'Тест');
      // Хранилище осталось работоспособным: повторное сохранение пишется.
      await c.add(_material(200)..name = 'Второй');
      expect(c.items.length, 2);
    });
  });
}
