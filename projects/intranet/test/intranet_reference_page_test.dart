import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_intranet/features/intranet/public_intranet_view.dart';

void main() {
  testWidgets('reference page shows selected data and opens login', (tester) async {
    var loggedIn = false;
    await tester.pumpWidget(MaterialApp(home: PublicIntranetView(
      onLogin: () => loggedIn = true,
      data: {
        'brand': {'title': 'Company'},
        'layout': {
          'templateMode': 'TEMPLATE',
          'templateSelection': {'revisionId': 1, 'visibleSections': ['SERVICES', 'LOGIN']},
          'blocks': [
            {'type': 'SERVICES'},
            {'type': 'LOGIN'},
          ],
        },
        'services': [
          {'name': 'Service A', 'link': 'https://example.com'},
        ],
      },
    )));
    await tester.pumpAndSettle();
    expect(find.text('Service A'), findsOneWidget);
    expect(find.text('ข่าวสาร'), findsNothing);
    await tester.tap(find.text('เข้าสู่ระบบ'));
    expect(loggedIn, isTrue);
  });

  testWidgets('reference page fits a narrow screen', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: PublicIntranetView(
      onLogin: () {},
      data: {
        'brand': {'title': 'Company'},
        'layout': {
          'templateMode': 'TEMPLATE',
          'templateSelection': {'revisionId': 1, 'visibleSections': ['NEWS', 'LOGIN']},
          'blocks': [{'type': 'NEWS', 'mode': 'SLIDER'}, {'type': 'LOGIN'}],
        },
      },
    )));
    await tester.pump();
    expect(find.text('ข่าวสารและความเคลื่อนไหว'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
