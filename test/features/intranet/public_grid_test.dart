import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_intranet/features/intranet/intranet_public_grid.dart';
import 'package:laoo_intranet/features/intranet/public_intranet_view.dart';

void main() {
  testWidgets(
    'slider hides the details button when there is no detail or link',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PublicIntranetView(
            data: {
              'layout': {
                'blocks': [
                  {
                    'type': 'NEWS',
                    'mode': 'SLIDER',
                    'width': 4,
                    'showTextOverlay': true,
                  },
                ],
              },
              'news': [
                {'title': 'Headline only'},
              ],
            },
          ),
        ),
      );
      expect(find.text('Headline only'), findsOneWidget);
      expect(find.text('อ่านรายละเอียด'), findsNothing);
    },
  );
  testWidgets('homepage preview fits a narrow editor area', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              height: 300,
              child: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(size: const Size(320, 300)),
                  child: PublicIntranetView(
                    preview: true,
                    data: {
                      'layout': {
                        'blocks': [],
                        'settings': {
                          'showTopBar': true,
                          'showMessage': true,
                          'messageLines': [
                            {'text': 'Hello', 'size': 18},
                            {'text': '', 'size': 15},
                            {'text': '', 'size': 15},
                          ],
                          'backgroundColor': '#F5F8F6',
                          'textColor': '#20312B',
                          'buttonColor': '#147955',
                          'buttonTextColor': '#FFFFFF',
                          'topBarHeight': 64,
                        },
                      },
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Hello'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('homepage settings control banner, top bar and button colors', (
    tester,
  ) async {
    Widget view(bool showTop) => MaterialApp(
      home: PublicIntranetView(
        topLoginBuilder: (context) =>
            FilledButton(onPressed: () {}, child: const Text('top sign in')),
        data: {
          'layout': {
            'blocks': [],
            'settings': {
              'showTopBar': showTop,
              'showMessage': true,
              'messageLines': [
                {'text': 'Line one', 'size': 16},
                {'text': 'Line two', 'size': 24},
                {'text': 'Line three', 'size': 14},
              ],
              'backgroundColor': '#EFEFEF',
              'textColor': '#123456',
              'buttonColor': '#AD1234',
              'buttonTextColor': '#FFFFFF',
              'topText': 'ติดต่อฝ่าย IT',
              'topTextSize': 18,
              'topBackgroundColor': '#ABCDEF',
              'topTextColor': '#442211',
              'topBarHeight': 100,
            },
          },
        },
      ),
    );
    await tester.pumpWidget(view(true));
    expect(find.text('top sign in'), findsOneWidget);
    expect(find.text('Line two'), findsOneWidget);
    expect(find.text('ติดต่อฝ่าย IT'), findsOneWidget);
    expect(tester.widget<Text>(find.text('ติดต่อฝ่าย IT')).style!.fontSize, 18);
    expect(
      tester.widget<Text>(find.text('ติดต่อฝ่าย IT')).style!.color,
      const Color(0xFF442211),
    );
    expect(
      tester.widget<Text>(find.text('ติดต่อฝ่าย IT')).textAlign,
      TextAlign.right,
    );
    expect(tester.widget<AppBar>(find.byType(AppBar)).shape, isNull);
    expect(
      tester.getTopRight(find.text('ติดต่อฝ่าย IT')).dx,
      lessThan(tester.getTopLeft(find.text('top sign in')).dx),
    );
    expect(
      tester.widget<AppBar>(find.byType(AppBar)).backgroundColor,
      const Color(0xFFABCDEF),
    );
    expect(tester.widget<AppBar>(find.byType(AppBar)).toolbarHeight, 100);
    expect(tester.widget<Text>(find.text('Line two')).style!.fontSize, 24);
    final themedContext = tester.element(find.text('top sign in'));
    expect(
      Theme.of(themedContext).colorScheme.primary,
      const Color(0xFFAD1234),
    );
    expect(
      Theme.of(tester.element(find.text('Line two'))).scaffoldBackgroundColor,
      const Color(0xFFEFEFEF),
    );
    await tester.pumpWidget(view(false));
    expect(find.text('top sign in'), findsNothing);
    expect(find.text('ติดต่อฝ่าย IT'), findsNothing);
    expect(find.text('Line two'), findsOneWidget);
  });
  testWidgets('slider overlay displays news text only when enabled', (
    tester,
  ) async {
    Widget view(bool enabled) => MaterialApp(
      home: PublicIntranetView(
        data: {
          'layout': {
            'blocks': [
              {
                'type': 'NEWS',
                'mode': 'SLIDER',
                'width': 4,
                'showTextOverlay': enabled,
              },
            ],
          },
          'news': [
            {'title': 'News title', 'body': 'News description'},
          ],
        },
      ),
    );
    await tester.pumpWidget(view(false));
    expect(find.text('News title'), findsNothing);
    await tester.pumpWidget(view(true));
    expect(find.text('News title'), findsOneWidget);
    expect(find.text('News description'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'อ่านรายละเอียด'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('News description'),
      ),
      findsOneWidget,
    );
  });
  testWidgets('news slider advances at configured seconds and wraps', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublicIntranetView(
          data: {
            'layout': {
              'blocks': [
                {'type': 'NEWS', 'mode': 'SLIDER', 'width': 4},
              ],
            },
            'news': [
              {'title': 'one', 'sliderSeconds': 2},
              {'title': 'two', 'sliderSeconds': 3},
            ],
          },
        ),
      ),
    );
    double currentPage() =>
        tester.widget<PageView>(find.byType(PageView)).controller!.page!;
    expect(currentPage(), 0);
    await tester.pump(const Duration(seconds: 1));
    expect(currentPage(), 0);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(currentPage(), 1);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 300));
    expect(currentPage(), 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('header preview reflects changes immediately', (tester) async {
    Widget preview(String title, String background, String foreground) =>
        MaterialApp(
          home: Scaffold(
            body: IntranetCardHeader(
              block: {
                'type': 'NEWS',
                'headerText': title,
                'headerBackground': background,
                'headerForeground': foreground,
              },
            ),
          ),
        );
    await tester.pumpWidget(preview('ข่าว', '#16805F', '#FFFFFF'));
    expect(find.text('ข่าว'), findsOneWidget);
    await tester.pumpWidget(preview('Plus-News', '#E42D44', '#222222'));
    expect(
      tester.widget<Text>(find.text('Plus-News')).style?.color,
      const Color(0xFF222222),
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Container && widget.color == const Color(0xFFE42D44),
      ),
      findsOneWidget,
    );
  });
  testWidgets('optional card header uses configured text and colors', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublicIntranetView(
          data: {
            'layout': {
              'blocks': [
                {
                  'type': 'NEWS',
                  'mode': 'CARD',
                  'width': 4,
                  'headerEnabled': true,
                  'headerText': 'Plus-News',
                  'headerBackground': '#E42D44',
                  'headerForeground': '#FFFFFF',
                },
              ],
            },
            'news': [],
          },
        ),
      ),
    );
    final text = tester.widget<Text>(find.text('Plus-News'));
    expect(text.style?.color, const Color(0xFFFFFFFF));
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Container && widget.color == const Color(0xFFE42D44),
      ),
      findsOneWidget,
    );
  });
  testWidgets(
    'top login replaces the old button and slider uses configured height',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PublicIntranetView(
            onLogin: () {},
            topLoginBuilder: (_) => const Text('Top login form'),
            data: {
              'layout': {
                'blocks': [
                  {'type': 'LOGIN', 'position': 'TOP'},
                  {'type': 'NEWS', 'mode': 'SLIDER', 'width': 4, 'height': 360},
                ],
              },
              'news': [
                {'title': 'hidden title'},
              ],
            },
          ),
        ),
      );
      expect(find.text('Top login form'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'เข้าสู่ระบบ'), findsNothing);
      expect(find.text('hidden title'), findsNothing);
      final pageView = find.byType(PageView);
      expect(tester.getSize(pageView).height, 360);
    },
  );
  testWidgets('document list shows file icon and only opens safe links', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublicIntranetView(
          data: {
            'layout': {
              'blocks': [
                {'type': 'DOCUMENT', 'width': 4},
              ],
            },
            'documents': [
              {'title': 'PDF', 'sourceUrl': 'https://example.com/file.pdf'},
              {'title': 'Unsafe', 'sourceUrl': 'javascript:alert(1)'},
            ],
          },
        ),
      ),
    );
    expect(find.text('เอกสาร'), findsOneWidget);
    expect(find.byIcon(Icons.picture_as_pdf_outlined), findsOneWidget);
    final safe = tester.widget<ListTile>(
      find.ancestor(of: find.text('PDF'), matching: find.byType(ListTile)),
    );
    final unsafe = tester.widget<ListTile>(
      find.ancestor(of: find.text('Unsafe'), matching: find.byType(ListTile)),
    );
    expect(safe.onTap, isNotNull);
    expect(unsafe.onTap, isNull);
  });
  testWidgets('holidays hide past dates and group branches collapsed', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublicIntranetView(
          data: {
            'layout': {
              'blocks': [
                {'type': 'HOLIDAYS', 'width': 4},
              ],
            },
            'holidays': [
              {
                'name': 'Past holiday',
                'date': '2000-01-01',
                'companyId': 1,
                'companyName': 'A',
                'branchId': 1,
                'branch': 'Branch 1',
                'branchCount': 2,
              },
              {
                'name': 'Future holiday',
                'date': '2099-01-01',
                'companyId': 1,
                'companyName': 'A',
                'branchId': 1,
                'branch': 'Branch 1',
                'branchCount': 2,
              },
              {
                'name': 'Other holiday',
                'date': '2099-01-02',
                'companyId': 1,
                'companyName': 'A',
                'branchId': 2,
                'branch': 'Branch 2',
                'branchCount': 2,
              },
            ],
          },
        ),
      ),
    );
    expect(find.text('Past holiday'), findsNothing);
    expect(find.text('Future holiday'), findsNothing);
    await tester.tap(find.text('A · Branch 1'));
    await tester.pumpAndSettle();
    expect(find.text('Future holiday'), findsOneWidget);
    expect(find.textContaining('01/01/2099'), findsOneWidget);
    expect(find.text('Other holiday'), findsNothing);
  });
  testWidgets(
    'news is usable on a narrow screen and only links to web addresses',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: PublicIntranetView(
            data: {
              'layout': {
                'blocks': [
                  {'type': 'NEWS', 'mode': 'CARD', 'width': 4},
                ],
              },
              'news': [
                {'title': 'Public news', 'sourceUrl': 'https://example.com'},
                {
                  'title': 'Invalid link news',
                  'sourceUrl': 'javascript:alert(1)',
                },
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Public news'), findsNothing);
      final placeholders = find.byIcon(Icons.image_outlined);
      expect(placeholders, findsNWidgets(2));
      final links = tester
          .widgetList<InkWell>(
            find.ancestor(of: placeholders, matching: find.byType(InkWell)),
          )
          .toList();
      expect(links.where((link) => link.onTap != null).length, 1);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('news follows the layout mode and keeps other blocks', (
    tester,
  ) async {
    final news = [
      {'title': 'First news', 'summary': '', 'body': 'First body'},
      {'title': 'Second news', 'body': 'Second body'},
    ];
    Widget view(String mode) => MaterialApp(
      home: PublicIntranetView(
        data: {
          'layout': {
            'blocks': [
              {'type': 'NEWS', 'mode': mode, 'width': 3, 'column': 1},
              {'type': 'HOLIDAYS', 'width': 1, 'column': 4},
            ],
          },
          'news': news,
        },
      ),
    );
    await tester.pumpWidget(view('CARD'));
    expect(find.byType(PageView), findsNothing);
    expect(find.text('First news'), findsNothing);
    expect(find.text('First body'), findsNothing);
    expect(find.text('Second news'), findsNothing);
    expect(find.text('วันหยุดประจำปี'), findsOneWidget);
    await tester.pumpWidget(view('SLIDER'));
    await tester.pumpAndSettle();
    expect(find.byType(PageView), findsOneWidget);
    expect(find.byTooltip('ข่าว 1'), findsOneWidget);
    await tester.tap(find.byTooltip('ข่าว 2'));
    await tester.pumpAndSettle();
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 1);
    expect(find.text('Second news'), findsNothing);
    expect(find.text('วันหยุดประจำปี'), findsOneWidget);
  });

  testWidgets('news is hidden when the layout does not contain its block', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublicIntranetView(
          data: {
            'layout': {
              'blocks': [
                {'type': 'HOLIDAYS', 'width': 4},
              ],
            },
            'news': [
              {'title': 'Hidden news'},
            ],
          },
        ),
      ),
    );
    expect(find.text('Hidden news'), findsNothing);
  });
  testWidgets('public header uses company title and version', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublicIntranetView(
          data: {
            'brand': {'title': 'Example system', 'version': '1.2.3'},
            'layout': {'blocks': []},
          },
        ),
      ),
    );
    expect(find.byIcon(Icons.business_outlined), findsOneWidget);
    expect(find.text('Example system'), findsOneWidget);
    expect(find.text('Version 1.2.3'), findsOneWidget);
  });
  testWidgets('public header reads the company logo', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublicIntranetView(
          data: {
            'brand': {
              'title': 'Example system',
              'logoBase64':
                  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=',
            },
            'layout': {'blocks': []},
          },
        ),
      ),
    );
    expect(find.bySemanticsLabel('โลโก้บริษัท'), findsOneWidget);
    expect(find.byIcon(Icons.business_outlined), findsNothing);
  });
  testWidgets('announcement block displays public announcements', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublicIntranetView(
          data: {
            'layout': {
              'blocks': [
                {'type': 'ANNOUNCEMENT', 'width': 4},
              ],
            },
            'announcements': [
              {'title': 'ประกาศตัวอย่าง', 'body': 'รายละเอียด'},
            ],
          },
        ),
      ),
    );
    expect(find.text('ประกาศ'), findsOneWidget);
    expect(find.text('ประกาศตัวอย่าง'), findsOneWidget);
  });
  testWidgets('login and central menu blocks appear and login works', (
    tester,
  ) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: PublicIntranetView(
          onLogin: () => opened = true,
          data: {
            'layout': {
              'blocks': [
                {'type': 'LOGIN', 'width': 2},
                {'type': 'CENTRAL', 'width': 2},
              ],
            },
          },
        ),
      ),
    );
    expect(find.text('เมนูส่วนกลาง'), findsOneWidget);
    expect(find.text('ยังไม่มีเมนูส่วนกลางที่กำหนดให้แสดง'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'เข้าสู่ระบบ').last);
    expect(opened, isTrue);
  });
  testWidgets('birthday block shows only configured fields', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublicIntranetView(
          data: {
            'layout': {
              'blocks': [
                {'type': 'BIRTHDAY', 'width': 4},
              ],
            },
            'celebrations': [
              {
                'type': 'BIRTHDAY',
                'layoutKey': 'test',
                'name': 'Sample',
                'code': 'hidden-code',
                'birthday': '15/11',
              },
            ],
            'celebrationLayouts': {
              'test': {
                'fields': ['name', 'birthday'],
                'template': 1,
                'orientation': 'LANDSCAPE',
              },
            },
          },
        ),
      ),
    );
    expect(find.text('ชื่อจริง: Sample'), findsOneWidget);
    expect(find.text('วันเกิด: 15/11'), findsOneWidget);
    expect(find.textContaining('hidden-code'), findsNothing);
  });
  testWidgets(
    'places blocks in requested columns and stacks on small screens',
    (tester) async {
      final blocks = <Map<String, dynamic>>[
        {'type': 'NEWS', 'width': 2, 'column': 1},
        {'type': 'HOLIDAYS', 'width': 1, 'column': 4},
      ];
      Widget screen(double width) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: IntranetPublicGrid(
                blocks: blocks,
                builder: (_, b) =>
                    SizedBox(height: 40, child: Text(b['type'] as String)),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(screen(800));
      final first = tester.getTopLeft(find.text('NEWS'));
      final second = tester.getTopLeft(find.text('HOLIDAYS'));
      expect(second.dy, first.dy);
      expect(second.dx, greaterThan(first.dx));
      await tester.pumpWidget(screen(400));
      final mobileFirst = tester.getTopLeft(find.text('NEWS'));
      final mobileSecond = tester.getTopLeft(find.text('HOLIDAYS'));
      expect(mobileSecond.dy, greaterThan(mobileFirst.dy));
      expect(mobileSecond.dx, mobileFirst.dx);
    },
  );
}
