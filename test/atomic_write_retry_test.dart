import 'dart:io';

import 'package:filter_calculator/data/atomic_write.dart';
import 'package:flutter_test/flutter_test.dart';

/// Повтор rename при «файл занят» (#189): на Windows рабочий файл держит
/// антивирус, индексатор или OneDrive, rename падает с кодом 5/32. Раньше
/// это сразу была ошибка сохранения; теперь — несколько повторов с паузой,
/// и только потом ошибка, как прежде.
///
/// Отказ внедряется через rename-функцию; платформа — через retryBusy
/// (тест одинаков на любом хосте). Паузы обнулены — тест быстрый.
void main() {
  late Directory tmp;
  late File file;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('atomic189_');
    file = File('${tmp.path}/cards.json')..writeAsStringSync('прежнее');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  const zeroDelays = [
    Duration.zero,
    Duration.zero,
    Duration.zero,
    Duration.zero,
    Duration.zero,
  ];

  FileSystemException busy(int code) =>
      FileSystemException('rename', file.path, OSError('занят', code));

  /// rename, который [failures] раз отвечает [error], потом работает.
  RenameOp flaky(int failures, FileSystemException Function() error,
      List<int> calls) {
    return (source, target) async {
      calls.add(1);
      if (calls.length <= failures) throw error();
      await source.rename(target);
    };
  }

  List<String> leftovers() => tmp
      .listSync()
      .map((e) => e.path.split(RegExp(r'[\\/]')).last)
      .where((n) => n != 'cards.json')
      .toList();

  for (final code in [5, 32]) {
    test('Windows, код $code: два отказа, третий rename проходит — '
        'новое содержимое, мусора нет', () async {
      final calls = <int>[];
      await writeTextFileAtomicWith(file, 'новое',
          rename: flaky(2, () => busy(code), calls),
          retryBusy: true,
          retryDelays: zeroDelays);
      expect(calls.length, 3);
      expect(file.readAsStringSync(), 'новое');
      expect(leftovers(), isEmpty);
    });
  }

  test('Windows: занят всё время — после всех повторов ошибка доходит '
      'до вызывающего, рабочий файл прежний, .tmp убран', () async {
    final calls = <int>[];
    await expectLater(
      writeTextFileAtomicWith(file, 'новое',
          rename: flaky(1000, () => busy(32), calls),
          retryBusy: true,
          retryDelays: zeroDelays),
      throwsA(isA<FileSystemException>()
          .having((e) => e.osError?.errorCode, 'errorCode', 32)),
    );
    expect(calls.length, zeroDelays.length + 1);
    expect(file.readAsStringSync(), 'прежнее');
    expect(leftovers(), isEmpty);
  });

  test('Windows: другая ошибка rename (код 2) — без повторов', () async {
    final calls = <int>[];
    await expectLater(
      writeTextFileAtomicWith(file, 'новое',
          rename: flaky(1000, () => busy(2), calls),
          retryBusy: true,
          retryDelays: zeroDelays),
      throwsA(isA<FileSystemException>()),
    );
    expect(calls.length, 1);
    expect(file.readAsStringSync(), 'прежнее');
  });

  test('Android/Linux (retryBusy: false): код 32 — без повторов, как до '
      '#189', () async {
    final calls = <int>[];
    await expectLater(
      writeTextFileAtomicWith(file, 'новое',
          rename: flaky(1, () => busy(32), calls),
          retryBusy: false,
          retryDelays: zeroDelays),
      throwsA(isA<FileSystemException>()),
    );
    expect(calls.length, 1);
    expect(file.readAsStringSync(), 'прежнее');
  });

  test('паузы по умолчанию — короткие: суммарно не больше 2 с', () {
    final total = kBusyRenameRetryDelays.fold<Duration>(
        Duration.zero, (a, b) => a + b);
    expect(kBusyRenameRetryDelays, isNotEmpty);
    expect(total, lessThanOrEqualTo(const Duration(seconds: 2)));
  });

  test('ветка PathExistsException осталась: rename, не заменяющий файл, '
      'всё равно приводит к записи', () async {
    final calls = <int>[];
    await writeTextFileAtomicWith(file, 'новое', rename: (source, target) async {
      calls.add(1);
      if (File(target).existsSync()) {
        throw PathExistsException('rename', const OSError('', 183), target);
      }
      await source.rename(target);
    }, retryBusy: true, retryDelays: zeroDelays);
    expect(calls.length, 2, reason: 'без повторов «занят»: удалить и снова');
    expect(file.readAsStringSync(), 'новое');
    expect(leftovers(), isEmpty);
  });
}
