import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Минимальный экстрактор текста из PDF, сгенерированного пакетом `pdf`
/// (Roboto subset → Type0/Identity-H, двухбайтовые коды + ToUnicode CMap).
///
/// Нужен тестам полноты отчёта (#92): внешних пакетов для чтения PDF
/// в dev-зависимостях нет, поэтому текст достаём напрямую из потоков:
/// объект → (FlateDecode) → ToUnicode-карты шрифтов → контент-потоки
/// страниц (операторы Tj/TJ) → unicode-строки по порядку страниц.
class PdfTextExtract {
  PdfTextExtract._(this.pages, this.imagePlacements);

  /// Текст каждой страницы по порядку (порядок — из /Kids корня /Pages).
  final List<String> pages;

  /// Нарисованные растровые изображения по страницам (#101): для каждой
  /// страницы — список размеров (pt) в том порядке, в котором картинки
  /// рисуются контент-потоком (`w 0 0 h x y cm /ImN Do`). Нужен тестам
  /// раскладки фото: сколько снимков на странице и в каком размере.
  final List<List<(double, double)>> imagePlacements;

  int get pageCount => pages.length;

  /// Весь текст документа (страницы склеены переводом строки).
  String get all => pages.join('\n');

  String get lastPage => pages.isEmpty ? '' : pages.last;

  static PdfTextExtract parse(Uint8List bytes) {
    // latin1 сохраняет байты 1:1 — удобно резать «строкой».
    final s = latin1.decode(bytes);

    // --- Косвенные объекты: номер → (словарь, поток) ---
    final objs = <int, _Obj>{};
    final headRe = RegExp(r'(\d+)\s+\d+\s+obj\b');
    for (final m in headRe.allMatches(s)) {
      final num = int.parse(m.group(1)!);
      final end = s.indexOf('endobj', m.end);
      if (end < 0) continue;
      final body = s.substring(m.end, end);
      objs[num] = _splitStream(body);
    }

    // --- ToUnicode CMap для каждого объекта, где она есть ---
    final cmapsByObj = <int, Map<int, String>>{};
    for (final e in objs.entries) {
      final st = e.value.streamText;
      if (st != null && st.contains('beginbf')) {
        cmapsByObj[e.key] = _parseCMap(st);
      }
    }

    // --- Имя ресурса шрифта (/F1) → CMap ---
    final fontCMaps = <String, Map<int, String>>{};
    final fontDictRe = RegExp(r'/Font\s*<<([^<>]*)>>');
    final resRe = RegExp(r'/(\w+)\s+(\d+)\s+0\s+R');
    final toUniRe = RegExp(r'/ToUnicode\s+(\d+)\s+0\s+R');
    for (final o in objs.values) {
      for (final fd in fontDictRe.allMatches(o.dict)) {
        for (final r in resRe.allMatches(fd.group(1)!)) {
          final fontObj = objs[int.parse(r.group(2)!)];
          if (fontObj == null) continue;
          final tu = toUniRe.firstMatch(fontObj.dict);
          if (tu == null) continue;
          final cmap = cmapsByObj[int.parse(tu.group(1)!)];
          if (cmap != null) fontCMaps[r.group(1)!] = cmap;
        }
      }
    }

    // --- Порядок страниц из /Kids корня /Pages ---
    final pageNums = <int>[];
    for (final e in objs.entries) {
      if (RegExp(r'/Type\s*/Pages(?![a-zA-Z])').hasMatch(e.value.dict)) {
        final kids = RegExp(r'/Kids\s*\[([^\]]*)\]')
            .firstMatch(e.value.dict)
            ?.group(1);
        if (kids != null) {
          pageNums.addAll(RegExp(r'(\d+)\s+0\s+R')
              .allMatches(kids)
              .map((m) => int.parse(m.group(1)!)));
        }
        break;
      }
    }
    if (pageNums.isEmpty) {
      // Fallback: все страницы по номеру объекта.
      pageNums.addAll(objs.entries
          .where((e) =>
              RegExp(r'/Type\s*/Page(?!s)(?![a-zA-Z])').hasMatch(e.value.dict))
          .map((e) => e.key)
          .toList()
        ..sort());
    }

    // --- Текст контент-потоков каждой страницы ---
    final pages = <String>[];
    final placements = <List<(double, double)>>[];
    for (final p in pageNums) {
      final page = objs[p];
      if (page == null) continue;
      final contents = <int>[];
      final arr =
          RegExp(r'/Contents\s*\[([^\]]*)\]').firstMatch(page.dict)?.group(1);
      if (arr != null) {
        contents.addAll(RegExp(r'(\d+)\s+0\s+R')
            .allMatches(arr)
            .map((m) => int.parse(m.group(1)!)));
      } else {
        final single = RegExp(r'/Contents\s+(\d+)\s+0\s+R')
            .firstMatch(page.dict)
            ?.group(1);
        if (single != null) contents.add(int.parse(single));
      }
      final buf = StringBuffer();
      final pagePlacements = <(double, double)>[];
      for (final c in contents) {
        final st = objs[c]?.streamText;
        if (st != null) {
          buf.writeln(_decodeContent(st, fontCMaps));
          pagePlacements.addAll(_decodeImagePlacements(st));
        }
      }
      // Текст в PDF идёт пословно отдельными Tj — схлопываем пробелы,
      // чтобы подписи/значения были непрерывными подстроками.
      pages.add(buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim());
      placements.add(pagePlacements);
    }
    return PdfTextExtract._(pages, placements);
  }

  /// Контент-поток → размеры нарисованных растровых изображений (#101):
  /// матрица `a b c d e f cm`, непосредственно предшествующая `/X Do`
  /// (пакет pdf всегда рисует картинку как `q w 0 0 h x y cm /ImN Do Q`),
  /// даёт нарисованные ширину и высоту в pt: (a, d).
  static List<(double, double)> _decodeImagePlacements(String content) {
    final re = RegExp(
        r'([\d.+-]+)\s+[\d.+-]+\s+[\d.+-]+\s+([\d.+-]+)\s+[\d.+-]+\s+'
        r'[\d.+-]+\s+cm\s*/\w+\s+Do');
    return [
      for (final m in re.allMatches(content))
        (double.parse(m.group(1)!), double.parse(m.group(2)!)),
    ];
  }

  static _Obj _splitStream(String body) {
    final i = body.indexOf('stream');
    if (i < 0) return _Obj(body, null);
    final dict = body.substring(0, i);
    var dataStart = i + 6;
    // После 'stream' идёт \r\n или \n.
    if (body.startsWith('\r\n', dataStart)) {
      dataStart += 2;
    } else if (body.startsWith('\n', dataStart)) {
      dataStart += 1;
    }
    var dataEnd = body.lastIndexOf('endstream');
    if (dataEnd < dataStart) dataEnd = body.length;
    var raw = latin1.encode(body.substring(dataStart, dataEnd));
    // Хвостовой перевод строки перед endstream не относится к данным.
    while (raw.isNotEmpty && (raw.last == 10 || raw.last == 13)) {
      raw = raw.sublist(0, raw.length - 1);
    }
    if (dict.contains('FlateDecode')) {
      try {
        raw = Uint8List.fromList(ZLibDecoder().convert(raw));
      } catch (_) {
        // Несжатый/битый поток — оставляем как есть.
      }
    }
    return _Obj(dict, raw);
  }

  /// beginbfchar / beginbfrange → карта код → unicode-строка.
  static Map<int, String> _parseCMap(String cmapText) {
    final map = <int, String>{};
    final pairRe = RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>');
    for (final block
        in RegExp(r'beginbfchar(.*?)endbfchar', dotAll: true)
            .allMatches(cmapText)) {
      for (final p in pairRe.allMatches(block.group(1)!)) {
        map[int.parse(p.group(1)!, radix: 16)] = _utf16be(p.group(2)!);
      }
    }
    final rangeRe = RegExp(
        r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*(\[[^\]]*\]|<[0-9A-Fa-f]+>)');
    for (final block
        in RegExp(r'beginbfrange(.*?)endbfrange', dotAll: true)
            .allMatches(cmapText)) {
      for (final r in rangeRe.allMatches(block.group(1)!)) {
        final start = int.parse(r.group(1)!, radix: 16);
        final end = int.parse(r.group(2)!, radix: 16);
        final dst = r.group(3)!;
        if (dst.startsWith('[')) {
          final items = RegExp(r'<([0-9A-Fa-f]+)>')
              .allMatches(dst)
              .map((m) => m.group(1)!)
              .toList();
          for (var k = 0; k < items.length && start + k <= end; k++) {
            map[start + k] = _utf16be(items[k]);
          }
        } else {
          final hex = dst.substring(1, dst.length - 1);
          final base = int.parse(hex, radix: 16);
          final width = hex.length;
          for (var code = start; code <= end; code++) {
            map[code] = _utf16be(
                (base + (code - start)).toRadixString(16).padLeft(width, '0'));
          }
        }
      }
    }
    return map;
  }

  static String _utf16be(String hex) {
    final units = <int>[];
    for (var i = 0; i + 3 < hex.length; i += 4) {
      units.add(int.parse(hex.substring(i, i + 4), radix: 16));
    }
    return String.fromCharCodes(units);
  }

  /// Контент-поток → текст. Каждый показ текста (Tj/TJ/') — своя строка.
  static String _decodeContent(
      String content, Map<String, Map<int, String>> fontCMaps) {
    final buf = StringBuffer();
    Map<int, String>? cmap;
    final tokRe = RegExp(
        r"/(\w+)\s+[\d.]+\s+Tf" // 1: выбор шрифта
        r"|\[(.*?)\]\s*TJ" // 2: массив строк
        // 3: одиночная строка + Tj / '
        r"|(<[0-9A-Fa-f\s]*>|\((?:\\.|[^\\()])*\))\s*(?:Tj|')",
        dotAll: true);
    final strRe = RegExp(r'<[0-9A-Fa-f\s]*>|\((?:\\.|[^\\()])*\)', dotAll: true);
    for (final m in tokRe.allMatches(content)) {
      if (m.group(1) != null) {
        cmap = fontCMaps[m.group(1)];
        continue;
      }
      final src = m.group(2) ?? m.group(3)!;
      for (final sm in strRe.allMatches(src)) {
        buf.write(_decodeString(sm.group(0)!, cmap));
      }
      buf.writeln();
    }
    return buf.toString();
  }

  static String _decodeString(String token, Map<int, String>? cmap) {
    final List<int> bytes;
    if (token.startsWith('<')) {
      final hex = token.substring(1, token.length - 1).replaceAll(' ', '');
      bytes = [
        for (var i = 0; i + 1 < hex.length; i += 2)
          int.parse(hex.substring(i, i + 2), radix: 16)
      ];
    } else {
      bytes = _literalBytes(token.substring(1, token.length - 1));
    }
    if (cmap == null || cmap.isEmpty) return latin1.decode(bytes);
    // Коды ToUnicode — числа (у CID-шрифта <0001> == 1): пару байт берём,
    // только если такой код есть в карте, иначе — один байт.
    final out = StringBuffer();
    var i = 0;
    while (i < bytes.length) {
      if (i + 1 < bytes.length) {
        final pair = (bytes[i] << 8) | bytes[i + 1];
        if (cmap.containsKey(pair) && !cmap.containsKey(bytes[i])) {
          out.write(cmap[pair]);
          i += 2;
          continue;
        }
        if (cmap.containsKey(pair) && bytes[i] == 0) {
          out.write(cmap[pair]);
          i += 2;
          continue;
        }
      }
      out.write(cmap[bytes[i]] ?? latin1.decode([bytes[i]]));
      i += 1;
    }
    return out.toString();
  }

  /// Тело литеральной строки PDF → байты (эскейпы \( \) \\ \ooo и пр.).
  static List<int> _literalBytes(String lit) {
    final out = <int>[];
    var i = 0;
    while (i < lit.length) {
      final c = lit.codeUnitAt(i);
      if (c != 0x5C) {
        out.add(c);
        i++;
        continue;
      }
      i++;
      if (i >= lit.length) break;
      final n = lit[i];
      switch (n) {
        case 'n':
          out.add(10);
          i++;
        case 'r':
          out.add(13);
          i++;
        case 't':
          out.add(9);
          i++;
        case 'b':
          out.add(8);
          i++;
        case 'f':
          out.add(12);
          i++;
        case '(':
          out.add(40);
          i++;
        case ')':
          out.add(41);
          i++;
        case r'\':
          out.add(92);
          i++;
        case '\n':
          i++; // продолжение строки
        case '\r':
          i++;
          if (i < lit.length && lit[i] == '\n') i++;
        default:
          if (n.codeUnitAt(0) >= 0x30 && n.codeUnitAt(0) <= 0x37) {
            var oct = n;
            i++;
            while (i < lit.length && oct.length < 3) {
              final d = lit[i];
              if (d.codeUnitAt(0) < 0x30 || d.codeUnitAt(0) > 0x37) break;
              oct += d;
              i++;
            }
            out.add(int.parse(oct, radix: 8));
          } else {
            out.add(n.codeUnitAt(0));
            i++;
          }
      }
    }
    return out;
  }
}

class _Obj {
  _Obj(this.dict, this.stream);
  final String dict;
  final Uint8List? stream;

  String? get streamText =>
      stream == null ? null : latin1.decode(stream!);
}
