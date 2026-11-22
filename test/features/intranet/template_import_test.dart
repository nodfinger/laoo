import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_intranet/features/intranet/intranet_template_setup.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';

class _Picker extends FilePicker {
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle, String? initialDirectory, FileType type = FileType.any,
    List<String>? allowedExtensions, Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false, int compressionQuality = 0,
    bool allowMultiple = false, bool withData = false, bool withReadStream = false,
    bool lockParentWindow = false, bool readSequential = false,
  }) async {
    final bytes = Uint8List.fromList('<html></html>'.codeUnits);
    return FilePickerResult([PlatformFile(name: 'replacement.html', size: bytes.length, bytes: bytes)]);
  }
}

class _Api extends Fake implements JsonApiClient {
  var importResult = Completer<void>();

  @override
  Future<dynamic> get(String path, {Map<String, String>? query, bool authenticated = true}) async =>
      [{'slot': 2, 'fileName': 'old.html', 'hasOriginal': true}];

  @override
  Future<dynamic> post(String path, {Object? body, bool authenticated = true}) {
    expect(path, '/api/intranet-public/templates/2/import');
    return importResult.future;
  }
}

void main() {
  testWidgets('slot 2 can retry a failed replacement and disables confirm after success', (tester) async {
    FilePicker.platform = _Picker();
    final api = _Api();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: IntranetTemplateSetup(api: api, canEdit: true))));
    await tester.pumpAndSettle();
    final row = find.ancestor(of: find.text('แบบที่ 2'), matching: find.byType(Card));
    Finder button(String label) => find.descendant(of: row, matching: find.widgetWithText(OutlinedButton, label));
    bool enabled(String label) => tester.widget<OutlinedButton>(button(label)).onPressed != null;
    const confirm = 'ยืนยันนำเข้า';
    expect(enabled(confirm), isFalse);
    await tester.tap(button('เลือกไฟล์ HTML'));
    await tester.pumpAndSettle();
    await tester.tap(button(confirm));
    await tester.pump();
    expect(enabled('กำลังนำเข้า...'), isFalse);
    api.importResult.completeError(Exception('failed'));
    await tester.pumpAndSettle();
    expect(enabled(confirm), isTrue);
    api.importResult = Completer<void>();
    await tester.tap(button(confirm));
    await tester.pump();
    api.importResult.complete();
    await tester.pumpAndSettle();
    expect(enabled(confirm), isFalse);
    expect(find.text('replacement.html'), findsOneWidget);
    expect(enabled('ดูตัวอย่าง'), isTrue);
    expect(enabled('ดูไฟล์ต้นฉบับ'), isTrue);
  });
}
