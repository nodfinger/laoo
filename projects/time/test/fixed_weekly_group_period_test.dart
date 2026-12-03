import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_time/features/rotation_patterns/fixed_weekly_group_dialog.dart';
import 'package:laoo_time/features/rotation_patterns/rotation_pattern_models.dart';
import 'package:laoo_time/features/employee_schedules/employee_schedule_repository.dart';
import 'package:laoo_time/time_feature.dart';

class PeriodApi implements JsonApiClient {
  Map? saved;
  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async => {'configured': false, 'groups': [{'id': 7, 'name': 'สำนักงาน', 'selected': false}]};
  @override
  Future<dynamic> put(
    String path, {
    Object? body,
    bool authenticated = true,
  }) async {
    saved = body as Map;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'weekly groups preview and confirm half-months and reject empty custom ranges',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = PeriodApi();
      configureTimeFeatureHost(
        ({required pageTitle, required activeMenu, required child}) =>
            MaterialApp(home: Scaffold(body: child)),
        apiClientFactory: () => api,
        apiClientDisposer: (_) {},
        errorText: (error) => 'ระบบขัดข้องชั่วคราว',
        uiTokens: TimeUiTokens(
          contentMargin: const EdgeInsets.all(16),
          cardPadding: const EdgeInsets.all(12),
          cardSpacing: 6,
          itemSpacing: 6,
          radius: 8,
          compactBreakpoint: 700,
          paginationHeight: 56,
          captionStyle: const TextStyle(fontSize: 20),
          sectionStyle: const TextStyle(fontSize: 16),
          inputStyle: const TextStyle(fontSize: 14),
          inputLabelStyle: const TextStyle(fontSize: 16),
          tableStyle: const TextStyle(fontSize: 14),
          buttonStyle: const TextStyle(fontSize: 14),
          buttonHeight: 40,
          primaryColor: const Color(0xff603bb4),
          borderColor: Colors.grey,
          backgroundColor: Colors.white,
          businessDate: DateTime(2026, 11, 26),
        ),
      );
      final pattern = RotationPattern(
        id: 1,
        code: 'W',
        name: 'คงที่รายสัปดาห์',
        effectiveFrom: DateTime(2026, 11, 30),
        days: [
          for (int i = 1; i <= 7; i++)
            RotationDay(dayNo: i, dayOff: i > 5, shiftId: i <= 5 ? 1 : null),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog(
                  context: context,
                  builder: (_) => FixedWeeklyGroupDialog(
                    pattern: pattern,
                    repository: EmployeeScheduleRepository(api),
                  ),
                ),
                child: const Text('กำหนดกลุ่ม'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('กำหนดกลุ่ม'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('เลือกกลุ่มตารางทำงาน'), findsOneWidget);
      await tester.tap(find.text('สำนักงาน'));
      await tester.pumpAndSettle();
      expect(find.text('เลือกแล้ว 1 กลุ่ม'), findsOneWidget);
      await tester.tap(find.text('ตัดงวดรายเดือน').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('กำหนดวันที่เอง').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('ลบงวด'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('บันทึกรอบคำนวณ'));
      await tester.pumpAndSettle();
      expect(find.text('กรุณาตรวจสอบช่วงวันที่ก่อนบันทึก'), findsOneWidget);
      await tester.tap(find.text('กำหนดวันที่เอง').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('แบ่งครึ่งเดือน').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('บันทึกรอบคำนวณ'));
      await tester.pumpAndSettle();
      expect(api.saved?['groupIds'], [7]);
      expect(api.saved?['period']['mode'], 'HALF_MONTH');
      expect(find.byType(FixedWeeklyGroupDialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
