// Скриншоты широкой раскладки (#204) — рендер из теста с настоящими
// шрифтами (Roboto всех начертаний и MaterialIcons из Flutter SDK), без
// эмулятора и сборки под Windows.
//
// Запуск из корня репо:
//   flutter test tool/wide_screenshots.dart
// PNG — в docs/screenshots/issue-204/. Окно — 1920×1000 логических px
// (1920×1080 при 100 % за вычетом панели задач и заголовка окна).
//
// Подписи на схеме рисует CustomPainter стилем без семейства шрифта: во
// flutter_tester это всегда квадратный FlutterTest (флаг --use-test-fonts,
// подменить из теста нельзя). Снимки к PR #204 сняты тестером без этого
// флага — тогда подписи схемы берут системный шрифт хоста (DejaVu Sans);
// обычный `flutter test` рисует их квадратами, остальное — так же.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';
import 'dart:ui' as ui;

import 'package:filter_calculator/main.dart';
import 'package:filter_calculator/theme.dart';
import 'package:filter_calculator/ui/calc_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _outDir = 'docs/screenshots/issue-204';

Future<void> _loadFonts() async {
  final sdk = Platform.environment['FLUTTER_ROOT'];
  final fonts = sdk == null
      ? null
      : Directory('$sdk/bin/cache/artifacts/material_fonts');
  Future<ByteData> bytes(String path) async =>
      ByteData.sublistView(await File(path).readAsBytes());
  final roboto = FontLoader('Roboto');
  if (fonts != null && fonts.existsSync()) {
    for (final w in ['Regular', 'Medium', 'Bold']) {
      roboto.addFont(bytes('${fonts.path}/Roboto-$w.ttf'));
    }
    await (FontLoader('MaterialIcons')
          ..addFont(bytes('${fonts.path}/MaterialIcons-Regular.otf')))
        .load();
  } else {
    roboto
      ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Roboto-Bold.ttf'));
  }
  await roboto.load();
  // Подписи схемы рисует CustomPainter стилем без семейства — в тесте это
  // семейство по умолчанию FlutterTest (квадраты). Для снимка ему отдаём
  // тот же Roboto, как в приложении на Android.
  if (fonts != null && fonts.existsSync()) {
    await (FontLoader('FlutterTest')
          ..addFont(bytes('${fonts.path}/Roboto-Regular.ttf'))
          ..addFont(bytes('${fonts.path}/Roboto-Medium.ttf'))
          ..addFont(bytes('${fonts.path}/Roboto-Bold.ttf')))
        .load();
  }
}

Future<void> _shot(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('shot')));
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    Directory(_outDir).createSync(recursive: true);
    File('$_outDir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

/// Дождаться простоя хранилищ (загрузка и записи идут в реальной зоне) и
/// отрисовать кадры анимаций — без pumpAndSettle: записи прошлого теста
/// держат кадры (образец — app_data_dir_test.dart).
Future<void> settle(WidgetTester tester) async {
  final calc =
      tester.widget<CalcScreen>(find.byType(CalcScreen, skipOffstage: false));
  final stores = [calc.materials!, calc.dust!, calc.cards!];
  bool idle() => stores.every((s) => s.isLoaded && !s.isSaving);
  for (var i = 0; i < 300 && !idle(); i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Выбрать [item] в списке, который сейчас показывает [shown].
Future<void> pick(WidgetTester tester, String shown, String item) async {
  await tester.tap(find.text(shown).first);
  await settle(tester);
  await tester.tap(find.text(item).last);
  await settle(tester);
}

/// Пара секунд реальной зоны — доделать записи до уборки папки.
Future<void> settle0(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late Directory docs;

  setUpAll(_loadFonts);

  setUp(() {
    docs = Directory.systemTemp.createTempSync('wide204_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') return docs.path;
      return null;
    });
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Калькулятор фильтров',
      packageName: 'com.profilters.filter_calculator',
      version: '2.5.0',
      buildNumber: '11',
      buildSignature: '',
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null);
    if (docs.existsSync()) docs.deleteSync(recursive: true);
  });

  Future<void> pumpApp(WidgetTester tester, Brightness brightness) =>
      tester.pumpWidget(RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(brightness),
          home: HomeScreen(dataDirCheck: () async => null),
        ),
      ));

  // Один тест на все снимки: одно приложение — переключаются форма, размер
  // окна и тема (HomeScreen сохраняет состояние). Отдельные тесты с
  // настоящими хранилищами мешали бы друг другу незавершённой записью.
  testWidgets('снимки широкой раскладки', (tester) async {
    tester.view.physicalSize = const Size(1920, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpApp(tester, Brightness.light);
    await settle(tester);
    // Материал и пыль — как в макете (М704, порошковая окраска): теми же
    // списками, что у пользователя; через шину их получат все формы.
    await pick(tester, 'Выбрать из справочника', 'М704');
    await pick(tester, 'Выбрать из справочника', 'Порошковая окраска');

    for (final (shape, name) in [
      ('Цилиндр', 'cylinder'),
      ('Конус', 'cone'),
      ('Овал', 'oval'),
    ]) {
      await tester.tap(find.text(shape).first);
      await settle(tester);
      await _shot(tester, 'calc_${name}_1920');
    }

    await pumpApp(tester, Brightness.dark);
    await settle(tester);
    await _shot(tester, 'calc_oval_1920_dark');
    await pumpApp(tester, Brightness.light);

    for (final (size, name) in [
      (const Size(1536, 864), '1536'),
      (const Size(1280, 800), '1280'),
    ]) {
      tester.view.physicalSize = size;
      await tester.tap(find.text('Цилиндр').first);
      await settle(tester);
      await _shot(tester, 'calc_cylinder_$name');
    }

    tester.view.physicalSize = const Size(1279, 800);
    await settle(tester);
    await _shot(tester, 'calc_cylinder_1279_phone');

    await tester.pumpWidget(const SizedBox());
    await settle0(tester);
  });
}
