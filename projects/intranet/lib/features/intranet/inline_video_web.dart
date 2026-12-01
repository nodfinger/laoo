// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;
import 'package:flutter/widgets.dart';

class IntranetInlineVideo extends StatefulWidget {
  const IntranetInlineVideo({required this.url, this.onPlayingChanged, super.key});
  final String url;
  final ValueChanged<bool>? onPlayingChanged;
  @override
  State<IntranetInlineVideo> createState() => _IntranetInlineVideoState();
}

class _IntranetInlineVideoState extends State<IntranetInlineVideo> {
  static int _sequence = 0;
  late final String _viewType;
  late final html.VideoElement _video;
  @override
  void initState() {
    super.initState();
    _viewType = 'intranet-video-${_sequence++}';
    _video = html.VideoElement()
      ..src = widget.url
      ..controls = true
      ..preload = 'auto'
      ..autoplay = false
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.backgroundColor = 'black';
    _video.onPlay.listen((_) => widget.onPlayingChanged?.call(true));
    _video.onPause.listen((_) => widget.onPlayingChanged?.call(false));
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (_) => _video);
  }

  @override
  void dispose() {
    _video.pause();
    _video.removeAttribute('src');
    _video.load();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView(viewType: _viewType);
}
