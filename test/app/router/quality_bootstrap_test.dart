import 'package:flutter_test/flutter_test.dart';
import 'package:laoo/app/router/app_menu_route_registry.dart';
import 'package:laoo_quality/quality_feature.dart';

void main() {
  test('quality menu entries resolve to their implemented routes', () {
    expect(QualityRoutes.implemented.length, 3);
    for (final route in QualityRoutes.implemented) {
      final spec = AppMenuRouteRegistry.byMenuCode(route.menuCode);
      expect(spec, isNotNull);
      expect(spec!.path, route.routePath);
      expect(spec.goRouteName, route.effectiveGoRouteName);
    }
  });
}
