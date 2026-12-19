import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'video_cover.dart';
import 'video_page.dart';
import 'file_api.dart';

class FileTile extends StatelessWidget {
  final Entry entry;
  final FileApi api;
  final bool preview, showPath;
  final VoidCallback? onDirectory;
  const FileTile({
    super.key,
    required this.entry,
    required this.api,
    this.preview = false,
    this.showPath = false,
    this.onDirectory,
  });

  void _link(BuildContext context) {
    final url = entry.url.toString();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(entry.name),
        content: SingleChildScrollView(child: SelectableText(url)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: url));
              Navigator.pop(ctx);
            },
            child: const Text('复制链接'),
          ),
        ],
      ),
    );
  }

  void _open(BuildContext context) {
    if (entry.directory) {
      onDirectory?.call();
      return;
    }
    if (!entry.image && !entry.video) {
      _link(context);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => entry.video
            ? VideoPage(entry: entry)
            : Scaffold(
                backgroundColor: Colors.black,
                appBar: AppBar(title: Text(entry.name)),
                body: Center(
                  child: InteractiveViewer(maxScale: 6, child: _image()),
                ),
              ),
      ),
    );
  }

  Widget _image({int? width}) => CachedNetworkImage(
    imageUrl: entry.url.toString(),
    cacheKey: '${entry.url}#${entry.modified}',
    memCacheWidth: width,
    fit: BoxFit.contain,
    placeholder: (_, _) => const Center(child: CircularProgressIndicator()),
    errorWidget: (_, _, _) => const Center(
      child: Icon(Icons.broken_image_outlined, color: Colors.grey),
    ),
  );

  // ListTile limits its leading widget to icon height, so videos use a full row.
  Widget _videoRow(BuildContext context, String time) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return InkWell(
      onTap: () => _open(context),
      onLongPress: () => _link(context),
      child: LayoutBuilder(
        builder: (context, constraints) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: (constraints.maxWidth * 0.4).clamp(0.0, 160.0),
                child: VideoCover(key: ValueKey(entry), api: api, entry: entry),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      entry.name,
                      style: theme.textTheme.bodyLarge,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      children: [
                        Text(entry.displaySize, style: secondary),
                        Text(time, style: secondary),
                      ],
                    ),
                    if (showPath)
                      Text(
                        entry.path,
                        style: secondary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final icon = entry.directory
        ? Icons.folder_rounded
        : entry.image
        ? Icons.photo_outlined
        : Icons.insert_drive_file_outlined;
    final time = DateTime.fromMillisecondsSinceEpoch(
      entry.modified,
    ).toString().substring(0, 16);
    if (entry.video) return _videoRow(context, time);
    final detail = entry.directory ? time : '${entry.displaySize} · $time';
    return Column(
      children: [
        ListTile(
          leading: Icon(
            icon,
            color: entry.directory ? colors.primary : colors.onSurfaceVariant,
            size: 30,
          ),
          title: Text(entry.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            showPath ? '$detail\n${entry.path}' : detail,
            maxLines: showPath ? 3 : 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: entry.directory ? const Icon(Icons.chevron_right) : null,
          onTap: () => _open(context),
          onLongPress: entry.directory ? null : () => _link(context),
        ),
        if (preview && entry.image)
          InkWell(
            onTap: () => _open(context),
            child: SizedBox(
              height: 200,
              width: double.infinity,
              child: _image(width: 720),
            ),
          ),
      ],
    );
  }
}
