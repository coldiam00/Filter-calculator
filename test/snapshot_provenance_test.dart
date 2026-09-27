import 'dart:convert';

import 'package:filter_calculator/data/card_exchange.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:flutter_test/flutter_test.dart';

/// Метки достоверности в снимке материала (#89, часть 1): едут из
/// справочника в снимок, переживают JSON карточки и обмен .fcards;
/// снимок без меток — «не указано»; формат карточки остаётся версии 3.
void main() {
  const passport = ProvenanceMark(Provenance.passport);
  const provisional = ProvenanceMark(Provenance.provisional);
  const verified = ProvenanceMark(Provenance.fieldVerified,
      object: 'Гофровочное оборудование', date: '19.08.2026');

  FilterMaterial material() => FilterMaterial(
        name: 'Полотно',
        group: 'Г',
        density: 180,
        t: 0.46,
        perm: 215,
        tMax: 80,
        chemResistant: false,
        hMax: 70,
        cleanClass: 'M',
        provenance: {
          'density': passport,
          't': passport,
          'perm': provisional,
          'tMax': passport,
          'chemResistant': passport,
          'cleanClass': provisional,
          'hMax': verified,
        },
      );

  ProductCard cardWith(MaterialSnapshot m) => ProductCard(
        name: 'Карточка 89',
        modeIndex: 0,
        values: const {'height': 600},
        material: m,
      );

  group('FilterMaterial.snapshot()', () {
    test('копирует метки шести полей снимка, без cleanClass', () {
      final s = material().snapshot();
      expect(s.provenance, {
        'density': passport,
        't': passport,
        'perm': provisional,
        'tMax': passport,
        'chemResistant': passport,
        'hMax': verified,
      });
      expect(s.provenance.containsKey('cleanClass'), isFalse);
    });

    test('нет метки поля в справочнике — нет и в снимке', () {
      final m = material()..provenance.remove('perm');
      expect(m.snapshot().provenance.containsKey('perm'), isFalse);
    });
  });

  group('MaterialSnapshot JSON', () {
    test('круг toJson/fromJson сохраняет метки, включая реквизиты', () {
      final s = material().snapshot();
      final back = MaterialSnapshot.fromJson(
          jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
      expect(back.provenance, s.provenance);
      expect(back.provenance['hMax']!.object, 'Гофровочное оборудование');
      expect(back.provenance['hMax']!.date, '19.08.2026');
    });

    test('компактная форма меток — как у FilterMaterial', () {
      final json = material().snapshot().toJson();
      final p = json['provenance'] as Map<String, dynamic>;
      expect(p['perm'], 'provisional');
      expect(p['hMax'], {
        'tag': 'fieldVerified',
        'object': 'Гофровочное оборудование',
        'date': '19.08.2026',
      });
    });

    test('без меток ключ provenance не пишется', () {
      const s = MaterialSnapshot(name: 'X', density: 1, t: 1, perm: 1);
      expect(s.toJson().containsKey('provenance'), isFalse);
      expect(kFactoryM704Snapshot.toJson().containsKey('provenance'), isFalse);
    });

    test('JSON без ключа provenance — пустые метки («не указано»)', () {
      final s = MaterialSnapshot.fromJson({
        'name': 'X',
        'density': 180,
        't': 0.46,
        'perm': 215,
        'tMax': 80,
        'chemResistant': false,
        'hMax': 70,
      });
      expect(s.provenance, isEmpty);
    });

    test('заводской снимок М704 — без меток', () {
      expect(kFactoryM704Snapshot.provenance, isEmpty);
    });
  });

  group('равенство снимка — без меток', () {
    test('те же числа, разные метки — снимки равны, хэш тот же', () {
      final withMarks = material().snapshot();
      final noMarks = MaterialSnapshot(
        name: withMarks.name,
        density: withMarks.density,
        t: withMarks.t,
        perm: withMarks.perm,
        tMax: withMarks.tMax,
        chemResistant: withMarks.chemResistant,
        hMax: withMarks.hMax,
      );
      expect(noMarks.provenance, isEmpty);
      expect(withMarks, noMarks);
      expect(withMarks.hashCode, noMarks.hashCode);
    });
  });

  group('карточка', () {
    test('круг toJson/fromJson сохраняет метки; formatVersion == 3', () {
      final c = cardWith(material().snapshot());
      final json =
          jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>;
      expect(json['formatVersion'], 3); // литерал, не kFormatVersion
      final back = ProductCard.fromJson(json);
      expect(back.material.provenance, material().snapshot().provenance);
      expect(back.toJson()['formatVersion'], 3);
      // Метки — внутри снимка, а не незнакомым ключом верхнего уровня.
      expect(back.extra, isEmpty);
    });

    test('карточка без меток в снимке читается с пустыми метками', () {
      final json = cardWith(kFactoryM704Snapshot).toJson();
      expect((json['material'] as Map).containsKey('provenance'), isFalse);
      final back = ProductCard.fromJson(
          jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
      expect(back.material.provenance, isEmpty);
      expect(back.material, kFactoryM704Snapshot);
    });

    test('незнакомый тег метки в снимке карточки → provisional, не падает',
        () {
      final json = cardWith(material().snapshot()).toJson();
      final m = Map<String, dynamic>.of(json['material'] as Map<String, dynamic>);
      m['provenance'] = {
        'perm': 'labCertified', // тег из будущей версии
        'tMax': {'tag': 'somethingNew', 'object': 'Лаборатория'},
        't': 'passport',
      };
      json['material'] = m;
      final back = ProductCard.fromJson(
          jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
      expect(back.material.provenance['perm']!.tag, Provenance.provisional);
      expect(back.material.provenance['tMax']!.tag, Provenance.provisional);
      expect(back.material.provenance['tMax']!.object, 'Лаборатория');
      expect(back.material.provenance['t']!.tag, Provenance.passport);
    });

    test('обмен .fcards сохраняет метки снимка', () {
      final c = cardWith(material().snapshot());
      final bytes = buildExchangeArchive([c.toJson()], const []);
      final bundle = parseExchangeArchive(bytes);
      expect(bundle.cards, hasLength(1));
      final back = bundle.cards.single;
      expect(back.material.provenance, material().snapshot().provenance);
      expect(back.toJson()['formatVersion'], 3);
    });
  });
}
