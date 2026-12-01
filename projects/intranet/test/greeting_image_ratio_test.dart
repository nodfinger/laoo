import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_intranet/features/intranet/intranet_greeting_ratio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('uses the actual aspect ratio of landscape and portrait images', () async {
    Future<double> ratioFor(int width, int height) async {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawRect(ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), ui.Paint());
      final image = await recorder.endRecording().toImage(width, height);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return greetingImageRatio(data!.buffer.asUint8List(), 1);
    }
    expect(await ratioFor(160, 90), closeTo(16 / 9, .001));
    expect(await ratioFor(60, 100), closeTo(.6, .001));
  });

  test('uses fallback if there is no background image', () async {
    expect(await greetingImageRatio(null, 85 / 55), closeTo(85 / 55, .001));
  });
}
