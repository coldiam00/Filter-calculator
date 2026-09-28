// #166: ручная правка нормы в форме пыли снимает метку достоверности —
// по тому же правилу, что импорт Excel (#159, resolveDustProvenance):
// сравнивается только vNorm. Запись без метки (null, «не указано») без
// правки нормы остаётся без метки. Новая запись из формы — provisional.
//
// Все тесты ходят через форму: ввод в поле → «Сохранить» → запись в
// справочнике. Метки сравниваются целиком (toJson: тег + объект + дата).
import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/ui/dust_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const factoryAssetPath = 'assets/dust_factory.json';

  /// Справочник, где заводские записи — не примеры (examples: []), то есть
  /// редактируются формой; [extra] — дополнительные записи рабочего файла.
  Future<CatalogStore<DustType>> seededStore(WidgetTester tester,
      {List<Map<String, dynamic>> extra = const []}) async {
    final dir = Directory.systemTemp.createTempSync('form166_dust_');
    final factory = jsonDecode(File(factoryAssetPath).readAsStringSync())
        as Map<String, dynamic>;
    File('${dir.path}/dust.json').writeAsStringSync(jsonEncode({
      'baseVersion': factory['version'],
      'items': [...factory['items'] as List<dynamic>, ...extra],
      'hidden': <String>[],
      'examples': <String>[],
      'examplesRemoved': true,
    }));
    final store = CatalogStore<DustType>(
      factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
      workingFileLoader: () async => File('${dir.path}/dust.json'),
      fromJson: DustType.fromJson,
      toJson: (d) => d.toJson(),
      nameOf: (d) => d.name,
    );
    await tester.runAsync(() => store.load());
    return store;
  }

  Future<void> openForm(WidgetTester tester, Widget form) async {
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

  const nameLabel = 'Процесс / пыль (ключ, уникально)';
  const characterLabel = 'Характер пыли';
  const vNormLabel = 'v_норма, м/мин (0.2–3.0)';
  const noteLabel = 'Примечание';
  const welding = 'Ручная сварка';

  testWidgets('T6a: паспортная запись, изменена vNorm → provisional',
      (tester) async {
    final store = await seededStore(tester);
    expect(store.find(welding)!.provenance?.toJson(), 'passport');

    await openForm(
        tester, DustEditScreen(catalog: store, existing: store.find(welding)));
    await tester.enterText(field(vNormLabel), '1.2');
    await save(tester);

    final d = store.find(welding)!;
    expect(d.vNorm, 1.2);
    expect(d.provenance?.toJson(), 'provisional');
  });

  testWidgets('T6b (охранный): изменено только примечание → passport',
      (tester) async {
    final store = await seededStore(tester);
    await openForm(
        tester, DustEditScreen(catalog: store, existing: store.find(welding)));
    await tester.enterText(field(noteLabel), 'своё примечание');
    await save(tester);

    final d = store.find(welding)!;
    expect(d.note, 'своё примечание');
    expect(d.provenance?.toJson(), 'passport');
  });

  testWidgets('T6c (охранный): изменён только характер → passport',
      (tester) async {
    final store = await seededStore(tester);
    await openForm(
        tester, DustEditScreen(catalog: store, existing: store.find(welding)));
    await tester.enterText(field(characterLabel), 'Свой характер');
    await save(tester);

    final d = store.find(welding)!;
    expect(d.character, 'Свой характер');
    expect(d.provenance?.toJson(), 'passport');
  });

  testWidgets('T7: запись без метки, правка только примечания → метка '
      'по-прежнему null', (tester) async {
    final store = await seededStore(tester, extra: [
      {
        'name': 'Без метки',
        'character': 'Мелкая',
        'vNorm': 1.1,
        'note': null,
        'provenance': null,
      },
    ]);
    expect(store.find('Без метки')!.provenance, isNull);

    await openForm(tester,
        DustEditScreen(catalog: store, existing: store.find('Без метки')));
    await tester.enterText(field(noteLabel), 'своё примечание');
    await save(tester);

    final d = store.find('Без метки')!;
    expect(d.note, 'своё примечание');
    expect(d.provenance, isNull);
  });

  testWidgets('G2 (охранный): новая пыль из формы → provisional',
      (tester) async {
    final store = await seededStore(tester);
    await openForm(tester, DustEditScreen(catalog: store));
    await tester.enterText(field(nameLabel), 'Ручная новая');
    await tester.enterText(field(vNormLabel), '1.0');
    await save(tester);

    final d = store.find('Ручная новая')!;
    expect(d.provenance?.toJson(), 'provisional');
  });
}
