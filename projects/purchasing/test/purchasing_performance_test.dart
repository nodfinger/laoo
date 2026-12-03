import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_purchasing/features/purchasing/purchasing_feature_host.dart';
import 'package:laoo_purchasing/features/purchasing/purchasing_performance_page.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';

class _ReportApi extends Fake implements JsonApiClient {
  @override
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    if (path != '/api/purchasing/performance') return {};
    final rows = [
      for (final owner in ['A', 'A', 'B'])
        <String, dynamic>{
          'approved': DateTime.now().toIso8601String(),
          'owner': owner,
          'ownerId': owner,
          'closed': true,
          'elapsedMs': 1,
          'limitMs': 2,
        },
    ];
    rows.first['score'] = 5;
    return {'rows': rows};
  }
}

class _Tokens extends Fake implements LaooWorkspaceUiTokens {
  @override
  Color get primaryColor => Colors.teal;
  @override
  Color get borderColor => Colors.grey;
  @override
  TextStyle get captionStyle => const TextStyle();
}

void main() {
  testWidgets(
    'time counts all items and rating percentages use evaluated items for selected employees',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      configurePurchasingFeatureHost(
        ({required pageTitle, required activeMenu, required child}) => child,
        apiClientFactory: _ReportApi.new,
        uiTokensProvider: _Tokens.new,
        detailBuilder: (_, _) => const SizedBox(),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            outlinedButtonTheme: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
                fixedSize: const Size.fromHeight(60),
              ),
            ),
          ),
          home: const Scaffold(body: PurchasingPerformancePage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('กราฟ'));
      await tester.pumpAndSettle();
      expect(find.text('5 คะแนน · 1 รายการ (100%)'), findsOneWidget);
      expect(find.text('ยังไม่มีผลประเมิน'), findsOneWidget);
      await tester.tap(find.text('เปรียบเทียบผู้รับผิดชอบ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('รวมพนักงานที่เลือก'));
      await tester.pumpAndSettle();
      expect(find.text('รวมพนักงานที่เลือก'), findsWidgets);
      expect(find.text('1 รายการ\n100.0%'), findsWidgets);
      await tester.tap(find.text('5 คะแนน').last);
      await tester.pumpAndSettle();
      expect(find.text('1 รายการ\n100.0%'), findsOneWidget);
      await tester.tap(find.text('พนักงาน'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'A'));
      await tester.pumpAndSettle();
      expect(find.text('5 คะแนน · 1 รายการ (100%)'), findsNothing);
      expect(find.text('ยังไม่มีผลประเมิน'), findsOneWidget);
      for (final type in ['กราฟแท่งแนวตั้ง (%)', 'กราฟวงกลม (%)']) {
        await tester.tap(find.byType(DropdownButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text(type).last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.text('ตาราง'));
      await tester.pumpAndSettle();
      expect(find.text('พนักงานที่แสดงกราฟ'), findsNothing);
    },
  );
}
