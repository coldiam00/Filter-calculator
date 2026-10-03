// #193, раздел C: откуда и когда файл.
//
// - manifest.json файла .fcards несёт устройство и время выгрузки
//   необязательными ключами; kExchangeFormatVersion не поднят;
// - устройство — «ПК» на Windows, «Телефон» на Android, переименовывается
//   в «Настройках» и переживает перезапуск;
// - диалог импорта показывает «Файл с „ПК“, выгружен 02.10.2026 14:30»;
// - старый файл без этих сведений импортируется как раньше.
//
// Дефектные (красные на main): устройство в manifest.json, строка
// источника в диалоге импорта, имя устройства в настройках. Охранный:
// старый файл без сведений.
//
// Платформа — TargetPlatformVariant (defaultTargetPlatform), ОС хоста роли
// не играет; сохранённый файл ищется по пути, который отдал подменный
// диалог, — тест зелёный и на Windows-хосте.
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:filter_calculator/data/card_exchange.dart';
import 'package:filter_calculator/data/device_name.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/data/settings_store.dart';
import 'package:filter_calculator/share/export_file_name.dart';
import 'package:filter_calculator/ui/base_screen.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:filter_calculator/ui/settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backup_harness.dart';

void main() {
  late DataDirHarness h;
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    h = DataDirHarness('source193_');
    setCustomDeviceName(null);
  });
  tearDown(() {
    FilePicker.platform = CancelPicker();
    setCustomDeviceName(null);
    h.dispose();
  });

  Map<String, dynamic> manifestOf(List<int> bytes) {
    final a = ZipDecoder().decodeBytes(bytes);
    return jsonDecode(
            utf8.decode(a.findFile('manifest.json')!.content as List<int>))
        as Map<String, dynamic>;
  }

  group('manifest.json', () {
    test('устройство и время выгрузки — необязательными ключами, версия '
        'обмена прежняя', () {
      final at = DateTime(2026, 10, 2, 14, 30);
      final m = manifestOf(buildExchangeArchive(
          [testCard('A').toJson()], const [],
          source: ExchangeSource(device: 'ПК', exportedAt: at)));
      expect(m['device'], 'ПК');
      expect(m['exportedAt'], at.toIso8601String());
      expect(m['exchangeVersion'], 1);
      expect(kExchangeFormatVersion, 1);
      final b = parseExchangeArchive(buildExchangeArchive(
          [testCard('A').toJson()], const [],
          source: ExchangeSource(device: 'ПК', exportedAt: at)));
      expect(b.source.device, 'ПК');
      expect(b.source.exportedAt, at);
    });

    test('старый файл без сведений читается, источник пуст (охранный)', () {
      final archive = Archive()
        ..addFile(ArchiveFile.string(
            'manifest.json', '{"exchangeVersion":1,"cardCount":1}'))
        ..addFile(ArchiveFile.string(
            'cards.json', jsonEncode({'items': [testCard('A').toJson()]})));
      final b = parseExchangeArchive(
          Uint8List.fromList(ZipEncoder().encode(archive)!));
      expect(b.cards.single.name, 'A');
      expect(b.source.isEmpty, isTrue);
    });

    test('нечитаемые сведения — как отсутствующие, файл не отбивается', () {
      final archive = Archive()
        ..addFile(ArchiveFile.string('manifest.json',
            '{"exchangeVersion":1,"device":42,"exportedAt":"когда-то"}'))
        ..addFile(ArchiveFile.string(
            'cards.json', jsonEncode({'items': [testCard('A').toJson()]})));
      final b = parseExchangeArchive(
          Uint8List.fromList(ZipEncoder().encode(archive)!));
      expect(b.source.isEmpty, isTrue);
    });
  });

  group('имя устройства', () {
    test('по умолчанию: Windows — «ПК», Android — «Телефон»', () {
      expect(defaultDeviceName(TargetPlatform.windows), 'ПК');
      expect(defaultDeviceName(TargetPlatform.android), 'Телефон');
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(currentDeviceName, 'Телефон');
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(currentDeviceName, 'ПК');
      debugDefaultTargetPlatformOverride = null;
    });

    test('недопустимые в имени файла символы заменяются, пустое — по '
        'умолчанию', () {
      expect(normalizeDeviceName('  Ноутбук   цеха '), 'Ноутбук цеха');
      expect(normalizeDeviceName(r'ПК\2/3:*?"<>|'), 'ПК-2-3-------');
      expect(normalizeDeviceName('   '), isNull);
      expect(normalizeDeviceName(null), isNull);
    });

    test('имя из настроек переживает перезапуск; пустое возвращает '
        'умолчание и убирает ключ', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final f = h.file('settings.json');
      final s = AppSettings(fileLoader: () async => f);
      await s.load();
      expect(s.deviceName, 'ПК');
      await s.setDeviceName('Ноутбук цеха');
      expect(currentDeviceName, 'Ноутбук цеха');
      expect(jsonDecode(f.readAsStringSync())['deviceName'], 'Ноутбук цеха');

      setCustomDeviceName(null);
      final again = AppSettings(fileLoader: () async => f);
      await again.load();
      expect(again.deviceName, 'Ноутбук цеха');
      expect(currentDeviceName, 'Ноутбук цеха');
      expect(again.velocityCeiling, s.velocityCeiling);

      await again.setDeviceName('');
      expect(again.deviceName, 'ПК');
      expect((jsonDecode(f.readAsStringSync()) as Map).containsKey('deviceName'),
          isFalse);
    });

    test('имя файла выгрузки: <что>_<устройство>_<ГГГГ-ММ-ДД_ЧЧ-ММ>.<расш.>',
        () {
      final at = DateTime(2026, 10, 2, 14, 30);
      expect(exportFileName('база', 'fcards', device: 'ПК', at: at),
          'база_ПК_2026-10-02_14-30.fcards');
      expect(exportFileName('материалы', 'xlsx', device: 'Телефон', at: at),
          'материалы_Телефон_2026-10-02_14-30.xlsx');
      expect(exportFileName('пыль', 'json', device: r'Цех\1', at: at),
          'пыль_Цех-1_2026-10-02_14-30.json',
          reason: 'в имени файла нет разделителей пути');
    });

    testWidgets('«Настройки»: поле «Имя устройства» сохраняет имя',
        (tester) async {
      final s = AppSettings(fileLoader: () async => h.file('settings.json'));
      await tester.runAsync(s.load);
      tallViewport(tester);
      await tester.pumpWidget(MaterialApp(home: SettingsScreen(settings: s)));
      await tester.pumpAndSettle();
      expect(find.text('Пусто — «ПК»'), findsOneWidget);
      await tester.enterText(
          find.widgetWithText(TextField, 'Имя устройства'), 'Ноутбук цеха');
      await tester.tap(find.text('Сохранить имя'));
      await pumpUntil(tester,
          () => find.textContaining('Имя устройства: «').evaluate().isNotEmpty);
      expect(s.deviceName, 'Ноутбук цеха');
      expect(find.text('Имя устройства: «Ноутбук цеха»'), findsOneWidget);
    }, variant: windows);
  });

  group('экспорт с экранов (Windows: «Сохранить как»)', () {
    late SaveAsPicker picker;
    late Directory out;

    setUp(() {
      out = Directory('${h.dir.path}/out')..createSync();
      picker = SaveAsPicker((name) => '${out.path}/$name');
      FilePicker.platform = picker;
    });

    testWidgets('«База» → экспорт: в manifest.json устройство «ПК» и время',
        (tester) async {
      final s = h.cards();
      await tester.runAsync(() async {
        await s.load();
        await s.add(testCard('ФВ-450'));
      });
      tallViewport(tester);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: BaseScreen(cards: s, photos: h.photos(), onOpen: (_) {}))));
      await tester.pumpAndSettle();
      final before = DateTime.now().subtract(const Duration(seconds: 1));
      await tester.tap(find.byTooltip('Обмен карточками файлом'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Экспорт базы (файл .fcards)'));
      await pumpUntil(tester, () => picker.answers.isNotEmpty);
      await pumpReal(tester, 4);
      final m = manifestOf(File(picker.answers.single!).readAsBytesSync());
      expect(m['device'], 'ПК');
      expect(DateTime.parse(m['exportedAt'] as String).isAfter(before), isTrue);
      expect(m['exchangeVersion'], 1);
    }, variant: windows);

    testWidgets('карточка с экрана расчёта: устройство из настроек',
        (tester) async {
      setCustomDeviceName('Ноутбук цеха');
      final s = h.cards();
      await tester.runAsync(() async {
        await s.load();
        await s.add(testCard('ФВ-450'));
      });
      tallViewport(tester);
      final c = s.find('ФВ-450')!;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ModeScreen(
            mode: kModes.first,
            bus: ParamBus(),
            cards: s,
            sizePhotos: h.photos(),
            initialCardName: 'ФВ-450',
            initialValues: {...c.values, 'dpAllowed': c.dpAllowed},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Карточка').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Сохранить карточку (файл .fcards)'));
      await pumpUntil(tester, () => picker.answers.isNotEmpty);
      await pumpReal(tester, 4);
      final m = manifestOf(File(picker.answers.single!).readAsBytesSync());
      expect(m['device'], 'Ноутбук цеха');
    }, variant: windows);
  });

  group('диалог импорта', () {
    Future<void> openImport(WidgetTester tester, List<int> bytes) async {
      final s = h.cards();
      // Меню обмена есть только у непустой «Базы».
      await tester.runAsync(() async {
        await s.load();
        await s.add(testCard('Своя'));
      });
      FilePicker.platform = BytesPicker(bytes);
      tallViewport(tester);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: BaseScreen(cards: s, photos: h.photos(), onOpen: (_) {}))));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Обмен карточками файлом'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Импорт из файла…'));
      await pumpUntil(
          tester, () => find.text('Импортировать').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
    }

    testWidgets('«Файл с „ПК“, выгружен 02.10.2026 14:30»', (tester) async {
      await openImport(
          tester,
          buildExchangeArchive([testCard('A').toJson()], const [],
              source: ExchangeSource(
                  device: 'ПК', exportedAt: DateTime(2026, 10, 2, 14, 30))));
      expect(find.textContaining('Файл с „ПК“, выгружен 02.10.2026 14:30.'),
          findsOneWidget);
      expect(find.textContaining('Карточек в файле: 1.'), findsOneWidget);
      expect(find.textContaining('резервная копия базы'), findsOneWidget);
    });

    testWidgets('старый файл без сведений: сказано прямо и импортируется как '
        'раньше (охранный)', (tester) async {
      final archive = Archive()
        ..addFile(ArchiveFile.string(
            'manifest.json', '{"exchangeVersion":1,"cardCount":1}'))
        ..addFile(ArchiveFile.string('cards.json',
            jsonEncode({'items': [testCard('Старая').toJson()]})));
      await openImport(tester, ZipEncoder().encode(archive)!);
      expect(find.textContaining('Файл прежней версии'), findsOneWidget);
      await tester.tap(find.text('Импортировать'));
      await pumpUntil(tester,
          () => find.textContaining('Импорт: ').evaluate().isNotEmpty);
      expect(find.textContaining('добавлено 1'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Старая'), findsOneWidget);
    });

    testWidgets('«Отмена» — база не тронута, копии нет', (tester) async {
      await openImport(tester,
          buildExchangeArchive([testCard('A').toJson()], const []));
      expect(find.textContaining('Файл выгружен'), findsOneWidget,
          reason: 'файл до #193: время есть, устройства нет');
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      await pumpReal(tester, 2);
      expect(h.backupNames(), isEmpty);
      expect(find.text('A'), findsNothing);
    });
  });
}

/// Подменный «Сохранить как»: [answer] получает предложенное имя и
/// возвращает выбранный путь.
class SaveAsPicker extends FilePicker {
  final String? Function(String? fileName) answer;
  final fileNames = <String?>[];
  final answers = <String?>[];
  SaveAsPicker(this.answer);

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
    final path = answer(fileName);
    answers.add(path);
    return path;
  }
}
