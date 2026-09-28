// #164, часть A: норма скорости по пыли с меткой — в карточке.
//
// Ключ `dustNorm` — один объект {vNorm, provenance}: норма и её метка
// записаны вместе или ключа нет вовсе. Ключ необязательный,
// formatVersion не поднимается (как #89): карточка прежнего формата
// читается без нормы и ключа не приобретает.
//
// Числа — из assets/dust_factory.json: «Ручная сварка» 0.9 passport,
// «Ручной ввод» 1.0 provisional.
import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/card_exchange.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const welding = DustNormSnapshot(
      vNorm: 0.9, provenance: ProvenanceMark(Provenance.passport));
  const manualEntry = DustNormSnapshot(
      vNorm: 1.0, provenance: ProvenanceMark(Provenance.provisional));
  const unmarked = DustNormSnapshot(vNorm: 0.75);

  ProductCard card(String dustType, DustNormSnapshot? norm) => ProductCard(
        name: 'ФВ-450',
        modeIndex: 0,
        shape: 'cylinder',
        values: const {'height': 600},
        dustType: dustType,
        dustNorm: norm,
      );

  /// Круг через текст файла, как при записи базы и обмене.
  ProductCard roundTrip(ProductCard c) => ProductCard.fromJson(
      jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);

  group('круг JSON', () {
    test('0.9 + passport («Ручная сварка») выходит точно', () {
      final c = roundTrip(card('Ручная сварка', welding));
      expect(c.dustNorm, welding);
      expect(c.toJson()['dustNorm'], {'vNorm': 0.9, 'provenance': 'passport'});
    });

    test('1.0 + provisional («Ручной ввод» из справочника) выходит точно',
        () {
      final c = roundTrip(card('Ручной ввод', manualEntry));
      expect(c.dustNorm, manualEntry);
      expect(c.dustType, 'Ручной ввод');
    });

    test('норма с меткой null («не указано») выходит точно', () {
      final c = roundTrip(card('Свой тип', unmarked));
      expect(c.dustNorm, unmarked);
      expect(c.dustNorm!.provenance, isNull);
      expect(c.toJson()['dustNorm'], {'vNorm': 0.75, 'provenance': null});
    });

    test('метка с объектом и датой выходит целиком', () {
      const verified = DustNormSnapshot(
          vNorm: 0.55,
          provenance: ProvenanceMark(Provenance.fieldVerified,
              object: 'Цех 3', date: '01.09.2026'));
      expect(roundTrip(card('Роботизированная сварка, непрерывно', verified))
          .dustNorm, verified);
    });
  });

  group('карточка без ключа (прежний формат)', () {
    test('читается, нормы нет', () {
      final json = card('Ручная сварка', null).toJson()..remove('dustNorm');
      final c = ProductCard.fromJson(json);
      expect(c.dustNorm, isNull);
      expect(c.dustType, 'Ручная сварка');
    });

    test('после круга ключа не приобретает (охранный)', () {
      final c = roundTrip(card('Ручная сварка', null));
      expect(c.toJson().containsKey('dustNorm'), isFalse);
    });

    test('битое значение ключа не роняет чтение → нормы нет', () {
      for (final bad in <Object?>[
        null,
        0.9,
        'passport',
        <String, dynamic>{'provenance': 'passport'},
        <String, dynamic>{'vNorm': '0.9'},
      ]) {
        final json = card('Ручная сварка', null).toJson()..['dustNorm'] = bad;
        final c = ProductCard.fromJson(json);
        expect(c.dustNorm, isNull, reason: '$bad');
      }
    });
  });

  test('ключ не дублируется в extra', () {
    final c = roundTrip(card('Ручная сварка', welding));
    expect(c.extra.containsKey('dustNorm'), isFalse);
    // И в JSON он один — не приехал второй раз из extra.
    expect(c.toJson()['dustNorm'], welding.toJson());
  });

  test('copyWith сохраняет норму и метку', () {
    final c = card('Ручная сварка', welding)
        .copyWith(name: 'ФВ-450 (новое имя)', comment: 'перезапись');
    expect(c.dustNorm, welding);
  });

  group('обмен карточками', () {
    late Directory dir;
    late Directory photosDir;
    late File file;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('cex164_');
      photosDir = Directory('${dir.path}/size_photos')..createSync();
      file = File('${dir.path}/cards.json');
    });
    tearDown(() async => dir.delete(recursive: true));

    CatalogStore<ProductCard> store() => CatalogStore<ProductCard>(
          factoryLoader: () async => '{"version":1,"sizes":[]}',
          workingFileLoader: () async => file,
          fromJson: ProductCard.fromJson,
          toJson: (c) => c.toJson(),
          nameOf: (c) => c.name,
          factoryItemsKey: 'sizes',
          needsWorkingResave: (j) => j['id'] == null,
        );

    test('копия при конфликте сохраняет норму и метку', () async {
      final local = card('Ручная сварка', null);
      final s = store();
      await s.load();
      await s.add(local);
      // Тот же id, другое содержимое → конфликт; приезжая — с нормой.
      final incoming = ProductCard.fromJson({
        ...local.toJson(),
        'comment': 'приехало',
        'dustNorm': welding.toJson(),
      });

      final r = await mergeCardExchange(
        store: s,
        photosDir: photosDir,
        bundle: CardExchangeBundle([incoming], const {}, const []),
        resolveConflict: (a, b) async => CardConflictChoice.addCopy,
      );
      expect(r.copies, 1);
      final copy = s.items.firstWhere((c) => c.comment == 'приехало');
      expect(copy.id, isNot(local.id));
      expect(copy.dustNorm, welding);
      expect(copy.toJson()['dustNorm'], welding.toJson());
      // Своя карточка нормы не приобрела.
      expect(s.items.firstWhere((c) => c.id == local.id).dustNorm, isNull);
    });
  });

  test('норма записи справочника с меткой — снимок для карточки', () {
    final d = DustType(
        name: 'Ручная сварка',
        character: 'дым',
        vNorm: 0.9,
        provenance: const ProvenanceMark(Provenance.passport));
    expect(d.normSnapshot(), welding);
    final none = DustType(
        name: 'Импорт', character: '—', vNorm: 0.75, provenance: null);
    expect(none.normSnapshot(), unmarked);
  });
}
