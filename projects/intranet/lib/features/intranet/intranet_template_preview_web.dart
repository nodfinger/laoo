// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;
import 'package:flutter/widgets.dart';

class IntranetTemplatePreview extends StatefulWidget {
  const IntranetTemplatePreview({super.key, required this.html, this.original = false});
  final String html;
  final bool original;
  @override
  State<IntranetTemplatePreview> createState() => _IntranetTemplatePreviewState();
}

class _IntranetTemplatePreviewState extends State<IntranetTemplatePreview> {
  static int _sequence = 0;
  late final String _viewType;
  late final html.IFrameElement _frame;
  @override
  void initState() {
    super.initState();
    _viewType = 'intranet-template-preview-${_sequence++}';
    final policy = widget.original
        ? "default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval' data: https://cdn.tailwindcss.com https://unpkg.com https://cdn.jsdelivr.net; style-src 'unsafe-inline' data: https://fonts.googleapis.com https://cdn.jsdelivr.net; img-src data: blob: https://placehold.co; font-src data: https://fonts.gstatic.com https://cdn.jsdelivr.net; media-src data: blob:; connect-src 'none'; form-action 'none'; base-uri 'none'"
        : "default-src 'none'; script-src 'unsafe-inline' data:; style-src 'unsafe-inline' data:; img-src data: blob:; font-src data:; media-src data: blob:; connect-src 'none'; form-action 'none'; base-uri 'none'";
    _frame = html.IFrameElement()
      ..setAttribute('sandbox', 'allow-scripts')
      ..srcdoc = '<meta http-equiv="Content-Security-Policy" content="$policy">${widget.html}'
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.border = '0';
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (_) => _frame);
  }
  @override
  void dispose() { _frame.src = 'about:blank'; super.dispose(); }
  @override
  Widget build(BuildContext context) => HtmlElementView(viewType: _viewType);
}
