import 'package:flutter/material.dart';

import '../data/settings_store.dart';

/// Экран «Настройки»: предельная удельная нагрузка — потолок допустимой
/// скорости (#117, шаг 3). Константа конструкции C после #117 больше не
/// редактируется (осталась умолчанием ядра), калибратор удалён (шаг 6).
class SettingsScreen extends StatefulWidget {
  final AppSettings settings;

  const SettingsScreen({super.key, required this.settings});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _c;
  String? _error;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _c = TextEditingController(text: _fmt(widget.settings.velocityCeiling));
    widget.settings.addListener(_onSettingsChanged);
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettingsChanged);
    _c.dispose();
    super.dispose();
  }

  void _onSettingsChanged() {
    setState(() {
      _c.text = _fmt(widget.settings.velocityCeiling);
      _error = null;
    });
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  Future<void> _save() async {
    final v = double.tryParse(_c.text.trim().replaceAll(',', '.'));
    if (v == null) {
      setState(() {
        _error = 'Введите число';
        _saved = false;
      });
      return;
    }
    final validation = validateVelocityCeiling(v);
    if (validation != null) {
      setState(() {
        _error = validation;
        _saved = false;
      });
      return;
    }
    await widget.settings.setVelocityCeiling(v);
    if (!mounted) return; // #104: экран закрыт во время записи
    setState(() {
      _error = null;
      _saved = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('Предельная удельная нагрузка',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        const Text(
          'Предельная удельная нагрузка — расход воздуха на квадратный метр '
          'фильтрующей поверхности. Она напрямую определяет требуемую '
          'площадь, а значит размер и цену изделия.',
        ),
        const SizedBox(height: 8),
        const Text(
          'Отраслевые источники дают 0,45–1,4 м/мин, поставщики оборудования '
          'ориентируют на 0,5–0,8, собственные испытания шли на 1,4–2,7.',
        ),
        const SizedBox(height: 8),
        const Text(
          'При выбранном типе пыли обычно решает норма по пыли; потолок '
          'срабатывает, когда пыль не выбрана или режим статический.',
        ),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: TextField(
              controller: _c,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText:
                    'Предельная нагрузка, м/мин (${_fmt(kMinVelocityCeiling)}–${_fmt(kMaxVelocityCeiling)})',
                errorText: _error,
              ),
              onChanged: (_) => setState(() {
                _error = null;
                _saved = false;
              }),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: FilledButton(
                onPressed: _save, child: const Text('Сохранить')),
          ),
        ]),
        if (_saved)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('Сохранено', style: TextStyle(color: Colors.green)),
          ),
      ]),
    );
  }
}
