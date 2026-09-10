// Регенератор эталона дифф-прогона (#119, proof #3).
//
// Пересобирает test/fixtures/cylinder_cone_set_hashes.txt (per-set хэши
// FNV-1a 64, 128 000 наборов) и test/fixtures/cylinder_cone_field_head.txt
// (полевой эталон первых 64 наборов) и печатает агрегатный хэш.
//
// Запуск из корня репо:  dart run tool/regen_cylinder_cone_golden.dart
//
// ЭТАЛОН СНЯТ НА origin/main ДО правок (#119): агрегатный хэш
// 42fe70f49a5f4f94. Если после осознанного изменения ядра цилиндр/конус
// изменились — пересобрать эталон этим скриптом и обновить литерал в
// test/engine_oval_differential_test.dart.
//
// ВНИМАНИЕ: генератор и serialize/fnv заморожены и продублированы в
// test/engine_oval_differential_test.dart — менять синхронно.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:filter_calculator/engine/calculator.dart';

String bits(double? v) {
  if (v == null) return '-';
  final bd = ByteData(8)..setFloat64(0, v);
  return bd.getUint64(0).toRadixString(16).padLeft(16, '0');
}

/// Компактная сериализация результата — ЗАМОРОЖЕНА под агрегатный хэш
/// эталона. Не менять формат (разделители, порядок) без пересборки эталона.
String serialize(CalcResult r) {
  final sb = StringBuffer();
  void f(double? v) {
    sb.write(bits(v));
    sb.write(';');
  }

  f(r.pleatHeight);
  f(r.workingLength);
  f(r.coneSlant);
  f(r.dEff);
  f(r.pitchCalc);
  sb.write('${r.pleatCount};');
  f(r.pleatDensityFact);
  f(r.densityRefDiameter);
  f(r.pitchFact);
  f(r.betaFact);
  f(r.pleatLength);
  f(r.totalLength);
  f(r.area);
  f(r.areaDeviation);
  f(r.areaEff);
  f(r.filtrationSpeed);
  f(r.velocityAllowed);
  f(r.velocityByPressure);
  f(r.velocityByDustNorm);
  f(r.velocityCeiling);
  sb.write('${r.velocityLimit?.index ?? -1};');
  f(r.pressureDropMedia);
  f(r.pressureDropConstruction);
  f(r.pressureDropTotal);
  f(r.areaRequired);
  f(r.flowMax);
  f(r.mediaMass);
  f(r.pitchInner);
  f(r.pitchInnerMin);
  sb.write('${r.pleatStatus.index};${r.pressureStatus.index};'
      '${r.velocityStatus.index};${r.hMaxStatus.index};'
      '${r.temperatureStatus.index};${r.chemStatus.index};');
  sb.write(r.errors.join('\u0001'));
  sb.write('\u0002');
  sb.write(r.warnings.join('\u0001'));
  return sb.toString();
}

int fnv1a64(String s) {
  var h = 0xcbf29ce484222325;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  return h;
}

const fieldNames = [
  'pleatHeight', 'workingLength', 'coneSlant', 'dEff', 'pitchCalc',
  'pleatCount', 'pleatDensityFact', 'densityRefDiameter', 'pitchFact',
  'betaFact', 'pleatLength', 'totalLength', 'area', 'areaDeviation',
  'areaEff', 'filtrationSpeed', 'velocityAllowed', 'velocityByPressure',
  'velocityByDustNorm', 'velocityCeiling', 'velocityLimit',
  'pressureDropMedia', 'pressureDropConstruction', 'pressureDropTotal',
  'areaRequired', 'flowMax', 'mediaMass', 'pitchInner', 'pitchInnerMin',
  'pleatStatus', 'pressureStatus', 'velocityStatus', 'hMaxStatus',
  'temperatureStatus', 'chemStatus', 'errors', 'warnings',
];

List<String> fieldValues(CalcResult r) => [
      bits(r.pleatHeight), bits(r.workingLength), bits(r.coneSlant),
      bits(r.dEff), bits(r.pitchCalc), '${r.pleatCount}',
      bits(r.pleatDensityFact), bits(r.densityRefDiameter), bits(r.pitchFact),
      bits(r.betaFact), bits(r.pleatLength), bits(r.totalLength), bits(r.area),
      bits(r.areaDeviation), bits(r.areaEff), bits(r.filtrationSpeed),
      bits(r.velocityAllowed), bits(r.velocityByPressure),
      bits(r.velocityByDustNorm), bits(r.velocityCeiling),
      '${r.velocityLimit?.index ?? -1}', bits(r.pressureDropMedia),
      bits(r.pressureDropConstruction), bits(r.pressureDropTotal),
      bits(r.areaRequired), bits(r.flowMax), bits(r.mediaMass),
      bits(r.pitchInner), bits(r.pitchInnerMin), '${r.pleatStatus.index}',
      '${r.pressureStatus.index}', '${r.velocityStatus.index}',
      '${r.hMaxStatus.index}', '${r.temperatureStatus.index}',
      '${r.chemStatus.index}', r.errors.join('\u0001'),
      r.warnings.join('\u0001'),
    ];

double fin(math.Random rng, double lo, double hi) =>
    lo + rng.nextDouble() * (hi - lo);

CalcInputs gen(math.Random rng, FilterShape shape, CalcMode mode) {
  final workMode = rng.nextBool() ? WorkMode.pulse : WorkMode.static_;
  final thickness = fin(rng, 0.1, 1.5);
  final capsHeight = fin(rng, 0, 120);
  final kEff = fin(rng, 0.5, 1.0);
  final gap = fin(rng, 0.5, 5.0);
  final flow = rng.nextInt(5) == 0 ? 0.0 : fin(rng, 0, 5000);
  final permeability = rng.nextInt(4) == 0 ? null : fin(rng, 50, 500);
  final mediaDensity = rng.nextInt(4) == 0 ? null : fin(rng, 50, 300);
  final hMax = rng.nextInt(3) == 0 ? null : fin(rng, 20, 150);
  final tMax = rng.nextInt(3) == 0 ? null : fin(rng, 60, 300);
  final chemResistant = rng.nextBool() ? null : rng.nextBool();
  final dustNorm = rng.nextInt(3) == 0 ? null : fin(rng, 0.5, 3.0);
  final dpAllowed = fin(rng, 50, 400);
  final gasTemperature = rng.nextInt(3) == 0 ? null : fin(rng, 0, 300);
  final aggressive = rng.nextBool();
  final constructionC = fin(rng, 1, 50);
  final velocityCeiling = fin(rng, 0.5, 5.0);
  final height = fin(rng, 100, 3000);

  double? beta = mode == CalcMode.byBeta ? fin(rng, 1, 20) : null;
  double? targetArea = mode == CalcMode.byArea ? fin(rng, 0.5, 500) : null;
  int? pleatCount = mode == CalcMode.byN ? rng.nextInt(2000) + 1 : null;
  double? pleatDensity = mode == CalcMode.byDensity ? fin(rng, 1, 30) : null;

  if (shape == FilterShape.cylinder) {
    final dOut = fin(rng, 50, 2000);
    final dIn = dOut * fin(rng, 0.2, 0.95);
    return CalcInputs(
      shape: shape, mode: mode, height: height, dOut: dOut, dIn: dIn,
      beta: beta, targetArea: targetArea, pleatCount: pleatCount,
      pleatDensity: pleatDensity, thickness: thickness, capsHeight: capsHeight,
      kEff: kEff, gap: gap, flow: flow, workMode: workMode, dustNorm: dustNorm,
      dpAllowed: dpAllowed, gasTemperature: gasTemperature,
      aggressive: aggressive, permeability: permeability,
      mediaDensity: mediaDensity, hMax: hMax, tMax: tMax,
      chemResistant: chemResistant, constructionC: constructionC,
      velocityCeiling: velocityCeiling,
    );
  }
  final dTop = fin(rng, 100, 1000);
  final dBottom = fin(rng, 50, dTop * 0.9);
  final dInB = dBottom * fin(rng, 0.2, 0.95);
  return CalcInputs(
    shape: shape, mode: mode, height: height, dOutTop: dTop,
    dOutBottom: dBottom, dInBottom: dInB, beta: beta, targetArea: targetArea,
    pleatCount: pleatCount, pleatDensity: pleatDensity, thickness: thickness,
    capsHeight: capsHeight, kEff: kEff, gap: gap, flow: flow,
    workMode: workMode, dustNorm: dustNorm, dpAllowed: dpAllowed,
    gasTemperature: gasTemperature, aggressive: aggressive,
    permeability: permeability, mediaDensity: mediaDensity, hMax: hMax,
    tMax: tMax, chemResistant: chemResistant, constructionC: constructionC,
    velocityCeiling: velocityCeiling,
  );
}

void main() {
  final rng = math.Random(119);
  const perMode = 16000;
  final shapes = [FilterShape.cylinder, FilterShape.cone];
  final out = StringBuffer();
  final head = StringBuffer();
  var agg = 0xcbf29ce484222325;
  void mix(String s) {
    for (final c in s.codeUnits) {
      agg ^= c;
      agg = (agg * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
  }

  var total = 0;
  for (final shape in shapes) {
    for (final mode in CalcMode.values) {
      for (var k = 0; k < perMode; k++) {
        final r = FilterCalculator.calculate(gen(rng, shape, mode));
        final s = serialize(r);
        out.writeln(fnv1a64(s).toRadixString(16).padLeft(16, '0'));
        if (total < 64) head.writeln(fieldValues(r).join('\n'));
        mix(s);
        mix('\n');
        total++;
      }
    }
  }
  File('test/fixtures/cylinder_cone_set_hashes.txt').writeAsStringSync(
      out.toString());
  File('test/fixtures/cylinder_cone_field_head.txt').writeAsStringSync(
      head.toString());
  stdout.writeln('total=$total');
  stdout.writeln('aggregate=${agg.toRadixString(16).padLeft(16, '0')}');
}
