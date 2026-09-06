// #131 (п.3, п.4): экран «О калькуляторе».
//
// п.3 — кнопка «Поделиться программой» должна отправлять в канал шаринга
// название приложения и ссылку на страницу RuStore. Ссылка закреплена в
// тесте ЛИТЕРАЛОМ, а не импортом константы: проверяется производственный
// путь (что реально уходит наружу при нажатии), а не то, что константа
// существует. Канал share_plus подменяется моком MethodChannel.
//
// п.4 — версия на экране берётся из package_info_plus (единственный
// источник — pubspec.yaml), а не из жёсткого литерала «2.0.0».
import 'dart:io';

import 'package:filter_calculator/ui/about_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Единственный источник истины для проверки — та же строка, что соберётся
  // из applicationId (android/app/build.gradle.kts:31).
  const ruStoreUrl =
      'https://www.rustore.ru/catalog/app/com.profilters.filter_calculator';

  // Сторож идентификатора пакета (#131): kRuStoreAppUrl обязан
  // заканчиваться на applicationId из build.gradle.kts. Значение в тесте
  // строкой НЕ повторяется — берётся из gradle-файла на диске, иначе тест
  // тривиально истинный. Ловит ровно ту ошибку (опечатку в имени пакета),
  // ради которой заведена кнопка «Поделиться программой».
  test('kRuStoreAppUrl заканчивается на applicationId из build.gradle.kts',
      () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    final m = RegExp(r'applicationId\s*=\s*"([^"]+)"').firstMatch(gradle);
    expect(m, isNotNull,
        reason: 'applicationId не найден в android/app/build.gradle.kts');
    final applicationId = m!.group(1)!;
    expect(kRuStoreAppUrl.endsWith(applicationId), isTrue,
        reason: 'kRuStoreAppUrl обязан заканчиваться на applicationId '
            '($applicationId) — иначе ссылка в магазине битая');
  });

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Калькулятор фильтров',
      packageName: 'com.profilters.filter_calculator',
      version: '2.3.0',
      buildNumber: '8',
      buildSignature: '',
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/share'), null);
  });

  Future<void> pumpAbout(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: AboutScreen()),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('«Поделиться программой»: в канал шаринга уходят название '
      'приложения и ссылка RuStore', (tester) async {
    String? sharedText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        if (call.method == 'share') {
          sharedText = (call.arguments as Map)['text'] as String?;
        }
        return 'ok';
      },
    );

    await pumpAbout(tester);
    await tester.ensureVisible(find.text('Поделиться программой'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Поделиться программой'));
    await tester.pumpAndSettle();

    expect(sharedText, isNotNull, reason: 'текст должен уйти в шаринг');
    expect(sharedText, contains(ruStoreUrl),
        reason: 'в шаринг обязана уйти ссылка RuStore — ровно эта строка');
    expect(sharedText, contains('Калькулятор фильтров'),
        reason: 'получатель должен понимать, какое приложение ему прислали');
  });

  testWidgets('версия берётся из PackageInfo, литерала «2.0.0» нет',
      (tester) async {
    await pumpAbout(tester);

    expect(find.textContaining('Версия 2.3.0'), findsOneWidget,
        reason: 'на экране — версия из pubspec (через PackageInfo)');
    expect(find.textContaining('2.0.0'), findsNothing,
        reason: 'жёсткого литерала версии на экране быть не должно');
    expect(find.textContaining('порт Excel «Калькулятор фильтров 4.11»'),
        findsOneWidget,
        reason: 'строка про порт Excel остаётся без изменений');
  });
}
