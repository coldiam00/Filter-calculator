import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';

/// Название приложения — как в сторах (docs/store/listing.md) и в
/// MaterialApp.title (lib/main.dart).
const kAppStoreName = 'Калькулятор фильтров';

/// Ссылка на страницу приложения в RuStore.
///
/// Адрес собран из applicationId (android/app/build.gradle.kts:31). Страница
/// RuStore открывается только с российского IP — это свойство магазина, а не
/// признак неверной ссылки; единственный реальный риск здесь опечатка в
/// имени пакета, и она снимается одной проверкой с российского IP перед
/// выпуском v2.4.0.
const kRuStoreAppUrl =
    'https://www.rustore.ru/catalog/app/com.profilters.filter_calculator';

/// Экран «О калькуляторе» — по одноимённому листу Excel.
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  /// Версия приложения — единственный источник pubspec.yaml через
  /// package_info_plus (#131): жёсткого литерала версии в UI нет.
  late final Future<PackageInfo> _info = PackageInfo.fromPlatform();

  Future<void> _shareProgram() async {
    await Share.share('$kAppStoreName: $kRuStoreAppUrl');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('КАЛЬКУЛЯТОР КАРТРИДЖНЫХ ФИЛЬТРОВ',
            style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        FutureBuilder<PackageInfo>(
          future: _info,
          builder: (context, snapshot) {
            // Пока PackageInfo не пришёл, печатаем строку без «Версия » —
            // иначе на первом кадре выходит «Версия  · порт Excel …»
            // с двойным пробелом (#131).
            final version = snapshot.data?.version;
            final text = version == null
                ? 'порт Excel «Калькулятор фильтров 4.11»'
                : 'Версия $version · порт Excel «Калькулятор фильтров 4.11»';
            return Text(text, style: theme.textTheme.bodySmall);
          },
        ),
        const SizedBox(height: 20),
        _Section(title: 'Что нового в 2.0', items: const [
          ('Модель 2.0', 'Допустимая скорость не задаётся вручную: выводится из допустимого ΔP₀ и норм по типу пыли'),
          ('Режимы работы', 'Импульсная продувка / статический; в статике норма по пыли не применяется'),
          ('Справочники', 'Материалы (проницаемость, t_max, химстойкость) и пыль (нормы скорости) — редактируются'),
          ('Константа C', 'Фиксированное умолчание расчёта, измеренное (#36); в настройках — предельная удельная нагрузка'),
          ('Типоразмеры', 'Самопополняемая библиотека: «Сохранить размеры как типоразмер»'),
          ('Схема', 'Сечение картриджа и профиль гофры с размерами, векторная схема в PDF'),
          ('История', 'Снимок условий на момент расчёта, миграция записей 1.x, «создать на основе»'),
        ]),
        _Section(title: 'Режимы расчёта', items: const [
          ('Цилиндр β', 'Прямой: L, диаметры, β, допуски, расход → площадь, число гофр, скорость, контроль'),
          ('Цилиндр S', 'Обратный: L, диаметры, целевая площадь, расход → шаг и число гофр, фактическая площадь'),
          ('Конус β', 'Прямой для конуса (диаметры верх/низ)'),
          ('Конус S', 'Обратный для конуса'),
        ]),
        _Section(title: 'Скорость фильтрации', items: const [
          ('Норма', 'v ≤ v_доп (зелёный)'),
          ('Перегруз', 'v > v_доп (красный)'),
          ('v_доп', 'Минимум из лимита по ΔP₀ и нормы по типу пыли; потолок 1.2 м/мин'),
          ('Формула', 'v = Q/(60·A_eff) — по эффективной площади'),
        ]),
        _Section(title: 'Допущения модели', items: const [
          ('Профиль гофры', 'Треугольный: L_pleat = 2·√(H² + (W/2)²)'),
          ('Скорость', 'Считается по эффективной площади A_eff'),
          ('Сопротивление', 'Аддитивная модель: ΔP₀ = ΔP полотна + C·v'),
          ('Потолок', 'Допустимая скорость не выше 1.2 м/мин'),
          ('Цилиндр', 'Шаг W задаётся на внешнем диаметре; контроль W_in — на внутреннем'),
          ('Конус', 'Расчёт по среднему диаметру D_eff; погрешность < 0.5%'),
          ('Единицы', 'Размеры — мм, площадь — м², расход — м³/ч, скорость — м/мин'),
        ]),
        _Section(title: 'Контроль', items: const [
          ('Смыкание складок', 'W_in ≥ 2·t + g — предупреждение о смыкании у сердцевины'),
          ('Округление', 'Число гофр N округляется вниз; W и β пересчитываются в фактические'),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: _shareProgram,
              icon: const Icon(Icons.ios_share),
              label: const Text('Поделиться программой'),
            ),
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<(String, String)> items;

  const _Section({required this.title, required this.items});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: theme.textTheme.titleMedium
                ?.copyWith(color: theme.colorScheme.primary)),
        const SizedBox(height: 8),
        for (final (name, desc) in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                  width: 130,
                  child: Text(name,
                      style: const TextStyle(fontWeight: FontWeight.w600))),
              Expanded(child: Text(desc)),
            ]),
          ),
      ]),
    );
  }
}
