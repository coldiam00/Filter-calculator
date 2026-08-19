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
            else ...[
              _pdfTable(font, [
                for (final row in _resultRows()) [row.$1, row.$2],
              ]),
              pw.SizedBox(height: 16),
              pw.Text('Схема (не в масштабе)',
                  style: pw.TextStyle(font: bold, fontSize: 12)),
              pw.SizedBox(height: 6),
              _pdfDiagram(font),
            ],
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

  /// Векторная схема картриджа для PDF (#30): сечение + фрагмент гофры.
  /// Нейтральная палитра (в PDF нет Theme — это не нарушение запрета
  /// на захардкоженные цвета в lib/ui/cartridge_diagram.dart).
  pw.Widget _pdfDiagram(pw.Font font) {
    double v(String k) => (values[k] ?? 0).abs();
    const stroke = PdfColors.grey800;

    pw.Widget section = pw.CustomPaint(
      size: const PdfPoint(220, 150),
      painter: (canvas, size) {
        final top = 16.0, bottom = size.y - 24;
        final bodyH = bottom - top;
        canvas
          ..setColor(stroke)
          ..setLineWidth(1);
        double cx;
        if (mode.shape == FilterShape.cylinder) {
          final ratio = (v('height') == 0 ? 1.0 : v('dOut') / v('height'))
              .clamp(0.25, 4.0);
          final bodyW = bodyH * ratio > size.x ? size.x : bodyH * ratio;
          final x0 = (size.x - bodyW) / 2;
          final inW = bodyW *
              (v('dOut') == 0 ? 0.5 : (v('dIn') / v('dOut')).clamp(0.05, 1.0));
          cx = x0 + bodyW / 2;
          canvas.drawRect(x0, top, bodyW, bodyH);
          canvas.drawRect(cx - inW / 2, top, inW, bodyH);
        } else {
          final dMax = v('dOutTop') > v('dOutBottom')
              ? v('dOutTop')
              : v('dOutBottom');
          final ratio =
              (v('height') == 0 ? 1.0 : dMax / v('height')).clamp(0.25, 4.0);
          final bodyW = bodyH * ratio > size.x ? size.x : bodyH * ratio;
          cx = size.x / 2;
          final topW = dMax == 0 ? bodyW : bodyW * v('dOutTop') / dMax;
          final botW = dMax == 0 ? bodyW * 0.5 : bodyW * v('dOutBottom') / dMax;
          canvas
            ..moveTo(cx - topW / 2, top)
            ..lineTo(cx + topW / 2, top)
            ..lineTo(cx + botW / 2, bottom)
            ..lineTo(cx - botW / 2, bottom)
            ..closePath();
        }
        canvas.strokePath();
      },
    );
    final sectionCaption = mode.shape == FilterShape.cylinder
        ? 'Сечение: L = ${_num(v('height'))} мм · D_out = ${_num(v('dOut'))} мм · D_in = ${_num(v('dIn'))} мм'
        : 'Сечение: L = ${_num(v('height'))} мм · D_верх = ${_num(v('dOutTop'))} мм · D_низ = ${_num(v('dOutBottom'))} мм · D_in_низ = ${_num(v('dInBottom'))} мм';

    pw.Widget pleat = pw.CustomPaint(
      size: const PdfPoint(220, 90),
      painter: (canvas, size) {
        final hVal = (result.pleatHeight ?? 1).abs();
        final wFact = (result.pitchFact ?? 1).abs();
        final ratio =
            (wFact == 0 ? 1.0 : hVal / wFact).clamp(0.25, 4.0);
        final drawH = size.y - 34;
        final pitchPx = drawH / ratio;
        final top = 8.0, bottom = top + drawH;
        canvas
          ..setColor(stroke)
          ..setLineWidth(1)
          ..moveTo(0, bottom);
        final n = (size.x / pitchPx).floor().clamp(2, 6);
        for (var i = 0; i < n; i++) {
          final x0 = pitchPx * i;
          canvas
            ..lineTo(x0 + pitchPx / 2, top)
            ..lineTo(x0 + pitchPx, bottom);
        }
        canvas.strokePath();
      },
    );

    return pw.Row(children: [
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        section,
        pw.SizedBox(height: 4),
        pw.Text(sectionCaption, style: pw.TextStyle(font: font, fontSize: 8)),
      ]),
      pw.SizedBox(width: 24),
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pleat,
        pw.SizedBox(height: 4),
        pw.Text(
            'Гофра: H = ${_num(result.pleatHeight ?? 0)} мм · '
            'W_факт = ${_num(result.pitchFact ?? 0)} мм',
            style: pw.TextStyle(font: font, fontSize: 8)),
      ]),
    ]);
  }

  List<(String, String)> _resultRows() {
    final r = result;
    String velocityStatus() => switch (r.velocityStatus) {
          CheckStatus.ok => 'норма',
          CheckStatus.notApplicable => 'ПЕРЕГРУЗ',
          _ => '',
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
        '${f(r.filtrationSpeed)} м/мин ${velocityStatus()}'.trim()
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
