import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'quality_feature_host.dart';
import 'quality_settings_page.dart';
import 'quality_forms_page.dart';
import 'quality_inspection_page.dart';
import 'quality_touch_screen.dart';
import 'quality_route_contract.dart';

const _titles = {
  '88001': 'กำหนดค่าระบบ',
  '88002': 'การใช้แบบฟอร์ม',
  '88003': 'บันทึกผลการตรวจ',
};

List<GoRoute> buildQualityFeatureRoutes() => QualityRoutes.implemented
    .map((route) => GoRoute(
          name: route.routeName,
          path: route.routePath,
          builder: (context, state) => QualityTouchScreen(route: route, child: route.menuCode == '88001'
              ? const QualitySettingsPage()
              : route.menuCode == '88002' ? const QualityFormsPage() : route.menuCode == '88003' ? const QualityInspectionPage() : buildQualityWorkspaceShell(
            pageTitle: _titles[route.menuCode]!,
            activeMenu: route.menuCode,
            child: const Center(child: Text('รอพัฒนา')),
          )),
        ))
    .toList(growable: false);
