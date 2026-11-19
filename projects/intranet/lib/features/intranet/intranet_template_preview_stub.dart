import 'package:flutter/material.dart';

class IntranetTemplatePreview extends StatelessWidget {
  const IntranetTemplatePreview({super.key, required this.html, this.original = false});
  final String html;
  final bool original;
  @override
  Widget build(BuildContext context) => const Center(child: Text('ตัวอย่างต้นแบบรองรับบนเว็บ'));
}
