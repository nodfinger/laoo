import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_paperless/features/paperless/form_designer_page.dart';

class _DesignerApi implements JsonApiClient {
  Map<String, dynamic>? draft;
  final versions = <String>[];
  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    if (path.endsWith('/forms')) {
      return {
        'forms': [if (draft != null) draft],
        'create': true,
        'edit': true,
        'delete': true,
      };
    }
    if (path.endsWith('/1')) return draft;
    throw StateError(path);
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? body,
    bool authenticated = true,
  }) async {
    if (path.endsWith('/forms')) {
      final data = body as Map<String, dynamic>;
      draft = {
        'id': 1,
        'title': data['title'],
        'layoutJson': jsonEncode(data['layout']),
        'changeNo': 1,
        'versionNo': 0,
      };
    } else if (path.endsWith('/1/versions?changeNo=1')) {
      versions.add(draft!['layoutJson']);
      draft!['versionNo'] = 1;
      draft!['changeNo'] = 2;
    } else {
      throw StateError(path);
    }
    return draft;
  }

  @override
  Future<dynamic> put(String path, {Object? body, bool authenticated = true}) =>
      throw UnimplementedError();
  @override
  Future<dynamic> delete(
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) => throw UnimplementedError();
}

void main() {
  testWidgets(
    'designer creates, reopens and publishes a saved layout using host API',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _DesignerApi();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FormDesignerPage(
              api: () => api,
              disposeApi: (_) {},
              caption: 'ออกแบบแบบฟอร์ม',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String text) async {
        final button = find.text(text).first;
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await tap('+ ฟอร์มใหม่');
      await tap('ข้อความสั้น');
      await tap('บันทึกร่าง');
      expect(api.draft!['layoutJson'], contains('"type":"text"'));
      await tap('กลับรายการ');
      await tap('ฟอร์มใหม่');
      await tap('ประกาศรุ่นใหม่');
      await tap('ประกาศ');
      expect(api.versions.single, api.draft!['layoutJson']);
    },
  );
}
