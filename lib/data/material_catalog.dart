/// Справочник материалов приложения: [CatalogStore]<[FilterMaterial]>,
/// настроенный на заводской asset и рабочий файл в документах.
library;

import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import 'catalog_store.dart';
import 'material.dart';

/// Заводской asset справочника материалов (только чтение).
const kMaterialsFactoryAsset = 'assets/materials_factory.json';

/// Имя рабочего файла в каталоге документов приложения.
const kMaterialsWorkingFile = 'materials.json';

/// Создаёт справочник материалов с продакшн-путями.
/// В тестах используйте [CatalogStore] напрямую с подменёнными загрузчиками.
CatalogStore<FilterMaterial> createMaterialCatalog() => CatalogStore(
      factoryLoader: () => rootBundle.loadString(kMaterialsFactoryAsset),
      workingFileLoader: () async => File(
          '${(await getApplicationDocumentsDirectory()).path}/$kMaterialsWorkingFile'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
