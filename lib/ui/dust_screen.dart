import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../data/catalog_store.dart';
import '../data/dust.dart';
import '../data/material.dart' as mat;
import 'materials_screen.dart' show ProvenanceChip;

/// Экран справочника пыли: список, поиск, фильтр по характеру, сортировка,
/// CRUD, экспорт/импорт JSON. По образцу экрана материалов (#22);
/// хранилище — тот же [CatalogStore].
class DustScreen extends StatefulWidget {
  final CatalogStore<DustType> catalog;

  const DustScreen({super.key, required this.catalog});

  @override
  State<DustScreen> createState() => _DustScreenState();
}

class _DustScreenState extends State<DustScreen> {
  String _search = '';
  String? _characterFilter;

  CatalogStore<DustType> get catalog => widget.catalog;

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

  List<DustType> _visible() {
    final q = _search.trim().toLowerCase();
    final list = catalog.items.where((d) {
      if (_characterFilter != null && d.character != _characterFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return d.name.toLowerCase().contains(q) ||
          d.character.toLowerCase().contains(q);
    }).toList();
    list.sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  Future<void> _export() async {
    // Делимся только своими записями (без примеров) — #116, часть 2.
    await Share.share(catalog.exportJsonForShare(),
        subject: 'Справочник пыли (JSON)');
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
              hintText: 'Вставьте JSON справочника',
              border: OutlineInputBorder()),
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
      await catalog.importJson(controller.text);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Справочник импортирован')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Ошибка импорта: $e')));
      }
    }
  }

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

  @override
  Widget build(BuildContext context) {
    final characters =
        catalog.items.map((d) => d.character).toSet().toList()..sort();
    final items = _visible();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Пыль'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'export':
                  _export();
                case 'import':
                  _import();
                case 'removeExamples':
                  _removeAllExamples();
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(value: 'export', child: Text('Экспорт JSON')),
              const PopupMenuItem(
                  value: 'import', child: Text('Импорт JSON (заменить)')),
              if (catalog.hasExamples)
                const PopupMenuItem(
                    value: 'removeExamples',
                    child: Text('Удалить все примеры')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => DustEditScreen(catalog: catalog),
        )),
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
            // #56: то же, что в справочнике материалов — длинный характер
            // пыли в выбранном значении сокращается многоточием.
            Expanded(
              child: DropdownButton<String?>(
                value: _characterFilter,
                hint: const Text('Характер'),
                isExpanded: true,
                items: [
                  const DropdownMenuItem(value: null, child: Text('Все')),
                  for (final c in characters)
                    DropdownMenuItem(value: c, child: Text(c)),
                ],
                onChanged: (v) => setState(() => _characterFilter = v),
              ),
            ),
          ]),
        ),
        Expanded(
          child: items.isEmpty
              ? const Center(child: Text('Ничего не найдено'))
              : ListView(children: [
                  for (final d in items)
                    ListTile(
                      title: Text(d.name),
                      subtitle: Text(d.character),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(d.vNorm.toStringAsFixed(2),
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(width: 6),
                        if (catalog.isModified(d.name))
                          const Tooltip(
                              message: 'Изменён относительно заводского',
                              child: Icon(Icons.edit_note,
                                  color: Colors.blueGrey)),
                        if (d.provenance.tag == mat.Provenance.provisional)
                          const Tooltip(
                              message: 'Предварительное значение',
                              child: Icon(Icons.warning_amber,
                                  color: Colors.amber)),
                      ]),
                      onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                              builder: (_) =>
                                  DustDetailScreen(catalog: catalog, name: d.name))),
                    ),
                ]),
        ),
      ]),
    );
  }
}

/// Карточка типа пыли: поля, метка достоверности, действия.
class DustDetailScreen extends StatelessWidget {
  final CatalogStore<DustType> catalog;
  final String name;

  const DustDetailScreen({super.key, required this.catalog, required this.name});

  @override
  Widget build(BuildContext context) {
    final d = catalog.find(name);
    if (d == null) {
      return Scaffold(
          appBar: AppBar(), body: const Center(child: Text('Запись удалена')));
    }
    return Scaffold(
      appBar: AppBar(title: Text(d.name)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (catalog.isExample(d.name))
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Пример — только для чтения',
                style: TextStyle(color: Colors.blueGrey)),
          ),
        if (catalog.isModified(d.name))
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Изменён относительно заводского',
                style: TextStyle(color: Colors.blueGrey)),
          ),
        _row('Характер пыли', d.character),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Expanded(flex: 2, child: Text('v_норма, м/мин')),
          Expanded(
            flex: 3,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(d.vNorm.toStringAsFixed(2),
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              ProvenanceChip(mark: d.provenance),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        const Text('Норма применяется только в импульсном режиме; '
            'в статическом лимит задаёт допуск ΔP₀.'),
        if (d.note != null) _row('Примечание', d.note!),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (!catalog.isExample(d.name))
            FilledButton.icon(
              icon: const Icon(Icons.edit),
              label: const Text('Редактировать'),
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => DustEditScreen(catalog: catalog, existing: d),
              )),
            ),
          OutlinedButton.icon(
            icon: const Icon(Icons.copy),
            label: const Text('Создать на основе'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => DustEditScreen(catalog: catalog, basedOn: d),
            )),
          ),
          if (catalog.isBuiltin(d.name))
            OutlinedButton.icon(
              icon: const Icon(Icons.restart_alt),
              label: const Text('Сбросить к заводскому'),
              onPressed: () async {
                await catalog.resetToFactory(d.name);
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
          OutlinedButton.icon(
            icon: const Icon(Icons.delete_outline, color: Colors.red),
            label: Text(
                catalog.isExample(d.name)
                    ? 'Удалить'
                    : (catalog.isBuiltin(d.name) ? 'Скрыть' : 'Удалить'),
                style: const TextStyle(color: Colors.red)),
            onPressed: () async {
              final isExample = catalog.isExample(d.name);
              final builtin = catalog.isBuiltin(d.name);
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(isExample || !builtin
                      ? 'Удалить тип пыли?'
                      : 'Скрыть тип пыли?'),
                  content: Text(isExample
                      ? 'Запись «${d.name}» — пример. Она будет удалена из '
                          'справочника, вернуть её через интерфейс нельзя.'
                      : builtin
                          ? 'Заводская запись «${d.name}» будет скрыта.'
                          : 'Пользовательская запись «${d.name}» будет удалена насовсем.'),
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
                await catalog.remove(d.name);
                if (context.mounted) Navigator.of(context).pop();
              }
            },
          ),
        ]),
      ]),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 2, child: Text(label)),
          Expanded(flex: 3, child: Text(value)),
        ]),
      );
}

/// Форма добавления / редактирования / «создать на основе».
class DustEditScreen extends StatefulWidget {
  final CatalogStore<DustType> catalog;
  final DustType? existing;
  final DustType? basedOn;

  const DustEditScreen(
      {super.key, required this.catalog, this.existing, this.basedOn});

  @override
  State<DustEditScreen> createState() => _DustEditScreenState();
}

class _DustEditScreenState extends State<DustEditScreen> {
  late final TextEditingController _name;
  late final TextEditingController _character;
  late final TextEditingController _vNorm;
  late final TextEditingController _note;
  List<String> _errors = [];

  @override
  void initState() {
    super.initState();
    final src = widget.existing ?? widget.basedOn;
    _name = TextEditingController(
        text: widget.basedOn != null
            ? '${src!.name} (копия)'
            : src?.name ?? '');
    _character = TextEditingController(text: src?.character ?? '');
    _vNorm = TextEditingController(text: src?.vNorm.toString() ?? '');
    _note = TextEditingController(text: src?.note ?? '');
  }

  @override
  void dispose() {
    for (final c in [_name, _character, _vNorm, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final src = widget.existing ?? widget.basedOn;
    final d = DustType(
      name: _name.text.trim(),
      character: _character.text.trim().isEmpty ? '—' : _character.text.trim(),
      vNorm: double.tryParse(_vNorm.text.trim().replaceAll(',', '.')) ?? 0,
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      provenance: src?.provenance ??
          const mat.ProvenanceMark(mat.Provenance.provisional),
    );
    final issues = validateDustType(
      d,
      nameTaken: (normalized) =>
          widget.catalog.nameExists(normalized, except: widget.existing?.name),
    );
    setState(() => _errors = issues.errors);
    if (issues.errors.isNotEmpty) return; // жёсткая валидация блокирует
    try {
      if (widget.existing != null) {
        await widget.catalog.update(widget.existing!.name, d);
      } else {
        await widget.catalog.add(d);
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
          title: Text(
              widget.existing != null ? 'Редактировать пыль' : 'Новая пыль')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        for (final e in _errors)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(e, style: const TextStyle(color: Colors.red)),
          ),
        _field(_name, 'Процесс / пыль (ключ, уникально)'),
        _field(_character, 'Характер пыли'),
        _field(_vNorm, 'v_норма, м/мин (0.2–3.0)', number: true),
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
