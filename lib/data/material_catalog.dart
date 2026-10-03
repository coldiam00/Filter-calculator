/// Справочник материалов приложения: [CatalogStore]<[FilterMaterial]>,
/// настроенный на заводской asset и рабочий файл в папке данных.
library;

import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;

import 'app_data_dir.dart';
import 'catalog_store.dart';
import 'material.dart';

/// Заводской asset справочника материалов (только чтение).
const kMaterialsFactoryAsset = 'assets/materials_factory.json';

/// Имя рабочего файла в папке данных приложения (app_data_dir.dart).
const kMaterialsWorkingFile = 'materials.json';

/// Создаёт справочник материалов с продакшн-путями.
/// В тестах используйте [CatalogStore] напрямую с подменёнными загрузчиками.
CatalogStore<FilterMaterial> createMaterialCatalog() => CatalogStore(
      factoryLoader: () => rootBundle.loadString(kMaterialsFactoryAsset),
      workingFileLoader: () async => File(
          '${(await appDataDirectory()).path}/$kMaterialsWorkingFile'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
