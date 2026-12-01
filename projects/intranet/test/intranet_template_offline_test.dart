import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_intranet/features/intranet/intranet_template_offline.dart';

void main() {
  test('accepts embedded assets and ordinary external links', () {
    expect(
      IntranetTemplateOfflineCheck.isSelfContained(
        '<img src="data:image/png;base64,AA=="><a href="https://example.com">Link</a>',
      ),
      isTrue,
    );
  });
  test('rejects external and relative assets', () {
    for (final html in [
      '<script src="https://cdn.example/a.js"></script>',
      '<link href="//fonts.example/css" rel="stylesheet">',
      '<img src="images/logo.png">',
      '<style>body { background: url(https://example.com/x.png) }</style>',
      '<style>@import "fonts.css";</style>',
    ]) {
      expect(IntranetTemplateOfflineCheck.isSelfContained(html), isFalse);
    }
  });
}
