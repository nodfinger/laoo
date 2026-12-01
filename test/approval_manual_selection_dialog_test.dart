import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo/features/my_system/approval_manual_selection_dialog.dart';

void main() {
  testWidgets(
    'shows document-specific history through the provided formatter',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => ApprovalManualSelectionDialog(
                    documentNumber: 'PR1',
                    employees: const [],
                    history: const [
                      {
                        'number': 'PR0',
                        'date': '2026-11-01',
                        'subject': 'วัสดุสำนักงาน',
                        'recipients': [],
                      },
                    ],
                    historySummary: (item) => 'รายการ: ${item['subject']}',
                  ),
                ),
                child: const Text('เปิด'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('เปิด'));
      await tester.pumpAndSettle();
      expect(find.text('รายการ: วัสดุสำนักงาน'), findsOneWidget);
    },
  );

  testWidgets(
    'using history requires confirmation before replacing selection',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      List<int>? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => result = await showDialog<List<int>>(
                  context: context,
                  builder: (_) => const ApprovalManualSelectionDialog(
                    documentNumber: 'T2',
                    employees: [
                      {'employeeId': 1, 'name': 'A', 'department': 'IT'},
                      {'employeeId': 2, 'name': 'B', 'department': 'IT'},
                    ],
                    history: [
                      {
                        'number': 'OLD',
                        'date': '2026-11-01',
                        'origin': 'A',
                        'destination': 'B',
                        'recipients': [
                          {'employeeId': 2, 'step': 1, 'name': 'B'},
                          {'employeeId': 1, 'step': 2, 'name': 'A'},
                        ],
                      },
                    ],
                  ),
                ),
                child: const Text('เปิด'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('เปิด'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ใช้ลำดับนี้'));
      await tester.pumpAndSettle();
      expect(find.text('ยืนยันใช้ลำดับเดิม'), findsOneWidget);
      await tester.tap(find.text('ยืนยัน'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('เลือกลำดับ'));
      await tester.pumpAndSettle();
      expect(result, [2, 1]);
    },
  );

  testWidgets('filters by department and returns the chosen approval order', (
    tester,
  ) async {
    List<int>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showDialog<List<int>>(
                context: context,
                builder: (_) => const ApprovalManualSelectionDialog(
                  documentNumber: 'T1',
                  employees: [
                    {'employeeId': 1, 'name': 'A', 'department': 'IT'},
                    {'employeeId': 2, 'name': 'B', 'department': 'บัญชี'},
                  ],
                  history: [],
                ),
              ),
              child: const Text('เปิด'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('เปิด'));
    await tester.pumpAndSettle();
    expect(find.text('IT'), findsWidgets);
    expect(find.text('B'), findsNothing);
    await tester.tap(find.text('IT').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('IT').last);
    await tester.pumpAndSettle();
    expect(find.text('B'), findsNothing);
    await tester.tap(find.text('เลือก').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('เลือกลำดับ'));
    await tester.pumpAndSettle();
    expect(result, [1]);
  });
}
