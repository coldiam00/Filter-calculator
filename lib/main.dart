import 'dart:io';

import 'package:flutter/material.dart';

import 'data/app_data_dir.dart';
import 'data/card_catalog.dart';
import 'data/card_migration.dart';
import 'data/catalog_store.dart';
import 'data/data_backups.dart';
import 'data/dust.dart';
import 'data/dust_catalog.dart';
import 'data/material.dart';
import 'data/material_catalog.dart';
import 'data/param_bus.dart';
import 'data/product_card.dart';
import 'data/settings_store.dart';
import 'data/size_catalog.dart' show kSizesWorkingFile;
import 'data/size_photo_store.dart';
import 'theme.dart';
import 'ui/about_screen.dart';
import 'ui/base_screen.dart';
import 'ui/calc_screen.dart';
import 'ui/dust_screen.dart';
import 'ui/fields.dart';
import 'ui/materials_screen.dart';
import 'ui/mode_screen.dart' show publishCardToBus;
import 'ui/settings_screen.dart';

void main() {
  runApp(const FilterCalculatorApp());
}

class FilterCalculatorApp extends StatelessWidget {
  const FilterCalculatorApp({super.key});

  @override
  Widget build(BuildContext context) => buildFilterCalculatorApp();
}

/// MaterialApp приложения (#135): вынесен в top-level функцию, чтобы тест
/// проверял НАСТОЯЩИЙ MaterialApp (darkTheme/themeMode) приложения, а не
/// тему, подставленную в харнесс руками (так дефект дожил до сегодня — в
/// #133 тест прошёл на конфигурации, которой у пользователя не бывает).
MaterialApp buildFilterCalculatorApp() => MaterialApp(
      title: 'Калькулятор фильтров',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: const HomeScreen(),
    );

class HomeScreen extends StatefulWidget {
  /// Проверка папки данных при запуске (#189); подменяется в тестах.
  final Future<String?> Function() dataDirCheck;

  const HomeScreen({super.key, this.dataDirCheck = checkAppDataDirectory});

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

  /// Настройки приложения (#117): предельная удельная нагрузка.
  final AppSettings _settings = AppSettings.production();

  /// «База» карточек продукта (#80): то же двухслойное хранилище.
  final CatalogStore<ProductCard> _cards = createCardCatalog();

  /// Фото изделий (#61, #80).
  final SizePhotoStore _sizePhotos = SizePhotoStore.production();

  /// Резервные копии перед импортом (#193): папка данных приложения.
  final DataBackups _backups = DataBackups.production();

  @override
  void initState() {
    super.initState();
    // #189: папка данных не создаётся или не принимает запись (Windows,
    // программу скопировали туда, где писать нельзя) — сообщение при
    // запуске. Молча работать без сохранения нельзя.
    widget.dataDirCheck().then(_showDataDirProblem);
    // #104: битый рабочий файл справочника/базы не роняет старт
    // (CatalogStore отступает на заводской слой), но пользователь обязан
    // увидеть понятное сообщение, а не молча опустевший список.
    _materials.load().then((_) => _showLoadErrorsIfNeeded());
    _dust.load().then((_) => _showLoadErrorsIfNeeded());
    _settings.load();
    // #80: одноразовая миграция типоразмеров → карточки и удаление
    // истории — ДО первой загрузки базы.
    appDataDirectory()
        .then((docs) => migrateToCardsOnFirstRun(
              sizesFileLoader: () async =>
                  File('${docs.path}/$kSizesWorkingFile'),
              cardsFileLoader: () async =>
                  File('${docs.path}/$kCardsWorkingFile'),
              // Водящая β: первая вкладка нужной формы (решение заказчика).
              modeIndexForShape: (shape) =>
                  kModes.indexWhere((m) => m.shape == shape),
            ))
        .then((_) => _cards.load())
        .then((_) => _showLoadErrorsIfNeeded());
  }

  /// Сообщение «папка данных недоступна» (#189): диалог, а не снекбар —
  /// без записи теряется всё, что пользователь сделает дальше.
  void _showDataDirProblem(String? problem) {
    // Асинхронный колбэк — не внутри build, диалог можно открыть сразу.
    if (problem == null || !mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Данные не будут сохраняться'),
        content: SingleChildScrollView(child: Text(problem)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Понятно'),
          ),
        ],
      ),
    );
  }

  /// Сводные сообщения о рабочих файлах справочников (#104 — чтение,
  /// #112 — запись): два разных текста, поля не перегружаются.
  void _showLoadErrorsIfNeeded() {
    final failed = <String>[
      if (_materials.loadError != null) 'материалов',
      if (_dust.loadError != null) 'пыли',
      if (_cards.loadError != null) 'базы карточек',
    ];
    final notSaved = <String>[
      if (_materials.saveError != null) 'материалов',
      if (_dust.saveError != null) 'пыли',
      if (_cards.saveError != null) 'базы карточек',
    ];
    if (failed.isEmpty && notSaved.isEmpty) return;
    final text = [
      if (failed.isNotEmpty)
        'Рабочий файл справочника ${failed.join(', ')} '
            'повреждён и не читается. Показаны заводские данные; файл на '
            'устройстве сохранён и не перезаписан.',
      if (notSaved.isNotEmpty)
        'Справочник ${notSaved.join(', ')} прочитан, но обновить рабочий '
            'файл не удалось (закончилось место?). Данные актуальны; '
            'изменения будут сохранены при следующей успешной записи.',
    ].join('\n');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 6),
      ));
    });
  }

  /// Ключ базы — для перезагрузки при открытии вкладки (#13).
  final GlobalKey<BaseScreenState> _baseKey = GlobalKey<BaseScreenState>();

  /// Ключ единого экрана расчёта (#88): открытие карточки из «Базы»
  /// и заголовок AppBar (название выбранной формы).
  final GlobalKey<CalcScreenState> _calcKey = GlobalKey<CalcScreenState>();

  /// Открытие карточки из «Базы» (#80): числовые условия уходят
  /// в шину (подхватят все формы), локальные поля режима и константа C
  /// на момент сохранения — через CalcScreen.openFromCard; нечисловые
  /// условия (материал, режим, пыль, среда) — в шину явно.
  /// Форма определяется карточкой (#63); карточка неизвестной этой
  /// версии формы не открывается (в «Базе» помечена недоступной).
  void _openFromBase(ProductCard card) {
    final shape = card.shapeEnum;
    if (shape == null) return;
    final modeIndex = kModes.indexWhere((m) => m.shape == shape);
    if (modeIndex < 0) return;
    publishCardToBus(_bus, card, this);
    _calcKey.currentState
        ?.openFromCard(modeIndex, cardValuesForOpen(card), card.name);
    setState(() => _index = 0);
  }

  void _onTabSelected(int i) {
    setState(() => _index = i);
    if (i == 1) {
      // Вкладка «База»: перечитать список (#13).
      _baseKey.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      CalcScreen(
        key: _calcKey,
        modes: kModes,
        bus: _bus,
        velocityCeiling: () => _settings.velocityCeiling,
        cards: _cards,
        sizePhotos: _sizePhotos,
        materials: _materials,
        dust: _dust,
        onShapeChanged: (_) => setState(() {}),
      ),
      BaseScreen(
          key: _baseKey,
          cards: _cards,
          photos: _sizePhotos,
          backups: _backups,
          onOpen: _openFromBase),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(_index == 0
            ? kModes[_calcKey.currentState?.selectedIndex ?? 0].title
            : 'База'),
        actions: [
          IconButton(
            icon: const Icon(Icons.menu_book_outlined),
            tooltip: 'Справочник материалов',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    MaterialsScreen(catalog: _materials, backups: _backups),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.blur_on),
            tooltip: 'Справочник пыли',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => DustScreen(catalog: _dust, backups: _backups),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Настройки',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsScreen(
                  settings: _settings,
                  backups: _backups,
                  stores: [_cards, _materials, _dust],
                  photos: _sizePhotos,
                ),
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
              icon: Icon(Icons.calculate_outlined), label: 'Расчёт'),
          NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined), label: 'База'),
        ],
      ),
    );
  }
}
