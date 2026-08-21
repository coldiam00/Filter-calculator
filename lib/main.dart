import 'package:flutter/material.dart';

import 'data/catalog_store.dart';
import 'data/dust.dart';
import 'data/dust_catalog.dart';
import 'data/history_store.dart';
import 'data/material.dart';
import 'data/material_catalog.dart';
import 'data/cartridge_size.dart';
import 'data/param_bus.dart';
import 'data/settings_store.dart';
import 'data/size_catalog.dart';
import 'data/size_photo_store.dart';
import 'ui/about_screen.dart';
import 'ui/dust_screen.dart';
import 'ui/fields.dart';
import 'ui/history_screen.dart';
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

  /// Библиотека типоразмеров (#27): то же двухслойное хранилище.
  final CatalogStore<CartridgeSize> _sizes = createSizeCatalog();

  /// Фото типоразмеров (#61).
  final SizePhotoStore _sizePhotos = SizePhotoStore.production();

  @override
  void initState() {
    super.initState();
    _materials.load();
    _dust.load();
    _settings.load();
    _sizes.load();
  }

  /// Ключ истории — для перезагрузки при открытии вкладки (#13).
  final GlobalKey<HistoryScreenState> _historyKey =
      GlobalKey<HistoryScreenState>();

  /// Значения, подставленные из истории: modeIndex → (ключ → значение).
  final Map<int, Map<String, double>> _pendingValues = {};

  /// Имена типоразмеров, подставленные из истории (#29).
  final Map<int, String> _pendingSizeNames = {};

  /// Счётчик для принудительного пересоздания экрана режима.
  final Map<int, int> _resetCounter = {};

  /// «Создать на основе» записи истории (#29): числовые условия уходят
  /// в шину (подхватят все вкладки), локальные поля режима и константа C
  /// на момент расчёта — через _pendingValues; нечисловые условия
  /// (материал, режим, пыль, среда) — в шину явно.
  void _openFromHistory(HistoryEntry entry) {
    final modeIndex = entry.modeIndex;
    final values = entryValuesForOpen(entry);
    _bus.updateAll(values, this);
    _bus.update('material', entry.material.name, this);
    _bus.update('workMode', entry.workMode, this);
    _bus.update('aggressive', entry.aggressive, this);
    _bus.update('dustType', entry.dustType, this);
    setState(() {
      _pendingValues[modeIndex] = values;
      if (entry.sizeName != null) _pendingSizeNames[modeIndex] = entry.sizeName!;
      _resetCounter[modeIndex] = (_resetCounter[modeIndex] ?? 0) + 1;
      _index = modeIndex;
    });
  }

  void _onTabSelected(int i) {
    setState(() => _index = i);
    if (i == kModes.length) {
      // Вкладка «История»: перечитать список (#13).
      _historyKey.currentState?.reload();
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
          initialSizeName: _pendingSizeNames.remove(i),
          constructionC: () => _settings.cFor(kModes[i].shape),
          sizes: _sizes,
          sizePhotos: _sizePhotos,
          materials: _materials,
          dust: _dust,
        ),
      HistoryScreen(key: _historyKey, onOpen: _openFromHistory),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(
            _index < kModes.length ? kModes[_index].title : 'История расчётов'),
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
          NavigationDestination(icon: Icon(Icons.history), label: 'История'),
        ],
      ),
    );
  }
}
