// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:typed_data';
import 'package:flutter/widgets.dart';

const supportsPdfPreview = true;
Widget correctionPdfPreview(Uint8List bytes) => _PdfPreview(bytes);

class _PdfPreview extends StatefulWidget {
  const _PdfPreview(this.bytes);
  final Uint8List bytes;
  @override
  State<_PdfPreview> createState() => _PdfPreviewState();
}

class _PdfPreviewState extends State<_PdfPreview> {
  late final url = html.Url.createObjectUrlFromBlob(
    html.Blob([widget.bytes], 'application/pdf'),
  );

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (element) {
      final frame = element as html.IFrameElement;
      frame.style.border = '0';
      frame.title = 'หลักฐานอ้างอิง';
      frame.src = url;
    },
  );

  @override
  void dispose() {
    html.Url.revokeObjectUrl(url);
    super.dispose();
  }
}
