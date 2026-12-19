import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'file_api.dart';
import 'video_cover.dart';

class VideoPage extends StatefulWidget {
  final Entry entry;
  const VideoPage({super.key, required this.entry});
  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage> {
  late final controller = VideoPlayerController.networkUrl(widget.entry.url!);
  String? error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      await controller.initialize();
      if (mounted) await controller.play();
    } catch (_) {
      if (mounted) setState(() => error = '视频无法播放，请检查网络或文件格式');
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      child: VideoPlayer(controller),
      builder: (context, v, video) {
        Widget picture;
        if (error != null || v.hasError) {
          picture = Text(
            error ?? '播放失败',
            style: const TextStyle(color: Colors.white),
          );
        } else if (!v.isInitialized) {
          picture = const CircularProgressIndicator();
        } else {
          picture = AspectRatio(aspectRatio: v.aspectRatio, child: video);
        }
        return VideoSurface(
          title: widget.entry.name,
          playing: v.isPlaying,
          picture: picture,
          controls: !v.isInitialized || v.hasError
              ? null
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    VideoProgressIndicator(
                      controller,
                      allowScrubbing: true,
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 12,
                      ),
                    ),
                    Row(
                      children: [
                        IconButton(
                          color: Colors.white,
                          onPressed: v.isPlaying
                              ? controller.pause
                              : controller.play,
                          icon: Icon(
                            v.isPlaying ? Icons.pause : Icons.play_arrow,
                          ),
                        ),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${videoTime(v.position)} / ${videoTime(v.duration)}',
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ),
                        IconButton(
                          color: Colors.white,
                          onPressed: () =>
                              controller.setVolume(v.volume == 0 ? 1 : 0),
                          icon: Icon(
                            v.volume == 0 ? Icons.volume_off : Icons.volume_up,
                          ),
                        ),
                        PopupMenuButton<double>(
                          onSelected: controller.setPlaybackSpeed,
                          itemBuilder: (_) => [
                            for (final rate in [
                              0.25,
                              0.5,
                              1.0,
                              1.5,
                              2.0,
                              3.0,
                              4.0,
                              6.0,
                            ])
                              PopupMenuItem(value: rate, child: Text('$rate×')),
                          ],
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Text(
                              '${v.playbackSpeed}×',
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
        );
      },
    );
  }
}

// Rotation only changes the layout. The parent owns the same controller throughout.
class VideoSurface extends StatefulWidget {
  final String title;
  final bool playing;
  final Widget picture;
  final Widget? controls;
  const VideoSurface({
    super.key,
    required this.title,
    required this.playing,
    required this.picture,
    required this.controls,
  });

  @override
  State<VideoSurface> createState() => _VideoSurfaceState();
}

class _VideoSurfaceState extends State<VideoSurface> {
  static const _channel = MethodChannel('app/video');
  bool full = false, shown = true;
  Timer? hide;

  void _scheduleHide() {
    hide?.cancel();
    if (full && shown && widget.playing) {
      hide = Timer(
        const Duration(seconds: 3),
        () => setState(() => shown = false),
      );
    }
  }

  @override
  void didUpdateWidget(VideoSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) {
      if (!widget.playing) shown = true;
      _scheduleHide();
    }
  }

  Future<void> _systemMode(bool enabled) async {
    final rotation = SystemChrome.setPreferredOrientations(
      enabled
          ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : [],
    );
    try {
      await _channel.invokeMethod<void>('fullscreen', enabled);
    } on MissingPluginException {
      await SystemChrome.setEnabledSystemUIMode(
        enabled ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
    }
    await rotation;
  }

  void _toggle() {
    setState(() {
      full = !full;
      shown = true;
    });
    unawaited(_systemMode(full));
    _scheduleHide();
  }

  @override
  void dispose() {
    hide?.cancel();
    if (full) unawaited(_systemMode(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final picture = Center(child: widget.picture);
    return PopScope(
      canPop: !full,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && full) _toggle();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: full
            ? null
            : AppBar(
                title: Text(widget.title),
                actions: [
                  IconButton(
                    tooltip: '横屏全屏',
                    onPressed: _toggle,
                    icon: const Icon(Icons.fullscreen),
                  ),
                ],
              ),
        body: !full
            ? SafeArea(
                child: Column(
                  children: [
                    Expanded(child: picture),
                    if (widget.controls != null) widget.controls!,
                  ],
                ),
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      setState(() => shown = !shown);
                      _scheduleHide();
                    },
                    child: picture,
                  ),
                  if (shown)
                    SafeArea(
                      child: Column(
                        children: [
                          Align(
                            alignment: Alignment.topLeft,
                            child: IconButton.filled(
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.black54,
                                foregroundColor: Colors.white,
                              ),
                              tooltip: '退出全屏',
                              onPressed: _toggle,
                              icon: const Icon(Icons.fullscreen_exit),
                            ),
                          ),
                          const Spacer(),
                          if (widget.controls != null)
                            Listener(
                              onPointerDown: (_) => hide?.cancel(),
                              onPointerUp: (_) => _scheduleHide(),
                              onPointerCancel: (_) => _scheduleHide(),
                              child: ColoredBox(
                                color: Colors.black54,
                                child: widget.controls!,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
