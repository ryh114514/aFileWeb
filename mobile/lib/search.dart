import 'package:flutter/material.dart';
import 'entry_sort.dart';
import 'file_api.dart';
import 'file_tile.dart';

class SearchPage extends StatefulWidget {
  final FileApi api;
  final String path;
  final EntrySort initialOrder;
  const SearchPage({
    super.key,
    required this.api,
    required this.path,
    this.initialOrder = EntrySort.original,
  });
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final name = TextEditingController(),
      type = TextEditingController(),
      size = TextEditingController();
  final results = <Entry>[];
  late EntrySort order = widget.initialOrder;
  List<Entry> visible = const [];
  final scroll = ScrollController();
  bool global = false, loading = false;
  int generation = 0, skipped = 0;
  String? cursor, error;
  Map<String, String>? query;

  @override
  void dispose() {
    name.dispose();
    type.dispose();
    size.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _start() {
    final value = size.text.trim().isEmpty
        ? 0.0
        : double.tryParse(size.text.trim());
    if (value == null || !value.isFinite || value < 0 || value > 8e12) {
      setState(() => error = '请填写有效的最小大小');
      return;
    }
    final ext = type.text.trim().replaceFirst(RegExp(r'^\.'), '');
    if (name.text.trim().isEmpty && ext.isEmpty && value == 0) {
      setState(() => error = '请填写文件名、扩展名或大小');
      return;
    }
    FocusScope.of(context).unfocus();
    if (scroll.hasClients) scroll.jumpTo(0);
    query = {
      'path': global ? '' : widget.path,
      'name': name.text.trim(),
      'type': ext,
      'minBytes': (value * 1048576).round().toString(),
    };
    results.clear();
    visible = const [];
    skipped = 0;
    cursor = null;
    _more();
  }

  Future<void> _more() async {
    final id = ++generation;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      // Skip empty batches without scanning further after the first results arrive.
      do {
        final page = await widget.api.search(query!, cursor);
        if (!mounted || generation != id) return;
        cursor = page.cursor;
        skipped = page.skipped;
        results.addAll(page.items);
        if (page.items.isNotEmpty) break;
      } while (cursor != null);
      setState(() {
        visible = order.ordered(results);
        loading = false;
      });
    } catch (e) {
      if (!mounted || generation != id) return;
      setState(() {
        loading = false;
        cursor = null;
        error = e is ApiError ? e.toString() : '搜索中断，请重新搜索';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('搜索文件'),
        actions: [
          SortMenu(
            order: order,
            onChanged: (value) {
              setState(() {
                order = value;
                visible = order.ordered(results);
              });
              if (scroll.hasClients) scroll.jumpTo(0);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: CustomScrollView(
          controller: scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    TextField(
                      controller: name,
                      autofocus: true,
                      onSubmitted: (_) => _start(),
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        labelText: '文件名包含',
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: type,
                            onSubmitted: (_) => _start(),
                            decoration: const InputDecoration(
                              labelText: '扩展名',
                              hintText: 'mp4',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: size,
                            onSubmitted: (_) => _start(),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: '最小 MiB',
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (widget.path.isNotEmpty)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('搜索整个共享目录'),
                        subtitle: Text(
                          global ? '全部文件' : '当前目录及子目录 · ${widget.path}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        value: global,
                        onChanged: (v) => setState(() => global = v),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: _start,
                            child: Text(loading ? '重新搜索' : '搜索'),
                          ),
                        ),
                        if (loading)
                          TextButton(
                            onPressed: () => setState(() {
                              generation++;
                              loading = false;
                              cursor = null;
                              error = '已停止搜索';
                            }),
                            child: const Text('停止'),
                          ),
                      ],
                    ),
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    if (query != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          '已找到 ${results.length} 个文件${skipped > 0 ? " · 已跳过 $skipped 项" : ""}',
                        ),
                      ),
                    if (loading) const LinearProgressIndicator(),
                  ],
                ),
              ),
            ),
            SliverList.builder(
              itemCount: visible.length,
              itemBuilder: (_, i) =>
                  FileTile(api: widget.api, entry: visible[i], showPath: true),
            ),
            if (cursor != null && !loading)
              SliverToBoxAdapter(
                child: TextButton(onPressed: _more, child: const Text('加载更多')),
              ),
            if (loading && results.isNotEmpty)
              const SliverToBoxAdapter(child: LinearProgressIndicator()),
          ],
        ),
      ),
    );
  }
}
