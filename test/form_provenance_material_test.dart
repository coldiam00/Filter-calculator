// #166: ручная правка числа в форме материала снимает метку достоверности
// этого поля — по тому же правилу, что импорт Excel (#159,
// resolveMaterialProvenance). База сравнения — запись, с которой форма
// открыта (existing ?? basedOn), а не поиск по имени при сохранении.
// Новая запись из формы «Новый» — все поля provisional, как и раньше.
//
// Все тесты ходят через форму: ввод в поле → «Сохранить» → запись в
// справочнике. Метки сравниваются целиком (toJson: тег + объект + дата).
import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/ui/materials_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const factoryAssetPath = 'assets/materials_factory.json';

  /// Метки М704 в заводском справочнике (5 passport + hMax fieldVerified).
  const m704Marks = <String, Object>{
    'density': 'passport',
    't': 'passport',
    'perm': 'passport',
    'tMax': 'passport',
    'chemResistant': 'passport',
    'cleanClass': 'passport',
    'hMax': {
      'tag': 'fieldVerified',
      'object': 'Гофровочное оборудование',
      'date': '19.08.2026',
    },
  };

  Map<String, Object> marks(FilterMaterial m) =>
      {for (final e in m.provenance.entries) e.key: e.value.toJson()};

  /// Справочник, где заводские записи — не примеры (examples: []), то есть
  /// редактируются формой; [extra] — дополнительные записи рабочего файла.
  Future<CatalogStore<FilterMaterial>> seededStore(WidgetTester tester,
      {List<Map<String, dynamic>> extra = const []}) async {
    final dir = Directory.systemTemp.createTempSync('form166_mat_');
    final factory = jsonDecode(File(factoryAssetPath).readAsStringSync())
        as Map<String, dynamic>;
    File('${dir.path}/materials.json').writeAsStringSync(jsonEncode({
      'baseVersion': factory['version'],
      'items': [...factory['items'] as List<dynamic>, ...extra],
      'hidden': <String>[],
      'examples': <String>[],
      'examplesRemoved': true,
    }));
    final store = CatalogStore<FilterMaterial>(
      factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
      workingFileLoader: () async => File('${dir.path}/materials.json'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
    await tester.runAsync(() => store.load());
    return store;
  }

  Future<void> openForm(WidgetTester tester, Widget form) async {
    // Кнопка «Сохранить» — внизу ленивого ListView: окно под весь формуляр.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: form));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextField, label);

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
  }

  const nameLabel = 'Название (ключ, уникально)';
  const densityLabel = 'Плотность, г/м² (0–2000)';
  const permLabel = 'Проницаемость P, л/(м²·с) (0–2000)';
  const hMaxLabel = 'H_max гофры, мм (0–500, можно пусто)';
  const noteLabel = 'Примечание';

  group('правка записи', () {
    testWidgets('T1: изменена только плотность → density provisional, '
        'остальные 6 меток прежние', (tester) async {
      final store = await seededStore(tester);
      final src = store.find('М704')!;
      expect(marks(src), m704Marks);

      await openForm(
          tester, MaterialEditScreen(catalog: store, existing: src));
      await tester.enterText(field(densityLabel), '200');
      await save(tester);

      final m = store.find('М704')!;
      expect(m.density, 200);
      expect(marks(m), {...m704Marks, 'density': 'provisional'});
    });

    testWidgets('T2a (охранный): изменено только примечание → все 7 меток '
        'прежние', (tester) async {
      final store = await seededStore(tester);
      await openForm(tester,
          MaterialEditScreen(catalog: store, existing: store.find('М704')));
      await tester.enterText(field(noteLabel), 'своё примечание');
      await save(tester);

      final m = store.find('М704')!;
      expect(m.note, 'своё примечание');
      expect(marks(m), m704Marks);
    });

    testWidgets('T2b: изменён hMax → provisional без объекта и даты',
        (tester) async {
      final store = await seededStore(tester);
      await openForm(tester,
          MaterialEditScreen(catalog: store, existing: store.find('М704')));
      await tester.enterText(field(hMaxLabel), '80');
      await save(tester);

      final m = store.find('М704')!;
      expect(m.hMax, 80);
      expect(marks(m), {...m704Marks, 'hMax': 'provisional'});
    });

    testWidgets('T3 (охранный): открыть и сохранить без правок запись с '
        "cleanClass '' и пустыми tMax/hMax/chemResistant → метки прежние",
        (tester) async {
      const passport = {
        'density': 'passport',
        't': 'passport',
        'perm': 'passport',
        'tMax': 'passport',
        'chemResistant': 'passport',
        'cleanClass': 'passport',
        'hMax': 'passport',
      };
      final store = await seededStore(tester, extra: [
        {
          'name': 'Пустые поля',
          'group': 'Своя',
          // Числа, у которых текст поля и разбор должны сойтись точно.
          'density': 123.45,
          't': 0.30000000000000004,
          'perm': 0.1,
          'tMax': null,
          'minParticle': '—',
          'efficiency': '—',
          'cleanClass': '',
          'chemResistant': null,
          'process': '',
          'hMax': null,
          'note': null,
          'provenance': passport,
        },
      ]);
      final src = store.find('Пустые поля')!;
      expect(src.cleanClass, '');

      await openForm(
          tester, MaterialEditScreen(catalog: store, existing: src));
      await save(tester);

      final m = store.find('Пустые поля')!;
      // Форма нормализует пустой класс: ловушка '' против '—' задействована.
      expect(m.cleanClass, '—');
      expect(m.t, 0.30000000000000004);
      expect(marks(m), passport);
    });

    testWidgets('T5 (охранный): переименование М704 → «М704-свой», числа те '
        'же → метки прежние', (tester) async {
      final store = await seededStore(tester);
      await openForm(tester,
          MaterialEditScreen(catalog: store, existing: store.find('М704')));
      await tester.enterText(field(nameLabel), 'М704-свой');
      await save(tester);

      final m = store.find('М704-свой')!;
      expect(marks(m), m704Marks);
    });

    testWidgets('T7: у записи нет ключа метки поля; правка другого поля → '
        'ключ не появляется', (tester) async {
      final store = await seededStore(tester, extra: [
        {
          'name': 'Без части меток',
          'group': 'Своя',
          'density': 150,
          't': 0.5,
          'perm': 100,
          'tMax': 90,
          'minParticle': '—',
          'efficiency': '—',
          'cleanClass': 'G4',
          'chemResistant': true,
          'process': '',
          'hMax': 60,
          'note': null,
          // tMax, chemResistant, cleanClass, hMax — «не указано».
          'provenance': {
            'density': 'passport',
            't': 'passport',
            'perm': 'passport',
          },
        },
      ]);
      await openForm(
          tester,
          MaterialEditScreen(
              catalog: store, existing: store.find('Без части меток')));
      await tester.enterText(field(densityLabel), '160');
      await save(tester);

      final m = store.find('Без части меток')!;
      expect(m.density, 160);
      expect(marks(m), {
        'density': 'provisional',
        't': 'passport',
        'perm': 'passport',
      });
    });
  });

  group('создать на основе', () {
    testWidgets('T4a (охранный): без правок чисел → у копии метки источника',
        (tester) async {
      final store = await seededStore(tester);
      await openForm(tester,
          MaterialEditScreen(catalog: store, basedOn: store.find('М704')));
      await save(tester);

      expect(marks(store.find('М704 (копия)')!), m704Marks);
      expect(marks(store.find('М704')!), m704Marks);
    });

    testWidgets('T4b: изменена perm → perm provisional, остальные от '
        'источника', (tester) async {
      final store = await seededStore(tester);
      await openForm(tester,
          MaterialEditScreen(catalog: store, basedOn: store.find('М704')));
      await tester.enterText(field(permLabel), '250');
      await save(tester);

      final copy = store.find('М704 (копия)')!;
      expect(copy.perm, 250);
      expect(marks(copy), {...m704Marks, 'perm': 'provisional'});
      expect(marks(store.find('М704')!), m704Marks);
    });

    testWidgets('T8: копия не делит карту меток с источником',
        (tester) async {
      final store = await seededStore(tester);
      final src = store.find('М704')!;
      await openForm(
          tester, MaterialEditScreen(catalog: store, basedOn: src));
      await save(tester);

      final copy = store.find('М704 (копия)')!;
      expect(copy.provenance, isNot(same(src.provenance)));
    });
  });

  testWidgets('G1 (охранный): новый материал из формы «Новый» → все 7 полей '
      'provisional', (tester) async {
    final store = await seededStore(tester);
    await openForm(tester, MaterialEditScreen(catalog: store));
    await tester.enterText(field(nameLabel), 'Ручной новый');
    await tester.enterText(field(densityLabel), '150');
    await save(tester);

    final m = store.find('Ручной новый')!;
    expect(marks(m), {for (final f in kProvenanceFields) f: 'provisional'});
  });
}
