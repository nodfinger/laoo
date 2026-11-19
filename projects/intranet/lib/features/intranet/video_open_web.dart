// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:typed_data';

Future<void> openVideoUrl(String url) async {
  final overlay = html.DivElement()..style.cssText = 'position:fixed;inset:0;z-index:99999;background:rgba(0,0,0,.9);display:flex;align-items:center;justify-content:center';
  final video = html.VideoElement()..src = url..controls = true..preload = 'metadata'..style.cssText = 'max-width:90vw;max-height:85vh';
  final close = html.ButtonElement()..text = 'ปิด'..style.cssText = 'position:absolute;top:16px;right:16px;padding:12px 24px;cursor:pointer';
  close.onClick.listen((_) { video.pause(); video.removeAttribute('src'); video.load(); overlay.remove(); });
  overlay.children.addAll([video, close]);
  html.document.body!.append(overlay);
  close.focus();
}

Future<void> openVideoBytes(List<int> bytes) async {
  final url = html.Url.createObjectUrlFromBlob(html.Blob([Uint8List.fromList(bytes)], 'video/mp4'));
  html.window.open(url, '_blank');
  Future<void>.delayed(const Duration(hours: 1), () => html.Url.revokeObjectUrl(url));
}
