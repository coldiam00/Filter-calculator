/// Двухслойное редактируемое хранилище справочника.
///
/// Слой 1 — заводской JSON (asset, только чтение): источник для «сбросить
/// к заводскому» и подхвата новых записей при обновлении приложения.
/// Слой 2 — рабочий JSON в папке данных приложения.
///
/// Обобщённый: один код обслуживает материалы (#22), пыль (#23)
/// и типоразмеры — специфика задаётся колбэками сериализации.
/// SharedPreferences намеренно не используется: записи крупные и их будет
/// всё больше.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'atomic_write.dart';

/// Нормализация ключа записи: без учёта регистра, краевых
/// и повторных пробелов.
String normalizeEntryName(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// Редактируемый справочник с заводским слоем.
///
/// Формат заводского JSON: `{"version": N, "items": [...]}` — ключ списка
/// можно переопределить через [factoryItemsKey] (например, «sizes» у
/// типоразмеров, #27).
/// Формат рабочего файла: `{"baseVersion": N, "items": [...], "hidden": [...]}`
/// — `items` хранит ВСЕ записи (включая скрытые заводские), `hidden` —
/// нормализованные имена скрытых заводских записей.
class CatalogStore<T> extends ChangeNotifier {
  CatalogStore({
    required Future<String> Function() factoryLoader,
    required Future<File> Function() workingFileLoader,
    required T Function(Map<String, dynamic> json) fromJson,
    required Map<String, dynamic> Function(T item) toJson,
    required String Function(T item) nameOf,
    String factoryItemsKey = 'items',
    AtomicWriter writer = writeTextFileAtomic,
    bool Function(Map<String, dynamic> json)? needsWorkingResave,
  })  : _factoryLoader = factoryLoader,
        _workingFileLoader = workingFileLoader,
        _fromJson = fromJson,
        _toJson = toJson,
        _nameOf = nameOf,
        _factoryItemsKey = factoryItemsKey,
        _writer = writer,
        _needsWorkingResave = needsWorkingResave;

  final Future<String> Function() _factoryLoader;
  final Future<File> Function() _workingFileLoader;
  final T Function(Map<String, dynamic> json) _fromJson;
  final Map<String, dynamic> Function(T item) _toJson;
  final String Function(T item) _nameOf;

  /// Ключ списка записей в заводском JSON.
  final String _factoryItemsKey;

  /// Записывающая операция (#108): атомарная запись temp+rename.
  /// Подменяется в тестах для инъекции отказа на конкретном шаге.
  final AtomicWriter _writer;

  /// Очередь сохранений (#108): два сохранения подряд не выполняются
  /// вперемежку — каждое следующее ждёт завершения предыдущего.
  /// Инициализация ЛЕНИВАЯ, в зоне первого вызова: Future.value() в
  /// инициализаторе поля родился бы в зоне конструктора, и в тестах
  /// (runAsync ↔ fake-зона) цепочка deadlock'нулась бы.
  Future<void>? _saveChain;

  /// Записей рабочего файла в очереди [_save], ещё не завершённых.
  int _pendingSaves = 0;

  /// Идёт запись рабочего файла (#164): false — очередь пуста, файл
  /// закрыт и соответствует текущему состоянию. Только чтение; нужен
  /// тестам, которые дожидаются записи, начатой экраном, не открывая
  /// файл во время замены (на Windows открытый файл не заменить).
  bool get isSaving => _pendingSaves > 0;

  /// Миграция рабочего файла при загрузке (#106): колбэк получает
  /// СЫРУЮ запись из файла и отвечает, не хватает ли ей полей новой
  /// версии (у карточек формата 1/2 нет id). Хотя бы одна «да» после
  /// успешной загрузки → рабочий файл перезаписывается один раз
  /// (fromJson уже додал недостающее в память). Идемпотентно:
  /// повторная загрузка миграцию не видит.
  final bool Function(Map<String, dynamic> json)? _needsWorkingResave;

  /// Все записи рабочего слоя (включая скрытые заводские).
  final List<T> _items = [];

  /// Скрытые заводские записи (нормализованные имена).
  final Set<String> _hidden = {};

  /// Заводские примеры (нормализованные имена): подмножество
  /// [_factoryCanonical]. Определяется побайтовым сравнением
  /// с канонической записью (при миграции файлов ≤ 2.3.0 — без
  /// отсутствующих необязательных полей, #185).
  final Set<String> _examples = {};

  /// Пользователь явно удалил все примеры (кнопка «удалить все примеры»).
  bool _examplesRemoved = false;

  /// Канонический JSON заводских записей: нормализованное имя → строка.
  /// Основа проверки «запись изменена пользователем».
  final Map<String, String> _factoryCanonical = {};

  int _factoryVersion = 0;
  int _baseVersion = 0;
  bool _loaded = false;

  /// Ошибка чтения рабочего файла при последней загрузке (#104);
  /// null — файл прочитан нормально или отсутствовал.
  /// При заполненном значении показан заводской слой, а битый файл
  /// на диске НЕ тронут: его содержимое может быть восстановимо вручную
  /// (карантин — #108).
  String? get loadError => _loadError;
  String? _loadError;

  /// Отказ ЗАПИСИ при загрузке (#106, ревью #112): файл читается,
  /// данные в памяти актуальны, но обновить рабочий файл не удалось.
  /// Отдельное от [loadError] поле: «файл не читается» и «файл не
  /// записался» — разные ситуации с разными текстами в UI; перегрузка
  /// loadError давала ложное «повреждён… показаны заводские данные».
  String? get saveError => _saveError;
  String? _saveError;

  /// Хранилище загружено и готово к работе.
  bool get isLoaded => _loaded;

  /// Рабочий файл (#193): его папка — папка данных, рядом с ним живут
  /// резервные копии; его имя — в копии перед импортом.
  Future<File> workingFile() => _workingFileLoader();

  /// Видимые записи (скрытые заводские исключены).
  List<T> get items => List.unmodifiable(
      _items.where((m) => !_hidden.contains(normalizeEntryName(_nameOf(m)))));

  /// Все записи, включая скрытые (для экспорта).
  List<T> get allItems => List.unmodifiable(_items);

  /// Версия заводского слоя, на основе которого построен рабочий файл.
  int get baseVersion => _baseVersion;

  /// Поиск записи по имени (нормализованному), включая скрытые.
  T? find(String name) {
    final key = normalizeEntryName(name);
    for (final m in _items) {
      if (normalizeEntryName(_nameOf(m)) == key) return m;
    }
    return null;
  }

  /// Имя занято (без учёта регистра и лишних пробелов).
  /// [except] — запись, которая редактируется (её текущее имя не дубль).
  bool nameExists(String normalizedName, {String? except}) {
    final exceptKey = except == null ? null : normalizeEntryName(except);
    return _items.any((m) {
      final key = normalizeEntryName(_nameOf(m));
      return key == normalizedName && key != exceptKey;
    });
  }

  /// Запись — из заводского слоя.
  bool isBuiltin(String name) =>
      _factoryCanonical.containsKey(normalizeEntryName(name));

  /// Заводская запись изменена пользователем (asset при этом не тронут).
  bool isModified(String name) {
    final factory = _factoryCanonical[normalizeEntryName(name)];
    if (factory == null) return false;
    final item = find(name);
    if (item == null) return false;
    return jsonEncode(_toJson(item)) != factory;
  }

  /// Заводская запись скрыта пользователем.
  bool isHidden(String name) => _hidden.contains(normalizeEntryName(name));

  /// Заводская запись — пример (эталонный образец для копирования).
  bool isExample(String name) =>
      _examples.contains(normalizeEntryName(name));

  /// Пользователь явно удалил все примеры в этом справочнике.
  bool get examplesRemoved => _examplesRemoved;

  /// Сколько примеров сейчас в справочнике. Для меню «Удалить все примеры»
  /// (видимость и число в подтверждении/снекбаре).
  int get examplesCount => _examples.length;

  /// Есть ли сейчас хотя бы один пример.
  bool get hasExamples => _examples.isNotEmpty;

  /// Удалить все примеры целиком. Каждая запись уходит из [_items]
  /// (в Excel и шаринг не попадёт), а её имя остаётся в [_hidden]
  /// надгробием — так же, как это делает [remove] для одиночного
  /// примера: оба метода обязаны вести себя одинаково (ревью #125).
  /// Роли разведены: _hidden — «эти конкретные имена больше не наши»,
  /// [_examplesRemoved] — «новых примеров здесь тоже не заводить».
  /// Сохранение обязательно: кнопка должна переживать перезапуск (#116).
  /// Возвращает true, если хотя бы один пример был удалён; при пустом
  /// [_examples] ничего не делает (ни флага, ни перезаписи файла) и
  /// возвращает false — возврат и побочный эффект согласованы (ревью #125).
  Future<bool> removeAllExamples() async {
    if (_examples.isEmpty) return false;
    for (final ex in _examples) {
      _items.removeWhere((m) => normalizeEntryName(_nameOf(m)) == ex);
      _hidden.add(ex);
    }
    _examples.clear();
    _examplesRemoved = true;
    await _save();
    return true;
  }

  /// Запись при загрузке (#106, ревью #112): отказ записи — НЕ битый
  /// файл и не отклонённый load(): данные в памяти прочитаны, поэтому
  /// реакция — saveError с понятным текстом (его покажет снекбар и
  /// плашка), а load() завершается штатно (_loaded, notifyListeners).
  /// Иначе .then-цепочка в main.dart остаётся без catchError: база
  /// пуста, сообщений нет.
  Future<void> _trySaveOnLoad(String failure) async {
    try {
      await _save();
    } catch (e) {
      _saveError = '$failure ($e)';
    }
  }

  /// Загрузка: первый запуск — рабочий файл копией заводского;
  /// обновление приложения (version вырос) — подхват новых заводских
  /// записей без затирания пользовательских правок.
  Future<void> load() async {
    // Повторная загрузка (#193: после восстановления из резервной копии)
    // начинается с чистого листа: прежние сообщения к новому файлу не
    // относятся.
    _loadError = null;
    _saveError = null;
    final factoryDoc =
        jsonDecode(await _factoryLoader()) as Map<String, dynamic>;
    _factoryVersion = factoryDoc['version'] as int;
    // Эталон — через _fromJson/_toJson, как и запись рабочего файла:
    // на совпадении порядка ключей держится миграция #185
    // ([_matchesCanonWithoutAbsent]). Не строить из сырого ассета.
    _factoryCanonical
      ..clear()
      ..addEntries(
          (factoryDoc[_factoryItemsKey] as List<dynamic>).map((e) {
        final item = _fromJson(e as Map<String, dynamic>);
        return MapEntry(
            normalizeEntryName(_nameOf(item)), jsonEncode(_toJson(item)));
      }));

    final file = await _workingFileLoader();
    if (!file.existsSync()) {
      // Первый запуск: копия заводского справочника. Все записи — примеры.
      _items
        ..clear()
        ..addAll((factoryDoc[_factoryItemsKey] as List<dynamic>)
            .map((e) => _fromJson(e as Map<String, dynamic>)));
      _hidden.clear();
      _baseVersion = _factoryVersion;
      _examplesRemoved = false;
      // Все записи — примеры (побайтовое совпадение с каноном).
      _examples.clear();
      for (final entry in _factoryCanonical.entries) {
        final name = entry.key;
        final item = find(name);
        if (item != null && jsonEncode(_toJson(item)) == entry.value) {
          _examples.add(name);
        }
      }
      await _trySaveOnLoad('Стартовая база собрана из заводских данных, '
          'но записать рабочий файл не удалось');
    } else {
      // #104: битый рабочий файл (обрыв записи, правка руками, чужое
      // устройство) не должен ронять старт приложения. Отказ чтения
      // ожидаем; осмысленная реакция — заводской слой + loadError для UI.
      // Файл при этом не перезаписывается: _save() в этой ветке не
      // вызывается, содержимое сохраняется для ручного восстановления.
      Map<String, dynamic>? doc;
      List<dynamic>? rawItems;
      try {
        doc = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        _baseVersion = doc['baseVersion'] as int? ?? 0;
        rawItems = doc['items'] as List<dynamic>;
        final items = rawItems
            .map((e) => _fromJson(e as Map<String, dynamic>))
            .toList();
        final hidden =
            (doc['hidden'] as List<dynamic>? ?? []).cast<String>();
        _items
          ..clear()
          ..addAll(items);
        _hidden
          ..clear()
          ..addAll(hidden);
      } catch (e) {
        // #108: битый файл отводится в сторону (переименованием, без
        // чтения/перезаписи содержимого) — рабочий путь освобождается,
        // следующее сохранение не затирает возможно восстановимые данные.
        final quarantined = await _quarantine(file);
        _loadError = quarantined != null
            ? 'Рабочий файл повреждён и не читается ($e). Он отведён в '
                'сторону: ${quarantined.path}. Показаны заводские данные.'
            : 'Рабочий файл повреждён и не читается ($e). Показаны '
                'заводские данные; файл на устройстве сохранён и не '
                'перезаписан.';
        _items
          ..clear()
          ..addAll((factoryDoc[_factoryItemsKey] as List<dynamic>)
              .map((e) => _fromJson(e as Map<String, dynamic>)));
        _hidden.clear();
        _baseVersion = _factoryVersion; // миграция и _save не требуются
      }
      // #106: старые записи, которым fromJson додал поля новой версии
      // (id карточки), — один раз сохранить: миграция идемпотентна.
      // Вне try/catch: отказ ЗАПИСИ не должен выглядеть как битый файл —
      // но и не должен отклонять load() (ревью #112): уводим в loadError.
      final needsResave = _needsWorkingResave;
      if (_loadError == null &&
          needsResave != null &&
          rawItems != null &&
          rawItems
              .any((e) => needsResave(e as Map<String, dynamic>))) {
        await _trySaveOnLoad('База прочитана, но обновить файл не '
            'удалось. Идентификаторы карточек будут выданы заново при '
            'следующем запуске');
      }
      // После заполнения _items определить примеры.
      // #116 миграция: старый рабочий файл без ключа 'examples' →
      // определить примеры побайтовым сравнением с _factoryCanonical,
      // записать список и пересохранить рабочий файл (один раз).
      // Новый формат: 'examples' хранится в рабочем файле, читается
      // напрямую.
      var normalized = false;
      if (doc == null) {
        // Битый файл — примеры не определены, заводской слой показан.
        _examples.clear();
        _examplesRemoved = false;
      } else if (!doc.containsKey('examples')) {
        // Миграция: метку получают только записи, совпадающие с
        // заводским эталоном (#185: без необязательных полей, которых
        // в записи нет, — см. [_matchesCanonWithoutAbsent]). Ноль меток =
        // примеров здесь нет.
        // Скрытая заводская запись (#185). 2.3.0 при удалении заводской
        // записи оставляла её в items и добавляла имя в hidden. Миграция
        // повторяет то, что текущая версия делает при удалении (remove()):
        // - совпала с эталоном (нетронутый пример) — запись убирается из
        //   _items, надгробие остаётся, примером не помечается. В экспорт
        //   не попадает; данные не теряются — resetToFactory вернёт её;
        // - не совпала (изменена, потом удалена) — не трогаем: скрыта,
        //   не пример, правка сохранена.
        // _hidden к этому месту уже прочитан, ключи в нём нормализованы,
        // как и entry.key.
        _examples.clear();
        for (final entry in _factoryCanonical.entries) {
          final name = entry.key;
          final item = find(name);
          if (item == null ||
              !_matchesCanonWithoutAbsent(item, entry.value)) {
            continue;
          }
          if (_hidden.contains(name)) {
            _items.removeWhere((m) => normalizeEntryName(_nameOf(m)) == name);
          } else {
            _examples.add(name);
          }
        }
        // Ноль меток при миграции → флаг «примеров здесь больше нет».
        if (_examples.isEmpty && !_examplesRemoved) {
          _examplesRemoved = true;
        }
        // Сохранить миграцию только если factory не пуст (материалы, пыль).
        // Для пустого factory (карточки) миграция не нужна.
        if (_factoryCanonical.isNotEmpty) {
          await _trySaveOnLoad('Миграция формата примеров выполнена, '
              'но записать рабочий файл не удалось');
        }
      } else {
        // Новый формат: читаем примеры из файла.
        _examples
          ..clear()
          ..addAll((doc['examples'] as List<dynamic>).cast<String>());
        _examplesRemoved = doc['examplesRemoved'] as bool? ?? false;
        // #210: «пример + скрыта» из файлов, прошедших 2.3.0 → 2.4/2.5.
        // До _mergeFactory: иначе он обновил бы скрытый «пример» до
        // канона (и затёр бы правку, если запись изменена).
        normalized = _normalizeHiddenExamples();
      }
      var merged = false;
      if (_loadError == null &&
          _saveError == null && // ревью #112: писать всё равно некуда —
          // подхват заводских откладывается до следующего запуска
          _factoryVersion > _baseVersion) {
        _mergeFactory(factoryDoc[_factoryItemsKey] as List<dynamic>);
        _baseVersion = _factoryVersion;
        await _trySaveOnLoad('Новые заводские записи подхвачены, но '
            'записать рабочий файл не удалось. Подхват повторится при '
            'следующем запуске');
        merged = true;
      }
      // #210: пересохранить один раз и только если нормализация что-то
      // изменила (подхват выше уже записал файл целиком).
      if (normalized && !merged) {
        await _trySaveOnLoad('Список примеров исправлен, но записать '
            'рабочий файл не удалось');
      }
    }
    _loaded = true;
    notifyListeners();
  }

  /// Нормализация «пример + скрыта» (#210). Такое состояние оставила
  /// побайтная миграция #116 в файлах, прошедших 2.3.0 → 2.4/2.5: запись,
  /// удалённая в 2.3.0, стала примером, а надгробие осталось. Текущий код
  /// его не создаёт, а делает то же, что remove() и миграция #185:
  /// - имя убирается из [_examples];
  /// - запись совпадает с эталоном ([_matchesCanonWithoutAbsent]: и канон
  ///   2.5 без efficiencyMin, и канон 2.6 с ним) — убирается из [_items],
  ///   надгробие остаётся;
  /// - не совпадает — остаётся в [_items] скрытой, не примером;
  /// - записи нет — только убирается из [_examples].
  /// [_examplesRemoved] не трогается: его ставит только явное действие
  /// пользователя или миграция без examples. Возвращает true, если
  /// что-то изменилось.
  bool _normalizeHiddenExamples() {
    final both = [
      for (final name in _examples)
        if (_hidden.contains(name)) name,
    ];
    for (final name in both) {
      _examples.remove(name);
      final item = find(name);
      final canonical = _factoryCanonical[name];
      if (item != null &&
          canonical != null &&
          _matchesCanonWithoutAbsent(item, canonical)) {
        _items.removeWhere((m) => normalizeEntryName(_nameOf(m)) == name);
      }
    }
    return both.isNotEmpty;
  }

  /// Запись из рабочего файла без ключа examples (≤ 2.3.0) совпадает
  /// с эталоном [canonical] (#185). Эталон с тех пор мог получить
  /// необязательные поля (efficiencyMin, #160 B), которых в старой записи
  /// нет. Поэтому из эталона выбрасываются ключи верхнего уровня,
  /// отсутствующие в записи, а остаток сравнивается побайтно.
  ///
  /// Список необязательных полей не ведётся: запись сериализуется
  /// текущим [_toJson], а он опускает только поля, которые пишет условно
  /// (`if (x != null)`). Обязательные поля пишутся всегда, в том числе
  /// null, и сравниваются строго, как и всё, что в записи есть (вложенный
  /// provenance — целиком). Лишний ключ в записи — несовпадение.
  ///
  /// Сравниваются строки jsonEncode, значит, важен порядок ключей. Он
  /// совпадает, потому что [_factoryCanonical] строится тем же
  /// `_toJson(_fromJson(...))`, что и запись (см. [load]), а removeWhere
  /// порядок оставшихся ключей сохраняет. Эталон из сырого ассета
  /// (без _fromJson/_toJson) этот инвариант сломает.
  bool _matchesCanonWithoutAbsent(T item, String canonical) {
    final record = jsonEncode(_toJson(item));
    final present = (jsonDecode(record) as Map<String, dynamic>).keys.toSet();
    final canon = jsonDecode(canonical) as Map<String, dynamic>
      ..removeWhere((key, _) => !present.contains(key));
    return record == jsonEncode(canon);
  }

  /// Карантин битого рабочего файла (#108): переименование в
  /// `<имя>.broken-<timestamp>` без чтения содержимого. null — отвести
  /// не удалось (тогда файл просто не трогаем, поведение #104).
  Future<File?> _quarantine(File file) async {
    try {
      final ts = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .replaceAll('.', '-');
      return await file.rename('${file.path}.broken-$ts');
    } catch (_) {
      return null;
    }
  }

  /// Подхват новых заводских записей при обновлении приложения (#116).
  ///
  /// 1. Нетронутый пример (есть в [_examples]) обновляется до нового
  ///    канонического значения — исправления справочника доезжают
  ///    до пользователя.
  /// 2. Пользовательские правки (не в [_examples]) не затираются.
  /// 3. Новые заводские записи добавляются, если имя СВОБОДНО.
  /// 4. Исчезнувшие из заводского набора примеры удаляются.
  /// 5. При [_examplesRemoved] примеры не добавляются вовсе —
  ///    «примеров здесь больше нет» (#116, ревью #125).
  void _mergeFactory(List<dynamic> factoryItems) {
    if (_examplesRemoved) {
      // Пользователь заявил «примеров здесь больше нет» — не добавляем
      // ничего из заводского набора.
      return;
    }
    final factoryKeys = <String>{
      for (final e in factoryItems)
        normalizeEntryName(
            _nameOf(_fromJson(e as Map<String, dynamic>))),
    };
    // 1. Удалить примеры, исчезнувшие из заводского набора.
    final removedExamples = _examples
        .where((key) => !factoryKeys.contains(key))
        .toList();
    for (final key in removedExamples) {
      _items.removeWhere(
          (m) => normalizeEntryName(_nameOf(m)) == key);
      _examples.remove(key);
      _hidden.remove(key);
    }
    // 2. Добавить новые, обновить нетронутые примеры.
    final known = <String>{
      for (final m in _items) normalizeEntryName(_nameOf(m)),
    };
    for (final e in factoryItems) {
      final item = _fromJson(e as Map<String, dynamic>);
      final key = normalizeEntryName(_nameOf(item));
      if (!known.contains(key)) {
        // Новая запись или восстановленный пример.
        if (!_hidden.contains(key)) {
          _items.add(item);
          _examples.add(key);
          known.add(key);
        }
        continue;
      }
      if (_examples.contains(key)) {
        // Нетронутый пример — обновить до нового канона.
        final index = _items
            .indexWhere((m) => normalizeEntryName(_nameOf(m)) == key);
        if (index >= 0) {
          _items[index] = item;
        }
      }
      // Пользовательская запись (не в _examples) — не трогаем.
    }
  }

  /// Проба сериализации (#104): запись, не переводимая в JSON
  /// (напр. с NaN — jsonEncode бросает), отклоняется ДО мутации
  /// [_items]. Иначе `_save()` падает уже после вставки, и справочник
  /// невозможно сохранить вовсе — это порча данных, а не просто отказ.
  /// Публичный: вызывается из Excel-импорта ДО вытеснения примера.
  void checkSerializable(T item) {
    try {
      jsonEncode(_toJson(item));
    } catch (e) {
      throw ArgumentError('Запись не сериализуется в JSON: $e');
    }
  }

  /// Добавить запись. Дубль имени (без учёта регистра и пробелов)
  /// отклоняется. Если заводская запись с таким именем скрыта — раскрывается.
  Future<void> add(T item) async {
    final key = normalizeEntryName(_nameOf(item));
    if (key.isEmpty) {
      throw ArgumentError('Пустое имя записи справочника');
    }
    if (nameExists(key)) {
      throw ArgumentError('Запись с таким именем уже есть');
    }
    checkSerializable(item);
    _items.add(item);
    _hidden.remove(key);
    await _save();
  }

  /// Заменить запись [name] на [item] (любую, включая заводскую).
  /// Переименование допустимо — новое имя проверяется на дубль.
  /// Примеры (эталонные образцы) не редактируются: update бросает.
  Future<void> update(String name, T item) async {
    final oldKey = normalizeEntryName(name);
    if (isExample(oldKey)) {
      throw ArgumentError('Пример нельзя редактировать: $name');
    }
    final newKey = normalizeEntryName(_nameOf(item));
    final index =
        _items.indexWhere((m) => normalizeEntryName(_nameOf(m)) == oldKey);
    if (index < 0) {
      throw ArgumentError('Запись не найдена: $name');
    }
    if (nameExists(newKey, except: name)) {
      throw ArgumentError('Запись с таким именем уже есть');
    }
    checkSerializable(item);
    _items[index] = item;
    if (oldKey != newKey) _hidden.remove(oldKey);
    await _save();
  }

  /// Удалить: пример — из справочника целиком (вытеснение),
  /// пользовательская запись — насовсем, заводская (не пример) — скрыть.
  /// Вытесненный пример помечается в _hidden, чтобы обновление
  /// заводского слоя не воскрешало его (#116).
  Future<void> remove(String name) async {
    final key = normalizeEntryName(name);
    if (isExample(name)) {
      // Вытеснение примера: удаляем из _items, помечаем в _hidden,
      // чтобы _mergeFactory не вернул его при обновлении.
      _items.removeWhere((m) => normalizeEntryName(_nameOf(m)) == key);
      _examples.remove(key);
      _hidden.add(key);
    } else if (isBuiltin(name)) {
      // Заводская, но не пример — скрыть.
      _hidden.add(key);
    } else {
      _items.removeWhere((m) => normalizeEntryName(_nameOf(m)) == key);
    }
    await _save();
  }

  /// Сбросить к заводскому значению (и раскрыть, если была скрыта).
  /// Если имя есть в заводском наборе — заменить каноническим и вернуть
  /// метку примера (если значение совпадает с каноническим).
  /// Если имени в заводском наборе нет — ошибка, как раньше.
  Future<void> resetToFactory(String name) async {
    final key = normalizeEntryName(name);
    final canonical = _factoryCanonical[key];
    if (canonical == null) {
      throw ArgumentError('Не заводская запись: $name');
    }
    final factoryItem =
        _fromJson(jsonDecode(canonical) as Map<String, dynamic>);
    final index =
        _items.indexWhere((m) => normalizeEntryName(_nameOf(m)) == key);
    if (index >= 0) {
      _items[index] = factoryItem;
    } else {
      _items.add(factoryItem);
    }
    _hidden.remove(key);
    // Вернуть метку примера: значение совпадает с каноническим.
    _examples.add(key);
    // Человек явным действием вернул заводской образец — флага «примеров
    // здесь больше нет» быть не должно, иначе _mergeFactory перестанет
    // обновлять эту запись и состояние станет противоречивым (ревью #125).
    _examplesRemoved = false;
    await _save();
  }

  /// Экспорт всего справочника в JSON (формат рабочего файла).
  /// Включает хранимую метку examples (#116) и флаг examplesRemoved.
  String exportJson() => jsonEncode({
        'baseVersion': _baseVersion,
        'items': _items.map(_toJson).toList(),
        'hidden': _hidden.toList(),
        'examples': _examples.toList(),
        'examplesRemoved': _examplesRemoved,
      });

  /// Экспорт для обмена «наружу» (#116, часть 2): тот же документ, что
  /// [exportJson], но БЕЗ записей-примеров и с 'examples': [] и
  /// 'examplesRemoved': true — человек делится только своими записями,
  /// а при обратном импорте «заменить» примеры не возвращаются.
  /// 'hidden' не трогаем (он не несёт метку примера и безопасен при
  /// реимпорте). Формат остаётся рабочим файлом — импортируем обратно.
  String exportJsonForShare() => jsonEncode({
        'baseVersion': _baseVersion,
        'items': [
          for (final m in _items)
            if (!isExample(_nameOf(m))) _toJson(m),
        ],
        'hidden': _hidden.toList(),
        'examples': <String>[],
        'examplesRemoved': true,
      });

  /// Импорт «заменить полностью»: рабочий слой становится копией [json].
  /// Это то же заявление «справочник теперь мой», что и Excel-replace:
  /// флаг [_examplesRemoved] выставляется, если документ не несёт
  /// примеров (иначе — из ключа 'examplesRemoved'), чтобы примеры не
  /// вернулись при следующем поднятии заводской версии (#116, часть 2).
  /// [_examples] читается из JSON (новый формат #116) или пуст (старый
  /// формат — примеры не заявлены).
  Future<void> importJson(String json) async {
    final doc = jsonDecode(json) as Map<String, dynamic>;
    final items = (doc['items'] as List<dynamic>)
        .map((e) => _fromJson(e as Map<String, dynamic>))
        .toList();
    _items
      ..clear()
      ..addAll(items);
    _hidden
      ..clear()
      ..addAll((doc['hidden'] as List<dynamic>? ?? []).cast<String>());
    _baseVersion = doc['baseVersion'] as int? ?? _baseVersion;
    // Примеры: заполняем ВСЕГДА. Нет ключа значит пусто, а не
    // «оставить как было» — рассинхрон _items и _examples не должен
    // быть достижим в принципе (#116, ревью #125).
    _examples
      ..clear()
      ..addAll(
          (doc['examples'] as List<dynamic>? ?? []).cast<String>());
    // Флаг «примеров здесь больше нет»: ключ есть — берём из файла;
    // ключа нет (старый формат, чужой документ) — выводим из содержимого:
    // нет примеров значит «примеры удалены». Это и закрывает дыру
    // «Импорт JSON (заменить)» из части 2 (#116).
    _examplesRemoved =
        (doc['examplesRemoved'] as bool?) ?? _examples.isEmpty;
    // #210: вставленный вручную рабочий файл 2.4/2.5 может нести
    // «пример + скрыта» — то же исправление, что при загрузке.
    _normalizeHiddenExamples();
    await _save();
  }

  Future<void> _save() {
    // #108: сохранения не наслаиваются — строго последовательная очередь.
    // Содержимое снимается в момент выполнения (exportJson внутри
    // _saveNow), поэтому файл всегда соответствует ПОСЛЕДНЕМУ состоянию.
    final prev = _saveChain ?? Future.value();
    _pendingSaves++;
    final result = prev.then((_) => _saveNow());
    // Цепочка продолжается даже после отказа одного сохранения;
    // сама ошибка уходит вызывающему через [result] — не проглатывается.
    _saveChain = result
        .then((_) {}, onError: (_) {})
        .whenComplete(() => _pendingSaves--);
    return result;
  }

  Future<void> _saveNow() async {
    final file = await _workingFileLoader();
    await _writer(file, exportJson());
    _saveError = null; // успешная запись снимает ошибку загрузочной
    notifyListeners();
  }
}
