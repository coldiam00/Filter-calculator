import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/share/report.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_text.dart';

/// Строка про демонстрационные данные материала (#116, часть 2):
/// появляется в текстовой сводке и в PDF только при demoMaterial = true.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const m704 = MaterialSnapshot(
      name: 'М704',
      density: 180,
      t: 0.46,
      perm: 215,
      tMax: 80,
      chemResistant: false,
      hMax: 70);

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

  const demoLine = 'Расчёт выполнен на демонстрационных данных '
      'материала, поставляемых с приложением как пример.';

  ReportBuilder reportFor({required bool demo}) {
    final r = FilterCalculator.calculate(kModes[0].buildInputs(values,
        driving: 'targetArea', material: m704, workMode: WorkMode.pulse));
    return ReportBuilder(
      mode: kModes[0],
      calcMode: CalcMode.byArea,
      values: values,
      result: r,
      material: m704,
      demoMaterial: demo,
      workMode: WorkMode.pulse,
      dpAllowed: values['dpAllowed'],
      constructionC: 135,
    );
  }

  test('demoMaterial=true: строка есть в текстовой сводке', () {
    expect(reportFor(demo: true).buildText(), contains(demoLine));
  });

  test('demoMaterial=false: строки нет в текстовой сводке', () {
    expect(reportFor(demo: false).buildText(), isNot(contains(demoLine)));
  });

  test('demoMaterial=true: строка есть и в PDF', () async {
    final pdf = PdfTextExtract.parse(await reportFor(demo: true).buildPdf());
    expect(pdf.all, contains(demoLine));
  });

  test('demoMaterial=false: строки нет в PDF', () async {
    final pdf = PdfTextExtract.parse(await reportFor(demo: false).buildPdf());
    expect(pdf.all, isNot(contains(demoLine)));
  });
}
