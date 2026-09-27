import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/share/report.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_text.dart';

/// Предупреждение о предварительных значениях в отчёте (#89, часть 2).
/// Каждый сценарий проверяется в ОБОИХ путях вывода — текстовой сводке
/// и PDF. Условия участия — парами «молчит / предупреждает».
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const passport = ProvenanceMark(Provenance.passport);
  const measured = ProvenanceMark(Provenance.measured);
  const verified = ProvenanceMark(Provenance.fieldVerified,
      object: 'Гофровочное оборудование', date: '19.08.2026');
  const provisional = ProvenanceMark(Provenance.provisional);

  /// Все влияющие поля подтверждены — разными «хорошими» метками.
  const confirmed = <String, ProvenanceMark>{
    'density': passport,
    't': measured,
    'perm': passport,
    'tMax': passport,
    'chemResistant': passport,
    'hMax': verified,
  };

  const values = <String, double>{
    'height': 600,
    'dOut': 400,
    'dIn': 260,
    'targetArea': 10,
    'thickness': 0.46,
    'capsHeight': 35,
    'kEff': 1,
    'gap': 2,
    'flow': 600,
    'dpAllowed': 150,
  };

  MaterialSnapshot snap(Map<String, ProvenanceMark> marks,
          {double? hMax = 70, bool? chem = false}) =>
      MaterialSnapshot(
        name: 'Полотно',
        density: 180,
        t: 0.46,
        perm: 215,
        tMax: 80,
        chemResistant: chem,
        hMax: hMax,
        provenance: marks,
      );

  /// Отчёт по настоящему прогону ядра — статусы не подделываются.
  ReportBuilder report(
    MaterialSnapshot m, {
    double? gasTemperature,
    bool aggressive = false,
    WorkMode workMode = WorkMode.pulse,
    double? dustNorm,
    double velocityCeiling = 1.2,
    String? dustTypeName,
    ProvenanceMark? dustMark,
    bool thicknessManual = false,
  }) {
    final v = {
      ...values,
      if (gasTemperature != null) 'gasTemperature': gasTemperature,
    };
    final r = FilterCalculator.calculate(kModes[0].buildInputs(v,
        driving: 'targetArea',
        material: m,
        workMode: workMode,
        dustNorm: dustNorm,
        aggressive: aggressive,
        velocityCeiling: velocityCeiling));
    return ReportBuilder(
      mode: kModes[0],
      calcMode: CalcMode.byArea,
      values: v,
      result: r,
      material: m,
      thicknessManual: thicknessManual,
      dustNormProvenance: dustMark,
      dustTypeName: dustTypeName,
      workMode: workMode,
      dpAllowed: v['dpAllowed'],
      gasTemperature: gasTemperature,
      aggressive: aggressive,
    );
  }

  final listRe = RegExp(r'ВНИМАНИЕ: результат зависит от предварительных '
      r'значений, не подтверждённых паспортом или замером: (.*?)\. '
      r'Перед передачей заказчику уточните их\.');

  /// Перечисленные поля; null — предупреждения нет.
  List<String>? listed(String s) => listRe.firstMatch(s)?.group(1)?.split(', ');

  /// Одна и та же проверка — в тексте и в PDF.
  Future<void> both(ReportBuilder r, List<String>? expected) async {
    expect(listed(r.buildText()), expected, reason: 'текстовая сводка');
    final pdf = PdfTextExtract.parse(await r.buildPdf());
    expect(listed(pdf.all), expected, reason: 'PDF');
    if (expected == null) {
      expect(r.buildText(), isNot(contains('предварительных значений')));
      expect(pdf.all, isNot(contains('предварительных значений')));
    }
  }

  /// Дата в отчёте — текущая минута: сравнение двух отчётов без неё.
  String undated(String s) =>
      s.replaceAll(RegExp(r'\d\d\.\d\d\.\d{4} \d\d:\d\d'), '<дата>');

  group('поля перечислены поимённо', () {
    test('одна предварительная проницаемость — полный текст абзаца', () async {
      final r = report(snap({...confirmed, 'perm': provisional}));
      await both(r, ['проницаемость P']);
      expect(
          r.buildText(),
          contains('ВНИМАНИЕ: результат зависит от предварительных значений, '
              'не подтверждённых паспортом или замером: проницаемость P. '
              'Перед передачей заказчику уточните их.'));
    });

    test('все влияющие поля предварительные — полный список в порядке',
        () async {
      final all = FilterMaterial(
        name: 'Своё',
        group: '',
        density: 180,
        t: 0.46,
        perm: 215,
        tMax: 80,
        chemResistant: false,
        hMax: 70,
      ); // пользовательская запись: всё provisional (customProvenance)
      final r = report(all.snapshot(),
          gasTemperature: 60,
          aggressive: true,
          dustNorm: 0.8,
          dustTypeName: 'Мука',
          dustMark: provisional);
      expect(r.result.velocityLimit, VelocityLimit.dustNorm);
      await both(r, [
        'проницаемость P',
        'толщина t',
        'плотность полотна',
        'H_max материала',
        't_max материала',
        'химстойкость',
        'норма скорости пыли «Мука»',
      ]);
    });

    test('незнакомый тег в снимке карточки считается предварительным',
        () async {
      final json = snap(confirmed).toJson();
      json['provenance'] = {
        ...(json['provenance'] as Map<String, dynamic>),
        'perm': 'labCertified',
      };
      await both(report(MaterialSnapshot.fromJson(json)), ['проницаемость P']);
    });
  });

  group('предупреждения нет — отчёт прежний', () {
    test('все влияющие поля подтверждены: текст и PDF как без меток',
        () async {
      final withMarks = report(snap(confirmed),
          gasTemperature: 60,
          aggressive: true,
          dustNorm: 0.8,
          dustTypeName: 'Мука',
          dustMark: passport);
      final noMarks = report(snap(const {}),
          gasTemperature: 60, aggressive: true, dustNorm: 0.8,
          dustTypeName: 'Мука');
      await both(withMarks, null);
      expect(undated(withMarks.buildText()), undated(noMarks.buildText()));
      expect(
          undated(PdfTextExtract.parse(await withMarks.buildPdf()).all),
          undated(PdfTextExtract.parse(await noMarks.buildPdf()).all));
    });

    test('provisional только у cleanClass — молчит', () async {
      final m = FilterMaterial(
        name: 'Полотно',
        group: '',
        density: 180,
        t: 0.46,
        perm: 215,
        tMax: 80,
        chemResistant: false,
        hMax: 70,
        cleanClass: 'M',
        provenance: {...confirmed, 'cleanClass': provisional},
      );
      await both(report(m.snapshot(), gasTemperature: 60, aggressive: true),
          null);
      // И если метка cleanClass всё же оказалась в снимке — тоже молчит.
      await both(
          report(snap({...confirmed, 'cleanClass': provisional}),
              gasTemperature: 60, aggressive: true),
          null);
    });

    test('снимок без меток («не указано») — молчит', () async {
      await both(
          report(kFactoryM704Snapshot, gasTemperature: 60, aggressive: true),
          null);
    });
  });

  group('место в отчёте', () {
    test('текст: отдельный абзац сразу после даты, до входных данных', () {
      final lines =
          report(snap({...confirmed, 'perm': provisional})).buildText()
              .split('\n');
      expect(lines[2], matches(RegExp(r'^\d\d\.\d\d\.\d{4} \d\d:\d\d$')));
      expect(lines[3], '');
      expect(lines[4], startsWith('ВНИМАНИЕ:'));
      expect(lines[5], '');
      expect(lines[6], 'ВХОДНЫЕ ДАННЫЕ:');
    });

    test('PDF: блок под заголовком, до «Входные данные»', () async {
      final pdf = PdfTextExtract.parse(
          await report(snap({...confirmed, 'perm': provisional})).buildPdf());
      final title = pdf.all.indexOf('КАЛЬКУЛЯТОР КАРТРИДЖНЫХ ФИЛЬТРОВ');
      final warn = pdf.all.indexOf('ВНИМАНИЕ: результат зависит');
      final inputs = pdf.all.indexOf('Входные данные');
      expect(title, greaterThanOrEqualTo(0));
      expect(warn, greaterThan(title));
      expect(inputs, greaterThan(warn));
    });
  });

  group('t_max: участвует только при заданной температуре газа', () {
    final m = snap({...confirmed, 'tMax': provisional});

    test('без температуры газа — молчит', () async {
      final r = report(m);
      expect(r.result.temperatureStatus, CheckStatus.unknown);
      await both(r, null);
    });

    test('с температурой газа — предупреждает', () async {
      final r = report(m, gasTemperature: 60);
      expect(r.result.temperatureStatus, isNot(CheckStatus.unknown));
      await both(r, ['t_max материала']);
    });
  });

  group('H_max: участвует только если контроль высоты гофры выполнен', () {
    test('H_max не задан — контроль unknown — молчит', () async {
      final r = report(snap({...confirmed, 'hMax': provisional}, hMax: null));
      expect(r.result.hMaxStatus, CheckStatus.unknown);
      await both(r, null);
    });

    test('H_max задан — предупреждает', () async {
      final r = report(snap({...confirmed, 'hMax': provisional}));
      expect(r.result.hMaxStatus, isNot(CheckStatus.unknown));
      await both(r, ['H_max материала']);
    });
  });

  group('химстойкость: участие из входов, не из статуса', () {
    final m = snap({...confirmed, 'chemResistant': provisional});

    test('неагрессивная среда — молчит, хотя chemStatus == ok', () async {
      final r = report(m);
      // Ловушка: статус «ok», а не unknown — по нему участие не читается.
      expect(r.result.chemStatus, CheckStatus.ok);
      await both(r, null);
    });

    test('агрессивная среда — предупреждает', () async {
      await both(report(m, aggressive: true), ['химстойкость']);
    });

    test('агрессивная среда, химстойкость не указана — молчит', () async {
      final r = report(snap({...confirmed, 'chemResistant': provisional},
          chem: null), aggressive: true);
      expect(r.result.chemStatus, CheckStatus.unknown);
      await both(r, null);
    });
  });

  group('толщина: ручной ввод важнее метки снимка', () {
    test('изменена вручную при паспортной t — «введена вручную»', () async {
      await both(report(snap(confirmed), thicknessManual: true),
          ['толщина t (введена вручную)']);
    });

    test('изменена вручную при предварительной t — одна строка', () async {
      await both(
          report(snap({...confirmed, 't': provisional}),
              thicknessManual: true),
          ['толщина t (введена вручную)']);
    });

    test('не изменена, паспортная t — молчит', () async {
      await both(report(snap(confirmed)), null);
    });

    test('не изменена, предварительная t — «толщина t»', () async {
      await both(
          report(snap({...confirmed, 't': provisional})), ['толщина t']);
    });
  });

  group('норма скорости пыли: только если она ограничила v_доп', () {
    final m = snap(confirmed);

    test('предварительная норма ограничила v_доп — в списке', () async {
      final r = report(m,
          dustNorm: 0.8, dustTypeName: 'Мука', dustMark: provisional);
      expect(r.result.velocityLimit, VelocityLimit.dustNorm);
      await both(r, ['норма скорости пыли «Мука»']);
    });

    test('норма не ограничила (упёрлось в потолок) — молчит', () async {
      final r = report(m,
          dustNorm: 2.0, dustTypeName: 'Мука', dustMark: provisional);
      expect(r.result.velocityLimit, VelocityLimit.ceiling);
      await both(r, null);
    });

    test('статический режим — молчит', () async {
      final r = report(m,
          workMode: WorkMode.static_,
          dustNorm: 0.8,
          dustTypeName: 'Мука',
          dustMark: provisional);
      expect(r.result.velocityLimit, isNot(VelocityLimit.dustNorm));
      await both(r, null);
    });

    test('паспортная норма ограничила v_доп — молчит', () async {
      final r =
          report(m, dustNorm: 0.8, dustTypeName: 'Мука', dustMark: passport);
      expect(r.result.velocityLimit, VelocityLimit.dustNorm);
      await both(r, null);
    });

    test('запасная норма (типа нет / «Ручной ввод»): метки нет — молчит',
        () async {
      // Потолок выше запасной нормы — ограничивает именно она.
      final r = report(m,
          velocityCeiling: 2.0, dustTypeName: 'Особая пыль', dustMark: null);
      expect(r.result.velocityLimit, VelocityLimit.dustNorm);
      await both(r, null);
    });
  });
}
