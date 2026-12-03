// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:typed_data';

const supportsAttendanceExportPreview = true;

void openAttendanceExportPreview(Uint8List bytes, String charset) {
  final url = html.Url.createObjectUrlFromBlob(
    html.Blob([bytes], 'text/plain;charset=$charset'),
  );
  html.window.open(url, '_blank');
  Future<void>.delayed(
    const Duration(minutes: 5),
    () => html.Url.revokeObjectUrl(url),
  );
}
