import 'dart:async';
import 'package:flutter/material.dart';
import 'file_api.dart';

String videoTime(Duration value) {
  String two(int n) => n.toString().padLeft(2, '0');
  final hours = value.inHours == 0 ? '' : '${value.inHours}:';
  return '$hours${two(value.inMinutes % 60)}:${two(value.inSeconds % 60)}';
}

class VideoCover extends StatefulWidget {
  final FileApi api;
  final Entry entry;
  const VideoCover({super.key, required this.api, required this.entry});

  @override
  State<VideoCover> createState() => _VideoCoverState();
}

class _VideoCoverState extends State<VideoCover> {
  late final Timer delay;
  VideoPreview? preview;

  @override
  void initState() {
    super.initState();
    // Avoid starting work for rows that disappear during a fast fling.
    delay = Timer(const Duration(milliseconds: 120), () async {
      final data = await widget.api.videoPreview(widget.entry);
      if (mounted && data != null) setState(() => preview = data);
    });
  }

  @override
  void dispose() {
    delay.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = preview?.cover;
    final duration = preview?.duration;
    const icon = Icon(
      Icons.play_circle_outline,
      color: Colors.white70,
      size: 26,
    );
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: ColoredBox(
          color: const Color(0xff20272b),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (image == null)
                icon
              else
                Image.memory(
                  image,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => icon,
                ),
              if (duration != null)
                Positioned(
                  bottom: 3,
                  right: 3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      child: Text(
                        videoTime(duration),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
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
