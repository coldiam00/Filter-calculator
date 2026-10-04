/// Широкая раскладка для компьютера (#204): правила, общие для экранов.
///
/// Включается по ширине окна, а не по ОС: [isWideLayout] решает в
/// `LayoutBuilder` главного экрана. Уже [kWideLayoutMinWidth] — телефонная
/// раскладка без изменений. Широкий вид раскладывает те же поля,
/// контроллеры и виджеты, что телефон; здесь — только геометрия.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Наименьшая ширина окна (логические px) для широкой раскладки.
const kWideLayoutMinWidth = 1280.0;

/// Широкая раскладка при ширине окна [width].
bool isWideLayout(double width) => width >= kWideLayoutMinWidth;

/// Отступ между полями и блоками широкой раскладки (макет овала, 10 px —
/// единый для всех форм, комментарий #204 от 04.10.2026).
const kWideGap = 10.0;

/// Внутренний отступ блока широкой раскладки.
const kWidePad = 10.0;

/// Промежуток между колонками «Расчёта».
const kWideColumnGap = 16.0;

/// Боковые колонки «Расчёта»: по макету 540 px при окне 1920, уже —
/// пропорционально, но не уже [kWideSideMinWidth]; середина — остальное.
const kWideSideMaxWidth = 540.0;
const kWideSideMinWidth = 360.0;

/// Ширины трёх колонок «Расчёта» в строке шириной [width] (без внешних
/// отступов, с двумя промежутками [kWideColumnGap]).
({double left, double middle, double right}) wideColumnWidths(double width) {
  final columns = width - 2 * kWideColumnGap;
  // Доля боковой колонки по макету: 540 из 1767 px при окне 1920.
  final side =
      (columns * 0.305).clamp(kWideSideMinWidth, kWideSideMaxWidth).toDouble();
  return (left: side, middle: math.max(0, columns - 2 * side), right: side);
}

/// Подпись поля широкой раскладки: 15 px, над полем — 15 × 0.75 ≈ 11 px,
/// как в утверждённом макете (11.5 px).
const kWideLabelStyle = TextStyle(fontSize: 15);

/// Внутренние поля поля ввода широкой раскладки: по бокам 10 вместо 12.
const kWideContentPadding = EdgeInsetsDirectional.fromSTEB(10, 16, 10, 8);

/// Оформление поля широкой раскладки поверх телефонного [base]: подпись
/// всегда над полем ([kWideLabelStyle]) и плотные боковые поля.
InputDecoration wideDecoration(InputDecoration base) => base.copyWith(
      isDense: true,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      labelStyle: kWideLabelStyle,
      floatingLabelStyle: kWideLabelStyle,
      contentPadding: kWideContentPadding,
    );

/// Поля блока помещаются в две колонки (#204): каждая подпись (labelText)
/// видна целиком в половине блока шириной [blockWidth].
///
/// В широкой раскладке подпись всегда над полем ([wideDecoration]) —
/// уменьшена в 0.75, как у заполненного поля. Ширина под неё — по правилу
/// [InputDecorator]: ширина поля минус contentPadding и два inputGap. Подпись измеряется [TextPainter]-ом тем стилем и textScaler,
/// какими её нарисует поле; не помещается хоть одна — блок в одну колонку.
bool labelsFitTwoColumns(
    BuildContext context, double blockWidth, Iterable<String> labels) {
  final half = (blockWidth - kWideGap) / 2;
  final theme = Theme.of(context);
  final style = theme.textTheme.bodyLarge!
      .merge(theme.inputDecorationTheme.labelStyle)
      .merge(kWideLabelStyle);
  // Боковые поля [kWideContentPadding] и inputGap обведённого поля M3 —
  // по 4 с каждой стороны; ещё 2 px — запас на округление.
  final chrome = kWideContentPadding.horizontal + 2 * 4.0 + 2;
  final available = (half - chrome) / 0.75;
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  for (final label in labels) {
    final tp = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = tp.width;
    tp.dispose();
    if (width > available) return false;
  }
  return true;
}

/// Подсказки списков блока ([DropdownButtonFormField.hint], например
/// «Выбрать из справочника») видны целиком в половине блока шириной
/// [blockWidth] (ревью #205). Подсказка рисуется стилем текста списка
/// (titleMedium) в поле за вычетом [kWideContentPadding], двух inputGap
/// по 4 и стрелки списка (24); ещё 2 px — запас. Длинное выбранное
/// значение сокращается многоточием (#182), подсказка — нет: не
/// помещается — блок в одну колонку.
bool hintsFitTwoColumns(
    BuildContext context, double blockWidth, Iterable<String> hints) {
  final half = (blockWidth - kWideGap) / 2;
  final style = Theme.of(context).textTheme.titleMedium!;
  final available = half - kWideContentPadding.horizontal - 2 * 4.0 - 24 - 2;
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  for (final hint in hints) {
    final tp = TextPainter(
      text: TextSpan(text: hint, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = tp.width;
    tp.dispose();
    if (width > available) return false;
  }
  return true;
}

/// Раскладка блока полей широкой раскладки: в две колонки (строки по два
/// поля) или в одну; между рядами — [kWideGap].
class WideFieldGrid extends StatelessWidget {
  final List<Widget> children;
  final bool twoColumns;

  const WideFieldGrid(
      {super.key, required this.children, required this.twoColumns});

  @override
  Widget build(BuildContext context) {
    if (!twoColumns) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: kWideGap),
            children[i],
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i += 2) ...[
          if (i > 0) const SizedBox(height: kWideGap),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: children[i]),
              const SizedBox(width: kWideGap),
              Expanded(
                  child: i + 1 < children.length
                      ? children[i + 1]
                      : const SizedBox.shrink()),
            ],
          ),
        ],
      ],
    );
  }
}

/// Блок широкой раскладки: заголовок и содержимое, всегда раскрыт (без
/// ExpansionTile, #204).
class WideBlock extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> children;

  const WideBlock(
      {super.key, required this.title, this.subtitle, required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(kWidePad, 8, kWidePad, kWidePad),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                if (subtitle != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ],
            ),
            // Над первым рядом — место под плавающую подпись поля (#76).
            const SizedBox(height: kWideGap),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Ключи колонок «Расчёта» (исходные данные, схема и результат,
/// промежуточные величины) — для тестов прокрутки.
const kWideColumnKeys = [
  ValueKey<String>('wide-column-inputs'),
  ValueKey<String>('wide-column-result'),
  ValueKey<String>('wide-column-details'),
];

/// Ключ строки шапки «Расчёта».
const kWideHeaderKey = ValueKey<String>('wide-header');

/// Ширина панели разделов слева (по макету).
const kWideRailWidth = 88.0;

/// Пункт нижней части панели разделов: открывает экран (справочник,
/// настройки), а не переключает раздел — поэтому не destination.
class WideRailAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onPressed;

  const WideRailAction({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: kWideRailWidth - 8,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color),
                const SizedBox(height: 4),
                // Не помещается в строку — переносится по центру (ревью
                // #205: «О программе» обрезалась до «О» на Windows).
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
