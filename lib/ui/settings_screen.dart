import 'package:flutter/material.dart';

import '../data/settings_store.dart';
import '../engine/c_calibrator.dart';

/// Экран «Настройки»: константа конструкции C (#26).
/// На расчётных экранах поля C нет — редактирование только здесь.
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
    _c = TextEditingController(text: _fmt(widget.settings.constructionC));
    widget.settings.addListener(_onSettingsChanged);
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettingsChanged);
    _c.dispose();
    super.dispose();
  }

  void _onSettingsChanged() {
    // Например, после «Сохранить как константу» в калибраторе.
    setState(() {
      _c.text = _fmt(widget.settings.constructionC);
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
    final validation = validateConstructionC(v);
    if (validation != null) {
      setState(() {
        _error = validation;
        _saved = false;
      });
      return;
    }
    await widget.settings.setConstructionC(v);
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
        Text('Константа конструкции C',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        const Text(
          'C — сопротивление конструкции картриджа при скорости 1 м/мин '
          '(Па на м/мин): течение в каналах гофры, поворот потока, '
          'сердцевина. От материала полотна не зависит.',
        ),
        const SizedBox(height: 4),
        const Row(children: [
          Icon(Icons.warning_amber, size: 16, color: Colors.amber),
          SizedBox(width: 6),
          Expanded(
            child: Text(
              'Значение по умолчанию 135 — предварительное, подлежит '
              'калибровке по замеру чистого картриджа.',
              style: TextStyle(color: Colors.amber),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: TextField(
              controller: _c,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText:
                    'C, Па на м/мин (${_fmt(kMinConstructionC)}–${_fmt(kMaxConstructionC)})',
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
        const SizedBox(height: 16),
        OutlinedButton.icon(
          icon: const Icon(Icons.tune),
          label: const Text('Калибровать'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => CalibratorScreen(settings: widget.settings),
          )),
        ),
      ]),
    );
  }
}

/// Калибратор C: замер чистого картриджа → константа конструкции (#26).
class CalibratorScreen extends StatefulWidget {
  final AppSettings settings;

  const CalibratorScreen({super.key, required this.settings});

  @override
  State<CalibratorScreen> createState() => _CalibratorScreenState();
}

class _CalibratorScreenState extends State<CalibratorScreen> {
  final _area = TextEditingController();
  final _flow = TextEditingController();
  final _perm = TextEditingController();
  final _dp = TextEditingController();
  CalibrateCResult? _result;
  bool _saved = false;

  @override
  void dispose() {
    for (final c in [_area, _flow, _perm, _dp]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _parse(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.'));

  void _calculate() {
    final a = _parse(_area);
    final q = _parse(_flow);
    final p = _parse(_perm);
    final dp = _parse(_dp);
    setState(() {
      _saved = false;
      if (a == null || q == null || p == null || dp == null) {
        _result = CalibrateCResult.fail('Заполните все четыре поля числами');
      } else {
        _result = calibrateConstructionC(
            area: a, flow: q, permeability: p, dpMeasured: dp);
      }
    });
  }

  Future<void> _saveAsConstant() async {
    final c = _result?.c;
    if (c == null) return; // результат с ошибкой не сохраняем
    try {
      await widget.settings.setConstructionC(c);
      if (!mounted) return; // #104: экран закрыт во время записи
      setState(() => _saved = true);
    } catch (e) {
      // Вне диапазона 50–400: показываем сообщение валидации.
      if (!mounted) return; // #104
      setState(() =>
          _result = CalibrateCResult.fail('$e',
              velocity: _result!.velocity, mediaDrop: _result!.mediaDrop));
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Scaffold(
      appBar: AppBar(title: const Text('Калибровка C')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text(
          'Замерьте сопротивление чистого картриджа при известном расходе '
          'и введите данные замера. Калибратор выделит сопротивление '
          'конструкции из аддитивной модели ΔP₀.',
        ),
        const SizedBox(height: 12),
        _field(_area, 'Площадь картриджа A, м²'),
        _field(_flow, 'Расход Q, м³/ч'),
        _field(_perm, 'Проницаемость полотна P, л/(м²·с)'),
        _field(_dp, 'Измеренное ΔP чистого картриджа, Па'),
        FilledButton.icon(
            onPressed: _calculate,
            icon: const Icon(Icons.calculate),
            label: const Text('Рассчитать')),
        if (r != null) ...[
          const Divider(height: 32),
          if (r.velocity != null)
            _step('1. Скорость фильтрации',
                'v = Q / (60 · A) = ${r.velocity} м/мин'),
          if (r.mediaDrop != null)
            _step('2. Сопротивление полотна',
                'ΔP_полотна = 200 · (v · 1000 / 60) / P = ${r.mediaDrop} Па'),
          if (r.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(r.error!,
                  style: const TextStyle(color: Colors.red)),
            ),
          if (r.c != null) ...[
            _step('3. Константа конструкции',
                'C = (ΔP_изм − ΔP_полотна) / v = ${r.c} Па на м/мин'),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _saved ? null : _saveAsConstant,
              icon: const Icon(Icons.save),
              label: Text(_saved ? 'Сохранено' : 'Сохранить как константу'),
            ),
          ],
        ],
      ]),
    );
  }

  Widget _step(String title, String text) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(text),
        ]),
      );

  Widget _field(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: label),
        ),
      );
}
