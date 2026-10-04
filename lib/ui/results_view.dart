import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/calculator.dart';
import '../share/velocity_limit_text.dart';

/// Форматирование чисел в результатах.
String fmt(double? v, [int digits = 2]) {
  if (v == null) return '—';
  return v.toStringAsFixed(digits);
}

/// Ключ shared_preferences для состояния детализации (#25).
const kResultsDetailsExpandedKey = 'results_details_expanded';

/// Одна крупная цифра герой-блока (#25).
class HeroMetric {
  final String label;
  final String value;
  final String unit;

  const HeroMetric(this.label, this.value, this.unit);
}

/// Состав герой-блока по режиму ввода (#25, #63):
/// по β / по N — A / v / N; по площади — A_факт / v / отклонение от цели.
List<HeroMetric> heroMetrics(CalcResult r, {required CalcMode mode}) {
  final v = HeroMetric('v', fmt(r.filtrationSpeed), 'м/мин');
  if (mode == CalcMode.byArea) {
    return [
      HeroMetric('A_факт', fmt(r.area, 3), 'м²'),
      v,
      HeroMetric(
          'Отклонение от цели',
          r.areaDeviation == null
              ? '—'
              : (r.areaDeviation! * 100).toStringAsFixed(2),
          '%'),
    ];
  }
  return [
    HeroMetric('A', fmt(r.area, 3), 'м²'),
    v,
    HeroMetric('N', r.pleatCount?.toString() ?? '—', 'шт'),
  ];
}

/// Диапазон шкалы скорости (#25): 0 … max(v_доп × 1.5, v × 1.1).
double speedScaleMax(double v, double vAllowed) =>
    math.max(vAllowed * 1.5, v * 1.1);

/// Тяжесть статуса чипа (#25): красный при любом notApplicable,
/// жёлтый при warning, иначе зелёный.
enum ChipSeverity { ok, warning, notApplicable }

/// Агрегация статусов контролей в тяжесть чипа.
ChipSeverity chipSeverity(Iterable<CheckStatus> statuses) {
  var result = ChipSeverity.ok;
  for (final s in statuses) {
    if (s == CheckStatus.notApplicable) return ChipSeverity.notApplicable;
    if (s == CheckStatus.warning) result = ChipSeverity.warning;
  }
  return result;
}

/// Тяжесть чипа «Гофрировка» (у гофрировки нет notApplicable).
ChipSeverity pleatSeverity(PleatStatus s) =>
    s == PleatStatus.warning ? ChipSeverity.warning : ChipSeverity.ok;

/// Тяжесть чипа «Применимость»: температура + химстойкость + H_max.
ChipSeverity applicabilitySeverity(CalcResult r) =>
    chipSeverity([r.temperatureStatus, r.chemStatus, r.hMaxStatus]);

/// Какую часть результатов рисует [ResultsView] (#204). Телефон — [all]:
/// всё одной карточкой, промежуточные величины сворачиваются. Широкая
/// раскладка делит ту же карточку на две колонки: [summary] (герой-блок,
/// скорость, сопротивление, чипы, предупреждения) и [details]
/// (промежуточные величины, все группы всегда раскрыты, без свёртки).
enum ResultsPart { all, summary, details }

class _Row {
  final String label;
  final String value;
  final String unit;
  final Color? valueColor;
  final String? note;

  const _Row(this.label, this.value, this.unit, {this.valueColor, this.note});
}

/// Карточка результатов 2.0 (#25): герой-блок, шкала скорости,
/// разбивка ΔP₀, чипы статусов, сворачиваемая детализация.
class ResultsView extends StatefulWidget {
  final CalcResult result;
  final bool isCone;

  /// Овал (#119, часть 2): подпись W_in меняется — для овала это минимум
  /// на концах большой оси, а не одинаковый по контуру шаг у корня.
  final bool isOval;

  /// Режим ввода (#63): блок «Отклонение от целевой площади»
  /// показывается только при [CalcMode.byArea].
  final CalcMode mode;

  /// Статический режим (#28): на шкале подпись «скорость не
  /// лимитируется, ограничение по ΔP₀».
  final bool isStatic;

  /// Допустимое ΔP₀ из ввода — для строки «допустимо X Па».
  final double? dpAllowed;

  /// Часть результатов (#204); по умолчанию — всё, как на телефоне.
  final ResultsPart part;

  const ResultsView({
    super.key,
    required this.result,
    required this.isCone,
    this.isOval = false,
    required this.mode,
    this.isStatic = false,
    this.dpAllowed,
    this.part = ResultsPart.all,
  });

  @override
  State<ResultsView> createState() => _ResultsViewState();
}

class _ResultsViewState extends State<ResultsView> {
  /// Цвета статусов — адаптивные к теме (#37, WCAG AA ≥ 4.5:1).
  /// Светлая тема (на белом): ok 5.1:1, warn 4.8:1, err 5.6:1.
  /// Тёмная тема (на #121212): ok 9.3:1, warn 13.3:1, err 8.7:1.
  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _okColor =>
      _isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32);
  Color get _warnColor =>
      _isDark ? const Color(0xFFFFD54F) : const Color(0xFF8D6E00);
  Color get _errColor =>
      _isDark ? const Color(0xFFEF9A9A) : const Color(0xFFC62828);

  bool _detailsExpanded = false;

  /// Признак, что состояние детализации прочитано из SharedPreferences
  /// (#66): ExpansionTile читает initiallyExpanded один раз при создании
  /// State, а prefs приходят позже первого кадра — поэтому после загрузки
  /// prefs тайл пересоздаётся (key ниже), и сохранённое значение применяется.
  bool _detailsLoaded = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      final saved = prefs.getBool(kResultsDetailsExpandedKey);
      if (mounted) {
        setState(() {
          _detailsExpanded = saved ?? false;
          _detailsLoaded = true;
        });
      }
    });
  }

  void _onDetailsChanged(bool expanded) {
    setState(() => _detailsExpanded = expanded);
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setBool(kResultsDetailsExpandedKey, expanded));
  }

  Color _severityColor(ChipSeverity s) => switch (s) {
        ChipSeverity.ok => _okColor,
        ChipSeverity.warning => _warnColor,
        ChipSeverity.notApplicable => _errColor,
      };

  @override
  Widget build(BuildContext context) {
    final r = widget.result;

    // Промежуточные величины отдельной карточкой (#204): при ошибке ввода
    // их нет — ошибку показывает карточка [ResultsPart.summary].
    if (widget.part == ResultsPart.details) {
      return r.errors.isNotEmpty ? const SizedBox.shrink() : _detailsCard(r);
    }

    if (r.errors.isNotEmpty) {
      return Card(
        color: _errColor.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.error_outline, color: _errColor),
                const SizedBox(width: 8),
                Text('Ошибка в исходных данных',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(color: _errColor)),
              ]),
              const SizedBox(height: 8),
              for (final e in r.errors)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(e, style: TextStyle(color: _errColor)),
                ),
              if (r.warnings.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final w in r.warnings)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child:
                        Text('⚠ $w', style: TextStyle(color: _warnColor)),
                  ),
              ],
            ],
          ),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('Результат',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            _heroBlock(r),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _speedBlock(r),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _pressureBlock(r),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _chips(r),
            ),
            if (r.warnings.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final w in r.warnings)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(children: [
                          Icon(Icons.warning_amber,
                              size: 16, color: _warnColor),
                          const SizedBox(width: 6),
                          Expanded(
                              child: Text(w,
                                  style: TextStyle(color: _warnColor))),
                        ]),
                      ),
                  ],
                ),
              ),
            if (widget.part == ResultsPart.all) _details(r),
          ],
        ),
      ),
    );
  }

  // --- Герой-блок: три крупные цифры (#25) ---

  Widget _heroBlock(CalcResult r) {
    final metrics = heroMetrics(r, mode: widget.mode);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final m in metrics)
            Expanded(
              child: Column(children: [
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: m.value,
                      style: const TextStyle(
                          fontSize: 30, fontWeight: FontWeight.w700),
                    ),
                    TextSpan(
                      text: ' ${m.unit}',
                      style: const TextStyle(fontSize: 14),
                    ),
                  ]),
                  textAlign: TextAlign.center,
                ),
                Text(m.label,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
        ],
      ),
    );
  }

  // --- Шкала скорости (#25) ---

  Widget _speedBlock(CalcResult r) {
    final v = r.filtrationSpeed;
    final vAllowed = r.velocityAllowed;
    final (severity, statusText) = switch (r.velocityStatus) {
      CheckStatus.ok => (ChipSeverity.ok, 'норма'),
      CheckStatus.warning => (ChipSeverity.warning, 'внимание'),
      CheckStatus.notApplicable => (ChipSeverity.notApplicable, 'перегруз'),
      CheckStatus.unknown => (ChipSeverity.ok, '—'),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        // #56: заголовок занимает остаток строки и переносится,
        // иначе на 360px/масштабе 1.3 пара «заголовок + статус» лезет
        // за край (RenderFlex overflow).
        Expanded(
          child: Text('Скорость фильтрации',
              style: Theme.of(context).textTheme.labelLarge),
        ),
        const SizedBox(width: 8),
        // Статус дублируется текстом, не только цветом; на 360px/1.3
        // переносится на вторую строку (#56).
        Flexible(
          child: Text('Скорость: $statusText',
              textAlign: TextAlign.end,
              style: TextStyle(
                  color: _severityColor(severity),
                  fontWeight: FontWeight.w600)),
        ),
      ]),
      const SizedBox(height: 4),
      if (v != null && vAllowed != null) ...[
        _SpeedScale(
            v: v,
            vAllowed: vAllowed,
            severityColor: _severityColor(severity),
            okColor: _okColor,
            errColor: _errColor),
        const SizedBox(height: 2),
        ..._velocityLimitLines(r, vAllowed),
      ] else
        Text('v = ${fmt(v)} м/мин · v_доп = ${fmt(vAllowed)} м/мин',
            style: Theme.of(context).textTheme.bodySmall),
    ]);
  }

  /// Строка «чем ограничено» v_доп (#117, шаг 4): причина + две
  /// несработавшие величины. Единый источник — [velocityLimitExplanation].
  List<Widget> _velocityLimitLines(CalcResult r, double vAllowed) {
    final expl = velocityLimitExplanation(r);
    final style = Theme.of(context).textTheme.bodySmall;
    return [
      Text(
        'допустимая v_доп = ${fmt(vAllowed)} м/мин'
        '${expl != null ? ' — ${expl.reason}' : ''}',
        style: style,
      ),
      if (expl != null && expl.others.isNotEmpty)
        Text(expl.others, style: style),
    ];
  }

  // --- Разбивка сопротивления (#25): все три числа + допуск ---

  Widget _pressureBlock(CalcResult r) {
    final severity = chipSeverity([r.pressureStatus]);
    final statusText = switch (r.pressureStatus) {
      CheckStatus.ok => 'в допуске',
      CheckStatus.warning => 'внимание',
      CheckStatus.notApplicable => 'выше допуска',
      CheckStatus.unknown => '—',
    };
    String row(String label, double? v) =>
        '$label: ${fmt(v, 1)} Па';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Сопротивление чистого картриджа',
          style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 4),
      Text(row('ΔP₀ полотна', r.pressureDropMedia)),
      Text(row('ΔP₀ конструкции', r.pressureDropConstruction)),
      Text(row('ΔP₀ картриджа — итого', r.pressureDropTotal),
          style: const TextStyle(fontWeight: FontWeight.w600)),
      if (widget.dpAllowed != null && r.pressureDropTotal != null)
        Text('чистый картридж на этой скорости — '
            '${fmt(r.pressureDropTotal, 1)} Па из ваших '
            '${fmt(widget.dpAllowed, 0)}'),
      Text('Сопротивление: $statusText',
          style: TextStyle(
              color: _severityColor(severity), fontWeight: FontWeight.w600)),
    ]);
  }

  // --- Чипы статусов (#25) ---

  Widget _chips(CalcResult r) {
    String text(CheckStatus s, String ok, String warn, String na) =>
        switch (s) {
          CheckStatus.ok => ok,
          CheckStatus.warning => warn,
          CheckStatus.notApplicable => na,
          CheckStatus.unknown => '—',
        };
    final chips = <(ChipSeverity, String, String)>[
      (
        chipSeverity([r.velocityStatus]),
        'Скорость',
        text(r.velocityStatus, 'норма', 'внимание', 'перегруз'),
      ),
      (
        pleatSeverity(r.pleatStatus),
        'Гофрировка',
        switch (r.pleatStatus) {
          PleatStatus.ok => 'ОК',
          PleatStatus.warning => 'сомкнуты у сердцевины',
          PleatStatus.unknown => '—',
        },
      ),
      (
        chipSeverity([r.pressureStatus]),
        'Сопротивление',
        text(r.pressureStatus, 'в допуске', 'внимание', 'выше допуска'),
      ),
      (
        applicabilitySeverity(r),
        'Применимость',
        switch (applicabilitySeverity(r)) {
          ChipSeverity.ok => (r.temperatureStatus == CheckStatus.unknown &&
                  r.chemStatus == CheckStatus.unknown &&
                  r.hMaxStatus == CheckStatus.unknown)
              ? '—'
              : 'ОК',
          ChipSeverity.warning => 'внимание',
          ChipSeverity.notApplicable => 'неприменим',
        },
      ),
    ];
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final (severity, label, value) in chips)
        _StatusChip(
          color: _severityColor(severity),
          icon: switch (severity) {
            ChipSeverity.ok => Icons.check_circle_outline,
            ChipSeverity.warning => Icons.warning_amber,
            ChipSeverity.notApplicable => Icons.error_outline,
          },
          text: '$label: $value',
        ),
    ]);
  }

  // --- Детализация (#25): свёрнута, состояние переживает перезапуск ---

  Widget _details(CalcResult r) {
    return ExpansionTile(
      // Пересоздание State после чтения prefs — см. _detailsLoaded (#66).
      key: ValueKey(_detailsLoaded),
      title: const Text('Промежуточные величины'),
      initiallyExpanded: _detailsExpanded,
      onExpansionChanged: _onDetailsChanged,
      children: _detailRows(r),
    );
  }

  /// Промежуточные величины широкой раскладки (#204): те же группы и
  /// строки, что в [_details], всегда раскрыты — свёртки нет.
  Widget _detailsCard(CalcResult r) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text('Промежуточные величины',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            ..._detailRows(r, dense: true),
          ],
        ),
      ),
    );
  }

  /// Строки детализации по группам (#57) — один источник для свёрнутой
  /// (телефон) и раскрытой (широкая раскладка, [dense]) детализации.
  List<Widget> _detailRows(CalcResult r, {bool dense = false}) {
    final (pleatColor, pleatText) = switch (r.pleatStatus) {
      PleatStatus.ok => (_okColor, 'ОК'),
      PleatStatus.warning => (_errColor, 'Складки сомкнуты у сердцевины'),
      PleatStatus.unknown => (null, null),
    };
    final wInLabel = widget.isOval
        ? 'Шаг у сердцевины — минимум на концах большой оси (W_in)'
        : 'Шаг у сердцевины (W_in)';
    // Группировка строк по смысловым блокам (#57): набор строк, подписи,
    // единицы, значения, примечания и цветовые статусы не меняются —
    // только порядок и подзаголовки групп.
    final groups = <(String, List<_Row>)>[
      (
        'Геометрия картриджа',
        [
          _Row('Высота гофры (H)', fmt(r.pleatHeight), 'мм'),
          if (widget.isCone) ...[
            _Row('Образующая конуса (l)', fmt(r.coneSlant), 'мм'),
            _Row('Средний диаметр (D_eff)', fmt(r.dEff), 'мм'),
            _Row('Рабочая образующая (l_раб)', fmt(r.workingLength), 'мм'),
          ] else
            _Row('Рабочая высота полотна (L_раб)', fmt(r.workingLength), 'мм'),
          _Row('Длина одной гофры (L_pleat)', fmt(r.pleatLength), 'мм'),
          _Row('Общая длина гофры (L_total)', fmt(r.totalLength, 3), 'м'),
        ],
      ),
      (
        'Шаг и число гофр',
        [
          _Row('Шаг гофры расчётный (W)', fmt(r.pitchCalc), 'мм'),
          _Row('Число гофр (N)', r.pleatCount?.toString() ?? '—', 'шт',
              note: 'Округлено вниз до целого'),
          _Row('Шаг гофры фактический (W_факт)', fmt(r.pitchFact), 'мм'),
          _Row('β фактический', fmt(r.betaFact), '—'),
          _Row(wInLabel, fmt(r.pitchInner), 'мм',
              valueColor: pleatColor, note: pleatText),
          _Row('Мин. допустимый W_in (2t+g)', fmt(r.pitchInnerMin), 'мм'),
        ],
      ),
      (
        'Площади',
        [
          _Row(
              widget.mode == CalcMode.byArea
                  ? 'Площадь фактическая (A_факт)'
                  : 'Площадь фильтрации (A)',
              fmt(r.area, 3),
              'м²'),
          if (widget.mode == CalcMode.byArea)
            _Row(
                'Отклонение от цели',
                r.areaDeviation == null
                    ? '—'
                    : (r.areaDeviation! * 100).toStringAsFixed(2),
                '%',
                note: 'Всегда ≤ 0 из-за округления N вниз'),
          _Row('Эффективная площадь (A_eff)', fmt(r.areaEff, 3), 'м²'),
          _Row('Требуемая площадь (A_треб)', fmt(r.areaRequired, 3), 'м²',
              note: 'Для подбора переносите в обратный режим'),
        ],
      ),
      (
        'Эксплуатация',
        [
          _Row('Допустимый расход (Q_max)', fmt(r.flowMax, 1), 'м³/ч',
              note: 'Сколько картридж потянет без перегруза'),
          _Row('Масса полотна', fmt(r.mediaMass, 3), 'кг'),
        ],
      ),
    ];
    return [
      for (final (title, rows) in groups) ...[
        _GroupHeader(title, dense: dense),
        for (final row in rows) _ResultRow(row: row, dense: dense),
      ],
    ];
  }
}

/// Подзаголовок смысловой группы в детализации (#57):
/// цвет из темы, без жёстких hex.
class _GroupHeader extends StatelessWidget {
  final String title;

  /// Плотнее по вертикали — широкая раскладка (#204).
  final bool dense;

  const _GroupHeader(this.title, {this.dense = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, dense ? 8 : 12, 16, 2),
      child: Text(
        title,
        style: theme.textTheme.labelLarge
            ?.copyWith(color: theme.colorScheme.primary),
      ),
    );
  }
}

/// Шкала скорости: зелёная зона [0, v_доп], красная выше,
/// маркер текущего v (#25).
class _SpeedScale extends StatelessWidget {
  final double v;
  final double vAllowed;
  final Color severityColor;

  /// Зоны шкалы: зелёная [okColor] (до v_доп) и красная [errColor] (выше).
  /// Раньше тут были жёсткие светлые 2E7D32/C62828 мимо _isDark — в тёмной
  /// теме шкала рисовалась тёмным по тёмному (#135).
  final Color okColor;
  final Color errColor;

  const _SpeedScale(
      {required this.v,
      required this.vAllowed,
      required this.severityColor,
      required this.okColor,
      required this.errColor});

  @override
  Widget build(BuildContext context) {
    final maxV = speedScaleMax(v, vAllowed);
    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;
      final greenW = w * (vAllowed / maxV);
      final markerX = w * (v / maxV);
      return SizedBox(
        height: 18,
        child: Stack(children: [
          Positioned(
            left: 0,
            top: 5,
            height: 8,
            width: greenW,
            child: Container(
              decoration: BoxDecoration(
                color: okColor.withValues(alpha: 0.3),
                borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(4)),
              ),
            ),
          ),
          Positioned(
            left: greenW,
            top: 5,
            height: 8,
            width: w - greenW,
            child: Container(
              decoration: BoxDecoration(
                color: errColor.withValues(alpha: 0.3),
                borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(4)),
              ),
            ),
          ),
          Positioned(
            left: (markerX - 2).clamp(0.0, w - 4),
            top: 0,
            height: 18,
            width: 4,
            child: Container(
              decoration: BoxDecoration(
                color: severityColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ]),
      );
    });
  }
}

class _StatusChip extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String text;

  const _StatusChip(
      {required this.color, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        // #56: длинная подпись («Сопротивление: выше допуска» и т.п.)
        // переносится, а не вылезает за ширину Wrap.
        Flexible(
          child: Text(text,
              style: TextStyle(color: color, fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }
}

class _ResultRow extends StatelessWidget {
  final _Row row;

  /// Плотнее по вертикали — широкая раскладка (#204).
  final bool dense;

  const _ResultRow({required this.row, this.dense = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: dense ? 3 : 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic, children: [
          Expanded(
            child: Text(row.label, style: theme.textTheme.bodyMedium),
          ),
          const SizedBox(width: 12),
          Text(
            row.value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontFeatures: const [],
              color: row.valueColor,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 4),
          Text(row.unit, style: theme.textTheme.bodySmall),
        ]),
        if (row.note != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(row.note!,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.hintColor)),
          ),
      ]),
    );
  }
}
