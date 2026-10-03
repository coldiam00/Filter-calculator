/// Обмен карточками файлом (#106, часть 2): архив `.fcards` (ZIP):
/// `manifest.json` + `cards.json` + `photos/`. Без сервера — файл
/// уходит тем же «Поделиться», что и PDF-отчёт.
///
/// Правила конструкции (решения ревью #112 / планирования #106):
/// - читатель НЕ опирается на имя/расширение файла — только на
///   манифест (расширение остаётся обратимым однострочным решением);
/// - упаковка и распаковка — в фоновом изоляте (compute), образец
///   encodeSizePhoto (#77): база из 10 карточек — порядка 19 МБ;
/// - разбор атомарен: либо архив прочитан целиком, либо база не
///   изменилась ни на байт; карточки пишутся ОДНОЙ записью через
///   CatalogStore.importJson (атомарная запись #108);
/// - фото складываются во временный подкаталог и переносятся в
///   `size_photos/` только после успешной записи карточек — обрыв
///   посередине не оставляет файлов-сирот.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'catalog_store.dart';
import 'data_backups.dart';
import 'product_card.dart';

/// Версия формата ОБМЕНА (не равна formatVersion карточки: контейнер
/// и карточка меняются по разным поводам).
const kExchangeFormatVersion = 1;

/// Расширение файла обмена (без точки). Одно место — смена расширения
/// однострочная, если мессенджер/почта .fcars испортит.
const kExchangeFileExtension = 'fcards';

/// JPEG SOI-маркер: дешёвая проверка «битый снимок» без декода.
bool _looksLikeJpeg(Uint8List b) =>
    b.length > 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;

/// Белый список имён снимков (ревью #114): только базовое имя файла —
/// без разделителей и «..». Имя из архива/карточки попадает в путь
/// записи дословно; «photos/../cards.json» иначе уводит запись за
/// пределы size_photos/ и обходит staging (tmp/../x не убирается
/// finally). Не прошедшее имя — в brokenPhotos, карточка
/// импортируется без этого снимка.
final _safePhotoName = RegExp(r'^[A-Za-z0-9._-]+$');
bool _isSafePhotoName(String name) =>
    _safePhotoName.hasMatch(name) && !name.contains('..');

/// Хэш содержимого снимка (FNV-1a 64): сравнение фото при слиянии —
/// множеством по СОДЕРЖИМОМУ, а не по именам (имена при импорте
/// переписываются на свободные).
String photoContentHash(Uint8List bytes) {
  var h = 0xcbf29ce484222325;
  for (final b in bytes) {
    h ^= b;
    h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  return h.toRadixString(16).padLeft(16, '0');
}

/// Канонический JSON карточки для сравнения «содержимое совпадает»
/// при слиянии: toJson БЕЗ photos (снимки сравниваются хэшами).
/// На этом правиле стоит исход «тот же id → пропустить молча».
Map<String, dynamic> canonicalCardJson(ProductCard c) =>
    Map.of(c.toJson())..remove('photos');

/// Содержимое карточки для решения «конфликт или без изменений» (#193):
/// [canonicalCardJson] без даты изменения. Одна дата — не повод
/// спрашивать человека: поля и снимки совпадают, терять нечего.
String _contentJson(ProductCard c) =>
    jsonEncode(canonicalCardJson(c)..remove('updatedAt'));

/// Откуда файл обмена (#193, раздел C): устройство и время выгрузки из
/// manifest.json. Ключи необязательные, kExchangeFormatVersion не
/// поднимается: файл прежней версии их не несёт и читается как раньше.
class ExchangeSource {
  /// Имя устройства-отправителя («ПК», «Телефон», «Ноутбук цеха»);
  /// null — файл прежней версии.
  final String? device;

  /// Время выгрузки (местное время устройства-отправителя); null — нет.
  final DateTime? exportedAt;

  const ExchangeSource({this.device, this.exportedAt});

  /// Сведений нет вовсе (файл прежней версии без ключей).
  bool get isEmpty => device == null && exportedAt == null;

  /// Ключи manifest.json (только заполненные).
  Map<String, dynamic> toManifest() => {
        if (exportedAt != null) 'exportedAt': exportedAt!.toIso8601String(),
        if (device != null) 'device': device,
      };

  /// Толерантное чтение: нечитаемое значение — как отсутствующее (файл
  /// из-за сведений об источнике не отбивается).
  factory ExchangeSource.fromManifest(Map<String, dynamic> m) {
    final device = m['device'];
    final at = m['exportedAt'];
    return ExchangeSource(
      device: device is String && device.trim().isNotEmpty
          ? device.trim()
          : null,
      exportedAt: at is String ? DateTime.tryParse(at) : null,
    );
  }
}

/// Что выгружено в файл (#201): вся база или одна карточка. Ключ
/// `scope` в manifest.json необязательный, kExchangeFormatVersion не
/// поднимается: в старом файле ключа нет — [CardExchangeBundle.scope]
/// null, и «есть здесь, нет в файле» для такого файла не считается.
enum ExchangeScope {
  base('base'),
  card('card');

  const ExchangeScope(this.key);

  /// Значение ключа `scope` в manifest.json.
  final String key;

  /// Толерантное чтение: незнакомое значение — как отсутствующее.
  static ExchangeScope? fromManifest(Object? value) {
    for (final s in values) {
      if (s.key == value) return s;
    }
    return null;
  }
}

/// Решение по умолчанию в конфликте (#193): оставить более новую версию
/// по дате изменения. Даты равны — своё (ничего не меняется).
CardConflictChoice defaultConflictChoice(
        ProductCard existing, ProductCard incoming) =>
    incoming.updatedAt.isAfter(existing.updatedAt)
        ? CardConflictChoice.replace
        : CardConflictChoice.keepOwn;

/// Разобранный архив обмена.
class CardExchangeBundle {
  /// Карточки из cards.json (в порядке файла).
  final List<ProductCard> cards;

  /// Целые снимки: имя в архиве → байты.
  final Map<String, Uint8List> photos;

  /// Имена снимков, на которые есть ссылки, но файл отсутствует
  /// или битый: карточка импортируется без такого снимка (образец —
  /// SizePhotoStore.addAll, #96: ошибка одного файла не роняет пачку).
  final List<String> brokenPhotos;

  /// Откуда файл (#193): устройство и время выгрузки из manifest.json.
  final ExchangeSource source;

  /// Что выгружено (#201); null — файл без ключа `scope` (прежней версии).
  final ExchangeScope? scope;

  CardExchangeBundle(this.cards, this.photos, this.brokenPhotos,
      {this.source = const ExchangeSource(), this.scope});
}

/// Сборка архива обмена. Top-level — выполняется в изоляте (compute).
/// [cardsJson] — toJson карточек; [photoPaths] — пути файлов снимков,
/// только те, на которые есть ссылки. Отсутствующий на диске файл
/// пропускается (ссылка останется битой — её обработает импорт).
///
/// [source] (#193) — устройство и время выгрузки в manifest.json; без
/// него пишется только время, как до #193. [scope] (#201) — вся база или
/// одна карточка; без него ключа нет, как до #201.
Uint8List buildExchangeArchive(
    List<Map<String, dynamic>> cardsJson, List<String> photoPaths,
    {ExchangeSource? source, ExchangeScope? scope}) {
  final archive = Archive();
  archive.addFile(ArchiveFile.string(
      'manifest.json',
      jsonEncode({
        'exchangeVersion': kExchangeFormatVersion,
        'exportedAt': DateTime.now().toIso8601String(),
        'cardCount': cardsJson.length,
        ...?source?.toManifest(),
        if (scope != null) 'scope': scope.key,
      })));
  archive.addFile(
      ArchiveFile.string('cards.json', jsonEncode({'items': cardsJson})));
  for (final path in photoPaths) {
    final f = File(path);
    if (!f.existsSync()) continue;
    // Имя — последний сегмент по обоим разделителям: пути приходят
    // с '/' даже на Windows (Platform.pathSeparator там '\', и split
    // по нему вернул бы путь целиком).
    final name = path.split(RegExp(r'[\\/]')).last;
    archive.addFile(ArchiveFile('photos/$name', f.lengthSync(),
        f.readAsBytesSync()));
  }
  final out = ZipEncoder().encode(archive);
  if (out == null) throw StateError('Не удалось собрать архив обмена');
  return Uint8List.fromList(out);
}

/// Обёртка для compute (один аргумент, #77).
Uint8List buildExchangeArchiveTask(
        (List<Map<String, dynamic>>, List<String>) args) =>
    buildExchangeArchive(args.$1, args.$2);

/// Обёртка для compute со сведениями об источнике (#193) и о том, что
/// выгружено (#201).
Uint8List buildExchangeArchiveScopedTask(
        (
          List<Map<String, dynamic>>,
          List<String>,
          ExchangeSource,
          ExchangeScope
        ) args) =>
    buildExchangeArchive(args.$1, args.$2, source: args.$3, scope: args.$4);

/// Разбор архива обмена. Top-level — выполняется в изоляте (compute).
/// Чужой/повреждённый/обрезанный файл → FormatException с понятным
/// текстом; вызывающий обязан оставить базу нетронутой.
CardExchangeBundle parseExchangeArchive(Uint8List bytes) {
  Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes, verify: true);
  } catch (_) {
    throw const FormatException('Файл не читается как архив обмена');
  }
  Map<String, dynamic> manifest;
  try {
    final f = archive.findFile('manifest.json');
    if (f == null) throw const FormatException('');
    manifest = jsonDecode(utf8.decode(f.content as List<int>))
        as Map<String, dynamic>;
  } catch (_) {
    throw const FormatException('Это не файл обмена карточками '
        '(нет manifest.json)');
  }
  final version = (manifest['exchangeVersion'] as num?)?.toInt();
  if (version == null) {
    throw const FormatException('В manifest.json нет версии формата');
  }
  if (version > kExchangeFormatVersion) {
    throw FormatException('Файл обмена из более новой версии приложения '
        '(формат $version > $kExchangeFormatVersion)');
  }
  Map<String, dynamic> cardsDoc;
  try {
    final f = archive.findFile('cards.json');
    if (f == null) throw const FormatException('');
    cardsDoc = jsonDecode(utf8.decode(f.content as List<int>))
        as Map<String, dynamic>;
  } catch (_) {
    throw const FormatException('Архив повреждён (cards.json)');
  }
  final List<ProductCard> cards;
  try {
    cards = (cardsDoc['items'] as List<dynamic>)
        .map((e) => ProductCard.fromJson(e as Map<String, dynamic>))
        .toList();
  } catch (e) {
    // Карточка, которую не читает даже толерантный fromJson, — файл
    // повреждён: импорт из наполовину прочитанного архива недопустим.
    throw FormatException('Архив повреждён (карточка не читается: $e)');
  }
  final photos = <String, Uint8List>{};
  final broken = <String>[];
  final inArchive = <String, Uint8List>{};
  for (final f in archive.files) {
    if (!f.isFile || !f.name.startsWith('photos/')) continue;
    final name = f.name.substring('photos/'.length);
    if (!_isSafePhotoName(name)) continue; // обход пути — не снимок
    inArchive[name] = Uint8List.fromList(f.content as List<int>);
  }
  for (final c in cards) {
    for (final name in c.photos) {
      if (photos.containsKey(name) || broken.contains(name)) continue;
      if (!_isSafePhotoName(name)) {
        broken.add(name); // ссылка с «..»/разделителем — как битая
        continue;
      }
      final bytes = inArchive[name];
      if (bytes == null || !_looksLikeJpeg(bytes)) {
        broken.add(name);
      } else {
        photos[name] = bytes;
      }
    }
  }
  return CardExchangeBundle(cards, photos, broken,
      source: ExchangeSource.fromManifest(manifest),
      scope: ExchangeScope.fromManifest(manifest['scope']));
}

/// Выбор пользователя при конфликте «тот же id, содержимое отличается».
enum CardConflictChoice { replace, keepOwn, addCopy }

/// Итог импорта (для снекбара и тестов).
class CardImportReport {
  var added = 0; // новые id
  var skippedIdentical = 0; // тот же id, содержимое совпадает
  var replaced = 0; // конфликт → заменить своё
  var keptOwn = 0; // конфликт → оставить своё
  var copies = 0; // конфликт → добавить копией (новый id)
  var renamed = 0; // приезжей выдано свободное имя
  var unavailable = 0; // незнакомая форма — показывается недоступной
  var missingPhotos = 0; // снимков не хватило/битые

  /// Из [replaced] — решено «применить ко всем: оставлять более новую»
  /// (#201): в файле новее.
  var autoReplaced = 0;

  /// Из [keptOwn] — решено «применить ко всем» (#201): своя новее или
  /// даты равны.
  var autoKeptOwn = 0;

  /// Снимки, на которые до импорта ссылались карточки базы, а после —
  /// никто (#193): фото заменённых карточек. Импорт их не удаляет —
  /// вызывающий переносит их в резервную копию.
  final evictedPhotos = <String>[];

  String summary() {
    final parts = <String>[
      if (added > 0) 'добавлено $added',
      if (replaced > 0)
        _withAuto('заменено', replaced, autoReplaced, 'новее в файле'),
      if (copies > 0) 'копий $copies',
      if (skippedIdentical > 0) 'без изменений $skippedIdentical',
      if (keptOwn > 0)
        autoKeptOwn == 0
            ? 'оставлено своё $keptOwn'
            : _withAuto('оставлено', keptOwn, autoKeptOwn, 'своя новее'),
      if (missingPhotos > 0) 'без снимков $missingPhotos',
    ];
    return parts.isEmpty ? 'Новых карточек нет' : parts.join(', ');
  }

  /// «заменено 3 (новее в файле)» (#201); часть решена вручную —
  /// «заменено 4 (новее в файле — 3)».
  static String _withAuto(String verb, int total, int auto, String why) =>
      auto == 0
          ? '$verb $total'
          : auto == total
              ? '$verb $total ($why)'
              : '$verb $total ($why — $auto)';
}

/// Занятость имени — по НАКАПЛИВАЕМОМУ списку items (ревью #114):
/// store видит состояние до импорта и не знает ни о карточках,
/// добавленных этим же файлом, ни о заменах — проверка по store дала
/// бы [KS, KS]. Имя — ключ уникальности (add/update/открытие).
/// [exceptId] — заменяемая карточка: её имя для неё же не занято.
bool _nameTaken(List<ProductCard> items, String name,
        {String? exceptId}) =>
    items.any((c) =>
        c.id != exceptId &&
        normalizeEntryName(c.name) == normalizeEntryName(name));

/// Свободное имя для приезжей карточки: правила именования не трогаем
/// (#106 ч.1) — normalizeEntryName и суффикс « (N)».
String freeCardName(List<ProductCard> items, String base,
    {String? exceptId}) {
  if (!_nameTaken(items, base, exceptId: exceptId)) return base;
  for (var i = 2;; i++) {
    final candidate = '$base ($i)';
    if (!_nameTaken(items, candidate, exceptId: exceptId)) {
      return candidate;
    }
  }
}

/// Слияние разобранного архива с базой. Разбор (parseExchangeArchive)
/// уже прошёл целиком — здесь либо одна атомарная запись карточек,
/// либо исключение до всякой записи. Фото: staging во временный
/// подкаталог, перенос после успешной записи карточек.
///
/// [applyNewerToAll] (#201) — «Применить ко всем оставшимся: оставлять
/// более новую». Пока он возвращает false, каждый конфликт решает
/// [resolveConflict]. Как только true — оставшиеся конфликты решаются
/// без вопроса по датам ([defaultConflictChoice]: в файле новее —
/// «заменить», своя новее или даты равны — «оставить свою»); «добавить
/// копией» так не выбирается никогда. Конфликт, в диалоге которого
/// галочку отметили, решён кнопкой; совпала она с более новой — он
/// считается вместе с решёнными «ко всем».
Future<CardImportReport> mergeCardExchange({
  required CatalogStore<ProductCard> store,
  required Directory photosDir,
  required CardExchangeBundle bundle,
  required Future<CardConflictChoice> Function(
          ProductCard existing, ProductCard incoming)
      resolveConflict,
  bool Function()? applyNewerToAll,
}) async {
  final report = CardImportReport();
  // Хэши снимков существующих карточек (сравнение по содержимому).
  Future<Set<String>> existingHashes(ProductCard c) async {
    final out = <String>{};
    for (final name in c.photos) {
      final f = File('${photosDir.path}/$name');
      if (f.existsSync()) out.add(photoContentHash(f.readAsBytesSync()));
    }
    return out;
  }

  // 1) Решения по каждой приезжей карточке (до всякой записи).
  final byId = {for (final c in store.items) c.id: c};
  final photoBytes = <String, Uint8List>{}; // новое имя → байты
  final doc = jsonDecode(store.exportJson()) as Map<String, dynamic>;
  final items = (doc['items'] as List<dynamic>)
      .map((e) => ProductCard.fromJson(e as Map<String, dynamic>))
      .toList();
  final photosBefore = {for (final c in items) ...c.photos};

  // Снимок пригоден к записи, только если он целый И его имя — базовое
  // имя файла (#189): имя попадает в путь записи дословно, а на Windows
  // разделителем служит и «\», и «C:\…» — абсолютный путь. Проверка
  // стоит в точке записи, а не только в разборе архива: что бы ни пришло
  // в bundle, запись не выходит за photosDir.
  bool usable(String p) =>
      !bundle.brokenPhotos.contains(p) &&
      _isSafePhotoName(p) &&
      bundle.photos.containsKey(p);

  for (final raw in bundle.cards) {
    // Битые/отсутствующие снимки отрезаются до сравнения и записи.
    final incoming = raw.photos.any((p) => !usable(p))
        ? raw.copyWith(photos: raw.photos.where(usable).toList())
        : raw;
    report.missingPhotos +=
        raw.photos.length - incoming.photos.length;
    if (incoming.shapeEnum == null) report.unavailable++;

    // Имя занято: в size_photos или среди уже распределённых этим
    // импортом. Без учёта регистра (#189): на Windows «A.jpg» и «a.jpg» —
    // один файл, второй снимок молча затёр бы первый.
    bool taken(String name) =>
        photoBytes.keys.any((k) => k.toLowerCase() == name.toLowerCase()) ||
        File('${photosDir.path}/$name').existsSync();

    String newPhotoName(String archiveName) {
      // Имя свободно в size_photos → сохраняем; занято (другой
      // снимок с таким именем) → суффикс. Свои уже распределённые
      // имена тоже заняты.
      if (!taken(archiveName)) return archiveName;
      final stem = archiveName.replaceAll(RegExp(r'\.jpg$'), '');
      for (var i = 2;; i++) {
        final candidate = '${stem}_$i.jpg';
        if (!taken(candidate)) return candidate;
      }
    }

    Future<ProductCard> withImportedPhotos(ProductCard c) async {
      if (c.photos.isEmpty) return c;
      final names = <String>[];
      for (final p in c.photos) {
        final bytes = bundle.photos[p]!;
        final target = newPhotoName(p);
        photoBytes[target] = bytes;
        names.add(target);
      }
      return c.copyWith(photos: names);
    }

    final existing = byId[incoming.id];
    if (existing == null) {
      // Новый id. Имя занято чужой карточкой → обе живут, приезжей —
      // свободное имя (молча сливать разные карточки недопустимо).
      var card = incoming;
      if (_nameTaken(items, card.name)) {
        card = card.copyWith(name: freeCardName(items, card.name));
        report.renamed++;
      }
      final withPhotos = await withImportedPhotos(card);
      items.add(withPhotos);
      report.added++;
      continue;
    }

    // Тот же id: канонический JSON без photos (и без даты изменения,
    // #193) + снимки множеством хэшей.
    final sameFields = _contentJson(existing) == _contentJson(incoming);
    final incomingHashes = incoming.photos
        .map((p) => photoContentHash(bundle.photos[p]!))
        .toSet();
    final existingH = await existingHashes(existing); // один раз
    final samePhotos = incomingHashes.length == existingH.length &&
        existingH.containsAll(incomingHashes);
    if (sameFields && samePhotos) {
      report.skippedIdentical++;
      continue;
    }
    final newer = defaultConflictChoice(existing, incoming);
    final choice = (applyNewerToAll?.call() ?? false)
        ? newer
        : await resolveConflict(existing, incoming);
    final auto = choice == newer && (applyNewerToAll?.call() ?? false);
    switch (choice) {
      case CardConflictChoice.replace:
        // Имя приезжей может быть занято ДРУГОЙ карточкой (ревью
        // #114: отправитель переименовал) — тогда свободное имя.
        var card = incoming;
        if (_nameTaken(items, card.name, exceptId: existing.id)) {
          card = card.copyWith(
              name: freeCardName(items, card.name,
                  exceptId: existing.id));
          report.renamed++;
        }
        card = await withImportedPhotos(card);
        final idx = items.indexWhere((e) => e.id == existing.id);
        items[idx] = card;
        report.replaced++;
        if (auto) report.autoReplaced++;
      case CardConflictChoice.keepOwn:
        report.keptOwn++;
        if (auto) report.autoKeptOwn++;
      case CardConflictChoice.addCopy:
        // Копия — ДРУГАЯ карточка: новый id + свободное имя, иначе
        // каждый следующий импорт снова упрётся в тот же конфликт.
        var card = ProductCard(
          name: freeCardName(items, incoming.name),
          modeIndex: incoming.modeIndex,
          shape: incoming.shape,
          entry: incoming.entry,
          values: incoming.values,
          material: incoming.material,
          dustType: incoming.dustType,
          dustNorm: incoming.dustNorm,
          workMode: incoming.workMode,
          dpAllowed: incoming.dpAllowed,
          gasTemperature: incoming.gasTemperature,
          aggressive: incoming.aggressive,
          constructionC: incoming.constructionC,
          photos: incoming.photos,
          comment: incoming.comment,
          createdAt: incoming.createdAt,
          // #193: импорт сохраняет дату изменения из файла.
          updatedAt: incoming.storedUpdatedAt,
          sourceFormatVersion: incoming.sourceFormatVersion,
          extra: incoming.extra,
          // id не передаём — свежий
        );
        card = await withImportedPhotos(card);
        items.add(card);
        report.copies++;
    }
  }

  // 2) Фото — во временный подкаталог (обрыв не оставляет сирот в
  // size_photos; tmp выносится в finally).
  final tmp = Directory(
      '${photosDir.path}/.import-${DateTime.now().millisecondsSinceEpoch}');
  try {
    if (photoBytes.isNotEmpty) {
      tmp.createSync(recursive: true);
      for (final e in photoBytes.entries) {
        File('${tmp.path}/${e.key}').writeAsBytesSync(e.value);
      }
    }
    // 3) Карточки — одной атомарной записью (#108).
    await store.importJson(jsonEncode({
      'baseVersion': doc['baseVersion'],
      'items': [for (final c in items) c.toJson()],
      'hidden': doc['hidden'],
    }));
    // 4) Перенос снимков из staging в size_photos.
    if (photoBytes.isNotEmpty) {
      photosDir.createSync(recursive: true);
      for (final name in photoBytes.keys) {
        File('${tmp.path}/$name').renameSync('${photosDir.path}/$name');
      }
    }
    final photosAfter = {for (final c in items) ...c.photos};
    report.evictedPhotos
        .addAll(photosBefore.where((p) => !photosAfter.contains(p)));
  } finally {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  }
  return report;
}

/// Карточки устройства, которых нет в файле всей базы (#201). Только для
/// файла с `scope: "base"`: в файле одной карточки и в старом файле без
/// ключа «нет в файле» ничего не значит — пусто. Сравнение по id, не по
/// имени. [existedBefore] — id карточек базы до импорта: копии, добавленные
/// этим же импортом, — из файла, их здесь нет.
List<ProductCard> cardsNotInFile({
  required Iterable<ProductCard> items,
  required Set<String> existedBefore,
  required CardExchangeBundle bundle,
}) {
  if (bundle.scope != ExchangeScope.base) return const [];
  final inFile = {for (final c in bundle.cards) c.id};
  return [
    for (final c in items)
      if (existedBefore.contains(c.id) && !inFile.contains(c.id)) c,
  ];
}

/// Удалить карточки [ids] из базы (#201, «Удалить отмеченные»):
/// 1) резервная копия `cards.json` тем же механизмом, что перед импортом
///    (#193); не создалась → [BackupException], ничего не удалено;
/// 2) карточки — одной атомарной записью;
/// 3) снимки удалённых карточек, на которые больше никто не ссылается, —
///    в ту же копию, не в корзину.
/// Возвращает копию.
Future<BackupEntry> deleteCardsWithBackup({
  required CatalogStore<ProductCard> store,
  required DataBackups backups,
  required Directory photosDir,
  required Set<String> ids,
  required String label,
}) async {
  final file = await store.workingFile();
  final backup = await backups.create(
    what: BackupWhat.delete,
    label: label,
    files: [file.path.split(RegExp(r'[\\/]')).last],
    failure: (reason) => 'Удаление не выполнено: не удалось создать '
        'резервную копию данных ($reason). Карточки не удалены.',
  );
  final doc = jsonDecode(store.exportJson()) as Map<String, dynamic>;
  final all = (doc['items'] as List<dynamic>)
      .map((e) => ProductCard.fromJson(e as Map<String, dynamic>))
      .toList();
  final kept = [
    for (final c in all)
      if (!ids.contains(c.id)) c,
  ];
  await store.importJson(jsonEncode({
    'baseVersion': doc['baseVersion'],
    'items': [for (final c in kept) c.toJson()],
    'hidden': doc['hidden'],
  }));
  final stillUsed = {for (final c in kept) ...c.photos};
  await backups.stashPhotos(backup, photosDir, {
    for (final c in all)
      if (ids.contains(c.id)) ...c.photos.where((p) => !stillUsed.contains(p)),
  });
  return backup;
}
