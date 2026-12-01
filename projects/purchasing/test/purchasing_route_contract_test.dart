import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_purchasing/features/purchasing/purchasing_route_contract.dart';

void main() {
  test('purchasing request contract uses Core menu and Header-Detail flow', () {
    final requestRoute = PurchasingRoutes.all.singleWhere(
      (route) => route.menuCode == PurchasingMenuCodes.requests,
    );
    expect(PurchasingMenuCodes.requests, '69002');
    expect(requestRoute.screenType, 4);
    expect(requestRoute.routeName, 'mySystemPurchaseScRequest');
    expect(requestRoute.routePath, '/company/my-system/purchase-sc-request');
    expect(requestRoute.isImplemented, isTrue);
  });
}
