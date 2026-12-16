import 'package:flutter/widgets.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';

typedef QualityWorkspaceShellBuilder = Widget Function({
  required String pageTitle,
  required String activeMenu,
  required Widget child,
});

QualityWorkspaceShellBuilder? _workspaceShellBuilder;
JsonApiClient Function()? _apiFactory;
void Function(JsonApiClient)? _apiDisposer;
void Function(BuildContext, String, bool)? _showMessage;
int Function(bool)? _pageSize;
String Function(DateTime)? _formatDate;

void configureQualityFeatureHost(QualityWorkspaceShellBuilder builder, {required JsonApiClient Function() apiClientFactory, required void Function(JsonApiClient) apiClientDisposer, required void Function(BuildContext, String, bool) showMessage, required int Function(bool) pageSize, required String Function(DateTime) formatDate}) {
  _workspaceShellBuilder = builder;
  _apiFactory = apiClientFactory;
  _apiDisposer = apiClientDisposer;
  _showMessage = showMessage;
  _pageSize = pageSize;
  _formatDate = formatDate;
}

JsonApiClient createQualityApiClient() => _apiFactory!();
void disposeQualityApiClient(JsonApiClient client) => _apiDisposer!(client);
void showQualityMessage(BuildContext context, String message, {bool error = false}) => _showMessage!(context, message, error);
int qualityPageSize(bool card) => _pageSize!(card);
String formatQualityDate(DateTime date) => _formatDate!(date);

Widget buildQualityWorkspaceShell({
  required String pageTitle,
  required String activeMenu,
  required Widget child,
}) {
  final builder = _workspaceShellBuilder;
  if (builder == null) throw StateError('Quality feature host is not configured.');
  return builder(pageTitle: pageTitle, activeMenu: activeMenu, child: child);
}
