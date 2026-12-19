import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

Uri serverUri(String input) {
  final raw = input.trim();
  final uri = Uri.tryParse(raw.contains('://') ? raw : 'http://$raw');
  if (uri == null ||
      !['http', 'https'].contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.host.contains(' ') ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.port <= 0 ||
      uri.port > 65535) {
    throw const FormatException('请输入有效的服务器地址');
  }
  return uri.path.endsWith('/') ? uri : uri.replace(path: '${uri.path}/');
}

class Entry {
  final String name, path;
  final bool directory;
  final int size, modified;
  final Uri? url;

  Entry(Map<String, dynamic> json, Uri base)
    : name = json['name'],
      path = json['path'],
      directory = json['directory'],
      size = json['size'],
      modified = json['modified'],
      url = json['url'] == null ? null : base.resolve(json['url']);

  String get extension => name.split('.').last.toLowerCase();
  bool get video =>
      !directory &&
      const {
        'mp4',
        'mov',
        'avi',
        'mkv',
        'webm',
        'm4v',
        'ts',
      }.contains(extension);
  bool get image =>
      !directory &&
      const {'png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'}.contains(extension);
  String get displaySize {
    double value = size.toDouble();
    for (final unit in ['B', 'KiB', 'MiB', 'GiB', 'TiB']) {
      if (value < 1024 || unit == 'TiB') {
        return '${value.toStringAsFixed(unit == 'B' ? 0 : 1)} $unit';
      }
      value /= 1024;
    }
    return '';
  }
}

class ApiError implements Exception {
  final int code;
  ApiError(this.code);
  @override
  String toString() => switch (code) {
    403 => '访问被拒绝，请检查电脑上的访问白名单',
    404 => '目录或接口不存在，请刷新上级目录或检查地址',
    410 => '搜索已过期，请重新搜索',
    502 || 504 => '电脑上的文件服务未就绪，请检查 JAR 是否启动',
    _ => '请求失败（HTTP $code）',
  };
}

typedef Results = ({List<Entry> items, String? cursor, int skipped});
typedef VideoPreview = ({Duration? duration, Uint8List? cover});

List<Entry> _readDirectory((List<int>, Uri) input) {
  final data = jsonDecode(utf8.decode(input.$1)) as List;
  return data.map((item) => Entry(item, input.$2)).toList();
}

class FileApi {
  final Uri base;
  final http.Client client;
  final _previews = <(String, int, int), Future<VideoPreview?>>{};
  FileApi(this.base, {http.Client? client}) : client = client ?? http.Client();

  Future<dynamic> _get(String action, [Map<String, String>? query]) async {
    final uri = base.resolve('files/$action').replace(queryParameters: query);
    final response = await client
        .get(uri)
        .timeout(Duration(seconds: action == 'info' ? 4 : 25));
    if (response.statusCode != 200) throw ApiError(response.statusCode);
    if (action == 'list') {
      final input = (response.bodyBytes, base);
      if (response.bodyBytes.length > 256 * 1024) {
        return compute(_readDirectory, input);
      }
      return _readDirectory(input);
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<String> info() async {
    final data = await _get('info');
    if (data is! Map || data['version'] != 2 || data['serverId'] is! String) {
      throw const FormatException('服务器版本不兼容');
    }
    return data['serverId'];
  }

  List<Entry> _entries(List data) =>
      data.map((item) => Entry(item, base)).toList();

  Future<List<Entry>> list(String path) async =>
      await _get('list', {'path': path});

  Future<Results> search(Map<String, String> filters, String? cursor) async {
    final data = await _get(
      'search',
      cursor == null ? filters : {'cursor': cursor},
    );
    return (
      items: _entries(data['items']),
      cursor: data['nextCursor'] as String?,
      skipped: data['skipped'] as int,
    );
  }

  Future<VideoPreview?> videoPreview(Entry entry) {
    final key = (entry.path, entry.modified, entry.size);
    final existing = _previews.remove(key);
    final future = existing ?? _loadPreview(entry.path);
    _previews[key] = future;
    if (existing == null) {
      future.then((preview) {
        if (preview == null && identical(_previews[key], future)) {
          _previews.remove(key);
        }
      });
    }
    if (_previews.length > 96) _previews.remove(_previews.keys.first);
    return future;
  }

  Future<VideoPreview?> _loadPreview(String path) async {
    try {
      final data = await _get('video', {'path': path});
      final ms = data['durationMs'] as int?;
      final image = data['cover'] as String?;
      return (
        duration: ms == null ? null : Duration(milliseconds: ms),
        cover: image == null ? null : base64Decode(image),
      );
    } catch (_) {
      // Broken files and older servers should not prevent playback.
      return null;
    }
  }

  void close() {
    _previews.clear();
    client.close();
  }
}
