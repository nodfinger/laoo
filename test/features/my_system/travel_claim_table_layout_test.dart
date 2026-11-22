import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo/features/my_system/travel_claim_table_columns.dart';

void main() {
  testWidgets('document action buttons fit the action column', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(
      width: 200,
      child: IconButtonTheme(
        data: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(32, 36), padding: EdgeInsets.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 5; i++) IconButton(onPressed: () {}, icon: const Icon(Icons.edit_outlined)),
          SizedBox(width: 32, height: 36, child: PopupMenuButton<String>(padding: EdgeInsets.zero, iconSize: 22, itemBuilder: (_) => [])),
        ]),
      ),
    ))));
    expect(tester.takeException(), isNull);
  });
  testWidgets('travel list columns remain visible in a horizontal scroll view', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(width: 600, child: DataTable(columns: [
        DataColumn(columnWidth: travelClaimIdWidth, label: Expanded(child: Text('ID'))),
        DataColumn(columnWidth: FlexColumnWidth(1.4), label: Expanded(child: Text('เลขที่เอกสาร'))),
      ], rows: [DataRow(cells: [DataCell(Text('1')), DataCell(Text('OI26110003'))])])),
    ))));
    expect(tester.getSize(find.text('เลขที่เอกสาร')).width, greaterThan(0));
    expect(tester.getSize(find.text('OI26110003')).width, greaterThan(0));
  });
}
