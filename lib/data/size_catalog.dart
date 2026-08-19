/// Библиотека типоразмеров приложения: [CatalogStore]<[CartridgeSize]>,
/// настроенный на (пустой) заводской asset и рабочий файл в документах.
///
/// Хранилище — тот же [CatalogStore], что у материалов (#22) и пыли (#23):
/// код не дублируется, специфика — только в колбэках сериализации и ключе
/// списка заводского JSON («sizes»).
library;

import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import 'cartridge_size.dart';
import 'catalog_store.dart';

/// Заводской asset библиотеки типоразмеров (только чтение).
/// ПУСТОЙ: номенклатура компании неизвестна, библиотека наполняется
/// пользователем (#27).
const kSizesFactoryAsset = 'assets/sizes_factory.json';

/// Имя рабочего файла в каталоге документов приложения.
const kSizesWorkingFile = 'sizes.json';

/// Создаёт библиотеку типоразмеров с продакшн-путями.
/// В тестах используйте [CatalogStore] напрямую с подменёнными загрузчиками.
CatalogStore<CartridgeSize> createSizeCatalog() => CatalogStore(
      factoryLoader: () => rootBundle.loadString(kSizesFactoryAsset),
      workingFileLoader: () async => File(
          '${(await getApplicationDocumentsDirectory()).path}/$kSizesWorkingFile'),
      fromJson: CartridgeSize.fromJson,
      toJson: (s) => s.toJson(),
      nameOf: (s) => s.name,
      factoryItemsKey: 'sizes',
    );
