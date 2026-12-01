import 'package:laoo_time/features/employee_schedules/employee_schedule_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_time/features/employee_schedules/employee_schedule_repository.dart';
import 'package:laoo_time/features/rotation_patterns/weekly_roster_dialog.dart';
import 'package:laoo_time/features/time/time_feature_host.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'selecting morning on a rotation holiday keeps the draft before saving',
    (tester) async {
      final now = DateTime.now();
      final start = DateTime(now.year, now.month + (now.day == 1 ? 0 : 1));
      SharedPreferences.setMockInitialValues({
        'time.weekly_roster.last_month': scheduleDate(start),
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1800, 1000);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _RosterApi(start);
      configureTimeFeatureHost(
        ({required pageTitle, required activeMenu, required child}) =>
            Scaffold(body: child),
        apiClientFactory: () => api,
        uiTokens: _testTokens,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WeeklyRosterDialog(
              repository: EmployeeScheduleRepository(api),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('ตาราง'));
      await tester.pumpAndSettle();
      final first = find.byKey(
        ValueKey("roster-shift/33/${scheduleDate(start)}"),
      );
      expect(
        find.byKey(ValueKey('roster-shift/34/${scheduleDate(start)}')),
        findsNothing,
      );
      expect(
        find.descendant(of: first, matching: find.text('วันหยุด')),
        findsOneWidget,
      );
      await tester.tap(first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('กะเช้า').hitTestable().last);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: first, matching: find.text('กะเช้า')),
        findsOneWidget,
      );
      expect(find.text('กะเช้า').hitTestable(), findsOneWidget);
      for (final cell in [
        '32/${scheduleDate(start)}',
        '33/${scheduleDate(start.add(const Duration(days: 1)))}',
      ]) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey('roster-shift/$cell')),
            matching: find.text('วันหยุด'),
          ),
          findsOneWidget,
        );
      }
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'บันทึก'))
            .onPressed,
        isNotNull,
      );
    },
  );
  testWidgets('full-page roster reads its menu and honors view-only access', (
    tester,
  ) async {
    final start = DateTime(DateTime.now().year + 1, 1);
    SharedPreferences.setMockInitialValues({
      'time.weekly_roster.last_month': scheduleDate(start),
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _RosterApi(start);
    configureTimeFeatureHost(
      ({required pageTitle, required activeMenu, required child}) =>
          Scaffold(body: child),
      apiClientFactory: () => api,
      uiTokens: _testTokens,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeeklyRosterDialog.page(
            repository: EmployeeScheduleRepository(api),
            title: 'Duty roster',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Roster caption'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    await tester.tap(find.text('ตาราง'));
    await tester.pumpAndSettle();
    expect(api.paths.every((p) => p.contains('/duty-roster')), isTrue);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'กำหนด').first,
          )
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });
}

class _RosterApi implements JsonApiClient {
  _RosterApi(this.start);
  final DateTime start;
  final paths = <String>[];

  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    paths.add(path);
    if (path.endsWith('/lookups')) {
      return {
        'caption': 'Roster caption',
        'canEdit': false,
        'shifts': [
          {'id': 4, 'name': 'กะเช้า', 'code': 'M'},
        ],
      };
    }
    return [
      for (final employeeId in [32, 33, 34])
        for (var index = 0; index < 7; index++)
          {
            'date': scheduleDate(start.add(Duration(days: index))),
            'employeeId': employeeId,
            'isOnDuty': employeeId != 34,
            'name': 'ทดสอบ',
            'dayOff': index <= 1,
            'overridden': false,
            'weeklyRoster': false,
            'locked': false,
          },
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _testTokens = TimeUiTokens(
  contentMargin: const EdgeInsets.all(10),
  cardPadding: const EdgeInsets.all(10),
  cardSpacing: 10,
  itemSpacing: 6,
  radius: 4,
  compactBreakpoint: 900,
  paginationHeight: 56,
  captionStyle: const TextStyle(fontSize: 18),
  sectionStyle: const TextStyle(fontSize: 16),
  inputStyle: const TextStyle(fontSize: 14),
  inputLabelStyle: const TextStyle(fontSize: 16),
  tableStyle: const TextStyle(fontSize: 14),
  buttonStyle: const TextStyle(fontSize: 13),
  buttonHeight: 48,
  primaryColor: Colors.teal,
  borderColor: Colors.grey,
  backgroundColor: Colors.white,
  businessDate: DateTime(2026, 9, 29),
);
