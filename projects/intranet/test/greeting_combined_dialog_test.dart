import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_intranet/features/intranet/public_intranet_view.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Api implements JsonApiClient {
  @override
  Future<dynamic> post(String path, {Object? body, bool authenticated = true}) async {
    if (path.endsWith('/history')) return {'items': [{'kind':'MESSAGE','message':'ยินดีต้อนรับ'}, {'kind':'LIKE'}], 'more': false, 'likeTotal': 1, 'messageTotal': 1};
    return {'items': [], 'count': 1, 'liked': false};
  }
  @override
  Future<dynamic> get(String path, {Map<String,String>? query, bool authenticated = true}) async => {};
  @override
  Future<dynamic> put(String path, {Object? body, bool authenticated = true}) async => {};
  @override
  Future<dynamic> delete(String path, {Object? body, Map<String,String>? query, bool authenticated = true}) async => {};
}

void main() {
  testWidgets('message dialog combines history, totals and composer', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PublicIntranetView(api: _Api(), data: {
      'layout': {'blocks': [{'type':'BIRTHDAY','width':4}], 'settings': {'showTopBar':false}},
      'celebrations': [{'type':'BIRTHDAY','layoutKey':'BIRTHDAY:1','companyId':1,'employeeId':2,'eventDate':'2026-11-18','allowLike':true,'allowMessage':true,'allowImage':true}],
      'celebrationLayouts': {'BIRTHDAY:1': {'fields': []}},
    }))));
    await tester.pumpAndSettle();
    expect(find.text('ประวัติ'), findsNothing);
    await tester.tap(find.text('ข้อความ 0'));
    await tester.pumpAndSettle();
    expect(find.text('ยินดีต้อนรับ'), findsOneWidget);
    expect(find.text('Like 1'), findsWidgets);
    expect(find.text('ข้อความ 1'), findsOneWidget);
    expect(find.text('ข้อความสำเร็จ'), findsOneWidget);
    expect(find.text('ส่ง'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
