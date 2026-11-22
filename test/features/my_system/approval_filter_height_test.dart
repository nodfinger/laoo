import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo/features/company/ocr/business_card_ocr_ui.dart';
import 'package:laoo_shared_admin_ui/laoo_shared_admin_ui.dart';
import 'package:laoo/app/theme/app_theme.dart';
import 'package:laoo/app/theme/app_theme_key.dart';

void main() {
  testWidgets('filter buttons match search input height', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: AppTheme.fromKey(AppThemeKey.green), home: Scaffold(body: Builder(builder: (context) => FilterHeightSync(
      builder: (context, key, height) => Row(children: [
        SizedBox(width: 340, height: 48, child: TextField(key: key, decoration: ocrInput(context, 'ค้นหา', icon: Icons.search))),
        FilledButton(onPressed: () {}, style: filterActionHeightStyle(48), child: const Text('ค้นหา')),
        OutlinedButton(onPressed: () {}, style: filterActionHeightStyle(48), child: const Text('ล้าง Filter')),
      ]),
    )))));
    await tester.pumpAndSettle();
    final inputHeight = tester.getSize(find.byType(InputDecorator)).height;
    final buttonHeight = tester.getSize(find.byType(FilledButton)).height;
    expect(buttonHeight, closeTo(inputHeight, 1));
    expect(tester.getSize(find.byType(OutlinedButton)).height, closeTo(inputHeight, 1));
  });
}
