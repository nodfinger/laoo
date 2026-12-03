import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_time/core/config/app_config.dart';
import 'package:laoo_time/time_feature.dart';
import 'package:laoo_time/features/holiday_calendars/branch_holiday_calendar_page.dart';
import 'package:laoo_time/features/leave_balances/leave_balance_page.dart';

void main() {
  test('Time reserves the approved project and screen contracts', () {
    expect(AppConfig.projectCode, 'LAOO_TIME');
    expect(AppConfig.apiBaseUrl, 'http://localhost:5080');
    expect(TimeMenuGroups.setup, '28');
    expect(TimeRoutes.all, hasLength(34));
    expect(TimeRoutes.dutyRoster.menuCode, '27005');
    expect(TimeRoutes.dutyRoster.screenType, 2);
    expect(TimeRoutes.dutyRoster.routePath, '/company/time-duty-roster');
    expect(TimeRoutes.attendanceEvents.menuCode, '25001');
    expect(TimeRoutes.attendanceEvents.screenType, 3);
    expect(TimeRoutes.attendanceResults.menuCode, '25002');
    expect(TimeRoutes.attendanceResults.screenType, 3);
    expect(TimeRoutes.shiftTemplates.menuCode, '27001');
    expect(TimeRoutes.scheduleGroups.menuCode, '27002');
    expect(TimeRoutes.rotationPatterns.menuCode, '27003');
    expect(TimeRoutes.employeeSchedules.menuCode, '27004');
    expect(TimeRoutes.employeeSettings.menuCode, '28001');
    expect(TimeRoutes.employeeSettings.screenType, 2);
    expect(TimeRoutes.systemSettings.menuCode, '28002');
    expect(TimeRoutes.systemSettings.screenType, 2);
    expect(TimeRoutes.timeCorrectionProxy.menuCode, '26001');
    expect(TimeRoutes.timeCorrectionProxy.screenType, 4);
    expect(TimeRoutes.timeApprovalInbox.menuCode, '26002');
    expect(TimeRoutes.timeApprovalInbox.screenType, 3);
    expect(TimeRoutes.onBehalfReasons.menuCode, '28003');
    expect(TimeRoutes.onBehalfReasons.screenType, 1);
    expect(TimeRoutes.adjustmentReasons.menuCode, '28004');
    expect(TimeRoutes.adjustmentReasons.screenType, 1);
    expect(TimeRoutes.holidayCalendars.menuCode, '28005');
    expect(TimeRoutes.holidayCalendars.screenType, 1);
    expect(TimeRoutes.holidayDates.menuCode, '28006');
    expect(TimeRoutes.holidayDates.screenType, 1);
    expect(TimeRoutes.branchHolidayCalendars.menuCode, '28007');
    expect(TimeRoutes.branchHolidayCalendars.screenType, 1);
    expect(TimeRoutes.branchHolidayExceptions.menuCode, '28008');
    expect(TimeRoutes.branchHolidayExceptions.screenType, 1);
    expect(TimeRoutes.leaveBalances.menuCode, '28011');
    expect(TimeRoutes.leaveBalances.screenType, 3);
    expect(TimeRoutes.myTimeCorrections.menuCode, '30001');
    expect(TimeRoutes.myTimeCorrections.screenType, 4);
    expect(TimeRoutes.myAttendanceHistory.menuCode, '30002');
    expect(TimeRoutes.myAttendanceHistory.screenType, 3);
    expect(TimeRoutes.myLeaveBalance.menuCode, '30004');
    expect(TimeRoutes.myLeaveBalance.screenType, 3);
    expect(TimeRoutes.attendancePeriodSchemes.menuCode, '29001');
    expect(TimeRoutes.attendancePeriodSchemes.screenType, 1);
    expect(TimeRoutes.attendancePeriodAssignments.menuCode, '29002');
    expect(TimeRoutes.attendancePeriodAssignments.screenType, 4);
    expect(TimeRoutes.attendancePeriods.menuCode, '29003');
    expect(TimeRoutes.attendancePeriods.screenType, 3);
    expect(TimeRoutes.attendanceSummaryReport.menuCode, '29004');
    expect(TimeRoutes.attendanceSummaryReport.screenType, 3);
    expect(TimeRoutes.implemented, hasLength(34));
    expect(buildTimeFeatureRoutes(), hasLength(34));
  });

  test(
    'attendance result repository preserves daily-result filter contract',
    () async {
      final api = _FakeAttendanceResultsApi();
      final repository = AttendanceResultsRepository(api);

      final actions = await repository.actions();
      expect(actions['menuCode'], '25002');
      expect(actions['view'], isTrue);
      final result = await repository.list(
        fromWorkDate: DateTime(2026, 9, 13),
        toWorkDate: DateTime(2026, 9, 13),
        employee: 'C1',
        statusCode: 'COMPLETE',
        patternIds: {7, 12},
        periodRanges:
            '[{"patternId":7,"start":"2026-09-01","end":"2026-09-05"},{"patternId":12,"start":"2026-09-10","end":"2026-09-15"}]',
      );
      expect(result['total'], 1);
      expect(api.lastPath, '/api/time/attendance/results');
      expect(api.lastQuery?['fromWorkDate'], '2026-09-13');
      expect(api.lastQuery?['statusCode'], 'COMPLETE');
      expect(api.lastQuery?['patternIds'], '7,12');
      expect(api.lastQuery?['periodRanges'], contains('2026-09-10'));
    },
  );

  test(
    'my attendance history keeps the logged-in employee API contract',
    () async {
      final api = _FakeMyAttendanceApi();
      final repository = MyAttendanceHistoryRepository(api);

      final actions = await repository.actions();
      expect(actions['menuCode'], '30002');
      expect(actions['view'], isTrue);
      await repository.list(
        fromWorkDate: DateTime(2026, 9, 1),
        toWorkDate: DateTime(2026, 9, 15),
        statusCode: 'COMPLETE',
      );
      expect(api.lastPath, '/api/time/my-attendance-history');
      expect(api.lastQuery?['fromWorkDate'], '2026-09-01');
      expect(api.lastQuery?['statusCode'], 'COMPLETE');
      expect(api.lastQuery?.containsKey('employeeId'), isFalse);
    },
  );

  test('attendance event repository preserves raw-data filter contract', () async {
    final api = _FakeAttendanceEventsApi();
    final repository = AttendanceEventsRepository(api);

    final actions = await repository.actions();
    expect(actions['menuCode'], '25001');
    expect(actions['view'], isTrue);

    final result = await repository.list(
      fromDateTime: DateTime(2026, 9, 13),
      toDateTime: DateTime(2026, 9, 13, 23, 59, 59),
      employee: 'C1',
      deviceCode: '1',
      sourceCode: 'TEST',
      patternIds: {7, 12},
      periodRanges:
          '[{"patternId":7,"start":"2026-09-01","end":"2026-09-05"},{"patternId":12,"start":"2026-09-10","end":"2026-09-15"}]',
    );
    expect(result['total'], 1);
    expect(api.lastPath, '/api/time/attendance/events');
    expect(api.lastQuery?['employee'], 'C1');
    expect(api.lastQuery?['deviceCode'], '1');
    expect(api.lastQuery?['sourceCode'], 'TEST');
    expect(api.lastQuery?['patternIds'], '7,12');
    expect(
      api.lastQuery?['periodRanges'],
      '[{"patternId":7,"start":"2026-09-01","end":"2026-09-05"},{"patternId":12,"start":"2026-09-10","end":"2026-09-15"}]',
    );
    expect(api.lastQuery?['pageSize'], '30');
  });

  testWidgets('Time delegates workspace composition to the Center host', (
    tester,
  ) async {
    configureTimeFeatureHost(({
      required pageTitle,
      required activeMenu,
      required child,
    }) {
      return Directionality(
        textDirection: TextDirection.ltr,
        child: Column(children: [Text('$pageTitle:$activeMenu'), child]),
      );
    });

    await tester.pumpWidget(
      buildTimeWorkspaceShell(
        pageTitle: 'Time',
        activeMenu: 'timeSystemSettings',
        child: const Text('content'),
      ),
    );

    expect(find.text('Time:timeSystemSettings'), findsOneWidget);
    expect(find.text('content'), findsOneWidget);
  });

  testWidgets('Time applies the Center floating label contract', (
    tester,
  ) async {
    late InputDecorationThemeData decorationTheme;
    configureTimeFeatureHost(
      ({required pageTitle, required activeMenu, required child}) => child,
      uiTokens: _testTimeUiTokens,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: TimeWorkspaceTheme(
          child: Builder(
            builder: (context) {
              decorationTheme = Theme.of(context).inputDecorationTheme;
              return Scaffold(
                body: Column(
                  children: [
                    const TextField(
                      decoration: InputDecoration(labelText: 'Text field'),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: 'A',
                      decoration: const InputDecoration(labelText: 'Combo box'),
                      items: const [
                        DropdownMenuItem(value: 'A', child: Text('A')),
                      ],
                      onChanged: (_) {},
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );

    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    expect(decorationTheme.floatingLabelStyle?.fontSize, 16);
    expect(decorationTheme.floatingLabelStyle?.color, Colors.green);
  });

  testWidgets('Time action dialog applies the shared popup contract', (
    tester,
  ) async {
    late InputDecorationThemeData dialogDecorationTheme;
    configureTimeFeatureHost(
      ({required pageTitle, required activeMenu, required child}) => child,
      uiTokens: _testTimeUiTokens,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TimeActionDialog(
            icon: Icons.edit_outlined,
            title: 'Action',
            content: Builder(
              builder: (context) {
                dialogDecorationTheme = Theme.of(context).inputDecorationTheme;
                return const TextField(
                  decoration: InputDecoration(labelText: 'Field'),
                );
              },
            ),
            actions: const [
              TextButton(onPressed: null, child: Text('Cancel')),
              FilledButton(onPressed: null, child: Text('Save')),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Action'), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    expect(find.byType(Divider), findsNWidgets(2));
    expect(dialogDecorationTheme.border, isA<OutlineInputBorder>());
    expect(dialogDecorationTheme.floatingLabelStyle?.fontSize, 16);
    expect(tester.getSize(find.byType(FilledButton)).height, 48);
    expect(tester.getSize(find.byType(TextButton)).height, 48);
  });
  test(
    'employee settings repository preserves paging and update contract',
    () async {
      final api = _FakeApi();
      final repository = EmployeeTimeSettingsRepository(api);

      final actions = await repository.actions();
      expect(actions.menuCode, '28001');
      expect(actions.screenType, 2);
      expect(actions.canEdit, isTrue);

      final page = await repository.list(
        search: 'EMP-01',
        isActive: true,
        requiresAttendance: false,
        page: 2,
        pageSize: 20,
      );
      expect(page.total, 1);
      expect(page.items.single.employeeCode, 'EMP-01');
      expect(page.items.single.deviceCode, 'A-100');
      expect(api.lastQuery?['requirementCode'], 'EXEMPT');

      await repository.update(
        10,
        EmployeeTimeSettingsUpdate(
          requiresAttendance: true,
          deviceCode: 'A-101',
          effectiveFrom: DateTime(2026, 9, 12),
          reason: 'ปรับตามหน้าที่งาน',
          requirementRowVersion: '0001',
          deviceCodeRowVersion: '0002',
        ),
      );
      expect(api.lastPath, '/api/time/employee-settings/10');
      expect((api.lastBody as Map)['effectiveFrom'], '2026-09-12');
    },
  );

  testWidgets('employee time settings opens the update-only action dialog', (
    tester,
  ) async {
    final api = _FakeApi();
    configureTimeFeatureHost(
      ({required pageTitle, required activeMenu, required child}) => child,
      apiClientFactory: () => api,
      messageBuilder: ({required message, required error, required onClose}) =>
          Text(message),
      pageSizeProvider: () => 20,
      uiTokens: _testTimeUiTokens,
    );

    await tester.pumpWidget(
      const MaterialApp(home: EmployeeTimeSettingsPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('พนักงาน–ลงเวลาทำงาน'), findsOneWidget);
    expect(find.textContaining('EMP-01'), findsWidgets);
    expect(find.textContaining('A-100'), findsWidgets);

    await tester.tap(find.byTooltip('แก้ไข'));
    await tester.pumpAndSettle();
    expect(find.text('แก้ไขการลงเวลาทำงาน'), findsOneWidget);
    expect(find.text('เหตุผลในการแก้ไข'), findsOneWidget);
    await tester.ensureVisible(find.text('ดูประวัติการแก้ไข'));
    await tester.tap(find.text('ดูประวัติการแก้ไข'));
    await tester.pumpAndSettle();
    expect(api.lastPath, '/api/time/employee-settings/10/history');
    expect(find.textContaining('ปรับตามหน้าที่งาน'), findsOneWidget);
    await tester.tap(find.text('ปิด').last);
    await tester.pumpAndSettle();
    expect(find.text('ยกเลิก'), findsOneWidget);
    expect(find.text('บันทึก'), findsOneWidget);
  });
  test(
    'system settings repository preserves versioned policy contract',
    () async {
      final api = _FakeSystemApi();
      final repository = TimeSystemSettingsRepository(api);

      final actions = await repository.actions();
      expect(actions.menuCode, '28002');
      expect(actions.canManageApprovalProfile, isTrue);

      final settings = await repository.get(
        effectiveDate: DateTime(2026, 9, 12),
      );
      expect(settings.defaultProfileCode, 'OWNER_OPERATED');
      expect(settings.requestPolicies['TIME_CORRECTION'], 'PROXY_ONLY');
      expect(settings.employeeWithoutLoginCount, 2);

      await repository.update(
        TimeSystemSettingsUpdate(
          effectiveFrom: DateTime(2026, 9, 12),
          defaultProfileCode: 'SEGREGATED_WORKFLOW',
          processProfiles: const {
            'LEAVE': 'DEFAULT',
            'TIME': 'OWNER_OPERATED',
            'OT': 'DEFAULT',
            'ENTITLEMENT': 'DEFAULT',
            'PERIOD': 'DEFAULT',
          },
          requestPolicies: const {
            'LEAVE_REQUEST': 'SELF_SERVICE_AND_PROXY',
            'LEAVE_CANCELLATION': 'SELF_SERVICE_AND_PROXY',
            'TIME_CORRECTION': 'PROXY_ONLY',
            'RECONFIRMATION': 'PROXY_ONLY',
          },
          defaultAttendancePeriodSchemeId: null,
          defaultHolidayCalendarId: null,
          reason: 'policy update',
          stateToken: 'STATE-1',
        ),
      );
      expect(api.lastPath, '/api/time/system-settings');
      expect((api.lastBody as Map)['stateToken'], 'STATE-1');
    },
  );

  testWidgets('system settings renders update-only policy sections', (
    tester,
  ) async {
    configureTimeFeatureHost(
      ({required pageTitle, required activeMenu, required child}) => child,
      apiClientFactory: _FakeSystemApi.new,
      messageBuilder: ({required message, required error, required onClose}) =>
          Text(message),
      uiTokens: _testTimeUiTokens,
    );

    await tester.pumpWidget(const MaterialApp(home: TimeSystemSettingsPage()));
    await tester.pumpAndSettle();

    expect(find.text('กำหนดค่าระบบเวลา'), findsWidgets);
    expect(find.text('รูปแบบการอนุมัติ'), findsOneWidget);
    expect(find.text('บันทึก'), findsOneWidget);
    expect(find.textContaining('ไม่มี Active Login'), findsOneWidget);
    expect(find.text('ยังมีพนักงานไม่มี Active Login 2 คน'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('ผู้เริ่มคำขอ'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('ผู้เริ่มคำขอ'), findsOneWidget);
    expect(find.text('ปฏิทินวันหยุดเริ่มต้น'), findsNothing);
  });

  testWidgets('system settings keeps API error description and retry visible', (
    tester,
  ) async {
    configureTimeFeatureHost(
      ({required pageTitle, required activeMenu, required child}) => child,
      apiClientFactory: _FailingSystemApi.new,
      errorText: (error) => error.toString().replaceFirst('Bad state: ', ''),
      uiTokens: _testTimeUiTokens,
    );

    await tester.pumpWidget(const MaterialApp(home: TimeSystemSettingsPage()));
    await tester.pumpAndSettle();

    expect(find.text('โหลดการตั้งค่าไม่สำเร็จ'), findsOneWidget);
    expect(find.text('รายละเอียดเพิ่มเติม: กรุณาลองใหม่'), findsOneWidget);
    expect(find.text('ลองใหม่'), findsOneWidget);
  });

  testWidgets('leave balance employee lookup filters department and nickname', (
    tester,
  ) async {
    configureTimeFeatureHost(
      ({required pageTitle, required activeMenu, required child}) => child,
      apiClientFactory: _FakeLeaveLookupApi.new,
      uiTokens: _testTimeUiTokens,
    );
    await tester.pumpWidget(
      const MaterialApp(home: LeaveBalancePage(mine: false)),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .ancestor(
            of: find.text('พนักงาน').first,
            matching: find.byType(InkWell),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('เลือกพนักงาน'), findsOneWidget);
    expect(find.text('ทดสอบหนึ่ง'), findsOneWidget);
    expect(find.text('EMP-01'), findsNothing);
    await tester.tap(find.text('ทุกแผนก'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ไอที').last);
    await tester.pumpAndSettle();
    expect(find.text('ทดสอบสอง'), findsNothing);
    await tester.enterText(find.byType(TextField).last, 'หนึ่ง');
    await tester.pumpAndSettle();
    expect(find.text('ทดสอบหนึ่ง'), findsOneWidget);
    expect(find.text('ทดสอบสอง'), findsNothing);
  });

  testWidgets('branch holidays display branch dates and create form', (
    tester,
  ) async {
    configureTimeFeatureHost(
      ({required pageTitle, required activeMenu, required child}) => child,
      apiClientFactory: _FakeBranchHolidayApi.new,
      uiTokens: _testTimeUiTokens,
    );
    await tester.pumpWidget(
      const MaterialApp(home: BranchHolidayCalendarPage()),
    );
    await tester.pumpAndSettle();
    expect(find.text('ปฏิทินวันหยุดสาขา'), findsOneWidget);
    expect(find.text('วันพ่อ'), findsOneWidget);
    expect(find.text('เสาร์'), findsOneWidget);
    expect(find.text('05/12/2026'), findsOneWidget);
    expect(find.text('คัดลอกวันหยุด'), findsOneWidget);
    expect(find.text('ประจำปี'), findsOneWidget);
    expect(find.text('ปฏิทินวันหยุด *'), findsNothing);
    await tester.tap(find.text('คัดลอกวันหยุด'));
    await tester.pumpAndSettle();
    expect(find.text('สาขาต้นแบบ *'), findsOneWidget);
    expect(find.text('คัดลอกไปสาขา *'), findsOneWidget);
    await tester.tap(find.text('ยกเลิก'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('เพิ่ม'));
    await tester.pumpAndSettle();
    expect(find.text('สาขา *'), findsOneWidget);
    expect(find.text('ชื่อวันหยุด *'), findsOneWidget);
  });
}

class _FakeLeaveLookupApi implements JsonApiClient {
  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    if (path.endsWith('/actions'))
      return {'caption': 'สิทธิ์ลาคงเหลือ', 'generate': false};
    if (path.endsWith('/lookups'))
      return {
        'employees': [
          {
            'id': 1,
            'code': 'EMP-01',
            'name': 'ทดสอบหนึ่ง',
            'nickName': 'หนึ่ง',
            'departmentId': 10,
          },
          {
            'id': 2,
            'code': 'EMP-02',
            'name': 'ทดสอบสอง',
            'nickName': 'สอง',
            'departmentId': 11,
          },
        ],
        'branches': <dynamic>[],
        'units': [
          {'id': 10, 'code': 'IT', 'name': 'ไอที', 'type': 'DEP'},
          {'id': 11, 'code': 'HR', 'name': 'บุคคล', 'type': 'DEP'},
        ],
        'leaveTypes': <dynamic>[],
      };
    return {'items': <dynamic>[], 'total': 0, 'page': 1};
  }

  @override
  Future<dynamic> put(
    String path, {
    Object? body,
    bool authenticated = true,
  }) async => null;
  @override
  Future<dynamic> post(
    String path, {
    Object? body,
    bool authenticated = true,
  }) async => null;
  @override
  Future<dynamic> delete(
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) async => null;
}

class _FakeBranchHolidayApi implements JsonApiClient {
  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    if (path.endsWith('/assignments/actions'))
      return {
        'caption': 'ปฏิทินวันหยุดสาขา',
        'screenType': 1,
        'view': true,
        'create': true,
        'edit': true,
        'delete': true,
      };
    if (path.endsWith('/branches'))
      return {
        'items': [
          {'branchId': 1, 'branchName': 'สำนักงานใหญ่'},
        ],
      };
    if (path == '/api/time/branch-holidays')
      return {
        'page': 1,
        'total': 1,
        'items': [
          {
            'id': 1,
            'branchId': 1,
            'branchName': 'สำนักงานใหญ่',
            'holidayDate': '2026-12-05',
            'holidayName': 'วันพ่อ',
            'rowVersion': '0000000000000001',
          },
        ],
      };
    return {'items': []};
  }

  @override
  Future<dynamic> put(
    String path, {
    Object? body,
    bool authenticated = true,
  }) async => null;
  @override
  Future<dynamic> post(
    String path, {
    Object? body,
    bool authenticated = true,
  }) async => null;
  @override
  Future<dynamic> delete(
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) async => null;
}

class _FakeAttendanceResultsApi implements JsonApiClient {
  String? lastPath;
  Map<String, String>? lastQuery;

  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    lastPath = path;
    lastQuery = query;
    return path.endsWith('/actions')
        ? {'menuCode': '25002', 'caption': 'ผลการลงเวลารายวัน', 'view': true}
        : {'total': 1, 'page': 1, 'pageSize': 30, 'items': const []};
  }

  @override
  Future<void> put(String path, {Object? body, bool authenticated = true}) =>
      throw UnimplementedError();
  @override
  Future<void> post(String path, {Object? body, bool authenticated = true}) =>
      throw UnimplementedError();
  @override
  Future<void> delete(
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) => throw UnimplementedError();
}

class _FakeAttendanceEventsApi implements JsonApiClient {
  String? lastPath;
  Map<String, String>? lastQuery;

  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    lastPath = path;
    lastQuery = query;
    if (path.endsWith('/actions')) {
      return {
        'menuCode': '25001',
        'caption': 'ตรวจสอบข้อมูลลงเวลา Raw',
        'screenType': 3,
        'view': true,
      };
    }
    return {'total': 1, 'page': 1, 'pageSize': 30, 'items': const []};
  }

  @override
  Future<void> put(String path, {Object? body, bool authenticated = true}) =>
      throw UnimplementedError();

  @override
  Future<void> post(String path, {Object? body, bool authenticated = true}) =>
      throw UnimplementedError();

  @override
  Future<void> delete(
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) => throw UnimplementedError();
}

class _FakeMyAttendanceApi implements JsonApiClient {
  String? lastPath;
  Map<String, String>? lastQuery;

  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    lastPath = path;
    lastQuery = query;
    return path.endsWith('/actions')
        ? {
            'menuCode': '30002',
            'caption': 'ประวัติการลงเวลาของฉัน',
            'screenType': 3,
            'view': true,
          }
        : {'total': 0, 'page': 1, 'pageSize': 30, 'items': const []};
  }

  @override
  Future<void> put(String path, {Object? body, bool authenticated = true}) =>
      throw UnimplementedError();

  @override
  Future<void> post(String path, {Object? body, bool authenticated = true}) =>
      throw UnimplementedError();

  @override
  Future<void> delete(
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) => throw UnimplementedError();
}

class _FakeApi implements JsonApiClient {
  String? lastPath;
  Map<String, String>? lastQuery;
  Object? lastBody;

  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    lastPath = path;
    lastQuery = query;
    if (path.endsWith('/10/history')) {
      return {
        'items': [
          {
            'occurredAt': '2026-09-12T03:00:00Z',
            'actorName': 'ผู้บันทึก',
            'reason': 'ปรับตามหน้าที่งาน',
          },
        ],
      };
    }
    if (path.endsWith('/actions')) {
      return {
        'menuCode': '28001',
        'caption': 'พนักงาน–ลงเวลาทำงาน',
        'screenType': 2,
        'view': true,
        'edit': true,
      };
    }
    return {
      'total': 1,
      'page': 2,
      'pageSize': 20,
      'items': [
        {
          'employeeId': 10,
          'employeeCode': 'EMP-01',
          'fullName': 'พนักงานหนึ่ง',
          'isActive': true,
          'requiresAttendance': false,
          'deviceCode': 'A-100',
          'hasActiveLogin': true,
        },
      ],
    };
  }

  @override
  Future<dynamic> put(
    String path, {
    Object? body,
    bool authenticated = true,
  }) async {
    lastPath = path;
    lastBody = body;
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? body,
    bool authenticated = true,
  }) => throw UnimplementedError();

  @override
  Future<dynamic> delete(
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) => throw UnimplementedError();
}

final _testTimeUiTokens = TimeUiTokens(
  contentMargin: EdgeInsets.all(16),
  cardPadding: EdgeInsets.all(12),
  cardSpacing: 12,
  itemSpacing: 8,
  radius: 8,
  compactBreakpoint: 700,
  paginationHeight: 56,
  captionStyle: TextStyle(fontSize: 20),
  sectionStyle: TextStyle(fontSize: 16),
  inputStyle: TextStyle(fontSize: 14),
  inputLabelStyle: TextStyle(fontSize: 16, color: Colors.green),
  tableStyle: TextStyle(fontSize: 14),
  buttonStyle: TextStyle(fontSize: 14),
  buttonHeight: 40,
  primaryColor: Colors.green,
  borderColor: Colors.grey,
  backgroundColor: Colors.white,
  businessDate: DateTime(2026, 9, 12),
);

class _FakeSystemApi implements JsonApiClient {
  String? lastPath;
  Object? lastBody;

  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    lastPath = path;
    if (path.endsWith('/actions')) {
      return {
        'menuCode': '28002',
        'caption': 'กำหนดค่าระบบเวลา',
        'screenType': 2,
        'view': true,
        'edit': true,
        'manageApprovalProfile': true,
      };
    }
    return {
      'effectiveDate': '2026-09-12',
      'defaultProfileCode': 'OWNER_OPERATED',
      'processProfiles': {
        'LEAVE': 'DEFAULT',
        'TIME': 'OWNER_OPERATED',
        'OT': 'DEFAULT',
        'ENTITLEMENT': 'DEFAULT',
        'PERIOD': 'DEFAULT',
      },
      'requestPolicies': {
        'LEAVE_REQUEST': 'SELF_SERVICE_AND_PROXY',
        'LEAVE_CANCELLATION': 'SELF_SERVICE_AND_PROXY',
        'TIME_CORRECTION': 'PROXY_ONLY',
        'RECONFIRMATION': 'PROXY_ONLY',
      },
      'activeEmployeeCount': 10,
      'employeeWithoutLoginCount': 2,
      'selfServiceReady': false,
      'stateToken': 'STATE-1',
    };
  }

  @override
  Future<dynamic> put(
    String path, {
    Object? body,
    bool authenticated = true,
  }) async {
    lastPath = path;
    lastBody = body;
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? body,
    bool authenticated = true,
  }) => throw UnimplementedError();

  @override
  Future<dynamic> delete(
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) => throw UnimplementedError();
}

class _FailingSystemApi extends _FakeSystemApi {
  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) {
    if (path.endsWith('/actions')) {
      return super.get(path, query: query, authenticated: authenticated);
    }
    throw StateError(
      'โหลดการตั้งค่าไม่สำเร็จ\nรายละเอียดเพิ่มเติม: กรุณาลองใหม่',
    );
  }
}
