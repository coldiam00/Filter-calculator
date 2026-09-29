/// Модель справочника материалов — Excel 4.11, лист «Материалы».
///
/// 13 колонок (B..N), ровно как в Excel. Колонок v_цел/v_макс нет —
/// удалены в 4.10: скорость определяется процессом и допуском ΔP₀.
library;

/// Метка достоверности значения (происхождение по группам полей).
enum Provenance { passport, measured, fieldVerified, provisional }

/// Метка достоверности одного поля: тег + необязательные
/// «объект» и «дата» (для [Provenance.fieldVerified]).
class ProvenanceMark {
  final Provenance tag;

  /// Объект проверки (например, «Гофровочное оборудование»).
  final String? object;

  /// Дата проверки (например, «19.08.2026»).
  final String? date;

  const ProvenanceMark(this.tag, {this.object, this.date});

  factory ProvenanceMark.fromJson(Object? json) {
    // #104: незнакомый тег (запись из будущей версии, даунгрейд) —
    // provisional, а не ArgumentError из byName: иначе падает разбор
    // всего рабочего файла справочника.
    Provenance tagOf(Object? name) =>
        Provenance.values.asNameMap()[name] ?? Provenance.provisional;
    if (json is String) {
      return ProvenanceMark(tagOf(json));
    }
    final j = json as Map<String, dynamic>;
    return ProvenanceMark(
      tagOf(j['tag']),
      object: j['object'] as String?,
      date: j['date'] as String?,
    );
  }

  /// Компактная форма: строка для простых тегов, объект — с реквизитами.
  Object toJson() {
    if (object == null && date == null) return tag.name;
    return {
      'tag': tag.name,
      if (object != null) 'object': object,
      if (date != null) 'date': date,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is ProvenanceMark &&
      other.tag == tag &&
      other.object == object &&
      other.date == date;

  @override
  int get hashCode => Object.hash(tag, object, date);
}

/// Поля материала, для которых ведутся метки достоверности.
const kProvenanceFields = [
  'density',
  't',
  'perm',
  'tMax',
  'chemResistant',
  'cleanClass',
  'hMax',
];

/// Метки достоверности записи [incoming], пришедшей со стороны (импорт
/// Excel; дальше — форма редактирования, #166), — по полю
/// [kProvenanceFields] (#159).
///
/// [existing] — запись справочника с тем же именем в момент разбора
/// (в режиме «заменить» — запись до замены), null — такой нет.
/// [declared] — метки, заявленные вместе со значениями (колонки файла);
/// нет ключа — колонка пуста или её нет.
///
/// По полю:
///  - запись есть, значение изменилось → provisional без объекта и даты,
///    ЧТО БЫ ни было заявлено: иначе колонка метки выдавала бы новое
///    число за паспортное;
///  - заявлено → заявленная метка (в т.ч. у новой записи: файл
///    предприятия — источник его справочника);
///  - запись есть, значение то же → прежняя метка (или её отсутствие);
///  - записи нет → метки нет («не указано»).
///
/// Значения сравниваются разобранными, не текстом: 0.55 и
/// 0.55000000000000004 — одно число; cleanClass — через
/// [FilterMaterial.normalize] ('' и '—' — одно «пусто»); null == null.
Map<String, ProvenanceMark> resolveMaterialProvenance(
  FilterMaterial incoming, {
  FilterMaterial? existing,
  Map<String, ProvenanceMark> declared = const {},
}) {
  Object? value(FilterMaterial m, String field) => switch (field) {
        'density' => m.density,
        't' => m.t,
        'perm' => m.perm,
        'tMax' => m.tMax,
        'chemResistant' => m.chemResistant,
        'cleanClass' => FilterMaterial.normalize(m.cleanClass),
        'hMax' => m.hMax,
        _ => throw StateError('Поле без правила сравнения: $field'),
      };
  final result = <String, ProvenanceMark>{};
  for (final f in kProvenanceFields) {
    final ProvenanceMark? mark;
    if (existing != null && value(existing, f) != value(incoming, f)) {
      mark = const ProvenanceMark(Provenance.provisional);
    } else {
      mark = declared[f] ?? existing?.provenance[f];
    }
    if (mark != null) result[f] = mark;
  }
  return result;
}

/// Поля с метками, которые уезжают в [MaterialSnapshot] (#89): ровно поля
/// снимка, то есть то, что попадает в расчёт. `cleanClass` в ядро не идёт
/// никогда — его метки в снимке нет.
const kSnapshotProvenanceFields = [
  'density',
  't',
  'perm',
  'tMax',
  'chemResistant',
  'hMax',
];

/// Материал фильтровального полотна — запись справочника.
class FilterMaterial {
  /// Ключ, уникален (колонка B).
  String name;

  /// Группа для группировки (колонка C).
  String group;

  /// Плотность полотна, г/м² (D) — масса полотна.
  double density;

  /// Толщина полотна, мм (E) — контроль W_in.
  double t;

  /// Воздухопроницаемость при 200 Па, л/(м²·с) (F) — ΔP₀ и потолок скорости.
  double perm;

  /// Рабочая температура «до», °C (G) — контроль температуры.
  double? tMax;

  /// Мин. размер частиц, мкм (H) — СТРОКА, справочно.
  String minParticle;

  /// Эффективность, % (I) — СТРОКА, справочно.
  String efficiency;

  /// Эффективность — нижняя граница, % (#160): число рядом с текстовым
  /// [efficiency] для отбора и сравнения. null — не указано. Текст не
  /// разбирается в число («H13», «≥ 99,5»). В снимок и расчёт не входит.
  double? efficiencyMin;

  /// Класс очистки (J) — справочно.
  String cleanClass;

  /// Хим. стойкость (K): Да→true, Нет→false, «—»→null.
  bool? chemResistant;

  /// Процесс применения (L) — справочно.
  String process;

  /// Макс. глубина гофры, мм (M) — контроль глубины гофры.
  double? hMax;

  /// Примечание (N) — подсказка.
  String? note;

  /// Метки достоверности по группам полей (ключ — имя поля).
  Map<String, ProvenanceMark> provenance;

  FilterMaterial({
    required this.name,
    required this.group,
    required this.density,
    required this.t,
    required this.perm,
    this.tMax,
    this.minParticle = '—',
    this.efficiency = '—',
    this.efficiencyMin,
    this.cleanClass = '—',
    this.chemResistant,
    this.process = '',
    this.hMax,
    this.note,
    Map<String, ProvenanceMark>? provenance,
  }) : provenance = provenance ?? customProvenance();

  /// «Пусто» для справочных строковых полей (group, cleanClass,
  /// minParticle, efficiency, process): '' после trim ИЛИ '—'.
  /// Прочерк ставит не пользователь, а импортёр Excel
  /// (material_excel.dart) и умолчания конструктора — поэтому правило
  /// живёт здесь, в модели данных, а не на экране (#120).
  static bool isBlank(String v) {
    final t = v.trim();
    return t.isEmpty || t == '—';
  }

  /// Правило ЗАПИСИ пустых справочных строк (group, cleanClass,
  /// minParticle, efficiency): ''/пробелы → '—', иначе — значение
  /// без краевых пробелов. Парно к [isBlank] (правило ЧТЕНИЯ):
  /// isBlank(normalize(v)) — true для любого пустого входа.
  ///
  /// Зовётся ТОЛЬКО из двух точек записи — импортёр Excel и ручное
  /// заведение. Конструктор намеренно НЕ нормализует: fromJson идёт
  /// через конструктор, и нормализация на чтении меняла бы
  /// сериализацию прочитанных записей ('' → '—'), а с ней — миграцию
  /// примеров #116 (запись, отличавшаяся от эталона только пустой
  /// строкой, получила бы метку примера и была бы заменена). Умолчания
  /// конструктора (`= '—'`) — «поле опущено», не «поле пустое» — не трогаем.
  static String normalize(String v) {
    final t = v.trim();
    return t.isEmpty ? '—' : t;
  }

  /// Группа задана (не пусто по [isBlank]).
  bool get hasGroup => !isBlank(group);

  /// Класс очистки задан (не пусто по [isBlank]).
  bool get hasCleanClass => !isBlank(cleanClass);

  /// Метки для пользовательской записи: значения введены вручную,
  /// до подтверждения — «предварительное значение».
  static Map<String, ProvenanceMark> customProvenance() => {
        for (final f in kProvenanceFields) f: const ProvenanceMark(Provenance.provisional),
      };

  factory FilterMaterial.fromJson(Map<String, dynamic> j) => FilterMaterial(
        name: j['name'] as String,
        group: j['group'] as String,
        density: (j['density'] as num).toDouble(),
        t: (j['t'] as num).toDouble(),
        perm: (j['perm'] as num).toDouble(),
        tMax: (j['tMax'] as num?)?.toDouble(),
        // minParticle и efficiency — СТРОКИ (в Excel смешаны 13 и «≥ 99,5»),
        // парсинг в double уронил бы загрузку.
        minParticle: j['minParticle'] as String,
        efficiency: j['efficiency'] as String,
        efficiencyMin: (j['efficiencyMin'] as num?)?.toDouble(),
        cleanClass: j['cleanClass'] as String,
        chemResistant: j['chemResistant'] as bool?,
        process: j['process'] as String,
        hMax: (j['hMax'] as num?)?.toDouble(),
        note: j['note'] as String?,
        provenance: {
          for (final e in (j['provenance'] as Map<String, dynamic>? ?? {}).entries)
            e.key: ProvenanceMark.fromJson(e.value),
        },
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'group': group,
        'density': density,
        't': t,
        'perm': perm,
        'tMax': tMax,
        'minParticle': minParticle,
        'efficiency': efficiency,
        // Только если задано: JSON записей без значения побайтно прежний —
        // на нём держатся isModified и распознавание примеров (#116).
        if (efficiencyMin != null) 'efficiencyMin': efficiencyMin,
        'cleanClass': cleanClass,
        'chemResistant': chemResistant,
        'process': process,
        'hMax': hMax,
        'note': note,
        'provenance': {for (final e in provenance.entries) e.key: e.value.toJson()},
      };

  /// Неизменяемый снимок полей, влияющих на расчёт.
  MaterialSnapshot snapshot() => MaterialSnapshot(
        name: name,
        density: density,
        t: t,
        perm: perm,
        tMax: tMax,
        chemResistant: chemResistant,
        hMax: hMax,
        provenance: {
          for (final f in kSnapshotProvenanceFields)
            if (provenance[f] != null) f: provenance[f]!,
        },
      );

  FilterMaterial copy() => FilterMaterial.fromJson(toJson());
}

/// Неизменяемая копия материала для расчёта.
///
/// `FilterCalculator` остаётся чистой функцией: поля снимка подставляются
/// в [CalcInputs] (`t`→thickness, `perm`→permeability, `density`→mediaDensity,
/// `hMax`, `tMax`, `chemResistant`). Снимок сохраняется в историю и попадает
/// в отчёт: после правки справочника расчёт из истории воспроизводится.
///
/// [provenance] (#89) — метки достоверности полей снимка на момент его
/// снятия: отчёт предупреждает о предварительных значениях по меткам
/// того же снимка, из которого взяты числа. Нет метки поля — «не
/// указано»: ни предупреждения, ни паспорта. В равенство метки НЕ
/// входят: на == держатся уведомление о расхождении со справочником
/// и признак демо-материала, а снимки карточек, сохранённых до #89,
/// меток не имеют.
class MaterialSnapshot {
  final String name;
  final double density;
  final double t;
  final double perm;
  final double? tMax;
  final bool? chemResistant;
  final double? hMax;
  final Map<String, ProvenanceMark> provenance;

  const MaterialSnapshot({
    required this.name,
    required this.density,
    required this.t,
    required this.perm,
    this.tMax,
    this.chemResistant,
    this.hMax,
    this.provenance = const {},
  });

  factory MaterialSnapshot.fromJson(Map<String, dynamic> j) => MaterialSnapshot(
        name: j['name'] as String,
        density: (j['density'] as num).toDouble(),
        t: (j['t'] as num).toDouble(),
        perm: (j['perm'] as num).toDouble(),
        tMax: (j['tMax'] as num?)?.toDouble(),
        chemResistant: j['chemResistant'] as bool?,
        hMax: (j['hMax'] as num?)?.toDouble(),
        // Незнакомый тег — provisional (ProvenanceMark.fromJson, #104).
        provenance: {
          for (final e
              in (j['provenance'] as Map<String, dynamic>? ?? {}).entries)
            e.key: ProvenanceMark.fromJson(e.value),
        },
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'density': density,
        't': t,
        'perm': perm,
        'tMax': tMax,
        'chemResistant': chemResistant,
        'hMax': hMax,
        // Пустую карту не пишем: снимок без меток сериализуется побайтно
        // как до #89 (формат карточки не меняется, версия остаётся 3).
        if (provenance.isNotEmpty)
          'provenance': {
            for (final e in provenance.entries) e.key: e.value.toJson()
          },
      };

  /// Равенство — только по полям расчёта; метки не сравниваются (см.
  /// описание класса).
  @override
  bool operator ==(Object other) =>
      other is MaterialSnapshot &&
      other.name == name &&
      other.density == density &&
      other.t == t &&
      other.perm == perm &&
      other.tMax == tMax &&
      other.chemResistant == chemResistant &&
      other.hMax == hMax;

  @override
  int get hashCode =>
      Object.hash(name, density, t, perm, tMax, chemResistant, hMax);
}

/// Заводской снимок М704 — запись «М704» из assets/materials_factory.json
/// (Excel 4.11). Используется миграцией истории 1.1.0 (#29): старые
/// записи без материала считаются рассчитанными по М704.
const kFactoryM704Snapshot = MaterialSnapshot(
  name: 'М704',
  density: 180,
  t: 0.46,
  perm: 215,
  tMax: 80,
  chemResistant: false,
  hMax: 70,
);

/// Результат валидации материала: жёсткие ошибки блокируют сохранение,
/// мягкие предупреждения — жёлтая подсказка.
class MaterialIssues {
  final List<String> errors;
  final List<String> warnings;

  const MaterialIssues({this.errors = const [], this.warnings = const []});

  bool get isValid => errors.isEmpty;
}

/// Нормализация имени для проверки дублей:
/// без учёта регистра, краевых и повторных пробелов.
String normalizeMaterialName(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

const _softHint = 'Нетипичное значение — проверьте по паспорту';

/// Валидация записи справочника.
///
/// Жёсткая (блокирует сохранение): name непустое и уникальное без учёта
/// регистра; density 0–2000; t 0–5; perm 0–2000; tMax 0–400 или пусто;
/// hMax 0–500 или пусто.
/// Мягкая (жёлтая подсказка): t вне 0.3–1.5; density вне 100–400;
/// perm вне 50–500; hMax вне 20–80.
///
/// [nameTaken] — проверка дубля имени (после [normalizeMaterialName]).
MaterialIssues validateMaterial(
  FilterMaterial m, {
  required bool Function(String normalizedName) nameTaken,
}) {
  final errors = <String>[];
  final warnings = <String>[];

  final normalized = normalizeMaterialName(m.name);
  if (normalized.isEmpty) {
    errors.add('Укажите название материала');
  } else if (nameTaken(normalized)) {
    errors.add('Материал «${m.name.trim()}» уже есть в справочнике');
  }
  // #104: NaN проходит диапазонные проверки молча (сравнения с NaN
  // всегда false), а jsonEncode(NaN) бросает — запись портит хранилище.
  for (final (label, v) in [
    ('Плотность', m.density),
    ('Толщина', m.t),
    ('Воздухопроницаемость', m.perm),
    ('Рабочая температура', m.tMax),
    ('H_max', m.hMax),
    ('Эффективность мин.', m.efficiencyMin),
  ]) {
    if (v != null && !v.isFinite) {
      errors.add('$label: нечисловое значение (NaN/бесконечность)');
    }
  }
  if (m.density < 0 || m.density > 2000) {
    errors.add('Плотность вне диапазона 0–2000 г/м²');
  }
  if (m.t < 0 || m.t > 5) {
    errors.add('Толщина вне диапазона 0–5 мм');
  }
  if (m.perm < 0 || m.perm > 2000) {
    errors.add('Воздухопроницаемость вне диапазона 0–2000 л/(м²·с)');
  }
  if (m.tMax != null && (m.tMax! < 0 || m.tMax! > 400)) {
    errors.add('Рабочая температура вне диапазона 0–400 °C');
  }
  if (m.hMax != null && (m.hMax! < 0 || m.hMax! > 500)) {
    errors.add('H_max вне диапазона 0–500 мм');
  }
  if (m.efficiencyMin != null &&
      (m.efficiencyMin! < 0 || m.efficiencyMin! > 100)) {
    errors.add('Эффективность мин. вне диапазона 0–100 %');
  }

  if (m.t < 0.3 || m.t > 1.5) warnings.add('t = ${m.t} мм: $_softHint');
  if (m.density < 100 || m.density > 400) {
    warnings.add('Плотность ${m.density} г/м²: $_softHint');
  }
  if (m.perm < 50 || m.perm > 500) {
    warnings.add('P = ${m.perm} л/(м²·с): $_softHint');
  }
  if (m.hMax != null && (m.hMax! < 20 || m.hMax! > 80)) {
    warnings.add('H_max = ${m.hMax} мм: $_softHint');
  }

  return MaterialIssues(errors: errors, warnings: warnings);
}
