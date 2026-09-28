/// Метка достоверности текстом — для ячейки Excel (#159).
///
/// Слова — те же, что на экране (ProvenanceChip в materials_screen.dart):
/// «паспорт», «измерено», «предварительное значение», «проверено на
/// объекте». За словом — необязательные реквизиты, каждый не больше
/// раза и в этом порядке:
///
///     проверено на объекте, объект: «Гофровочное оборудование», дата: «19.08.2026»
///
/// Текст реквизита — внутри «ёлочек»; знак » внутри пишется дважды (»»),
/// поэтому объект и дата могут содержать что угодно, включая запятые,
/// двоеточия, ёлочки и слова «объект:»/«дата:». Реквизиты допустимы при
/// любом слове: так текст передаёт ЛЮБУЮ метку модели без потерь, а
/// пустая строка реквизита («») отличается от его отсутствия.
///
/// Разбор строгий: прощаются только пробелы по краям ячейки, регистр
/// слов и пробелы вокруг «,» и «:». Всё прочее — не метка.
library;

import 'material.dart' show Provenance, ProvenanceMark;

/// Слово метки в ячейке — ровно подпись значка на экране.
const kProvenanceWords = {
  Provenance.passport: 'паспорт',
  Provenance.measured: 'измерено',
  Provenance.provisional: 'предварительное значение',
  Provenance.fieldVerified: 'проверено на объекте',
};

/// Подсказка о допустимых значениях — для текста ошибки строки.
final kProvenanceTextHelp = 'допустимо: '
    '${kProvenanceWords.values.join(' / ')}; после слова можно указать '
    '«, объект: «…»» и «, дата: «…»»';

/// Текст ячейки для метки [mark]. Обратная функция —
/// [parseProvenanceText].
String formatProvenanceText(ProvenanceMark mark) {
  String quoted(String v) => '«${v.replaceAll('»', '»»')}»';
  return [
    kProvenanceWords[mark.tag]!,
    if (mark.object != null) 'объект: ${quoted(mark.object!)}',
    if (mark.date != null) 'дата: ${quoted(mark.date!)}',
  ].join(', ');
}

/// Метка из текста ячейки; null — текст не метка (вызывающий пишет
/// ошибку строки). Пустую ячейку сюда не передают: пусто — «колонка
/// не заполнена», это решает правило сравнения, а не грамматика.
ProvenanceMark? parseProvenanceText(String text) {
  final s = text.trim();
  Provenance? tag;
  var i = 0;
  for (final e in kProvenanceWords.entries) {
    final w = e.value;
    if (s.length >= w.length && s.substring(0, w.length).toLowerCase() == w) {
      tag = e.key;
      i = w.length;
      break;
    }
  }
  if (tag == null) return null;

  // Реквизит [label] с позиции i: «, label: «…»». Возвращает
  // (присутствует, значение); незакрытые ёлочки — (true, null) = ошибка.
  (bool, String?) detail(String label) {
    final head =
        RegExp('\\s*,\\s*$label\\s*:\\s*«', caseSensitive: false, unicode: true)
            .matchAsPrefix(s, i);
    if (head == null) return (false, null);
    final buf = StringBuffer();
    var j = head.end;
    while (j < s.length) {
      if (s[j] == '»') {
        if (j + 1 < s.length && s[j + 1] == '»') {
          buf.write('»');
          j += 2;
          continue;
        }
        i = j + 1;
        return (true, buf.toString());
      }
      buf.write(s[j]);
      j++;
    }
    return (true, null);
  }

  final (hasObject, object) = detail('объект');
  if (hasObject && object == null) return null;
  final (hasDate, date) = detail('дата');
  if (hasDate && date == null) return null;
  if (i != s.length) return null;
  return ProvenanceMark(tag, object: object, date: date);
}
