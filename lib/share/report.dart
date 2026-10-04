import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/material.dart';
import '../engine/calculator.dart';
import '../ui/fields.dart';
import 'file_delivery.dart';
import 'provisional_warning.dart';
import 'velocity_limit_text.dart';

/// Формирование текстовой сводки и PDF-отчёта по расчёту.
class ReportBuilder {
  final ModeDef mode;

  /// Режим ввода тройки гофрировки (#63): в «Исходные данные» идёт
  /// только водящее поле из β/A/N; «Отклонение от цели» — только
  /// при [CalcMode.byArea]. Для byBeta/byArea текст отчёта побайтно
  /// совпадает с отчётом 2.1.1; для byN добавляется строка
  /// «Режим ввода: по числу гофр».
  final CalcMode calcMode;
  final Map<String, double> values;
  final CalcResult result;

  /// Условия расчёта (#29): материал, пыль/режим, ΔP₀, температура, среда,
  /// типоразмер и использованная константа C.
  final MaterialSnapshot? material;

  /// Материал расчёта — заводской пример (демонстрационные данные).
  /// Признак вычисляется там, где справочник доступен (mode_screen.dart),
  /// и передаётся отдельным полем: сам [ReportBuilder] справочника не видит,
  /// а «пример ли это» — свойство записи справочника, не снимка: в
  /// [MaterialSnapshot] его нет (#116; метки достоверности в снимок
  /// с #89 входят, признак примера — нет).
  /// true — в сводку и PDF добавляется строка о демонстрационных данных.
  final bool demoMaterial;

  /// Толщина на форме изменена вручную (#89): в расчёт ушло число
  /// с формы, а не из снимка, — предупреждение называет её «введена
  /// вручную», какой бы ни была метка t снимка. Признак вычисляет экран.
  final bool thicknessManual;

  /// Метка достоверности нормы скорости выбранного типа пыли (#89).
  /// Норма берётся из ЖИВОГО справочника пыли (снимка нормы в карточке
  /// пока нет, #164) — оттуда же и метка; её, как [demoMaterial],
  /// вычисляет экран. null — «Ручной ввод» или типа нет в справочнике
  /// (действует запасная норма, это не метка достоверности).
  final ProvenanceMark? dustNormProvenance;

  final String? dustTypeName;
  final WorkMode? workMode;
  final double? dpAllowed;
  final double? gasTemperature;
  final bool aggressive;
  final String? sizeName;
  final double? constructionC;

  /// Фотографии изделия для раздела PDF (#96): файлы в порядке ленты на
  /// экране (карточка + черновик). Резолвит вызывающий (_share) — здесь
  /// ни имён файлов, ни SizePhotoStore нет. Текстовая сводка фото не
  /// использует. Битый или удалённый файл пропускается при генерации
  /// и не роняет отчёт.
  final List<File> photos;

  /// Часы для строки даты и времени построения (#188) — в сводке и в
  /// PDF. По умолчанию системные; тест подставляет фиксированное время:
  /// иначе два отчёта, построенные по разные стороны границы минуты,
  /// различаются этой строкой, и сравнение «отчёт не изменился» падает.
  final DateTime Function() now;

  const ReportBuilder({
    required this.mode,
    required this.calcMode,
    required this.values,
    required this.result,
    this.material,
    this.demoMaterial = false,
    this.thicknessManual = false,
    this.dustNormProvenance,
    this.dustTypeName,
    this.workMode,
    this.dpAllowed,
    this.gasTemperature,
    this.aggressive = false,
    this.sizeName,
    this.constructionC,
    this.photos = const [],
    this.now = DateTime.now,
  });

  static final _dateFmt = DateFormat('dd.MM.yyyy HH:mm');

  /// Строка о демонстрационных данных материала (#116, часть 2): единый
  /// источник для текстовой сводки и PDF, чтобы они не разошлись.
  static const _demoDataLine = 'Расчёт выполнен на демонстрационных данных '
      'материала, поставляемых с приложением как пример.';

  /// Предупреждение о предварительных значениях (#89); null — их нет
  /// среди повлиявших на расчёт, отчёт побайтно прежний. Единый источник
  /// для сводки и PDF.
  String? get _provisionalWarning => provisionalWarningText(provisionalInputs(
        result: result,
        material: material,
        thicknessManual: thicknessManual,
        aggressive: aggressive,
        dustTypeName: dustTypeName,
        dustNormProvenance: dustNormProvenance,
      ));

  /// Отступ под каждым снимком раздела «Фотографии изделия» (#96).
  /// Единственный источник значения: используется и в [_pdfPhoto], и
  /// в бюджете высоты снимка (#101) — второй литерал запрещён (З2).
  static const double _photoGap = 8;

  /// Размер шрифта нижней подписи страницы (footer). Единый источник
  /// для стиля подписи и расчёта её высоты в бюджете снимков (#101).
  static const double _footerFontSize = 8;

  /// Размер шрифта и отступ под заголовком раздела «Фотографии
  /// изделия». Единый источник для самого заголовка и бюджета высоты
  /// снимков (#101): заголовок съедает бюджет первой страницы раздела.
  static const double _photoHeaderFontSize = 12;
  static const double _photoHeaderGap = 6;

  /// Поля ввода для раздела «Исходные данные» (#63 → #94): все поля
  /// режима, кроме неводящих полей четвёрки β/A/N/плотность — порядок
  /// и подписи полей сохраняются, поэтому для byBeta/byArea текст
  /// совпадает с 2.1.1.
  List<FieldDef> _inputFields() {
    final drivingKey = switch (calcMode) {
      CalcMode.byArea => 'targetArea',
      CalcMode.byN => 'pleatCount',
      CalcMode.byDensity => 'pleatDensity',
      CalcMode.byBeta => 'beta',
    };
    return [
      for (final f in mode.fields)
        if (!kPleatGroupKeys.contains(f.key) || f.key == drivingKey) f,
    ];
  }

  /// Подпись поля ввода в отчёте. Для водящей плотности (#94) —
  /// с опорой замера из результата: «Плотность гофр (на 10 см,
  /// у нижней крышки ⌀225)» на конусе, «(на 10 см, на ⌀400)» на
  /// цилиндре. Остальные поля — без изменений.
  String _inputLabel(FieldDef f) {
    if (f.key != 'pleatDensity') return f.label;
    final d = result.densityRefDiameter;
    if (d == null) return f.label;
    final dText = _num(d);
    return switch (mode.shape) {
      FilterShape.cylinder => 'Плотность гофр (на 10 см, на ⌀$dText)',
      FilterShape.cone =>
        'Плотность гофр (на 10 см, у нижней крышки ⌀$dText)',
      FilterShape.oval => 'Плотность гофр (на 10 см, на наружном контуре)',
    };
  }

  /// Текстовая сводка (для share / буфера обмена).
  String buildText() {
    final b = StringBuffer()
      ..writeln('КАЛЬКУЛЯТОР КАРТРИДЖНЫХ ФИЛЬТРОВ v4.11')
      ..writeln(modeTitleFor(mode, calcMode))
      ..writeln(_dateFmt.format(now()));
    // #89: отдельный абзац до входных данных — только при предупреждении.
    final warning = _provisionalWarning;
    if (warning != null) {
      b
        ..writeln()
        ..writeln(warning);
    }
    b
      ..writeln()
      ..writeln('ВХОДНЫЕ ДАННЫЕ:');
    for (final f in _inputFields()) {
      final v = values[f.key] ?? f.defaultValue;
      b.writeln('  ${_inputLabel(f)}: ${_num(v)} ${f.unit}');
    }
    if (calcMode == CalcMode.byN || calcMode == CalcMode.byDensity) {
      // Строка режима — только для byN/byDensity (#63, #94): у
      // byBeta/byArea режим виден из заголовка, а их текст обязан
      // остаться побайтно тем же.
      b.writeln('  Режим ввода: ${drivingLabel(calcMode)}');
    }
    for (final row in _conditionRows()) {
      b.writeln('  ${row.$1}: ${row.$2}');
    }
    if (demoMaterial) {
      b.writeln('  $_demoDataLine');
    }
    b.writeln();
    // #99: ошибки не отменяют блок результата — как в PDF с #92,
    // где при непустых errors печатаются и ошибки, и таблица.
    if (result.errors.isNotEmpty) {
      b.writeln('ОШИБКИ:');
      for (final e in result.errors) {
        b.writeln('  $e');
      }
      b.writeln();
    }
    b.writeln('РЕЗУЛЬТАТ:');
    for (final row in _resultRows()) {
      b.writeln('  ${row.$1}: ${row.$2}');
    }
    return b.toString();
  }

  /// Текстовая сводка: Android — «Поделиться»; Windows — в буфер обмена
  /// (#189: сводка нужна, чтобы вставить её в письмо или мессенджер; файл
  /// даёт PDF-отчёт).
  Future<FileDelivery> shareText() => deliverTextToClipboard(
      text: buildText(),
      copiedMessage: 'Текстовая сводка скопирована в буфер обмена');

  /// PDF-отчёт: Android — «Поделиться»; Windows — «Сохранить как» (#189).
  Future<FileDelivery> sharePdf() async {
    final bytes = await buildPdf();
    return deliverFile(
        bytes: bytes,
        fileName: 'filter_calc_${DateTime.now().millisecondsSinceEpoch}.pdf',
        shareText: mode.title);
  }

  /// Генерация PDF (шрифт Roboto — поддержка кириллицы).
  Future<Uint8List> buildPdf() async {
    final fontData = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
    final boldData = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
    final font = pw.Font.ttf(fontData);
    final bold = pw.Font.ttf(boldData);

    // Рамка снимка (#96/#101): ширина — вся полезная ширина листа,
    // высота — половина ФАКТИЧЕСКИ доступной высоты страницы раздела
    // (требование «не более двух снимков на страницу» должно
    // выполняться, а не быть декларацией). Из бюджета вычитаются:
    //  - footer — есть на каждой странице; высота его единственной
    //    строки выводится из метрик того же шрифта и [_footerFontSize];
    //  - заголовок раздела «Фотографии изделия» с отступом под ним —
    //    он съедает бюджет первой страницы раздела: без этого вычета
    //    два снимка сошлись бы на второй странице и не сошлись на
    //    первой;
    //  - отступы под снимками ([_photoGap], тот же, что в _pdfPhoto).
    // Числом ничего не пишется (З2); MultiPage раскладывает детей
    // ровно в этих constraints (multi_page.dart).
    const pageFormat = PdfPageFormat.a4;
    const margin = pw.EdgeInsets.all(40);
    final photoMaxW = pageFormat.width - margin.horizontal;
    // Высота строки — из hhea-метрик того же TTF (теми же значениями
    // пользуется сам пакет в PdfTtfFont), числом не пишется (З2).
    double lineH(TtfParser f, double fontSize) =>
        (f.ascent - f.descent) / f.unitsPerEm * fontSize;
    final footerH = lineH(TtfParser(fontData), _footerFontSize);
    final photoHeaderH =
        lineH(TtfParser(boldData), _photoHeaderFontSize) + _photoHeaderGap;
    final photoMaxH = (pageFormat.height -
            margin.vertical -
            footerH -
            photoHeaderH -
            2 * _photoGap) /
        2;
    final doc = pw.Document();
    final warning = _provisionalWarning;
    // #96: фото читаются и проверяются до сборки документа; битый или
    // удалённый файл пропускается и не роняет отчёт (по образцу
    // SizePhotoStore.addAll, где ошибка одного файла не роняет пачку).
    final photoImages = <pw.MemoryImage>[];
    for (final f in photos) {
      try {
        photoImages.add(pw.MemoryImage(await f.readAsBytes()));
      } catch (_) {
        // снимок пропускается, документ строится без него
      }
    }
    // #92: pw.MultiPage вместо одностраничного pw.Page — содержимое
    // (~1068 pt против полезных 762 pt на A4) больше не обрезается молча.
    doc.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        margin: margin,
        // pw.Spacer() в MultiPage не работает — нижняя подпись переехала
        // в footer вместе с нумерацией «стр. N из M».
        footer: (ctx) => pw.Container(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Профиль гофры — треугольный. Скорость фильтрации по '
            'эффективной площади. · Стр. ${ctx.pageNumber} из ${ctx.pagesCount}',
            style: pw.TextStyle(
                font: font, fontSize: _footerFontSize, color: PdfColors.grey),
          ),
        ),
        build: (ctx) {
          return [
            pw.Text('КАЛЬКУЛЯТОР КАРТРИДЖНЫХ ФИЛЬТРОВ',
                style: pw.TextStyle(font: bold, fontSize: 16)),
            pw.SizedBox(height: 4),
            pw.Text(
                '${modeTitleFor(mode, calcMode)} · ${_dateFmt.format(now())}',
                style: pw.TextStyle(font: font, fontSize: 10)),
            // #89: заметный блок под заголовком, до входных данных —
            // жирным, в рамке цвета предупреждения, не мелким шрифтом.
            if (warning != null) ...[
              pw.SizedBox(height: 12),
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  color: PdfColors.amber50,
                  border: pw.Border.all(color: PdfColors.orange800, width: 1.5),
                ),
                child: pw.Text(warning,
                    style: pw.TextStyle(
                        font: bold, fontSize: 11, color: PdfColors.red900)),
              ),
            ],
            pw.SizedBox(height: 16),
            pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Входные данные',
                      style: pw.TextStyle(font: bold, fontSize: 12)),
                  pw.SizedBox(height: 6),
                  _pdfTable(
                    font,
                    [
                      for (final f in _inputFields())
                        [
                          f.label,
                          '${_num(values[f.key] ?? f.defaultValue)} ${f.unit}'
                        ],
                      if (calcMode == CalcMode.byN)
                        ['Режим ввода', drivingLabel(calcMode)],
                      for (final row in _conditionRows()) [row.$1, row.$2],
                    ],
                  ),
                  if (demoMaterial) ...[
                    pw.SizedBox(height: 4),
                    pw.Text(_demoDataLine,
                        style: pw.TextStyle(font: font, fontSize: 9)),
                  ],
                ]),
            pw.SizedBox(height: 16),
            // #92: ошибки не отменяют остальное — блок ошибок, затем
            // таблица результата и схема выводятся всегда.
            if (result.errors.isNotEmpty) ...[
              pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Ошибки',
                        style: pw.TextStyle(font: bold, fontSize: 12)),
                    pw.SizedBox(height: 6),
                    pw.Text(result.errors.join('\n'),
                        style: pw.TextStyle(font: font, color: PdfColors.red)),
                  ]),
              pw.SizedBox(height: 16),
            ],
            pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Результат',
                      style: pw.TextStyle(font: bold, fontSize: 12)),
                  pw.SizedBox(height: 6),
                  _pdfTable(font, [
                    for (final row in _resultRows()) [row.$1, row.$2],
                  ]),
                ]),
            pw.SizedBox(height: 16),
            pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Схема (не в масштабе)',
                      style: pw.TextStyle(font: bold, fontSize: 12)),
                  pw.SizedBox(height: 6),
                  _pdfDiagram(font),
                ]),
            // #96: раздел только в PDF (в текстовую сводку фото не идут —
            // голдены #63 побайтовые); при отсутствии снимков раздел
            // не выводится вовсе.
            if (photoImages.isNotEmpty) ...[
              pw.SizedBox(height: 16),
              pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Фотографии изделия',
                        style: pw.TextStyle(
                            font: bold, fontSize: _photoHeaderFontSize)),
                    pw.SizedBox(height: _photoHeaderGap),
                    for (final image in photoImages)
                      _pdfPhoto(image, photoMaxW, photoMaxH),
                  ]),
            ],
          ];
        },
      ),
    );
    return doc.save();
  }

  /// Снимок для раздела «Фотографии изделия» (#96): по ширине листа
  /// с сохранением пропорций, высота ограничена [maxH]; масштаб
  /// ограничен единицей (#101) — снимок уже полезной ширины листа не
  /// растягивается и не мылится. JPEG вставляется пакетом как есть,
  /// без перекодирования (файл уже ужат до 1920 px при сохранении
  /// в SizePhotoStore).
  pw.Widget _pdfPhoto(pw.MemoryImage image, double maxW, double maxH) {
    final iw = (image.width ?? 1).toDouble();
    final ih = (image.height ?? 1).toDouble();
    final scale = math.min(1.0, math.min(maxW / iw, maxH / ih));
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: _photoGap),
      child: pw.Image(image, width: iw * scale, height: ih * scale),
    );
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
        // Switch без default (#87): новая форма — ошибка компиляции.
        switch (mode.shape) {
          case FilterShape.cylinder:
            final ratio = (v('height') == 0 ? 1.0 : v('dOut') / v('height'))
                .clamp(0.25, 4.0);
            final bodyW = bodyH * ratio > size.x ? size.x : bodyH * ratio;
            final x0 = (size.x - bodyW) / 2;
            final inW = bodyW *
                (v('dOut') == 0 ? 0.5 : (v('dIn') / v('dOut')).clamp(0.05, 1.0));
            cx = x0 + bodyW / 2;
            canvas.drawRect(x0, top, bodyW, bodyH);
            canvas.drawRect(cx - inW / 2, top, inW, bodyH);
          case FilterShape.cone:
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
          case FilterShape.oval:
            // Продольное сечение овала — как у цилиндра: обечайка по A,
            // сердцевина по A_in, короткие штрихи гофры между ними
            // (#119, часть 2).
            final ratio = (v('height') == 0 ? 1.0 : v('aOut') / v('height'))
                .clamp(0.25, 4.0);
            final bodyW = bodyH * ratio > size.x ? size.x : bodyH * ratio;
            final x0 = (size.x - bodyW) / 2;
            cx = x0 + bodyW / 2;
            final inW = bodyW *
                (v('aOut') == 0
                    ? 0.5
                    : (v('aIn') / v('aOut')).clamp(0.05, 1.0));
            canvas.drawRect(x0, top, bodyW, bodyH);
            canvas.drawRect(cx - inW / 2, top, inW, bodyH);
            for (var i = 1; i < 6; i++) {
              final fx = x0 + bodyW * i / 6;
              final fix = cx - inW / 2 + inW * i / 6;
              canvas
                ..moveTo(fx, top)
                ..lineTo(fix, top)
                ..moveTo(fx, bottom)
                ..lineTo(fix, bottom);
            }
        }
        canvas.strokePath();
      },
    );
    // Switch без default (#87): новая форма — ошибка компиляции.
    final sectionCaption = switch (mode.shape) {
      FilterShape.cylinder =>
        'Сечение: L = ${_num(v('height'))} мм · D_out = ${_num(v('dOut'))} мм · D_in = ${_num(v('dIn'))} мм',
      FilterShape.cone =>
        'Сечение: L = ${_num(v('height'))} мм · D_верх = ${_num(v('dOutTop'))} мм · D_низ = ${_num(v('dOutBottom'))} мм · D_in_низ = ${_num(v('dInBottom'))} мм',
      FilterShape.oval =>
        'Сечение: L = ${_num(v('height'))} мм · A = ${_num(v('aOut'))} мм · '
            'B = ${_num(v('bOut'))} мм · A_in = ${_num(v('aIn'))} мм · '
            'B_in = ${_num(v('bIn'))} мм',
    };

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

    // Вид сверху — только для овала (#119, часть 2): два концентрических
    // эллипса (наружный aOut×bOut, внутренний aIn×bIn). В PDF нет Theme,
    // поэтому нейтральная палитра — это не нарушение запрета на
    // захардкоженные цвета в lib/ui/cartridge_diagram.dart.
    final topView = pw.CustomPaint(
      size: const PdfPoint(220, 110),
      painter: (canvas, size) {
        canvas
          ..setColor(stroke)
          ..setLineWidth(1);
        final a = v('aOut'), b = v('bOut');
        final ratio = ((a <= 0 || b <= 0) ? 1.0 : a / b).clamp(0.25, 4.0);
        final cx = size.x / 2, cy = size.y / 2;
        var rx = size.x / 2 - 6;
        var ry = rx / ratio;
        if (ry > size.y / 2 - 6) {
          ry = size.y / 2 - 6;
          rx = ry * ratio;
        }
        final irx = a <= 0 ? rx * 0.5 : rx * (v('aIn') / a).clamp(0.05, 1.0);
        final iry = b <= 0 ? ry * 0.5 : ry * (v('bIn') / b).clamp(0.05, 1.0);
        canvas.drawEllipse(cx, cy, rx, ry);
        canvas.strokePath();
        canvas.drawEllipse(cx, cy, irx, iry);
        canvas.strokePath();
      },
    );

    return pw.Row(children: [
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        section,
        if (mode.shape == FilterShape.oval) ...[
          pw.SizedBox(height: 4),
          topView,
          pw.SizedBox(height: 2),
          pw.Text('Вид сверху — схематично, не в масштабе',
              style: pw.TextStyle(font: font, fontSize: 8)),
        ],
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

  /// Условия расчёта (#29): материал, пыль/режим, типоразмер,
  /// температура/среда, допуск ΔP₀ и использованная константа C.
  List<(String, String)> _conditionRows() {
    final rows = <(String, String)>[];
    final m = material;
    if (m != null) {
      rows.add((
        'Материал',
        '${m.name} (t ${_num(m.t)} мм, P ${_num(m.perm, 0)} л/(м²·с), '
        't_max ${m.tMax == null ? "—" : "${_num(m.tMax!, 0)} °C"}, '
        'химстойкость: ${m.chemResistant == true ? "да" : "нет"})'
      ));
    }
    rows.add((
      'Пыль / режим работы',
      '${dustTypeName ?? "Ручной ввод"} · '
      '${workMode == WorkMode.static_ ? "Статический" : "Импульсная продувка"}'
    ));
    if (sizeName != null) rows.add(('Типоразмер', sizeName!));
    rows.add((
      'Температура газа',
      gasTemperature == null ? '—' : '${_num(gasTemperature!, 0)} °C'
    ));
    rows.add(('Среда', aggressive ? 'агрессивная' : 'обычная'));
    rows.add(('Допустимое ΔP₀', '${_num(dpAllowed ?? kDefaultDpAllowed, 0)} Па'));
    rows.add(('Константа C', '${_num(constructionC ?? kDefaultConstructionC, 1)} Па/(м/мин)'));
    return rows;
  }

  /// Текст статуса контроля для отчёта (#29).
  static String controlStatusText(CheckStatus s) => switch (s) {
        CheckStatus.ok => 'ОК',
        CheckStatus.warning => 'ВНИМАНИЕ',
        CheckStatus.notApplicable => 'НЕ ПРИМЕНИМО',
        CheckStatus.unknown => '—',
      };

  /// Подписи строк результата — те же, что в сводке и PDF (#137):
  /// легенда обязана объяснять каждую, тест ловит строку без статьи.
  /// Только чтение; отчёт строится как прежде.
  List<String> resultRowLabels() => [for (final r in _resultRows()) r.$1];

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
    final c = _num(constructionC ?? kDefaultConstructionC, 1);
    final vExpl = velocityLimitExplanation(r);
    // P_out: если периметр задан измерением, в строке это видно без сносок.
    final pOutMeasured = values['pOutMeasured'];
    final pOutLabel = (pOutMeasured != null && pOutMeasured > 0)
        ? 'Наружный периметр (P_out, измеренный)'
        : 'Наружный периметр (P_out)';
    // W_in: для овала это минимум на концах большой оси (на ~15 % меньше
    // среднего P_in/N), а не одинаковый по контуру шаг у корня.
    final wInLabel = mode.shape == FilterShape.oval
        ? 'Шаг у сердцевины — минимум на концах большой оси (W_in)'
        : 'Шаг у сердцевины (W_in)';

    return [
      ('Высота гофры (H)', '${f(r.pleatHeight)} мм'),
      // Switch без default (#87): новая форма — ошибка компиляции.
      ...switch (mode.shape) {
        FilterShape.cone => [
            ('Образующая конуса (l)', '${f(r.coneSlant)} мм'),
            ('Средний диаметр (D_eff)', '${f(r.dEff)} мм'),
            ('Рабочая образующая (l_раб)', '${f(r.workingLength)} мм'),
          ],
        FilterShape.cylinder => [
            ('Рабочая высота полотна (L_раб)', '${f(r.workingLength)} мм'),
          ],
        FilterShape.oval => [
            ('Рабочая высота полотна (L_раб)', '${f(r.workingLength)} мм'),
            (pOutLabel, '${f(r.perimeterOuter)} мм'),
            ('Внутренний периметр (P_in)', '${f(r.perimeterInner)} мм'),
            ('Мин. радиус кривизны (ρ_min)', '${f(r.curvatureRadiusMin)} мм'),
          ],
      },
      ('Шаг гофры расчётный (W)', '${f(r.pitchCalc)} мм'),
      ('Число гофр (N)', '${r.pleatCount ?? "—"} шт'),
      ('Шаг гофры фактический (W_факт)', '${f(r.pitchFact)} мм'),
      ('β фактический', f(r.betaFact)),
      ('Длина одной гофры (L_pleat)', '${f(r.pleatLength)} мм'),
      ('Общая длина гофры (L_total)', '${f(r.totalLength, 3)} м'),
      (
        calcMode == CalcMode.byArea
            ? 'Площадь фактическая (A_факт)'
            : 'Площадь фильтрации (A)',
        '${f(r.area, 3)} м²'
      ),
      if (calcMode == CalcMode.byArea)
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
      // #117 шаг 4: чем ограничено v_доп + две несработавшие величины.
      (
        'Допустимая скорость (v_доп)',
        vExpl == null
            ? '—'
            : '${f(r.velocityAllowed)} м/мин — ${vExpl.reason}'
                '${vExpl.others.isEmpty ? '' : ' ${vExpl.others}'}',
      ),
      ('Требуемая площадь (A_треб)', '${f(r.areaRequired, 3)} м²'),
      ('Допустимый расход (Q_max)', '${f(r.flowMax, 1)} м³/ч'),
      (
        wInLabel,
        '${f(r.pitchInner)} мм ${pleatStatus()}'.trim()
      ),
      ('Мин. допустимый W_in', '${f(r.pitchInnerMin)} мм'),
      // Трёхстрочная расшифровка ΔP₀ (#29): полотно + конструкция
      // (с использованным C) = итого против допуска.
      ('ΔP₀ полотна', '${f(r.pressureDropMedia, 1)} Па'),
      ('ΔP₀ конструкции (C=$c)', '${f(r.pressureDropConstruction, 1)} Па'),
      ('ΔP₀ картриджа — итого', '${f(r.pressureDropTotal, 1)} Па'),
      ('Допуск ΔP₀', '${_num(dpAllowed ?? kDefaultDpAllowed, 0)} Па'),
      (
        'Чистый картридж на этой скорости',
        r.pressureDropTotal == null
            ? '—'
            : '${f(r.pressureDropTotal, 1)} Па из ваших '
                '${_num(dpAllowed ?? kDefaultDpAllowed, 0)}',
      ),
      ('Масса полотна', '${f(r.mediaMass, 3)} кг'),
      ('Контроль скорости', controlStatusText(r.velocityStatus)),
      ('Контроль гофрировки', pleatStatus().isEmpty ? '—' : pleatStatus()),
      ('Контроль сопротивления', controlStatusText(r.pressureStatus)),
      ('Контроль температуры', controlStatusText(r.temperatureStatus)),
      ('Контроль химстойкости', controlStatusText(r.chemStatus)),
      ('Контроль высоты гофры', controlStatusText(r.hMaxStatus)),
    ];
  }

  static String _num(double v, [int digits = 2]) {
    if (v == v.roundToDouble() && v.abs() >= 100) return v.toStringAsFixed(0);
    return v.toStringAsFixed(digits);
  }
}
