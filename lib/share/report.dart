import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../engine/calculator.dart';
import '../ui/fields.dart';

/// Формирование текстовой сводки и PDF-отчёта по расчёту.
class ReportBuilder {
  final ModeDef mode;
  final Map<String, double> values;
  final CalcResult result;

  const ReportBuilder({
    required this.mode,
    required this.values,
    required this.result,
  });

  static final _dateFmt = DateFormat('dd.MM.yyyy HH:mm');

  /// Текстовая сводка (для share / буфера обмена).
  String buildText() {
    final b = StringBuffer()
      ..writeln('КАЛЬКУЛЯТОР КАРТРИДЖНЫХ ФИЛЬТРОВ v4.2')
      ..writeln(mode.title)
      ..writeln(_dateFmt.format(DateTime.now()))
      ..writeln()
      ..writeln('ВХОДНЫЕ ДАННЫЕ:');
    for (final f in mode.fields) {
      final v = values[f.key] ?? f.defaultValue;
      b.writeln('  ${f.label}: ${_num(v)} ${f.unit}');
    }
    b.writeln();
    if (result.errors.isNotEmpty) {
      b.writeln('ОШИБКИ:');
      for (final e in result.errors) {
        b.writeln('  $e');
      }
      return b.toString();
    }
    b.writeln('РЕЗУЛЬТАТ:');
    for (final row in _resultRows()) {
      b.writeln('  ${row.$1}: ${row.$2}');
    }
    return b.toString();
  }

  /// Поделиться текстовой сводкой.
  Future<void> shareText() => Share.share(buildText());

  /// Поделиться PDF-отчётом.
  Future<void> sharePdf() async {
    final bytes = await buildPdf();
    final dir = await getTemporaryDirectory();
    final file = File(
        '${dir.path}/filter_calc_${DateTime.now().millisecondsSinceEpoch}.pdf');
    await file.writeAsBytes(bytes);
    await Share.shareXFiles([XFile(file.path)], text: mode.title);
  }

  /// Генерация PDF (шрифт Roboto — поддержка кириллицы).
  Future<Uint8List> buildPdf() async {
    final fontData = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
    final boldData = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
    final font = pw.Font.ttf(fontData);
    final bold = pw.Font.ttf(boldData);

    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('КАЛЬКУЛЯТОР КАРТРИДЖНЫХ ФИЛЬТРОВ',
                style: pw.TextStyle(font: bold, fontSize: 16)),
            pw.SizedBox(height: 4),
            pw.Text('${mode.title} · ${_dateFmt.format(DateTime.now())}',
                style: pw.TextStyle(font: font, fontSize: 10)),
            pw.SizedBox(height: 16),
            pw.Text('Входные данные',
                style: pw.TextStyle(font: bold, fontSize: 12)),
            pw.SizedBox(height: 6),
            _pdfTable(
              font,
              [
                for (final f in mode.fields)
                  [
                    f.label,
                    '${_num(values[f.key] ?? f.defaultValue)} ${f.unit}'
                  ],
              ],
            ),
            pw.SizedBox(height: 16),
            pw.Text('Результат',
                style: pw.TextStyle(font: bold, fontSize: 12)),
            pw.SizedBox(height: 6),
            if (result.errors.isNotEmpty)
              pw.Text(result.errors.join('\n'),
                  style: pw.TextStyle(font: font, color: PdfColors.red))
            else
              _pdfTable(font, [
                for (final row in _resultRows()) [row.$1, row.$2],
              ]),
            pw.Spacer(),
            pw.Text(
                'Профиль гофры — треугольный. Скорость фильтрации по эффективной площади.',
                style: pw.TextStyle(
                    font: font, fontSize: 8, color: PdfColors.grey)),
          ],
        ),
      ),
    );
    return doc.save();
  }

  pw.Widget _pdfTable(pw.Font font, List<List<String>> rows) {
    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
      columnWidths: const {0: pw.FlexColumnWidth(3), 1: pw.FlexColumnWidth(2)},
      children: [
        for (final r in rows)
          pw.TableRow(children: [
            pw.Padding(
                padding: const pw.EdgeInsets.all(4),
                child: pw.Text(r[0],
                    style: pw.TextStyle(font: font, fontSize: 9))),
            pw.Padding(
                padding: const pw.EdgeInsets.all(4),
                child: pw.Text(r[1],
                    style: pw.TextStyle(font: font, fontSize: 9))),
          ]),
      ],
    );
  }

  List<(String, String)> _resultRows() {
    final r = result;
    String speedStatus() => switch (r.speedStatus) {
          SpeedStatus.normal => 'норма',
          SpeedStatus.acceptable => 'допустимо',
          SpeedStatus.overload => 'ПЕРЕГРУЗ',
          SpeedStatus.none => '',
        };
    String pleatStatus() => switch (r.pleatStatus) {
          PleatStatus.ok => 'ОК',
          PleatStatus.warning => 'складки сомкнуты у сердцевины',
          PleatStatus.unknown => '',
        };

    String f(double? v, [int d = 2]) => v == null ? '—' : _num(v, d);

    return [
      ('Высота гофры (H)', '${f(r.pleatHeight)} мм'),
      if (mode.shape == FilterShape.cone) ...[
        ('Образующая конуса (l)', '${f(r.coneSlant)} мм'),
        ('Средний диаметр (D_eff)', '${f(r.dEff)} мм'),
        ('Рабочая образующая (l_раб)', '${f(r.workingLength)} мм'),
      ] else
        ('Рабочая высота полотна (L_раб)', '${f(r.workingLength)} мм'),
      ('Шаг гофры расчётный (W)', '${f(r.pitchCalc)} мм'),
      ('Число гофр (N)', '${r.pleatCount ?? "—"} шт'),
      ('Шаг гофры фактический (W_факт)', '${f(r.pitchFact)} мм'),
      ('β фактический', f(r.betaFact)),
      ('Длина одной гофры (L_pleat)', '${f(r.pleatLength)} мм'),
      ('Общая длина гофры (L_total)', '${f(r.totalLength, 3)} м'),
      (
        mode.mode == CalcMode.byArea
            ? 'Площадь фактическая (A_факт)'
            : 'Площадь фильтрации (A)',
        '${f(r.area, 3)} м²'
      ),
      if (mode.mode == CalcMode.byArea)
        (
          'Отклонение от цели',
          r.areaDeviation == null
              ? '—'
              : '${(r.areaDeviation! * 100).toStringAsFixed(2)} %'
        ),
      ('Эффективная площадь (A_eff)', '${f(r.areaEff, 3)} м²'),
      (
        'Скорость фильтрации (v)',
        '${f(r.filtrationSpeed)} м/мин ${speedStatus()}'.trim()
      ),
      ('Требуемая площадь (A_треб)', '${f(r.areaRequired, 3)} м²'),
      ('Допустимый расход (Q_max)', '${f(r.flowMax, 1)} м³/ч'),
      (
        'Шаг у сердцевины (W_in)',
        '${f(r.pitchInner)} мм ${pleatStatus()}'.trim()
      ),
      ('Мин. допустимый W_in', '${f(r.pitchInnerMin)} мм'),
    ];
  }

  static String _num(double v, [int digits = 2]) {
    if (v == v.roundToDouble() && v.abs() >= 100) return v.toStringAsFixed(0);
    return v.toStringAsFixed(digits);
  }
}
