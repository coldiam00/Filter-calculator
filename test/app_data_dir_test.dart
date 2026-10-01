import 'dart:io';

import 'package:filter_calculator/data/app_data_dir.dart';
import 'package:filter_calculator/data/card_catalog.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/dust_catalog.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/material_catalog.dart';
import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/data/settings_store.dart';
import 'package:filter_calculator/data/size_photo_store.dart';
import 'package:filter_calculator/main.dart';
import 'package:filter_calculator/ui/calc_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Папка данных (#189).
///
/// Охранные (зелёные и до, и после #189; проба «снял защиту → покраснел»
/// описана в PR): на Android папка — getApplicationDocumentsDirectory(),
/// РОВНО как раньше, для всех производственных хранилищ; прямых вызовов
/// getApplicationDocumentsDirectory() в lib/ вне app_data_dir.dart нет.
///
/// Дефектные (красные на main — функции папки данных там нет, данные
/// Windows ушли бы в «Документы»): Windows — `<папка .exe>\base`;
/// недоступная для записи base — понятное сообщение при запуске.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late Directory docs;

  setUp(() {
    docs = Directory.systemTemp.createTempSync('datadir189_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') return docs.path;
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null);
    debugDefaultTargetPlatformOverride = null;
    if (docs.existsSync()) docs.deleteSync(recursive: true);
  });

  group('Android — без изменений (охранные)', () {
    test('appDataDirectory = getApplicationDocumentsDirectory()', () async {
      expect((await appDataDirectory(platform: TargetPlatform.android)).path,
          docs.path);
      // Платформа по умолчанию в тестах — android, путь .exe не участвует.
      expect(
          (await appDataDirectory(
                  resolvedExecutable: r'C:\Program Files\x\app.exe'))
              .path,
          docs.path);
    });

    test('все производственные хранилища пишут в документы приложения, '
        'с прежними именами файлов', () async {
      final materials = createMaterialCatalog();
      await materials.load();
      await materials.add(FilterMaterial(
          name: 'Свой 189', group: '—', density: 200, t: 0.5, perm: 100));

      final dust = createDustCatalog();
      await dust.load();
      await dust.add(DustType(name: 'Пыль 189', character: 'Мелкая', vNorm: 1));

      final cards = createCardCatalog();
      await cards.load();
      await cards.add(ProductCard(
          name: 'Карточка 189', modeIndex: 0, values: const {'height': 600}));

      final settings = AppSettings.production();
      await settings.load();
      await settings.setVelocityCeiling(1.1);

      final photos = SizePhotoStore.production();
      final photosDir = await photos.dir();

      expect(File('${docs.path}/materials.json').existsSync(), isTrue);
      expect(File('${docs.path}/dust.json').existsSync(), isTrue);
      expect(File('${docs.path}/cards.json').existsSync(), isTrue);
      expect(File('${docs.path}/settings.json').existsSync(), isTrue);
      expect(photosDir.path, '${docs.path}/size_photos');
      expect(photosDir.existsSync(), isTrue);
    });

    test('проверка папки при запуске на Android не выполняется', () async {
      expect(await checkAppDataDirectory(platform: TargetPlatform.android),
          isNull);
    });

    test('прямых вызовов getApplicationDocumentsDirectory() в lib/ нет — '
        'все места идут через appDataDirectory()', () {
      final offenders = <String>[];
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final name = f.path.replaceAll(r'\', '/');
        if (name.endsWith('lib/data/app_data_dir.dart')) continue;
        if (f.readAsStringSync().contains('getApplicationDocumentsDirectory')) {
          offenders.add(name);
        }
      }
      expect(offenders, isEmpty);
    });
  });

  group('Windows — <папка .exe>\\base', () {
    const exe = r'C:\Users\u\AppData\Local\Programs\Калькулятор фильтров'
        r'\filter_calculator.exe';

    test('путь папки данных', () async {
      final dir = await appDataDirectory(
          platform: TargetPlatform.windows, resolvedExecutable: exe);
      expect(dir.path,
          r'C:\Users\u\AppData\Local\Programs\Калькулятор фильтров\base');
    });

    test('платформа по умолчанию — defaultTargetPlatform', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final dir = await appDataDirectory(resolvedExecutable: exe);
      expect(dir.path, endsWith(r'Калькулятор фильтров\base'));
      expect(dir.path, isNot(docs.path),
          reason: 'на Windows не «Документы» пользователя');
    });

    test('windowsDataDirPath: оба разделителя, exe без папки', () {
      expect(windowsDataDirPath('D:/apps/calc/filter_calculator.exe'),
          r'D:/apps/calc\base');
      expect(windowsDataDirPath('filter_calculator.exe'), r'.\base');
    });

    test('base создаётся и принимает запись — сообщения нет, пробный файл '
        'убран', () async {
      final base = Directory('${docs.path}/app/base');
      expect(await probeDataDirectory(base), isNull);
      expect(base.existsSync(), isTrue);
      expect(base.listSync(), isEmpty);
    });

    test('base не создать — понятное сообщение с путём', () async {
      // Вместо папки программы — файл: base под ним не создаётся ни на
      // одной ОС и ни под каким пользователем (в отличие от прав доступа).
      final blocker = File('${docs.path}/app')..writeAsStringSync('x');
      final base = Directory('${blocker.path}/base');
      final message = await probeDataDirectory(base);
      expect(message, isNotNull);
      expect(message, contains(base.path));
      expect(message, contains('НЕ будут сохраняться'));
    });

    test('checkAppDataDirectory на Windows проверяет именно <exe>\\base',
        () async {
      // Путь папки «программы» проходит через файл: base не создаётся ни
      // на Windows, ни на Linux-хосте CI (там «prog\\base» — просто имя),
      // проверка обязана упасть и назвать путь base рядом с exe.
      final blocker = File('${docs.path}/blocker')..writeAsStringSync('x');
      final message = await checkAppDataDirectory(
          platform: TargetPlatform.windows,
          resolvedExecutable: '${blocker.path}/prog/filter_calculator.exe');
      expect(message, contains('${blocker.path}/prog\\base'));
    });
  });

  group('сообщение при запуске', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      PackageInfo.setMockInitialValues(
        appName: 'Калькулятор фильтров',
        packageName: 'com.profilters.filter_calculator',
        version: '2.5.0',
        buildNumber: '11',
        buildSignature: '',
      );
    });

    /// Дождаться конца загрузки и первых записей (иначе на Windows файл
    /// занят к уборке каталога) — образец legend_screen_test.dart.
    Future<void> waitAppIdle(WidgetTester tester) async {
      final calc = tester
          .widget<CalcScreen>(find.byType(CalcScreen, skipOffstage: false));
      final stores = [calc.materials!, calc.dust!, calc.cards!];
      bool idle() => stores.every((s) => s.isLoaded && !s.isSaving);
      for (var i = 0; i < 300 && !idle(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      expect(idle(), isTrue);
    }

    Future<void> pumpHome(WidgetTester tester, HomeScreen home) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: home));
      await waitAppIdle(tester);
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('папка недоступна — диалог с текстом проверки',
        (tester) async {
      await pumpHome(
          tester,
          HomeScreen(
              dataDirCheck: () async => 'Нет доступа на запись в папку '
                  'данных:\nX:\\prog\\base'));
      expect(find.text('Данные не будут сохраняться'), findsOneWidget);
      expect(find.textContaining(r'X:\prog\base'), findsOneWidget);
      await tester.tap(find.text('Понятно'));
      await tester.pumpAndSettle();
      expect(find.text('Данные не будут сохраняться'), findsNothing);
    });

    testWidgets('папка в порядке (и на Android по умолчанию) — диалога нет',
        (tester) async {
      await pumpHome(tester, const HomeScreen());
      expect(find.text('Данные не будут сохраняться'), findsNothing);
    });
  });
}
