import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo/features/my_system/travel_attachment_selection.dart';

void main() {
  test('accepts the size limit and reports oversized or unreadable files', () {
    PlatformFile file(String name, int size, {bool readable = true}) =>
        PlatformFile(name: name, size: size, bytes: readable ? Uint8List(1) : null);
    final result = validateTravelAttachments([
      file('พอดี.png', 2000000), file('ใหญ่.pdf', 2000001), file('อ่านไม่ได้.jpg', 10, readable: false),
    ], pendingBytes: 0);
    expect(result.accepted.map((f) => f.name), ['พอดี.png']);
    expect(result.rejected.map((f) => f.name), ['ใหญ่.pdf', 'อ่านไม่ได้.jpg']);
  });
  test('rejects files exceeding the cumulative pending limit', () {
    final result = validateTravelAttachments([
      PlatformFile(name: 'เกิน.pdf', size: 2, bytes: Uint8List(1)),
    ], pendingBytes: 19999999);
    expect(result.accepted, isEmpty);
    expect(result.rejected.single.name, 'เกิน.pdf');
  });
}
