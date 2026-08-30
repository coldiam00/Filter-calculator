/// Одноразовая миграция 2.1.x → 2.2.0 (#80): типоразмеры → карточки
/// «Базы», записи истории удаляются.
///
/// Вызывается из main.dart до загрузки каталога карточек. Одноразовость
/// определяется по наличию рабочего файла `cards.json`: он есть —
/// миграция уже выполнялась.
library;

import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../engine/calculator.dart' show FilterShape;
import 'atomic_write.dart';
import 'cartridge_size.dart';
import 'product_card.dart';

/// Ключ SharedPreferences, под которым история хранила записи
/// (HistoryStore удалён из приложения в #80; ключ оставлен здесь,
/// чтобы стереть данные при обновлении — решение заказчика).
const kLegacyHistoryPrefsKey = 'calc_history_v1';

/// Миграция при первом запуске 2.2.0:
///
/// 1. `cards.json` уже существует → выход (миграция одноразовая).
/// 2. Старый `sizes.json` (если есть) читается, каждый типоразмер →
///    карточка: размеры (`sizeValues`), фото (имена файлов, сами файлы
///    в `size_photos/` не перемещаются), note → комментарий. Условия
///    задачи — дефолты карточки (материал М704, пыль «Ручной ввод»,
///    pulse, ΔP₀ 150, C 135); вкладка режима — по форме, водящая β
///    (через [modeIndexForShape]). Старый `sizes.json` не удаляется
///    (read-only, страховка на откат).
/// 3. Записи истории (`calc_history_v1`) удаляются без архива.
Future<void> migrateToCardsOnFirstRun({
  required Future<File> Function() sizesFileLoader,
  required Future<File> Function() cardsFileLoader,
  required int Function(FilterShape shape) modeIndexForShape,
}) async {
  final cardsFile = await cardsFileLoader();
  if (cardsFile.existsSync()) return; // миграция уже выполнялась

  final cards = <ProductCard>[];
  final sizesFile = await sizesFileLoader();
  if (sizesFile.existsSync()) {
    // #104: битый legacy-файл (обрыв записи 2.1.x, правка руками) не
    // должен ронять миграцию — иначе cards.json не создаётся, база не
    // загружается никогда. Отказ ожидаем; реакция — миграция пустой базы,
    // сам sizes.json остаётся на месте (read-only, страховка на откат).
    Map<String, dynamic> doc;
    try {
      doc =
          jsonDecode(sizesFile.readAsStringSync()) as Map<String, dynamic>;
    } catch (_) {
      doc = {'items': <dynamic>[]};
    }
    for (final e in (doc['items'] as List<dynamic>? ?? [])) {
      // Одна битая запись не роняет остальные — пропускается.
      late final Map<String, dynamic> j;
      late final CartridgeSize s;
      try {
        j = e as Map<String, dynamic>;
        s = CartridgeSize.fromJson(j);
      } catch (_) {
        continue;
      }
      // Форма, неизвестная этой версии (#87): карточка сохраняется со
      // строкой формы как есть — покажется недоступной, но не потеряется
      // и не уронит миграцию. modeIndex для неё безразличен (источник
      // истины — shape/entry), ставим 0.
      cards.add(ProductCard(
        name: s.name,
        modeIndex: s.shape == null ? 0 : modeIndexForShape(s.shape!),
        // Форма и водящее — явно строками (#63): modeIndex — только
        // для обратной совместимости, источник истины — shape/entry.
        // Водящая β — решение заказчика.
        shape: j['shape'] as String?,
        entry: 'beta',
        values: sizeValues(s),
        photos: s.photos,
        comment: s.note,
      ));
    }
  }

  // Формат рабочего файла CatalogStore (см. catalog_store.dart).
  // #108: атомарная запись — обрыв здесь терял всю мигрируемую базу разом.
  await writeTextFileAtomic(
      cardsFile,
      jsonEncode({
        'baseVersion': 0,
        'items': [for (final c in cards) c.toJson()],
        'hidden': <String>[],
      }));

  // Записи истории удаляются (решение заказчика, #80).
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(kLegacyHistoryPrefsKey);
}
