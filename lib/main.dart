import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'data/card_catalog.dart';
import 'data/card_migration.dart';
import 'data/catalog_store.dart';
import 'data/dust.dart';
import 'data/dust_catalog.dart';
import 'data/material.dart';
import 'data/material_catalog.dart';
import 'data/param_bus.dart';
import 'data/product_card.dart';
import 'data/settings_store.dart';
import 'data/size_catalog.dart' show kSizesWorkingFile;
import 'data/size_photo_store.dart';
import 'ui/about_screen.dart';
import 'ui/base_screen.dart';
import 'ui/dust_screen.dart';
import 'ui/fields.dart';
import 'ui/materials_screen.dart';
import 'ui/mode_screen.dart';
import 'ui/settings_screen.dart';

void main() {
  runApp(const FilterCalculatorApp());
}

class FilterCalculatorApp extends StatelessWidget {
  const FilterCalculatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF1565C0); // инженерный синий
    return MaterialApp(
      title: 'Калькулятор фильтров',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.light,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          filled: true,
        ),
        cardTheme: const CardThemeData(
          elevation: 1,
          margin: EdgeInsets.zero,
        ),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  /// Общая шина параметров между вкладками (#15).
  final ParamBus _bus = ParamBus();

  /// Справочник материалов (#22): двухслойное хранилище.
  final CatalogStore<FilterMaterial> _materials = createMaterialCatalog();

  /// Справочник пыли (#23): то же двухслойное хранилище.
  final CatalogStore<DustType> _dust = createDustCatalog();

  /// Настройки приложения (#26): константа конструкции C.
  final AppSettings _settings = AppSettings.production();

  /// «База» карточек продукта (#80): то же двухслойное хранилище.
  final CatalogStore<ProductCard> _cards = createCardCatalog();

  /// Фото изделий (#61, #80).
  final SizePhotoStore _sizePhotos = SizePhotoStore.production();

  @override
  void initState() {
    super.initState();
    _materials.load();
    _dust.load();
    _settings.load();
    // #80: одноразовая миграция типоразмеров → карточки и удаление
    // истории — ДО первой загрузки базы.
    getApplicationDocumentsDirectory()
        .then((docs) => migrateToCardsOnFirstRun(
              sizesFileLoader: () async =>
                  File('${docs.path}/$kSizesWorkingFile'),
              cardsFileLoader: () async =>
                  File('${docs.path}/$kCardsWorkingFile'),
              // Водящая β: первая вкладка нужной формы (решение заказчика).
              modeIndexForShape: (shape) =>
                  kModes.indexWhere((m) => m.shape == shape),
            ))
        .then((_) => _cards.load());
  }

  /// Ключ базы — для перезагрузки при открытии вкладки (#13).
  final GlobalKey<BaseScreenState> _baseKey = GlobalKey<BaseScreenState>();

  /// Значения, подставленные из карточки: modeIndex → (ключ → значение).
  final Map<int, Map<String, double>> _pendingValues = {};

  /// Имена карточек, подставленные из базы (#80).
  final Map<int, String> _pendingCardNames = {};

  /// Счётчик для принудительного пересоздания экрана режима.
  final Map<int, int> _resetCounter = {};

  /// Открытие карточки из «Базы» (#80): числовые условия уходят
  /// в шину (подхватят все вкладки), локальные поля режима и константа C
  /// на момент сохранения — через _pendingValues; нечисловые условия
  /// (материал, режим, пыль, среда) — в шину явно.
  void _openFromBase(ProductCard card) {
    final modeIndex = card.modeIndex;
    if (modeIndex < 0 || modeIndex >= kModes.length) return;
    final values = cardValuesForOpen(card);
    _bus.updateAll(values, this);
    _bus.update('material', card.material.name, this);
    _bus.update('workMode', card.workMode, this);
    _bus.update('aggressive', card.aggressive, this);
    _bus.update('dustType', card.dustType, this);
    setState(() {
      _pendingValues[modeIndex] = values;
      _pendingCardNames[modeIndex] = card.name;
      _resetCounter[modeIndex] = (_resetCounter[modeIndex] ?? 0) + 1;
      _index = modeIndex;
    });
  }

  void _onTabSelected(int i) {
    setState(() => _index = i);
    if (i == kModes.length) {
      // Вкладка «База»: перечитать список (#13).
      _baseKey.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      for (var i = 0; i < kModes.length; i++)
        ModeScreen(
          key: ValueKey('mode_$i-${_resetCounter[i] ?? 0}'),
          mode: kModes[i],
          bus: _bus,
          initialValues: _pendingValues.remove(i),
          initialCardName: _pendingCardNames.remove(i),
          constructionC: () => _settings.cFor(kModes[i].shape),
          cards: _cards,
          sizePhotos: _sizePhotos,
          materials: _materials,
          dust: _dust,
        ),
      BaseScreen(
          key: _baseKey,
          cards: _cards,
          photos: _sizePhotos,
          onOpen: _openFromBase),
    ];

    return Scaffold(
      appBar: AppBar(
        title:
            Text(_index < kModes.length ? kModes[_index].title : 'База'),
        actions: [
          IconButton(
            icon: const Icon(Icons.menu_book_outlined),
            tooltip: 'Справочник материалов',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MaterialsScreen(catalog: _materials),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.blur_on),
            tooltip: 'Справочник пыли',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => DustScreen(catalog: _dust),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Настройки',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsScreen(settings: _settings),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'О калькуляторе',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('О калькуляторе')),
                  body: const AboutScreen(),
                ),
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _onTabSelected,
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.crop_16_9), label: 'Цилиндр β'),
          NavigationDestination(
              icon: Icon(Icons.crop_16_9_outlined), label: 'Цилиндр S'),
          NavigationDestination(
              icon: Icon(Icons.change_history), label: 'Конус β'),
          NavigationDestination(
              icon: Icon(Icons.change_history_outlined), label: 'Конус S'),
          NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined), label: 'База'),
        ],
      ),
    );
  }
}
