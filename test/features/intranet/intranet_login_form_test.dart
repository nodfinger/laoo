import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laoo/features/auth/presentation/widgets/intranet_login_form.dart';
import 'package:laoo/core/api/api_exception.dart';

void main() {
  testWidgets('top login shows an alert for invalid credentials', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: IntranetLoginForm(
            compact: true,
            alertDuration: const Duration(seconds: 2),
            onSuccess: (_) {},
            login:
                ({
                  required username,
                  required password,
                  required rememberLogin,
                }) async => throw const ApiException(
                  message: 'Unauthorized',
                  statusCode: 401,
                ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, 'missing-user');
    await tester.enterText(find.byType(TextField).last, 'wrong-password');
    await tester.tap(find.widgetWithText(FilledButton, 'เข้าสู่ระบบ'));
    await tester.pump();
    await tester.pump();
    expect(
      find.text('ไม่พบชื่อผู้ใช้งานหรือรหัสผ่านไม่ถูกต้อง'),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 1900));
    expect(
      find.text('ไม่พบชื่อผู้ใช้งานหรือรหัสผ่านไม่ถูกต้อง'),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.text('ไม่พบชื่อผู้ใช้งานหรือรหัสผ่านไม่ถูกต้อง'), findsNothing);
  });
  testWidgets('top login uses icons and matching field and button heights', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            child: IntranetLoginForm(compact: true, onSuccess: (_) {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final fields = tester
        .widgetList<TextField>(find.byType(TextField))
        .toList();
    expect(fields.length, 2);
    for (final field in fields) {
      final border = field.decoration!.border as OutlineInputBorder;
      expect(border.borderRadius, BorderRadius.circular(4));
    }
    expect(find.byIcon(Icons.person_outline), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'เข้าสู่ระบบ'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'ลืมรหัส'), findsOneWidget);
    for (final label in ['เข้าสู่ระบบ', 'ลืมรหัส']) {
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, label),
      );
      final shape =
          button.style!.shape!.resolve(<WidgetState>{})
              as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(4));
    }
    expect(
      tester.getSize(find.byType(TextField).first).height,
      tester.getSize(find.widgetWithText(FilledButton, 'เข้าสู่ระบบ')).height,
    );
    expect(
      tester.getCenter(find.byType(TextField).first).dy,
      tester.getCenter(find.widgetWithText(FilledButton, 'เข้าสู่ระบบ')).dy,
    );
    expect(fields.first.decoration!.hintText, 'ชื่อผู้ใช้งาน');
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byType(TextField).first)
          .decoration!
          .hintText,
      isNull,
    );
  });
  testWidgets('compact login validates both required fields', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 320,
              child: IntranetLoginForm(onSuccess: (_) {}),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'เข้าสู่ระบบ'));
    await tester.pump();
    expect(find.text('กรุณาระบุชื่อผู้ใช้งาน'), findsOneWidget);
    expect(find.text('กรุณาระบุรหัสผ่าน'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
