// #188: сравнение двух отчётов не должно зависеть от смены минуты.
//
// Причина нестабильности card_material_snapshot_test (CI на #199): тест
// сравнивает две текстовые сводки целиком, а третья строка сводки — дата
// и время построения. Если между построениями сменилась минута, тест
// падал: '03.10.2026 19:05' против '03.10.2026 19:06'.
//
// Исправление: часы отчёта внедряются (ReportBuilder.now, по умолчанию
// DateTime.now; экран передаёт CalcScreen/ModeScreen.reportClock), тест
// подставляет фиксированное время. Строка даты в отчёте для пользователя
// прежняя — момент построения по системным часам.
//
// Регрессионный тест — «часы переходят через границу минуты между двумя
// построениями»: системные часы настоящие, тест ждёт смены минуты между
// двумя сводками через настоящий экран. На main (подстановки часов нет)
// он красный тем же сообщением, что в CI; после правки — зелёный.
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/share/report.dart';
import 'package:filter_calculator/ui/calc_screen.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pdf_text.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final fixed = DateTime(2026, 10, 4, 19, 5, 59, 900);
  final fmt = DateFormat('dd.MM.yyyy HH:mm');

  const values = <String, double>{
    'height': 600,
    'dOut': 400,
    'dIn': 260,
    'targetArea': 10,
    'thickness': 0.46,
    'capsHeight': 35,
    'kEff': 1,
    'gap': 2,
    'flow': 600,
    'dpAllowed': 150,
  };

  ReportBuilder report(DateTime Function() now) {
    final mode = kModes.first;
    return ReportBuilder(
      mode: mode,
      calcMode: CalcMode.byArea,
      values: values,
      result: FilterCalculator.calculate(
          mode.buildInputs(values, driving: 'targetArea')),
      now: now,
    );
  }

  group('ReportBuilder: часы внедряются', () {
    test('дата и время построения — из часов отчёта, в сводке и в PDF',
        () async {
      final r = report(() => fixed);
      expect(r.buildText().split('\n')[2], '04.10.2026 19:05');
      final pdf = PdfTextExtract.parse(await r.buildPdf());
      expect(pdf.all, contains('04.10.2026 19:05'));
    });

    test('по умолчанию — системные часы (отчёт для пользователя прежний)',
        () {
      final mode = kModes.first;
      final before = DateTime.now();
      final line = ReportBuilder(
        mode: mode,
        calcMode: CalcMode.byArea,
        values: values,
        result: FilterCalculator.calculate(
            mode.buildInputs(values, driving: 'targetArea')),
      ).buildText().split('\n')[2];
      final after = DateTime.now();
      expect([fmt.format(before), fmt.format(after)], contains(line));
    });

    test('при одних часах две сводки и два PDF совпадают целиком; дата — '
        'единственное, что зависит от часов', () async {
      expect(report(() => fixed).buildText(), report(() => fixed).buildText());
      expect(PdfTextExtract.parse(await report(() => fixed).buildPdf()).all,
          PdfTextExtract.parse(await report(() => fixed).buildPdf()).all);
      final next = fixed.add(const Duration(milliseconds: 200));
      final a = report(() => fixed).buildText().split('\n');
      final b = report(() => next).buildText().split('\n');
      expect(a[2], '04.10.2026 19:05');
      expect(b[2], '04.10.2026 19:06');
      expect([...a]..removeAt(2), [...b]..removeAt(2));
    });
  });

  group('регрессия #188: минута сменилась между двумя построениями', () {
    String? sharedText;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      sharedText = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              const MethodChannel('dev.fluttercommunity.plus/share'),
              (call) async {
        sharedText = (call.arguments as Map)['text'] as String?;
        return 'success';
      });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              const MethodChannel('dev.fluttercommunity.plus/share'), null);
    });

    Future<String> textReport(WidgetTester tester) async {
      sharedText = null;
      await tester.tap(find.byIcon(Icons.share_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Текстовая сводка'));
      await tester.pumpAndSettle();
      expect(sharedText, isNotNull);
      return sharedText!;
    }

    /// Минута системных часов (настоящих, вне fake-зоны теста).
    int minuteNow() => DateTime.now().minute;

    testWidgets('сводка через экран: до и после смены минуты — та же',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 5000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: CalcScreen(
        modes: kModes,
        bus: ParamBus(),
        velocityCeiling: () => 1.2,
        reportClock: () => fixed,
      ))));
      await tester.pumpAndSettle();

      // Первая сводка целиком внутри одной минуты системных часов.
      late String first;
      late int minute;
      do {
        minute = minuteNow();
        first = await textReport(tester);
      } while (minuteNow() != minute);

      // Ждём смены минуты по настоящим часам (не дольше минуты).
      await tester.runAsync(() async {
        while (minuteNow() == minute) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      expect(minuteNow(), isNot(minute), reason: 'минута сменилась');

      expect(await textReport(tester), first,
          reason: 'отчёт не изменился — от смены минуты не зависит');
    }, timeout: const Timeout(Duration(minutes: 3)));
  });
}
