import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'paperless_feature_host.dart';
import 'paperless_route_contract.dart';

List<GoRoute> buildPaperlessFeatureRoutes() => [
  for (final route in PaperlessRoutes.all)
    GoRoute(
      name: route.routeName,
      path: route.routePath,
      builder: (_, _) => route.menuCode == '82001'
          ? buildFormDesignerWorkspace(route.routeName)
          : buildPaperlessWorkspaceShell(
              pageTitle: 'Paperless',
              activeMenu: route.routeName,
              child: const Center(child: Text('อยู่ระหว่างพัฒนา')),
            ),
    ),
];
