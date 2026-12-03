import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:file_picker/file_picker.dart';
import 'package:archive/archive.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

Future<void> saveAttendanceExport(
  String format,
  String title,
  List<List<String>> rows, {
  String? dateRange,
}) async {
  final bytes = await buildAttendanceFile(
    format,
    title,
    rows,
    dateRange: dateRange,
  );
  await FilePicker.platform.saveFile(fileName: '$title.$format', bytes: bytes);
}

Future<Uint8List> buildAttendanceFile(
  String format,
  String title,
  List<List<String>> rows, {
  String? dateRange,
}) async {
  final Uint8List bytes;
  if (format == 'xlsx') {
    bytes = attendanceWorkbook(rows);
  } else if (format == 'pdf') {
    final font = pw.Font.ttf(
      await rootBundle.load('assets/fonts/NotoSansThai-Variable.ttf'),
    );
    final document = pw.Document(
      theme: pw.ThemeData.withFont(base: font, bold: font),
    );
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        maxPages: rows.length + 2,
        header: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(title),
            if (dateRange != null) pw.Text('ช่วงวันที่ $dateRange'),
          ],
        ),
        build: (_) => [
          pw.TableHelper.fromTextArray(
            headers: rows.first,
            data: rows.skip(1).toList(),
            cellStyle: const pw.TextStyle(fontSize: 8),
            headerStyle: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ),
    );
    bytes = await document.save();
  } else {
    bytes = Uint8List.fromList(
      utf8.encode(
        '\uFEFF' +
            rows
                .map(
                  (row) => row
                      .map((cell) => cell.replaceAll(RegExp(r'[\t\r\n]+'), ' '))
                      .join('\t'),
                )
                .join('\r\n'),
      ),
    );
  }
  return bytes;
}

Uint8List attendanceWorkbook(List<List<String>> rows) {
  final archive = Archive();
  String xml(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
  String inline(String column, int row, Object? value) =>
      '<c r="$column$row" t="inlineStr"><is><t xml:space="preserve">${xml('${value ?? ''}')}</t></is></c>';

  final cells = StringBuffer();
  for (var i = 0; i < rows.length; i++) {
    cells.write('<row r="${i + 1}">');
    for (var j = 0; j < rows[i].length; j++) {
      cells.write(inline(String.fromCharCode(65 + j), i + 1, rows[i][j]));
    }
    cells.write('</row>');
  }
  final sheet =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<sheetData>$cells</sheetData></worksheet>';
  archive.addFile(
    ArchiveFile.string(
      '[Content_Types].xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
          '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
          '</Types>',
    ),
  );
  archive.addFile(
    ArchiveFile.string(
      '_rels/.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
          '</Relationships>',
    ),
  );
  archive.addFile(
    ArchiveFile.string(
      'xl/workbook.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
          '<sheets><sheet name="Attendance" sheetId="1" r:id="rId1"/></sheets></workbook>',
    ),
  );
  archive.addFile(
    ArchiveFile.string(
      'xl/_rels/workbook.xml.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
          '</Relationships>',
    ),
  );
  archive.addFile(ArchiveFile.string('xl/worksheets/sheet1.xml', sheet));
  return ZipEncoder().encodeBytes(archive);
}
