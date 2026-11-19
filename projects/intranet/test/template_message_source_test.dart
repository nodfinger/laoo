@TestOn('browser')
library;

// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:async';
import 'dart:html' as html;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('รับข้อความจาก iframe ต้นแบบ แต่ไม่รับจากหน้าต่างอื่น', () async {
    final frame = html.IFrameElement()
      ..setAttribute('sandbox', 'allow-scripts')
      ..srcdoc = '<script>parent.postMessage("template-test", "*")</script>';
    final received = Completer<html.MessageEvent>();
    final subscription = html.window.onMessage.listen((event) {
      if (event.data == 'template-test' && !received.isCompleted) received.complete(event);
    });
    html.document.body!.append(frame);
    try {
      final event = await received.future.timeout(const Duration(seconds: 10));
      final source = JSObject.fromInteropObject(event).getProperty<JSAny?>('source'.toJS);
      final frameWindow = JSObject.fromInteropObject(frame).getProperty<JSAny?>('contentWindow'.toJS);
      expect(source!.strictEquals(frameWindow).toDart, isTrue);
      expect(source.strictEquals(JSObject.fromInteropObject(html.window)).toDart, isFalse);
    } finally {
      await subscription.cancel();
      frame.remove();
    }
  });
}
