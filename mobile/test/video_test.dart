import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:app/file_api.dart';
import 'package:app/file_tile.dart';
import 'package:app/video_cover.dart';
import 'package:app/video_page.dart';

void main() {
  testWidgets(
    'video rows grow with the screen and keep long search results readable',
    (tester) async {
      final api = FileApi(
        serverUri('test.local:11451'),
        client: MockClient(
          (_) async =>
              http.Response('{"durationMs":3723000,"cover":null}', 200),
        ),
      );
      addTearDown(api.close);
      const name = '很长的视频文件名 - 2026 年的旅行记录和风景合集.mp4';
      final entry = Entry({
        'name': name,
        'path': '共享目录/旅行视频/$name',
        'directory': false,
        'size': 1234567890,
        'modified': 1000,
        'url': 'files/content?path=test',
      }, api.base);
      for (final width in [320.0, 390.0, 600.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: width,
                child: FileTile(api: api, entry: entry, showPath: true),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pumpAndSettle();
        final cover = tester.getRect(find.byType(VideoCover));
        expect(cover.width, (width * 0.4).clamp(0.0, 160.0));
        expect(cover.height, greaterThanOrEqualTo(72));
        expect(cover.contains(tester.getCenter(find.text('1:02:03'))), isTrue);
        expect(tester.getTopLeft(find.text(name)).dx, greaterThan(cover.right));
        expect(find.text(entry.path), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('video metadata loads on demand and respects file versions', (
    tester,
  ) async {
    int calls = 0;
    final base = serverUri('test.local:11451');
    final api = FileApi(
      base,
      client: MockClient((request) async {
        expect(request.url.path, '/files/video');
        expect(request.url.queryParameters['path'], '目录/片 #1.mp4');
        calls++;
        return http.Response(
          jsonEncode({'durationMs': 3723000, 'cover': null}),
          200,
        );
      }),
    );
    addTearDown(api.close);
    Entry file(int modified) => Entry({
      'path': '目录/片 #1.mp4',
      'name': '片 #1.mp4',
      'directory': false,
      'size': 500,
      'url': 'files/content?path=test',
      'modified': modified,
    }, base);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FileTile(api: api, entry: file(1)),
        ),
      ),
    );
    expect(calls, 0);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(find.text('1:02:03'), findsOneWidget);
    expect(videoTime(const Duration(seconds: 72)), '01:12');
    await api.videoPreview(file(1));
    expect(calls, 1);
    await api.videoPreview(file(2));
    expect(calls, 2);
  });

  testWidgets(
    'landscape hides controls and system back restores rotation before leaving',
    (tester) async {
      const channel = MethodChannel('app/video');
      final messenger = tester.binding.defaultBinaryMessenger;
      final bars = <bool>[];
      final orientation = <List<dynamic>>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        bars.add(call.arguments as bool);
        return null;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          orientation.add(call.arguments as List);
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      await tester.pumpWidget(
        const MaterialApp(
          home: VideoSurface(
            title: 'clip',
            playing: true,
            picture: Text('frame'),
            controls: Text('controls'),
          ),
        ),
      );
      await tester.tap(find.byTooltip('横屏全屏'));
      await tester.pumpAndSettle();
      expect(bars, [true]);
      expect(orientation.single, [
        'DeviceOrientation.landscapeLeft',
        'DeviceOrientation.landscapeRight',
      ]);
      expect(find.text('clip'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('controls'), findsNothing);
      await tester.tap(find.text('frame'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('退出全屏'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(bars, [true, false]);
      expect(orientation.last, isEmpty);
      expect(find.text('clip'), findsOneWidget);
    },
  );
}
