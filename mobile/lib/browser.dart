import 'package:flutter/material.dart';
import 'entry_sort.dart';
import 'file_api.dart';
import 'file_tile.dart';
import 'search.dart';

class Browser extends StatefulWidget {
  final FileApi api;
  final VoidCallback changeServer;
  const Browser({super.key, required this.api, required this.changeServer});
  @override
  State<Browser> createState() => _BrowserState();
}

class _BrowserState extends State<Browser> {
  final cache = <String, List<Entry>>{};
  final breadcrumbs = ScrollController();
  final storage = PageStorageBucket();
  int request = 0;
  String path = '';
  EntrySort order = EntrySort.original;
  List<Entry>? items;
  bool loading = false, previews = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _open('');
  }

  @override
  void dispose() {
    breadcrumbs.dispose();
    super.dispose();
  }

  Future<void> _open(String target, {bool refresh = false}) async {
    final token = ++request;
    final cached = cache.remove(target);
    if (cached != null) cache[target] = cached;
    setState(() {
      items = cached == null ? null : order.ordered(cached);
      path = target;
      loading = refresh || cached == null;
      error = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && breadcrumbs.hasClients) {
        breadcrumbs.jumpTo(breadcrumbs.position.maxScrollExtent);
      }
    });
    if (!loading) return;
    try {
      final result = await widget.api.list(target);
      if (!mounted || request != token) return;
      cache[target] = result;
      while (cache.length > 20) {
        cache.remove(cache.keys.first);
      }
      setState(() {
        items = order.ordered(result);
        loading = false;
      });
    } catch (e) {
      if (!mounted || request != token) return;
      setState(() {
        loading = false;
        error = e is ApiError ? e.toString() : '连接失败，请重试或重新连接电脑';
      });
    }
  }

  void _up() {
    final parts = path.split('/')..removeLast();
    _open(parts.join('/'));
  }

  @override
  Widget build(BuildContext context) {
    final parts = path.isEmpty ? <String>[] : path.split('/');
    final data = items ?? const <Entry>[];
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: path.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && path.isNotEmpty) _up();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: path.isEmpty ? null : BackButton(onPressed: _up),
          title: Text(
            parts.isEmpty ? '我的电脑' : parts.last,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              tooltip: '搜索',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SearchPage(
                    api: widget.api,
                    path: path,
                    initialOrder: order,
                  ),
                ),
              ),
              icon: const Icon(Icons.search),
            ),
            IconButton(
              tooltip: previews ? '紧凑列表' : '显示图片预览',
              onPressed: () => setState(() => previews = !previews),
              icon: Icon(
                previews ? Icons.view_list_outlined : Icons.image_outlined,
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (key) {
                if (key == 'refresh') {
                  _open(path, refresh: true);
                } else {
                  widget.changeServer();
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'refresh', child: Text('刷新当前目录')),
                PopupMenuItem(
                  value: 'server',
                  child: Text('重新连接 · ${widget.api.base.authority}'),
                ),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      controller: breadcrumbs,
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          TextButton.icon(
                            onPressed: () => _open(''),
                            icon: const Icon(Icons.home_outlined, size: 18),
                            label: const Text('共享目录'),
                          ),
                          for (int i = 0; i < parts.length; i++) ...[
                            const Icon(Icons.chevron_right, size: 16),
                            TextButton(
                              onPressed: () =>
                                  _open(parts.take(i + 1).join('/')),
                              child: Text(parts[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (items != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        '${data.length} 项',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ),
                  SortMenu(
                    order: order,
                    onChanged: (value) => setState(() {
                      order = value;
                      final source = cache[path];
                      if (source != null) items = order.ordered(source);
                    }),
                  ),
                ],
              ),
              if (loading)
                const LinearProgressIndicator()
              else
                const Divider(height: 1),
              if (error != null)
                ListTile(
                  title: Text(error!, style: TextStyle(color: colors.error)),
                  trailing: TextButton(
                    onPressed: () => _open(path, refresh: true),
                    child: const Text('重试'),
                  ),
                ),
              Expanded(
                child: PageStorage(
                  bucket: storage,
                  child: RefreshIndicator(
                    onRefresh: () => _open(path, refresh: true),
                    child: items == null || data.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              if (!loading && error == null)
                                const Padding(
                                  padding: EdgeInsets.only(top: 112),
                                  child: Column(
                                    children: [
                                      Icon(Icons.folder_open, size: 56),
                                      SizedBox(height: 12),
                                      Text('这个文件夹是空的'),
                                      Text('下拉刷新'),
                                    ],
                                  ),
                                ),
                            ],
                          )
                        : ListView.builder(
                            key: PageStorageKey((path, previews, order)),
                            physics: const AlwaysScrollableScrollPhysics(),
                            itemCount: data.length,
                            itemBuilder: (_, index) => FileTile(
                              api: widget.api,
                              entry: data[index],
                              preview: previews,
                              onDirectory: () => _open(data[index].path),
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
