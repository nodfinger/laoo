import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'paperless_feature_host.dart';
import 'source_settings_page.dart';
import 'document_register.dart';
import 'document_entry.dart';
import 'paperless_route_contract.dart';

List<GoRoute> buildPaperlessFeatureRoutes({
  PaperlessSettingsBuilder? systemSettingsBuilder,
  PaperlessFormPolicyBuilder? formPolicyBuilder,
}) => [
  for (final route in PaperlessRoutes.all)
    GoRoute(
      name: route.routeName,
      path: route.routePath,
      builder: (_, _) => route.menuCode == '82001'
          ? buildFormDesignerWorkspace(route.routeName)
          : route.menuCode == '82004'
          ? buildPaperlessSettingsWorkspace(
              route.routeName,
              systemSettingsBuilder ??
                  (_, caption) => SourceSettingsPage(
                    caption: caption,
                    policyBuilder: formPolicyBuilder,
                  ),
            )
          : route.menuCode == '82002' || route.menuCode == '82003'
          ? FutureBuilder<String>(
              future: resolvePaperlessMenuName(route.menuCode),
              builder: (_, title) => buildPaperlessWorkspaceShell(
                pageTitle:
                    title.data ??
                    (route.menuCode == '82002'
                        ? 'กรอกเอกสาร'
                        : 'ทะเบียนรายการที่กรอก'),
                activeMenu: route.routeName,
                child: route.menuCode == '82002'
                    ? const PaperlessEntryPage()
                    : const PaperlessDocumentRegister(),
              ),
            )
          : buildPaperlessWorkspaceShell(
              pageTitle: 'Paperless',
              activeMenu: route.routeName,
              child: const Center(child: Text('อยู่ระหว่างพัฒนา')),
            ),
    ),
];
