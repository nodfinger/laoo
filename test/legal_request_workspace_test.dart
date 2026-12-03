import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo/core/api/api_client.dart';
import 'package:laoo/features/my_system/legal_request_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fixture extends ApiClient {
  Map<String, dynamic>? saved;
  @override
  Future<dynamic> post(
    String path, {
    Object? body,
    bool authenticated = true,
    Duration? timeout,
  }) async {
    saved = body as Map<String, dynamic>;
    return {'id': 1, 'number': '202600001', 'status': 'DRAFT'};
  }

  static const groups = [
    [
      'เอกสารสำคัญกรรมการ',
      'สำเนาบัตรประชาชน คุณพลแสง แซ่เบ๊',
      'สำเนาทะเบียนบ้าน คุณพลแสง แซ่เบ๊',
      'สำเนาบัตรประชาชน คุณอมรรัตน์ เกษวิเศษ',
    ],
    [
      'เอกสารสำคัญบริษัท',
      'หนังสือรับรองบริษัท',
      '(EN) หนังสือรับรองบริษัท',
      'ใบทะเบียนภาษีมูลค่าเพิ่ม (ภพ.20)',
    ],
  ];
  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    if (path == '/api/navigation/menus') return [];
    if (path.contains('/history/')) return [];
    return {
      'items': [
        for (int g = 0; g < groups.length; g++)
          for (int i = 1; i < groups[g].length; i++)
            {
              'id': g * 10 + i,
              'groupCode': '$g',
              'groupName': groups[g][0],
              'name': groups[g][i],
            },
      ],
      'requests': [],
      'create': true,
      'edit': true,
      'approval': true,
      'pattern': 'ตามระดับตำแหน่งงาน',
    };
  }
}

void main() {
  testWidgets('คำขอเก็บรายการที่เลือกและจำนวนชุดระหว่างค้นหา', (tester) async {
    tester.view.physicalSize = const Size(1440, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final font = FontLoader('NotoSansThai')
      ..addFont(rootBundle.load('assets/fonts/NotoSansThai-Variable.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    final fixture = _Fixture();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          fontFamily: 'NotoSansThai',
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xff1694a3),
          ).copyWith(primary: const Color(0xff1694a3)),
          scaffoldBackgroundColor: const Color(0xfff5f7f9),
        ),
        home: Scaffold(body: LegalRequestWorkspace(client: fixture)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('เพิ่มคำขอ'));
    await tester.pumpAndSettle();
    expect(find.text('เลือก 0 รายการ'), findsOneWidget);
    if (const bool.fromEnvironment('CAPTURE_LEGAL_UI')) {
      await expectLater(
        find.byType(Scaffold).first,
        matchesGoldenFile(
          '../design/screenshots/actual/legal-document-request.png',
        ),
      );
    }
    await tester.tap(find.byType(Checkbox).first);
    await tester.enterText(find.byType(TextFormField).first, '3');
    await tester.enterText(
      find.widgetWithText(TextField, 'ค้นหาเอกสาร'),
      'หนังสือรับรอง',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.text('เลือก 2 รายการ'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'ค้นหาเอกสาร'), '');
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
    await tester.tap(find.byTooltip('ดูประวัติการขอ').first);
    await tester.pumpAndSettle();
    expect(find.text('ยังไม่มีประวัติการขอเอกสาร'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'ปิด'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('บันทึกแบบร่าง'),240,scrollable:find.byType(Scrollable).first);
    await tester.tap(find.text('บันทึกแบบร่าง'));
    await tester.pumpAndSettle();
    expect(fixture.saved?['lines'], [
      {'id': 1, 'quantity': 3, 'remark': ''},
      {'id': 11, 'quantity': 1, 'remark': ''},
    ]);
    expect(fixture.saved?['submit'], false);
    expect(tester.takeException(), isNull);
  });
}
