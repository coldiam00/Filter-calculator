/// Схема картриджа (#30, #194): продольное сечение и вид сверху с ходом
/// гофры. CustomPainter, цвета — только из ColorScheme (светлая и тёмная
/// тема работают автоматически; захардкоженные цвета запрещены).
///
/// Схема НЕ В МАСШТАБЕ: соотношение сторон клипится в коридор 1:4 … 4:1,
/// чтобы при L=1000 и D=100 картинка не вырождалась в нитку; пропорции
/// внутри коридора читаются (конус — конусом, глубокая гофра — глубокой).
///
/// Вид сверху (#194) — для всех форм вместо фрагмента профиля гофры:
/// контуры пакета и зигзаг с реальным числом складок N из результата
/// ядра (вершины на наружном контуре, корни на внутреннем). Шаг на экране
/// мельче [kDensePitchPx] — рядом увеличенный сектор. Числа у обозначений —
/// по #177 («D_out = 400»), «мм» один раз под схемой; только экран, PDF
/// рисует схему своим кодом. Ничего не пересчитывается: числа — из полей
/// и CalcResult, размеры на рисунке — лишь пропорции контуров.
///
/// Чистая логика (тестируется без виджетов): [clampToCorridor],
/// [sectionDimensions], [topViewDimensions], [pleatDimensions],
/// [errorDimensionKeys], [sectionLabelRects], [topViewGeometry],
/// [zoomSectorGeometry] (#58).
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engine/calculator.dart';
import 'results_view.dart' show fmt;

/// Коридор соотношения сторон схемы: 1:4 … 4:1 (спецификация #30).
const kMinAspect = 1 / 4;
const kMaxAspect = 4 / 1;

/// Клип соотношения сторон в коридор 1:4 … 4:1.
double clampToCorridor(double ratio) => ratio.clamp(kMinAspect, kMaxAspect);

/// Размерная линия схемы: подпись и ключ поля ввода (null — величина
/// расчётная, интерактив недоступен).
class DiagramDimension {
  final String label;
  final String? fieldKey;

  const DiagramDimension(this.label, this.fieldKey);
}

/// Размеры продольного сечения по форме (#30):
/// цилиндр — L, h, D_out, D_in; конус — L, h, D_верх, D_низ, D_in_низ.
List<DiagramDimension> sectionDimensions(FilterShape shape) => switch (shape) {
      FilterShape.cylinder => const [
          DiagramDimension('L', 'height'),
          DiagramDimension('h', 'capsHeight'),
          DiagramDimension('D_out', 'dOut'),
          DiagramDimension('D_in', 'dIn'),
        ],
      FilterShape.cone => const [
          DiagramDimension('L', 'height'),
          DiagramDimension('h', 'capsHeight'),
          DiagramDimension('D_верх', 'dOutTop'),
          DiagramDimension('D_низ', 'dOutBottom'),
          DiagramDimension('D_in_низ', 'dInBottom'),
        ],
      // Овал (#119, часть 2): продольное сечение подписывает только L и h —
      // оси уходят на вид сверху, чтобы не было двух размерных линий на
      // одну величину.
      FilterShape.oval => const [
          DiagramDimension('L', 'height'),
          DiagramDimension('h', 'capsHeight'),
        ],
    };

/// Размеры вида сверху овала (#119, часть 2): наружный и внутренний
/// контуры по обеим осям.
List<DiagramDimension> ovalTopDimensions() => const [
      DiagramDimension('A', 'aOut'),
      DiagramDimension('A_in', 'aIn'),
      DiagramDimension('B', 'bOut'),
      DiagramDimension('B_in', 'bIn'),
    ];

/// Величины гофры на виде сверху (#194, раньше — фрагмент профиля #30):
/// H, W_факт, W_in — расчётные (из CalcResult), t — поле ввода толщины.
List<DiagramDimension> pleatDimensions() => const [
      DiagramDimension('H', null),
      DiagramDimension('W_факт', null),
      DiagramDimension('W_in', null),
      DiagramDimension('t', 'thickness'),
    ];

/// Размеры вида сверху (#194): контуры по форме + величины гофры.
/// Конус — оба контура, верх и низ (решение координатора 03.10.2026).
List<DiagramDimension> topViewDimensions(FilterShape shape) => [
      // Switch без default (#87): новая форма — ошибка компиляции.
      ...switch (shape) {
        FilterShape.cylinder => const [
            DiagramDimension('D_out', 'dOut'),
            DiagramDimension('D_in', 'dIn'),
          ],
        FilterShape.cone => const [
            DiagramDimension('D_верх', 'dOutTop'),
            DiagramDimension('D_низ', 'dOutBottom'),
            DiagramDimension('D_in_низ', 'dInBottom'),
          ],
        FilterShape.oval => ovalTopDimensions(),
      },
      ...pleatDimensions(),
    ];

/// Размеры, подсвечиваемые красным, по статусам результата (#30):
/// маппинг существующих ошибок/контролей ядра на размерные линии.
Set<String> errorDimensionKeys(CalcResult r, FilterShape shape) {
  final keys = <String>{};
  for (final e in r.errors) {
    if (e.contains('D_in_низ ≥ D_низ')) {
      keys.addAll(['dInBottom', 'dOutBottom']);
    } else if (e.contains('D_in ≥ D_out')) {
      keys.addAll(['dIn', 'dOut']);
    } else if (e.contains('диаметры должны быть')) {
      // Switch без default (#87): новая форма — ошибка компиляции.
      keys.addAll(switch (shape) {
        FilterShape.cylinder => ['dOut', 'dIn'],
        FilterShape.cone => ['dOutTop', 'dOutBottom', 'dInBottom'],
        FilterShape.oval => ['aOut', 'bOut', 'aIn', 'bIn'],
      });
    } else if (e.contains('размеры должны быть')) {
      // Овал: невалидные оси (≤ 0). У овала текст «размеры», а не «диаметры».
      keys.addAll(['aOut', 'bOut', 'aIn', 'bIn']);
    } else if (e.contains('переставлены местами')) {
      // Овал (#119, часть 2): B > A — большая/малая оси перепутаны.
      keys.addAll(['aOut', 'bOut']);
    } else if (e.contains('оси уменьшаются несогласованно')) {
      keys.addAll(['aOut', 'bOut', 'aIn', 'bIn']);
    } else if (e.contains('A_in ≥ A_out')) {
      keys.addAll(['aOut', 'aIn']);
    } else if (e.contains('h ≥ L')) {
      keys.addAll(['capsHeight', 'height']);
    } else if (e.contains('L ≤ 0')) {
      keys.add('height');
    }
  }
  // Смыкание складок у сердцевины — проблема внутреннего диаметра/W_in.
  if (r.pleatStatus == PleatStatus.warning) {
    // Switch без default (#87): новая форма — ошибка компиляции.
    keys.add(switch (shape) {
      FilterShape.cylinder => 'dIn',
      FilterShape.cone => 'dInBottom',
      FilterShape.oval => 'aIn',
    });
  }
  return keys;
}

/// Шаг гофры на экране (px), мельче которого линии зигзага сливаются в
/// полосу (#194): рисунок всё равно с реальным N, а рядом — увеличенный
/// сектор, где складки различимы.
const kDensePitchPx = 3.0;

/// Угол увеличенного сектора, градусы (#194: «около 30°»). При очень
/// большом N сектор сужается, чтобы складки в нём оставались различимы.
const kZoomSectorDeg = 30.0;

/// Ключи холстов схемы — для тестов и хит-теста.
const kSectionCanvasKey = ValueKey<String>('diagram-section');
const kTopCanvasKey = ValueKey<String>('diagram-top');
const kZoomCanvasKey = ValueKey<String>('diagram-zoom');

/// Подпись размера по #177: «обозначение = число»; числа нет (поле пусто,
/// расчёта нет) — только обозначение, без «= 0» и «= null».
String dimensionText(String label, String? number) =>
    number == null ? label : '$label = $number';

/// Число поля ввода — так же, как в самом поле: целое без дробной части
/// (правило `_toText` экрана расчёта).
String? _inputNumber(double? v) => v == null
    ? null
    : v == v.roundToDouble()
        ? v.toStringAsFixed(0)
        : v.toString();

/// Расчётная величина — формат результатов ([fmt], два знака).
String? _calcNumber(double? v) => v == null ? null : fmt(v);

/// Подпись вида сверху «N = …» (#194); расчёта нет — «N — нет расчёта».
String pleatCountCaption(CalcResult? r) {
  final n = r?.pleatCount;
  return (n == null || n <= 0) ? 'N — нет расчёта' : 'N = $n';
}

/// Наименьшая ширина холста, при которой сечение и вид сверху встают
/// рядом в широкой раскладке (#204). Уже — одно под другим, как на
/// телефоне.
const kSideBySideMinCanvasWidth = 300.0;

/// Промежуток между сечением и видом сверху, стоящими рядом (#204).
const kSideBySideGap = 16.0;

/// Встанут ли сечение и вид сверху рядом в ширину [width] (#204).
bool diagramSideBySide(double width) =>
    (width - kSideBySideGap) / 2 >= kSideBySideMinCanvasWidth;

/// Схема картриджа: продольное сечение + вид сверху с ходом гофры (#194).
class CartridgeDiagram extends StatelessWidget {
  final FilterShape shape;
  final Map<String, double> values;
  final CalcResult? result;

  /// Ключ поля в фокусе — его размер утолщён и окрашен в primary.
  final String? focusedKey;

  /// Тап по размеру → скролл к полю и фокус (для расчётных величин null).
  final void Function(String fieldKey)? onDimensionTap;

  /// Широкая раскладка (#204): сечение и вид сверху рядом, если ширины
  /// хватает ([diagramSideBySide]), иначе одно под другим. Телефон —
  /// false: всегда одно под другим.
  final bool allowSideBySide;

  const CartridgeDiagram({
    super.key,
    required this.shape,
    required this.values,
    this.result,
    this.focusedKey,
    this.onDimensionTap,
    this.allowSideBySide = false,
  });

  @override
  Widget build(BuildContext context) {
    if (!allowSideBySide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ..._sectionPart(context),
          const SizedBox(height: 12),
          ..._topPart(context),
          ..._footer(context),
        ],
      );
    }
    return LayoutBuilder(builder: (context, constraints) {
      if (!diagramSideBySide(constraints.maxWidth)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ..._sectionPart(context),
            const SizedBox(height: 12),
            ..._topPart(context),
            ..._footer(context),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _sectionPart(context),
                ),
              ),
              const SizedBox(width: kSideBySideGap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _topPart(context),
                ),
              ),
            ],
          ),
          ..._footer(context),
        ],
      );
    });
  }

  TextStyle? _captionStyle(BuildContext context) => Theme.of(context)
      .textTheme
      .bodySmall
      ?.copyWith(color: Theme.of(context).colorScheme.outline);

  Set<String> get _errors =>
      result == null ? const <String>{} : errorDimensionKeys(result!, shape);

  /// Продольное сечение с подписью.
  List<Widget> _sectionPart(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final errors = _errors;
    return [
      _DiagramCanvas(
        canvasKey: kSectionCanvasKey,
        painterFor: (_) => _SectionPainter(
          scheme: scheme,
          shape: shape,
          values: values,
          focusedKey: focusedKey,
          errorKeys: errors,
        ),
        onTap: onDimensionTap,
      ),
      Text('Сечение картриджа — схематично, не в масштабе',
          style: _captionStyle(context)),
    ];
  }

  /// Вид сверху с подписью и увеличенным сектором.
  List<Widget> _topPart(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final errors = _errors;
    final captionStyle = _captionStyle(context);
    return [
      _DiagramCanvas(
        canvasKey: kTopCanvasKey,
        painterFor: (_) => _TopPainter(
          scheme: scheme,
          shape: shape,
          values: values,
          result: result,
          focusedKey: focusedKey,
          errorKeys: errors,
        ),
        onTap: onDimensionTap,
      ),
      Text(
          'Вид сверху — ход гофры · ${pleatCountCaption(result)} · '
          'схематично, не в масштабе',
          style: captionStyle),
      // Увеличенный сектор (#194): только когда на общем виде шаг мельче
      // порога. Решение — по той же ширине, что у вида сверху.
      LayoutBuilder(builder: (context, constraints) {
        final top = _TopPainter(
          scheme: scheme,
          shape: shape,
          values: values,
          result: result,
        ).layout(constraints.maxWidth);
        final n = result?.pleatCount;
        if (!top.dense || n == null) return const SizedBox.shrink();
        final zoom = zoomSectorGeometry(
            width: constraints.maxWidth, n: n, depthRatio: top.depthRatio);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            _DiagramCanvas(
              canvasKey: kZoomCanvasKey,
              painterFor: (w) => _ZoomPainter(
                  scheme: scheme, n: n, depthRatio: top.depthRatio),
            ),
            Text(
                'Увеличенный сектор ≈ ${zoom.degrees.round()}° '
                '(отмечен на виде сверху): складок в нём — ${zoom.folds}',
                style: captionStyle),
          ],
        );
      }),
    ];
  }

  /// Пояснение смыкания и «мм» — под схемой целиком.
  List<Widget> _footer(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final warning = result?.pleatStatus == PleatStatus.warning;
    return [
      // Контроль смыкания складок у сердцевины (W_in < 2t + g) — красный
      // W_in на виде сверху и пояснение своей строкой.
      if (warning)
        Text('W_in < 2t + g — складки сомкнуты у сердцевины',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: scheme.error)),
      const SizedBox(height: 4),
      // «мм» — один раз под схемой (#177).
      Text('Размеры — в мм', style: _captionStyle(context)),
    ];
  }
}

/// Холст схемы: тап-хит-тест по подписям и размерным линиям.
abstract class _DiagramPainter extends CustomPainter {
  /// Высота холста при ширине [width].
  double heightFor(double width);

  /// Ключ поля в точке [pos]; null — мимо или величина расчётная.
  String? dimensionAt(Offset pos, Size size);
}

/// Холст схемы с тап-хит-тестом по зонам размерных линий.
class _DiagramCanvas extends StatelessWidget {
  final Key canvasKey;
  final _DiagramPainter Function(double width) painterFor;
  final void Function(String fieldKey)? onTap;

  const _DiagramCanvas(
      {required this.canvasKey, required this.painterFor, this.onTap});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final painter = painterFor(width);
      final size = Size(width, painter.heightFor(width));
      return SizedBox(
        width: size.width,
        height: size.height,
        child: GestureDetector(
          onTapUp: onTap == null
              ? null
              : (d) {
                  final key = painter.dimensionAt(d.localPosition, size);
                  if (key != null) onTap!(key);
                },
          child: CustomPaint(key: canvasKey, size: size, painter: painter),
        ),
      );
    });
  }
}

/// Состояние размерной линии: обычная / в фокусе / ошибка.
enum _DimState { normal, focused, error }

Color _dimColor(ColorScheme scheme, _DimState state) => switch (state) {
      _DimState.error => scheme.error,
      _DimState.focused => scheme.primary,
      _DimState.normal => scheme.onSurfaceVariant,
    };

/// Измеренная подпись размера (12 пт; фокус и ошибка — жирным).
TextPainter _labelPainter(
        String text, ColorScheme scheme, _DimState state, double maxWidth) =>
    TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: _dimColor(scheme, state),
          fontSize: 12,
          fontWeight:
              state == _DimState.normal ? FontWeight.normal : FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);

/// Размерная линия с засечками на концах.
void _drawDimension(
    Canvas canvas, ColorScheme scheme, _DimState state, Offset a, Offset b) {
  final paint = Paint()
    ..color = _dimColor(scheme, state)
    ..strokeWidth = state == _DimState.focused ? 3.0 : 1.2;
  canvas.drawLine(a, b, paint);
  final dir = b - a;
  final perp =
      dir.dy.abs() > dir.dx.abs() ? const Offset(4, 0) : const Offset(0, 4);
  canvas.drawLine(a - perp, a + perp, paint);
  canvas.drawLine(b - perp, b + perp, paint);
}

/// Размерная линия со стрелками на концах (макет #93).
void _drawArrowLine(Canvas canvas, Paint paint, Offset a, Offset b) {
  canvas.drawLine(a, b, paint);
  const wing = 5.0;
  const cos30 = 0.8660254, sin30 = 0.5;
  for (final (tip, from) in [(a, b), (b, a)]) {
    final d = tip - from;
    if (d.distance == 0) continue;
    final u = d / d.distance;
    final w1 = Offset(u.dx * cos30 - u.dy * sin30, u.dx * sin30 + u.dy * cos30);
    final w2 =
        Offset(u.dx * cos30 + u.dy * sin30, -u.dx * sin30 + u.dy * cos30);
    canvas.drawLine(tip, tip + w1 * wing, paint);
    canvas.drawLine(tip, tip + w2 * wing, paint);
  }
}

/// Штриховой контур: путь [path] рисуется штрихами [dash] через [gap].
void _drawDashed(Canvas canvas, Path path, Paint paint,
    {double dash = 6, double gap = 4}) {
  for (final metric in path.computeMetrics()) {
    var d = 0.0;
    while (d < metric.length) {
      canvas.drawPath(metric.extractPath(d, d + dash), paint);
      d += dash + gap;
    }
  }
}

/// Rect подписи, зажатый в холст (#58): подпись целиком внутри, с
/// запасом 1 px у правого и нижнего края (край холста не его точка).
Rect _clampedToCanvas(Offset at, Size label, Size canvas) {
  final maxX = (canvas.width - label.width - 1).clamp(0.0, double.infinity);
  final maxY = (canvas.height - label.height - 1).clamp(0.0, double.infinity);
  return Offset(at.dx.clamp(0.0, maxX), at.dy.clamp(0.0, maxY)) & label;
}

/// Геометрия продольного сечения: контур + зоны размерных линий.
class _SectionGeometry {
  /// Контур: точки обечайки (прямоугольник/трапеция) и сердцевины.
  final List<Offset> outer;
  final List<Offset> inner;
  final double capTopY;
  final double capBottomY;

  /// Размерные линии: ключ поля → (начало, конец).
  final Map<String, (Offset, Offset)> dims;

  /// Подписи: ключ поля → (измеренный текст, Rect в холсте).
  final Map<String, (TextPainter, Rect)> labels;

  const _SectionGeometry({
    required this.outer,
    required this.inner,
    required this.capTopY,
    required this.capBottomY,
    required this.dims,
    required this.labels,
  });
}

/// Продольное сечение: цилиндр, конус или овал (по большой оси).
class _SectionPainter extends _DiagramPainter {
  final ColorScheme scheme;
  final FilterShape shape;
  final Map<String, double> values;
  final String? focusedKey;
  final Set<String> errorKeys;

  _SectionPainter({
    required this.scheme,
    required this.shape,
    required this.values,
    this.focusedKey,
    this.errorKeys = const {},
  });

  /// Высота холста сечения — постоянная.
  static const height = 190.0;

  @override
  double heightFor(double width) => height;

  _DimState _stateOf(String key) => errorKeys.contains(key)
      ? _DimState.error
      : key == focusedKey
          ? _DimState.focused
          : _DimState.normal;

  TextPainter _tp(String key, double maxWidth) {
    final d = sectionDimensions(shape).firstWhere((d) => d.fieldKey == key);
    return _labelPainter(dimensionText(d.label, _inputNumber(values[key])),
        scheme, _stateOf(key), maxWidth);
  }

  /// Раскладка сечения в поле [size] — единая для paint, хит-теста и
  /// тестов (#58): подписи с числами (#177) измерены, левое поле под L и h
  /// — по самой широкой из них.
  _SectionGeometry layout(Size size) {
    final tps = {
      for (final d in sectionDimensions(shape))
        d.fieldKey!: _tp(d.fieldKey!, size.width),
    };
    final lh = tps.values.map((t) => t.height).reduce(math.max);
    // Слева: подпись (от x=2) + зазор + размерная L + место под h.
    final labelW =
        math.max(tps['height']!.width, tps['capsHeight']!.width) + 20;
    const dimPad = 20.0; // отступ нижних размеров от корпуса
    const top = 26.0; // место под верхний размер
    // Место под нижние размеры (#58): ряд = 20 (линия) + ~16 (подпись 12пт).
    // У конуса два ряда (D_низ и D_in_низ), у цилиндра и овала один.
    // Switch без default (#87): новая форма — ошибка компиляции.
    final bottom = size.height -
        switch (shape) {
          FilterShape.cylinder => 44,
          FilterShape.cone => 68,
          FilterShape.oval => 44,
        };
    final bodyH = bottom - top;

    final l = (values['height'] ?? 0).abs();
    final h = (values['capsHeight'] ?? 0).abs();
    double val(String k) => (values[k] ?? 0).abs();

    final bodyWMax = math.max(size.width - labelW - 24, 24.0);
    final dims = <String, (Offset, Offset)>{};

    // L — вертикально слева; h — короткий размер у верхней крышки.
    final capY = top + (l == 0 ? 0 : (h / l).clamp(0.0, 0.45)) * bodyH;
    dims['height'] = (Offset(labelW - 14, top), Offset(labelW - 14, bottom));
    dims['capsHeight'] = (Offset(labelW + 4, top), Offset(labelW + 4, capY));

    final List<Offset> outer;
    final List<Offset> inner;
    // Развилка по форме — switch без default (#87): новая форма —
    // ошибка компиляции здесь, а не отрисовка по ветке конуса.
    switch (shape) {
      case FilterShape.cylinder:
      case FilterShape.oval:
        // Овал (#119, часть 2) — как цилиндр по большой оси A; оси A/B и
        // A_in/B_in подписываются на виде сверху, здесь только L и h.
        final (dO, dI) = shape == FilterShape.cylinder
            ? (val('dOut'), val('dIn'))
            : (val('aOut'), val('aIn'));
        final ratio = clampToCorridor(l == 0 ? 1 : dO / l);
        final bodyW = bodyH * ratio > bodyWMax ? bodyWMax : bodyH * ratio;
        final x0 = labelW + (bodyWMax - bodyW) / 2;
        final inRatio = dO == 0 ? 0.5 : (dI / dO).clamp(0.05, 1.0);
        outer = [
          Offset(x0, top),
          Offset(x0 + bodyW, top),
          Offset(x0 + bodyW, bottom),
          Offset(x0, bottom),
        ];
        final inW = bodyW * inRatio;
        final ix = x0 + (bodyW - inW) / 2;
        inner = [
          Offset(ix, top),
          Offset(ix + inW, top),
          Offset(ix + inW, bottom),
          Offset(ix, bottom),
        ];
        if (shape == FilterShape.cylinder) {
          dims['dOut'] = (
            Offset(x0, bottom + dimPad),
            Offset(x0 + bodyW, bottom + dimPad),
          );
          dims['dIn'] = (Offset(ix, top - 7), Offset(ix + inW, top - 7));
        }
      case FilterShape.cone:
        // Конус: верх шире низа (β-конусы).
        final dTop = val('dOutTop');
        final dBottom = val('dOutBottom');
        final dMax = dTop > dBottom ? dTop : dBottom;
        final ratio = clampToCorridor(l == 0 ? 1 : dMax / l);
        final bodyW = bodyH * ratio > bodyWMax ? bodyWMax : bodyH * ratio;
        final cx = labelW + bodyWMax / 2;
        final topW = dMax == 0 ? bodyW : bodyW * dTop / dMax;
        final botW = dMax == 0 ? bodyW * 0.5 : bodyW * dBottom / dMax;
        outer = [
          Offset(cx - topW / 2, top),
          Offset(cx + topW / 2, top),
          Offset(cx + botW / 2, bottom),
          Offset(cx - botW / 2, bottom),
        ];
        final inW = dBottom == 0
            ? botW * 0.5
            : botW * (val('dInBottom') / dBottom).clamp(0.05, 1.0);
        inner = [
          Offset(cx - inW / 2, bottom - 1),
          Offset(cx + inW / 2, bottom - 1),
          Offset(cx + inW / 2, bottom),
          Offset(cx - inW / 2, bottom),
        ];
        dims['dOutTop'] =
            (Offset(cx - topW / 2, top - 7), Offset(cx + topW / 2, top - 7));
        dims['dOutBottom'] = (
          Offset(cx - botW / 2, bottom + dimPad),
          Offset(cx + botW / 2, bottom + dimPad),
        );
        // D_in_низ — вторым рядом ниже D_низ (#58): +24 к линии, чтобы
        // линия не проходила сквозь подпись D_низ (ряд выше, 20+16).
        dims['dInBottom'] = (
          Offset(cx - inW / 2, bottom + dimPad + 24),
          Offset(cx + inW / 2, bottom + dimPad + 24),
        );
    }

    // Подписи (#58): L и h — в левом поле от x=2, верхний размер — над
    // своей линией, нижние — под своими; все по центру линии и зажаты
    // в холст.
    final labels = <String, (TextPainter, Rect)>{};
    for (final e in dims.entries) {
      final tp = tps[e.key]!;
      final (a, b) = e.value;
      final midX = (a.dx + b.dx) / 2 - tp.width / 2;
      final at = switch (e.key) {
        'height' => Offset(2, (a.dy + b.dy) / 2 - tp.height / 2),
        'capsHeight' => Offset(2, (a.dy + b.dy) / 2 - tp.height / 2),
        _ when a.dy < top => Offset(midX, a.dy - 4 - lh),
        _ => Offset(midX, a.dy + 3),
      };
      labels[e.key] = (tp, _clampedToCanvas(at, tp.size, size));
    }

    return _SectionGeometry(
      outer: outer,
      inner: inner,
      capTopY: capY,
      capBottomY: bottom - (capY - top),
      dims: dims,
      labels: labels,
    );
  }

  @override
  String? dimensionAt(Offset pos, Size size) {
    final g = layout(size);
    // Зона тапа = размерная линия ∪ подпись (подпись с числом шире линии).
    for (final e in g.dims.entries) {
      final zone = Rect.fromPoints(e.value.$1, e.value.$2)
          .inflate(12)
          .expandToInclude(g.labels[e.key]!.$2);
      if (zone.contains(pos)) return e.key;
    }
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final g = layout(size);
    final outline = Paint()
      ..color = scheme.outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final fill = Paint()
      ..color = scheme.surfaceContainerHighest
      ..style = PaintingStyle.fill;

    // Корпус (гильза с полотном) и сердцевина.
    canvas.drawPath(Path()..addPolygon(g.outer, true), fill);
    canvas.drawPath(Path()..addPolygon(g.outer, true), outline);
    // Switch без default (#87): новая форма — ошибка компиляции.
    switch (shape) {
      case FilterShape.cylinder:
      case FilterShape.oval:
        canvas.drawPath(Path()..addPolygon(g.inner, true), outline);
      case FilterShape.cone:
        canvas.drawLine(g.inner[0], g.inner[1], outline);
    }
    // Линии крышек (h от краёв).
    final capPaint = Paint()
      ..color = scheme.outlineVariant
      ..strokeWidth = 1;
    canvas.drawLine(Offset(g.outer[3].dx, g.capTopY),
        Offset(g.outer[1].dx, g.capTopY), capPaint);
    canvas.drawLine(Offset(g.outer[3].dx, g.capBottomY),
        Offset(g.outer[1].dx, g.capBottomY), capPaint);
    // Гофра — короткие штрихи между обечайкой и сердцевиной (цилиндр).
    // Switch без default (#87): новая форма — ошибка компиляции.
    switch (shape) {
      case FilterShape.cylinder:
      case FilterShape.oval:
        final tick = Paint()
          ..color = scheme.outlineVariant
          ..strokeWidth = 1;
        final step = (g.outer[1].dx - g.outer[0].dx) / 12;
        for (var i = 1; i < 12; i++) {
          final x = g.outer[0].dx + step * i;
          final inX = g.inner[0].dx + (g.inner[1].dx - g.inner[0].dx) * i / 12;
          canvas.drawLine(
              Offset(x, g.outer[0].dy), Offset(inX, g.inner[0].dy), tick);
          canvas.drawLine(
              Offset(x, g.outer[2].dy), Offset(inX, g.inner[2].dy), tick);
        }
      case FilterShape.cone:
        break;
    }

    // Размерные линии и подписи (#58: подписи измерены и зажаты в холст).
    for (final e in g.dims.entries) {
      _drawDimension(canvas, scheme, _stateOf(e.key), e.value.$1, e.value.$2);
      final (tp, rect) = g.labels[e.key]!;
      tp.paint(canvas, rect.topLeft);
    }
  }

  @override
  bool shouldRepaint(_SectionPainter old) =>
      old.values != values ||
      old.focusedKey != focusedKey ||
      old.errorKeys != errorKeys ||
      old.scheme != scheme;
}

/// Rect-ы подписей размеров сечения (#58) — чистая геометрия для тестов:
/// попарно не пересекаются и целиком лежат внутри холста [size].
/// Цвета на геометрию не влияют, поэтому схема здесь — светлая по умолчанию.
Map<String, Rect> sectionLabelRects({
  required FilterShape shape,
  required Map<String, double> values,
  required Size size,
  String? focusedKey,
  Set<String> errorKeys = const {},
}) =>
    _SectionPainter(
      scheme: const ColorScheme.light(),
      shape: shape,
      values: values,
      focusedKey: focusedKey,
      errorKeys: errorKeys,
    ).layout(size).labels.map((k, v) => MapEntry(k, v.$2));

/// Кольцо на виде сверху (#194): наружный контур, внутренний (если
/// известен), вид линии и ход гофры. У конуса два кольца: низ — сплошной,
/// верх — штриховой.
class TopRing {
  /// Подпись кольца: «низ» / «верх» у конуса, иначе пусто.
  final String tag;

  /// Наружный контур (эллипс; у круга ширина = высоте).
  final Rect outer;

  /// Внутренний контур по корням складок; null — не известен.
  final Rect? inner;

  /// Штриховая линия (верх конуса).
  final bool dashed;

  /// Ход гофры: вершина, корень, вершина, корень … (по одной паре на
  /// складку); пусто — N неизвестно или нет внутреннего контура.
  final List<Offset> zigzag;

  const TopRing({
    required this.tag,
    required this.outer,
    required this.inner,
    required this.dashed,
    required this.zigzag,
  });

  /// На кольце — ход гофры.
  bool get pleated => zigzag.isNotEmpty;
}

/// Геометрия вида сверху: единая для paint, хит-теста и тестов.
class _TopGeometry {
  final Size size;
  final Offset center;
  final List<TopRing> rings;

  /// Вершины (на наружном контуре) и корни (на внутреннем) зигзага —
  /// по одной на складку; пусто — N неизвестно.
  final List<Offset> peaks;
  final List<Offset> roots;

  /// Шаг по наружному контуру на экране, px; null — N неизвестно.
  final double? pitchPx;

  /// Доля глубины гофры от наружного размера — для увеличенного сектора.
  final double depthRatio;

  /// Отметка увеличенного сектора на наружном контуре (точки дуги).
  final List<Offset> zoomMark;

  /// Размерные линии с засечками (контуры): ключ → (начало, конец).
  final Map<String, (Offset, Offset)> dims;

  /// Выносные линии размеров контуров.
  final List<(Offset, Offset)> extensions;

  /// H — радиальная глубина между контурами (со стрелками).
  final (Offset, Offset) hLine;

  /// W_факт — между соседними вершинами, W_in — между соседними корнями.
  final (Offset, Offset) wFact;
  final (Offset, Offset) wIn;

  /// Насечки W_факт (наружу) и W_in (внутрь) на концах.
  final List<(Offset, Offset)> wTicks;

  /// Точка t на грани складки.
  final Offset tDot;

  /// Выноски подписей колонки: ключ → ломаная от точки к подписи.
  final Map<String, List<Offset>> leaders;

  /// Подписи: ключ → (измеренный текст, Rect в холсте).
  final Map<String, (TextPainter, Rect)> labels;

  const _TopGeometry({
    required this.size,
    required this.center,
    required this.rings,
    required this.peaks,
    required this.roots,
    required this.pitchPx,
    required this.depthRatio,
    required this.zoomMark,
    required this.dims,
    required this.extensions,
    required this.hLine,
    required this.wFact,
    required this.wIn,
    required this.wTicks,
    required this.tDot,
    required this.leaders,
    required this.labels,
  });

  /// Шаг на экране мельче порога — нужен увеличенный сектор.
  bool get dense => pitchPx != null && pitchPx! < kDensePitchPx;
}

/// Вид сверху (#194): контуры пакета по форме и ход гофры — зигзаг с
/// реальным N (вершины на наружном контуре, корни на внутреннем).
/// Величины гофры: H — радиальная глубина, W_факт — у вершин, W_in — у
/// корней, t — выноской. Подписи контуров диаметра — рядами сверху и снизу
/// рисунка, остальные — колонкой справа с выносками; ряды и колонка не
/// делят полосы холста, поэтому подписи не налезают (#58).
class _TopPainter extends _DiagramPainter {
  final ColorScheme scheme;
  final FilterShape shape;
  final Map<String, double> values;
  final CalcResult? result;
  final String? focusedKey;
  final Set<String> errorKeys;

  _TopPainter({
    required this.scheme,
    required this.shape,
    required this.values,
    this.result,
    this.focusedKey,
    this.errorKeys = const {},
  });

  static const _pad = 4.0;
  static const _leaderRun = 24.0; // от рисунка до колонки подписей
  static const _maxDraw = 220.0; // наибольший размер рисунка
  static const _minDraw = 48.0;
  static const _labelGap = 4.0; // зазор между подписями колонки

  // Углы точек величин гофры (параметр контура, y вниз): все справа,
  // к колонке подписей. Отметка увеличенного сектора — внизу.
  static const _angleH = -60 * math.pi / 180;
  static const _angleWFact = -28 * math.pi / 180;
  static const _angleWIn = -8 * math.pi / 180;
  static const _angleT = 18 * math.pi / 180;
  static const _angleBottomTag = 40 * math.pi / 180;
  static const _angleTopTag = 62 * math.pi / 180;
  static const _angleZoom = math.pi / 2;

  bool get _warning => result?.pleatStatus == PleatStatus.warning;

  _DimState _stateOf(String key) =>
      (errorKeys.contains(key) || (key == 'W_in' && _warning))
          ? _DimState.error
          : key == focusedKey
              ? _DimState.focused
              : _DimState.normal;

  /// Ключ поля по ключу подписи; null — величина расчётная или метка.
  static String? _fieldOf(String key) =>
      const {'H', 'W_факт', 'W_in', 'низ', 'верх'}.contains(key) ? null : key;

  /// Текст подписи по ключу (#177): входные — как в полях, расчётные —
  /// как в результатах.
  String _text(String key) {
    final r = result;
    return switch (key) {
      'H' => dimensionText('H', _calcNumber(r?.pleatHeight)),
      'W_факт' => dimensionText('W_факт', _calcNumber(r?.pitchFact)),
      'W_in' => dimensionText('W_in', _calcNumber(r?.pitchInner)),
      'thickness' => dimensionText('t', _inputNumber(values['thickness'])),
      'низ' || 'верх' => key,
      _ => dimensionText(
          topViewDimensions(shape).firstWhere((d) => d.fieldKey == key).label,
          _inputNumber(values[key])),
    };
  }

  @override
  double heightFor(double width) => layout(width).size.height;

  /// Раскладка вида сверху при ширине холста [width].
  _TopGeometry layout(double width) {
    double v(String k) => (values[k] ?? 0).abs();

    // Ряды подписей сверху и снизу рисунка и колонка справа — по форме.
    // Switch без default (#87): новая форма — ошибка компиляции.
    final (topKeys, bottomKeys, extraCol) = switch (shape) {
      FilterShape.cylinder => (['dIn'], ['dOut'], <String>[]),
      FilterShape.cone => (
          ['dInBottom'],
          ['dOutBottom', 'dOutTop'],
          ['низ', 'верх'],
        ),
      FilterShape.oval => (['aIn'], ['aOut'], ['bOut', 'bIn']),
    };
    final colKeys = [...extraCol, 'H', 'W_факт', 'W_in', 'thickness'];
    final tps = {
      for (final k in [...topKeys, ...bottomKeys, ...colKeys])
        k: _labelPainter(_text(k), scheme, _stateOf(k), width),
    };
    final lh = tps.values.map((t) => t.height).reduce(math.max);
    final colW = colKeys.map((k) => tps[k]!.width).reduce(math.max);

    // Размер рисунка: что осталось от колонки, в пределах [_minDraw,
    // _maxDraw]. Пропорции контуров — из полей (не масштаб).
    final drawW =
        (width - colW - _leaderRun - 2 * _pad).clamp(_minDraw, _maxDraw);
    // Полуоси наружного (rx, ry) и внутреннего (irx, iry) контуров кольца
    // с гофрой; у конуса — нижнее кольцо, верхнее — rTop.
    double rx, ry, irx, iry;
    double? rTop, irTop;
    switch (shape) {
      case FilterShape.cylinder:
        rx = ry = drawW / 2;
        final k =
            v('dOut') == 0 ? 0.5 : (v('dIn') / v('dOut')).clamp(0.05, 1.0);
        irx = iry = rx * k;
      case FilterShape.cone:
        final dTop = v('dOutTop'), dBot = v('dOutBottom');
        final dMax = math.max(dTop, dBot);
        final s = dMax == 0 ? 0.0 : drawW / 2 / dMax;
        rx = ry = dMax == 0 ? drawW / 4 : s * dBot;
        rTop = dMax == 0 ? drawW / 2 : s * dTop;
        final k = dBot == 0 ? 0.5 : (v('dInBottom') / dBot).clamp(0.05, 1.0);
        irx = iry = rx * k;
        // Внутренний контур верха — по модели ядра: глубина гофры по
        // высоте постоянна, H = (D_низ − D_in_низ)/2 (calculator.dart:557,
        // Excel «Конус_β!D30»), H = result.pleatHeight. Отсюда для рисунка
        // D_in_верх = D_верх − 2·H; числом не подписывается — ядро его не
        // выдаёт. Нет H или D_верх − 2·H ≤ 0 — верх только наружным
        // контуром, без гофры (ошибки показывает ядро, не рисунок).
        final h = result?.pleatHeight;
        if (h != null && dMax > 0 && dTop - 2 * h > 0) {
          irTop = s * (dTop - 2 * h);
        }
      case FilterShape.oval:
        final a = v('aOut'), b = v('bOut');
        final ratio = clampToCorridor((a <= 0 || b <= 0) ? 1.0 : a / b);
        rx = drawW / 2;
        ry = rx / ratio;
        if (ry > _maxDraw / 2) {
          ry = _maxDraw / 2;
          rx = ry * ratio;
        }
        irx = a <= 0 ? rx * 0.5 : rx * (v('aIn') / a).clamp(0.05, 1.0);
        iry = b <= 0 ? ry * 0.5 : ry * (v('bIn') / b).clamp(0.05, 1.0);
    }
    // Габарит рисунка: у конуса — по большему из колец.
    final halfW = math.max(rx, rTop ?? 0);
    final halfH = math.max(ry, rTop ?? 0);

    // По вертикали: ряд сверху → средняя полоса (рисунок и колонка) →
    // ряды снизу.
    final topLineY = _pad + lh + 4;
    final midTop = topLineY + 10;
    final colNeed = colKeys.length * (lh + _labelGap) - _labelGap;
    final midH = math.max(2 * halfH + 12, colNeed);
    final midBottom = midTop + midH;
    final cy = midTop + midH / 2;

    // По горизонтали: рисунок + выноски + колонка, по центру холста.
    final total = 2 * halfW + _leaderRun + colW;
    final left = math.max(_pad, (width - total) / 2);
    final cx = left + halfW;
    final colX = (left + 2 * halfW + _leaderRun)
        .clamp(0.0, math.max(0.0, width - colW))
        .toDouble();
    final c = Offset(cx, cy);

    Offset outerAt(double t) =>
        Offset(cx + rx * math.cos(t), cy + ry * math.sin(t));
    Offset innerAt(double t) =>
        Offset(cx + irx * math.cos(t), cy + iry * math.sin(t));

    // Ход гофры: N вершин на наружном контуре через равные доли длины
    // контура (у эллипса равный шаг по параметру сгущал бы складки на
    // концах большой оси), корни — посередине между вершинами, на
    // внутреннем контуре. N — из результата, не пересчитывается.
    final n = result?.pleatCount;
    final peaks = <Offset>[], roots = <Offset>[];
    final peakT = <double>[], rootT = <double>[];
    const samples = 720;
    final ts = [
      for (var i = 0; i <= samples; i++)
        -math.pi / 2 + 2 * math.pi * i / samples
    ];
    final cum = <double>[0];
    for (var i = 1; i <= samples; i++) {
      cum.add(cum.last + (outerAt(ts[i]) - outerAt(ts[i - 1])).distance);
    }
    final perimeter = cum.last;
    double paramAt(double s) {
      var lo = 0, hi = samples;
      while (hi - lo > 1) {
        final mid = (lo + hi) >> 1;
        if (cum[mid] <= s) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      final span = cum[hi] - cum[lo];
      final f = span == 0 ? 0.0 : (s - cum[lo]) / span;
      return ts[lo] + (ts[hi] - ts[lo]) * f;
    }

    double? pitchPx;
    if (n != null && n > 0) {
      pitchPx = perimeter / n;
      for (var k = 0; k < n; k++) {
        final tp = paramAt(perimeter * k / n);
        final tr = paramAt(perimeter * (k + 0.5) / n);
        peakT.add(tp);
        rootT.add(tr);
        peaks.add(outerAt(tp));
        roots.add(innerAt(tr));
      }
    }

    // Индекс складки, ближайшей к углу [t].
    int nearest(List<double> params, double t) {
      var best = 0;
      var bestD = double.infinity;
      for (var i = 0; i < params.length; i++) {
        var d = (params[i] - t).abs() % (2 * math.pi);
        d = math.min(d, 2 * math.pi - d);
        if (d < bestD) {
          bestD = d;
          best = i;
        }
      }
      return best;
    }

    // Величины гофры. Без N — те же отметки по контурам, без складок.
    const span = 5 * math.pi / 180;
    final hLine = (innerAt(_angleH), outerAt(_angleH));
    final (Offset, Offset) wFact;
    final (Offset, Offset) wIn;
    final Offset tDot;
    if (peaks.isNotEmpty) {
      final k = nearest(peakT, _angleWFact);
      wFact = (peaks[k], peaks[(k + 1) % peaks.length]);
      final j = nearest(rootT, _angleWIn);
      wIn = (roots[j], roots[(j + 1) % roots.length]);
      // Грань «вершина → корень» той же складки: середина.
      final i = nearest(peakT, _angleT);
      tDot = Offset.lerp(peaks[i], roots[i], 0.5)!;
    } else {
      wFact = (outerAt(_angleWFact - span), outerAt(_angleWFact + span));
      wIn = (innerAt(_angleWIn - span), innerAt(_angleWIn + span));
      tDot = Offset.lerp(outerAt(_angleT), innerAt(_angleT), 0.5)!;
    }
    Offset unit(Offset d) => d.distance == 0 ? Offset.zero : d / d.distance;
    final wTicks = [
      for (final p in [wFact.$1, wFact.$2]) (p, p + unit(p - c) * 7),
      for (final p in [wIn.$1, wIn.$2]) (p, p - unit(p - c) * 7),
    ];

    // Кольца. Верх конуса — то же N, складки по кругу через равные углы.
    final topZigzag = <Offset>[];
    if (rTop != null && irTop != null && n != null && n > 0) {
      for (var k = 0; k < n; k++) {
        final a = -math.pi / 2 + 2 * math.pi * k / n;
        final b = a + math.pi / n;
        topZigzag
          ..add(c + Offset(rTop * math.cos(a), rTop * math.sin(a)))
          ..add(c + Offset(irTop * math.cos(b), irTop * math.sin(b)));
      }
    }
    final rings = <TopRing>[
      TopRing(
        tag: shape == FilterShape.cone ? 'низ' : '',
        outer: Rect.fromCenter(center: c, width: 2 * rx, height: 2 * ry),
        inner: Rect.fromCenter(center: c, width: 2 * irx, height: 2 * iry),
        dashed: false,
        zigzag: [
          for (var k = 0; k < peaks.length; k++) ...[peaks[k], roots[k]],
        ],
      ),
      if (rTop != null)
        TopRing(
          tag: 'верх',
          outer: Rect.fromCenter(center: c, width: 2 * rTop, height: 2 * rTop),
          inner: irTop == null
              ? null
              : Rect.fromCenter(center: c, width: 2 * irTop, height: 2 * irTop),
          dashed: true,
          zigzag: topZigzag,
        ),
    ];

    // Размерные линии контуров: верхний ряд — внутренний контур, нижние —
    // наружные; выносные — от точек контура по горизонтальной оси.
    final dims = <String, (Offset, Offset)>{};
    final extensions = <(Offset, Offset)>[];
    final labels = <String, (TextPainter, Rect)>{};
    void rowDim(String key, double halfSpan, double lineY) {
      dims[key] = (Offset(cx - halfSpan, lineY), Offset(cx + halfSpan, lineY));
      final dir = lineY < cy ? -1 : 1;
      for (final x in [cx - halfSpan, cx + halfSpan]) {
        extensions.add((Offset(x, cy), Offset(x, lineY + 4.0 * dir)));
      }
    }

    // Верхний ряд: подпись над линией.
    rowDim(topKeys.single, irx, topLineY);
    final topTp = tps[topKeys.single]!;
    labels[topKeys.single] = (
      topTp,
      Offset(cx - topTp.width / 2, topLineY - 4 - lh) & topTp.size,
    );
    // Нижние ряды: линия, под ней подпись; следующий ряд ниже подписи.
    var lineY = midBottom + 10;
    var bottomY = midBottom;
    for (final k in bottomKeys) {
      final halfSpan = switch (k) {
        'dOutTop' => rTop!,
        _ => rx,
      };
      rowDim(k, halfSpan, lineY);
      final tp = tps[k]!;
      labels[k] = (tp, Offset(cx - tp.width / 2, lineY + 3) & tp.size);
      bottomY = lineY + 3 + tp.height;
      lineY = bottomY + 10;
    }
    final size = Size(width, bottomY + _pad);

    // Оси овала B и B_in: B — вертикальная размерная справа от рисунка,
    // B_in — по центру, внутри внутреннего контура.
    final colAnchors = <String, Offset>{};
    if (shape == FilterShape.oval) {
      final xB = cx + halfW + 8;
      dims['bOut'] = (Offset(xB, cy - ry), Offset(xB, cy + ry));
      extensions
        ..add((Offset(cx, cy - ry), Offset(xB + 4, cy - ry)))
        ..add((Offset(cx, cy + ry), Offset(xB + 4, cy + ry)));
      dims['bIn'] = (Offset(cx, cy - iry), Offset(cx, cy + iry));
      colAnchors['bOut'] = Offset(xB, cy);
      colAnchors['bIn'] = Offset(cx, cy - iry);
    }
    if (shape == FilterShape.cone) {
      colAnchors['низ'] = outerAt(_angleBottomTag);
      colAnchors['верх'] = Offset(cx + rTop! * math.cos(_angleTopTag),
          cy + rTop * math.sin(_angleTopTag));
    }
    colAnchors['H'] = hLine.$2;
    colAnchors['W_факт'] = Offset.lerp(wFact.$1, wFact.$2, 0.5)!;
    colAnchors['W_in'] = Offset.lerp(wIn.$1, wIn.$2, 0.5)!;
    colAnchors['thickness'] = tDot;

    // Колонка (#58): по высоте точек, сверху вниз, с зазором; не выходит
    // за среднюю полосу (её высота ≥ суммы подписей).
    final order = colKeys.toList()
      ..sort((a, b) => colAnchors[a]!.dy.compareTo(colAnchors[b]!.dy));
    final tops = <double>[];
    for (var i = 0; i < order.length; i++) {
      final h = tps[order[i]]!.height;
      var y = colAnchors[order[i]]!.dy - h / 2;
      if (i > 0) {
        y = math.max(y, tops[i - 1] + tps[order[i - 1]]!.height + _labelGap);
      }
      tops.add(math.max(y, midTop));
    }
    for (var i = order.length - 1; i >= 0; i--) {
      final h = tps[order[i]]!.height;
      var limit = midBottom - h;
      if (i < order.length - 1) {
        limit = math.min(limit, tops[i + 1] - _labelGap - h);
      }
      tops[i] = math.min(tops[i], limit);
    }
    final leaders = <String, List<Offset>>{};
    for (var i = 0; i < order.length; i++) {
      final k = order[i];
      final tp = tps[k]!;
      labels[k] = (tp, Offset(colX, tops[i]) & tp.size);
      final y = tops[i] + tp.height / 2;
      leaders[k] = [colAnchors[k]!, Offset(colX - 8, y), Offset(colX - 2, y)];
    }

    // Подписи — целиком в холсте (#58).
    for (final e in labels.entries.toList()) {
      labels[e.key] = (
        e.value.$1,
        _clampedToCanvas(e.value.$2.topLeft, e.value.$1.size, size)
      );
    }

    // Отметка увеличенного сектора — дуга снаружи контура внизу.
    final zoomMark = <Offset>[];
    if (pitchPx != null && pitchPx < kDensePitchPx) {
      final half =
          zoomSectorGeometry(width: width, n: n!, depthRatio: 1 - irx / rx)
                  .degrees /
              2 *
              math.pi /
              180;
      for (var i = 0; i <= 12; i++) {
        final t = _angleZoom - half + 2 * half * i / 12;
        final p = outerAt(t);
        zoomMark.add(p + unit(p - c) * 5);
      }
    }

    return _TopGeometry(
      size: size,
      center: c,
      rings: rings,
      peaks: peaks,
      roots: roots,
      pitchPx: pitchPx,
      depthRatio: rx == 0 ? 0.5 : 1 - irx / rx,
      zoomMark: zoomMark,
      dims: dims,
      extensions: extensions,
      hLine: hLine,
      wFact: wFact,
      wIn: wIn,
      wTicks: wTicks,
      tDot: tDot,
      leaders: leaders,
      labels: labels,
    );
  }

  @override
  String? dimensionAt(Offset pos, Size size) {
    final g = layout(size.width);
    // Подписи — первыми: они не пересекаются, зона однозначна.
    for (final e in g.labels.entries) {
      if (e.value.$2.inflate(4).contains(pos)) return _fieldOf(e.key);
    }
    for (final e in g.dims.entries) {
      if (Rect.fromPoints(e.value.$1, e.value.$2).inflate(10).contains(pos)) {
        return _fieldOf(e.key);
      }
    }
    if ((pos - g.tDot).distance <= 12) return 'thickness';
    // Верхнее кольцо конуса (контур D_верх и его гофра) — к полю D_верх.
    if (g.rings.length > 1) {
      final top = g.rings[1];
      final r = (pos - g.center).distance;
      final rOut = top.outer.width / 2;
      final rIn = (top.inner?.width ?? top.outer.width) / 2;
      if (r >= rIn - 4 && r <= rOut + 4) return 'dOutTop';
    }
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final g = layout(size.width);
    final outline = Paint()
      ..color = scheme.outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final fill = Paint()
      ..color = scheme.surfaceContainerHighest
      ..style = PaintingStyle.fill;

    // Кольцо с гофрой: заливка между контурами, сердцевина пустая.
    final main = g.rings.first;
    canvas.drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addOval(main.outer)
          ..addOval(main.inner!),
        fill);

    // Ход гофры: вершина → корень → следующая вершина …, замкнуто.
    // Верх конуса — штрихом, как и его контуры.
    final pleatPaint = Paint()
      ..color = scheme.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = g.dense ? 0.6 : 1.0;
    for (final ring in g.rings.where((r) => r.pleated)) {
      final path = Path()..addPolygon(ring.zigzag, true);
      if (ring.dashed) {
        _drawDashed(canvas, path, pleatPaint, dash: 3, gap: 3);
      } else {
        canvas.drawPath(path, pleatPaint);
      }
    }

    for (final ring in g.rings) {
      for (final oval in [ring.outer, if (ring.inner != null) ring.inner!]) {
        if (ring.dashed) {
          _drawDashed(canvas, Path()..addOval(oval), outline);
        } else {
          canvas.drawOval(oval, outline);
        }
      }
    }

    // Отметка увеличенного сектора.
    if (g.zoomMark.isNotEmpty) {
      canvas.drawPath(
          Path()..addPolygon(g.zoomMark, false),
          Paint()
            ..color = scheme.onSurfaceVariant
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
    }

    final extPaint = Paint()
      ..color = scheme.outlineVariant
      ..strokeWidth = 0.8;
    for (final (a, b) in g.extensions) {
      canvas.drawLine(a, b, extPaint);
    }
    for (final e in g.dims.entries) {
      _drawDimension(canvas, scheme, _stateOf(e.key), e.value.$1, e.value.$2);
    }

    Paint linePaint(String key) => Paint()
      ..color = _dimColor(scheme, _stateOf(key))
      ..strokeWidth = _stateOf(key) == _DimState.focused ? 2.4 : 1.2;
    // H — радиальная глубина со стрелками.
    _drawArrowLine(canvas, linePaint('H'), g.hLine.$1, g.hLine.$2);
    // W_факт / W_in — хорды между соседними вершинами / корнями с насечками.
    final wf = linePaint('W_факт'), wi = linePaint('W_in');
    canvas.drawLine(g.wFact.$1, g.wFact.$2, wf);
    canvas.drawLine(g.wIn.$1, g.wIn.$2, wi);
    for (var i = 0; i < g.wTicks.length; i++) {
      canvas.drawLine(g.wTicks[i].$1, g.wTicks[i].$2, i < 2 ? wf : wi);
    }
    // t — жирная точка на грани складки (#93).
    canvas.drawCircle(
        g.tDot,
        3.5,
        Paint()
          ..color = scheme.outline
          ..style = PaintingStyle.fill);

    // Выноски колонки — тонкие, цветом подписи.
    for (final e in g.leaders.entries) {
      final p = Paint()
        ..color = _dimColor(scheme, _stateOf(e.key))
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stateOf(e.key) == _DimState.focused ? 2.0 : 0.8;
      canvas.drawPath(Path()..addPolygon(e.value, false), p);
    }

    for (final (tp, rect) in g.labels.values) {
      tp.paint(canvas, rect.topLeft);
    }
  }

  @override
  bool shouldRepaint(_TopPainter old) =>
      old.values != values ||
      old.result != result ||
      old.focusedKey != focusedKey ||
      old.errorKeys != errorKeys ||
      old.scheme != scheme;
}

/// Геометрия вида сверху (#194) — чистая раскладка для тестов: размер
/// холста при ширине [width], Rect-ы и тексты подписей, красные подписи,
/// кольца, число вершин и корней зигзага и сам зигзаг (вершина, корень,
/// вершина…), шаг на экране, нужен ли
/// увеличенный сектор, точка t и выноски. Цвета на геометрию не влияют.
({
  Size size,
  Map<String, Rect> labels,
  Map<String, String> texts,
  Set<String> red,
  List<TopRing> rings,
  int peaks,
  int roots,
  List<Offset> zigzag,
  double? pitchPx,
  bool zoom,
  Offset tDot,
  Map<String, List<Offset>> leaders,
}) topViewGeometry({
  required FilterShape shape,
  required Map<String, double> values,
  required double width,
  CalcResult? result,
  String? focusedKey,
  Set<String> errorKeys = const {},
}) {
  final p = _TopPainter(
    scheme: const ColorScheme.light(),
    shape: shape,
    values: values,
    result: result,
    focusedKey: focusedKey,
    errorKeys: errorKeys,
  );
  final g = p.layout(width);
  return (
    size: g.size,
    labels: g.labels.map((k, v) => MapEntry(k, v.$2)),
    texts: g.labels.map((k, v) => MapEntry(k, v.$1.text!.toPlainText())),
    red: {
      for (final k in g.labels.keys)
        if (p._stateOf(k) == _DimState.error) k,
    },
    rings: g.rings,
    peaks: g.peaks.length,
    roots: g.roots.length,
    zigzag: [
      for (var k = 0; k < g.peaks.length; k++) ...[g.peaks[k], g.roots[k]],
    ],
    pitchPx: g.pitchPx,
    zoom: g.dense,
    tDot: g.tDot,
    leaders: g.leaders,
  );
}

/// Геометрия увеличенного сектора (#194) при ширине [width]: угол сектора
/// (≈30°, уже — если иначе складки в нём мельче 8 px), сколько складок в
/// нём видно, радиус дуги и высота холста. [depthRatio] — доля глубины
/// гофры от наружного размера (пропорция контуров рисунка).
({double degrees, int folds, double radius, double depth, double height})
    zoomSectorGeometry({
  required double width,
  required int n,
  required double depthRatio,
}) {
  const minPitch = 8.0;
  final chord = math.max(width - 16, 40.0);
  final half = kZoomSectorDeg / 2 * math.pi / 180;
  final radius =
      math.max(chord / (2 * math.sin(half)), minPitch * n / (2 * math.pi));
  final alpha = 2 * math.asin((chord / (2 * radius)).clamp(0.0, 1.0));
  final step = 2 * math.pi / n;
  final folds = math.max(1, (alpha / step).floor());
  final depth = (radius * depthRatio).clamp(24.0, 80.0);
  final sagitta = radius * (1 - math.cos(alpha / 2));
  return (
    degrees: alpha * 180 / math.pi,
    folds: folds,
    radius: radius,
    depth: depth,
    height: 8 + sagitta + depth + 8,
  );
}

/// Увеличенный сектор вида сверху (#194): дуги наружного и внутреннего
/// контуров, края сектора штрихом и складки, которые на общем виде
/// сливаются. Не в масштабе: глубина ограничена высотой холста.
class _ZoomPainter extends _DiagramPainter {
  final ColorScheme scheme;
  final int n;
  final double depthRatio;

  _ZoomPainter({
    required this.scheme,
    required this.n,
    required this.depthRatio,
  });

  @override
  double heightFor(double width) =>
      zoomSectorGeometry(width: width, n: n, depthRatio: depthRatio).height;

  @override
  String? dimensionAt(Offset pos, Size size) => null;

  @override
  void paint(Canvas canvas, Size size) {
    final z =
        zoomSectorGeometry(width: size.width, n: n, depthRatio: depthRatio);
    final c = Offset(size.width / 2, 8 + z.radius);
    final half = z.degrees / 2 * math.pi / 180;
    final rIn = z.radius - z.depth;
    Offset at(double r, double a) =>
        c + Offset(r * math.cos(a), r * math.sin(a));
    const mid = -math.pi / 2;

    final outerRect = Rect.fromCircle(center: c, radius: z.radius);
    final innerRect = Rect.fromCircle(center: c, radius: rIn);
    final sector = Path()
      ..arcTo(outerRect, mid - half, 2 * half, true)
      ..arcTo(innerRect, mid + half, -2 * half, false)
      ..close();
    canvas.drawPath(
        sector,
        Paint()
          ..color = scheme.surfaceContainerHighest
          ..style = PaintingStyle.fill);

    // Складки сектора: вершины на наружной дуге, корни — на внутренней.
    final step = 2 * math.pi / n;
    final start = mid - z.folds * step / 2;
    final path = Path();
    for (var j = 0; j <= z.folds; j++) {
      final p = at(z.radius, start + j * step);
      j == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      if (j < z.folds) {
        final r = at(rIn, start + (j + 0.5) * step);
        path.lineTo(r.dx, r.dy);
      }
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = scheme.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2);

    final outline = Paint()
      ..color = scheme.outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.drawArc(outerRect, mid - half, 2 * half, false, outline);
    canvas.drawArc(innerRect, mid - half, 2 * half, false, outline);
    // Края сектора — линии разреза, штрихом.
    final cut = Paint()
      ..color = scheme.outlineVariant
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final a in [mid - half, mid + half]) {
      _drawDashed(
          canvas,
          Path()
            ..moveTo(at(rIn, a).dx, at(rIn, a).dy)
            ..lineTo(at(z.radius, a).dx, at(z.radius, a).dy),
          cut,
          dash: 4,
          gap: 3);
    }
  }

  @override
  bool shouldRepaint(_ZoomPainter old) =>
      old.n != n || old.depthRatio != depthRatio || old.scheme != scheme;
}
