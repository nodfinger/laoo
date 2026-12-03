import 'package:laoo_shared_core/laoo_shared_core.dart';

abstract final class PurchasingProject {
  static const code = 'LAOO_PURCHASING';
}

abstract final class PurchasingMenuCodes {
  static const performance = '69005';
  static const settings = '69001';
  static const requests = '69002';
  static const responsibleQueue = '69003';
  static const requesterFollowUp = '69004';
}

abstract final class PurchasingRouteNames {
  static const performance = 'mySystemPurchasePerformance';
  static const settings = 'mySystemPurchaseSettings';
  static const requests = 'mySystemPurchaseScRequest';
  static const responsibleQueue = 'mySystemPurchaseResponsibleQueue';
  static const requesterFollowUp = 'mySystemPurchaseRequesterFollowUp';
}

abstract final class PurchasingRoutePaths {
  static const performance = '/company/my-system/purchase-performance';
  static const settings = '/company/my-system/purchase-settings';
  static const requests = '/company/my-system/purchase-sc-request';
  static const responsibleQueue =
      '/company/my-system/purchase-responsible-queue';
  static const requesterFollowUp =
      '/company/my-system/purchase-requester-follow-up';
}

abstract final class PurchasingRoutes {
  static const all = <FeatureRouteContract>[
    FeatureRouteContract(
      projectCode: PurchasingProject.code,
      menuCode: PurchasingMenuCodes.performance,
      screenType: 3,
      routeName: PurchasingRouteNames.performance,
      routePath: PurchasingRoutePaths.performance,
    ),
    FeatureRouteContract(
      projectCode: PurchasingProject.code,
      menuCode: PurchasingMenuCodes.settings,
      screenType: 2,
      routeName: PurchasingRouteNames.settings,
      routePath: PurchasingRoutePaths.settings,
    ),
    FeatureRouteContract(
      projectCode: PurchasingProject.code,
      menuCode: PurchasingMenuCodes.requests,
      screenType: 4,
      routeName: PurchasingRouteNames.requests,
      routePath: PurchasingRoutePaths.requests,
    ),
    FeatureRouteContract(
      projectCode: PurchasingProject.code,
      menuCode: PurchasingMenuCodes.responsibleQueue,
      screenType: 3,
      routeName: PurchasingRouteNames.responsibleQueue,
      routePath: PurchasingRoutePaths.responsibleQueue,
    ),
    FeatureRouteContract(
      projectCode: PurchasingProject.code,
      menuCode: PurchasingMenuCodes.requesterFollowUp,
      screenType: 3,
      routeName: PurchasingRouteNames.requesterFollowUp,
      routePath: PurchasingRoutePaths.requesterFollowUp,
    ),
  ];

  static Iterable<FeatureRouteContract> get implemented =>
      all.where((route) => route.isImplemented);
}
