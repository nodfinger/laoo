import 'dart:typed_data';
import 'dart:ui' as ui;

final _ratios = Expando<Future<double>>();

Future<double> greetingImageRatio(Uint8List? bytes, double fallback) {
  if (bytes == null) return Future.value(fallback);
  return _ratios[bytes] ??= _decodeRatio(bytes, fallback);
}

Future<double> _decodeRatio(Uint8List bytes, double fallback) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final ratio = frame.image.width / frame.image.height;
    frame.image.dispose();
    codec.dispose();
    return ratio > 0 ? ratio : fallback;
  } catch (_) {
    return fallback;
  }
}
