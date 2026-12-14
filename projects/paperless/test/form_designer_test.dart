import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_paperless/features/paperless/form_layout.dart';
import 'package:laoo_paperless/features/paperless/layout_editor.dart';

void main() {
  test('reducing columns keeps field IDs and order', () {
    final c = newCard('ข้อมูล'), r = children(c, 'rows').first;
    final fields = List.generate(4, (_) => newField('text'));
    r['columns'] = 4;
    r['fields'] = List.of(fields);
    fitColumns(c, r, 2);
    final rows = children(c, 'rows');
    expect(rows.length, 2);
    expect(
      rows.expand((r) => children(r, 'fields')).map((f) => f['id']),
      fields.map((f) => f['id']),
    );
  });
  testWidgets(
    'new form has one slot and an embedded tab is removed only on confirmation',
    (tester) async {
      final model = emptyLayout();
      final c = children(model, 'cards').single;
      final r = children(c, 'rows').single;
      expect(r['columns'], 1);
      final group = newField('tabs');
      children(r, 'fields').add(group);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LayoutEditor(layout: model, changed: () {}),
            ),
          ),
        ),
      );
      final remove = find.text('ลบแท็บ');
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.text('ปิด'));
      await tester.pumpAndSettle();
      expect(children(r, 'fields'), contains(group));
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.text('ลบ'));
      await tester.pumpAndSettle();
      expect(children(r, 'fields'), isEmpty);
    },
  );
  testWidgets(
    'mobile preview loads lookup controls and accepts search and multiple selections',
    (tester) async {
      final layout = emptyLayout();
      final row = children(children(layout, 'cards').single, 'rows').single;
      final checklist = newField('checklist');
      final combo = newField('select')..['source'] = checklist['source'];
      row['columns'] = 2;
      children(row, 'fields').addAll([combo, checklist]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 390,
                child: LayoutEditor(
                  layout: layout,
                  changed: () {},
                  preview: true,
                  loadChoices: (_) async => [
                    {'itemID': 1, 'itemName': 'ThinkPad', 'itemCode': 'P1'},
                    {'itemID': 2, 'itemName': 'Monitor', 'itemCode': 'P2'},
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('ค้นหา'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('P1 — ThinkPad'));
      await tester.pumpAndSettle();
      for (final tile in find.byType(CheckboxListTile).evaluate().toList()) {
        await tester.tap(find.byWidget(tile.widget));
        await tester.pumpAndSettle();
      }
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .every((w) => w.value == true),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('sum updates immediately for typing and numeric keypad', (
    tester,
  ) async {
    final layout = emptyLayout();
    final row = children(children(layout, 'cards').single, 'rows').single;
    final a = newField('number')..['name'] = 'จำนวน A';
    final b = newField('boundedNumber')..['name'] = 'จำนวน B';
    final sum = newField('sum')..['sources'] = [a['id'], b['id']];
    row['columns'] = 3;
    children(row, 'fields').addAll([a, b, sum]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LayoutEditor(layout: layout, changed: () {}, preview: true),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byKey(ValueKey<String>(a['id'])), '10');
    await tester.enterText(find.byKey(ValueKey<String>(b['id'])), '2');
    await tester.pump();
    expect(find.text('12'), findsOneWidget);
    await tester.enterText(find.byKey(ValueKey<String>(a['id'])), '15');
    await tester.pump();
    expect(find.text('17'), findsOneWidget);
    await tester.tap(find.byTooltip('เปิดแป้นตัวเลข').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('เริ่มใหม่'));
    await tester.tap(find.text('8'));
    await tester.tap(find.text('ตกลง'));
    await tester.pumpAndSettle();
    expect(find.text('10'), findsOneWidget);
    await tester.enterText(find.byKey(ValueKey<String>(b['id'])), '');
    await tester.pump();
    expect(find.text('—'), findsOneWidget);
  });
}
