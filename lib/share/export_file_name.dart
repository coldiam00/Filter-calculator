/// Имя файла выгрузки по умолчанию (#193, раздел C):
/// `<что>_<устройство>_<ГГГГ-ММ-ДД_ЧЧ-ММ>.<расширение>`, например
/// `база_ПК_2026-10-02_14-30.fcards`, `материалы_Телефон_…xlsx`. По имени
/// видно, с какого устройства и когда файл выгружен.
library;

import 'package:intl/intl.dart';

import '../data/device_name.dart';

/// Имя файла выгрузки. [device] — по умолчанию имя этого устройства
/// ([currentDeviceName]); [at] — по умолчанию сейчас.
String exportFileName(String what, String extension,
    {String? device, DateTime? at}) {
  final name = normalizeDeviceName(device) ?? currentDeviceName;
  final when = DateFormat('yyyy-MM-dd_HH-mm').format(at ?? DateTime.now());
  return '${what}_${name}_$when.$extension';
}
