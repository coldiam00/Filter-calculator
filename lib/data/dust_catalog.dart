/// Справочник пыли приложения: [CatalogStore]<[DustType]>, настроенный
/// на заводской asset и рабочий файл в папке данных.
///
/// Хранилище — тот же [CatalogStore], что у материалов (#22): код не
/// дублируется, специфика — только в колбэках сериализации.
library;

import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;

import 'app_data_dir.dart';
import 'catalog_store.dart';
import 'dust.dart';

/// Заводской asset справочника пыли (только чтение).
const kDustFactoryAsset = 'assets/dust_factory.json';

/// Имя рабочего файла в папке данных приложения (app_data_dir.dart).
const kDustWorkingFile = 'dust.json';

/// Создаёт справочник пыли с продакшн-путями.
/// В тестах используйте [CatalogStore] напрямую с подменёнными загрузчиками.
CatalogStore<DustType> createDustCatalog() => CatalogStore(
      factoryLoader: () => rootBundle.loadString(kDustFactoryAsset),
      workingFileLoader: () async => File(
          '${(await appDataDirectory()).path}/$kDustWorkingFile'),
      fromJson: DustType.fromJson,
      toJson: (d) => d.toJson(),
      nameOf: (d) => d.name,
    );
