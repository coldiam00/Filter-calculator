/// Схема картриджа (#30): продольное сечение (цилиндр/конус) и фрагмент
/// профиля гофры. CustomPainter, цвета — только из ColorScheme (светлая
/// и тёмная тема работают автоматически; захардкоженные цвета запрещены).
///
/// Схема НЕ В МАСШТАБЕ: соотношение сторон клипится в коридор 1:4 … 4:1,
/// чтобы при L=1000 и D=100 картинка не вырождалась в нитку; пропорции
/// внутри коридора читаются (конус — конусом, глубокая гофра — глубокой).
///
/// Чистая логика (тестируется без виджетов): [clampToCorridor],
/// [sectionDimensions], [pleatDimensions], [errorDimensionKeys],
/// [sectionLabelRects], [pleatLabelRects] (#58).
library;

import 'package:flutter/material.dart';

import '../engine/calculator.dart';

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
List<DiagramDimension> sectionDimensions(FilterShape shape) =>
    switch (shape) {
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
    };

/// Размеры фрагмента профиля гофры (#30): H, W_факт, W_in — расчётные,
/// t — поле ввода толщины полотна.
List<DiagramDimension> pleatDimensions() => const [
      DiagramDimension('H', null),
      DiagramDimension('W_факт', null),
      DiagramDimension('W_in', null),
      DiagramDimension('t', 'thickness'),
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
      keys.addAll(shape == FilterShape.cylinder
          ? ['dOut', 'dIn']
          : ['dOutTop', 'dOutBottom', 'dInBottom']);
    } else if (e.contains('h ≥ L')) {
      keys.addAll(['capsHeight', 'height']);
    } else if (e.contains('L ≤ 0')) {
      keys.add('height');
    }
  }
  // Смыкание складок у сердцевины — проблема внутреннего диаметра/W_in.
  if (r.pleatStatus == PleatStatus.warning) {
    keys.add(shape == FilterShape.cylinder ? 'dIn' : 'dInBottom');
  }
  return keys;
}

/// Схема картриджа: сечение + фрагмент гофры (#30).
class CartridgeDiagram extends StatelessWidget {
  final FilterShape shape;
  final Map<String, double> values;
  final CalcResult? result;

  /// Ключ поля в фокусе — его размер утолщён и окрашен в primary.
  final String? focusedKey;

  /// Тап по размеру → скролл к полю и фокус (для расчётных величин null).
  final void Function(String fieldKey)? onDimensionTap;

  const CartridgeDiagram({
    super.key,
    required this.shape,
    required this.values,
    this.result,
    this.focusedKey,
    this.onDimensionTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final errors =
        result == null ? const <String>{} : errorDimensionKeys(result!, shape);
    final captionStyle =
        Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.outline);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _DiagramCanvas(
        height: 190,
        painterFactory: () => _SectionPainter(
          scheme: scheme,
          shape: shape,
          values: values,
          focusedKey: focusedKey,
          errorKeys: errors,
        ),
        onTap: onDimensionTap,
      ),
      Text('Сечение картриджа — схематично, не в масштабе',
          style: captionStyle),
      const SizedBox(height: 8),
      _DiagramCanvas(
        height: 150,
        painterFactory: () => _PleatPainter(
          scheme: scheme,
          result: result,
          thickness: values['thickness'],
          focusedKey: focusedKey,
        ),
        onTap: onDimensionTap,
      ),
      Text('Фрагмент профиля гофры — схематично, не в масштабе',
          style: captionStyle),
    ]);
  }
}

/// Холст схемы с тап-хит-тестом по зонам размерных линий.
class _DiagramCanvas extends StatelessWidget {
  final double height;
  final CustomPainter Function() painterFactory;
  final void Function(String fieldKey)? onTap;

  const _DiagramCanvas(
      {required this.height, required this.painterFactory, this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: LayoutBuilder(builder: (context, constraints) {
        final painter = painterFactory();
        final size = Size(constraints.maxWidth, height);
        return GestureDetector(
          onTapUp: onTap == null
              ? null
              : (d) {
                  final key = painter is _SectionPainter
                      ? painter.dimensionAt(d.localPosition, size)
                      : (painter as _PleatPainter)
                          .dimensionAt(d.localPosition, size);
                  if (key != null) onTap!(key);
                },
          child: CustomPaint(size: size, painter: painter),
        );
      }),
    );
  }
}

/// Состояние размерной линии: обычная / в фокусе / ошибка.
enum _DimState { normal, focused, error }

/// Геометрия продольного сечения: контур + зоны размерных линий.
class _SectionGeometry {
  /// Контур: точки обечайки (прямоугольник/трапеция) и сердцевины.
  final List<Offset> outer;
  final List<Offset> inner;
  final double capTopY;
  final double capBottomY;

  /// Зоны тапа по размерным линиям: ключ поля → Rect.
  final Map<String, Rect> zones;

  /// Точки размерных линий: ключ поля → (начало, конец, позиция подписи).
  final Map<String, (Offset, Offset, Offset)> dims;

  const _SectionGeometry({
    required this.outer,
    required this.inner,
    required this.capTopY,
    required this.capBottomY,
    required this.zones,
    required this.dims,
  });
}

/// Продольное сечение: цилиндр или конус.
class _SectionPainter extends CustomPainter {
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

  _DimState _stateOf(String key) => errorKeys.contains(key)
      ? _DimState.error
      : key == focusedKey
          ? _DimState.focused
          : _DimState.normal;

  /// Раскладка сечения в поле [size] — единая для paint и хит-теста.
  _SectionGeometry layout(Size size) {
    const labelW = 40.0; // место под вертикальный размер слева
    const dimPad = 20.0; // отступы горизонтальных размеров
    final top = 26.0; // место под верхний размер
    // Место под нижние размеры (#58): ряд = 20 (линия) + ~16 (подпись 12пт).
    // У конуса два ряда (D_низ и D_in_низ), у цилиндра один (D_out).
    final bottom =
        size.height - (shape == FilterShape.cylinder ? 44 : 68);
    final bodyH = bottom - top;

    final l = (values['height'] ?? 0).abs();
    final h = (values['capsHeight'] ?? 0).abs();
    double val(String k) => (values[k] ?? 0).abs();

    final bodyWMax = size.width - labelW - 24;
    final dims = <String, (Offset, Offset, Offset)>{};

    final List<Offset> outer;
    final List<Offset> inner;
    if (shape == FilterShape.cylinder) {
      final ratio = clampToCorridor(l == 0 ? 1 : val('dOut') / l);
      final bodyW = bodyH * ratio > bodyWMax ? bodyWMax : bodyH * ratio;
      final x0 = labelW + (bodyWMax - bodyW) / 2;
      final inRatio =
          val('dOut') == 0 ? 0.5 : (val('dIn') / val('dOut')).clamp(0.05, 1.0);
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
      // L — вертикально слева; h — короткий размер у верхней крышки.
      dims['height'] = (
        Offset(labelW - 14, top),
        Offset(labelW - 14, bottom),
        Offset(2, top + bodyH / 2 - 8),
      );
      final capY = top + (l == 0 ? 0 : (h / l).clamp(0.0, 0.45)) * bodyH;
      dims['capsHeight'] = (
        Offset(labelW + 4, top),
        Offset(labelW + 4, capY),
        Offset(labelW - 34, top + (capY - top) / 2 - 6),
      );
      dims['dOut'] = (
        Offset(x0, bottom + dimPad),
        Offset(x0 + bodyW, bottom + dimPad),
        Offset(x0 + bodyW / 2 - 18, bottom + dimPad + 3),
      );
      dims['dIn'] = (
        Offset(ix, top - 14),
        Offset(ix + inW, top - 14),
        Offset(ix + inW / 2 - 14, top - 26),
      );
      return _SectionGeometry(
        outer: outer,
        inner: inner,
        capTopY: capY,
        capBottomY: bottom - (capY - top),
        zones: {
          for (final e in dims.entries)
            e.key: Rect.fromPoints(e.value.$1, e.value.$2).inflate(12),
        },
        dims: dims,
      );
    } else {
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
      final inW =
          dBottom == 0 ? botW * 0.5 : botW * (val('dInBottom') / dBottom).clamp(0.05, 1.0);
      inner = [
        Offset(cx - inW / 2, bottom - 1),
        Offset(cx + inW / 2, bottom - 1),
        Offset(cx + inW / 2, bottom),
        Offset(cx - inW / 2, bottom),
      ];
      dims['height'] = (
        Offset(labelW - 14, top),
        Offset(labelW - 14, bottom),
        Offset(2, top + bodyH / 2 - 8),
      );
      final capY = top + (l == 0 ? 0 : (h / l).clamp(0.0, 0.45)) * bodyH;
      dims['capsHeight'] = (
        Offset(labelW + 4, top),
        Offset(labelW + 4, capY),
        Offset(labelW - 34, top + (capY - top) / 2 - 6),
      );
      dims['dOutTop'] = (
        Offset(cx - topW / 2, top - 14),
        Offset(cx + topW / 2, top - 14),
        Offset(cx - 18, top - 26),
      );
      dims['dOutBottom'] = (
        Offset(cx - botW / 2, bottom + dimPad),
        Offset(cx + botW / 2, bottom + dimPad),
        Offset(cx - 16, bottom + dimPad + 3),
      );
      // D_in_низ — вторым рядом ниже D_низ (#58): +24 к линии, чтобы
      // линия не проходила сквозь подпись D_низ (ряд выше, 20+16).
      dims['dInBottom'] = (
        Offset(cx - inW / 2, bottom + dimPad + 24),
        Offset(cx + inW / 2, bottom + dimPad + 24),
        Offset(cx - 22, bottom + dimPad + 27),
      );
      return _SectionGeometry(
        outer: outer,
        inner: inner,
        capTopY: capY,
        capBottomY: bottom - (capY - top),
        zones: {
          for (final e in dims.entries)
            e.key: Rect.fromPoints(e.value.$1, e.value.$2).inflate(12),
        },
        dims: dims,
      );
    }
  }

  /// Ключ поля размерной линии в точке [pos]; null — мимо / не попали.
  String? dimensionAt(Offset pos, Size size) {
    final g = layout(size);
    for (final e in g.zones.entries) {
      if (e.value.contains(pos)) return e.key;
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
    if (shape == FilterShape.cylinder) {
      canvas.drawPath(Path()..addPolygon(g.inner, true), outline);
    } else {
      canvas.drawLine(g.inner[0], g.inner[1], outline);
    }
    // Линии крышек (h от краёв).
    final capPaint = Paint()
      ..color = scheme.outlineVariant
      ..strokeWidth = 1;
    canvas.drawLine(
        Offset(g.outer[3].dx, g.capTopY), Offset(g.outer[1].dx, g.capTopY), capPaint);
    canvas.drawLine(Offset(g.outer[3].dx, g.capBottomY),
        Offset(g.outer[1].dx, g.capBottomY), capPaint);
    // Гофра — короткие штрихи между обечайкой и сердцевиной (цилиндр).
    if (shape == FilterShape.cylinder) {
      final tick = Paint()
        ..color = scheme.outlineVariant
        ..strokeWidth = 1;
      final step = (g.outer[1].dx - g.outer[0].dx) / 12;
      for (var i = 1; i < 12; i++) {
        final x = g.outer[0].dx + step * i;
        final inX = g.inner[0].dx + (g.inner[1].dx - g.inner[0].dx) * i / 12;
        canvas.drawLine(Offset(x, g.outer[0].dy), Offset(inX, g.inner[0].dy),
            tick);
        canvas.drawLine(Offset(x, g.outer[2].dy), Offset(inX, g.inner[2].dy),
            tick);
      }
    }

    // Размерные линии и подписи (#58: подписи измерены и зажаты в холст).
    final labels = labelRects(size);
    for (final e in g.dims.entries) {
      _drawDimension(canvas, e.key, e.value.$1, e.value.$2);
      labels[e.key]!.$1.paint(canvas, labels[e.key]!.$2.topLeft);
    }
  }

  /// Подписи размеров: измеренный TextPainter и Rect, зажатый в холст
  /// (#58): подпись целиком видима, не уезжает за край и под соседей.
  Map<String, (TextPainter, Rect)> labelRects(Size size) {
    final g = layout(size);
    final result = <String, (TextPainter, Rect)>{};
    for (final e in g.dims.entries) {
      final state = _stateOf(e.key);
      final color = switch (state) {
        _DimState.error => scheme.error,
        _DimState.focused => scheme.primary,
        _DimState.normal => scheme.onSurfaceVariant,
      };
      final label = sectionDimensions(shape)
          .firstWhere((d) => d.fieldKey == e.key)
          .label;
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight:
                state == _DimState.normal ? FontWeight.normal : FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width);
      result[e.key] = (tp, _clampedToCanvas(e.value.$3, tp.size, size));
    }
    return result;
  }

  void _drawDimension(Canvas canvas, String key, Offset a, Offset b) {
    final state = _stateOf(key);
    final color = switch (state) {
      _DimState.error => scheme.error,
      _DimState.focused => scheme.primary,
      _DimState.normal => scheme.onSurfaceVariant,
    };
    final paint = Paint()
      ..color = color
      ..strokeWidth = state == _DimState.focused ? 3.0 : 1.2;
    canvas.drawLine(a, b, paint);
    // Засечки на концах.
    final dir = (b - a);
    final perp = dir.dy.abs() > dir.dx.abs()
        ? const Offset(4, 0)
        : const Offset(0, 4);
    canvas.drawLine(a - perp, a + perp, paint);
    canvas.drawLine(b - perp, b + perp, paint);
  }

  @override
  bool shouldRepaint(_SectionPainter old) =>
      old.values != values ||
      old.focusedKey != focusedKey ||
      old.errorKeys != errorKeys ||
      old.scheme != scheme;
}

/// Rect подписи, зажатый в холст (#58): подпись целиком внутри.
Rect _clampedToCanvas(Offset at, Size label, Size canvas) {
  final maxX = (canvas.width - label.width).clamp(0.0, double.infinity);
  final maxY = (canvas.height - label.height).clamp(0.0, double.infinity);
  return Offset(at.dx.clamp(0.0, maxX), at.dy.clamp(0.0, maxY)) & label;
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
    ).labelRects(size).map((k, v) => MapEntry(k, v.$2));

/// Фрагмент профиля гофры: треугольный профиль в развёртке (#30).
/// Объясняет контроль смыкания складок: W_in у сердцевины против 2t+g.
class _PleatPainter extends CustomPainter {
  final ColorScheme scheme;
  final CalcResult? result;
  final double? thickness;
  final String? focusedKey;

  _PleatPainter({
    required this.scheme,
    this.result,
    this.thickness,
    this.focusedKey,
  });

  static const _left = 16.0;
  static const _topDimPad = 22.0;

  /// Раскладка гофры — единая для paint и хит-теста.
  /// Нижний резерв (#58): ряд W_in (линия +8, подпись сбоку от неё),
  /// ряд W_факт (линия +26, подпись +30..~46); при предупреждении
  /// ядра — ещё строка пояснения (+50..~66). Раньше резерв был
  /// фиксированным (78), и подписи уезжали за нижний край холста
  /// и наезжали на строку предупреждения.
  ({
    Path path,
    double bottom,
    Map<String, Rect> zones,
    Map<String, (Offset, Offset, Offset)> dims,
  }) layout(Size size) {
    final hVal = (result?.pleatHeight ?? 1).abs();
    final wFact = (result?.pitchFact ?? 1).abs();
    final wIn = (result?.pitchInner ?? wFact).abs();

    // Пропорции: H/W клипится в коридор — глубокая гофра выглядит глубокой.
    final ratio = clampToCorridor(hVal / (wFact == 0 ? 1 : wFact));
    final top = _topDimPad + 10;
    final warning = result?.pleatStatus == PleatStatus.warning;
    final drawH = size.height - top - (warning ? 70 : 50);
    final pitchPx = drawH / ratio;
    final bottom = top + drawH;

    // Треугольный профиль: 4 гофры.
    final path = Path()..moveTo(_left, bottom);
    final n = ((size.width - _left * 2) / pitchPx).floor().clamp(2, 6);
    for (var i = 0; i < n; i++) {
      final x0 = _left + pitchPx * i;
      path
        ..lineTo(x0 + pitchPx / 2, top)
        ..lineTo(x0 + pitchPx, bottom);
    }

    // W_in — суженный шаг у сердцевины (реальная пропорция к W_факт).
    final inRatio =
        wFact == 0 ? 1.0 : (wIn / wFact).clamp(0.0, 1.0);
    final wInPx = pitchPx * inRatio;
    final valleyX = _left + pitchPx; // первая впадина

    final dims = <String, (Offset, Offset, Offset)>{
      'H': (
        Offset(_left + pitchPx * 0.5 + 14, top),
        Offset(_left + pitchPx * 0.5 + 14, bottom),
        Offset(_left + pitchPx * 0.5 + 18, top + drawH / 2 - 6),
      ),
      'W_факт': (
        Offset(_left, bottom + 26),
        Offset(_left + pitchPx, bottom + 26),
        Offset(_left + pitchPx / 2 - 24, bottom + 30),
      ),
      'W_in': (
        Offset(valleyX - wInPx / 2, bottom + 8),
        Offset(valleyX + wInPx / 2, bottom + 8),
        // Подпись справа от короткой линии (#58): нижний ряд занят W_факт.
        Offset(valleyX + wInPx / 2 + 6, bottom + 4),
      ),
      't': (
        Offset(_left + pitchPx * 1.5 + 6, top + 10),
        Offset(_left + pitchPx * 1.5 + 20, top + drawH * 0.45),
        Offset(_left + pitchPx * 1.5 + 24, top + drawH * 0.25),
      ),
    };
    return (
      path: path,
      bottom: bottom,
      zones: {
        for (final e in dims.entries)
          e.key: Rect.fromPoints(e.value.$1, e.value.$2).inflate(14),
      },
      dims: dims,
    );
  }

  String? dimensionAt(Offset pos, Size size) {
    final g = layout(size);
    for (final e in g.zones.entries) {
      if (e.value.contains(pos)) {
        // Интерактивно только поле ввода (t → thickness).
        return e.key == 't' ? 'thickness' : null;
      }
    }
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final g = layout(size);
    final profile = Paint()
      ..color = scheme.outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    canvas.drawPath(g.path, profile);

    final warning = result?.pleatStatus == PleatStatus.warning;
    final labels = labelRects(size);
    for (final e in g.dims.entries) {
      final isFocus = e.key == 't' && focusedKey == 'thickness';
      final isError = e.key == 'W_in' && warning;
      final color = isError
          ? scheme.error
          : isFocus
              ? scheme.primary
              : scheme.onSurfaceVariant;
      final paint = Paint()
        ..color = color
        ..strokeWidth = isFocus ? 3.0 : 1.2;
      canvas.drawLine(e.value.$1, e.value.$2, paint);
      final dir = e.value.$2 - e.value.$1;
      final perp =
          dir.dy.abs() > dir.dx.abs() ? const Offset(4, 0) : const Offset(0, 4);
      canvas.drawLine(e.value.$1 - perp, e.value.$1 + perp, paint);
      canvas.drawLine(e.value.$2 - perp, e.value.$2 + perp, paint);
      labels[e.key]!.$1.paint(canvas, labels[e.key]!.$2.topLeft);
    }
    // Пояснение контроля смыкания при предупреждении ядра — своей
    // строкой ниже подписей (#58): резерв учтён в layout.
    if (warning) {
      final tp = TextPainter(
        text: TextSpan(
          text: 'W_in < 2t + g — складки сомкнуты у сердцевины',
          style: TextStyle(color: scheme.error, fontSize: 12),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width - _left * 2);
      tp.paint(canvas, Offset(_left, g.bottom + 50));
    }
  }

  /// Подписи размеров гофры: измеренный TextPainter и Rect, зажатый
  /// в холст (#58). W_факт центрируется по своей размерной линии.
  Map<String, (TextPainter, Rect)> labelRects(Size size) {
    final g = layout(size);
    final warning = result?.pleatStatus == PleatStatus.warning;
    final labels = <String, (TextPainter, Rect)>{};
    for (final e in g.dims.entries) {
      final isFocus = e.key == 't' && focusedKey == 'thickness';
      final isError = e.key == 'W_in' && warning;
      final color = isError
          ? scheme.error
          : isFocus
              ? scheme.primary
              : scheme.onSurfaceVariant;
      final tp = TextPainter(
        text: TextSpan(
          text: e.key,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight:
                (isFocus || isError) ? FontWeight.w700 : FontWeight.normal,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width);
      final at = e.key == 'W_факт'
          ? Offset((e.value.$1.dx + e.value.$2.dx) / 2 - tp.width / 2,
              e.value.$3.dy)
          : e.value.$3;
      labels[e.key] = (tp, _clampedToCanvas(at, tp.size, size));
    }
    return labels;
  }

  @override
  bool shouldRepaint(_PleatPainter old) =>
      old.result != result ||
      old.thickness != thickness ||
      old.focusedKey != focusedKey ||
      old.scheme != scheme;
}

/// Rect-ы подписей размеров гофры (#58) — чистая геометрия для тестов:
/// попарно не пересекаются и целиком лежат внутри холста [size].
/// Цвета на геометрию не влияют, поэтому схема здесь — светлая по умолчанию.
Map<String, Rect> pleatLabelRects({
  required Size size,
  CalcResult? result,
  double? thickness,
  String? focusedKey,
}) =>
    _PleatPainter(
      scheme: const ColorScheme.light(),
      result: result,
      thickness: thickness,
      focusedKey: focusedKey,
    ).labelRects(size).map((k, v) => MapEntry(k, v.$2));
