import 'package:go_router/go_router.dart';

import 'purchasing_request_page.dart';
import 'purchasing_performance_page.dart';
import 'purchasing_settings_page.dart';
import 'purchasing_work_queue_page.dart';
import 'purchasing_route_contract.dart';

List<GoRoute> buildPurchasingFeatureRoutes() => [
  GoRoute(
    name: PurchasingRouteNames.performance,
    path: PurchasingRoutePaths.performance,
    builder: (_, _) => const PurchasingPerformancePage(),
  ),
  GoRoute(
    name: PurchasingRouteNames.settings,
    path: PurchasingRoutePaths.settings,
    builder: (_, _) => const PurchasingSettingsPage(),
  ),
  GoRoute(
    name: PurchasingRouteNames.requests,
    path: PurchasingRoutePaths.requests,
    builder: (_, state) => PurchasingRequestPage(
      actionRequestNo: state.uri.queryParameters['actionRequestNo'],
      initialRequestId: int.tryParse(
        state.uri.queryParameters['requestId'] ?? '',
      ),
    ),
  ),
  GoRoute(
    name: PurchasingRouteNames.responsibleQueue,
    path: PurchasingRoutePaths.responsibleQueue,
    builder: (_, _) => const PurchasingWorkQueuePage(requesterView: false),
  ),
  GoRoute(
    name: PurchasingRouteNames.requesterFollowUp,
    path: PurchasingRoutePaths.requesterFollowUp,
    builder: (_, _) => const PurchasingWorkQueuePage(requesterView: true),
  ),
];
