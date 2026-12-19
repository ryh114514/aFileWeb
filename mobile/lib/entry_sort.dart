import 'package:flutter/material.dart';
import 'file_api.dart';

enum EntrySort {
  original('默认顺序', Icons.sort),
  name('名称 A–Z', Icons.sort_by_alpha),
  newest('修改时间 · 最新在前', Icons.arrow_downward),
  oldest('修改时间 · 最早在前', Icons.arrow_upward);

  const EntrySort(this.label, this.icon);
  final String label;
  final IconData icon;

  // Preserve the configured share order and the original search results.
  List<Entry> ordered(List<Entry> source) {
    if (this == original || source.length < 2) return source;
    return source.toList()..sort((a, b) {
      if (a.directory != b.directory) return a.directory ? -1 : 1;
      final time = switch (this) {
        newest => b.modified.compareTo(a.modified),
        oldest => a.modified.compareTo(b.modified),
        _ => 0,
      };
      if (time != 0) return time;
      final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return byName != 0 ? byName : a.path.compareTo(b.path);
    });
  }
}

class SortMenu extends StatelessWidget {
  const SortMenu({super.key, required this.order, required this.onChanged});
  final EntrySort order;
  final ValueChanged<EntrySort> onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<EntrySort>(
      tooltip: '排序',
      initialValue: order,
      icon: Icon(order.icon, semanticLabel: order.label),
      onSelected: (value) {
        if (value != order) onChanged(value);
      },
      itemBuilder: (_) => [
        for (final value in EntrySort.values)
          CheckedPopupMenuItem(
            value: value,
            checked: value == order,
            child: Text(value.label),
          ),
      ],
    );
  }
}
