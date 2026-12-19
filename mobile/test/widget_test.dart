import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:app/browser.dart';
import 'package:app/file_api.dart';
import 'package:app/entry_sort.dart';
import 'package:app/file_tile.dart';

Map<String, dynamic> item(String path, {bool directory = false}) => {
  'name': path.split('/').last,
  'path': path,
  'size': 1024,
  'modified': 0,
  'directory': directory,
  'url': directory
      ? null
      : 'files/content?path=${Uri.encodeQueryComponent(path)}',
};
http.Response jsonResponse(Object data) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), 200);

void main() {
  test(
    'time ordering keeps folders first, breaks ties and preserves the source',
    () {
      final base = serverUri('test.local');
      Entry file(String path, int time, {bool dir = false}) =>
          Entry({...item(path, directory: dir), 'modified': time}, base);
      final entries = [
        file('z/abc', 2),
        file('a/abc', 2),
        file('old', 1),
        file('folder', 0, dir: true),
      ];
      List<String> paths(EntrySort sort) =>
          sort.ordered(entries).map((e) => e.path).toList();
      expect(paths(EntrySort.newest), ['folder', 'a/abc', 'z/abc', 'old']);
      expect(paths(EntrySort.oldest), ['folder', 'old', 'a/abc', 'z/abc']);
      expect(paths(EntrySort.original), ['z/abc', 'a/abc', 'old', 'folder']);
    },
  );

  testWidgets('sort locally across refresh, cached folders and paged search', (
    tester,
  ) async {
    int calls = 0;
    final old = {...item('a.mp4'), 'modified': 1};
    final recent = {...item('z.mp4'), 'modified': 2};
    final api = FileApi(
      serverUri('test.local:11451'),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/video')) {
          return jsonResponse({'durationMs': 3200, 'cover': null});
        }
        calls++;
        if (request.url.path.endsWith('/search')) {
          final more = request.url.queryParameters['cursor'] == 'page2';
          return jsonResponse({
            'items': [more ? recent : old],
            'nextCursor': more ? null : 'page2',
            'skipped': 0,
          });
        }
        return jsonResponse([
          if (request.url.queryParameters['path'] == '')
            item('sub', directory: true),
          old,
          recent,
        ]);
      }),
    );
    addTearDown(api.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Browser(api: api, changeServer: () {}),
      ),
    );
    await tester.pumpAndSettle();
    List<String> names() => tester
        .widgetList<FileTile>(find.byType(FileTile))
        .map((t) => t.entry.name)
        .toList();
    Future<void> select(String value) async {
      await tester.tap(find.byTooltip('排序'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<EntrySort>, value),
      );
      await tester.pumpAndSettle();
    }

    await select('修改时间 · 最新在前');
    expect(names(), ['sub', 'z.mp4', 'a.mp4']);
    expect(calls, 1);
    await tester.tap(find.text('sub'));
    await tester.pumpAndSettle();
    expect(names(), ['z.mp4', 'a.mp4']);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(names(), ['sub', 'z.mp4', 'a.mp4']);
    expect(calls, 2);
    await tester.drag(find.byType(ListView), const Offset(0, 380));
    await tester.pumpAndSettle();
    expect(names(), ['sub', 'z.mp4', 'a.mp4']);
    expect(calls, 3);
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'mp4');
    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(names(), ['z.mp4', 'a.mp4']);
    await select('修改时间 · 最早在前');
    expect(names(), ['a.mp4', 'z.mp4']);
    expect(calls, 5);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await select('默认顺序');
    expect(names(), ['sub', 'a.mp4', 'z.mp4']);
    expect(calls, 5);
  });

  test('large directory uses the same URLs off the UI isolate', () async {
    final api = FileApi(
      serverUri('test.local:11451'),
      client: MockClient(
        (_) async =>
            jsonResponse(List.generate(2500, (i) => item('目录/图片 #$i.png'))),
      ),
    );
    addTearDown(api.close);
    final result = await api.list('目录');
    expect(result.length, 2500);
    expect(result.last.url!.queryParameters['path'], '目录/图片 #2499.png');
  });
  test('prefixes and special characters', () {
    final base = serverUri('https://test.local:8443/share');
    final file = Entry(item('相机/测试 #+%20.jpg'), base);
    expect(file.url!.path, '/share/files/content');
    expect(file.url!.queryParameters['path'], file.path);
    expect(file.displaySize, '1.0 KiB');
    expect(
      Entry({
        ...item('test'),
        'url': 'http://media.local/files/content?path=test',
      }, base).url!.host,
      'media.local',
    );
    expect(() => serverUri('file:///etc'), throwsFormatException);
  });

  testWidgets('browse, return from search, go up from cache and refresh', (
    tester,
  ) async {
    int rootCalls = 0;
    final api = FileApi(
      serverUri('test.local:11451'),
      client: MockClient((request) async {
        final params = request.url.queryParameters;
        if (request.url.path.endsWith('/video')) {
          return jsonResponse({'durationMs': 12000, 'cover': null});
        }
        if (request.url.path.endsWith('/search')) {
          expect(params['path'], '相机');
          expect(params['name'], 'clip');
          return jsonResponse({
            'items': [item('相机/clip.mp4')],
            'skipped': 0,
            'nextCursor': null,
          });
        }
        if (params['path'] == '相机') return jsonResponse([item('相机/one.jpg')]);
        rootCalls++;
        return jsonResponse([item('相机', directory: true)]);
      }),
    );
    addTearDown(api.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Browser(api: api, changeServer: () {}),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('相机'));
    await tester.pumpAndSettle();
    expect(find.text('one.jpg'), findsOneWidget);
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'clip');
    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    expect(find.text('clip.mp4'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('one.jpg'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('我的电脑'), findsOneWidget);
    expect(rootCalls, 1);
    await tester.drag(find.byType(ListView), const Offset(0, 380));
    await tester.pumpAndSettle();
    expect(rootCalls, 2);
  });

  testWidgets('a slow child request cannot replace the parent', (tester) async {
    final pending = Completer<http.Response>();
    final api = FileApi(
      serverUri('test.local:11451'),
      client: MockClient((request) async {
        if (request.url.queryParameters['path'] == 'slow') {
          return pending.future;
        }
        return jsonResponse([item('slow', directory: true)]);
      }),
    );
    addTearDown(api.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Browser(api: api, changeServer: () {}),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('slow'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    pending.complete(jsonResponse([item('slow/stale.txt')]));
    await tester.pumpAndSettle();
    expect(find.text('stale.txt'), findsNothing);
    expect(find.text('slow'), findsOneWidget);
  });
}
