import 'package:laoo_shared_core/laoo_shared_core.dart';

abstract final class PaperlessProject {
  static const code = 'LAOO_PAPERLESS';
}

abstract final class PaperlessRoutes {
  static const all = <FeatureRouteContract>[
    FeatureRouteContract(
      projectCode: PaperlessProject.code,
      menuCode: '82004',
      screenType: 2,
      routeName: 'paperlessSystemSettings',
      routePath: '/company/paperless/system-settings',
      isImplemented: true,
    ),
    FeatureRouteContract(
      projectCode: PaperlessProject.code,
      menuCode: '82001',
      screenType: 1,
      routeName: 'paperlessFormDesigner',
      routePath: '/company/paperless/form-designer',
      isImplemented: true,
    ),
    FeatureRouteContract(
      projectCode: PaperlessProject.code,
      menuCode: '82002',
      screenType: 4,
      routeName: 'paperlessDocumentEntry',
      routePath: '/company/paperless/document-entry',
      isImplemented: false,
    ),
    FeatureRouteContract(
      projectCode: PaperlessProject.code,
      menuCode: '82003',
      screenType: 3,
      routeName: 'paperlessSubmissionRegister',
      routePath: '/company/paperless/submission-register',
      isImplemented: false,
    ),
  ];

  static Iterable<FeatureRouteContract> get implemented =>
      all.where((route) => route.isImplemented);
}
