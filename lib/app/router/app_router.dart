import 'package:go_router/go_router.dart';
import '../../features/my_system/legal_settings_page.dart';
import '../../features/my_system/legal_request_page.dart';
import 'package:flutter/material.dart';

import '../../features/support/document_number_format/document_number_format_page.dart';
import '../../features/my_system/notification_settings_page.dart';
import '../../features/my_system/external_services_page.dart';
import '../../features/company/vendor/data/vendor_api.dart';
import '../../core/navigation/navigation_menu_repository.dart';
import '../../features/company/vendor/pages/vendor_page.dart';
import '../../features/company/person/pages/person_registry_page.dart';
import '../../features/company/contact/contact_page.dart';
import '../../features/company/ocr/business_card_ocr_settings_page.dart';

import 'package:laoo_meeting/meeting_feature.dart';
import 'package:laoo_five_s/five_s_feature.dart';
import 'package:laoo_survey/survey_feature.dart';
import 'package:laoo_expense/expense_feature.dart';
import 'package:laoo_project/project_feature.dart';
import 'package:laoo_document_control/document_control_feature.dart';
import 'package:laoo_knowledge/knowledge_feature.dart';
import 'package:laoo_memo/memo_feature.dart';
import 'package:laoo_provider/provider_feature.dart';
import 'package:laoo_school/school_feature.dart';
import 'package:laoo_school_food/school_food_feature.dart';
import 'package:laoo_sport/sport_feature.dart';
import 'package:laoo_market/market_feature.dart';
import 'package:laoo_rental/rental_feature.dart';
import 'package:laoo_booking/booking_feature.dart';
import 'package:laoo_pet/pet_feature.dart';
import 'package:laoo_site/site_feature.dart';

import '../../features/booking_member/booking_member_portal_page.dart';

import 'package:laoo_patrol/patrol_feature.dart';
import 'package:laoo_digital_checklist/digital_checklist_feature.dart';
import 'package:laoo_intranet/intranet_feature.dart';
import 'package:laoo_paperless/paperless_feature.dart';
import 'package:laoo_purchasing/purchasing_feature.dart';
import 'package:laoo_sap_pms/sap_pms_feature.dart';
import 'package:laoo_vote/vote_feature.dart';
import 'package:laoo_pos/pos_feature.dart';
import 'package:laoo_sales/sales_feature.dart';
import 'package:laoo_evaluation/evaluation_feature.dart';
import 'package:laoo_service/service_feature.dart';
import 'package:laoo_time/time_feature.dart';
import 'package:laoo_training/training_feature.dart';
import 'package:laoo_gate_pass/gate_pass_feature.dart';
import 'package:laoo_quality/quality_feature.dart';
import 'package:laoo_visitor/visitor_feature.dart';

import '../../core/auth/app_auth_controller.dart';
import '../../core/auth/auth_session.dart';
import '../../core/navigation/navigation_route_authorization.dart';
import '../../features/auth/presentation/pages/login_page.dart';
import '../../features/auth/presentation/pages/reset_password_page.dart';
import '../../features/landing/presentation/pages/home_page_entry.dart';
import '../../features/home/presentation/pages/authenticated_home_page.dart';
import '../../features/support/partner/pages/partner_module_page.dart';
import '../../features/partner/pages/partner_company_page.dart';
import '../../features/partner/pages/partner_company_user_page.dart';
import '../../features/support/company_setup/pages/company_setup_page.dart';
import '../../features/support/presentation/pages/support_home_page.dart';
import '../../features/support/presentation/pages/support_placeholder_page.dart';
import '../../features/support/presentation/widgets/support_workspace_shell.dart';
import '../../features/support/technical_info/pages/technical_info_page.dart';
import '../../features/support/branch/pages/branch_page.dart';
import '../../features/support/locations/location_page.dart';
import '../../features/support/master_data/pages/master_data_page.dart';
import '../../features/support/organization/pages/organization_structure_page.dart';
import '../../features/support/employee/pages/employee_shared_page.dart';
import '../../features/support/global_settings/pages/global_settings_page.dart';
import '../../features/support/global_permission_settings/pages/global_permission_settings_page.dart';
import '../../features/support/menu_management/pages/laoo_menu_management_page.dart';
import '../../features/support/qr_code_generator/qr_code_generator_page.dart';
import '../../features/support/partner_user/pages/partner_user_page.dart';
import '../../features/access/role_group/pages/role_group_page.dart';
import '../../features/assistant/ai_capabilities_page.dart';
import '../../features/assistant/ai_intent_test_page.dart';
import '../../features/my_system/my_system_placeholder_page.dart';
import '../../features/my_system/travel_expense_settings_page.dart';
import '../../features/my_system/travel_claim_page.dart';
import '../../features/my_system/travel_dashboard_page.dart';
import '../../features/my_system/travel_route_rates_page.dart';
import '../../features/my_system/availability_security_types_page.dart';
import '../../features/my_system/availability_security_page.dart';
import '../../features/assistant/ai_system_settings_page.dart';
import '../../features/assistant/ai_agents_page.dart';
import '../../features/access/menu_permission/pages/menu_permission_page.dart';
import '../../features/access/sub_permission/pages/sub_permission_page.dart';
import '../../features/support/organization/pages/organization_supervisor_page.dart';
import '../../features/my_system/position_levels_page.dart';
import '../../features/my_system/menu_data_access_page.dart';
import '../../features/my_system/approval_catalog_page.dart';
import '../../features/my_system/approval_assignment_page.dart';
import 'app_menu_route_registry.dart';
import 'route_names.dart';
import 'route_paths.dart';

final NavigationRouteAuthorization _navigationRouteAuthorization =
    NavigationRouteAuthorization();

Future<Map<String, dynamic>?> _createReceiptVendor(BuildContext context) async {
  final api = VendorApi();
  Map<String, dynamic>? saved;
  try {
    final actions = await api.actions();
    final caption = await NavigationMenuRepository().resolveMenuName(
      menuCode: '08007',
    );
    if (!context.mounted || actions['create'] != true) return null;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => VendorForm(
        api: api,
        caption: caption,
        canEdit: actions['edit'] == true,
        onSaved: () {},
        onResult: (value) => saved = value,
      ),
    );
    return saved;
  } finally {
    api.dispose();
  }
}

final GoRouter appRouter = GoRouter(
  initialLocation: RoutePaths.landing,
  refreshListenable: appAuthController,
  redirect: (context, state) async {
    final isAuthenticated = appAuthController.isAuthenticated;
    final path = state.uri.path;
    Set<String> allowedMenuCodes = const <String>{};

    if (!isAuthenticated) {
      _navigationRouteAuthorization.clear();
    } else if (AppMenuRouteRegistry.containsPath(path) ||
        path == RoutePaths.landing ||
        path == RoutePaths.login) {
      final session = appAuthController.session;
      if (session != null) {
        final requestedSessionKey = _navigationSessionKey(session);
        try {
          allowedMenuCodes = await _navigationRouteAuthorization
              .allowedMenuCodes(sessionKey: requestedSessionKey);
          final currentSession = appAuthController.session;
          if (!appAuthController.isAuthenticated || currentSession == null) {
            return RoutePaths.login;
          }
          if (_navigationSessionKey(currentSession) != requestedSessionKey) {
            return _authorizedHome(
              isLaooSupport: appAuthController.isLaooSupport,
            );
          }
        } catch (_) {
          // Navigation API is the VIEW-permission source of truth. If it is
          // unavailable, protected menu routes remain closed.
          allowedMenuCodes = const <String>{};
        }
      }
    }

    return resolveAppRouteRedirect(
      path: path,
      isChecking: appAuthController.isChecking,
      isAuthenticated: isAuthenticated,
      isLaooSupport: appAuthController.isLaooSupport,
      isCompanyUser: appAuthController.isCompanyUser,
      isPartnerUser: appAuthController.isPartnerUser,
      allowedMenuCodes: allowedMenuCodes,
    );
  },
  routes: [
    GoRoute(
      path: RoutePaths.companyVendors,
      name: RouteNames.companyVendors,
      builder: (context, state) => const VendorPage(),
    ),
    GoRoute(
      path: RoutePaths.companyPersons,
      name: RouteNames.companyPersons,
      builder: (context, state) => const PersonRegistryPage(),
    ),
    GoRoute(
      path: RoutePaths.companyBusinessCardOcrSettings,
      name: RouteNames.companyBusinessCardOcrSettings,
      builder: (context, state) => const BusinessCardOcrSettingsPage(),
    ),
    GoRoute(
      path: RoutePaths.companyContacts,
      name: RouteNames.companyContacts,
      builder: (context, state) => const ContactPage(),
    ),
    GoRoute(
      path: RoutePaths.companySupplierContacts,
      name: RouteNames.companySupplierContacts,
      builder: (context, state) => const ContactPage(supplier: true),
    ),

    ...buildProviderPublicRoutes(),
    ...buildSchoolPublicRoutes(),
    GoRoute(
      path: '/booking/member',
      name: 'booking-member-portal',
      builder: (context, state) => const BookingMemberPortalPage(),
    ),
    GoRoute(
      path: RoutePaths.landing,
      name: RouteNames.landing,
      builder: (context, state) => const HomePageEntry(),
    ),
    GoRoute(
      path: RoutePaths.login,
      name: RouteNames.login,
      builder: (context, state) => const LoginPage(),
    ),
    GoRoute(
      path: RoutePaths.resetPassword,
      name: RouteNames.resetPassword,
      builder: (context, state) => const ResetPasswordPage(),
    ),
    GoRoute(
      path: RoutePaths.authenticatedHome,
      name: RouteNames.authenticatedHome,
      builder: (context, state) => const AuthenticatedHomePage(),
    ),
    GoRoute(
      path: RoutePaths.supportBranches,
      name: RouteNames.supportBranches,
      builder: (context, state) =>
          const BranchPage(menuScope: WorkspaceMenuScope.support),
    ),
    GoRoute(
      path: RoutePaths.companyProducts,
      name: RouteNames.companyProducts,
      builder: (context, state) => const CompanyModulePlaceholderPage(
        title: 'ข้อมูลสินค้า',
        menuScope: WorkspaceMenuScope.company,
        activeMenu: 'companyProducts',
      ),
    ),
    GoRoute(
      path: RoutePaths.assetLocations,
      name: RouteNames.assetLocations,
      builder: (context, state) => const LocationPage(),
    ),
    ...buildServiceFeatureRoutes(
      onCreateReceiptVendor: _createReceiptVendor,
    ).where((route) => route.path != RoutePaths.assetLocations),
    ...buildQualityFeatureRoutes(),
    ...buildVisitorFeatureRoutes(),
    ...buildTimeFeatureRoutes(),
    ...buildTrainingFeatureRoutes(),
    ...buildGatePassFeatureRoutes(),
    ...buildFiveSFeatureRoutes(),
    ...buildSurveyFeatureRoutes(),
    ...buildExpenseFeatureRoutes(),
    ...buildProjectFeatureRoutes(),
    ...buildDocumentControlFeatureRoutes(),
    ...buildKnowledgeFeatureRoutes(),
    ...buildMemoFeatureRoutes(),
    ...buildProviderFeatureRoutes(),
    ...buildSchoolFeatureRoutes(),
    ...buildSchoolFoodRoutes(),
    ...buildSportRoutes(),
    ...buildMarketRoutes(),
    ...buildRentalRoutes(),
    ...buildBookingRoutes(),
    ...buildPetRoutes(),
    ...buildSitePublicRoutes(),
    ...buildSiteRoutes(),
    ...buildPatrolFeatureRoutes(),
    ...buildDigitalChecklistFeatureRoutes(),
    ...buildIntranetFeatureRoutes(),
    ...buildPaperlessFeatureRoutes(
      formPolicyBuilder: (_, {required formId, required menuCode, required kind, required canEdit}) =>
          kind == 'access'
              ? MenuDataAccessPage(menuCode: menuCode, formId: formId)
              : ApprovalAssignmentPage(embedded: true, menuCode: menuCode, formId: formId),
    ),
    ...buildPurchasingFeatureRoutes(),
    ...buildVoteFeatureRoutes(),
    ...buildPosFeatureRoutes(),
    ...buildSalesFeatureRoutes(),
    ...buildEvaluationFeatureRoutes(),
    GoRoute(
      path: RoutePaths.companyBranches,
      name: RouteNames.companyBranches,
      builder: (context, state) =>
          const BranchPage(menuScope: WorkspaceMenuScope.company),
    ),
    GoRoute(
      path: RoutePaths.partnerCompanies,
      name: RouteNames.partnerCompanies,
      builder: (context, state) =>
          const PartnerCompanyPage(menuScope: WorkspaceMenuScope.partner),
    ),
    GoRoute(
      path: RoutePaths.partnerBranches,
      name: RouteNames.partnerBranches,
      builder: (context, state) =>
          const BranchPage(menuScope: WorkspaceMenuScope.partner),
    ),
    GoRoute(
      path: RoutePaths.partnerUsers,
      name: RouteNames.partnerUsers,
      builder: (context, state) => const PartnerCompanyUserPage(),
    ),
    GoRoute(
      path: '/company/position-levels',
      name: 'companyPositionLevels',
      builder: (context, state) => const PositionLevelsPage(),
    ),
    GoRoute(
      path: '/company/menu-data-access',
      name: 'companyMenuDataAccess',
      builder: (context, state) => const MenuDataAccessPage(),
    ),
    GoRoute(
      path: '/company/approval-assignment',
      name: 'companyApprovalAssignment',
      builder: (context, state) => const ApprovalAssignmentPage(),
    ),
    GoRoute(
      path: '/company/notification-settings',
      name: 'companyNotificationSettings',
      builder: (context, state) => const NotificationSettingsPage(),
    ),
    GoRoute(
      path: '/company/external-services',
      name: 'companyExternalServices',
      builder: (context, state) => const ExternalServicesPage(),
    ),
    GoRoute(
      path: '/company/approval-settings',
      name: 'companyApprovalSettings',
      builder: (context, state) =>
          const MySystemPlaceholderPage(menuCode: '68001'),
    ),
    GoRoute(
      path: '/company/approval-pattern',
      name: 'companyApprovalPattern',
      builder: (context, state) => const ApprovalCatalogPage(),
    ),
    GoRoute(
      path: RoutePaths.companySupervisors,
      name: RouteNames.companySupervisors,
      builder: (context, state) => const OrganizationSupervisorPage(),
    ),
    GoRoute(
      path: RoutePaths.supportHome,
      name: RouteNames.supportHome,
      builder: (context, state) => const SupportHomePage(),
    ),
    GoRoute(
      path: RoutePaths.partner,
      name: RouteNames.partner,
      builder: (context, state) => const PartnerModulePage(),
    ),
    ..._placeholderRoutes,
    ...buildMeetingFeatureRoutes(),
    GoRoute(
      path: RoutePaths.companySetup,
      name: RouteNames.companySetup,
      builder: (context, state) => SupportWorkspaceShell(
        pageTitle: 'กำหนดค่าระบบ',
        activeMenu: 'companySetup',
        menuScope: appAuthController.isLaooSupport
            ? WorkspaceMenuScope.support
            : appAuthController.isPartnerUser
            ? WorkspaceMenuScope.partner
            : WorkspaceMenuScope.company,
        child: CompanySetupPage(),
      ),
    ),
    GoRoute(
      path: RoutePaths.companySetupAdditional,
      name: RouteNames.companySetupAdditional,
      builder: (context, state) => SupportWorkspaceShell(
        pageTitle: 'กำหนดค่าระบบเพิ่มเติม',
        activeMenu: 'companySetupAdditional',
        menuScope: appAuthController.isLaooSupport
            ? WorkspaceMenuScope.support
            : appAuthController.isPartnerUser
            ? WorkspaceMenuScope.partner
            : WorkspaceMenuScope.company,
        child: const CompanySetupPage(additionalOnly: true),
      ),
    ),
    GoRoute(
      path: RoutePaths.masterData,
      name: RouteNames.masterData,
      builder: (context, state) => MasterDataPage(
        menuScope: appAuthController.isLaooSupport
            ? WorkspaceMenuScope.support
            : appAuthController.isPartnerUser
            ? WorkspaceMenuScope.partner
            : WorkspaceMenuScope.company,
      ),
    ),
  ],
);

String? resolveAppRouteRedirect({
  required String path,
  required bool isChecking,
  required bool isAuthenticated,
  required bool isLaooSupport,
  required bool isCompanyUser,
  required bool isPartnerUser,
  Set<String> allowedMenuCodes = const <String>{},
}) {
  if (isChecking) {
    return null;
  }

  final isPublicRoute =
      path == RoutePaths.landing ||
      path == RoutePaths.login ||
      path == RoutePaths.resetPassword ||
      EvaluationPublicRoutePaths.isResponseRoute(path) ||
      path.startsWith('/providers/') ||
      path.startsWith('/school/guardian') ||
      path == '/school/student/food' ||
      path == '/booking/member' ||
      path == '/site/customer';

  if (!isAuthenticated) {
    return isPublicRoute ? null : RoutePaths.login;
  }

  if (EvaluationPublicRoutePaths.isResponseRoute(path)) {
    return null;
  }
  if (path == '/site/customer') return null;

  if (path == RoutePaths.landing) return null;

  if (path == RoutePaths.login) {
    if (isCompanyUser &&
        allowedMenuCodes.contains(IntranetMenuCodes.myIntranet)) {
      return IntranetRoutePaths.myIntranet;
    }
    return isLaooSupport
        ? RoutePaths.supportHome
        : RoutePaths.authenticatedHome;
  }

  if (path == RoutePaths.authenticatedHome &&
      isCompanyUser &&
      allowedMenuCodes.contains(IntranetMenuCodes.myIntranet)) {
    return IntranetRoutePaths.myIntranet;
  }

  final isCompanySetupRoute =
      path == RoutePaths.companySetup ||
      path == RoutePaths.companySetupAdditional;
  final isSupportRoute =
      !isCompanySetupRoute &&
      (path == RoutePaths.supportHome ||
          path.startsWith('${RoutePaths.supportHome}/'));

  // Support Workspace is reserved for Laoo Support users.
  if (isSupportRoute && !isLaooSupport) {
    return RoutePaths.login;
  }

  // Company Setup keeps the existing shared role scope.
  if (isCompanySetupRoute &&
      !isCompanyUser &&
      !isPartnerUser &&
      !isLaooSupport) {
    return RoutePaths.authenticatedHome;
  }

  final isCompanyRoute = path.startsWith('/company/');
  final isProviderSupportRoute =
      isLaooSupport &&
      const {
        '/company/provider-locations',
        '/company/provider-service-types',
        '/company/provider-approvals',
        '/company/provider-reviews',
        '/company/provider-reports',
      }.contains(path);
  if (isCompanyRoute && !isCompanyUser && !isProviderSupportRoute) {
    return RoutePaths.authenticatedHome;
  }

  final isPartnerRoute = path.startsWith('/partner/');
  if (isPartnerRoute && !isPartnerUser) {
    return RoutePaths.authenticatedHome;
  }

  final routeSpecs = AppMenuRouteRegistry.byPath(path);
  if (routeSpecs.isNotEmpty) {
    final allowedScopes = <AppMenuScope>{
      AppMenuScope.shared,
      if (isLaooSupport) AppMenuScope.support,
      if (isPartnerUser) AppMenuScope.partner,
      if (isCompanyUser) AppMenuScope.company,
    };
    final hasViewPermission = routeSpecs.any(
      (spec) =>
          allowedScopes.contains(spec.scope) &&
          allowedMenuCodes.contains(spec.menuCode),
    );
    if (!hasViewPermission) {
      // Let training self-service pages render their own standard API
      // notification. The backend remains the source of truth for access.
      final isTrainingSelfService =
          path == '/company/training-results' || path == '/company/my-training';
      if (isTrainingSelfService) return null;
      return _authorizedHome(isLaooSupport: isLaooSupport);
    }
    return null;
  }

  if (TrainingRoutePaths.isInternalTestRoute(path)) {
    return null;
  }

  final isKnownNonMenuRoute =
      path == RoutePaths.resetPassword ||
      path == RoutePaths.authenticatedHome ||
      path == RoutePaths.supportHome;
  if (!isKnownNonMenuRoute) {
    return _authorizedHome(isLaooSupport: isLaooSupport);
  }

  return null;
}

String _authorizedHome({required bool isLaooSupport}) =>
    isLaooSupport ? RoutePaths.supportHome : RoutePaths.authenticatedHome;

String _navigationSessionKey(AuthSession session) => <Object?>[
  session.accessToken,
  session.projectId,
  session.userType,
  session.laooUserId,
  session.partnerUserId,
  session.userId,
  session.partnerId,
  session.companyId,
].join('|');

Future<void> refreshNavigationRoutePermissions() async {
  final session = appAuthController.session;
  if (session == null) {
    _navigationRouteAuthorization.clear();
  } else {
    try {
      await _navigationRouteAuthorization.allowedMenuCodes(
        sessionKey: _navigationSessionKey(session),
        refresh: true,
      );
    } catch (_) {
      // The next redirect remains fail-closed and can retry the API request.
    }
  }
  appRouter.refresh();
}

final List<GoRoute> _placeholderRoutes = [
  GoRoute(
    path: '/company/my-system/travel-route-rates',
    name: 'travelRouteRates',
    builder: (context, state) => const TravelRouteRatesPage(),
  ),
  GoRoute(
    path: '/company/my-system/travel-settings',
    name: 'travelExpenseSettings',
    builder: (context, state) => const TravelExpenseSettingsPage(),
  ),
  GoRoute(
    path: '/company/my-system/settings',
    name: 'mySystemSettings',
    builder: (context, state) =>
        const MySystemPlaceholderPage(menuCode: '65001'),
  ),
  GoRoute(
    path: '/company/my-system/sap-pms',
    name: 'mySystemSapPms',
    builder: (context, state) => const SapPmsComparisonPage(),
  ),
  GoRoute(
    path: '/company/my-system/availability-security-types',
    name: 'availabilitySecurityTypes',
    builder: (context, state) => const AvailabilitySecurityTypesPage(),
  ),
  GoRoute(
    path: '/company/my-system/availability-security',
    name: 'availabilitySecurity',
    builder: (context, state) => const AvailabilitySecurityPage(),
  ),
  GoRoute(
    path: '/company/my-system/travel',
    name: 'mySystemTravel',
    builder: (context, state) => TravelClaimPage(initialClaimId: int.tryParse(state.uri.queryParameters['claimId'] ?? ''), initialNotificationId: int.tryParse(state.uri.queryParameters['notificationId'] ?? '')),
  ),
  GoRoute(
    path: '/company/my-system/travel-dashboard',
    name: 'travelDashboard',
    builder: (context, state) => const TravelDashboardPage(),
  ),
  GoRoute(path: '/company/my-system/legal-settings', name: 'mySystemLegalSettings', builder: (context, state) => const LegalSettingsPage()),
  GoRoute(
    path: '/company/my-system/legal-document-request',
    name: 'mySystemLegalDocumentRequest',
    builder: (context, state) =>
        const LegalRequestPage(),
  ),
  GoRoute(
    path: '/company/my-system/legal-document-types',
    name: 'mySystemLegalDocumentTypes',
    builder: (context, state) => MasterDataPage(
      menuScope: WorkspaceMenuScope.company,
      masterGroupCode: '017',
      menuCode: '70003',
      pageTitle: 'ประเภทเอกสาร',
      favoriteKey: '70003',
      activeMenu: 'mySystemLegalDocumentTypes',
      showGroupFilter: true,
    ),
  ),
  GoRoute(
    path: RoutePaths.companyDocumentNumberFormat,
    name: RouteNames.companyDocumentNumberFormat,
    builder: (context, state) => const DocumentNumberFormatPage(),
  ),
  GoRoute(
    path: RoutePaths.companyAiAgents,
    name: RouteNames.companyAiAgents,
    builder: (context, state) => const AiAgentsPage(),
  ),
  GoRoute(
    path: RoutePaths.companyAiSettings,
    name: RouteNames.companyAiSettings,
    builder: (context, state) => const AiSystemSettingsPage(),
  ),
  GoRoute(
    path: RoutePaths.companyAiIntentTest,
    name: RouteNames.companyAiIntentTest,
    builder: (context, state) => const AiIntentTestPage(),
  ),
  GoRoute(
    path: RoutePaths.companyAiCapabilities,
    name: RouteNames.companyAiCapabilities,
    builder: (context, state) => const AiCapabilitiesPage(),
  ),
  GoRoute(
    path: RoutePaths.companyEmployees,
    name: RouteNames.companyEmployees,
    builder: (context, state) => const EmployeeUxPage(
      customer: true,
      companyScoped: true,
      menuScope: WorkspaceMenuScope.company,
    ),
  ),
  _scopePlaceholder(
    RoutePaths.companyUsers,
    RouteNames.companyUsers,
    'ผู้ใช้งาน',
    WorkspaceMenuScope.company,
    'companyUsers',
  ),
  GoRoute(
    path: RoutePaths.companyRoleGroups,
    name: RouteNames.companyRoleGroups,
    builder: (context, state) =>
        const RoleGroupPage(scope: 'customer', activeMenu: 'companyRoleGroups'),
  ),
  GoRoute(
    path: RoutePaths.companyMenuPermissions,
    name: RouteNames.companyMenuPermissions,
    builder: (context, state) => const MenuPermissionPage(
      scope: 'customer',
      activeMenu: 'companyMenuPermissions',
    ),
  ),
  GoRoute(
    path: RoutePaths.companySubPermissions,
    name: RouteNames.companySubPermissions,
    builder: (context, state) =>
        const SubPermissionPage(activeMenu: 'companySubPermissions'),
  ),
  GoRoute(
    path: RoutePaths.partnerEmployees,
    name: RouteNames.partnerEmployees,
    builder: (context, state) =>
        const EmployeeUxPage(menuScope: WorkspaceMenuScope.partner),
  ),
  GoRoute(
    path: RoutePaths.partnerRoleGroups,
    name: RouteNames.partnerRoleGroups,
    builder: (context, state) =>
        const RoleGroupPage(scope: 'partner', activeMenu: 'partnerRoleGroups'),
  ),
  GoRoute(
    path: RoutePaths.partnerMenuPermissions,
    name: RouteNames.partnerMenuPermissions,
    builder: (context, state) => const MenuPermissionPage(
      scope: 'partner',
      activeMenu: 'partnerMenuPermissions',
    ),
  ),
  GoRoute(
    path: RoutePaths.customerEmployees,
    name: RouteNames.customerEmployees,
    builder: (context, state) => const EmployeeUxPage(
      customer: true,
      menuScope: WorkspaceMenuScope.partner,
    ),
  ),
  GoRoute(
    path: RoutePaths.laooEmployees,
    name: RouteNames.laooEmployees,
    builder: (context, state) => const EmployeeUxPage(),
  ),
  _scopePlaceholder(
    RoutePaths.laooUsers,
    RouteNames.laooUsers,
    'ผู้ใช้งาน',
    WorkspaceMenuScope.support,
    'laooUsers',
  ),
  _placeholder(
    RoutePaths.laooUser,
    RouteNames.laooUser,
    'Laoo User',
    'laooUser',
  ),
  GoRoute(
    path: RoutePaths.partnerUser,
    name: RouteNames.partnerUser,
    builder: (context, state) => const PartnerUserPage(),
  ),
  _placeholder(
    RoutePaths.companyUser,
    RouteNames.companyUser,
    'Company User',
    'companyUser',
  ),
  _placeholder(RoutePaths.module, RouteNames.module, 'Module', 'module'),
  _placeholder(
    RoutePaths.customerModule,
    RouteNames.customerModule,
    'Customer Module',
    'customerModule',
  ),
  _placeholder(
    RoutePaths.permission,
    RouteNames.permission,
    'Role / Permission',
    'permission',
  ),
  _placeholder(RoutePaths.audit, RouteNames.audit, 'Audit Log', 'audit'),
  _placeholder(
    RoutePaths.loginLog,
    RouteNames.loginLog,
    'Login Log',
    'loginLog',
  ),
  GoRoute(
    path: RoutePaths.technicalInfo,
    name: RouteNames.technicalInfo,
    builder: (context, state) => const TechnicalInfoPage(),
  ),
  GoRoute(
    path: RoutePaths.globalSettings,
    name: RouteNames.globalSettings,
    builder: (context, state) => const GlobalSettingsPage(),
  ),
  GoRoute(
    path: RoutePaths.globalPermissionSettings,
    name: RouteNames.globalPermissionSettings,
    builder: (context, state) => const GlobalPermissionSettingsPage(),
  ),
  GoRoute(
    path: RoutePaths.laooMenuManagement,
    name: RouteNames.laooMenuManagement,
    builder: (context, state) => const LaooMenuManagementPage(),
  ),
  GoRoute(
    path: RoutePaths.qrCodeGenerator,
    name: RouteNames.qrCodeGenerator,
    builder: (context, state) => const QrCodeGeneratorPage(),
  ),
  GoRoute(
    path: RoutePaths.organizationStructure,
    name: RouteNames.organizationStructure,
    builder: (context, state) => const OrganizationStructurePage(),
  ),
];

GoRoute _scopePlaceholder(
  String path,
  String name,
  String title,
  WorkspaceMenuScope scope,
  String activeMenu,
) => GoRoute(
  path: path,
  name: name,
  builder: (context, state) => CompanyModulePlaceholderPage(
    title: title,
    menuScope: scope,
    activeMenu: activeMenu,
  ),
);

GoRoute _placeholder(
  String path,
  String name,
  String title,
  String activeMenu,
) {
  return GoRoute(
    path: path,
    name: name,
    builder: (context, state) =>
        SupportPlaceholderPage(title: title, activeMenu: activeMenu),
  );
}
