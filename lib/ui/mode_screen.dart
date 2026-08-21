import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../data/cartridge_size.dart';
import '../data/catalog_store.dart';
import '../data/dust.dart';
import '../data/history_store.dart';
import '../data/material.dart';
import '../data/param_bus.dart';
import '../data/size_photo_store.dart';
import '../engine/calculator.dart';
import '../share/report.dart';
import 'cartridge_diagram.dart';
import 'fields.dart';
import 'results_view.dart';
import 'size_photo_viewer.dart';

/// Экран одного режима расчёта: сворачиваемые секции полей + живой
/// результат (UI ввода 2.0, #28).
class ModeScreen extends StatefulWidget {
  final ModeDef mode;
  final ParamBus bus;
  final Map<String, double>? initialValues;

  /// Имя типоразмера из открытой записи истории (#29).
  final String? initialSizeName;

  /// Константа конструкции C из настроек (#26) — геттер, чтобы
  /// перерасчёт брал актуальное значение. null → умолчание ядра.
  final double Function()? constructionC;

  /// Библиотека типоразмеров (#27); null — секция типоразмера скрыта.
  final CatalogStore<CartridgeSize>? sizes;

  /// Справочник материалов (#22); null — выбор материала скрыт.
  final CatalogStore<FilterMaterial>? materials;

  /// Справочник пыли (#23); null — выбор типа пыли скрыт.
  final CatalogStore<DustType>? dust;

  /// Файловое хранилище фото типоразмеров (#61); null — лента фото скрыта.
  final SizePhotoStore? sizePhotos;

  const ModeScreen({
    super.key,
    required this.mode,
    required this.bus,
    this.initialValues,
    this.initialSizeName,
    this.constructionC,
    this.sizes,
    this.materials,
    this.dust,
    this.sizePhotos,
  });

  @override
  State<ModeScreen> createState() => _ModeScreenState();
}

class _ModeScreenState extends State<ModeScreen>
    with AutomaticKeepAliveClientMixin {
  final _controllers = <String, TextEditingController>{};
  final _focusNodes = <String, FocusNode>{};
  final _store = HistoryStore();

  /// null — обязательные поля не заполнены, расчёт не выполняется.
  CalcResult? _result;

  /// Флаг: текст контроллера меняется из шины, не писать обратно.
  bool _applyingFromBus = false;

  /// Выбранный типоразмер (#27); ручная правка размеров → «(изменён)».
  String? _selectedSizeName;

  /// Условия задачи (#28) — синхронизируются через шину.
  WorkMode _workMode = WorkMode.pulse;
  String? _dustTypeName;
  String? _materialName;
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

  /// Константа C из открытой записи истории (#29): запись воспроизводится
  /// с C на момент расчёта, а не с текущей настройкой из #26.
  double? _constructionCOverride;

  /// Состояние свёртки секций (по умолчанию: геометрия развёрнута).
  final Map<String, bool> _expanded = {
    'sizes': false,
    'geometry': true,
    'pleat': false,
    'material': false,
    'conditions': false,
  };

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _constructionCOverride = widget.initialValues?['constructionC'];
    _selectedSizeName = widget.initialSizeName;
    for (final f in [...widget.mode.fields, kDpAllowedField]) {
      // Приоритет: значение из истории > общая шина > дефолт.
      final initial = widget.initialValues?[f.key] ??
          widget.bus.getNum(f.key) ??
          f.defaultValue;
      _controllers[f.key] = TextEditingController(text: _toText(initial))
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

    // Условия из шины (могли быть заданы на другой вкладке).
    _workMode = widget.bus.get('workMode') as WorkMode? ?? WorkMode.pulse;
    _dustTypeName = widget.bus.get('dustType') as String?;
    _materialName = widget.bus.get('material') as String?;
    _aggressive = widget.bus.get('aggressive') as bool? ?? false;
    final m = _selectedMaterial;
    if (m != null) _materialTApplied = m.t;

    widget.bus.addListener(_onBusChanged);
    widget.sizes?.addListener(_onCatalogChanged);
    widget.materials?.addListener(_onCatalogChanged);
    widget.dust?.addListener(_onCatalogChanged);
    _recalc();
  }

  @override
  void dispose() {
    widget.bus.removeListener(_onBusChanged);
    widget.sizes?.removeListener(_onCatalogChanged);
    widget.materials?.removeListener(_onCatalogChanged);
    widget.dust?.removeListener(_onCatalogChanged);
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final n in _focusNodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  void _onCatalogChanged() {
    // Правка материала в справочнике обновляет подстановку толщины,
    // если пользователь её не правил вручную.
    final m = _selectedMaterial;
    if (m != null &&
        _materialTApplied != null &&
        _values['thickness'] == _materialTApplied &&
        m.t != _materialTApplied) {
      _controllers['thickness']?.text = _toText(m.t);
    }
    if (m != null) _materialTApplied = m.t;
    setState(() {});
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

  void _onFieldChanged(String key) {
    if (_applyingFromBus) return;
    final v =
        double.tryParse(_controllers[key]!.text.replaceAll(',', '.'));
    if (v != null) widget.bus.update(key, v, this);
    _recalc();
  }

  /// Подхват условий, изменённых в других вкладках, или из истории.
  void _onBusChanged() {
    if (widget.bus.lastSource == this) return;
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
      if (dust != null) _dustTypeName = dust;
      final agg = widget.bus.get('aggressive') as bool?;
      if (agg != null) _aggressive = agg;
      final mat = widget.bus.get('material') as String?;
      if (mat != null && mat != _materialName) {
        _materialName = mat;
        final m = _selectedMaterial;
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

  /// Материал, выбранный в справочнике (null — не выбран/удалён).
  FilterMaterial? get _selectedMaterial {
    final name = _materialName;
    if (name == null) return null;
    return widget.materials?.find(name);
  }

  /// Маркер «(изменён)»: толщина расходится с карточкой материала.
  bool get _materialModified {
    final m = _selectedMaterial;
    return m != null && _values['thickness'] != m.t;
  }

  /// Ключи обязательных полей без значения + ошибка диапазона ΔP₀.
  List<String> get _missing => missingRequiredInputs(widget.mode, _values);

  String? get _dpError {
    final v = _values['dpAllowed'];
    return v == null ? null : dpAllowedError(v);
  }

  bool get _blocked => _missing.isNotEmpty || _dpError != null;

  void _recalc() {
    setState(() {
      if (_blocked) {
        _result = null; // обязательные поля не заполнены — расчёта нет
        return;
      }
      _result = FilterCalculator.calculate(widget.mode.buildInputs(
        _values,
        constructionC: _constructionCOverride ?? widget.constructionC?.call(),
        material: _selectedMaterial?.snapshot(),
        workMode: _workMode,
        // Норма по пыли — только в импульсном режиме; в статическом null.
        dustNorm: effectiveDustNorm(
            _workMode,
            widget.dust == null
                ? null
                : dustNormOr(widget.dust!.items, _dustTypeName)),
        aggressive: _aggressive,
      ));
    });
  }

  Future<void> _save() async {
    final suggested =
        '${widget.mode.shortTitle} · ${DateFormat('dd.MM.yy HH:mm').format(DateTime.now())}';
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => _SaveDialog(suggested: suggested),
    );
    if (name == null) return; // отмена

    // Снимок условий на момент расчёта (#29): запись воспроизводится
    // независимо от последующих правок справочников и настроек.
    await _store.add(HistoryEntry(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      createdAt: DateTime.now(),
      name: name.trim(),
      modeTitle: widget.mode.title,
      modeIndex: kModes.indexOf(widget.mode),
      values: _values,
      material: _selectedMaterial?.snapshot() ?? kFactoryM704Snapshot,
      dustType: _dustTypeName ?? 'Ручной ввод',
      workMode: _workMode,
      dpAllowed: _values['dpAllowed'] ?? 150,
      gasTemperature: _values['gasTemperature'],
      aggressive: _aggressive,
      sizeName: _selectedSize?.name,
      constructionC: _constructionCOverride ?? widget.constructionC?.call() ?? 135,
    ));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Расчёт сохранён в историю'),
            duration: Duration(seconds: 2)),
      );
    }
  }

  Future<void> _share() async {
    final result = _result;
    if (result == null) return; // расчёт не выполнен — делиться нечем
    final report = ReportBuilder(
      mode: widget.mode,
      values: _values,
      result: result,
      material: _selectedMaterial?.snapshot(),
      dustTypeName: _dustTypeName,
      workMode: _workMode,
      dpAllowed: _values['dpAllowed'],
      gasTemperature: _values['gasTemperature'],
      aggressive: _aggressive,
      sizeName: _selectedSize?.name,
      constructionC: _constructionCOverride ?? widget.constructionC?.call(),
    );
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.text_snippet_outlined),
            title: const Text('Текстовая сводка'),
            onTap: () => Navigator.pop(ctx, 'text'),
          ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: const Text('PDF-отчёт'),
            onTap: () => Navigator.pop(ctx, 'pdf'),
          ),
        ]),
      ),
    );
    if (choice == 'text') await report.shareText();
    if (choice == 'pdf') await report.sharePdf();
  }

  // --- Типоразмеры (#27) ---

  /// Типоразмеры формы текущего режима (конусные не показываются
  /// на цилиндрических вкладках и наоборот).
  List<CartridgeSize> get _shapeSizes => widget.sizes == null
      ? const []
      : widget.sizes!.items
          .where((s) => s.shape == widget.mode.shape)
          .toList();

  /// Выбранный типоразмер этой формы; null — не выбран / удалён из
  /// библиотеки / не принадлежит форме режима.
  CartridgeSize? get _selectedSize {
    final name = _selectedSizeName;
    if (name == null) return null;
    final s = widget.sizes?.find(name);
    if (s == null || s.shape != widget.mode.shape) return null;
    return s;
  }

  /// Маркер «(изменён)»: текущие размеры расходятся с выбранным
  /// типоразмером. Правка не блокируется — только подпись.
  bool get _selectedSizeModified {
    final s = _selectedSize;
    return s != null && !sizeMatchesValues(s, _values);
  }

  /// Подставить размеры типоразмера в поля (правка не блокируется).
  void _applySize(CartridgeSize s) {
    for (final e in sizeValues(s).entries) {
      final c = _controllers[e.key];
      if (c != null) c.text = _toText(e.value);
    }
    setState(() => _selectedSizeName = s.name);
  }

  /// Текущие размеры формы как [CartridgeSize] с именем [name]
  /// (форма — по режиму вкладки). [note]/[photos] — только при перезаписи
  /// существующей записи (#78): размеры меняются, примечание и фото
  /// сохраняются; при «сохранить как» запись новая — без них.
  CartridgeSize _sizeFromValues(String name,
      {String? note, List<String> photos = const []}) {
    final v = _values;
    double? val(String key) => v[key];
    return switch (widget.mode.shape) {
      FilterShape.cylinder => CartridgeSize(
          name: name,
          shape: widget.mode.shape,
          height: val('height') ?? 0,
          capsHeight: val('capsHeight') ?? 0,
          dOut: val('dOut'),
          dIn: val('dIn'),
          note: note,
          photos: photos,
        ),
      FilterShape.cone => CartridgeSize(
          name: name,
          shape: widget.mode.shape,
          height: val('height') ?? 0,
          capsHeight: val('capsHeight') ?? 0,
          dOutTop: val('dOutTop'),
          dOutBottom: val('dOutBottom'),
          dInBottom: val('dInBottom'),
          note: note,
          photos: photos,
        ),
    };
  }

  /// Показать ошибки валидации типоразмера.
  void _showSizeErrors(List<String> errors) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(errors.join('\n'))),
    );
  }

  /// Сохранить текущие размеры как типоразмер (диалог имени).
  Future<void> _saveAsSize() async {
    final store = widget.sizes;
    if (store == null) return;
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => const _SizeNameDialog(),
    );
    if (name == null) return; // отмена

    final size = _sizeFromValues(name.trim());
    final errors = validateCartridgeSize(size,
        nameTaken: (normalized) => store.nameExists(normalized));
    if (errors.isNotEmpty) {
      if (mounted) _showSizeErrors(errors);
      return; // жёсткая валидация блокирует сохранение
    }
    await store.add(size);
    setState(() => _selectedSizeName = size.name);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Типоразмер «${size.name}» сохранён'),
            duration: const Duration(seconds: 2)),
      );
    }
  }

  /// Переименовать выбранный типоразмер (#60): диалог с текущим именем,
  /// валидация непустого уникального имени; выбор сохраняется за
  /// переименованной записью.
  Future<void> _renameSelectedSize() async {
    final store = widget.sizes;
    final s = _selectedSize;
    if (store == null || s == null) return;
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => _SizeNameDialog(
        title: 'Переименовать типоразмер',
        initialValue: s.name,
        confirmLabel: 'Переименовать',
        helperText: 'Размеры записи не изменятся — только название',
      ),
    );
    if (name == null) return; // отмена
    final renamed = CartridgeSize(
      name: name.trim(),
      shape: s.shape,
      height: s.height,
      capsHeight: s.capsHeight,
      dOut: s.dOut,
      dIn: s.dIn,
      dOutTop: s.dOutTop,
      dOutBottom: s.dOutBottom,
      dInBottom: s.dInBottom,
      note: s.note,
      photos: s.photos, // #78: переименование не трогает фото
    );
    final errors = validateCartridgeSize(renamed,
        nameTaken: (normalized) =>
            store.nameExists(normalized, except: s.name));
    if (errors.isNotEmpty) {
      if (mounted) _showSizeErrors(errors);
      return; // конфликт имён / пустое имя — блокируем
    }
    await store.update(s.name, renamed);
    setState(() => _selectedSizeName = renamed.name);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Типоразмер переименован в «${renamed.name}»'),
            duration: const Duration(seconds: 2)),
      );
    }
  }

  /// Перезаписать выбранный типоразмер текущими размерами формы (#60),
  /// с подтверждением. После перезаписи маркер «(изменён)» снимается.
  Future<void> _updateSelectedSizeFromFields() async {
    final store = widget.sizes;
    final s = _selectedSize;
    if (store == null || s == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Записать текущие размеры в «${s.name}»?'),
        content: const Text('Сохранённые размеры типоразмера будут заменены. '
            'Фото и примечание сохранятся.'),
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
    // #78: перезапись меняет только размеры — примечание и фото записи
    // переносятся из существующей.
    final size = _sizeFromValues(s.name, note: s.note, photos: s.photos);
    final errors = validateCartridgeSize(size,
        nameTaken: (normalized) =>
            store.nameExists(normalized, except: s.name));
    if (errors.isNotEmpty) {
      if (mounted) _showSizeErrors(errors);
      return;
    }
    await store.update(s.name, size);
    setState(() {}); // маркер «(изменён)» пересчитается и снимется
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Типоразмер «${s.name}» обновлён'),
            duration: const Duration(seconds: 2)),
      );
    }
  }

  /// Удалить выбранный типоразмер с подтверждением (#59).
  /// Значения в полях формы не трогаем — пропадает только связь
  /// с типоразмером (выбор сбрасывается в «не выбран»).
  Future<void> _deleteSelectedSize() async {
    final store = widget.sizes;
    final s = _selectedSize;
    if (store == null || s == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить типоразмер «${s.name}»?'),
        content: const Text('Действие необратимо.'),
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
    await store.remove(s.name);
    // #61: файлы фото удаляются вместе с типоразмером.
    await widget.sizePhotos?.deleteAll(s.photos);
    setState(() => _selectedSizeName = null);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Типоразмер «${s.name}» удалён'),
            duration: const Duration(seconds: 2)),
      );
    }
  }

  // --- Секции (#28) ---

  static const _geometryKeys = {
    'height', 'dOut', 'dIn', 'dOutTop', 'dOutBottom', 'dInBottom', 'capsHeight',
  };
  static const _pleatKeys = {'beta', 'targetArea', 'gap', 'kEff'};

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

  Widget _field(FieldDef f) {
    final missing = _missing.contains(f.key);
    return _InputField(
      field: f,
      controller: _controllers[f.key]!,
      focusNode: _focusNodes[f.key]!,
      textInputAction: _actionFor(f.key),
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

  // --- Фото типоразмера (#61) ---

  /// Горизонтальная лента миниатюр + плитка «добавить» в конце.
  Widget _photoStrip(CartridgeSize size) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        height: 72,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (var i = 0; i < size.photos.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _photoThumb(size, i),
              ),
            // Плитка «+» → выбор источника (камера/галерея).
            // Во время добавления (#77) — заблокирована, рядом индикатор.
            InkWell(
              onTap: _addingPhoto ? null : () => _addPhoto(size),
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

  Widget _photoThumb(CartridgeSize size, int index) {
    final store = widget.sizePhotos!;
    final name = size.photos[index];
    return InkWell(
      onTap: () => _openPhoto(size, index),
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

  /// BottomSheet выбора источника → съёмка/галерея → сохранение в
  /// хранилище и запись имени файла в типоразмер.
  Future<void> _addPhoto(CartridgeSize size) async {
    final picker = ImagePicker();
    final source = await showModalBottomSheet<ImageSource>(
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
        final name = await widget.sizePhotos!.add(picked.path);
        await widget.sizes!
            .update(size.name, size.withPhotos([...size.photos, name]));
        // store.update дёргает слушателя → перестройка; setState не нужен.
        return;
      }
      final picked = await picker.pickMultiImage(
        maxWidth: SizePhotoStore.maxSide.toDouble(),
        maxHeight: SizePhotoStore.maxSide.toDouble(),
        imageQuality: SizePhotoStore.jpegQuality,
      );
      if (picked.isEmpty) return;
      if (mounted) setState(() => _photoAddTotal = picked.length);
      final report = await widget.sizePhotos!.addAll(
        [for (final f in picked) f.path],
        onProgress: (done, total) {
          if (mounted) setState(() => _photoAddDone = done);
        },
      );
      if (report.added.isNotEmpty) {
        await widget.sizes!.update(
            size.name, size.withPhotos([...size.photos, ...report.added]));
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
  Future<void> _openPhoto(CartridgeSize size, int index) async {
    final store = widget.sizePhotos!;
    final files = await Future.wait(size.photos.map(store.fileFor));
    if (!mounted) return;
    final deleted = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) =>
            SizePhotoViewer(files: files, initialIndex: index),
      ),
    );
    if (deleted == null) return; // просмотр без удаления
    final name = size.photos[deleted];
    final rest = [...size.photos]..removeAt(deleted);
    await widget.sizes!.update(size.name, size.withPhotos(rest));
    await store.deleteAll([name]);
  }

  Widget _sizesSection() {
    final sizes = _shapeSizes;
    final selected = _selectedSize;
    final summary = selected == null
        ? (sizes.isEmpty ? 'библиотека пуста' : 'не выбран')
        : _selectedSizeModified
            ? '${selected.name} (изменён)'
            : selected.name;
    return _section(
      key: 'sizes',
      title: 'Типоразмер',
      summary: summary,
      children: [
        DropdownButtonFormField<String>(
          initialValue: selected?.name,
          decoration: const InputDecoration(labelText: 'Типоразмер'),
          hint: Text(sizes.isEmpty
              ? 'Библиотека пуста — сохраните текущие размеры'
              : 'Выбрать типоразмер'),
          items: [
            for (final s in sizes)
              DropdownMenuItem(value: s.name, child: Text(s.name)),
          ],
          onChanged: (name) {
            if (name == null) return;
            final s = widget.sizes!.find(name);
            if (s != null) _applySize(s);
          },
        ),
        Row(children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _saveAsSize,
                icon: const Icon(Icons.bookmark_add_outlined),
                label: const Text('Сохранить текущие как типоразмер'),
              ),
            ),
          ),
          // Управление выбранным типоразмером (#59 удаление,
          // #60 переименование/перезапись): активны только при выборе.
          IconButton(
            tooltip: 'Переименовать типоразмер',
            onPressed: selected == null ? null : _renameSelectedSize,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: 'Обновить из текущих размеров',
            onPressed:
                selected == null ? null : _updateSelectedSizeFromFields,
            icon: const Icon(Icons.sync),
          ),
          IconButton(
            tooltip: 'Удалить типоразмер',
            onPressed: selected == null ? null : _deleteSelectedSize,
            icon: const Icon(Icons.delete_outline),
          ),
        ]),
        // Лента фото изделия (#61): видна только при выбранном типоразмере
        // и доступном фото-хранилище.
        if (selected != null && widget.sizePhotos != null)
          _photoStrip(selected),
      ],
    );
  }

  Widget _geometrySection() {
    final summary = widget.mode.shape == FilterShape.cylinder
        ? '${_fmt('height')} × ⌀${_fmt('dOut')}/${_fmt('dIn')}'
        : '${_fmt('height')} × ⌀${_fmt('dOutTop')}/${_fmt('dOutBottom')}';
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
    final summary = widget.mode.mode == CalcMode.byBeta
        ? 'β=${_fmt('beta')}, g=${_fmt('gap')}, k_eff=${_fmt('kEff')}'
        : 'A=${_fmt('targetArea')} м², g=${_fmt('gap')}, k_eff=${_fmt('kEff')}';
    return _section(
      key: 'pleat',
      title: 'Гофрировка',
      summary: summary,
      children: [
        for (final f in widget.mode.fields)
          if (_pleatKeys.contains(f.key)) _field(f),
      ],
    );
  }

  Widget _materialSection() {
    final m = _selectedMaterial;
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
        DropdownButtonFormField<String>(
          initialValue: m?.name,
          decoration: const InputDecoration(labelText: 'Материал'),
          hint: const Text('Выбрать из справочника'),
          items: [
            for (final item in widget.materials?.items ?? <FilterMaterial>[])
              DropdownMenuItem(value: item.name, child: Text(item.name)),
          ],
          onChanged: (name) {
            if (name == null) return;
            setState(() {
              _materialName = name;
              final sel = _selectedMaterial;
              if (sel != null) {
                _materialTApplied = sel.t;
                _controllers['thickness']?.text = _toText(sel.t);
              }
            });
            widget.bus.update('material', name, this);
          },
        ),
        if (m != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              [
                m.group,
                'P = ${_toText(m.perm)} л/(м²·с)',
                if (m.tMax != null) 't до ${_toText(m.tMax!)} °C',
                if (m.chemResistant != null)
                  'химстойкость: ${m.chemResistant! ? 'да' : 'нет'}',
                if (_materialModified) 'толщина изменена вручную',
              ].join(' · '),
              style: TextStyle(
                  fontSize: 12,
                  color: _materialModified ? Colors.amber : Colors.blueGrey),
            ),
          ),
        _field(thicknessField),
      ],
    );
  }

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
        DropdownButtonFormField<WorkMode>(
          initialValue: _workMode,
          decoration: const InputDecoration(labelText: 'Режим работы'),
          items: const [
            DropdownMenuItem(
                value: WorkMode.pulse, child: Text('Импульсная продувка')),
            DropdownMenuItem(
                value: WorkMode.static_,
                child: Text('Статический (без продувки)')),
          ],
          onChanged: (mode) {
            if (mode == null) return;
            setState(() => _workMode = mode);
            widget.bus.update('workMode', mode, this);
            _recalc();
          },
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: widget.dust?.find(_dustTypeName ?? '')?.name,
          decoration: const InputDecoration(labelText: 'Тип пыли'),
          hint: const Text('Выбрать из справочника'),
          items: [
            for (final d in widget.dust?.items ?? <DustType>[])
              DropdownMenuItem(value: d.name, child: Text(d.name)),
          ],
          // В статическом режиме норма по пыли не применяется — серым.
          onChanged: !pulse
              ? null
              : (name) {
                  if (name == null) return;
                  setState(() => _dustTypeName = name);
                  widget.bus.update('dustType', name, this);
                  _recalc();
                },
        ),
        if (!pulse)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'В статическом режиме норма по пыли не применяется',
              style: TextStyle(fontSize: 12, color: Colors.blueGrey),
            ),
          ),
        const SizedBox(height: 10),
        _field(flowField),
        _field(kDpAllowedField),
        _field(kGasTemperatureField),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Агрессивная среда'),
          value: _aggressive,
          onChanged: (v) {
            setState(() => _aggressive = v);
            widget.bus.update('aggressive', v, this);
            _recalc();
          },
        ),
      ],
    );
  }

  /// Плашка вместо результатов, когда обязательные поля не заполнены.
  Widget _missingCard() {
    return Card(
      color: Colors.amber.withValues(alpha: 0.08),
      child: const Padding(
        padding: EdgeInsets.all(16),
        child: Row(children: [
          Icon(Icons.warning_amber, color: Colors.amber),
          SizedBox(width: 8),
          Expanded(child: Text('Заполните обязательные поля')),
        ]),
      ),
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
    final result = _result;
    return Column(children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: [
            if (widget.sizes != null) _sizesSection(),
            _geometrySection(),
            _pleatSection(),
            if (widget.materials != null) _materialSection(),
            _conditionsSection(),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: CartridgeDiagram(
                  shape: widget.mode.shape,
                  values: _values,
                  result: result,
                  focusedKey: _focusedKey,
                  onDimensionTap: _focusField,
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (result != null)
              ResultsView(
                result: result,
                isCone: widget.mode.shape == FilterShape.cone,
                isByArea: widget.mode.mode == CalcMode.byArea,
                isStatic: _workMode == WorkMode.static_,
                dpAllowed: _values['dpAllowed'],
              )
            else
              _missingCard(),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _save,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Сохранить'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: result == null ? null : _share,
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Поделиться'),
                ),
              ),
              if (widget.sizes != null)
                IconButton(
                  onPressed: _saveAsSize,
                  icon: const Icon(Icons.bookmark_add_outlined),
                  tooltip: 'Сохранить размеры как типоразмер',
                ),
            ]),
          ],
        ),
      ),
      if (_anyFieldFocused) _doneBar(),
    ]);
  }
}

/// Диалог ввода имени сохраняемого расчёта.
class _SaveDialog extends StatefulWidget {
  final String suggested;

  const _SaveDialog({required this.suggested});

  @override
  State<_SaveDialog> createState() => _SaveDialogState();
}

class _SaveDialogState extends State<_SaveDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.suggested);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Сохранить расчёт'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Имя',
          hintText: 'Например: Объект «Цех №3» или ФВ-450',
          helperText: 'По имени расчёт будет виден в истории',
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
class _InputField extends StatelessWidget {
  final FieldDef field;
  final TextEditingController controller;
  final FocusNode focusNode;
  final TextInputAction textInputAction;
  final String? errorText;

  const _InputField({
    required this.field,
    required this.controller,
    required this.focusNode,
    required this.textInputAction,
    this.errorText,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        keyboardType:
            const TextInputType.numberWithOptions(decimal: true, signed: false),
        inputFormatters: [kNumberInputFormatter],
        textInputAction: textInputAction,
        decoration: InputDecoration(
          labelText: field.label,
          suffixText: field.unit == '—' ? null : field.unit,
          errorText: errorText,
          isDense: true,
          suffixIconConstraints:
              const BoxConstraints(minWidth: 0, minHeight: 0),
          suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
            if (controller.text.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.clear, size: 18),
                tooltip: 'Очистить',
                visualDensity: VisualDensity.compact,
                onPressed: () => controller.clear(),
              ),
            if (field.hint.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.info_outline, size: 18),
                tooltip: 'Подсказка',
                visualDensity: VisualDensity.compact,
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  showDragHandle: true,
                  builder: (ctx) => SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(field.label,
                              style:
                                  Theme.of(ctx).textTheme.titleMedium),
                          const SizedBox(height: 8),
                          Text(field.hint),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
