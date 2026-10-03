import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/catalog_store.dart';
import '../data/data_backups.dart';
import '../data/material.dart' as mat;
import '../data/material_excel.dart';
import '../share/file_delivery.dart';
import '../theme.dart';

/// Экран справочника материалов: список с группировкой, поиск,
/// фильтр по группе, сортировка, CRUD, экспорт/импорт JSON.
class MaterialsScreen extends StatefulWidget {
  final CatalogStore<mat.FilterMaterial> catalog;

  /// Резервные копии перед импортом (#193); null — рядом с рабочим
  /// файлом справочника (в продакшне это папка данных приложения).
  final DataBackups? backups;

  const MaterialsScreen({super.key, required this.catalog, this.backups});

  @override
  State<MaterialsScreen> createState() => _MaterialsScreenState();
}

class _MaterialsScreenState extends State<MaterialsScreen> {
  String _search = '';
  String? _groupFilter;
  bool _sortByGroup = false;

  CatalogStore<mat.FilterMaterial> get catalog => widget.catalog;

  DataBackups get _backups =>
      widget.backups ?? DataBackups.besideFile(catalog.workingFile);

  /// Копия справочника перед импортом (#193). Не создалась —
  /// [BackupException], импорт не выполняется.
  Future<void> _backupBeforeImport(String how) => backupBeforeImport(
      catalog, _backups,
      what: BackupWhat.materials,
      label: 'Импорт справочника материалов ($how)');

  void _showBackupFailure(BackupException e) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e.message), duration: const Duration(seconds: 8)));
  }

  @override
  void initState() {
    super.initState();
    catalog.addListener(_onChange);
  }

  @override
  void dispose() {
    catalog.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() => setState(() {});

  List<mat.FilterMaterial> _visible() {
    final q = _search.trim().toLowerCase();
    var list = catalog.items.where((m) {
      if (_groupFilter != null && m.group != _groupFilter) return false;
      if (q.isEmpty) return true;
      return m.name.toLowerCase().contains(q) ||
          m.process.toLowerCase().contains(q);
    }).toList();
    list.sort((a, b) => _sortByGroup
        ? (a.group.compareTo(b.group) != 0
            ? a.group.compareTo(b.group)
            : a.name.compareTo(b.name))
        : a.name.compareTo(b.name));
    return list;
  }

  Future<void> _export() async {
    // Делимся только своими записями (без примеров) — #116, часть 2.
    final json = catalog.exportJsonForShare();
    try {
      final delivery = await deliverTextAsFile(
          text: json,
          subject: 'Справочник материалов (JSON)',
          fileName:
              'materials_${DateTime.now().millisecondsSinceEpoch}.json');
      if (mounted) showFileDeliveryResult(context, delivery);
    } catch (e) {
      // #113: отказ платформенного шаринга — снекбар, а не непойманное
      // исключение (образец — находка №5 из #104, mode_screen._share).
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Не удалось отправить справочник материалов: $e')));
      }
    }
  }

  /// Экспорт всего справочника в .xlsx и шаринг файла (#62).
  Future<void> _exportExcel() async {
    try {
      // Фильтр ставится НА МЕСТЕ ВЫЗОВА (#116, часть 2): уходят только
      // записи без метки «пример». Внутрь exportMaterialsExcel фильтр не
      // кладём — функция остаётся чистым экспортёром списка.
      final own =
          catalog.allItems.where((m) => !catalog.isExample(m.name)).toList();
      final bytes = exportMaterialsExcel(own);
      final delivery = await deliverFile(
          bytes: bytes,
          fileName:
              'materials_${DateTime.now().millisecondsSinceEpoch}.xlsx',
          shareText: 'Справочник материалов (Excel)');
      if (mounted) {
        showFileDeliveryResult(context, delivery,
            note: 'Выгружены только ваши записи — примеры не выгружаются');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Ошибка экспорта: $e')));
      }
    }
  }

  /// Есть ли записи без метки «пример» — по ним выбирается название
  /// пункта меню: «Скачать шаблон» при нуле своих записей (#116).
  bool get _hasOwnRecords =>
      catalog.allItems.any((m) => !catalog.isExample(m.name));

  /// Удалить все примеры: подтверждение с числом, затем снекбар (#116).
  Future<void> _removeAllExamples() async {
    final count = catalog.examplesCount;
    if (count == 0) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить все примеры?'),
        content: Text('Будет удалено $count примеров. '
            'Вернуть их через интерфейс нельзя.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Удалить')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await catalog.removeAllExamples();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Удалено $count примеров')));
    }
  }

  /// Импорт из .xlsx: выбор файла → разбор → предпросмотр → режим (#62).
  Future<void> _importExcel() async {
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: 'Импорт справочника материалов',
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
      final bytes =
          f.bytes ?? await File(f.path!).readAsBytes();
      final preview = parseMaterialsExcel(bytes, catalog);
      if (!mounted) return;
      final mode = await _showImportPreview(preview);
      if (mode == null || !mounted) return;
      await _backupBeforeImport(mode == MaterialImportMode.replace
          ? 'Excel, заменить'
          : 'Excel, объединить');
      await applyMaterialsExcelImport(catalog, preview, mode);
      if (mounted) {
        final removed =
            mode == MaterialImportMode.replace ? preview.removedOnReplace : 0;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Импортировано: добавлено ${preview.added}, '
                'обновлено ${preview.updated}'
                '${removed > 0 ? ', удалено $removed' : ''}')));
      }
    } on BackupException catch (e) {
      if (mounted) _showBackupFailure(e);
    } on FormatException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Ошибка импорта: ${e.message}')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Ошибка импорта: $e')));
      }
    }
  }

  /// Предпросмотр импорта: счётчики, ошибки строк, выбор режима.
  /// Возвращает выбранный режим или null (отмена).
  Future<MaterialImportMode?> _showImportPreview(
      MaterialExcelPreview preview) async {
    final mode = await showDialog<MaterialImportMode>(
      context: context,
      builder: (ctx) {
        final errorColor = Theme.of(ctx).colorScheme.error;
        return AlertDialog(
          title: const Text('Импорт Excel: предпросмотр'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(shrinkWrap: true, children: [
              Text('Прочитано строк: ${preview.totalRows}'),
              Text('Добавится: ${preview.added}'),
              Text('Обновится: ${preview.updated}'),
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
                Text('Пока в файле есть ошибки, из него не применится '
                    'ничего: ни новые записи, ни обновления. Исправьте '
                    'строки и повторите импорт.',
                    style: TextStyle(color: errorColor)),
              ],
              if (preview.items.isEmpty && preview.errors.isEmpty) ...[
                const SizedBox(height: 8),
                Text('Нет валидных записей — применять нечего.',
                    style: TextStyle(color: errorColor)),
              ],
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Отмена')),
            if (preview.items.isNotEmpty && preview.errors.isEmpty) ...[
              OutlinedButton(
                  onPressed: () =>
                      Navigator.pop(ctx, MaterialImportMode.replace),
                  child: const Text('Заменить всё')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, MaterialImportMode.merge),
                  child: const Text('Объединить')),
            ],
          ],
        );
      },
    );
    if (mode != MaterialImportMode.replace || !mounted) return mode;
    // «Заменить весь справочник» — явное подтверждение с числом удаляемых.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Заменить весь справочник?'),
        content: Text('Текущий справочник будет заменён содержимым файла. '
            'Будут удалены ${preview.removedOnReplace} существующих записей.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Заменить')),
        ],
      ),
    );
    return confirmed == true ? MaterialImportMode.replace : null;
  }

  Future<void> _import() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Импорт JSON (заменить полностью)'),
        content: TextField(
          controller: controller,
          maxLines: 10,
          decoration: const InputDecoration(
              hintText: 'Вставьте JSON справочника', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Импорт')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      // Нечитаемый JSON отбивается до копии: импорта всё равно не будет.
      jsonDecode(controller.text);
      await _backupBeforeImport('JSON, заменить');
      await catalog.importJson(controller.text);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Справочник импортирован')));
      }
    } on BackupException catch (e) {
      if (mounted) _showBackupFailure(e);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Ошибка импорта: $e')));
      }
    }
  }

  Future<void> _openEditor({mat.FilterMaterial? existing, mat.FilterMaterial? basedOn}) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => MaterialEditScreen(
          catalog: catalog, existing: existing, basedOn: basedOn),
    ));
  }

  @override
  Widget build(BuildContext context) {
    // #124: материал без группы не создаёт пункт «—» в фильтре по группе —
    // пустая группа (по isBlank) не группа, её в фильтре быть не должно.
    final groups = catalog.items
        .map((m) => m.group)
        .where((g) => !mat.FilterMaterial.isBlank(g))
        .toSet()
        .toList()
      ..sort();
    final items = _visible();

    // Группировка списка по полю group.
    final children = <Widget>[];
    String? lastGroup;
    for (final m in items) {
      // #124: заголовок секции — словами «Без группы», а не прочерк.
      // Ключ группировки — тоже по подписи: материалы с пустой группой
      // в разных вариантах записи («», «—») не дают двух секций.
      final groupLabel =
          mat.FilterMaterial.isBlank(m.group) ? 'Без группы' : m.group;
      if (groupLabel != lastGroup) {
        lastGroup = groupLabel;
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(groupLabel, style: Theme.of(context).textTheme.labelLarge),
        ));
      }
      children.add(_MaterialTile(
        material: m,
        catalog: catalog,
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) =>
                MaterialDetailScreen(catalog: catalog, name: m.name),
          ));
        },
      ));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Материалы'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'export':
                  _export();
                case 'import':
                  _import();
                case 'exportExcel':
                  _exportExcel();
                case 'importExcel':
                  _importExcel();
                case 'removeExamples':
                  _removeAllExamples();
                case 'sort':
                  setState(() => _sortByGroup = !_sortByGroup);
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(value: 'export', child: Text('Экспорт JSON')),
              const PopupMenuItem(
                  value: 'import', child: Text('Импорт JSON (заменить)')),
              PopupMenuItem(
                  value: 'exportExcel',
                  child: Text(_hasOwnRecords
                      ? 'Экспорт Excel (.xlsx)'
                      : 'Скачать шаблон')),
              const PopupMenuItem(
                  value: 'importExcel', child: Text('Импорт Excel (.xlsx)')),
              if (catalog.hasExamples)
                const PopupMenuItem(
                    value: 'removeExamples',
                    child: Text('Удалить все примеры')),
              PopupMenuItem(
                  value: 'sort',
                  child: Text(_sortByGroup
                      ? 'Сортировка: по группе'
                      : 'Сортировка: по названию')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.add),
        label: const Text('Добавить'),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(children: [
            Expanded(
              child: TextField(
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search), hintText: 'Поиск'),
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            const SizedBox(width: 8),
            // #56: ширина кнопки ограничена остатком строки, длинный
            // текст выбранного пункта сокращается многоточием (это подпись,
            // не число); меню пунктов не затрагивается.
            Expanded(
              child: DropdownButton<String?>(
                value: _groupFilter,
                hint: const Text('Группа'),
                isExpanded: true,
                items: [
                  const DropdownMenuItem(value: null, child: Text('Все')),
                  for (final g in groups)
                    DropdownMenuItem(value: g, child: Text(g)),
                ],
                onChanged: (v) => setState(() => _groupFilter = v),
              ),
            ),
          ]),
        ),
        Expanded(
          child: items.isEmpty
              ? const Center(child: Text('Ничего не найдено'))
              : ListView(children: children),
        ),
      ]),
    );
  }
}

class _MaterialTile extends StatelessWidget {
  final mat.FilterMaterial material;
  final CatalogStore<mat.FilterMaterial> catalog;
  final VoidCallback onTap;

  const _MaterialTile(
      {required this.material, required this.catalog, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final m = material;
    return ListTile(
      title: Text(m.name),
      // #124: при пустом процессе подзаголовка нет вовсе (subtitle: null),
      // а не прочерк под именем материала.
      subtitle: mat.FilterMaterial.isBlank(m.process) ? null : Text(m.process),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (catalog.isModified(m.name))
          Tooltip(
              message: 'Изменён относительно заводского',
              child: Icon(Icons.edit_note,
                  color: statusSecondaryColor(context))),
        ...m.provenance.entries
            .where((e) => e.value.tag == mat.Provenance.provisional)
            .take(1)
            .map((_) => Tooltip(
                message: 'Есть предварительные значения',
                child: Icon(Icons.warning_amber,
                    color: statusWarnColor(context)))),
        ...m.provenance.entries
            .where((e) => e.value.tag == mat.Provenance.fieldVerified)
            .take(1)
            .map((_) => Tooltip(
                message: 'Есть проверенные на объекте значения',
                child: Icon(Icons.check_circle,
                    color: statusOkColor(context)))),
      ]),
      onTap: onTap,
    );
  }
}

/// Метка достоверности: provisional — жёлтый значок «предварительное
/// значение», fieldVerified — зелёная галочка с «объект» и «дата».
class ProvenanceChip extends StatelessWidget {
  final mat.ProvenanceMark mark;

  const ProvenanceChip({super.key, required this.mark});

  @override
  Widget build(BuildContext context) {
    switch (mark.tag) {
      case mat.Provenance.provisional:
        return _Chip(
            icon: Icons.warning_amber,
            color: statusWarnColor(context),
            text: 'предварительное значение');
      case mat.Provenance.fieldVerified:
        final details = [
          if (mark.object != null) 'объект: ${mark.object}',
          if (mark.date != null) 'дата: ${mark.date}',
        ].join(', ');
        return _Chip(
            icon: Icons.check_circle,
            color: statusOkColor(context),
            text: details.isEmpty ? 'проверено на объекте' : details);
      case mat.Provenance.passport:
        return _Chip(
            icon: Icons.description_outlined,
            color: statusSecondaryColor(context),
            text: 'паспорт');
      case mat.Provenance.measured:
        return _Chip(
            icon: Icons.science_outlined,
            color: statusSecondaryColor(context),
            text: 'измерено');
    }
  }
}

class _Chip extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _Chip({required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 14, color: color),
      const SizedBox(width: 4),
      Flexible(
          child: Text(text, style: TextStyle(fontSize: 12, color: color))),
    ]);
  }
}

/// Карточка материала: все поля, метки достоверности, действия.
class MaterialDetailScreen extends StatelessWidget {
  final CatalogStore<mat.FilterMaterial> catalog;
  final String name;

  const MaterialDetailScreen(
      {super.key, required this.catalog, required this.name});

  static const _labels = {
    'density': 'Плотность полотна, г/м²',
    't': 'Толщина полотна, мм',
    'perm': 'Воздухопроницаемость при 200 Па, л/(м²·с)',
    'tMax': 'Рабочая температура до, °C',
    'chemResistant': 'Хим. стойкость',
    'cleanClass': 'Класс очистки',
    'hMax': 'H_max гофры, мм',
  };

  @override
  Widget build(BuildContext context) {
    final m = catalog.find(name);
    if (m == null) {
      return Scaffold(
          appBar: AppBar(), body: const Center(child: Text('Запись удалена')));
    }
    String fnum(double? v) =>
        v == null ? '—' : (v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v');
    // #124: строки карточки материала — таблица данных, прочерк «—» здесь
    // намеренно (а НЕ пустота): «Класс очистки: —» честнее дырки и
    // симметрична соседним строкам. В отличие от заголовка группы и
    // подзаголовка списка (там пусто → «Без группы» / без подзаголовка),
    // прочерк в карточке НЕ убирать — решение осознанное, не «дочищать».
    final values = <String, String>{
      'density': fnum(m.density),
      't': fnum(m.t),
      'perm': fnum(m.perm),
      'tMax': fnum(m.tMax),
      'chemResistant':
          m.chemResistant == null ? '—' : (m.chemResistant! ? 'Да' : 'Нет'),
      'cleanClass': m.cleanClass,
      'hMax': fnum(m.hMax),
    };

    return Scaffold(
      appBar: AppBar(title: Text(m.name)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(
          mat.FilterMaterial.isBlank(m.group) ? 'Без группы' : m.group,
          style: Theme.of(context).textTheme.labelLarge,
        ),
        if (catalog.isExample(m.name))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Пример — только для чтения',
                style: TextStyle(color: statusSecondaryColor(context))),
          ),
        if (catalog.isModified(m.name))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Изменён относительно заводского',
                style: TextStyle(color: statusSecondaryColor(context))),
          ),
        const SizedBox(height: 12),
        for (final e in values.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 2, child: Text(_labels[e.key]!)),
              Expanded(
                flex: 3,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.value,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      if (m.provenance[e.key] != null)
                        ProvenanceChip(mark: m.provenance[e.key]!),
                    ]),
              ),
            ]),
          ),
        const Divider(),
        _infoRow('Мин. размер частиц, мкм', m.minParticle),
        _infoRow('Эффективность, %', m.efficiency),
        if (m.efficiencyMin != null)
          _infoRow('Эффективность мин., %', fnum(m.efficiencyMin)),
        _infoRow('Процесс применения', m.process),
        if (m.note != null) _infoRow('Примечание', m.note!),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (!catalog.isExample(m.name))
            FilledButton.icon(
              icon: const Icon(Icons.edit),
              label: const Text('Редактировать'),
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) =>
                    MaterialEditScreen(catalog: catalog, existing: m),
              )),
            ),
          OutlinedButton.icon(
            icon: const Icon(Icons.copy),
            label: const Text('Создать на основе'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => MaterialEditScreen(catalog: catalog, basedOn: m),
            )),
          ),
          if (catalog.isBuiltin(m.name))
            OutlinedButton.icon(
              icon: const Icon(Icons.restart_alt),
              label: const Text('Сбросить к заводскому'),
              onPressed: () async {
                await catalog.resetToFactory(m.name);
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
          OutlinedButton.icon(
            icon: Icon(Icons.delete_outline, color: statusErrorColor(context)),
            label: Text(
                catalog.isExample(m.name)
                    ? 'Удалить'
                    : (catalog.isBuiltin(m.name) ? 'Скрыть' : 'Удалить'),
                style: TextStyle(color: statusErrorColor(context))),
            onPressed: () async {
              final isExample = catalog.isExample(m.name);
              final builtin = catalog.isBuiltin(m.name);
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(isExample || !builtin
                      ? 'Удалить материал?'
                      : 'Скрыть материал?'),
                  content: Text(isExample
                      ? 'Запись «${m.name}» — пример. Она будет удалена из '
                          'справочника, вернуть её через интерфейс нельзя.'
                      : builtin
                          ? 'Заводская запись «${m.name}» будет скрыта. Вернуть — «Сбросить к заводскому» невозможно до повторного появления; запись останется в файле.'
                          : 'Пользовательская запись «${m.name}» будет удалена насовсем.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Отмена')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(isExample || !builtin ? 'Удалить' : 'Скрыть')),
                  ],
                ),
              );
              if (ok == true) {
                await catalog.remove(m.name);
                if (context.mounted) Navigator.of(context).pop();
              }
            },
          ),
        ]),
      ]),
    );
  }

  Widget _infoRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 2, child: Text(label)),
          Expanded(flex: 3, child: Text(value)),
        ]),
      );
}

/// Форма добавления / редактирования / «создать на основе».
class MaterialEditScreen extends StatefulWidget {
  final CatalogStore<mat.FilterMaterial> catalog;

  /// Редактируемая запись (null — создание новой).
  final mat.FilterMaterial? existing;

  /// Основа для новой записи (кнопка «создать на основе»).
  final mat.FilterMaterial? basedOn;

  const MaterialEditScreen(
      {super.key, required this.catalog, this.existing, this.basedOn});

  @override
  State<MaterialEditScreen> createState() => _MaterialEditScreenState();
}

class _MaterialEditScreenState extends State<MaterialEditScreen> {
  late final TextEditingController _name;
  late final TextEditingController _group;
  late final TextEditingController _density;
  late final TextEditingController _t;
  late final TextEditingController _perm;
  late final TextEditingController _tMax;
  late final TextEditingController _minParticle;
  late final TextEditingController _efficiency;
  late final TextEditingController _efficiencyMin;
  late final TextEditingController _cleanClass;
  late final TextEditingController _process;
  late final TextEditingController _hMax;
  late final TextEditingController _note;
  bool? _chemResistant;

  List<String> _errors = [];
  List<String> _warnings = [];

  @override
  void initState() {
    super.initState();
    final src = widget.existing ?? widget.basedOn;
    String s(double? v) => v?.toString() ?? '';
    _name = TextEditingController(
        text: widget.basedOn != null ? '${src!.name} (копия)' : src?.name ?? '');
    _group = TextEditingController(text: src?.group ?? '');
    _density = TextEditingController(text: src == null ? '' : s(src.density));
    _t = TextEditingController(text: src == null ? '' : s(src.t));
    _perm = TextEditingController(text: src == null ? '' : s(src.perm));
    _tMax = TextEditingController(text: s(src?.tMax));
    _minParticle = TextEditingController(text: src?.minParticle ?? '');
    _efficiency = TextEditingController(text: src?.efficiency ?? '');
    _efficiencyMin = TextEditingController(text: s(src?.efficiencyMin));
    _cleanClass = TextEditingController(text: src?.cleanClass ?? '');
    _process = TextEditingController(text: src?.process ?? '');
    _hMax = TextEditingController(text: s(src?.hMax));
    _note = TextEditingController(text: src?.note ?? '');
    _chemResistant = src?.chemResistant;
  }

  @override
  void dispose() {
    for (final c in [
      _name, _group, _density, _t, _perm, _tMax, _minParticle,
      _efficiency, _efficiencyMin, _cleanClass, _process, _hMax, _note,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _parse(String text) =>
      double.tryParse(text.trim().replaceAll(',', '.'));

  Future<void> _save() async {
    final src = widget.existing ?? widget.basedOn;
    final m = mat.FilterMaterial(
      name: _name.text.trim(),
      group: mat.FilterMaterial.normalize(_group.text),
      density: _parse(_density.text) ?? 0,
      t: _parse(_t.text) ?? 0,
      perm: _parse(_perm.text) ?? 0,
      tMax: _parse(_tMax.text),
      minParticle: mat.FilterMaterial.normalize(_minParticle.text),
      efficiency: mat.FilterMaterial.normalize(_efficiency.text),
      efficiencyMin: _parse(_efficiencyMin.text),
      cleanClass: mat.FilterMaterial.normalize(_cleanClass.text),
      chemResistant: _chemResistant,
      process: _process.text.trim(),
      hMax: _parse(_hMax.text),
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
    );
    // #166: правка и «создать на основе» — правило импорта (#159):
    // изменённое поле → provisional, неизменённое → прежняя метка (или её
    // отсутствие). База — запись, с которой открыта форма, не поиск по
    // имени: имя в форме редактируется. Новая запись (src == null) —
    // умолчание конструктора, все поля provisional: для неё правило
    // файла дало бы «не указано» и выключило бы предупреждение #89.
    if (src != null) {
      m.provenance = mat.resolveMaterialProvenance(m, existing: src);
    }
    final issues = mat.validateMaterial(
      m,
      nameTaken: (normalized) =>
          widget.catalog.nameExists(normalized, except: widget.existing?.name),
    );
    setState(() {
      _errors = issues.errors;
      _warnings = issues.warnings;
    });
    if (!issues.isValid) return; // жёсткая валидация блокирует сохранение
    try {
      if (widget.existing != null) {
        await widget.catalog.update(widget.existing!.name, m);
      } else {
        await widget.catalog.add(m);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      setState(() => _errors = ['$e']);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.existing != null
              ? 'Редактировать материал'
              : 'Новый материал')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (_errors.isNotEmpty)
          for (final e in _errors)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(e, style: TextStyle(color: statusErrorColor(context))),
            ),
        if (_warnings.isNotEmpty)
          for (final w in _warnings)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                Icon(Icons.warning_amber,
                    size: 16, color: statusWarnColor(context)),
                const SizedBox(width: 6),
                Expanded(
                    child: Text(w,
                        style: TextStyle(color: statusWarnColor(context)))),
              ]),
            ),
        _field(_name, 'Название (ключ, уникально)'),
        _field(_group, 'Группа'),
        _field(_density, 'Плотность, г/м² (0–2000)', number: true),
        _field(_t, 'Толщина t, мм (0–5)', number: true),
        _field(_perm, 'Проницаемость P, л/(м²·с) (0–2000)', number: true),
        _field(_tMax, 'Рабочая температура до, °C (0–400, можно пусто)',
            number: true),
        _field(_hMax, 'H_max гофры, мм (0–500, можно пусто)', number: true),
        _field(_minParticle, 'Мин. размер частиц (строка)'),
        _field(_efficiency, 'Эффективность, % (строка)'),
        _field(_efficiencyMin, 'Эффективность мин., % (0–100, можно пусто)',
            number: true),
        _field(_cleanClass, 'Класс очистки'),
        _field(_process, 'Процесс применения'),
        DropdownButtonFormField<bool?>(
          initialValue: _chemResistant,
          decoration: const InputDecoration(labelText: 'Хим. стойкость'),
          items: const [
            DropdownMenuItem(value: null, child: Text('— (не указано)')),
            DropdownMenuItem(value: true, child: Text('Да')),
            DropdownMenuItem(value: false, child: Text('Нет')),
          ],
          onChanged: (v) => setState(() => _chemResistant = v),
        ),
        _field(_note, 'Примечание'),
        const SizedBox(height: 16),
        FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save),
            label: const Text('Сохранить')),
      ]),
    );
  }

  Widget _field(TextEditingController c, String label, {bool number = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          keyboardType: number ? TextInputType.number : null,
          decoration: InputDecoration(labelText: label),
        ),
      );
}
