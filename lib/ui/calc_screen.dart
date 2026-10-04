import 'package:flutter/material.dart';

import '../data/catalog_store.dart';
import '../data/dust.dart';
import '../data/material.dart';
import '../data/param_bus.dart';
import '../data/product_card.dart';
import '../data/size_photo_store.dart';
import 'fields.dart';
import 'mode_screen.dart';

/// Единый экран расчёта (#88): форма фильтра — свойство изделия,
/// выбирается селектором в верхней части экрана, а не вкладкой.
///
/// Все [ModeScreen] живут одновременно в [IndexedStack]: размерные поля
/// и водящее поле тройки β ↔ A ↔ N локальны для формы и не теряются при
/// переключении; условия задачи синхронизируются через [ParamBus]
/// (разделение ключей — там же). Предельная удельная нагрузка берётся
/// из настроек через [velocityCeiling] (#117).
///
/// Селектор — по ширине, не по счёту форм: [SegmentedButton], если все
/// подписи помещаются в доступную ширину без усечения, иначе
/// [DropdownButton]. Решение принимается в [LayoutBuilder]: требуемая
/// ширина считается [TextPainter]-ом по стилю и textScaler самого
/// контрола. Новая форма = новый [ModeDef] в [modes], правок этого
/// файла не требуется.
class CalcScreen extends StatefulWidget {
  /// Формы, доступные на экране; в проде — kModes. Тесты могут
  /// инжектить дополнительный ModeDef («третья форма»), не трогая прод.
  final List<ModeDef> modes;

  final ParamBus bus;

  /// Предельная удельная нагрузка (настройки, #117): геттер, чтобы
  /// перерасчёт брал актуальное значение.
  final double Function() velocityCeiling;

  /// «База» карточек продукта (#80); null — секция карточки скрыта.
  final CatalogStore<ProductCard>? cards;

  /// Справочник материалов (#22); null — выбор материала скрыт.
  final CatalogStore<FilterMaterial>? materials;

  /// Справочник пыли (#23); null — выбор типа пыли скрыт.
  final CatalogStore<DustType>? dust;

  /// Файловое хранилище фото типоразмеров (#61); null — лента фото скрыта.
  final SizePhotoStore? sizePhotos;

  /// Выбранная форма изменилась (селектор или карточка из «Базы») —
  /// для заголовка AppBar в main.dart.
  final ValueChanged<int>? onShapeChanged;

  /// Часы отчёта (#188), передаются экранам форм; null — системные.
  final DateTime Function()? reportClock;

  /// Широкая раскладка (#204): селектор формы — в шапке экрана формы,
  /// экраны форм — в три колонки. Решает главный экран по ширине окна.
  final bool wide;

  const CalcScreen({
    super.key,
    required this.modes,
    required this.bus,
    required this.velocityCeiling,
    this.cards,
    this.materials,
    this.dust,
    this.sizePhotos,
    this.onShapeChanged,
    this.reportClock,
    this.wide = false,
  });

  @override
  State<CalcScreen> createState() => CalcScreenState();
}

class CalcScreenState extends State<CalcScreen> {
  int _index = 0;

  /// Значения, подставленные из карточки «Базы»: modeIndex → значения.
  final Map<int, Map<String, double>> _pendingValues = {};

  /// Имена карточек, подставленных из базы (#80).
  final Map<int, String> _pendingCardNames = {};

  /// Счётчик для принудительного пересоздания экрана формы.
  final Map<int, int> _resetCounter = {};

  /// Индекс выбранной формы (для заголовка AppBar в main.dart).
  int get selectedIndex => _index;

  /// Открытие карточки из «Базы» (#80): выбранная форма переключается
  /// на форму карточки, локальные поля режима и C на момент сохранения
  /// подставляются через пересоздание экрана формы.
  void openFromCard(
      int modeIndex, Map<String, double> values, String cardName) {
    setState(() {
      _pendingValues[modeIndex] = values;
      _pendingCardNames[modeIndex] = cardName;
      _resetCounter[modeIndex] = (_resetCounter[modeIndex] ?? 0) + 1;
      _index = modeIndex;
    });
    widget.onShapeChanged?.call(modeIndex);
  }

  void _select(int i) {
    setState(() => _index = i);
    widget.onShapeChanged?.call(i);
  }

  /// Поместятся ли все подписи в сегменты без усечения: ширина считается
  /// [TextPainter]-ом по стилю и textScaler, которые реально применит
  /// [SegmentedButton] (defaultStyleOf), плюс паддинг сегмента из того же
  /// стиля. Никаких констант порога — критерий только измеренная ширина.
  bool _fitsSegmented(BuildContext context, double maxWidth) {
    if (maxWidth.isInfinite) return true;
    return _segmentedWidth(context) <= maxWidth;
  }

  /// Ширина селектора-[SegmentedButton] по измеренным подписям (см.
  /// [_fitsSegmented]); широкая раскладка резервирует её в шапке (#204).
  double _segmentedWidth(BuildContext context) {
    // Стиль контрола: тема приложения, поверх — M3-умолчания
    // SegmentedButton (labelLarge, паддинг сегмента horizontal 12;
    // иконка выбора отключена — showSelectedIcon: false).
    final themeStyle = Theme.of(context).segmentedButtonTheme.style;
    const states = <WidgetState>{};
    final textStyle = themeStyle?.textStyle?.resolve(states) ??
        Theme.of(context).textTheme.labelLarge!;
    final padding = themeStyle?.padding?.resolve(states) ??
        const EdgeInsets.symmetric(horizontal: 12);
    final scaler = MediaQuery.textScalerOf(context);
    var required = 0.0;
    for (final m in widget.modes) {
      final tp = TextPainter(
        text: TextSpan(text: m.shortTitle, style: textStyle),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout();
      required += tp.width + padding.horizontal;
    }
    return required;
  }

  Widget _buildSelector(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (_fitsSegmented(context, constraints.maxWidth)) {
          return SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              for (var i = 0; i < widget.modes.length; i++)
                ButtonSegment<int>(
                    value: i, label: Text(widget.modes[i].shortTitle)),
            ],
            selected: {_index},
            onSelectionChanged: (s) => _select(s.first),
          );
        }
        return DropdownButton<int>(
          value: _index,
          items: [
            for (var i = 0; i < widget.modes.length; i++)
              DropdownMenuItem<int>(
                  value: i, child: Text(widget.modes[i].shortTitle)),
          ],
          onChanged: (i) {
            if (i != null) _select(i);
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = widget.wide;
    // Широкая раскладка (#204): селектор — в шапке экрана формы, на его
    // месте пусто. Expanded со стопкой форм остаётся вторым ребёнком —
    // смена раскладки не пересоздаёт экраны форм (поля, водящее, фото).
    final selector = wide ? _buildSelector(context) : null;
    // Запас на рамки сегментов и округление.
    final selectorWidth = wide ? _segmentedWidth(context) + 16 : 0.0;
    return Column(
      children: [
        if (wide)
          const SizedBox.shrink()
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: _buildSelector(context),
            ),
          ),
        Expanded(
          child: IndexedStack(
            index: _index,
            children: [
              for (var i = 0; i < widget.modes.length; i++)
                // Ключ привязан к экземпляру ModeDef, а не к позиции:
                // иначе при смене списка modes состояние экрана
                // (контроллеры полей) унаследовалось бы чужой форме.
                ModeScreen(
                  key: ValueKey(
                      'mode_${identityHashCode(widget.modes[i])}-${_resetCounter[i] ?? 0}'),
                  mode: widget.modes[i],
                  bus: widget.bus,
                  initialValues: _pendingValues.remove(i),
                  initialCardName: _pendingCardNames.remove(i),
                  velocityCeiling: widget.velocityCeiling,
                  cards: widget.cards,
                  materials: widget.materials,
                  dust: widget.dust,
                  sizePhotos: widget.sizePhotos,
                  reportClock: widget.reportClock,
                  wide: wide,
                  shapeSelector: selector,
                  shapeSelectorWidth: selectorWidth,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
