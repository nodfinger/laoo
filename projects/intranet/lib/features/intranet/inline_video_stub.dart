import 'package:flutter/material.dart';

class IntranetInlineVideo extends StatelessWidget {
  const IntranetInlineVideo({required this.url, this.onPlayingChanged, super.key});
  final String url;
  final ValueChanged<bool>? onPlayingChanged;
  @override
  Widget build(BuildContext context) =>
      const Center(child: Text('อุปกรณ์นี้ยังไม่รองรับการเล่นคลิปในหน้านี้'));
}
