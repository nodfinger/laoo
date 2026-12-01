import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:laoo/core/api/api_client.dart';
import 'package:laoo/core/auth/auth_session.dart';
import 'package:laoo/core/notifications/notification_revision.dart';
import 'package:laoo/features/home/presentation/pages/my_workspace_dashboard.dart';
import 'package:laoo/features/home/presentation/pages/travel_approval_detail_dialog.dart';

class _DashboardApi extends Fake implements ApiClient {
  _DashboardApi(this.approval);
  final bool approval;
  Map settings = {};
  int revision = 1;
  bool withApprovalItem = false;
  bool multipleFavorites = false;
  bool notificationFailure = false;
  bool announcementDisplay = true;
  bool approvalHomeDisplay = true;
  final List<Map<String, dynamic>> pendingItems = [];
  int announcementLoads = 0;
  final decisions = <Map>[];

  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    switch (path) {
      case '/api/user-favorites':
        if (multipleFavorites) return [
          {'menuCode': '123', 'menuName': 'เมนูหนึ่ง'},
          {'menuCode': '124', 'menuName': 'เมนูสอง'},
          {'menuCode': '125', 'menuName': 'เมนูสาม'},
        ];
        return [
          {'menuCode': '123', 'menuName': 'เมนูทดสอบ', 'routePath': '/test'},
        ];
      case '/api/navigation/menus':
        return [
          {
            'menuGroupCode': 'group',
            'menuGroupName': 'กลุ่ม',
            'items': [
              {'menuCode': '123', 'menuName': 'เมนูทดสอบ'},
              if (multipleFavorites) ...[
                {'menuCode': '124', 'menuName': 'เมนูสอง'},
                {'menuCode': '125', 'menuName': 'เมนูสาม'},
              ],
            ],
          },
        ];
      case '/api/company/workspace-home':
        return {
          'revision': revision,
          'settings': settings,
          'approvalEnabled': approval,
        };
      case '/api/notifications':
      case '/api/notifications?unreadOnly=true&pageSize=100':
        if (notificationFailure) throw StateError('notification service unavailable');
        return {'items': [], 'announcementDisplay': announcementDisplay, 'approvalHomeDisplay': approvalHomeDisplay};
      case '/api/company/intranet/home':
        announcementLoads++;
        expect(query?['type'], 'ANNOUNCEMENT');
        return {
          'items': [
            {
              'id': 42,
              'title': 'ประกาศทดสอบ',
              'createdByName': 'สมชาย',
              'createdAt': '2026-11-20T10:30:00Z',
            },
          ],
        };
      case '/api/company/project-management/my-tasks':
        return [
          {'name': 'งานปิดแล้ว', 'status': 'COMPLETED'},
        ];
      case '/api/company/travel-claims/approval-inbox':
        return withApprovalItem
            ? [
                {
                  'id': 9,
                  'number': 'OI0009',
                  'step': 1,
                  'ownerName': 'สมชาย (ชาย)',
                  'department': 'IT',
                  'total': 1000,
                  'submittedAt': '2026-11-20T10:30:00Z',
                },
              ]
            : [];
      case '/api/company/travel-claims/my-pending-approvals':
        return pendingItems.toList();
      case '/api/company/travel-claims/9/approval-detail':
        return {
          'item': {
            'number': 'OI0009',
            'date': '2026-11-20',
            'origin': 'กรุงเทพ',
            'destination': 'อัมพวา',
            'purpose': 'ทดสอบ',
            'workPlace': 'อัมพวา',
            'start': '2026-11-20',
            'end': '2026-11-20',
            'vehicle': 'รถยนต์',
            'registration': '1234',
            'distance': 120,
            'nights': 0,
            'toll': 20,
            'parking': 0,
            'transport': 0,
            'fuel': 980,
            'lodging': 0,
            'total': 1000,
            'createdAt': '2026-11-20T09:00:00Z',
          },
          'files': [
            {'id': 1, 'name': 'เอกสาร.pdf', 'contentType': 'application/pdf'},
            {'id': 2, 'name': 'รูปแนบ.png', 'contentType': 'image/png'},
          ],
          'history': [
            {
              'code': 'SUBMITTED',
              'actor': 'สมชาย',
              'at': '2026-11-20T10:30:00Z',
            },
          ],
          'steps': [
            {'step': 1, 'name': 'ผู้อนุมัติ', 'decision': null},
          ],
        };
      default:
        throw StateError(path);
    }
  }

  @override
  Future<List<int>> getBytes(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async => base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/a2QAAAAASUVORK5CYII=',
  );

  @override
  Future<dynamic> post(String path, {Object? body, bool authenticated = true, Duration? timeout}) async {
    if (path == '/api/company/travel-claims/9/acknowledge-approval-event/77') {
      pendingItems.removeWhere((item) => item['historyId'] == 77);
      return {'acknowledged': true};
    }
    if (path == '/api/company/travel-claims/9/approval-decision' || path == '/api/company/travel-claims/9/document-action') {
      decisions.add(body as Map);
      return {'saved': true};
    }
    throw StateError(path);
  }

  @override
  Future<dynamic> put(
    String path, {
    Object? body,
    bool authenticated = true,
  }) async {
    expect(path, '/api/company/workspace-home');
    final payload = body as Map;
    expect(payload['revision'], revision);
    settings = payload['settings'] as Map;
    return {'revision': ++revision};
  }
}

void main() {
  testWidgets('home hides travel approval cards when home notification switch is off', (tester) async {
    tester.view.physicalSize = const Size(1600, 1400); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
    final api = _DashboardApi(true)..approvalHomeDisplay = false..withApprovalItem = true;
    api.pendingItems.add({'id': 8, 'number': 'OI0008', 'status': 'RETURNED'});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MyWorkspaceDashboard(api: api, session: AuthSession(
      accessToken: 'test', expiresAt: DateTime(2030), companyId: 1, userId: 1)))));
    await tester.pumpAndSettle();
    expect(find.text('การอนุมัติของฉัน'), findsNothing);
    expect(find.text('รอดำเนินการ'), findsNothing);
    api.approvalHomeDisplay = true;
    notificationRevision.value++;
    await tester.pumpAndSettle();
    expect(find.text('การอนุมัติของฉัน'), findsOneWidget);
    expect(find.text('รอดำเนินการ'), findsOneWidget);
    api.approvalHomeDisplay = false;
    notificationRevision.value++;
    await tester.pumpAndSettle();
    expect(find.text('การอนุมัติของฉัน'), findsNothing);
    expect(find.text('รอดำเนินการ'), findsNothing);
  });
  testWidgets('home hides announcements when configured off', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
    final api = _DashboardApi(false)..announcementDisplay = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MyWorkspaceDashboard(api: api, session: AuthSession(
      accessToken: 'test', expiresAt: DateTime(2030), companyId: 1, userId: 1)))));
    await tester.pumpAndSettle();
    expect(find.text('ประกาศทดสอบ'), findsNothing);
    expect(find.text('ไม่มีแจ้งเตือนสำหรับคุณ'), findsOneWidget);
  });
  testWidgets('home does not show announcements when notification settings cannot load', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
    final api = _DashboardApi(false)..notificationFailure = true;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MyWorkspaceDashboard(api: api, session: AuthSession(
      accessToken: 'test', expiresAt: DateTime(2030), companyId: 1, userId: 1)))));
    await tester.pumpAndSettle();
    expect(find.text('ประกาศทดสอบ'), findsNothing);
  });
  testWidgets('returned document links directly to its travel claim', (tester) async {
    tester.view.physicalSize = const Size(1600, 1400); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
    final api = _DashboardApi(true)..settings = {'order': ['pending', 'approval', 'shortcuts', 'notifications', 'tasks']};
    api.pendingItems.add({'id': 8, 'number': 'OI0008', 'status': 'RETURNED', 'actionBy': 'หัวหน้า', 'reason': 'แก้ไขข้อมูล'});
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => Scaffold(body: MyWorkspaceDashboard(api: api, session: AuthSession(
        accessToken: 'test', expiresAt: DateTime(2030), companyId: 1, userId: 1)))),
      GoRoute(path: '/company/my-system/travel', builder: (_, state) => Text('claim ${state.uri.queryParameters['claimId']}')),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router)); await tester.pumpAndSettle();
    await tester.tap(find.text('เบิกค่าเดินทาง')); await tester.pumpAndSettle();
    expect(find.text('ดำเนินการ'), findsOneWidget);
    await tester.tap(find.text('ดำเนินการ')); await tester.pumpAndSettle();
    expect(find.text('claim 8'), findsOneWidget);
  });
  testWidgets('pending actions show returned and acknowledge cancelled event', (tester) async {
    tester.view.physicalSize = const Size(1600, 1400); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
    final api = _DashboardApi(true)..settings = {'order': ['pending', 'approval', 'shortcuts', 'notifications', 'tasks']};
    api.pendingItems.addAll([
      {'id': 8, 'number': 'OI0008', 'status': 'RETURNED', 'actionBy': 'หัวหน้า', 'reason': 'แก้ไขข้อมูล'},
      {'id': 9, 'number': 'OI0009', 'status': 'CANCELLED', 'historyId': 77, 'actionBy': 'หัวหน้า', 'reason': 'ยกเลิกแล้ว'},
    ]);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MyWorkspaceDashboard(api: api, session: AuthSession(
      accessToken: 'test', expiresAt: DateTime(2030), companyId: 1, userId: 1)))));
    await tester.pumpAndSettle();
    expect(find.text('รอดำเนินการ'), findsOneWidget);
    expect(find.text('2 เอกสาร'), findsOneWidget);
    expect(find.text('ตีกลับ 1 เอกสาร · ยกเลิก 1 เอกสาร'), findsOneWidget);
    await tester.tap(find.text('เบิกค่าเดินทาง')); await tester.pumpAndSettle();
    expect(find.textContaining('แก้ไขข้อมูล'), findsOneWidget);
    expect(find.textContaining('ยกเลิกแล้ว'), findsOneWidget);
    await tester.tap(find.text('รับทราบ')); await tester.pumpAndSettle();
    expect(find.textContaining('ยกเลิกแล้ว'), findsNothing);
    expect(find.textContaining('แก้ไขข้อมูล'), findsOneWidget);
  });
  testWidgets('shortcut drag saves and restores user order', (tester) async {
    tester.view.physicalSize = const Size(1400, 1200); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
    final api = _DashboardApi(false)..multipleFavorites = true;
    Widget home() => MaterialApp(home: Scaffold(body: MyWorkspaceDashboard(api: api, session: AuthSession(
      accessToken: 'test', expiresAt: DateTime(2030), companyId: 1, userId: 1))));
    await tester.pumpWidget(home()); await tester.pumpAndSettle();
    final first = tester.getCenter(find.text('เมนูหนึ่ง'));
    final last = tester.getCenter(find.text('เมนูสาม'));
    await tester.drag(find.text('เมนูหนึ่ง'), last - first);
    await tester.pumpAndSettle();
    expect(api.settings['shortcutOrder'], ['124', '125', '123']);
    await tester.pumpWidget(const SizedBox()); await tester.pumpWidget(home()); await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('เมนูสอง')).dx, lessThan(tester.getTopLeft(find.text('เมนูหนึ่ง')).dx));
  });
  testWidgets('owner approval detail is read only', (tester) async {
    tester.view.physicalSize = const Size(1400, 1200); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
    final api = _DashboardApi(true);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => showDialog<void>(context: context, builder: (_) => TravelApprovalDetailDialog(
        api: api, summary: {'id': 9, 'number': 'OI0009', 'step': 1, 'allowReturn': true, 'allowCancel': true}, readOnly: true)), child: const Text('เปิด'))))));
    await tester.tap(find.text('เปิด')); await tester.pumpAndSettle();
    expect(find.text('อนุมัติ'), findsNothing);
    expect(find.text('ไม่อนุมัติ'), findsNothing);
    expect(find.text('ตีกลับ'), findsNothing);
    expect(find.text('ยกเลิกเอกสาร'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('ปิด'), findsOneWidget);
  });
  testWidgets('owner can release hold from document detail', (tester) async {
    tester.view.physicalSize = const Size(1400, 1200); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
    final api = _DashboardApi(true);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => showDialog<String>(context: context, builder: (_) => TravelApprovalDetailDialog(
        api: api, summary: {'id': 9, 'number': 'OI0009', 'status': 'HOLD', 'canResume': true}, readOnly: true)), child: const Text('เปิด'))))));
    await tester.tap(find.text('เปิด')); await tester.pumpAndSettle();
    expect(find.text('อนุมัติ'), findsNothing);
    await tester.tap(find.text('ปลด Hold')); await tester.pumpAndSettle();
    await tester.tap(find.text('ยืนยัน')); await tester.pumpAndSettle();
    expect(api.decisions.single['action'], 'RESUME');
  });
  for (final action in ['RETURN']) {
    testWidgets('document action $action requires confirmation', (tester) async {
      tester.view.physicalSize = const Size(1400, 1200); tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
      final api = _DashboardApi(true);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => showDialog<String>(context: context, builder: (_) => TravelApprovalDetailDialog(
          api: api, summary: {'id': 9, 'number': 'OI0009', 'step': 1, 'allowReturn': true, 'allowCancel': true})), child: const Text('เปิด'))))));
      await tester.tap(find.text('เปิด')); await tester.pumpAndSettle();
      if (action == 'RETURN') {
        await tester.ensureVisible(find.byType(TextField));
        await tester.enterText(find.byType(TextField), 'กรุณาแก้ไข');
      }
      expect(find.text('ยกเลิกเอกสาร'), findsNothing);
      await tester.tap(find.text('ตีกลับ')); await tester.pumpAndSettle();
      expect(api.decisions, isEmpty);
      await tester.tap(find.text('ยืนยัน')); await tester.pumpAndSettle();
      expect(api.decisions.single['action'], action);
      if (action == 'RETURN') expect(api.decisions.single['reason'], 'กรุณาแก้ไข');
    });
  }
  testWidgets('return from later step requires a restart choice', (tester) async {
    tester.view.physicalSize = const Size(1400, 1200); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
    final api = _DashboardApi(true);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => showDialog<String>(context: context, builder: (_) => TravelApprovalDetailDialog(
        api: api, summary: {'id': 9, 'number': 'OI0009', 'step': 2, 'allowReturn': true, 'returnRestartMode': 'CHOOSE'})), child: const Text('เปิด'))))));
    await tester.tap(find.text('เปิด')); await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'แก้ไข');
    await tester.tap(find.text('ตีกลับ')); await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'ยืนยัน')).onPressed, isNull);
    await tester.tap(find.byType(DropdownButtonFormField<String>)); await tester.pumpAndSettle();
    await tester.tap(find.text('ไม่ต้องย้อน').last); await tester.pumpAndSettle();
    await tester.tap(find.text('ยืนยัน')); await tester.pumpAndSettle();
    expect(api.decisions.single['returnRestartMode'], 'CONTINUE');
  });
  for (final approve in [true, false]) {
    testWidgets('decision requires confirmation: approve=$approve', (tester) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _DashboardApi(true);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => showDialog<String>(context: context, builder: (_) => TravelApprovalDetailDialog(
          api: api, summary: {'id': 9, 'number': 'OI0009', 'step': 1})), child: const Text('เปิด'))))));
      await tester.tap(find.text('เปิด'));
      await tester.pumpAndSettle();
      if (!approve) {
        await tester.ensureVisible(find.byType(TextField));
        await tester.enterText(find.byType(TextField), 'เอกสารไม่ครบ');
      }
      await tester.tap(find.text(approve ? 'อนุมัติ' : 'ไม่อนุมัติ'));
      await tester.pumpAndSettle();
      expect(find.text(approve ? 'ยืนยันอนุมัติ' : 'ยืนยันไม่อนุมัติ'), findsOneWidget);
      expect(find.textContaining('OI0009'), findsWidgets);
      expect(api.decisions, isEmpty);
      await tester.tap(find.text('ยกเลิก'));
      await tester.pumpAndSettle();
      expect(api.decisions, isEmpty);
      await tester.tap(find.text(approve ? 'อนุมัติ' : 'ไม่อนุมัติ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ยืนยัน'));
      await tester.pumpAndSettle();
      expect(api.decisions, hasLength(1));
      expect(api.decisions.single['approve'], approve);
      if (!approve) expect(api.decisions.single['reason'], 'เอกสารไม่ครบ');
    });
  }
  testWidgets(
    'approval group starts collapsed and opens details with file cards',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _DashboardApi(true)
        ..withApprovalItem = true
        ..settings = {
          'order': ['approval', 'shortcuts', 'notifications', 'tasks'],
        };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MyWorkspaceDashboard(
              api: api,
              session: AuthSession(
                accessToken: 'test',
                expiresAt: DateTime(2030),
                companyId: 1,
                userId: 1,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('เบิกค่าเดินทาง'),
        findsOneWidget,
        reason: find
            .byType(Text)
            .evaluate()
            .map((e) => (e.widget as Text).data)
            .whereType<String>()
            .join(' | '),
      );
      expect(find.text('OI0009'), findsNothing);
      await tester.tap(find.text('เบิกค่าเดินทาง'));
      await tester.pumpAndSettle();
      expect(find.textContaining('OI0009'), findsOneWidget);
      await tester.tap(find.text('ดูรายละเอียด'));
      await tester.pumpAndSettle();
      expect(find.text('ลำดับและประวัติการอนุมัติ'), findsOneWidget);
      expect(find.text('ส่งขออนุมัติ'), findsOneWidget);
      expect(find.text('เอกสาร.pdf'), findsOneWidget);
      final imageCard = find.byKey(const ValueKey('approval-attachment-2'));
      expect(find.text('รูปแนบ.png'), findsNothing);
      await tester.ensureVisible(imageCard);
      await tester.pumpAndSettle();
      await tester.tap(imageCard);
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      await tester.tap(find.text('+'));
      await tester.pumpAndSettle();
      expect(find.text('125%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  for (final approval in [true, false]) {
    testWidgets(
      'dashboard restores personal tasks, approval enabled = $approval',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final api = _DashboardApi(approval);
        final home = MaterialApp(
          home: Scaffold(
            body: MyWorkspaceDashboard(
              api: api,
              session: AuthSession(
                accessToken: 'test',
                expiresAt: DateTime(2030),
                companyId: 1,
                userId: 1,
              ),
            ),
          ),
        );
        await tester.pumpWidget(home);
        await tester.pumpAndSettle();
        expect(find.text('ประกาศทดสอบ'), findsOneWidget);
      final previousLoads = api.announcementLoads;
      notificationRevision.value++;
      await tester.pumpAndSettle();
      expect(api.announcementLoads, greaterThan(previousLoads));
        expect(find.text('เมนูลัดของฉัน'), findsOneWidget);
        expect(find.text('เมนูทดสอบ'), findsOneWidget);
        expect(find.textContaining('ผู้บันทึก สมชาย'), findsOneWidget);
        expect(find.textContaining('วันที่บันทึก'), findsOneWidget);
        expect(
          find.text('การอนุมัติของฉัน'),
          approval ? findsOneWidget : findsNothing,
        );
        expect(find.text('ยังไม่มีงานของคุณ'), findsOneWidget);
        await tester.ensureVisible(find.text('เพิ่มงานส่วนตัว'));
        await tester.tap(find.text('เพิ่มงานส่วนตัว'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'ติดตามงาน');
        await tester.tap(find.text('เพิ่มงาน'));
        await tester.pumpAndSettle();
        expect(api.revision, 2);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(home);
        await tester.pumpAndSettle();
        expect(find.text('ติดตามงาน'), findsOneWidget);
        await tester.ensureVisible(find.text('ไม่ต้องแสดงอีก'));
        await tester.tap(find.text('ไม่ต้องแสดงอีก'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ยกเลิก'));
        await tester.pumpAndSettle();
        expect(find.text('ประกาศทดสอบ'), findsOneWidget);
        await tester.tap(find.text('ไม่ต้องแสดงอีก'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ยืนยัน'));
        await tester.pumpAndSettle();
        expect(find.text('ประกาศทดสอบ'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(home);
        await tester.pumpAndSettle();
        expect(find.text('ประกาศทดสอบ'), findsNothing);
        expect(find.text('ติดตามงาน'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
