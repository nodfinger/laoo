import 'package:flutter/material.dart';

class IntranetTemplateMapper extends StatelessWidget {
  const IntranetTemplateMapper({super.key, required this.html, required this.sections, required this.bindings, required this.visibleSections, required this.onChanged, required this.onVisibilityChanged});
  final String html;
  final Map<String, String> sections, bindings;
  final Set<String> visibleSections;
  final ValueChanged<Map<String, String>> onChanged;
  final ValueChanged<Set<String>> onVisibilityChanged;
  @override
  Widget build(BuildContext context) => const Center(child: Text('กำหนดตำแหน่งต้นแบบได้บนเว็บ'));
}
