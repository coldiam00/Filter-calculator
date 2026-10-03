import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:filter_calculator/data/card_exchange.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/data/settings_store.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:filter_calculator/share/file_delivery.dart';
import 'package:filter_calculator/ui/about_screen.dart';
import 'package:filter_calculator/ui/base_screen.dart';
import 'package:filter_calculator/ui/dust_screen.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/materials_screen.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:filter_calculator/ui/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

/// «Сохранить как…» вместо «Поделиться» на Windows (#189, разделы D и E).
///
/// Платформа внедряется (TargetPlatformVariant → defaultTargetPlatform),
/// ОС хоста роли не играет. Каждый экран — производственным путём: тап по
/// пункту меню/кнопке на настоящем экране; диалог «Сохранить как» —
/// подменённый FilePicker.platform, шаринг — перехват канала share_plus,
/// буфер обмена — перехват канала платформы.
///
/// Дефектные (красные на main: там на Windows уходило в «Поделиться»):
/// группа «Windows». Охранные: группа «Android» (как до #189) и проверка
/// исходников «share_plus только в помощнике».
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  const imagePicker = MethodChannel('plugins.flutter.io/image_picker');
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  late Directory tmp; // всё временное теста
  late Directory tempDir; // getTemporaryDirectory() приложения
  late Directory outDir; // куда «пользователь» сохраняет
  late List<MethodCall> shareCalls;
  late List<String> clipboard;
  late _SavePicker picker;

  T messenger<T>(T Function(TestDefaultBinaryMessenger m) f) =>
      f(TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tmp = Directory.systemTemp.createTempSync('deliver189_');
    tempDir = Directory('${tmp.path}/temp')..createSync();
    outDir = Directory('${tmp.path}/out')..createSync();
    shareCalls = [];
    clipboard = [];
    picker = _SavePicker((name) => '${outDir.path}/$name');
    FilePicker.platform = picker;
    messenger((m) => m.setMockMethodCallHandler(shareChannel, (call) async {
          shareCalls.add(call);
          return 'dev.fluttercommunity.plus/share/unavailable';
        }));
    messenger((m) => m.setMockMethodCallHandler(pathProvider, (call) async {
          if (call.method == 'getTemporaryDirectory') return tempDir.path;
          return tmp.path;
        }));
    messenger((m) =>
        m.setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard.add((call.arguments as Map)['text'] as String);
          }
          return null;
        }));
  });

  tearDown(() {
    for (final c in [shareChannel, pathProvider, imagePicker]) {
      messenger((m) => m.setMockMethodCallHandler(c, null));
    }
    messenger((m) => m.setMockMethodCallHandler(SystemChannels.platform, null));
    FilePicker.platform = _SavePicker((_) => null);
    tmp.deleteSync(recursive: true);
  });

  void setViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// Чередование реальной зоны (dart:io/compute в UI-колбэках) и pump.
  Future<void> pumpReal(WidgetTester tester, [int times = 12]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  Future<CatalogStore<FilterMaterial>> materialStore() async {
    final s = CatalogStore<FilterMaterial>(
      factoryLoader: () async =>
          File('assets/materials_factory.json').readAsStringSync(),
      workingFileLoader: () async => File('${tmp.path}/materials.json'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
    await s.load();
    await s.add(FilterMaterial(
        name: 'Свой материал', group: '—', density: 200, t: 0.5, perm: 100));
    return s;
  }

  Future<CatalogStore<DustType>> dustStore() async {
    final s = CatalogStore<DustType>(
      factoryLoader: () async =>
          File('assets/dust_factory.json').readAsStringSync(),
      workingFileLoader: () async => File('${tmp.path}/dust.json'),
      fromJson: DustType.fromJson,
      toJson: (d) => d.toJson(),
      nameOf: (d) => d.name,
    );
    await s.load();
    await s.add(DustType(name: 'Своя пыль', character: 'Мелкая', vNorm: 0.9));
    return s;
  }

  Future<CatalogStore<ProductCard>> cardStore(
      [List<ProductCard> cards = const []]) async {
    final s = CatalogStore<ProductCard>(
      factoryLoader: () async => '{"version":1,"sizes":[]}',
      workingFileLoader: () async => File('${tmp.path}/cards.json'),
      fromJson: ProductCard.fromJson,
      toJson: (c) => c.toJson(),
      nameOf: (c) => c.name,
      factoryItemsKey: 'sizes',
    );
    await s.load();
    for (final c in cards) {
      await s.add(c);
    }
    return s;
  }

  SizePhotoStore photoStore() {
    final d = Directory('${tmp.path}/size_photos')..createSync();
    return SizePhotoStore(dirLoader: () async => d);
  }

  Future<void> tapMenu(WidgetTester tester, String item,
      {Finder? menu}) async {
    await tester.tap(menu ?? find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item).last);
    await tester.pump();
  }

  /// Сохранённый файл — по пути, который отдал подменный диалог: этот путь
  /// код пишет и показывает в «Сохранено: …» ([ext] — если его стёрли в
  /// диалоге, код дописывает сам). Листинг папки только подтверждает, что
  /// файл ровно один: путь из листинга с путём из диалога не сравнивается —
  /// на Windows листинг склеивает имя через «\», а диалог отдал «/».
  File singleSaved({String? ext}) {
    final files = outDir.listSync().whereType<File>().toList();
    expect(files, hasLength(1), reason: 'ровно один сохранённый файл');
    final answered = picker.answers.single!;
    final saved = File(ext == null ? answered : '$answered.$ext');
    expect(saved.existsSync(), isTrue, reason: 'файл — там, где выбрали');
    return saved;
  }

  void expectNoShareNoTemp() {
    expect(shareCalls, isEmpty, reason: 'на Windows — не «Поделиться»');
    expect(tempDir.listSync(), isEmpty,
        reason: 'временные файлы на Windows не копятся');
  }

  Future<void> pumpMode(WidgetTester tester,
      {CatalogStore<ProductCard>? cards, String? cardName}) async {
    setViewport(tester);
    final store = cards ?? (await tester.runAsync(cardStore))!;
    final card = cardName == null ? null : store.find(cardName);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ModeScreen(
          mode: kModes.first,
          bus: ParamBus(),
          cards: store,
          sizePhotos: photoStore(),
          initialCardName: cardName,
          initialValues: card == null
              ? null
              : {...card.values, 'dpAllowed': card.dpAllowed},
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  test('выбор по платформе: Windows — сохранить, остальное — поделиться',
      () {
    for (final p in TargetPlatform.values) {
      expect(fileDeliveryModeFor(p),
          p == TargetPlatform.windows
              ? FileDeliveryMode.save
              : FileDeliveryMode.share,
          reason: p.name);
    }
  });

  test('share_plus и saveFile — только в помощнике выдачи (все места идут '
      'через него)', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final name = f.path.replaceAll(r'\', '/');
      if (name.endsWith('lib/share/file_delivery.dart')) continue;
      final src = f.readAsStringSync();
      if (src.contains('share_plus') ||
          src.contains('Share.') ||
          src.contains('saveFile(') ||
          src.contains('getTemporaryDirectory')) {
        offenders.add(name);
      }
    }
    expect(offenders, isEmpty);
  });

  group('Windows', () {
    testWidgets('справочник пыли, JSON: «Сохранить как», расширение '
        'дописано, «Сохранено: <путь>»', (tester) async {
      // «Пользователь» стёр расширение в диалоге.
      picker = _SavePicker((name) => '${outDir.path}/пыль');
      FilePicker.platform = picker;
      final store = (await tester.runAsync(dustStore))!;
      setViewport(tester);
      await tester.pumpWidget(MaterialApp(home: DustScreen(catalog: store)));
      await tester.pumpAndSettle();
      await tapMenu(tester, 'Экспорт JSON');
      await pumpReal(tester);

      expect(picker.fileNames.single, matches(RegExp(r'^пыль_ПК_\d{4}-\d\d-\d\d_\d\d-\d\d\.json$')));
      expect(picker.extensions.single, ['json']);
      final saved = singleSaved(ext: 'json');
      expect(saved.path, '${outDir.path}/пыль.json');
      expect(saved.readAsStringSync(), store.exportJsonForShare());
      expect(find.text('Сохранено: ${saved.path}'), findsOneWidget);
      expectNoShareNoTemp();
    }, variant: windows);

    testWidgets('справочник материалов, Excel: файл .xlsx и примечание '
        '«только ваши записи» одним сообщением', (tester) async {
      final store = (await tester.runAsync(materialStore))!;
      setViewport(tester);
      await tester
          .pumpWidget(MaterialApp(home: MaterialsScreen(catalog: store)));
      await tester.pumpAndSettle();
      await tapMenu(tester, 'Экспорт Excel (.xlsx)');
      await pumpReal(tester);

      expect(picker.fileNames.single,
          matches(RegExp(r'^материалы_ПК_\d{4}-\d\d-\d\d_\d\d-\d\d\.xlsx$')));
      final saved = singleSaved();
      expect(saved.readAsBytesSync().take(2), [0x50, 0x4B]); // ZIP/XLSX
      expect(find.textContaining('Сохранено: ${saved.path}'), findsOneWidget);
      expect(find.textContaining('Выгружены только ваши записи'),
          findsOneWidget);
      expectNoShareNoTemp();
    }, variant: windows);

    testWidgets('справочник материалов, JSON', (tester) async {
      final store = (await tester.runAsync(materialStore))!;
      setViewport(tester);
      await tester
          .pumpWidget(MaterialApp(home: MaterialsScreen(catalog: store)));
      await tester.pumpAndSettle();
      await tapMenu(tester, 'Экспорт JSON');
      await pumpReal(tester);
      final saved = singleSaved();
      expect(saved.path, endsWith('.json'));
      expect(saved.readAsStringSync(), store.exportJsonForShare());
      expectNoShareNoTemp();
    }, variant: windows);

    testWidgets('справочник пыли, Excel', (tester) async {
      final store = (await tester.runAsync(dustStore))!;
      setViewport(tester);
      await tester.pumpWidget(MaterialApp(home: DustScreen(catalog: store)));
      await tester.pumpAndSettle();
      await tapMenu(tester, 'Экспорт Excel (.xlsx)');
      await pumpReal(tester);
      expect(picker.fileNames.single, matches(RegExp(r'^пыль_ПК_\d{4}-\d\d-\d\d_\d\d-\d\d\.xlsx$')));
      singleSaved();
      expectNoShareNoTemp();
    }, variant: windows);

    testWidgets('параметры производства, Excel', (tester) async {
      final settings =
          AppSettings(fileLoader: () async => File('${tmp.path}/s.json'));
      await tester.runAsync(settings.load);
      setViewport(tester);
      await tester
          .pumpWidget(MaterialApp(home: SettingsScreen(settings: settings)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Экспорт Excel (.xlsx)'));
      await pumpReal(tester);
      expect(picker.fileNames.single,
          matches(RegExp(r'^параметры_ПК_\d{4}-\d\d-\d\d_\d\d-\d\d\.xlsx$')));
      singleSaved();
      expect(find.textContaining('Сохранено:'), findsOneWidget);
      expectNoShareNoTemp();
    }, variant: windows);

    testWidgets('база карточек: .fcards сохраняется и читается обратно',
        (tester) async {
      final cards = (await tester.runAsync(() => cardStore([
            ProductCard(
                name: 'ФВ-450', modeIndex: 0, values: const {'height': 600})
          ])))!;
      setViewport(tester);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: BaseScreen(
                  cards: cards, photos: photoStore(), onOpen: (_) {}))));
      await tester.pumpAndSettle();
      await tapMenu(tester, 'Экспорт базы (файл .fcards)',
          menu: find.byTooltip('Обмен карточками файлом'));
      await pumpReal(tester, 20); // compute: сборка архива
      expect(picker.fileNames.single, matches(RegExp(r'^база_ПК_\d{4}-\d\d-\d\d_\d\d-\d\d\.fcards$')));
      final saved = singleSaved();
      final bundle = parseExchangeArchive(saved.readAsBytesSync());
      expect(bundle.cards.single.name, 'ФВ-450');
      expectNoShareNoTemp();
    }, variant: windows);

    testWidgets('отчёт PDF: «Сохранить как»', (tester) async {
      await pumpMode(tester);
      await tester.tap(find.text('Экспорт'));
      await tester.pumpAndSettle();
      expect(find.text('Сохранить как…'), findsOneWidget);
      await tester.tap(find.text('PDF-отчёт'));
      await tester.pumpAndSettle();
      await pumpReal(tester, 20); // buildPdf
      expect(picker.fileNames.single,
          matches(RegExp(r'^filter_calc_\d+\.pdf$')));
      final saved = singleSaved();
      expect(utf8.decode(saved.readAsBytesSync().take(4).toList()), '%PDF');
      expect(find.text('Сохранено: ${saved.path}'), findsOneWidget);
      expectNoShareNoTemp();
    }, variant: windows);

    testWidgets('отчёт, текстовая сводка: в буфер обмена (выбор PR — не '
        '.txt-файл)', (tester) async {
      await pumpMode(tester);
      await tester.tap(find.text('Экспорт'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Текстовая сводка'));
      await tester.pumpAndSettle();
      await pumpReal(tester, 4);
      expect(clipboard.single, contains('РЕЗУЛЬТАТ:'));
      expect(picker.fileNames, isEmpty, reason: 'без диалога сохранения');
      expect(find.text('Текстовая сводка скопирована в буфер обмена'),
          findsOneWidget);
      expectNoShareNoTemp();
      expect(outDir.listSync(), isEmpty);
    }, variant: windows);

    testWidgets('карточка .fcards с экрана расчёта', (tester) async {
      final store = (await tester.runAsync(() => cardStore([
            ProductCard(
                name: 'ФВ-450', modeIndex: 0, values: const {'height': 600})
          ])))!;
      await pumpMode(tester, cards: store, cardName: 'ФВ-450');
      await tester.tap(find.text('Карточка').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Сохранить карточку (файл .fcards)'));
      await pumpReal(tester, 20);
      expect(picker.fileNames.single, matches(RegExp(r'^карточка_ПК_\d{4}-\d\d-\d\d_\d\d-\d\d\.fcards$')));
      final saved = singleSaved();
      expect(parseExchangeArchive(saved.readAsBytesSync()).cards.single.name,
          'ФВ-450');
      expectNoShareNoTemp();
    }, variant: windows);

    testWidgets('«О калькуляторе»: ссылка — в буфер обмена с сообщением',
        (tester) async {
      setViewport(tester);
      await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: AboutScreen())));
      await tester.pumpAndSettle();
      expect(find.text('Поделиться программой'), findsNothing);
      await tester.tap(find.text('Скопировать ссылку на программу'));
      await tester.pumpAndSettle();
      expect(clipboard.single, '$kAppStoreName: $kRuStoreAppUrl');
      expect(find.text('Ссылка на программу скопирована в буфер обмена'),
          findsOneWidget);
      expect(shareCalls, isEmpty);
    }, variant: windows);

    testWidgets('отмена «Сохранить как» — ничего: ни файла, ни сообщения, '
        'ни ошибки', (tester) async {
      picker = _SavePicker((_) => null);
      FilePicker.platform = picker;
      final store = (await tester.runAsync(materialStore))!;
      setViewport(tester);
      await tester
          .pumpWidget(MaterialApp(home: MaterialsScreen(catalog: store)));
      await tester.pumpAndSettle();
      await tapMenu(tester, 'Экспорт Excel (.xlsx)');
      await pumpReal(tester);
      expect(picker.fileNames, hasLength(1), reason: 'диалог был показан');
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsNothing);
      expect(outDir.listSync(), isEmpty);
      expectNoShareNoTemp();
    }, variant: windows);

    testWidgets('фото карточки: без «Камеры», сразу выбор файлов; дальше '
        'та же обработка', (tester) async {
      final src = File('${tmp.path}/photo.png')
        ..writeAsBytesSync(img.encodePng(img.Image(width: 40, height: 30)));
      final pickerCalls = <String>[];
      messenger((m) => m.setMockMethodCallHandler(imagePicker, (call) async {
            pickerCalls.add(call.method);
            return call.method == 'pickMultiImage' ? [src.path] : null;
          }));
      await pumpMode(tester);
      await tester.tap(find.text('Загрузить фото'));
      await tester.pump();
      expect(find.text('Снять на камеру'), findsNothing);
      await pumpReal(tester, 20); // пережатие в изоляте
      expect(pickerCalls, ['pickMultiImage']);
      final stored = Directory('${tmp.path}/size_photos').listSync();
      expect(stored, hasLength(1), reason: 'снимок пережат в хранилище');
      expect(stored.single.path, endsWith('.jpg'));
    }, variant: windows);
  });

  group('Android — как до #189 (охранные)', () {
    testWidgets('JSON пыли — в «Поделиться» текстом, диалога сохранения нет',
        (tester) async {
      final store = (await tester.runAsync(dustStore))!;
      setViewport(tester);
      await tester.pumpWidget(MaterialApp(home: DustScreen(catalog: store)));
      await tester.pumpAndSettle();
      await tapMenu(tester, 'Экспорт JSON');
      await pumpReal(tester);
      expect(shareCalls.single.method, 'share');
      expect((shareCalls.single.arguments as Map)['text'],
          store.exportJsonForShare());
      expect(picker.fileNames, isEmpty);
    }, variant: android);

    testWidgets('Excel материалов — временный файл и «Поделиться» файлом, '
        'примечание как раньше', (tester) async {
      final store = (await tester.runAsync(materialStore))!;
      setViewport(tester);
      await tester
          .pumpWidget(MaterialApp(home: MaterialsScreen(catalog: store)));
      await tester.pumpAndSettle();
      await tapMenu(tester, 'Экспорт Excel (.xlsx)');
      await pumpReal(tester);
      expect(shareCalls.single.method, 'shareFiles');
      final paths = ((shareCalls.single.arguments as Map)['paths'] as List)
          .cast<String>();
      expect(paths.single, startsWith(tempDir.path));
      expect(paths.single, matches(RegExp(r'материалы_Телефон_\d{4}-\d\d-\d\d_\d\d-\d\d\.xlsx$')));
      expect((shareCalls.single.arguments as Map)['text'],
          'Справочник материалов (Excel)');
      expect(picker.fileNames, isEmpty);
      expect(find.text('Выгружены только ваши записи — примеры не выгружаются'),
          findsOneWidget);
    }, variant: android);

    testWidgets('«О калькуляторе» — «Поделиться программой», буфер не '
        'трогается', (tester) async {
      setViewport(tester);
      await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: AboutScreen())));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Поделиться программой'));
      await tester.pumpAndSettle();
      expect(shareCalls.single.method, 'share');
      expect(clipboard, isEmpty);
    }, variant: android);

    testWidgets('фото карточки — выбор «Камера / Галерея» остаётся',
        (tester) async {
      await pumpMode(tester);
      await tester.tap(find.text('Загрузить фото'));
      await tester.pumpAndSettle();
      expect(find.text('Снять на камеру'), findsOneWidget);
      expect(find.text('Выбрать из галереи'), findsOneWidget);
    }, variant: android);
  });
}

/// Подменённый диалог «Сохранить как»: [answer] получает предложенное имя
/// и возвращает выбранный путь (null — отмена).
class _SavePicker extends FilePicker {
  final String? Function(String? fileName) answer;
  final fileNames = <String?>[];
  final extensions = <List<String>?>[];

  /// Что диалог вернул (выбранный путь или null — отмена).
  final answers = <String?>[];

  _SavePicker(this.answer);

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    fileNames.add(fileName);
    extensions.add(allowedExtensions);
    final path = answer(fileName);
    answers.add(path);
    return path;
  }
}
