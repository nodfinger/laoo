import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo/features/my_system/travel_approval_confirmation_dialog.dart';

void main() {
  testWidgets('shows a separator and any-position label once per stage', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: TravelApprovalConfirmationDialog(
        number: 'T1',
        recipients: [
          {'step': 1, 'name': 'A', 'position': 'P1', 'positionName': 'Manager', 'condition': 'ANY'},
          {'step': 1, 'name': 'B', 'position': 'P2', 'positionName': 'Lead', 'condition': 'ANY'},
          {'step': 2, 'name': 'C', 'position': 'P3', 'positionName': 'Director', 'condition': 'ANY'},
        ],
      )),
    ));
    expect(find.text('อนุมัติจากตำแหน่งใดตำแหน่งหนึ่ง'), findsOneWidget);
    expect(find.byType(Divider), findsNWidgets(3));
    expect(find.text('ตำแหน่ง Manager'), findsOneWidget);
  });
}
