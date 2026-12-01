import 'package:flutter/material.dart';

class IntranetTemplateRuntime extends StatelessWidget {
  const IntranetTemplateRuntime({super.key, required this.html, required this.data, required this.bindings, required this.visible, required this.onAction});
  final String html;
  final Map<String, dynamic> data;
  final Map<String, String> bindings;
  final Set<String> visible;
  final Future<void> Function(String, Object?) onAction;
  @override
  Widget build(BuildContext context) => const Center(child: Text('ต้นแบบ HTML รองรับบนเว็บ'));
}
