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

import 'package:filter_calculator/data/product_card.dart';
import 'package:filter_calculator/main.dart';
import 'package:filter_calculator/theme.dart';
import 'package:filter_calculator/ui/calc_screen.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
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

/// Снимок «изделия» для карточки: градиент 640×480.
List<int> _jpeg() {
  final im = img.Image(width: 640, height: 480);
  for (var y = 0; y < 480; y++) {
    for (var x = 0; x < 640; x++) {
      im.setPixelRgb(x, y, 60 + x * 120 ~/ 640, 90 + y * 100 ~/ 480, 140);
    }
  }
  return img.encodeJpg(im);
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
  // Чтение файлов фото и декодирование — в реальной зоне.
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)));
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

    // «База»: по карточке на форму, у первой — фото и комментарий.
    final calc =
        tester.widget<CalcScreen>(find.byType(CalcScreen, skipOffstage: false));
    final photo = File('${docs.path}/photo.jpg')..writeAsBytesSync(_jpeg());
    final photoName =
        (await tester.runAsync(() => calc.sizePhotos!.add(photo.path)))!;
    for (final (i, name, comment) in [
      (0, 'ФЦ-600 / завод «Север»', 'Линия порошковой окраски, цех 2'),
      (1, 'ФК-1000', null),
      (2, 'ФО-660 овальный для бункера аспирации', null),
    ]) {
      final mode = kModes[i];
      await tester.runAsync(() => calc.cards!.add(ProductCard(
            name: name,
            modeIndex: i,
            shape: mode.shape.name,
            values: {
              for (final f in mode.fields)
                if (f.key != 'pleatCount') f.key: f.defaultValue,
            },
            dustType: 'Порошковая окраска',
            comment: comment,
            photos: i == 0 ? [photoName] : const [],
            createdAt: DateTime(2026, 10, 1 + i, 9, 30),
          )));
    }
    tester.view.physicalSize = const Size(1920, 1000);
    await settle(tester);
    await tester.tap(find.descendant(
        of: find.byType(NavigationRail), matching: find.text('База')));
    await settle(tester);
    await tester.tap(find.text('ФЦ-600 / завод «Север»'));
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);
    await _shot(tester, 'base_1920');
    tester.view.physicalSize = const Size(1280, 800);
    await settle(tester);
    await _shot(tester, 'base_1280');
    await tester.tap(find.descendant(
        of: find.byType(NavigationRail), matching: find.text('Расчёт')));
    await settle(tester);

    tester.view.physicalSize = const Size(1279, 800);
    await settle(tester);
    await _shot(tester, 'calc_cylinder_1279_phone');

    await tester.pumpWidget(const SizedBox());
    await settle0(tester);
  });
}
