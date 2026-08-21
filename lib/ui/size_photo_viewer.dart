/// Полноэкранный просмотр фото типоразмера (#61): свайп между фото,
/// pinch-зум (InteractiveViewer), удаление с подтверждением.
///
/// Возвращает через Navigator.pop индекс удалённого фото (int) либо null,
/// если пользователь просто смотрел.
library;

import 'dart:io';

import 'package:flutter/material.dart';

class SizePhotoViewer extends StatefulWidget {
  final List<File> files;
  final int initialIndex;

  const SizePhotoViewer(
      {super.key, required this.files, required this.initialIndex});

  @override
  State<SizePhotoViewer> createState() => _SizePhotoViewerState();
}

class _SizePhotoViewerState extends State<SizePhotoViewer> {
  late final PageController _controller =
      PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить фото?'),
        content: const Text('Действие необратимо.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            style: TextButton.styleFrom(
                foregroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      Navigator.of(context).pop(_index);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${_index + 1} / ${widget.files.length}'),
        actions: [
          IconButton(
            tooltip: 'Удалить фото',
            icon: const Icon(Icons.delete_outline),
            onPressed: _delete,
          ),
        ],
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.files.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (ctx, i) => InteractiveViewer(
          maxScale: 5,
          child: Center(
            child: Image.file(
              widget.files[i],
              errorBuilder: (_, __, ___) => const Icon(
                  Icons.broken_image_outlined,
                  color: Colors.white54,
                  size: 64),
            ),
          ),
        ),
      ),
    );
  }
}
