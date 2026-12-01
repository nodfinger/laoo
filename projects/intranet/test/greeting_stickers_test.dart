import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_intranet/features/intranet/intranet_greeting_stickers.dart';
import 'package:laoo_intranet/features/intranet/intranet_greeting_messages.dart';

void main() {
  test('both sticker packs contain 50 distinct meanings', () {
    expect(birthdayStickers.length, 50);
    expect(welcomeStickers.length, 50);
    expect(birthdayStickers.map((x) => x.$2).toSet().length, 50);
    expect(welcomeStickers.map((x) => x.$2).toSet().length, 50);
  });
  test('each message group has 30 choices and 50 distinct emojis', () {
    for (final messages in [
      birthdayNormalMessages,
      birthdayPlayfulMessages,
      welcomeNormalMessages,
      welcomePlayfulMessages,
    ]) {
      expect(messages.length, 30);
      expect(messages.toSet().length, 30);
    }
    expect(greetingEmojis.length, 50);
    expect(greetingEmojis.toSet().length, 50);
  });
  testWidgets('renders a known sticker and ignores unknown codes', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            greetingSticker('BIRTHDAY_1'),
            greetingSticker('WELCOME_30'),
            greetingSticker('BIRTHDAY_51'),
          ],
        ),
      ),
    );
    expect(find.text('สุขสันต์วันเกิด'), findsOneWidget);
    expect(find.text('กระต่ายต้อนรับ'), findsOneWidget);
    expect(find.byType(Tooltip), findsNWidgets(2));
  });
}
