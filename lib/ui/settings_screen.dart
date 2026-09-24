import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/settings_excel.dart';
import '../data/settings_store.dart';
import '../theme.dart';

/// Экран «Настройки»: предельная удельная нагрузка — потолок допустимой
/// скорости (#117, шаг 3). Константа конструкции C после #117 больше не
/// редактируется (осталась умолчанием ядра), калибратор удалён (шаг 6).
///
/// Здесь же обмен параметрами производства файлом (#122, пункт B2):
/// отдельный маленький .xlsx, а не лист в файле справочника пыли —
/// отправляя коллеге список пыли, человек не должен вместе с ним отдавать
/// параметры своего производства.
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

  /// Экспорт параметров производства в .xlsx (#122, пункт B2).
  Future<void> _exportExcel() async {
    try {
      final bytes = exportProductionSettingsExcel(
          velocityCeiling: widget.settings.velocityCeiling);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/production_settings_'
          '${DateTime.now().millisecondsSinceEpoch}.xlsx');
      await file.writeAsBytes(bytes);
      await Share.shareXFiles([XFile(file.path)],
          text: 'Параметры производства (Excel)');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Выгружены параметры этого производства')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Ошибка экспорта: $e')));
    }
  }

  /// Импорт параметров производства из .xlsx (#122, пункт B2):
  /// выбор файла → разбор → предпросмотр → применение.
  Future<void> _importExcel() async {
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: 'Импорт параметров производства',
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    try {
      final f = picked.files.first;
      // #113: file_picker может вернуть запись без байтов и без пути —
      // тогда `f.path!` давал «Null check operator used on a null value».
      if (f.bytes == null && f.path == null) {
        throw const FormatException('Не удалось прочитать выбранный файл');
      }
      final bytes = f.bytes ?? await File(f.path!).readAsBytes();
      final preview = parseProductionSettingsExcel(bytes);
      if (!mounted) return;
      final confirmed = await _showImportPreview(preview);
      if (confirmed != true || !mounted) return;
      await applyProductionSettingsExcel(widget.settings, preview);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Параметры производства применены')));
    } on FormatException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Ошибка импорта: ${e.message}')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Ошибка импорта: $e')));
    }
  }

  /// Предпросмотр импорта: что приедет, что пропущено, где ошибки.
  /// Кнопка применения не показывается, пока в файле есть ошибки:
  /// импорт применяется целиком или не применяется вовсе (#122, пункт A4).
  Future<bool?> _showImportPreview(SettingsExcelPreview preview) async {
    final errorColor = Theme.of(context).colorScheme.error;
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Импорт Excel: предпросмотр'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(shrinkWrap: true, children: [
            Text('Прочитано строк: ${preview.totalRows}'),
            if (preview.velocityCeiling != null)
              Text('Предельная удельная нагрузка: '
                  '${_fmt(preview.velocityCeiling!)} м/мин '
                  '(сейчас ${_fmt(widget.settings.velocityCeiling)})'),
            if (preview.skipped.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final s in preview.skipped) Text('$s'),
            ],
            Text('Ошибок: ${preview.errors.length}',
                style: preview.errors.isEmpty
                    ? null
                    : TextStyle(color: errorColor)),
            if (preview.errors.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final e in preview.errors)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text('$e', style: TextStyle(color: errorColor)),
                ),
              const SizedBox(height: 8),
              Text('Файл с ошибками не применяется: исправьте строки '
                  'и повторите импорт.',
                  style: TextStyle(color: errorColor)),
            ],
            if (!preview.hasValues && preview.errors.isEmpty) ...[
              const SizedBox(height: 8),
              Text('Поддерживаемых параметров в файле нет — применять нечего.',
                  style: TextStyle(color: errorColor)),
            ],
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          if (preview.hasValues && preview.errors.isEmpty)
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Применить')),
        ],
      ),
    );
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
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Сохранено',
                style: TextStyle(color: statusOkColor(context))),
          ),
        const SizedBox(height: 20),
        const Divider(),
        const SizedBox(height: 8),
        Text('Обмен параметрами производства',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        const Text(
          'Отдельный файл: справочники пыли и материалов в него не '
          'попадают. Отправляя коллеге список пыли, вы не отдаёте вместе '
          'с ним параметры своего производства.',
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
              onPressed: _exportExcel,
              icon: const Icon(Icons.file_download_outlined),
              label: const Text('Экспорт Excel (.xlsx)')),
          OutlinedButton.icon(
              onPressed: _importExcel,
              icon: const Icon(Icons.file_upload_outlined),
              label: const Text('Импорт Excel (.xlsx)')),
        ]),
      ]),
    );
  }
}
