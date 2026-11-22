import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo/features/my_system/travel_approval_confirmation_dialog.dart';

void main() {
  testWidgets('continuing approval displays the original step number', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => showDialog<bool>(context: context, builder: (_) => const TravelApprovalConfirmationDialog(
        number: 'OI123', recipients: [{'name': 'ผู้อนุมัติเดิม', 'step': 2}])), child: const Text('เปิด'))))));
    await tester.tap(find.text('เปิด')); await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    expect(find.text('ผู้อนุมัติเดิม'), findsOneWidget);
  });
  testWidgets('confirmation shows document and ordered approvers before submit', (tester) async {
    bool? result;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () async => result = await showDialog<bool>(context: context, builder: (_) => const TravelApprovalConfirmationDialog(
        number: 'OI123', recipients: [{'name': 'ผู้อนุมัติหนึ่ง'}, {'name': 'ผู้อนุมัติสอง'}])),
      child: const Text('เปิด'))))));
    await tester.tap(find.text('เปิด'));
    await tester.pumpAndSettle();
    expect(find.textContaining('OI123'), findsOneWidget);
    expect(find.text('ลำดับผู้อนุมัติ'), findsOneWidget);
    expect(find.text('ผู้อนุมัติหนึ่ง'), findsOneWidget);
    expect(find.text('ผู้อนุมัติสอง'), findsOneWidget);
    expect(tester.getTopLeft(find.text('ผู้อนุมัติหนึ่ง')).dy, lessThan(tester.getTopLeft(find.text('ผู้อนุมัติสอง')).dy));
    expect(result, isNull);
    await tester.tap(find.text('ยืนยันส่งอนุมัติ'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
