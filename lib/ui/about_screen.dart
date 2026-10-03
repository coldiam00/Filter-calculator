import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../share/file_delivery.dart';
import 'legend.dart';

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

/// Экран «О калькуляторе»: шапка (название, версия, «Поделиться
/// программой») и легенда величин расчёта (#137).
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  /// Версия приложения — единственный источник pubspec.yaml через
  /// package_info_plus (#131): жёсткого литерала версии в UI нет.
  late final Future<PackageInfo> _info = PackageInfo.fromPlatform();

  /// Android — «Поделиться»; Windows — ссылка в буфер обмена (#189).
  Future<void> _shareProgram() async {
    final delivery = await deliverTextToClipboard(
        text: '$kAppStoreName: $kRuStoreAppUrl',
        copiedMessage: 'Ссылка на программу скопирована в буфер обмена');
    if (mounted) showFileDeliveryResult(context, delivery);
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
        const SizedBox(height: 12),
        // Шапка — вверху и целиком (#137): кнопка не уезжает под разделы.
        SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            onPressed: _shareProgram,
            icon: const Icon(Icons.ios_share),
            label: Text(currentFileDeliveryMode == FileDeliveryMode.save
                ? 'Скопировать ссылку на программу'
                : 'Поделиться программой'),
          ),
        ),
        const SizedBox(height: 16),
        // Легенда величин (#137): разделы-гармошки, как на экране расчёта.
        for (final section in buildLegend()) _LegendTile(section: section),
      ],
    );
  }
}

/// Раздел легенды: гармошка со статьями.
class _LegendTile extends StatelessWidget {
  final LegendSection section;

  const _LegendTile({required this.section});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExpansionTile(
      title: Text(section.title,
          style: theme.textTheme.titleMedium
              ?.copyWith(color: theme.colorScheme.primary)),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final a in section.articles)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.title,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(a.origin),
                if (a.effect != null) ...[
                  const SizedBox(height: 2),
                  Text(a.effect!,
                      style: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant)),
                ],
              ],
            ),
          ),
        for (final note in section.notes)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('• $note'),
          ),
      ],
    );
  }
}
