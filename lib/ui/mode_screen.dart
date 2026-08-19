import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../data/cartridge_size.dart';
import '../data/catalog_store.dart';
import '../data/history_store.dart';
import '../data/param_bus.dart';
import '../engine/calculator.dart';
import '../share/report.dart';
import 'fields.dart';
import 'results_view.dart';

/// Экран одного режима расчёта: поля ввода + живой результат.
class ModeScreen extends StatefulWidget {
  final ModeDef mode;
  final ParamBus bus;
  final Map<String, double>? initialValues;

  /// Константа конструкции C из настроек (#26) — геттер, чтобы
  /// перерасчёт брал актуальное значение. null → умолчание ядра.
  final double Function()? constructionC;

  /// Библиотека типоразмеров (#27); null — блок типоразмеров скрыт.
  final CatalogStore<CartridgeSize>? sizes;

  const ModeScreen({
    super.key,
    required this.mode,
    required this.bus,
    this.initialValues,
    this.constructionC,
    this.sizes,
  });

  @override
  State<ModeScreen> createState() => _ModeScreenState();
}

class _ModeScreenState extends State<ModeScreen>
    with AutomaticKeepAliveClientMixin {
  final _controllers = <String, TextEditingController>{};
  final _store = HistoryStore();
  late CalcResult _result;

  /// Флаг: текст контроллера меняется из шины, не писать обратно.
  bool _applyingFromBus = false;

  /// Выбранный типоразмер (#27); ручная правка размеров → «(изменён)».
  String? _selectedSizeName;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    for (final f in widget.mode.fields) {
      // Приоритет: значение из истории > общая шина > дефолт режима.
      final initial =
          widget.initialValues?[f.key] ?? widget.bus.get(f.key) ?? f.defaultValue;
      _controllers[f.key] = TextEditingController(text: _toText(initial))
        ..addListener(() => _onFieldChanged(f.key));
    }
    widget.bus.addListener(_onBusChanged);
    widget.sizes?.addListener(_onSizesChanged);
    _recalc();
  }

  @override
  void dispose() {
    widget.bus.removeListener(_onBusChanged);
    widget.sizes?.removeListener(_onSizesChanged);
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _onSizesChanged() => setState(() {});

  static String _toText(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  void _onFieldChanged(String key) {
    if (_applyingFromBus) return;
    final v =
        double.tryParse(_controllers[key]!.text.replaceAll(',', '.'));
    if (v != null) widget.bus.update(key, v, this);
    _recalc();
  }

  /// Подхват значений, изменённых в других вкладках или из истории.
  void _onBusChanged() {
    if (widget.bus.lastSource == this) return;
    _applyingFromBus = true;
    try {
      for (final f in widget.mode.fields) {
        final v = widget.bus.get(f.key);
        if (v == null) continue;
        final c = _controllers[f.key]!;
        final current = double.tryParse(c.text.replaceAll(',', '.'));
        if (current != v) {
          c.text = _toText(v);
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

  void _recalc() {
    setState(() {
      _result = FilterCalculator.calculate(widget.mode
          .buildInputs(_values, constructionC: widget.constructionC?.call()));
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

    await _store.add(HistoryEntry(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      createdAt: DateTime.now(),
      name: name.trim(),
      modeTitle: widget.mode.title,
      modeIndex: kModes.indexOf(widget.mode),
      values: _values,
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
    final report =
        ReportBuilder(mode: widget.mode, values: _values, result: _result);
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

  /// Сохранить текущие размеры как типоразмер (диалог имени).
  Future<void> _saveAsSize() async {
    final store = widget.sizes;
    if (store == null) return;
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => const _SizeNameDialog(),
    );
    if (name == null) return; // отмена

    final v = _values;
    double? val(String key) => v[key];
    final size = switch (widget.mode.shape) {
      FilterShape.cylinder => CartridgeSize(
          name: name.trim(),
          shape: widget.mode.shape,
          height: val('height') ?? 0,
          capsHeight: val('capsHeight') ?? 0,
          dOut: val('dOut'),
          dIn: val('dIn'),
        ),
      FilterShape.cone => CartridgeSize(
          name: name.trim(),
          shape: widget.mode.shape,
          height: val('height') ?? 0,
          capsHeight: val('capsHeight') ?? 0,
          dOutTop: val('dOutTop'),
          dOutBottom: val('dOutBottom'),
          dInBottom: val('dInBottom'),
        ),
    };
    final errors = validateCartridgeSize(size,
        nameTaken: (normalized) => store.nameExists(normalized));
    if (errors.isNotEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errors.join('\n'))),
        );
      }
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

  /// Выбор типоразмера с подписью состояния (#27).
  Widget _sizeSelector() {
    final sizes = _shapeSizes;
    final selected = _selectedSize;
    return Row(children: [
      Expanded(
        child: DropdownButtonFormField<String>(
          initialValue: selected?.name,
          decoration: const InputDecoration(
            labelText: 'Типоразмер',
            prefixIcon: Icon(Icons.straighten),
          ),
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
      ),
      if (selected != null) ...[
        const SizedBox(width: 8),
        Tooltip(
          message: _selectedSizeModified
              ? 'Размеры изменены вручную относительно типоразмера'
              : 'Размеры соответствуют типоразмеру',
          child: Text(
            _selectedSizeModified
                ? '${selected.name} (изменён)'
                : selected.name,
            style: TextStyle(
              fontSize: 12,
              color: _selectedSizeModified ? Colors.amber : Colors.blueGrey,
            ),
          ),
        ),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Входные данные',
                    style: Theme.of(context).textTheme.titleMedium),
                if (widget.sizes != null) ...[
                  const SizedBox(height: 8),
                  _sizeSelector(),
                ],
                const SizedBox(height: 8),
                for (final f in widget.mode.fields)
                  _InputField(
                    field: f,
                    controller: _controllers[f.key]!,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        ResultsView(
          result: _result,
          isCone: widget.mode.shape == FilterShape.cone,
          isByArea: widget.mode.mode == CalcMode.byArea,
        ),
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
              onPressed: _share,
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
    );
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
  const _SizeNameDialog();

  @override
  State<_SizeNameDialog> createState() => _SizeNameDialogState();
}

class _SizeNameDialogState extends State<_SizeNameDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Сохранить размеры как типоразмер'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Название',
          hintText: 'Например: ФВ-450',
          helperText: 'Сохранятся высота, крышки и диаметры текущего расчёта',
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

class _InputField extends StatelessWidget {
  final FieldDef field;
  final TextEditingController controller;

  const _InputField({required this.field, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        keyboardType:
            const TextInputType.numberWithOptions(decimal: true, signed: false),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
        ],
        decoration: InputDecoration(
          labelText: field.label,
          suffixText: field.unit == '—' ? null : field.unit,
          helperText: field.hint,
          helperMaxLines: 2,
          isDense: true,
        ),
      ),
    );
  }
}
