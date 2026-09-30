// #160, часть A — охранные тесты: поле «эффективность_мин» не меняет
// JSON записей без значения и справочник прежнего формата.
//
// Файл нарочно не обращается к новому полю: он компилируется и на main,
// где обязан быть зелёным. На JSON записи держатся isModified и
// распознавание примеров (#116) — лишний ключ сломал бы оба.
import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const factoryAssetPath = 'assets/materials_factory.json';

  test('запись без значения: jsonEncode равен литералу прежнего формата', () {
    final m = FilterMaterial(
      name: 'Без эффективности',
      group: 'Своя',
      density: 180,
      t: 0.46,
      perm: 215,
      tMax: 80,
      efficiency: '≥ 99,5',
      hMax: 70,
    );
    // Литерал снят кодом main (625a4eb), а не toJson этой версии.
    const expected = '{"name":"Без эффективности","group":"Своя",'
        '"density":180.0,"t":0.46,"perm":215.0,"tMax":80.0,'
        '"minParticle":"—","efficiency":"≥ 99,5","cleanClass":"—",'
        '"chemResistant":null,"process":"","hMax":70.0,"note":null,'
        '"provenance":{"density":"provisional","t":"provisional",'
        '"perm":"provisional","tMax":"provisional",'
        '"chemResistant":"provisional","cleanClass":"provisional",'
        '"hMax":"provisional"}}';
    expect(jsonEncode(m.toJson()), expected);
    // Круг через JSON без значения — тот же текст.
    expect(jsonEncode(FilterMaterial.fromJson(m.toJson()).toJson()), expected);
  });

  test(
      'справочник прежнего формата читается: заводские записи не '
      'изменены и остаются примерами', () async {
    final dir = Directory.systemTemp.createTempSync('effmin_guard_');
    addTearDown(() => dir.deleteSync(recursive: true));
    CatalogStore<FilterMaterial> makeStore() => CatalogStore<FilterMaterial>(
          factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
          workingFileLoader: () async => File('${dir.path}/materials.json'),
          fromJson: FilterMaterial.fromJson,
          toJson: (m) => m.toJson(),
          nameOf: (m) => m.name,
        );
    // Первый запуск пишет рабочий файл, второй читает его как готовый.
    final first = makeStore();
    await first.load();
    final working = File('${dir.path}/materials.json').readAsStringSync();
    expect('"efficiencyMin"'.allMatches(working), hasLength(17));

    final store = makeStore();
    await store.load();
    expect(store.items, hasLength(18));
    for (final m in store.items) {
      expect(store.isModified(m.name), isFalse, reason: m.name);
      expect(store.isExample(m.name), isTrue, reason: m.name);
    }
    expect(store.exportJson(), first.exportJson());
  });
}
