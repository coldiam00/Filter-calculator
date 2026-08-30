/// #108: атомарная запись рабочих файлов.
///
/// Контрольный список задачи:
///  1) обрыв записи временного файла — рабочий файл остался прежним;
///  2) ошибка при переименовании — то же, прежний файл цел;
///  3) отказ записи доходит до вызывающего, а не проглатывается;
///  4) два сохранения подряд → файл соответствует последнему состоянию;
///  5) временный файл не остаётся мусором ни после успеха, ни после отказа;
///  6) нечитаемый рабочий файл отведён в сторону, а не удалён
///     (см. также corrupt_storage_test.dart — обновлённая проверка).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/atomic_write.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:flutter_test/flutter_test.dart';

CatalogStore<FilterMaterial> _store(Directory tmp,
        {AtomicWriter? writer, List<FilterMaterial> factory = const []}) =>
    CatalogStore(
      factoryLoader: () async => jsonEncode({
        'version': 1,
        'items': [for (final m in factory) m.toJson()],
      }),
      workingFileLoader: () async => File('${tmp.path}/materials.json'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
      writer: writer ?? writeTextFileAtomic,
    );

FilterMaterial _m(String name) => FilterMaterial(
    name: name, group: '—', density: 100, t: 0.5, perm: 100);

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('atomic'));
  tearDown(() async => tmp.delete(recursive: true));

  List<File> tmpFiles() => tmp
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.tmp'))
      .toList();

  group('механизм writeTextFileAtomic', () {
    test('успешная запись: содержимое на месте, .tmp не остаётся', () async {
      final f = File('${tmp.path}/a.json');
      await writeTextFileAtomic(f, '{"v":1}');
      expect(await f.readAsString(), '{"v":1}');
      expect(tmpFiles(), isEmpty);
    });

    test('перезапись существующего: новое содержимое целиком', () async {
      final f = File('${tmp.path}/a.json');
      await f.writeAsString('старое, длиннее нового содержимого');
      await writeTextFileAtomic(f, 'новое');
      expect(await f.readAsString(), 'новое');
      expect(tmpFiles(), isEmpty);
    });

    test('ошибка переименования: прежний файл цел, .tmp убран, '
        'ошибка проброшена', () async {
      // Пункт назначения — непустой КАТАЛОГ с именем рабочего файла:
      // rename в него невозможен.
      final dirAsTarget = Directory('${tmp.path}/a.json')
        ..createSync();
      File('${dirAsTarget.path}/keep.txt').writeAsStringSync('x');
      await expectLater(
        writeTextFileAtomic(File(dirAsTarget.path), '{"v":2}'),
        throwsA(isA<FileSystemException>()),
      );
      expect(Directory('${tmp.path}/a.json').existsSync(), isTrue);
      expect(File('${dirAsTarget.path}/keep.txt').existsSync(), isTrue);
      expect(tmpFiles(), isEmpty);
    });
  });

  group('CatalogStore (#108)', () {
    test('1) обрыв записи временного файла: рабочий файл прежний, '
        'читается, данные целы', () async {
      // Первое сохранение — нормальное (создаём прежнее содержимое).
      var fail = false;
      final c = _store(tmp, writer: (file, contents) async {
        if (fail) {
          // Обрыв посередине записи временного файла.
          final t = File('${file.path}.tmp');
          await t.writeAsString(contents.substring(0, 5));
          throw const FileSystemException('обрыв записи');
        }
        await writeTextFileAtomic(file, contents);
      });
      await c.load();
      await c.add(_m('Прежняя'));
      final before =
          await File('${tmp.path}/materials.json').readAsString();

      fail = true;
      await expectLater(() => c.add(_m('Новая')),
          throwsA(isA<FileSystemException>()));
      // Рабочий файл не изменился ни на байт.
      expect(await File('${tmp.path}/materials.json').readAsString(),
          before);
      // Данные в памяти не потеряны.
      expect(c.items.map((m) => m.name), containsAll(['Прежняя', 'Новая']));
    });

    test('2) ошибка при переименовании: прежний файл цел', () async {
      var failRename = false;
      final c = _store(tmp, writer: (file, contents) async {
        final t = File('${file.path}.tmp');
        await t.writeAsString(contents, flush: true);
        if (failRename) {
          await t.delete();
          throw const FileSystemException('rename failed');
        }
        if (file.existsSync()) await file.delete();
        await t.rename(file.path);
      });
      await c.load();
      await c.add(_m('Прежняя'));
      final before =
          await File('${tmp.path}/materials.json').readAsString();

      failRename = true;
      await expectLater(() => c.add(_m('Новая')),
          throwsA(isA<FileSystemException>()));
      expect(await File('${tmp.path}/materials.json').readAsString(),
          before);
    });

    test('3) отказ записи не проглатывается: add() бросает вызывающему',
        () async {
      // Рабочий файл существует — load() не сохраняет, отказ случится
      // именно на add().
      await File('${tmp.path}/materials.json')
          .writeAsString('{"baseVersion":1,"items":[],"hidden":[]}');
      final c = _store(tmp, writer: (file, contents) async {
        throw StateError('диск отказал');
      });
      await c.load();
      await expectLater(() => c.add(_m('Запись')), throwsStateError);
    });

    test('4) два сохранения подряд: файл = последнее состояние, '
        'выполняются строго по очереди', () async {
      // Рабочий файл существует — шлюз касается только сохранений add().
      await File('${tmp.path}/materials.json')
          .writeAsString('{"baseVersion":1,"items":[],"hidden":[]}');
      final events = <String>[];
      final gate = Completer<void>();
      var call = 0;
      final c = _store(tmp, writer: (file, contents) async {
        call++;
        final n = call;
        events.add('start$n');
        if (n == 1) await gate.future; // первое сохранение «долгое»
        events.add('end$n');
        await writeTextFileAtomic(file, contents);
      });
      await c.load();
      final f1 = c.add(_m('А'));
      final f2 = c.add(_m('Б')); // не ждём f1 — наслоение
      await Future<void>.delayed(const Duration(milliseconds: 50));
      gate.complete();
      await Future.wait([f1, f2]);
      // Строгая последовательность, без перемежения.
      expect(events, ['start1', 'end1', 'start2', 'end2']);
      // Файл соответствует последнему состоянию (обе записи, валидный JSON).
      final doc = jsonDecode(
          await File('${tmp.path}/materials.json').readAsString())
          as Map<String, dynamic>;
      final names = [
        for (final e in doc['items'] as List<dynamic>)
          (e as Map<String, dynamic>)['name']
      ];
      expect(names, containsAll(['А', 'Б']));
      expect(tmpFiles(), isEmpty);
    });

    test('5) .tmp не остаётся после успешного сохранения', () async {
      final c = _store(tmp);
      await c.load();
      await c.add(_m('Запись'));
      expect(tmpFiles(), isEmpty);
    });

    test('6) карантин: после отвода битого файла следующее сохранение '
        'пишет новый рабочий файл, не затирая .broken', () async {
      const broken = '{обрыв';
      await File('${tmp.path}/materials.json').writeAsString(broken);
      final c = _store(tmp);
      await c.load();
      expect(c.loadError, isNotNull);
      final quarantined = tmp
          .listSync()
          .whereType<File>()
          .singleWhere((f) => f.path.contains('.broken-'));
      await c.add(_m('Новая'));
      // Новый рабочий файл записан, карантинная копия не тронута.
      expect(File('${tmp.path}/materials.json').existsSync(), isTrue);
      expect(await quarantined.readAsString(), broken);
      expect(c.items.single.name, 'Новая');
    });
  });
}
