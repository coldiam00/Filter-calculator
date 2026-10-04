import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../data/card_exchange.dart';
import '../data/catalog_store.dart';
import '../data/device_name.dart';
import '../data/dust.dart';
import '../data/material.dart';
import '../data/param_bus.dart';
import '../data/product_card.dart';
import '../data/size_photo_store.dart';
import '../engine/calculator.dart';
import '../share/export_file_name.dart';
import '../share/file_delivery.dart';
import '../share/report.dart';
import '../theme.dart';
import 'cartridge_diagram.dart';
import 'fields.dart';
import 'results_view.dart';
import 'size_photo_viewer.dart';
import 'wide_layout.dart';

/// Тип пыли карточки на экране (#164). «Ручной ввод» в карточке без
/// нормы — метка «тип не выбран» (запасная норма), null; у карточки с
/// нормой имя берётся буквально: это может быть запись справочника.
String? cardDustTypeName(ProductCard c) =>
    c.dustNorm == null && c.dustType == 'Ручной ввод' ? null : c.dustType;

/// Условия открываемой из «Базы» карточки — в шину (main.dart): числа
/// пакетом ([ParamBus.updateAll] очищает шину), затем материал, режим,
/// среда и тип пыли. Карточка без выбранного типа тип не отправляет:
/// «Ручной ввод» у неё — метка, а в справочнике это имя настоящей
/// записи (1.0), и первое же событие шины переключило бы на неё
/// карточку с запасной нормой (#164). Так же поступает открытие
/// карточки внутри экрана.
void publishCardToBus(ParamBus bus, ProductCard c, Object source) {
  bus.updateAll(cardValuesForOpen(c), source);
  bus.update('material', c.material.name, source);
  bus.update('workMode', c.workMode, source);
  bus.update('aggressive', c.aggressive, source);
  final dust = cardDustTypeName(c);
  if (dust != null) bus.update('dustType', dust, source);
}

/// Экран одного режима расчёта: сворачиваемые секции полей + живой
/// результат (UI ввода 2.0, #28). Широкая раскладка (#204, [wide]) —
/// шапка и три колонки из тех же полей, контроллеров и виджетов.
class ModeScreen extends StatefulWidget {
  final ModeDef mode;
  final ParamBus bus;
  final Map<String, double>? initialValues;

  /// Имя карточки из открытой записи «Базы» (#80).
  final String? initialCardName;

  /// Предельная удельная нагрузка из настроек (#117) — геттер, чтобы
  /// перерасчёт брал актуальное значение. null → умолчание ядра.
  final double Function()? velocityCeiling;

  /// «База» карточек продукта (#80); null — секция карточки скрыта.
  final CatalogStore<ProductCard>? cards;

  /// Справочник материалов (#22); null — выбор материала скрыт.
  final CatalogStore<FilterMaterial>? materials;

  /// Справочник пыли (#23); null — выбор типа пыли скрыт.
  final CatalogStore<DustType>? dust;

  /// Файловое хранилище фото типоразмеров (#61); null — лента фото скрыта.
  final SizePhotoStore? sizePhotos;

  /// Часы отчёта (#188): дата и время построения сводки и PDF. null —
  /// системные; тесты подставляют фиксированное время.
  final DateTime Function()? reportClock;

  /// Широкая раскладка (#204): шапка одной строкой и три колонки без
  /// свёрток. false — телефонная раскладка, как была.
  final bool wide;

  /// Селектор формы для шапки широкой раскладки (#204) — его строит
  /// CalcScreen; на телефоне селектор над экраном формы, здесь не нужен.
  final Widget? shapeSelector;

  /// Ширина [shapeSelector], измеренная CalcScreen, — для решения, хватит
  /// ли шапке места под подписи кнопок (#204).
  final double shapeSelectorWidth;

  const ModeScreen({
    super.key,
    required this.mode,
    required this.bus,
    this.initialValues,
    this.initialCardName,
    this.velocityCeiling,
    this.cards,
    this.materials,
    this.dust,
    this.sizePhotos,
    this.reportClock,
    this.wide = false,
    this.shapeSelector,
    this.shapeSelectorWidth = 0,
  });

  @override
  State<ModeScreen> createState() => _ModeScreenState();
}

class _ModeScreenState extends State<ModeScreen>
    with AutomaticKeepAliveClientMixin {
  final _controllers = <String, TextEditingController>{};
  final _focusNodes = <String, FocusNode>{};

  /// null — обязательные поля не заполнены, расчёт не выполняется.
  CalcResult? _result;

  /// Флаг: текст контроллера меняется из шины, не писать обратно.
  bool _applyingFromBus = false;

  /// Водящее поле тройки гофрировки (#63): последнее
  /// отредактированное ПОЛЬЗОВАТЕЛЕМ из β/A/N. При открытии экрана
  /// и «Новом расчёте» — β (либо водящее открытой карточки).
  String _drivingKey = 'beta';

  /// Каноническое N (#63, правило «нет дрейфа» А): хранится
  /// состоянием и не выводится заново из текста, который экран
  /// сам записал в поля β/A.
  int? _canonicalN;

  /// Текст, который экран сам записал в связанные поля тройки (#63).
  /// Совпадение текста поля с записанным → N берётся из состояния.
  final Map<String, String> _derivedText = {};

  /// Флаг: контроллер меняется автоподстановкой — не считать правкой
  /// пользователя (водящее поле не переключается, в шину не пишем).
  bool _applyingDerived = false;

  /// Последний видимый слушателем текст каждого поля (#63): смена
  /// выделения/курсора без изменения текста — НЕ правка (не переключает
  /// водящее поле и не запускает пересчёт).
  final Map<String, String> _lastText = {};

  /// Счётчики автоподстановки по полям тройки (#63): смена значения —
  /// триггер однократной подсветки поля (600 мс, secondaryContainer).
  final Map<String, int> _highlightTokens = {};

  /// Выбранная карточка (#80); ручная правка → «(изменён)».
  String? _selectedCardName;

  /// Черновик фото (#80): добавлены, но карточка ещё не сохранена.
  /// «Сохранить» закрепляет файлы за карточкой; «Новый расчёт» без
  /// сохранения удаляет файлы-сироты.
  List<String> _draftPhotos = [];

  /// Условия задачи (#28) — синхронизируются через шину.
  WorkMode _workMode = WorkMode.pulse;
  String? _dustTypeName;

  /// Норма по пыли открытой карточки с меткой (#164): расчёт и отчёт
  /// идут по ней, правка справочника их не меняет. null — нет открытой
  /// карточки или у неё нормы нет (прежний формат, запасная норма):
  /// тогда норма живая, из справочника по [_dustTypeName].
  DustNormSnapshot? _cardDustNorm;
  String? _materialName;
  MaterialSnapshot? _materialSnapshot;
  bool _materialIsDemo = false;
  bool _aggressive = false;

  /// Толщина, последний раз подставленная из материала (выбор или
  /// правка справочника). Расхождение поля с ней — ручная правка.
  double? _materialTApplied;

  /// Ключ поля в фокусе — размер на схеме подсвечивается (#30).
  String? _focusedKey;

  /// Идёт добавление фото типоразмера (#77) — на ленте индикатор.
  bool _addingPhoto = false;

  /// Прогресс пакетного добавления (#79): «добавлено N из M».
  int _photoAddDone = 0;
  int _photoAddTotal = 0;

  /// Константа C из открытой карточки (#80): расчёт воспроизводится
  /// с C на момент сохранения, а не с текущей настройкой из #26.
  double? _constructionCOverride;

  /// Состояние свёртки секций (по умолчанию: геометрия развёрнута).
  final Map<String, bool> _expanded = {
    'card': false,
    'geometry': true,
    'pleat': false,
    'material': false,
    'conditions': false,
  };

  /// Прокрутка колонок широкой раскладки (#204): у каждой своя.
  final _wideScroll = [
    ScrollController(),
    ScrollController(),
    ScrollController(),
  ];

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _constructionCOverride = widget.initialValues?['constructionC'];
    _selectedCardName = widget.initialCardName;
    // Водящее поле открытой карточки (#63): восстанавливается из entry.
    if (widget.initialCardName != null) {
      _drivingKey = switch (
          widget.cards?.find(widget.initialCardName!)?.entryEnum) {
        CardEntry.area => 'targetArea',
        CardEntry.count => 'pleatCount',
        CardEntry.density => 'pleatDensity',
        _ => 'beta',
      };
    }
    for (final f in [...widget.mode.fields, kDpAllowedField]) {
      // Приоритет: значение из карточки > общая шина > дефолт.
      // Необязательное поле (pOutMeasured) без дефолта: пусто легально.
      final initial = kOptionalFieldKeys.contains(f.key)
          ? (widget.initialValues?[f.key] ?? widget.bus.getNum(f.key))
          : (widget.initialValues?[f.key] ??
              widget.bus.getNum(f.key) ??
              f.defaultValue);
      _controllers[f.key] =
          TextEditingController(text: initial == null ? '' : _toText(initial))
            ..addListener(() => _onFieldChanged(f.key));
    }
    // Температура газа — единственное необязательное поле: пусто легально.
    final gt = widget.initialValues?['gasTemperature'] ??
        widget.bus.getNum('gasTemperature');
    _controllers['gasTemperature'] =
        TextEditingController(text: gt == null ? '' : _toText(gt))
          ..addListener(() => _onFieldChanged('gasTemperature'));

    for (final key in _controllers.keys) {
      _focusNodes[key] = FocusNode()
        ..addListener(() {
          if (_focusNodes[key]!.hasFocus) _focusedKey = key;
          _onFocusChanged();
        });
    }
    for (final e in _controllers.entries) {
      _lastText[e.key] = e.value.text;
    }

    // Условия из шины (могли быть заданы на другой вкладке).
    _workMode = widget.bus.get('workMode') as WorkMode? ?? WorkMode.pulse;
    _dustTypeName = widget.bus.get('dustType') as String?;
    _materialName = widget.bus.get('material') as String?;
    _aggressive = widget.bus.get('aggressive') as bool? ?? false;
    final m = _selectedMaterial;
    _setMaterialSnapshot(m?.snapshot());
    if (m != null) _materialTApplied = m.t;

    final card = _selectedCard;
    if (card != null) {
      _materialName = card.material.name;
      _setMaterialSnapshot(card.material);
      _materialTApplied = card.material.t;
      _workMode = card.workMode;
      _dustTypeName = cardDustTypeName(card);
      _cardDustNorm = card.dustNorm;
      _aggressive = card.aggressive;
      _constructionCOverride = card.constructionC;
    }

    widget.bus.addListener(_onBusChanged);
    widget.cards?.addListener(_onCatalogChanged);
    widget.materials?.addListener(_onCatalogChanged);
    widget.dust?.addListener(_onCatalogChanged);
    _recalc();
  }

  @override
  void dispose() {
    widget.bus.removeListener(_onBusChanged);
    widget.cards?.removeListener(_onCatalogChanged);
    widget.materials?.removeListener(_onCatalogChanged);
    widget.dust?.removeListener(_onCatalogChanged);
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final n in _focusNodes.values) {
      n.dispose();
    }
    for (final c in _wideScroll) {
      c.dispose();
    }
    super.dispose();
  }

  void _onCatalogChanged() {
    // Открытая карточка владеет снимком, даже если её удалили из базы.
    if (_selectedCardName != null) {
      // Норма пыли карточки — своя (#164); у карточки без нормы она
      // живая, по имени типа, как раньше.
      _recalc();
      return;
    }
    // Правка материала в справочнике обновляет подстановку толщины,
    // если пользователь её не правил вручную.
    final m = _selectedMaterial;
    _setMaterialSnapshot(m?.snapshot());
    if (m != null &&
        _materialTApplied != null &&
        _values['thickness'] == _materialTApplied &&
        m.t != _materialTApplied) {
      // Каждый обычный экран получит уведомление справочника сам.
      // Автоподстановку нельзя отправлять в шину: там открыты карточки.
      _applyingFromBus = true;
      try {
        _controllers['thickness']?.text = _toText(m.t);
      } finally {
        _applyingFromBus = false;
      }
    }
    if (m != null) _materialTApplied = m.t;
    _recalc();
  }

  void _onFocusChanged() => setState(() {});

  bool get _anyFieldFocused =>
      _focusNodes.values.any((n) => n.hasFocus);

  /// Тап по размеру на схеме → скролл к полю и фокус (#30).
  void _focusField(String key) {
    final node = _focusNodes[key];
    if (node == null) return; // расчётная величина — поля нет
    final ctx = node.context;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx,
          duration: const Duration(milliseconds: 250),
          alignment: 0.3);
    }
    node.requestFocus();
  }

  static String _toText(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  /// Подпись пункта списка материалов (#115): группа, плотность,
  /// класс очистки. Собирается из непустых кусков — без висящих
  /// разделителей. «Пусто» — по правилу модели (#120,
  /// [FilterMaterial.isBlank]): прочерк ставит Excel-импортёр,
  /// карточка из .fcards или ручной ввод может дать пустую строку.
  /// Плотность есть всегда (required в конструкторе и в импорте).
  static String _materialSubtitle(FilterMaterial item) {
    return [
      if (item.hasGroup) item.group.trim(),
      'ρ = ${_toText(item.density)} г/м²',
      if (item.hasCleanClass) 'класс ${item.cleanClass.trim()}',
    ].join(' · ');
  }

  void _onFieldChanged(String key) {
    final text = _controllers[key]!.text;
    if (_applyingFromBus || _applyingDerived) {
      _lastText[key] = text; // программная запись — просто запомнить
      return;
    }
    // Смена выделения/курсора без изменения текста — не правка (#63):
    // водящее поле не переключается, пересчёт не запускается.
    if (_lastText[key] == text) return;
    _lastText[key] = text;
    final v = double.tryParse(text.replaceAll(',', '.'));
    if (v != null) widget.bus.update(key, v, this);
    if (kPleatGroupKeys.contains(key)) {
      // Водящее — последнее отредактированное пользователем поле
      // четвёрки (#63 → #94); автоподстановка сюда не доходит
      // (_applyingDerived).
      _drivingKey = key;
    } else {
      // Геометрия/условия изменились — каноническое N и записанные
      // тексты относятся к прежнему расчёту и сбрасываются (#63).
      _derivedText.clear();
      _canonicalN = null;
    }
    _recalc();
  }

  /// Подхват условий, изменённых в других вкладках, или из истории.
  void _onBusChanged() {
    if (widget.bus.lastSource == this) return;
    // Условия (крышки, k_eff, зазор…) меняют расчёт — каноническое N
    // и записанные тексты тройки устарели (#63).
    _derivedText.clear();
    _canonicalN = null;
    _applyingFromBus = true;
    try {
      for (final e in _controllers.entries) {
        final v = widget.bus.getNum(e.key);
        if (v == null) continue;
        final current = double.tryParse(e.value.text.replaceAll(',', '.'));
        if (current != v) {
          e.value.text = _toText(v);
        }
      }
      final wm = widget.bus.get('workMode') as WorkMode?;
      if (wm != null) _workMode = wm;
      final dust = widget.bus.get('dustType') as String?;
      if (dust != null && dust != _dustTypeName) _setDustType(dust);
      final agg = widget.bus.get('aggressive') as bool?;
      if (agg != null) _aggressive = agg;
      final mat = widget.bus.get('material') as String?;
      if (mat != null && mat != _materialName) {
        _materialName = mat;
        final m = _selectedMaterial;
        _setMaterialSnapshot(m?.snapshot());
        if (m != null) {
          _materialTApplied = m.t;
          final c = _controllers['thickness'];
          if (c != null) c.text = _toText(m.t);
        }
      }
    } finally {
      _applyingFromBus = false;
    }
    _recalc();
  }

  Map<String, double> get _values {
    final map = <String, double>{};
    for (final e in _controllers.entries) {
      final v = double.tryParse(e.value.text.replaceAll(',', '.'));
      if (v != null) map[e.key] = v;
    }
    return map;
  }

  /// Материал, выбранный в справочнике (null — не выбран, удалён или
  /// скрыт).
  FilterMaterial? get _selectedMaterial => _catalogMaterial(_materialName);

  /// Запись справочника материалов по имени среди ВИДИМЫХ записей — тех
  /// же, из которых строится список (#173, как _catalogDust в #171).
  /// Скрытая заводская для экрана — «нет в справочнике»: без карточки
  /// она снята с выбора, как удалённая; у открытой карточки — «нет в
  /// справочнике, расчёт по данным карточки». Одно правило для выбора,
  /// списка, уведомления карточки и признака демо-материала.
  FilterMaterial? _catalogMaterial(String? name) {
    final materials = widget.materials;
    if (name == null || materials == null || materials.isHidden(name)) {
      return null;
    }
    return materials.find(name);
  }

  /// Запись справочника пыли по имени типа (null — нет справочника,
  /// тип не выбран или не найден). Ищет среди ВИДИМЫХ записей: скрытая
  /// заводская для экрана — «нет в справочнике» (#171). Одно правило для
  /// нормы, значения списка и предупреждения.
  DustType? _catalogDust(String? name) =>
      widget.dust == null ? null : findDustType(widget.dust!.items, name);

  /// Норма по пыли, которой считает экран, с меткой (#164): записанная
  /// в открытой карточке, иначе — из справочника по имени типа. Число
  /// и метка берутся отсюда вместе (#89). null — запасная норма.
  DustNormSnapshot? get _dustNorm =>
      _cardDustNorm ?? _catalogDust(_dustTypeName)?.normSnapshot();

  /// Смена типа пыли (выбор в списке, шина). У открытой карточки норма
  /// нового типа берётся из справочника в момент выбора — как выбор
  /// материала; без карточки норма живая.
  void _setDustType(String? name) {
    _dustTypeName = name;
    _cardDustNorm = _selectedCardName == null
        ? null
        : _catalogDust(name)?.normSnapshot();
  }

  /// Происхождение фиксируется вместе со снимком, а не по живому имени.
  /// Справочник определяет пример при точном совпадении снимка; только
  /// без записи в нём распознаём запасной заводской М704.
  void _setMaterialSnapshot(MaterialSnapshot? snapshot) {
    _materialSnapshot = snapshot;
    final catalog = _catalogMaterial(snapshot?.name);
    _materialIsDemo = snapshot != null &&
        (catalog == null
            ? snapshot == kFactoryM704Snapshot
            : widget.materials?.isExample(snapshot.name) == true &&
                catalog.snapshot() == snapshot);
  }

  /// Маркер «(изменён)»: толщина расходится с карточкой материала.
  bool get _materialModified {
    return _materialTApplied != null &&
        _values['thickness'] != _materialTApplied;
  }

  /// Ключи обязательных полей без значения + ошибка диапазона ΔP₀.
  /// Из тройки гофрировки обязательно только водящее (#63).
  List<String> get _missing =>
      missingRequiredInputs(widget.mode, _values, driving: _drivingKey);

  String? get _dpError {
    final v = _values['dpAllowed'];
    return v == null ? null : dpAllowedError(v);
  }

  bool get _blocked => _missing.isNotEmpty || _dpError != null;

  /// Режим ввода по водящему полю (#63) — для результатов и отчёта.
  CalcMode get _drivingMode => switch (_drivingKey) {
        'targetArea' => CalcMode.byArea,
        'pleatCount' => CalcMode.byN,
        'pleatDensity' => CalcMode.byDensity,
        _ => CalcMode.byBeta,
      };

  /// Сборка входов ядра с текущими условиями задачи.
  CalcInputs _buildInputs(Map<String, double> values, String driving) =>
      widget.mode.buildInputs(
        values,
        driving: driving,
        constructionC: _constructionCOverride,
        velocityCeiling: widget.velocityCeiling?.call(),
        material: _materialSnapshot,
        workMode: _workMode,
        // Норма по пыли — только в импульсном режиме; в статическом null.
        // Запасная норма — как раньше: явно при справочнике, null без него.
        dustNorm: effectiveDustNorm(
            _workMode,
            _dustNorm?.vNorm ??
                (widget.dust == null ? null : kDustNormFallback)),
        aggressive: _aggressive,
      );

  /// Прогон ядра в режиме byN с заданным N (#63): экран не считает
  /// ни периметр, ни площадь, ни шаг — только вызывает движок.
  CalcResult _runByN(int n) => FilterCalculator.calculate(
      _buildInputs({..._values, 'pleatCount': n.toDouble()}, 'pleatCount'));

  /// Расчёт с правилом «нет дрейфа» (#63, читать промт B4 целиком).
  ///
  /// Порядок пересчёта всегда через целое N: водящее поле → N →
  /// (β_факт, A_факт). Никаких формул геометрии в UI-слое.
  CalcResult _calculateUnified() {
    final drive = _drivingKey;
    // Правило A: текст водящего поля совпадает с тем, что экран
    // записал туда сам → N берётся из состояния, а не выводится
    // заново (повторный ввод показанного текста не дрейфует).
    if (drive != 'pleatCount' &&
        _canonicalN != null &&
        _derivedText[drive] == _controllers[drive]!.text) {
      return _runByN(_canonicalN!);
    }
    if (drive == 'pleatCount' || drive == 'pleatDensity') {
      // #94: для плотности механика «канонического N» не нужна —
      // плотность_факт(N) попадает в центр интервала round, обратный
      // ход возвращает ровно N (устойчивость — тестом).
      return FilterCalculator.calculate(_buildInputs(_values, drive));
    }
    // Вывод N из пользовательского β/A: N₀ от движка + проверка
    // соседней ступени N₀+1 с допуском 1e-9 (правило B).
    final direct =
        FilterCalculator.calculate(_buildInputs(_values, drive));
    final userValue = _values[drive];
    if (userValue == null) return direct;
    final n = derivePleatCount(
      direct: direct,
      runByN: _runByN,
      drivingKey: drive,
      userValue: userValue,
    );
    if (n == null) return direct; // ошибки движка — показываем как есть
    if (n == direct.pleatCount) return direct;
    // Ступень N₀+1 подтверждена допуском — результат из byN.
    return _runByN(n);
  }

  /// Автоподстановка связанных полей четвёрки (#63 → #94): три
  /// неводящих поля перезаписываются расчётными значениями и однократно
  /// подсвечиваются. Поле в фокусе не перезаписывается никогда.
  /// Значения форматируются так, чтобы проходить строгий форматтер:
  /// β — до 3 знаков, A — до 3 знаков, N — целое, плотность — до 3.
  void _syncDerivedFields() {
    final r = _result;
    if (r == null || r.errors.isNotEmpty) return;
    final drive = _drivingKey;
    final targets = <String, String>{
      if (drive != 'beta' && r.betaFact != null)
        'beta': _fmtTrio(r.betaFact!),
      if (drive != 'targetArea' && r.area != null)
        'targetArea': _fmtTrio(r.area!),
      if (drive != 'pleatCount' && r.pleatCount != null)
        'pleatCount': '${r.pleatCount}',
      if (drive != 'pleatDensity' && r.pleatDensityFact != null)
        'pleatDensity': _fmtTrio(r.pleatDensityFact!),
    };
    _canonicalN = r.pleatCount;
    _applyingDerived = true;
    try {
      for (final e in targets.entries) {
        final ctrl = _controllers[e.key]!;
        if (_focusNodes[e.key]!.hasFocus) {
          continue; // поле в фокусе не перезаписывается
        }
        if (ctrl.text != e.value) {
          ctrl.text = e.value;
          _highlightTokens[e.key] = (_highlightTokens[e.key] ?? 0) + 1;
          _derivedText[e.key] = e.value;
        }
      }
    } finally {
      _applyingDerived = false;
    }
  }

  /// Форматирование связанных полей: до 3 знаков после запятой,
  /// без хвостовых нулей — результат проходит
  /// [StrictDecimalInputFormatter] при следующей правке (#63).
  static String _fmtTrio(double v) {
    var s = v.toStringAsFixed(3);
    if (s.contains('.')) {
      s = s.replaceAll(RegExp(r'0+$'), '');
      if (s.endsWith('.')) s = s.substring(0, s.length - 1);
    }
    return s;
  }

  void _recalc() {
    setState(() {
      if (_blocked) {
        _result = null; // обязательные поля не заполнены — расчёта нет
        return;
      }
      _result = _calculateUnified();
      _syncDerivedFields();
    });
  }

  /// «Сохранить» (#80): диалог (имя обязательно + комментарий
  /// опционально) → новая карточка в «Базе». Черновые фото
  /// закрепляются за карточкой.
  Future<void> _save() async {
    final store = widget.cards;
    if (store == null) return;
    final result = await showDialog<({String name, String comment})>(
      context: context,
      builder: (ctx) => const _SaveCardDialog(),
    );
    if (result == null) return; // отмена

    final name = result.name.trim();
    if (store.nameExists(normalizeEntryName(name))) {
      if (mounted) _showCardError('Карточка с таким именем уже есть');
      return; // дубль имени блокирует сохранение
    }

    // Снимок условий на момент сохранения (#29 → #80): карточка
    // воспроизводится независимо от последующих правок справочников
    // и настроек.
    // #193: дата изменения ставится при создании — та же, что создания.
    final now = DateTime.now();
    final card = _cardFromValues(
      name,
      comment: result.comment.isEmpty ? null : result.comment,
      photos: _draftPhotos,
      createdAt: now,
      updatedAt: now,
    );
    // #108: отказ записи (нет места/прав) не проглатываем — понятное
    // сообщение; прежний рабочий файл при этом цел (атомарная запись).
    try {
      await store.add(card);
    } catch (e) {
      if (mounted) _showCardError('Не удалось сохранить карточку: $e');
      return;
    }
    // #104: экран мог быть пересоздан (openFromCard) во время записи —
    // setState на dispose-нутом State бросает.
    if (!mounted) return;
    setState(() {
      _selectedCardName = card.name;
      // Карточка открыта — дальше считает записанной нормой (#164).
      _cardDustNorm = card.dustNorm;
      _draftPhotos = []; // черновик закреплён за карточкой
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Карточка «${card.name}» сохранена в базу'),
            duration: const Duration(seconds: 2)),
      );
    }
  }

  Future<void> _share() async {
    final result = _result;
    if (result == null) return; // расчёт не выполнен — делиться нечем
    // #96: фото ленты (карточка + черновик, в её порядке) резолвятся
    // в файлы здесь — ReportBuilder получает List<File>, а не имена
    // и не SizePhotoStore.
    final photoStore = widget.sizePhotos;
    final photoFiles = <File>[
      if (photoStore != null)
        for (final name in _allPhotos) await photoStore.fileFor(name),
    ];
    if (!mounted) return; // await резолва фото — async gap
    final report = ReportBuilder(
      mode: widget.mode,
      calcMode: _drivingMode,
      values: _values,
      result: result,
      material: _materialSnapshot,
      demoMaterial: _materialIsDemo,
      thicknessManual: _materialModified,
      // Метка нормы — оттуда же, откуда _buildInputs берёт саму норму:
      // из карточки или из справочника (#89, #164).
      dustNormProvenance: _dustNorm?.provenance,
      dustTypeName: _dustTypeName,
      workMode: _workMode,
      dpAllowed: _values['dpAllowed'],
      gasTemperature: _values['gasTemperature'],
      aggressive: _aggressive,
      sizeName: _selectedCard?.name,
      constructionC: _constructionCOverride,
      photos: photoFiles,
      now: widget.reportClock ?? DateTime.now,
    );
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.text_snippet_outlined),
            title: const Text('Текстовая сводка'),
            // #189: на Windows сводка уходит в буфер обмена.
            subtitle: currentFileDeliveryMode == FileDeliveryMode.save
                ? const Text('Скопировать в буфер обмена')
                : null,
            onTap: () => Navigator.pop(ctx, 'text'),
          ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: const Text('PDF-отчёт'),
            subtitle: currentFileDeliveryMode == FileDeliveryMode.save
                ? const Text('Сохранить как…')
                : null,
            onTap: () => Navigator.pop(ctx, 'pdf'),
          ),
        ]),
      ),
    );
    if (choice == null) return;
    // #104: шаринг и запись временного PDF могут отказать (нет места,
    // сбой плагина) — понятное сообщение вместо непойманной ошибки.
    try {
      final delivery = choice == 'text'
          ? await report.shareText()
          : await report.sharePdf();
      if (mounted) showFileDeliveryResult(context, delivery);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Не удалось отправить отчёт: $e')));
      }
    }
  }

  // --- Карточки «Базы» (#80) ---

  /// Карточки формы текущего режима (конусные не показываются
  /// на цилиндрических вкладках и наоборот). Источник истины —
  /// ProductCard.shape (#63); карточка неизвестной формы (null)
  /// не показывается ни на одной вкладке, но остаётся в «Базе».
  List<ProductCard> get _shapeCards => widget.cards == null
      ? const []
      : widget.cards!.items
          .where((c) => c.shapeEnum == widget.mode.shape)
          .toList();

  /// Выбранная карточка этой формы; null — не выбрана / удалена из
  /// базы / не принадлежит форме режима.
  ProductCard? get _selectedCard {
    final name = _selectedCardName;
    if (name == null) return null;
    final c = widget.cards?.find(name);
    if (c == null || c.shapeEnum != widget.mode.shape) return null;
    return c;
  }

  /// Маркер «(изменён)»: текущие значения расходятся с выбранной
  /// карточкой по геометрии, условиям и ВОДЯЩЕМУ полю карточки (#63);
  /// производные ключи тройки (неводящие β/A/N) из сравнения
  /// исключаются. Правка не блокируется — только подпись.
  bool get _selectedCardModified {
    final c = _selectedCard;
    if (c == null) return false;
    final drivingKey = switch (c.entryEnum) {
      CardEntry.area => 'targetArea',
      CardEntry.count => 'pleatCount',
      CardEntry.density => 'pleatDensity',
      CardEntry.beta => 'beta',
    };
    for (final e in c.values.entries) {
      if (kPleatGroupKeys.contains(e.key) && e.key != drivingKey) continue;
      if (_values[e.key] != e.value) return true;
    }
    return false;
  }

  /// Открыть карточку: расчёт восстанавливается целиком (#80) —
  /// значения в поля, условия в состояние экрана и шину. Водящее
  /// поле — из entry карточки (#63); β, A и N подставляются
  /// согласованно (через N) на следующем пересчёте.
  void _applyCard(ProductCard c) {
    final open = cardValuesForOpen(c);
    _drivingKey = switch (c.entryEnum) {
      CardEntry.area => 'targetArea',
      CardEntry.count => 'pleatCount',
      CardEntry.density => 'pleatDensity',
      CardEntry.beta => 'beta',
    };
    // Каноническое N и записанные тексты относятся к прежнему
    // расчёту — сброс, водящее выводится из значений карточки (#63).
    _derivedText.clear();
    _canonicalN = null;
    _applyingFromBus = true;
    try {
      for (final e in open.entries) {
        final ctrl = _controllers[e.key];
        if (ctrl != null) ctrl.text = _toText(e.value);
      }
      _workMode = c.workMode;
      _dustTypeName = cardDustTypeName(c);
      _cardDustNorm = c.dustNorm;
      _aggressive = c.aggressive;
      _constructionCOverride = c.constructionC;
      _materialName = c.material.name;
      _setMaterialSnapshot(c.material);
      _materialTApplied = c.material.t;
    } finally {
      _applyingFromBus = false;
    }
    // Условия — в шину (как при открытии из истории, #29): подхватят
    // остальные вкладки.
    widget.bus.updateAll(open, this);
    widget.bus.update('material', c.material.name, this);
    widget.bus.update('workMode', c.workMode, this);
    widget.bus.update('aggressive', c.aggressive, this);
    final dust = _dustTypeName;
    if (dust != null) widget.bus.update('dustType', dust, this);
    setState(() => _selectedCardName = c.name);
    _recalc();
  }

  /// Текущее состояние формы как [ProductCard] с именем [name]
  /// (вкладка формы — текущая, водящее поле — текущее, #63).
  /// [comment]/[photos] — при перезаписи берутся из существующей
  /// карточки (#78 → #80): значения и условия меняются, комментарий
  /// и фото сохраняются.
  ProductCard _cardFromValues(String name,
      {String? comment,
      List<String> photos = const [],
      String? id,
      DateTime? createdAt,
      DateTime? updatedAt}) {
    return ProductCard(
      name: name,
      modeIndex: kModes.indexOf(widget.mode),
      shape: widget.mode.shape.name,
      entry: switch (_drivingKey) {
        'targetArea' => 'area',
        'pleatCount' => 'count',
        'pleatDensity' => 'density',
        _ => 'beta',
      },
      values: _values,
      material: _materialSnapshot ?? kFactoryM704Snapshot,
      dustType: _dustTypeName ?? 'Ручной ввод',
      // Ровно та норма, которой считает экран; запасная — без ключа.
      dustNorm: _dustNorm,
      workMode: _workMode,
      dpAllowed: _values['dpAllowed'] ?? kDefaultDpAllowed,
      gasTemperature: _values['gasTemperature'],
      aggressive: _aggressive,
      constructionC: _constructionCOverride ?? kDefaultConstructionC,
      photos: photos,
      comment: comment,
      // #106: перезапись существующей карточки — та же карточка, id
      // сохраняется (новая карточка — без id, получит свежий).
      id: id,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  /// Показать ошибку сохранения карточки.
  void _showCardError(String error) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error)),
    );
  }

  /// Экспорт выбранной карточки в файл обмена (#106 ч.2): карточка +
  /// только её снимки, дальше — тот же «Поделиться», что у PDF.
  Future<void> _exportSelectedCard() async {
    final c = _selectedCard;
    final photos = widget.sizePhotos;
    if (c == null || photos == null) return;
    try {
      final photoPaths = <String>[];
      for (final p in c.photos) {
        final f = await photos.fileFor(p);
        if (f.existsSync()) photoPaths.add(f.path);
      }
      final bytes = await compute(buildExchangeArchiveScopedTask, (
        <Map<String, dynamic>>[c.toJson()],
        photoPaths,
        // #193: откуда и когда файл — в manifest.json.
        ExchangeSource(device: currentDeviceName, exportedAt: DateTime.now()),
        // #201: одна карточка — «нет в файле» на приёмнике не считается.
        ExchangeScope.card,
      ));
      final delivery = await deliverFile(
          bytes: bytes,
          // #193: имя говорит, откуда и когда файл.
          fileName: exportFileName('карточка', kExchangeFileExtension),
          shareText: 'Карточка «${c.name}»');
      if (mounted) showFileDeliveryResult(context, delivery);
    } catch (e) {
      if (mounted) _showCardError('Ошибка экспорта: $e');
    }
  }

  /// Переименовать выбранную карточку (#60 → #80): диалог с текущим
  /// именем; выбор сохраняется за переименованной записью. Фото и
  /// комментарий не трогаются (#78, copyWith).
  Future<void> _renameSelectedCard() async {
    final store = widget.cards;
    final c = _selectedCard;
    if (store == null || c == null) return;
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => _SizeNameDialog(
        title: 'Переименовать карточку',
        initialValue: c.name,
        confirmLabel: 'Переименовать',
        helperText: 'Данные карточки не изменятся — только название',
      ),
    );
    if (name == null) return; // отмена
    // #193: переименование — изменение карточки.
    final renamed = c.copyWith(name: name.trim(), updatedAt: DateTime.now());
    if (normalizeEntryName(renamed.name).isEmpty) {
      if (mounted) _showCardError('Пустое название');
      return;
    }
    if (store.nameExists(normalizeEntryName(renamed.name), except: c.name)) {
      if (mounted) _showCardError('Карточка с таким именем уже есть');
      return; // конфликт имён — блокируем
    }
    // #108: отказ записи — понятное сообщение, не молчание.
    try {
      await store.update(c.name, renamed);
    } catch (e) {
      if (mounted) _showCardError('Не удалось переименовать карточку: $e');
      return;
    }
    if (!mounted) return; // #104: пересоздание экрана во время записи
    setState(() => _selectedCardName = renamed.name);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Карточка переименована в «${renamed.name}»'),
            duration: const Duration(seconds: 2)),
      );
    }
  }

  /// Перезаписать выбранную карточку текущим состоянием формы (#60 →
  /// #80), с подтверждением. Фото и комментарий сохраняются (#78),
  /// черновые фото закрепляются за карточкой.
  Future<void> _updateSelectedCardFromFields() async {
    final store = widget.cards;
    final c = _selectedCard;
    if (store == null || c == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Записать текущие данные в «${c.name}»?'),
        content: const Text(
            'Сохранённые размеры и условия карточки будут заменены. '
            'Фото и комментарий сохранятся.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Записать'),
          ),
        ],
      ),
    );
    if (confirmed != true) return; // отмена
    final card = _cardFromValues(c.name,
        comment: c.comment,
        photos: [...c.photos, ..._draftPhotos],
        id: c.id,
        createdAt: c.createdAt,
        updatedAt: DateTime.now()); // #193
    // #108: отказ записи — понятное сообщение, не молчание.
    try {
      await store.update(c.name, card);
    } catch (e) {
      if (mounted) _showCardError('Не удалось обновить карточку: $e');
      return;
    }
    if (!mounted) return; // #104: пересоздание экрана во время записи
    setState(() {
      _cardDustNorm = card.dustNorm; // записанная норма — норма карточки
      _draftPhotos = []; // черновик закреплён за карточкой
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Карточка «${c.name}» обновлена'),
            duration: const Duration(seconds: 2)),
      );
    }
  }

  /// Удалить выбранную карточку с подтверждением (#59 → #80).
  /// Значения в полях формы не трогаем — пропадает только связь
  /// с карточкой (выбор сбрасывается в «не выбрана»).
  Future<void> _deleteSelectedCard() async {
    final store = widget.cards;
    final c = _selectedCard;
    if (store == null || c == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить карточку «${c.name}»?'),
        content: const Text('Действие необратимо. Фото карточки удаляются.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            style: TextButton.styleFrom(
                foregroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return; // отмена — ничего не удаляем
    // #108: отказ записи — понятное сообщение, не молчание.
    try {
      await store.remove(c.name);
    } catch (e) {
      if (mounted) _showCardError('Не удалось удалить карточку: $e');
      return;
    }
    // Файлы фото удаляются вместе с карточкой (#61).
    await widget.sizePhotos?.deleteAll(c.photos);
    if (!mounted) return; // #104: пересоздание экрана во время записи
    setState(() {
      _selectedCardName = null;
      _cardDustNorm = null; // карточки нет — норма живая (#164)
    });
    _recalc();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Карточка «${c.name}» удалена'),
            duration: const Duration(seconds: 2)),
      );
    }
  }

  /// «Новый расчёт» (#80): сброс всех параметров к дефолтам режима.
  /// Черновые фото без сохранения — файлы-сироты подчищаются.
  Future<void> _newCalculation() async {
    final hasDraft = _draftPhotos.isNotEmpty;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Начать новый расчёт?'),
        content: Text(
            'Все параметры будут сброшены к значениям по умолчанию.'
            '${hasDraft ? ' Несохранённые фото будут удалены.' : ''}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Новый расчёт'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final orphans = _draftPhotos;
    setState(() {
      for (final f in [...widget.mode.fields, kDpAllowedField]) {
        _controllers[f.key]?.text =
            kOptionalFieldKeys.contains(f.key) ? '' : _toText(f.defaultValue);
      }
      _controllers['gasTemperature']?.text = '';
      _workMode = WorkMode.pulse;
      _dustTypeName = null;
      _cardDustNorm = null;
      _materialName = null;
      _setMaterialSnapshot(null);
      _materialTApplied = null;
      _aggressive = false;
      _constructionCOverride = null;
      _selectedCardName = null;
      _draftPhotos = [];
      // Водящее — снова β, каноническое N сброшено (#63).
      _drivingKey = 'beta';
      _derivedText.clear();
      _canonicalN = null;
    });
    // Непустые условия — в шину (остальные вкладки подхватят).
    widget.bus.update('workMode', WorkMode.pulse, this);
    widget.bus.update('aggressive', false, this);
    if (orphans.isNotEmpty) {
      await widget.sizePhotos?.deleteAll(orphans);
    }
  }

  // --- Секции (#28) ---

  static const _geometryKeys = {
    'height', 'dOut', 'dIn', 'dOutTop', 'dOutBottom', 'dInBottom', 'capsHeight',
    'aOut', 'bOut', 'aIn', 'bIn', 'pOutMeasured',
  };
  static const _pleatKeys = {
    'beta', 'targetArea', 'pleatCount', 'pleatDensity', 'gap', 'kEff',
  };

  /// Порядок числовых полей на экране (для TextInputAction next/done).
  List<String> get _visibleFieldOrder => [
        for (final f in widget.mode.fields)
          if (_geometryKeys.contains(f.key)) f.key,
        for (final f in widget.mode.fields)
          if (_pleatKeys.contains(f.key)) f.key,
        'thickness',
        'flow',
        'dpAllowed',
        'gasTemperature',
      ];

  TextInputAction _actionFor(String key) =>
      key == _visibleFieldOrder.lastWhere((k) => _controllers.containsKey(k),
          orElse: () => key)
          ? TextInputAction.done
          : TextInputAction.next;

  String _fmt(String key) {
    final v = _values[key];
    return v == null ? '—' : _toText(v);
  }

  /// Опора замера плотности для строки факта (#94): « (на ⌀400)» для
  /// цилиндра, « (у нижней крышки, ⌀225)» для конуса, « (на наружном
  /// контуре)» для овала. Диаметр — из результата (densityRefDiameter),
  /// не вычисляется на экране.
  String _densityRefSuffix(CalcResult r) {
    final d = r.densityRefDiameter;
    if (d != null) {
      final dText = _toText(d);
      return switch (widget.mode.shape) {
        FilterShape.cylinder => ' (на ⌀$dText)',
        FilterShape.cone => ' (у нижней крышки, ⌀$dText)',
        FilterShape.oval => ' (на наружном контуре)',
      };
    }
    // У овала диаметра нет (densityRefDiameter null) — опора наружный
    // контур целиком.
    return widget.mode.shape == FilterShape.oval ? ' (на наружном контуре)' : '';
  }

  Widget _field(FieldDef f) {
    final missing = _missing.contains(f.key);
    final wide = widget.wide;
    return _InputField(
      // Широкая раскладка (#204): подпись всегда над полем, промежутки
      // ставит сетка блока, водящее поле гофрировки — рамкой primary.
      wide: wide,
      emphasized: wide && f.key == _drivingKey,
      field: f,
      controller: _controllers[f.key]!,
      focusNode: _focusNodes[f.key]!,
      textInputAction: _actionFor(f.key),
      // Поле N — целое (#63); остальные — строгий десятичный форматтер.
      formatter: f.key == 'pleatCount'
          ? kIntegerInputFormatter
          : kNumberInputFormatter,
      highlightToken: _highlightTokens[f.key] ?? 0,
      errorText: f.key == 'dpAllowed'
          ? (_dpError ?? (missing ? 'Не задано' : null))
          : (missing ? 'Не задано' : null),
    );
  }

  Widget _section({
    required String key,
    required String title,
    required String summary,
    required List<Widget> children,
  }) {
    return Card(
      child: ExpansionTile(
        title: Text(title),
        subtitle: Text(summary, maxLines: 2, overflow: TextOverflow.ellipsis),
        initiallyExpanded: _expanded[key] ?? false,
        onExpansionChanged: (v) => setState(() => _expanded[key] = v),
        // #76: верхний отступ > 0 — плавающий label первого поля
        // отрисовывается выше кромки поля и при top=0 налезал на резюме.
        childrenPadding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        children: children,
      ),
    );
  }

  // --- Фото изделия (#61 → #80) ---

  /// Все фото рабочего набора: фото открытой карточки + черновик.
  List<String> get _allPhotos =>
      [...?_selectedCard?.photos, ..._draftPhotos];

  /// Горизонтальная лента миниатюр + плитка «добавить» в конце.
  Widget _photoStrip() {
    final photos = _allPhotos;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        height: 72,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (var i = 0; i < photos.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _photoThumb(photos[i], i),
              ),
            // Плитка «+» → выбор источника (камера/галерея).
            // Во время добавления (#77) — заблокирована, рядом индикатор.
            InkWell(
              onTap: _addingPhoto ? null : _addPhoto,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  border: Border.all(
                      color: Theme.of(context).colorScheme.outline),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.add_a_photo_outlined,
                    color: Theme.of(context).colorScheme.primary),
              ),
            ),
            if (_addingPhoto)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: SizedBox(
                  width: 72,
                  height: 72,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                        // #79: при пакетном добавлении — «N из M».
                        if (_photoAddTotal > 1)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              '$_photoAddDone из $_photoAddTotal',
                              style:
                                  Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _photoThumb(String name, int index) {
    final store = widget.sizePhotos!;
    return InkWell(
      onTap: () => _openPhoto(index),
      borderRadius: BorderRadius.circular(8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: FutureBuilder<File>(
          future: store.fileFor(name),
          builder: (ctx, snap) {
            final f = snap.data;
            if (f == null || !f.existsSync()) {
              return Container(
                width: 72,
                height: 72,
                color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                child: const Icon(Icons.broken_image_outlined),
              );
            }
            return Image.file(f,
                width: 72, height: 72, fit: BoxFit.cover);
          },
        ),
      ),
    );
  }

  /// Выбор источника фото на телефоне: камера или галерея.
  Future<ImageSource?> _askPhotoSource() => showModalBottomSheet<ImageSource>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Снять на камеру'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Выбрать из галереи'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ]),
        ),
      );

  /// BottomSheet выбора источника → съёмка/галерея → файл в хранилище,
  /// имя — в черновик (#80): закрепление за карточкой — при «Сохранить».
  Future<void> _addPhoto() async {
    final photoStore = widget.sizePhotos;
    if (photoStore == null) return;
    final picker = ImagePicker();
    // #189: на Windows камеры нет — сразу диалог выбора файлов изображений
    // (тот же pickMultiImage, что у галереи; дальше та же обработка:
    // пережатие, миниатюра).
    final source = defaultTargetPlatform == TargetPlatform.windows
        ? ImageSource.gallery
        : await _askPhotoSource();
    if (source == null) return;
    // Отказ в разрешении/отмена выбора → null/пусто, без краха (#61).
    // #77: нативное сжатие ещё в пикере (константы SizePhotoStore, З2).
    // #79: галерея — мультивыбор пачкой; камера остаётся одиночной.
    setState(() {
      _addingPhoto = true;
      _photoAddDone = 0;
      _photoAddTotal = 0;
    });
    try {
      if (source == ImageSource.camera) {
        final picked = await picker.pickImage(
          source: source,
          maxWidth: SizePhotoStore.maxSide.toDouble(),
          maxHeight: SizePhotoStore.maxSide.toDouble(),
          imageQuality: SizePhotoStore.jpegQuality,
        );
        if (picked == null) return;
        // #104: одиночное добавление с камеры — по образцу пакетного
        // addAll: файл, не читающийся между выбором и обработкой, даёт
        // понятное сообщение, а не непойманную ошибку.
        try {
          final name = await photoStore.add(picked.path);
          if (!mounted) return;
          setState(() {
            _draftPhotos.add(name);
            _expanded['card'] = true; // лента черновика видна сразу (#80)
          });
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Фото не сохранено: $e')));
          }
        }
        return;
      }
      final picked = await picker.pickMultiImage(
        maxWidth: SizePhotoStore.maxSide.toDouble(),
        maxHeight: SizePhotoStore.maxSide.toDouble(),
        imageQuality: SizePhotoStore.jpegQuality,
      );
      if (picked.isEmpty) return;
      if (mounted) setState(() => _photoAddTotal = picked.length);
      final report = await photoStore.addAll(
        [for (final f in picked) f.path],
        onProgress: (done, total) {
          if (mounted) setState(() => _photoAddDone = done);
        },
      );
      if (!mounted) return; // #104: пересоздание экрана во время обработки
      if (report.added.isNotEmpty) {
        setState(() {
          _draftPhotos.addAll(report.added);
          // Лента черновика видна сразу — секция разворачивается (#80).
          _expanded['card'] = true;
        });
      }
      // Сводка: «добавлено N», при частичных ошибках — «, пропущено K».
      if (mounted) {
        final skipped = report.failed.length;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(skipped == 0
                ? 'Добавлено фото: ${report.added.length}'
                : 'Добавлено фото: ${report.added.length}, '
                    'пропущено: $skipped '
                    '(${report.failed.values.join('; ')})'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _addingPhoto = false);
    }
  }

  /// Полноэкранный просмотр с зумом/свайпом и удалением (#61).
  /// Удаление фото карточки — сразу (обновление карточки + файл);
  /// удаление чернового — из черновика + файл (#80).
  Future<void> _openPhoto(int index) async {
    final store = widget.sizePhotos!;
    final card = _selectedCard;
    final photos = _allPhotos;
    final files = await Future.wait(photos.map(store.fileFor));
    if (!mounted) return;
    final deleted = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) =>
            SizePhotoViewer(files: files, initialIndex: index),
      ),
    );
    if (deleted == null) return; // просмотр без удаления
    final name = photos[deleted];
    final cardCount = card?.photos.length ?? 0;
    if (deleted < cardCount && card != null) {
      // Фото принадлежит карточке — обновляем карточку (#61).
      final rest = [...card.photos]..removeAt(deleted);
      // #193: правка фото — изменение карточки.
      await widget.cards!.update(card.name,
          card.copyWith(photos: rest, updatedAt: DateTime.now()));
      if (!mounted) return; // #104: пересоздание экрана во время записи
    } else {
      setState(() => _draftPhotos.removeAt(deleted - cardCount));
    }
    await store.deleteAll([name]);
  }

  /// Выбор карточки в списке — телефон и шапка широкой раскладки.
  void _onCardPicked(String? name) {
    if (name == null) return;
    final c = widget.cards!.find(name);
    if (c != null) _applyCard(c);
  }

  /// Действия с выбранной карточкой: активны только при выборе.
  List<Widget> _cardActions(ProductCard? selected) => [
        IconButton(
          tooltip: 'Переименовать карточку',
          onPressed: selected == null ? null : _renameSelectedCard,
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          tooltip: 'Обновить из текущих данных',
          onPressed: selected == null ? null : _updateSelectedCardFromFields,
          icon: const Icon(Icons.sync),
        ),
        // Экспорт одной карточки файлом (#106 ч.2).
        IconButton(
          tooltip: currentFileDeliveryMode == FileDeliveryMode.save
              ? 'Сохранить карточку (файл .fcards)'
              : 'Поделиться карточкой (файл .fcards)',
          onPressed: selected == null ? null : _exportSelectedCard,
          icon: const Icon(Icons.ios_share),
        ),
        IconButton(
          tooltip: 'Удалить карточку',
          onPressed: selected == null ? null : _deleteSelectedCard,
          icon: const Icon(Icons.delete_outline),
        ),
      ];

  Widget _cardSection() {
    final cards = _shapeCards;
    final selected = _selectedCard;
    final summary = selected == null
        ? (cards.isEmpty ? 'база пуста' : 'не выбрана')
        : _selectedCardModified
            ? '${selected.name} (изменена)'
            : selected.name;
    return _section(
      key: 'card',
      title: 'Карточка',
      summary: summary,
      children: [
        DropdownButtonFormField<String>(
          initialValue: selected?.name,
          decoration: const InputDecoration(labelText: 'Карточка'),
          hint: Text(cards.isEmpty
              ? 'База пуста — сохраните текущий расчёт'
              : 'Выбрать карточку'),
          items: [
            for (final c in cards)
              DropdownMenuItem(value: c.name, child: Text(c.name)),
          ],
          onChanged: _onCardPicked,
        ),
        // Управление выбранной карточкой (#59 удаление,
        // #60 переименование/перезапись): активны только при выборе.
        Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: _cardActions(selected)),
        // Лента фото изделия (#61 → #80): фото карточки + черновик.
        if (widget.sizePhotos != null &&
            (selected != null ||
                _draftPhotos.isNotEmpty ||
                _addingPhoto))
          _photoStrip(),
      ],
    );
  }

  Widget _geometrySection() {
    // Switch без default (#87): новая форма — ошибка компиляции.
    final summary = switch (widget.mode.shape) {
      FilterShape.cylinder =>
        '${_fmt('height')} × ⌀${_fmt('dOut')}/${_fmt('dIn')}',
      FilterShape.cone =>
        '${_fmt('height')} × ⌀${_fmt('dOutTop')}/${_fmt('dOutBottom')}',
      FilterShape.oval =>
        '${_fmt('height')} × ${_fmt('aOut')}×${_fmt('bOut')}',
    };
    return _section(
      key: 'geometry',
      title: 'Геометрия',
      summary: summary,
      children: [
        for (final f in widget.mode.fields)
          if (_geometryKeys.contains(f.key)) _field(f),
      ],
    );
  }

  Widget _pleatSection() {
    final drivingSummary = switch (_drivingKey) {
      'targetArea' => 'A=${_fmt('targetArea')} м²',
      'pleatCount' => 'N=${_fmt('pleatCount')} шт',
      'pleatDensity' => 'пл=${_fmt('pleatDensity')} шт/10 см',
      _ => 'β=${_fmt('beta')}',
    };
    final summary = '$drivingSummary, g=${_fmt('gap')}, k_eff=${_fmt('kEff')}';
    final fact = _pleatFactLine();
    return _section(
      key: 'pleat',
      title: 'Гофрировка',
      summary: summary,
      children: [
        for (final f in widget.mode.fields)
          if (_pleatKeys.contains(f.key)) _field(f),
        if (fact != null) fact,
      ],
    );
  }

  /// Строка факта (#63 → #94): N, фактические β/A и плотность
  /// на опорном диаметре (скобки — опора: цилиндр «на ⌀D_out»,
  /// конус «у нижней крышки, ⌀D_низ») на каждом пересчёте.
  /// null — расчёта нет.
  Widget? _pleatFactLine() {
    final r = _result;
    if (r == null || r.errors.isNotEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        'N = ${r.pleatCount ?? '—'} гофр · '
        'факт: β = ${r.betaFact == null ? '—' : _fmtTrio(r.betaFact!)}, '
        'A = ${r.area == null ? '—' : _fmtTrio(r.area!)} м² · '
        'плотность = ${r.pleatDensityFact == null ? '—' : _fmtTrio(r.pleatDensityFact!)} '
        'шт/10 см'
        '${_densityRefSuffix(r)}',
        // Цвет из схемы, не из палитры: blueGrey не проходит
        // WCAG AA (4.26 при пороге 4.5 для мелкого текста).
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
    );
  }

  Widget _materialSection() {
    final m = _materialSnapshot;
    final summary = m == null
        ? 'не выбран'
        : _materialModified
            ? '${m.name} (изменён)'
            : m.name;
    final thicknessField =
        widget.mode.fields.where((f) => f.key == 'thickness').first;
    return _section(
      key: 'material',
      title: 'Материал',
      summary: summary,
      children: [
        _materialDropdown(),
        if (m != null) _materialInfo(m),
        // Вертикальный отступ (#131): без него селектор и поле толщины
        // стоят вплотную, и плавающая подпись «Толщина материала (t)»
        // налезает на нижнюю рамку селектора. Отступ безусловный — как
        // между селекторами и полями в _conditionsSection (10 пт).
        const SizedBox(height: 10),
        _field(thicknessField),
      ],
    );
  }

  /// Список материалов (#22): телефонная секция и широкий блок (#204).
  Widget _materialDropdown({bool dense = false}) {
    return DropdownButtonFormField<String>(
      // Смена ключа сбрасывает состояние поля при смене/удалении материала.
      key: ValueKey(_selectedMaterial?.name),
      initialValue: _selectedMaterial?.name,
      // #56: без isExpanded пункт не ужимается по ширине поля —
      // длинное имя даёт overflow в закрытом виде (как в
      // materials_screen.dart и dust_screen.dart).
      isExpanded: true,
      // Двухстрочный пункт: высота по содержимому. У
      // DropdownButtonFormField itemHeight по умолчанию null =
      // размер по содержимому (в отличие от DropdownButton, где
      // умолчание kMinInteractiveDimension = 48 pt и двухстрочный
      // пункт обрезался бы). Явный null — защита от возврата к
      // фиксированной высоте: при фиксированных 48 pt тест
      // «пункт не обрезан по высоте» краснеет (RenderFlex overflow).
      itemHeight: null,
      // Широкая раскладка (#204) — плотное поле, в ряд с толщиной.
      decoration: _dense(const InputDecoration(labelText: 'Материал'), dense),
      hint: const Text(kCatalogPickHint),
      // Закрытый селектор рисует выбранный пункт тем же виджетом,
      // что и список, — двухстрочный пункт вылез бы из поля ввода.
      // Обязан вернуть столько же элементов в том же порядке, что items.
      selectedItemBuilder: (context) => [
        for (final item in widget.materials?.items ?? <FilterMaterial>[])
          Text(item.name, overflow: TextOverflow.ellipsis),
      ],
      items: [
        for (final item in widget.materials?.items ?? <FilterMaterial>[])
          DropdownMenuItem(
            value: item.name,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(item.name),
                Text(
                  _materialSubtitle(item),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
      ],
      onChanged: (name) {
        if (name == null) return;
        setState(() {
          _materialName = name;
          final sel = _selectedMaterial;
          _setMaterialSnapshot(sel?.snapshot());
          if (sel != null) {
            _materialTApplied = sel.t;
            _controllers['thickness']?.text = _toText(sel.t);
          }
        });
        widget.bus.update('material', name, this);
        _recalc();
      },
    );
  }

  /// Строка свойств выбранного материала под списком.
  Widget _materialInfo(MaterialSnapshot m) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        [
          if (_selectedMaterial?.snapshot() == m && _selectedMaterial!.hasGroup)
            _selectedMaterial!.group.trim(),
          'P = ${_toText(m.perm)} л/(м²·с)',
          if (m.tMax != null) 't до ${_toText(m.tMax!)} °C',
          if (m.chemResistant != null)
            'химстойкость: ${m.chemResistant! ? 'да' : 'нет'}',
          if (_materialModified) 'толщина изменена вручную',
        ].join(' · '),
        style: TextStyle(
            fontSize: 12,
            color: _materialModified
                ? statusWarnColor(context)
                : statusSecondaryColor(context)),
      ),
    );
  }

  Widget _materialNotice() {
    final catalog = _selectedMaterial;
    if (_selectedCardName == null ||
        _materialSnapshot == null ||
        catalog?.snapshot() == _materialSnapshot) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            catalog == null
                ? 'Материала нет в справочнике, расчёт по данным карточки.'
                : 'Данные материала отличаются от справочника. Расчёт по данным карточки.',
            style: TextStyle(color: statusWarnColor(context)),
          ),
          if (catalog != null)
            TextButton(
              onPressed: () {
                final manualThickness = _materialModified;
                _setMaterialSnapshot(catalog.snapshot());
                _materialTApplied = catalog.t;
                if (!manualThickness) {
                  _controllers['thickness']?.text = _toText(catalog.t);
                }
                _recalc();
              },
              child: const Text('Обновить из справочника'),
            ),
        ],
      ),
    );
  }

  /// Норма по пыли открытой карточки расходится со справочником (#164):
  /// только в импульсном режиме — в статическом норма ни на что не влияет.
  /// Тип пропал из справочника — отдельный текст под условиями.
  Widget _dustNormNotice() {
    final card = _cardDustNorm;
    final catalog = _catalogDust(_dustTypeName)?.normSnapshot();
    if (_selectedCardName == null ||
        card == null ||
        catalog == null ||
        _workMode != WorkMode.pulse ||
        catalog == card) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            catalog.vNorm != card.vNorm
                ? 'Норма по пыли в карточке ${card.vNorm} м/мин, в справочнике '
                    '${catalog.vNorm} м/мин. Расчёт по норме карточки.'
                : 'Метка нормы по пыли отличается от справочника. '
                    'Расчёт по данным карточки.',
            style: TextStyle(color: statusWarnColor(context)),
          ),
          TextButton(
            key: const ValueKey('dustNormUpdate'),
            onPressed: () {
              _cardDustNorm = catalog;
              _recalc();
            },
            child: const Text('Обновить из справочника'),
          ),
        ],
      ),
    );
  }

  /// Пункты списка «Режим работы» — один источник для items и
  /// selectedItemBuilder (#182).
  static const _workModeLabels = [
    (WorkMode.pulse, 'Импульсная продувка'),
    (WorkMode.static_, 'Статический (без продувки)'),
  ];

  Widget _conditionsSection() {
    final pulse = _workMode == WorkMode.pulse;
    final summary = '${pulse ? 'Импульсная' : 'Статический'} · '
        '${_dustTypeName ?? 'пыль не выбрана'} · '
        'Q=${_fmt('flow')} · ΔP₀=${_fmt('dpAllowed')}';
    final flowField =
        widget.mode.fields.where((f) => f.key == 'flow').first;
    return _section(
      key: 'conditions',
      title: 'Условия эксплуатации',
      summary: summary,
      children: [
        _workModeDropdown(),
        const SizedBox(height: 10),
        _dustDropdown(),
        if (!pulse) _staticDustNote(),
        const SizedBox(height: 10),
        _field(flowField),
        _field(kDpAllowedField),
        _field(kGasTemperatureField),
        _aggressiveSwitch(),
      ],
    );
  }

  /// Подсказка списков материала и пыли, пока ничего не выбрано.
  static const kCatalogPickHint = 'Выбрать из справочника';

  /// Оформление списка: в широкой раскладке — [wideDecoration] (#204).
  static InputDecoration _dense(InputDecoration d, bool dense) =>
      dense ? wideDecoration(d) : d;

  /// Список «Режим работы» — телефон и широкий блок (#204).
  Widget _workModeDropdown({bool dense = false}) {
    return DropdownButtonFormField<WorkMode>(
      initialValue: _workMode,
      // #182: без isExpanded список берёт ширину самого широкого пункта
      // и на 320 px переполняется (как материал, #56).
      isExpanded: true,
      decoration:
          _dense(const InputDecoration(labelText: 'Режим работы'), dense),
      // Обязан вернуть столько же элементов в том же порядке, что items.
      selectedItemBuilder: (context) => [
        for (final (_, label) in _workModeLabels)
          Text(label, overflow: TextOverflow.ellipsis),
      ],
      items: [
        for (final (mode, label) in _workModeLabels)
          DropdownMenuItem(value: mode, child: Text(label)),
      ],
      onChanged: (mode) {
        if (mode == null) return;
        setState(() => _workMode = mode);
        widget.bus.update('workMode', mode, this);
        _recalc();
      },
    );
  }

  /// Список «Тип пыли» — телефон и широкий блок (#204).
  Widget _dustDropdown({bool dense = false}) {
    final pulse = _workMode == WorkMode.pulse;
    return DropdownButtonFormField<String>(
      // Смена ключа обновляет initialValue при смене/удалении типа пыли.
      // Значение — из тех же видимых записей, что и пункты: скрытая
      // запись дала бы значение вне списка и assertion (#171).
      key: ValueKey(_catalogDust(_dustTypeName)?.name),
      initialValue: _catalogDust(_dustTypeName)?.name,
      // #182: без isExpanded длинное заводское имя переполняет поле
      // на узком экране (как материал, #56).
      isExpanded: true,
      decoration: _dense(const InputDecoration(labelText: 'Тип пыли'), dense),
      hint: const Text(kCatalogPickHint),
      // Те же видимые записи, что items (#171): столько же элементов
      // в том же порядке.
      selectedItemBuilder: (context) => [
        for (final d in widget.dust?.items ?? <DustType>[])
          Text(d.name, overflow: TextOverflow.ellipsis),
      ],
      items: [
        for (final d in widget.dust?.items ?? <DustType>[])
          DropdownMenuItem(value: d.name, child: Text(d.name)),
      ],
      // В статическом режиме норма по пыли не применяется — серым.
      onChanged: !pulse
          ? null
          : (name) {
              if (name == null) return;
              setState(() => _setDustType(name));
              widget.bus.update('dustType', name, this);
              _recalc();
            },
    );
  }

  /// Пояснение под списком пыли в статическом режиме.
  Widget _staticDustNote() {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        'В статическом режиме норма по пыли не применяется',
        style: TextStyle(fontSize: 12, color: statusSecondaryColor(context)),
      ),
    );
  }

  /// Переключатель «Агрессивная среда».
  Widget _aggressiveSwitch() {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Агрессивная среда'),
      value: _aggressive,
      onChanged: (v) {
        setState(() => _aggressive = v);
        widget.bus.update('aggressive', v, this);
        _recalc();
      },
    );
  }

  /// Типа пыли нет в справочнике (#164, #171): пояснение под условиями.
  /// null — предупреждать не о чем.
  Widget? _dustMissingNotice() {
    if (widget.dust != null &&
        _dustTypeName != null &&
        (_cardDustNorm != null || _dustTypeName != 'Ручной ввод') &&
        _catalogDust(_dustTypeName) == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Text(
          'Типа пыли «$_dustTypeName» нет в справочнике. '
          '${_workMode != WorkMode.pulse ? 'В статическом режиме норма по пыли не применяется.' : _cardDustNorm != null ? 'Расчёт по норме карточки ${_cardDustNorm!.vNorm} м/мин.' : 'Используется запасная норма $kDustNormFallback м/мин.'}',
          style: TextStyle(color: statusWarnColor(context)),
        ),
      );
    }
    return null;
  }

  /// Плашка вместо результатов, когда обязательные поля не заполнены.
  Widget _missingCard() {
    // #135: подложка и иконка — статусные цвета темы (в тёмной — приглушённые).
    return Card(
      color: statusWarnColor(context).withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          Icon(Icons.warning_amber, color: statusWarnColor(context)),
          const SizedBox(width: 8),
          const Expanded(child: Text('Заполните обязательные поля')),
        ]),
      ),
    );
  }

  /// Схема картриджа (#30, #194): телефон и широкая раскладка (#204).
  Widget _diagram({bool allowSideBySide = false}) {
    return CartridgeDiagram(
      shape: widget.mode.shape,
      values: _values,
      result: _result,
      focusedKey: _focusedKey,
      onDimensionTap: _focusField,
      allowSideBySide: allowSideBySide,
    );
  }

  /// Результаты (#25): телефон — [ResultsPart.all], широкая раскладка —
  /// итог и промежуточные величины в разных колонках (#204).
  Widget _resultsView(CalcResult result, ResultsPart part) {
    return ResultsView(
      result: result,
      // Switch без default (#87): новая форма — ошибка компиляции.
      isCone: switch (widget.mode.shape) {
        FilterShape.cylinder => false,
        FilterShape.cone => true,
        FilterShape.oval => false,
      },
      isOval: widget.mode.shape == FilterShape.oval,
      mode: _drivingMode,
      isStatic: _workMode == WorkMode.static_,
      dpAllowed: _values['dpAllowed'],
      part: part,
    );
  }

  // --- Широкая раскладка (#204) ---
  //
  // Те же поля, контроллеры, состояние и виджеты, что на телефоне; иначе
  // только расположение: шапка одной строкой и три колонки без свёрток,
  // каждая колонка прокручивается отдельно.

  /// Наименьшая ширина списка «Карточка» в шапке, при которой рядом
  /// остаются подписи кнопок; уже — кнопки без подписей (с подсказками).
  static const _wideCardMinWidth = 280.0;

  /// Наибольшая ширина списка «Карточка» в шапке.
  static const _wideCardMaxWidth = 420.0;

  Widget _buildWide(BuildContext context) {
    final result = _result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _wideHeader(context),
        const Divider(height: 1),
        Expanded(
          child: LayoutBuilder(builder: (context, constraints) {
            final w =
                wideColumnWidths(constraints.maxWidth - 2 * kWideColumnGap);
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: kWideColumnGap),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: w.left,
                    child: _wideColumn(0, _wideInputs(context, w.left)),
                  ),
                  const SizedBox(width: kWideColumnGap),
                  SizedBox(
                    width: w.middle,
                    child: _wideColumn(1, [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: _diagram(allowSideBySide: true),
                        ),
                      ),
                      const SizedBox(height: kWideGap),
                      if (result != null)
                        _resultsView(result, ResultsPart.summary)
                      else
                        _missingCard(),
                    ]),
                  ),
                  const SizedBox(width: kWideColumnGap),
                  SizedBox(
                    width: w.right,
                    child: _wideColumn(2, [
                      if (result != null)
                        _resultsView(result, ResultsPart.details),
                      if (widget.sizePhotos != null &&
                          (_allPhotos.isNotEmpty || _addingPhoto)) ...[
                        if (result != null && result.errors.isEmpty)
                          const SizedBox(height: kWideGap),
                        WideBlock(
                          title: 'Фото изделия',
                          subtitle: _draftPhotos.isEmpty
                              ? null
                              : 'черновик — закрепится при «Сохранить»',
                          children: [_photoStrip()],
                        ),
                      ],
                    ]),
                  ),
                ],
              ),
            );
          }),
        ),
      ],
    );
  }

  /// Колонка широкой раскладки: своя прокрутка (#204).
  Widget _wideColumn(int index, List<Widget> children) {
    return SingleChildScrollView(
      key: kWideColumnKeys[index],
      controller: _wideScroll[index],
      padding: const EdgeInsets.symmetric(vertical: kWideGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  /// Исходные данные: блоки всегда раскрыты, поля в две колонки, если
  /// подписи помещаются целиком (иначе блок в одну колонку).
  List<Widget> _wideInputs(BuildContext context, double width) {
    final inner = width - 2 * kWidePad;
    bool fits(Iterable<String> labels, [Iterable<String> hints = const []]) =>
        labelsFitTwoColumns(context, inner, labels) &&
        hintsFitTwoColumns(context, inner, hints);
    final geometry = [
      for (final f in widget.mode.fields)
        if (_geometryKeys.contains(f.key)) f,
    ];
    final pleat = [
      for (final f in widget.mode.fields)
        if (_pleatKeys.contains(f.key)) f,
    ];
    final thickness =
        widget.mode.fields.where((f) => f.key == 'thickness').first;
    final flow = widget.mode.fields.where((f) => f.key == 'flow').first;
    final fact = _pleatFactLine();
    final m = _materialSnapshot;
    final pulse = _workMode == WorkMode.pulse;
    final dustMissing = _dustMissingNotice();
    return [
      WideBlock(
        key: const ValueKey('wide-block-geometry'),
        title: 'Геометрия',
        subtitle: 'все размеры в мм',
        children: [
          WideFieldGrid(
            twoColumns: fits(geometry.map((f) => f.label)),
            children: [for (final f in geometry) _field(f)],
          ),
        ],
      ),
      const SizedBox(height: kWideGap),
      WideBlock(
        key: const ValueKey('wide-block-pleat'),
        title: 'Гофрировка',
        subtitle: 'водящее поле выделено',
        children: [
          WideFieldGrid(
            twoColumns: fits(pleat.map((f) => f.label)),
            children: [for (final f in pleat) _field(f)],
          ),
          if (fact != null) ...[const SizedBox(height: 6), fact],
        ],
      ),
      if (widget.materials != null || m != null) ...[
        const SizedBox(height: kWideGap),
        WideBlock(
          key: const ValueKey('wide-block-material'),
          title: 'Материал',
          children: [
            WideFieldGrid(
              twoColumns: fits(['Материал', thickness.label],
                  const [kCatalogPickHint]),
              children: [_materialDropdown(dense: true), _field(thickness)],
            ),
            if (m != null) _materialInfo(m),
            _materialNotice(),
          ],
        ),
      ],
      const SizedBox(height: kWideGap),
      WideBlock(
        key: const ValueKey('wide-block-conditions'),
        title: 'Условия эксплуатации',
        children: [
          WideFieldGrid(
            twoColumns: fits([
              'Режим работы',
              'Тип пыли',
              flow.label,
              kDpAllowedField.label,
              kGasTemperatureField.label,
            ], const [
              kCatalogPickHint
            ]),
            children: [
              _workModeDropdown(dense: true),
              _dustDropdown(dense: true),
              _field(flow),
              _field(kDpAllowedField),
              _field(kGasTemperatureField),
              _aggressiveSwitch(),
            ],
          ),
          if (!pulse) _staticDustNote(),
          _dustNormNotice(),
          if (dustMissing != null) dustMissing,
        ],
      ),
    ];
  }

  /// Шапка «Расчёта» одной строкой: форма, карточка и её действия, справа
  /// «Новый расчёт», «Сохранить», «Загрузить фото», «Экспорт».
  Widget _wideHeader(BuildContext context) {
    final result = _result;
    final selected = _selectedCard;
    final exportLabel = currentFileDeliveryMode == FileDeliveryMode.save
        ? 'Экспорт'
        : 'Поделиться';
    // (иконка, подпись, действие, вид: 0 — контурная, 1 — тональная,
    // 2 — основная) — те же действия, что у кнопок телефона.
    final actions = <(IconData, String, VoidCallback?, int)>[
      (Icons.note_add_outlined, 'Новый расчёт', _newCalculation, 0),
      (Icons.save_outlined, 'Сохранить', _save, 1),
      if (widget.sizePhotos != null)
        (
          Icons.photo_library_outlined,
          'Загрузить фото',
          _addingPhoto ? null : _addPhoto,
          1,
        ),
      (Icons.share_outlined, exportLabel, result == null ? null : _share, 2),
    ];
    return Padding(
      padding:
          const EdgeInsets.symmetric(horizontal: kWideColumnGap, vertical: 8),
      child: LayoutBuilder(builder: (context, constraints) {
        final labeled = _wideHeaderFitsLabels(
            context, constraints.maxWidth, [for (final a in actions) a.$2]);
        return Row(
          key: kWideHeaderKey,
          children: [
            if (widget.shapeSelector != null) ...[
              widget.shapeSelector!,
              const SizedBox(width: 12),
              const SizedBox(height: 32, child: VerticalDivider(width: 1)),
              const SizedBox(width: 12),
            ],
            if (widget.cards != null) ...[
              Flexible(
                flex: 2,
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: _wideCardMaxWidth),
                  child: _wideCardDropdown(selected),
                ),
              ),
              ..._cardActions(selected),
            ],
            const Spacer(),
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              _wideAction(actions[i], labeled),
            ],
          ],
        );
      }),
    );
  }

  /// Хватит ли шапке места под подписи кнопок справа: список «Карточка»
  /// остаётся не уже [_wideCardMinWidth]. Подписи измеряются
  /// [TextPainter]-ом стилем кнопок; поля кнопки M3 с иконкой — 16 + 18
  /// (иконка) + 8 + 24.
  bool _wideHeaderFitsLabels(
      BuildContext context, double maxWidth, List<String> labels) {
    if (widget.cards == null) return true;
    final style = Theme.of(context).textTheme.labelLarge!;
    final scaler = MediaQuery.textScalerOf(context);
    var buttons = 8.0 * (labels.length - 1);
    for (final l in labels) {
      final tp = TextPainter(
        text: TextSpan(text: l, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout();
      buttons += tp.width + 16 + 18 + 8 + 24;
      tp.dispose();
    }
    final selector = widget.shapeSelector == null
        ? 0.0
        : widget.shapeSelectorWidth + 12 + 1 + 12;
    // Четыре кнопки действий карточки — по 48.
    final free = maxWidth - selector - 4 * 48 - buttons;
    // Место делят список «Карточка» (2 доли) и распорка (1 доля).
    return free * 2 / 3 >= _wideCardMinWidth;
  }

  /// Кнопка шапки: с подписью или — если места мало — только иконка с
  /// подсказкой (то же действие).
  Widget _wideAction((IconData, String, VoidCallback?, int) a, bool labeled) {
    final (icon, label, onPressed, kind) = a;
    if (labeled) {
      return switch (kind) {
        0 => OutlinedButton.icon(
            onPressed: onPressed, icon: Icon(icon), label: Text(label)),
        1 => FilledButton.tonalIcon(
            onPressed: onPressed, icon: Icon(icon), label: Text(label)),
        _ => FilledButton.icon(
            onPressed: onPressed, icon: Icon(icon), label: Text(label)),
      };
    }
    return switch (kind) {
      0 => IconButton.outlined(
          tooltip: label, onPressed: onPressed, icon: Icon(icon)),
      1 => IconButton.filledTonal(
          tooltip: label, onPressed: onPressed, icon: Icon(icon)),
      _ => IconButton.filled(
          tooltip: label, onPressed: onPressed, icon: Icon(icon)),
    };
  }

  /// Список «Карточка» в шапке: длинное имя — многоточием (#184, #204).
  Widget _wideCardDropdown(ProductCard? selected) {
    final cards = _shapeCards;
    final modified = _selectedCardModified;
    return DropdownButtonFormField<String>(
      // Смена ключа обновляет выбранное при открытии, удалении, «Новом
      // расчёте».
      key: ValueKey('wide-card-${selected?.name}'),
      initialValue: selected?.name,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Карточка', isDense: true),
      hint: Text(cards.isEmpty ? 'база пуста' : 'не выбрана',
          maxLines: 1, overflow: TextOverflow.ellipsis),
      // Обязан вернуть столько же элементов в том же порядке, что items.
      selectedItemBuilder: (context) => [
        for (final c in cards)
          Text(
            modified && c.name == selected?.name
                ? '${c.name} (изменена)'
                : c.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
      items: [
        for (final c in cards)
          DropdownMenuItem(
            value: c.name,
            child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: _onCardPicked,
    );
  }

  /// Кнопка «Готово» над цифровой клавиатурой (#28).
  Widget _doneBar() {
    return Material(
      elevation: 4,
      child: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => FocusScope.of(context).unfocus(),
            child: const Text('Готово'),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (widget.wide) return _buildWide(context);
    final result = _result;
    return Column(children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: [
            // «Новый расчёт» (#80): сброс всех параметров к дефолтам.
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _newCalculation,
                  icon: const Icon(Icons.note_add_outlined),
                  label: const Text('Новый расчёт'),
                ),
              ),
            ),
            if (widget.cards != null) _cardSection(),
            _geometrySection(),
            _pleatSection(),
            if (widget.materials != null || _materialSnapshot != null)
              _materialSection(),
            _materialNotice(),
            _conditionsSection(),
            _dustNormNotice(),
            if (_dustMissingNotice() case final notice?) notice,
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: _diagram(),
              ),
            ),
            const SizedBox(height: 12),
            if (result != null)
              _resultsView(result, ResultsPart.all)
            else
              _missingCard(),
            const SizedBox(height: 12),
            // Низ экрана — ровно 3 кнопки (#80).
            Row(children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _save,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Сохранить'),
                ),
              ),
              if (widget.sizePhotos != null) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _addingPhoto ? null : _addPhoto,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Загрузить фото'),
                  ),
                ),
              ],
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: result == null ? null : _share,
                  icon: const Icon(Icons.share_outlined),
                  // #189: на Windows не «Поделиться», а сохранение/буфер.
                  label: Text(
                      currentFileDeliveryMode == FileDeliveryMode.save
                          ? 'Экспорт'
                          : 'Поделиться'),
                ),
              ),
            ]),
          ],
        ),
      ),
      if (_anyFieldFocused) _doneBar(),
    ]);
  }
}

/// Диалог сохранения карточки (#80): имя обязательно (пустое
/// блокируется), комментарий опционален.
class _SaveCardDialog extends StatefulWidget {
  const _SaveCardDialog();

  @override
  State<_SaveCardDialog> createState() => _SaveCardDialogState();
}

class _SaveCardDialogState extends State<_SaveCardDialog> {
  final _nameController = TextEditingController();
  final _commentController = TextEditingController();
  String? _nameError;

  @override
  void dispose() {
    _nameController.dispose();
    _commentController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Укажите название');
      return; // без имени карточка не сохраняется
    }
    Navigator.pop(context,
        (name: name, comment: _commentController.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Сохранить карточку'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          controller: _nameController,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Название',
            hintText: 'Например: ФВ-450 / завод «Север»',
            errorText: _nameError,
            helperText: 'Размеры, условия и фото сохранятся в базу',
          ),
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _commentController,
          decoration: const InputDecoration(
            labelText: 'Комментарий (необязательно)',
            hintText: 'Объект, завод установки',
          ),
          onSubmitted: (_) => _submit(),
        ),
      ]),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}

/// Диалог ввода имени нового типоразмера (#27).
class _SizeNameDialog extends StatefulWidget {
  const _SizeNameDialog({
    this.title = 'Сохранить размеры как типоразмер',
    this.initialValue,
    this.confirmLabel = 'Сохранить',
    this.helperText =
        'Сохранятся высота, крышки и диаметры текущего расчёта',
  });

  final String title;
  final String? initialValue;
  final String confirmLabel;
  final String helperText;

  @override
  State<_SizeNameDialog> createState() => _SizeNameDialogState();
}

class _SizeNameDialogState extends State<_SizeNameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: 'Название',
          hintText: 'Например: ФВ-450',
          helperText: widget.helperText,
        ),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// Числовое поле ввода (#28): строгий форматтер, кнопка очистки,
/// подсказка — через ⓘ (bottom sheet), постоянного helperText нет.
/// Подсветка автоподстановки (#63): при смене [highlightToken] —
/// однократная заливка фона secondaryContainer с затуханием 600 мс;
/// новая автоподстановка перезапускает анимацию.
class _InputField extends StatefulWidget {
  final FieldDef field;
  final TextEditingController controller;
  final FocusNode focusNode;
  final TextInputAction textInputAction;
  final TextInputFormatter formatter;
  final int highlightToken;
  final String? errorText;

  /// Широкая раскладка (#204): подпись всегда над полем (не уходит внутрь
  /// пустого поля и не сокращается многоточием), без нижнего отступа —
  /// промежутки между рядами ставит сетка блока.
  final bool wide;

  /// Водящее поле гофрировки в широкой раскладке — рамка primary.
  final bool emphasized;

  const _InputField({
    required this.field,
    required this.controller,
    required this.focusNode,
    required this.textInputAction,
    required this.formatter,
    this.highlightToken = 0,
    this.errorText,
    this.wide = false,
    this.emphasized = false,
  });

  @override
  State<_InputField> createState() => _InputFieldState();
}

class _InputFieldState extends State<_InputField>
    with SingleTickerProviderStateMixin {
  late final AnimationController _highlight = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );

  @override
  void didUpdateWidget(_InputField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlightToken != oldWidget.highlightToken) {
      _highlight.forward(from: 0); // перезапуск, а не накопление (#63)
    }
  }

  @override
  void dispose() {
    _highlight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final highlightColor = scheme.secondaryContainer;
    return Padding(
      padding: EdgeInsets.only(bottom: widget.wide ? 0 : 10),
      child: AnimatedBuilder(
        animation: _highlight,
        builder: (context, _) {
          final t = _highlight.value;
          return TextField(
            controller: widget.controller,
            focusNode: widget.focusNode,
            keyboardType: const TextInputType.numberWithOptions(
                decimal: true, signed: false),
            inputFormatters: [widget.formatter],
            textInputAction: widget.textInputAction,
            decoration: (widget.wide ? wideDecoration : _same)(InputDecoration(
              labelText: widget.field.label,
              suffixText: widget.field.unit == '—' ? null : widget.field.unit,
              errorText: widget.errorText,
              isDense: true,
              enabledBorder: widget.emphasized
                  ? OutlineInputBorder(
                      borderSide: BorderSide(color: scheme.primary, width: 2))
                  : null,
              // Однократная заливка с затуханием (#63): на концах
              // анимации — null, чтобы не перекрывать штатную заливку
              // темы (filled: true) прозрачным цветом.
              fillColor: (t == 0 || t >= 1)
                  ? null
                  : highlightColor.withValues(alpha: 1 - t),
              suffixIconConstraints:
                  const BoxConstraints(minWidth: 0, minHeight: 0),
              suffixIcon:
                  Row(mainAxisSize: MainAxisSize.min, children: [
                if (widget.controller.text.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    tooltip: 'Очистить',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => widget.controller.clear(),
                  ),
                if (widget.field.hint.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.info_outline, size: 18),
                    tooltip: 'Подсказка',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      showDragHandle: true,
                      builder: (ctx) => SafeArea(
                        child: Padding(
                          padding:
                              const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(widget.field.label,
                                  style: Theme.of(ctx)
                                      .textTheme
                                      .titleMedium),
                              const SizedBox(height: 8),
                              Text(widget.field.hint),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            )),
          );
        },
      ),
    );
  }

  static InputDecoration _same(InputDecoration d) => d;
}
