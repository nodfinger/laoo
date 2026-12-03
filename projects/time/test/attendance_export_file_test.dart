import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_time/features/attendance_events/attendance_export_file.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const data = [
    ['ชื่อพนักงาน', 'รหัสพนักงาน'],
    ['พนักงาน & ทดสอบ', '001'],
  ];
  test(
    'Excel preserves selected column order, Thai text and leading zeroes',
    () async {
      final file = await buildAttendanceFile('xlsx', 'ลงเวลา', data);
      final sheet = utf8.decode(
        ZipDecoder()
            .decodeBytes(file)
            .findFile('xl/worksheets/sheet1.xml')!
            .content,
      );
      expect(sheet, contains('พนักงาน &amp; ทดสอบ'));
      expect(
        sheet.indexOf('ชื่อพนักงาน'),
        lessThan(sheet.indexOf('รหัสพนักงาน')),
      );
      expect(sheet, contains('001'));
    },
  );
  test('UTF-8 text exports tab-separated rows', () async {
    final file = await buildAttendanceFile('txt', 'ลงเวลา', data);
    expect(file.take(3), [0xef, 0xbb, 0xbf]);
    expect(
      utf8.decode(file),
      'ชื่อพนักงาน\tรหัสพนักงาน\r\nพนักงาน & ทดสอบ\t001',
    );
  });
  test('PDF generates multiple pages using the Center Thai font', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMessageHandler('flutter/assets', (message) async {
      final key = utf8.decode(
        message!.buffer.asUint8List(
          message.offsetInBytes,
          message.lengthInBytes,
        ),
      );
      return ByteData.sublistView(await File('../../$key').readAsBytes());
    });
    addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));
    final file = await buildAttendanceFile('pdf', 'ลงเวลา', [
      data.first,
      ...List.filled(100, data.last),
    ]);
    expect(String.fromCharCodes(file.take(5)), '%PDF-');
    expect(file.length, greaterThan(1000));
  });
}
