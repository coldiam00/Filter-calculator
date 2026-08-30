/// «База» карточек продукта приложения: [CatalogStore]<[ProductCard]>,
/// настроенный на (пустой) заводской asset и рабочий файл в документах.
///
/// Хранилище — тот же [CatalogStore], что у материалов (#22), пыли (#23)
/// и типоразмеров (#27): код не дублируется, специфика — только в колбэках
/// сериализации (#80).
library;

import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import 'catalog_store.dart';
import 'product_card.dart';
import 'size_catalog.dart' show kSizesFactoryAsset;

/// Имя рабочего файла базы карточек в каталоге документов приложения.
const kCardsWorkingFile = 'cards.json';

/// Ключ списка в заводском asset: переиспользуется существующий пустой
/// `sizes_factory.json` (заводская база пуста — номенклатура неизвестна,
/// З3), поэтому ключ остаётся «sizes».
const kCardsFactoryItemsKey = 'sizes';

/// Создаёт базу карточек с продакшн-путями.
/// В тестах используйте [CatalogStore] напрямую с подменёнными загрузчиками.
CatalogStore<ProductCard> createCardCatalog() => CatalogStore(
      factoryLoader: () => rootBundle.loadString(kSizesFactoryAsset),
      workingFileLoader: () async => File(
          '${(await getApplicationDocumentsDirectory()).path}/$kCardsWorkingFile'),
      fromJson: ProductCard.fromJson,
      toJson: (c) => c.toJson(),
      nameOf: (c) => c.name,
      factoryItemsKey: kCardsFactoryItemsKey,
      // #106: карточки формата 1/2 (без id) получают id при загрузке —
      // один раз, идемпотентно.
      needsWorkingResave: (j) => j['id'] == null,
    );
