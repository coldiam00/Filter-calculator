import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/history_store.dart';
import '../engine/calculator.dart';
import '../share/report.dart';
import 'fields.dart';
import 'results_view.dart';

/// Экран одного режима расчёта: поля ввода + живой результат.
class ModeScreen extends StatefulWidget {
  final ModeDef mode;
  final Map<String, double>? initialValues;

  const ModeScreen({super.key, required this.mode, this.initialValues});

  @override
  State<ModeScreen> createState() => _ModeScreenState();
}

class _ModeScreenState extends State<ModeScreen>
    with AutomaticKeepAliveClientMixin {
  final _controllers = <String, TextEditingController>{};
  final _store = HistoryStore();
  late CalcResult _result;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    for (final f in widget.mode.fields) {
      final initial = widget.initialValues?[f.key] ?? f.defaultValue;
      _controllers[f.key] =
          TextEditingController(text: _toText(initial))
            ..addListener(_recalc);
    }
    _recalc();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  static String _toText(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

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
      _result = FilterCalculator.calculate(widget.mode.buildInputs(_values));
    });
  }

  Future<void> _save() async {
    await _store.add(HistoryEntry(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      createdAt: DateTime.now(),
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
    final report = ReportBuilder(
        mode: widget.mode, values: _values, result: _result);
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
                const SizedBox(height: 8),
                for (final f in widget.mode.fields) _InputField(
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
        ]),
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
