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
      // Овал (#119, часть 2): продольное сечение подписывает только L и h —
      // оси уходят на вид сверху, чтобы не было двух размерных линий на
      // одну величину.
      FilterShape.oval => const [
          DiagramDimension('L', 'height'),
          DiagramDimension('h', 'capsHeight'),
        ],
    };

/// Размеры вида сверху овала (#119, часть 2): наружный и внутренний
/// контуры по обеим осям. Рисуются только для овала.
List<DiagramDimension> ovalTopDimensions() => const [
      DiagramDimension('A', 'aOut'),
      DiagramDimension('A_in', 'aIn'),
      DiagramDimension('B', 'bOut'),
      DiagramDimension('B_in', 'bIn'),
    ];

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
      // Вид сверху — только для овала (#119, часть 2): оси A/B и A_in/B_in
      // в продольный вид не помещаются, поэтому овал получает второй вид.
      if (shape == FilterShape.oval) ...[
        const SizedBox(height: 12),
        _DiagramCanvas(
          height: 160,
          painterFactory: () => _OvalTopPainter(
            scheme: scheme,
            values: values,
            focusedKey: focusedKey,
            errorKeys: errors,
          ),
          onTap: onDimensionTap,
        ),
        Text('Вид сверху — схематично, не в масштабе', style: captionStyle),
      ],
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
                  final key = switch (painter) {
                    _SectionPainter p => p.dimensionAt(d.localPosition, size),
                    _OvalTopPainter p => p.dimensionAt(d.localPosition, size),
                    _ => (painter as _PleatPainter)
                        .dimensionAt(d.localPosition, size),
                  };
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

    final bodyWMax = size.width - labelW - 24;
    final dims = <String, (Offset, Offset, Offset)>{};

    // Развилка по форме — switch без default (#87): новая форма —
    // ошибка компиляции здесь, а не отрисовка по ветке конуса.
    switch (shape) {
      case FilterShape.cylinder:
        final ratio = clampToCorridor(l == 0 ? 1 : val('dOut') / l);
        final bodyW = bodyH * ratio > bodyWMax ? bodyWMax : bodyH * ratio;
        final x0 = labelW + (bodyWMax - bodyW) / 2;
        final inRatio =
            val('dOut') == 0 ? 0.5 : (val('dIn') / val('dOut')).clamp(0.05, 1.0);
        final outer = [
          Offset(x0, top),
          Offset(x0 + bodyW, top),
          Offset(x0 + bodyW, bottom),
          Offset(x0, bottom),
        ];
        final inW = bodyW * inRatio;
        final ix = x0 + (bodyW - inW) / 2;
        final inner = [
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
        final outer = [
          Offset(cx - topW / 2, top),
          Offset(cx + topW / 2, top),
          Offset(cx + botW / 2, bottom),
          Offset(cx - botW / 2, bottom),
        ];
        final inW =
            dBottom == 0 ? botW * 0.5 : botW * (val('dInBottom') / dBottom).clamp(0.05, 1.0);
        final inner = [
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
      case FilterShape.oval:
        // Продольное сечение овала — как у цилиндра: обечайка по A,
        // сердцевина по A_in, линии крышек и штрихи гофры. Оси A/B и
        // A_in/B_in уходят на вид сверху (#119, часть 2) — здесь
        // подписываются только L и h, чтобы не было двух линий на
        // одну величину.
        final ratio = clampToCorridor(l == 0 ? 1 : val('aOut') / l);
        final bodyW = bodyH * ratio > bodyWMax ? bodyWMax : bodyH * ratio;
        final x0 = labelW + (bodyWMax - bodyW) / 2;
        final inRatio =
            val('aOut') == 0 ? 0.5 : (val('aIn') / val('aOut')).clamp(0.05, 1.0);
        final outer = [
          Offset(x0, top),
          Offset(x0 + bodyW, top),
          Offset(x0 + bodyW, bottom),
          Offset(x0, bottom),
        ];
        final inW = bodyW * inRatio;
        final ix = x0 + (bodyW - inW) / 2;
        final inner = [
          Offset(ix, top),
          Offset(ix + inW, top),
          Offset(ix + inW, bottom),
          Offset(ix, bottom),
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
    canvas.drawLine(
        Offset(g.outer[3].dx, g.capTopY), Offset(g.outer[1].dx, g.capTopY), capPaint);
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
          canvas.drawLine(Offset(x, g.outer[0].dy), Offset(inX, g.inner[0].dy),
              tick);
          canvas.drawLine(Offset(x, g.outer[2].dy), Offset(inX, g.inner[2].dy),
              tick);
        }
      case FilterShape.cone:
        break;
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

/// Rect-ы подписей вида сверху овала (#119, часть 2) — чистая геометрия
/// для тестов: попарно не пересекаются и целиком лежат внутри холста.
Map<String, Rect> ovalTopLabelRects({
  required Map<String, double> values,
  required Size size,
  String? focusedKey,
  Set<String> errorKeys = const {},
}) =>
    _OvalTopPainter(
      scheme: const ColorScheme.light(),
      values: values,
      focusedKey: focusedKey,
      errorKeys: errorKeys,
    ).labelRects(size).map((k, v) => MapEntry(k, v.$2));

/// Вид сверху овала (#119, часть 2): два концентрических эллипса —
/// наружный aOut×bOut, внутренний aIn×bIn — с четырьмя размерными линиями
/// (A и A_in по горизонтали, B и B_in по вертикали). Эллипсы рисуются
/// `drawOval` (не полигоном — на малом холсте аппроксимация видна глазом).
class _OvalTopPainter extends CustomPainter {
  final ColorScheme scheme;
  final Map<String, double> values;
  final String? focusedKey;
  final Set<String> errorKeys;

  _OvalTopPainter({
    required this.scheme,
    required this.values,
    this.focusedKey,
    this.errorKeys = const {},
  });

  _DimState _stateOf(String key) => errorKeys.contains(key)
      ? _DimState.error
      : key == focusedKey
          ? _DimState.focused
          : _DimState.normal;

  // Резервы вокруг эллипса под размерные линии и подписи (#58): сверху
  // A_in, снизу A, слева B_in, справа B.
  static const _gapTop = 40.0;
  static const _gapBottom = 40.0;
  static const _gapLeft = 52.0;
  static const _gapRight = 52.0;
  static const _dimGap = 12.0; // отступ размерной от наружного эллипса

  ({Rect outer, Rect inner, double cx, double cy,
    Map<String, (Offset, Offset)> dims,
    Map<String, Rect> zones,
    Map<String, List<(Offset, Offset)>> extensions}) layout(Size size) {
    double v(String k) => (values[k] ?? 0).abs();
    final a = v('aOut'), b = v('bOut');
    final aIn = v('aIn'), bIn = v('bIn');
    final boxL = _gapLeft, boxR = size.width - _gapRight;
    final boxT = _gapTop, boxB = size.height - _gapBottom;
    final boxW = (boxR - boxL).clamp(0.0, double.infinity);
    final boxH = (boxB - boxT).clamp(0.0, double.infinity);
    final ratio = clampToCorridor((a <= 0 || b <= 0) ? 1.0 : a / b);
    var rx = boxW / 2;
    var ry = rx / ratio;
    if (ry > boxH / 2) {
      ry = boxH / 2;
      rx = ry * ratio;
    }
    final cx = boxL + boxW / 2, cy = boxT + boxH / 2;
    final irx = a <= 0 ? rx * 0.5 : rx * (aIn / a).clamp(0.05, 1.0);
    final iry = b <= 0 ? ry * 0.5 : ry * (bIn / b).clamp(0.05, 1.0);

    // Размерные вне наружного эллипса, выносные — к точкам замера.
    final ainY = cy - ry - _dimGap;
    final aY = cy + ry + _dimGap;
    final binX = cx - rx - _dimGap;
    final bX = cx + rx + _dimGap;
    final dims = <String, (Offset, Offset)>{
      'aIn': (Offset(cx - irx, ainY), Offset(cx + irx, ainY)),
      'aOut': (Offset(cx - rx, aY), Offset(cx + rx, aY)),
      'bIn': (Offset(binX, cy - iry), Offset(binX, cy + iry)),
      'bOut': (Offset(bX, cy - ry), Offset(bX, cy + ry)),
    };
    final extensions = <String, List<(Offset, Offset)>>{
      'aIn': [
        (Offset(cx - irx, cy), Offset(cx - irx, ainY)),
        (Offset(cx + irx, cy), Offset(cx + irx, ainY)),
      ],
      'aOut': [
        (Offset(cx - rx, cy), Offset(cx - rx, aY)),
        (Offset(cx + rx, cy), Offset(cx + rx, aY)),
      ],
      'bIn': [
        (Offset(cx, cy - iry), Offset(binX, cy - iry)),
        (Offset(cx, cy + iry), Offset(binX, cy + iry)),
      ],
      'bOut': [
        (Offset(cx, cy - ry), Offset(bX, cy - ry)),
        (Offset(cx, cy + ry), Offset(bX, cy + ry)),
      ],
    };
    return (
      outer: Rect.fromCenter(
          center: Offset(cx, cy), width: rx * 2, height: ry * 2),
      inner: Rect.fromCenter(
          center: Offset(cx, cy), width: irx * 2, height: iry * 2),
      cx: cx,
      cy: cy,
      dims: dims,
      zones: {
        for (final e in dims.entries)
          e.key: Rect.fromPoints(e.value.$1, e.value.$2).inflate(14),
      },
      extensions: extensions,
    );
  }

  String? dimensionAt(Offset pos, Size size) {
    final g = layout(size);
    // Зона тапа = размерная линия ∪ подпись (подпись B_in/A_in шире линии,
    // а её ширина зависит от шрифта — Ahem в тестах vs Roboto в проде).
    final labels = labelRects(size);
    for (final e in g.zones.entries) {
      if (e.value.expandToInclude(labels[e.key]!.$2).contains(pos)) {
        return e.key;
      }
    }
    return null;
  }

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
      final label = ovalTopDimensions()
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
      final (a, _) = e.value;
      final at = switch (e.key) {
        'aIn' => Offset(g.cx - tp.width / 2, a.dy - tp.height - 3),
        'aOut' => Offset(g.cx - tp.width / 2, a.dy + 3),
        'bIn' => Offset(a.dx - tp.width - 3, g.cy - tp.height / 2),
        _ => Offset(a.dx + 3, g.cy - tp.height / 2),
      };
      result[e.key] = (tp, _clampedToCanvas(at, tp.size, size));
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
    final dir = b - a;
    final perp = dir.dy.abs() > dir.dx.abs()
        ? const Offset(4, 0)
        : const Offset(0, 4);
    canvas.drawLine(a - perp, a + perp, paint);
    canvas.drawLine(b - perp, b + perp, paint);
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
    canvas.drawOval(g.outer, fill);
    canvas.drawOval(g.outer, outline);
    canvas.drawOval(g.inner, outline);

    final extPaint = Paint()
      ..color = scheme.outlineVariant
      ..strokeWidth = 0.8;
    for (final lines in g.extensions.values) {
      for (final (a, b) in lines) {
        canvas.drawLine(a, b, extPaint);
      }
    }

    final labels = labelRects(size);
    for (final e in g.dims.entries) {
      _drawDimension(canvas, e.key, e.value.$1, e.value.$2);
      labels[e.key]!.$1.paint(canvas, labels[e.key]!.$2.topLeft);
    }
  }

  @override
  bool shouldRepaint(_OvalTopPainter old) =>
      old.values != values ||
      old.focusedKey != focusedKey ||
      old.errorKeys != errorKeys ||
      old.scheme != scheme;
}

/// Фрагмент профиля гофры: треугольный профиль в развёртке (#30).
/// Объясняет контроль смыкания складок: W_in у сердцевины против 2t+g.
///
/// Раскладка подписей (#93, макет docs/Раскладка-профиля-гофры.svg):
/// H — слева (вертикальная размерная), W_факт — сверху между вершинами
/// второй ячейки, W_in — снизу между корнями той же ячейки, t — справа
/// выноской с жирной точкой на последней грани. Поля под подписи
/// зарезервированы заранее, зигзаг рисуется внутри оставшегося поля;
/// периодов не меньше 4.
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

  static const _left = 48.0; // резерв слева: подпись H + размерная + выносные
  static const _right = 100.0; // резерв справа под выноску t
  static const _wFactDimY = 20.0; // размерная W_факт (подпись выше, 0..16)
  static const _top = 28.0; // верх зигзага: размерная + выносные с зазором
  static const _dotRadius = 4.5; // жирная точка t на грани (#93)

  /// Раскладка гофры — единая для paint, хит-теста и тестов геометрии.
  /// Нижний резерв: выносные W_in (+4..+38), размерная +30, подпись
  /// +34..~50; при предупреждении ядра — ещё строка пояснения (+56..~72).
  ({
    Path path,
    List<Offset> points,
    double bottom,
    int periods,
    Map<String, Rect> zones,
    Map<String, (Offset, Offset, Offset)> dims,
    Map<String, List<(Offset, Offset)>> extensions,
    Offset tDot,
    Offset tElbow,
    Offset tStubEnd,
  }) layout(Size size) {
    final hVal = (result?.pleatHeight ?? 1).abs();
    final wFact = (result?.pitchFact ?? 1).abs();

    // Пропорции: H/W клипится в коридор — глубокая гофра выглядит глубокой.
    final ratio = clampToCorridor(hVal / (wFact == 0 ? 1 : wFact));
    final warning = result?.pleatStatus == PleatStatus.warning;
    final bottom = size.height - (warning ? 74 : 54);
    final drawH = bottom - _top;
    final fieldW = size.width - _left - _right;
    // Не менее 4 полных периодов (#93): при мелкой гофре шаг сжимается
    // до ширины поля (схема и так «не в масштабе»).
    var pitchPx = drawH / ratio;
    if (pitchPx > fieldW / 4) pitchPx = fieldW / 4;
    final n = (fieldW / pitchPx).floor().clamp(4, 6);

    // Треугольный профиль: вершины сверху, корни снизу, n периодов.
    final points = <Offset>[Offset(_left, bottom)];
    final path = Path()..moveTo(_left, bottom);
    for (var i = 0; i < n; i++) {
      final peak = Offset(_left + pitchPx * (i + 0.5), _top);
      final root = Offset(_left + pitchPx * (i + 1), bottom);
      points.addAll([peak, root]);
      path
        ..lineTo(peak.dx, peak.dy)
        ..lineTo(root.dx, root.dy);
    }

    // Вторая ячейка (#93): не крайняя, чтобы выносные не столкнулись
    // с H слева и выноской t справа. W_факт — между вершинами,
    // W_in — между корнями той же ячейки (как в макете SVG).
    final peak1x = _left + pitchPx * 1.5;
    final peak2x = _left + pitchPx * 2.5;
    final root1x = _left + pitchPx * 2;
    final root2x = _left + pitchPx * 3;
    final wInDimY = bottom + 30;

    final hDimX = _left - 14;
    final dims = <String, (Offset, Offset, Offset)>{
      'H': (
        Offset(hDimX, _top),
        Offset(hDimX, bottom),
        Offset(hDimX - 8, (_top + bottom) / 2), // правый край / середина
      ),
      'W_факт': (
        Offset(peak1x, _wFactDimY),
        Offset(peak2x, _wFactDimY),
        Offset((peak1x + peak2x) / 2, _wFactDimY - 4), // низ подписи / центр
      ),
      'W_in': (
        Offset(root1x, wInDimY),
        Offset(root2x, wInDimY),
        Offset((root1x + root2x) / 2, wInDimY + 4), // верх подписи / центр
      ),
    };

    // Выносные линии: тоньше размерных, с зазором 4 от контура (#93).
    final extensions = <String, List<(Offset, Offset)>>{
      'H': [
        (Offset(_left + pitchPx * 0.5 - 4, _top), Offset(hDimX - 8, _top)),
        (Offset(_left + pitchPx - 4, bottom), Offset(hDimX - 8, bottom)),
      ],
      'W_факт': [
        (Offset(peak1x, _top - 4), Offset(peak1x, _wFactDimY - 8)),
        (Offset(peak2x, _top - 4), Offset(peak2x, _wFactDimY - 8)),
      ],
      'W_in': [
        (Offset(root1x, bottom + 4), Offset(root1x, wInDimY + 8)),
        (Offset(root2x, bottom + 4), Offset(root2x, wInDimY + 8)),
      ],
    };

    // t: жирная точка на середине последней (правой) наклонной грани,
    // выноска вправо-вверх с горизонтальной полочкой (#93).
    final tDot = Offset(_left + pitchPx * (n - 0.25), (_top + bottom) / 2);
    final tElbow = tDot + const Offset(60, -25);
    final tStubEnd = tElbow + const Offset(18, 0);

    return (
      path: path,
      points: points,
      bottom: bottom,
      periods: n,
      zones: {
        for (final e in dims.entries)
          e.key: Rect.fromPoints(e.value.$1, e.value.$2).inflate(14),
        // Зона t: точка + ломаная выноски + место под подпись справа.
        't': Rect.fromLTRB(
          tDot.dx - 14,
          tElbow.dy - 14,
          tStubEnd.dx + 30,
          tDot.dy + 14,
        ),
      },
      dims: dims,
      extensions: extensions,
      tDot: tDot,
      tElbow: tElbow,
      tStubEnd: tStubEnd,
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

    // Выносные линии — тоньше размерных, нейтральные (#93).
    final extPaint = Paint()
      ..color = scheme.outlineVariant
      ..strokeWidth = 0.8;
    for (final lines in g.extensions.values) {
      for (final (a, b) in lines) {
        canvas.drawLine(a, b, extPaint);
      }
    }

    // Размерные линии со стрелками (макет #93).
    for (final e in g.dims.entries) {
      final isError = e.key == 'W_in' && warning;
      final color = isError ? scheme.error : scheme.onSurfaceVariant;
      final paint = Paint()
        ..color = color
        ..strokeWidth = 1.2;
      _drawArrowLine(canvas, paint, e.value.$1, e.value.$2);
      labels[e.key]!.$1.paint(canvas, labels[e.key]!.$2.topLeft);
    }

    // t: жирная точка на грани + выноска с полочкой + подпись (#93).
    final isFocus = focusedKey == 'thickness';
    final tPaint = Paint()
      ..color = isFocus ? scheme.primary : scheme.onSurfaceVariant
      ..strokeWidth = isFocus ? 3.0 : 1.2;
    canvas
      ..drawLine(g.tDot, g.tElbow, tPaint)
      ..drawLine(g.tElbow, g.tStubEnd, tPaint);
    canvas.drawCircle(
        g.tDot,
        _dotRadius,
        Paint()
          ..color = scheme.outline // основной цвет линий схемы (#93)
          ..style = PaintingStyle.fill);
    labels['t']!.$1.paint(canvas, labels['t']!.$2.topLeft);

    // Пояснение контроля смыкания при предупреждении ядра — своей
    // строкой ниже подписей (#58): резерв учтён в layout.
    if (warning) {
      final tp = TextPainter(
        text: TextSpan(
          text: 'W_in < 2t + g — складки сомкнуты у сердцевины',
          style: TextStyle(color: scheme.error, fontSize: 12),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width - 32);
      tp.paint(canvas, Offset(16, g.bottom + 56));
    }
  }

  /// Подписи размеров гофры: измеренный TextPainter и Rect (#58, #93):
  /// H — слева от зигзага, W_факт — сверху, W_in — снизу, t — справа
  /// у полочки выноски.
  Map<String, (TextPainter, Rect)> labelRects(Size size) {
    final g = layout(size);
    final warning = result?.pleatStatus == PleatStatus.warning;
    final labels = <String, (TextPainter, Rect)>{};
    for (final key in ['H', 'W_факт', 'W_in', 't']) {
      final isFocus = key == 't' && focusedKey == 'thickness';
      final isError = key == 'W_in' && warning;
      final color = isError
          ? scheme.error
          : isFocus
              ? scheme.primary
              : scheme.onSurfaceVariant;
      final tp = TextPainter(
        text: TextSpan(
          text: key,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight:
                (isFocus || isError) ? FontWeight.w700 : FontWeight.normal,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width);
      final at = switch (key) {
        // $3 — (правый край, середина): подпись левее размерной линии.
        'H' => Offset(g.dims[key]!.$3.dx - tp.width,
            g.dims[key]!.$3.dy - tp.height / 2),
        // $3 — (центр, низ): подпись над размерной линией.
        'W_факт' => Offset(g.dims[key]!.$3.dx - tp.width / 2,
            g.dims[key]!.$3.dy - tp.height),
        // $3 — (центр, верх): подпись под размерной линией.
        'W_in' =>
          Offset(g.dims[key]!.$3.dx - tp.width / 2, g.dims[key]!.$3.dy),
        // t: справа от полочки выноски, по её высоте.
        _ => Offset(g.tStubEnd.dx + 6, g.tStubEnd.dy - tp.height / 2),
      };
      labels[key] = (tp, _clampedToCanvas(at, tp.size, size));
    }
    return labels;
  }

  /// Размерная линия со стрелками на концах (макет #93).
  static void _drawArrowLine(Canvas canvas, Paint paint, Offset a, Offset b) {
    canvas.drawLine(a, b, paint);
    const wing = 6.0;
    const cos30 = 0.8660254, sin30 = 0.5;
    for (final (tip, from) in [(a, b), (b, a)]) {
      final d = tip - from;
      if (d.distance == 0) continue;
      final u = d / d.distance;
      final w1 =
          Offset(u.dx * cos30 - u.dy * sin30, u.dx * sin30 + u.dy * cos30);
      final w2 =
          Offset(u.dx * cos30 + u.dy * sin30, -u.dx * sin30 + u.dy * cos30);
      canvas.drawLine(tip, tip + w1 * wing, paint);
      canvas.drawLine(tip, tip + w2 * wing, paint);
    }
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

/// Геометрия фрагмента гофры (#93) — чистая раскладка для тестов:
/// Rect-ы подписей, точки ломаной зигзага, число периодов, жирная
/// точка t и ломаная её выноски. Цвета на геометрию не влияют.
({
  Map<String, Rect> labels,
  List<Offset> zigzag,
  int periods,
  Offset tDot,
  Offset tElbow,
  Offset tStubEnd,
}) pleatGeometry({
  required Size size,
  CalcResult? result,
  double? thickness,
  String? focusedKey,
}) {
  final p = _PleatPainter(
    scheme: const ColorScheme.light(),
    result: result,
    thickness: thickness,
    focusedKey: focusedKey,
  );
  final g = p.layout(size);
  return (
    labels: p.labelRects(size).map((k, v) => MapEntry(k, v.$2)),
    zigzag: g.points,
    periods: g.periods,
    tDot: g.tDot,
    tElbow: g.tElbow,
    tStubEnd: g.tStubEnd,
  );
}
