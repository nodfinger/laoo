import 'package:laoo_shared_core/laoo_shared_core.dart';

abstract final class QualityProject {
  static const code = 'LAOO_QUALITY';
}

abstract final class QualityRoutes {
  static const all = <FeatureRouteContract>[
    FeatureRouteContract(projectCode: QualityProject.code, menuCode: '88001', screenType: 2, routeName: 'quality-system-settings', routePath: '/company/quality-system-settings', isImplemented: true),
    FeatureRouteContract(projectCode: QualityProject.code, menuCode: '88002', screenType: 2, routeName: 'quality-form-usage', routePath: '/company/quality-form-usage', isImplemented: true),
    FeatureRouteContract(projectCode: QualityProject.code, menuCode: '88003', screenType: 3, routeName: 'quality-inspection-results', routePath: '/company/quality-inspection-results', isImplemented: true),
  ];

  static Iterable<FeatureRouteContract> get implemented =>
      all.where((route) => route.isImplemented);
}
