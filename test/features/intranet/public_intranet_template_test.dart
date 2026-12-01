import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_intranet/features/intranet/intranet_public_editor.dart';
import 'package:laoo_intranet/features/intranet/public_intranet_view.dart';

class FakeApi implements JsonApiClient {
  Map<String, dynamic>? priorPublished;
  List<Map<String, int>> templates = [];
  Map<String, dynamic>? saved;
  bool published = false;
  final List<String> updates = [];
  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    if (path.endsWith('/admin')) {
      return {
        'draft': saved,
        'published': priorPublished,
        'news': [
          {
            'id': 1,
            'title': 'ข่าวบริษัท',
            'status': 'PUBLISHED',
            'target': 'ALL',
            'isPublic': false,
          },
        ],
        'holidays': [
          {
            'id': 2,
            'title': 'วันหยุดบริษัท',
            'date': '2026-12-05',
            'isPublic': false,
          },
        ],
        'newsEdit': true,
        'holidayEdit': true,
      };
    }
    if (path.endsWith('/templates')) return templates;
    return {'layout': null, 'news': <Object>[], 'holidays': <Object>[]};
  }

  @override
  Future<dynamic> put(
    String path, {
    Object? body,
    bool authenticated = true,
  }) async {
    if (path.endsWith('/draft')) saved = Map<String, dynamic>.from(body as Map);
    if (path.contains('/visibility/')) {
      updates.add('$path:${(body as Map)['isPublic']}');
    }
    return null;
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? body,
    bool authenticated = true,
  }) async {
    if (path.endsWith('/publish')) published = true;
    if (path.contains('/templates/revisions/')) return {'html': '<main></main>'};
    return null;
  }

  @override
  Future<dynamic> delete(
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) async => null;
}

void main() {
  testWidgets('HTML slots restore their own checked sections and marker positions', (tester) async {
    final api = FakeApi()
      ..templates = [{'slot': 1, 'revisionId': 4}, {'slot': 2, 'revisionId': 5}]
      ..priorPublished = {
        'templateMode': 'HTML',
        'templateSelection': {'revisionId': 4, 'visibleSections': ['NEWS'], 'bindings': {'NEWS': 'html>body>main'}},
      }
      ..saved = {'templateMode': 'CUSTOM', 'blocks': []};
    final key = GlobalKey<IntranetPublicEditorState>();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: IntranetPublicEditor(key: key, api: api, canEdit: true))));
    await tester.pumpAndSettle();
    tester.widget<DropdownButtonFormField<String>>(find.byType(DropdownButtonFormField<String>).first).onChanged!('HTML');
    await tester.pumpAndSettle();
    final state = key.currentState!;
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'ข่าวสาร')).selected, isTrue);
    expect(state.referenceBindings, {'NEWS': 'html>body>main'});
    void switchSlot(int slot) => tester.widget<DropdownButtonFormField<int>>(find.byType(DropdownButtonFormField<int>).first).onChanged!(slot);
    switchSlot(2);
    await tester.pumpAndSettle();
    expect(state.referenceSections, isEmpty);
    switchSlot(1);
    await tester.pumpAndSettle();
    expect(state.referenceSections, {'NEWS'});
    expect(state.referenceBindings['NEWS'], 'html>body>main');
    await state.save();
    await tester.pumpAndSettle();
    expect(api.saved?['templateSelections']['1']['visibleSections'], ['NEWS']);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: IntranetPublicEditor(key: key, api: api, canEdit: true))));
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'ข่าวสาร')).selected, isTrue);
    expect(key.currentState!.referenceBindings, {'NEWS': 'html>body>main'});
  });
  testWidgets('no published layout shows development message and login', (
    tester,
  ) async {
    var login = false;
    await tester.pumpWidget(
      MaterialApp(
        home: PublicIntranetView(data: const {}, onLogin: () => login = true),
      ),
    );
    expect(find.text('กำลังพัฒนา'), findsOneWidget);
    await tester.tap(find.text('เข้าสู่ระบบ'));
    expect(login, isTrue);
  });

  testWidgets('renders opted-in news and holidays on a narrow screen', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: PublicIntranetView(
          data: {
            'layout': {
              'template': 2,
              'blocks': [
                {'type': 'NEWS', 'zone': 'MAIN', 'mode': 'CARD'},
                {'type': 'HOLIDAYS', 'zone': 'SIDE'},
              ],
            },
            'news': [
              {'title': 'ข่าวตัวอย่าง', 'body': 'รายละเอียด'},
            ],
            'holidays': [
              {'name': 'วันหยุดตัวอย่าง', 'date': '2026-12-05'},
            ],
          },
        ),
      ),
    );
    expect(find.text('ข่าวตัวอย่าง'), findsOneWidget);
    expect(find.text('วันหยุดตัวอย่าง'), findsOneWidget);
    expect(find.text('05/12/2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editor saves draft before publishing', (tester) async {
    final api = FakeApi();
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: IntranetPublicEditor(api: api, canEdit: true)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('แบบ 2 หลักซ้าย แถบขวา'), findsOneWidget);
    final publish = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'เผยแพร่'),
    );
    expect(publish.onPressed, isNull);
    await tester.tap(find.text('บันทึกฉบับร่าง'));
    await tester.pumpAndSettle();
    expect(api.saved!['template'], 2);
    expect((api.saved!['blocks'] as List).length, 2);
    await tester.tap(find.text('เผยแพร่'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'เผยแพร่').last);
    await tester.pumpAndSettle();
    expect(api.published, isTrue);
  });

  testWidgets('news slider advances with visible controls', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublicIntranetView(
          data: {
            'layout': {
              'template': 1,
              'blocks': [
                {'type': 'NEWS', 'zone': 'MAIN', 'mode': 'SLIDER'},
              ],
            },
            'news': [
              {'title': 'ข่าวแรก'},
              {'title': 'ข่าวถัดไป'},
            ],
            'holidays': <Object>[],
          },
        ),
      ),
    );
    expect(find.text('ข่าวแรก'), findsOneWidget);
    await tester.tap(find.byTooltip('ข่าวถัดไป'));
    await tester.pumpAndSettle();
    expect(find.text('ข่าวถัดไป'), findsOneWidget);
    expect(find.text('2/2'), findsOneWidget);
  });

  testWidgets('editor moves a block by drag and saves its destination', (
    tester,
  ) async {
    final api = FakeApi();
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: IntranetPublicEditor(api: api, canEdit: true)),
      ),
    );
    await tester.pumpAndSettle();
    final origin = tester.getCenter(find.byKey(const ValueKey('drag_NEWS')));
    final target =
        tester.getBottomRight(find.byKey(const ValueKey('zone_SIDE'))) -
        const Offset(20, 10);
    final gesture = await tester.startGesture(origin);
    await gesture.moveTo(target);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('บันทึกฉบับร่าง'));
    await tester.pumpAndSettle();
    final saved = (api.saved!['blocks'] as List).cast<Map>();
    expect(saved.singleWhere((b) => b['type'] == 'NEWS')['zone'], 'SIDE');
  });

  testWidgets(
    'editor can select three templates and mark one news item public',
    (tester) async {
      final api = FakeApi();
      await tester.binding.setSurfaceSize(const Size(1200, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: IntranetPublicEditor(api: api, canEdit: true)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('แบบ 1 เต็มความกว้าง'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('zone_SIDE')), findsNothing);
      await tester.tap(find.text('แบบ 3 แถบซ้าย หลักขวา'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('zone_SIDE')), findsOneWidget);
      await tester.ensureVisible(find.text('ข่าวสาร').last);
      await tester.tap(find.text('ข่าวสาร').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('ข่าวบริษัท'));
      await tester.tap(find.text('ข่าวบริษัท'));
      await tester.pumpAndSettle();
      expect(
        api.updates,
        contains('/api/intranet-public/visibility/news/1:true'),
      );
    },
  );
}
