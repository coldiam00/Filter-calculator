import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/product_card.dart';
import 'fields.dart';

/// «Есть на устройстве, нет в файле» (#201): карточки этого устройства,
/// которых нет в импортированном файле всей базы. Открывается только по
/// «Посмотреть» в итоге импорта — сам импорт ничего не удаляет.
///
/// Все галочки по умолчанию сняты: на компьютере (главная база, #174) при
/// импорте базы телефона «лишние» карточки — обычная ситуация, удалять их
/// нужно редко и осознанно. «Оставить все» — закрыть без изменений;
/// «Удалить отмеченные» — подтверждение с числом, затем экран
/// возвращает отмеченные id (удаляет вызывающий: копия → удаление).
class NotInFileScreen extends StatefulWidget {
  /// Карточки, которых нет в файле.
  final List<ProductCard> cards;

  /// «в файле с „ПК“» — откуда файл, для заголовка.
  final String fileText;

  const NotInFileScreen(
      {super.key, required this.cards, required this.fileText});

  @override
  State<NotInFileScreen> createState() => _NotInFileScreenState();
}

class _NotInFileScreenState extends State<NotInFileScreen> {
  static final _dateFmt = DateFormat('dd.MM.yyyy HH:mm');
  final _marked = <String>{};

  /// Форма карточки; неизвестная этой версии — помечена (#63).
  static String _shape(ProductCard c) {
    final shape = c.shapeEnum;
    if (shape == null) return 'недоступна в этой версии';
    final tabs = kModes.where((m) => m.shape == shape);
    return tabs.isEmpty ? '—' : tabs.first.shortTitle;
  }

  Future<void> _deleteMarked() async {
    final n = _marked.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить ${cardsAccusative(n)}?'),
        content: const Text('Перед удалением будет сделана резервная копия '
            'базы — её можно восстановить в «Настройках». Снимки удалённых '
            'карточек сохранятся в копии.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    Navigator.pop(context, Set<String>.of(_marked));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Нет в файле')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'Эти карточки есть на этом устройстве, но их нет '
            '${widget.fileText}. Отметьте те, что нужно удалить.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: widget.cards.length,
            itemBuilder: (ctx, i) {
              final c = widget.cards[i];
              return CheckboxListTile(
                value: _marked.contains(c.id),
                onChanged: (v) => setState(
                    () => v == true ? _marked.add(c.id) : _marked.remove(c.id)),
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(c.name),
                subtitle: Text('${_shape(c)} · '
                    'создана ${_dateFmt.format(c.createdAt)} · '
                    'изменена ${_dateFmt.format(c.updatedAt)}'),
              );
            },
          ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Оставить все'),
              ),
              FilledButton(
                // Ничего не отмечено — удалять нечего.
                onPressed: _marked.isEmpty ? null : _deleteMarked,
                child: const Text('Удалить отмеченные'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// «1 карточку», «3 карточки», «5 карточек» (винительный падеж).
String cardsAccusative(int n) {
  final m10 = n % 10, m100 = n % 100;
  if (m10 == 1 && m100 != 11) return '$n карточку';
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) {
    return '$n карточки';
  }
  return '$n карточек';
}

/// «На этом устройстве есть 3 карточки, которых нет в файле с „ПК“»
/// (#201). [fileText] — «в файле с „ПК“» или «в файле».
String notInFileLine(int n, String fileText) {
  final m10 = n % 10, m100 = n % 100;
  final one = m10 == 1 && m100 != 11;
  final few = m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14);
  final noun = one
      ? 'карточка'
      : few
          ? 'карточки'
          : 'карточек';
  return 'На этом устройстве есть $n $noun, ${one ? 'которой' : 'которых'} '
      'нет $fileText';
}
