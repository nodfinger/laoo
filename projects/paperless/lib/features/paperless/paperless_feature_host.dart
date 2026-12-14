import 'package:flutter/widgets.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';

import 'form_designer_page.dart';

typedef PaperlessWorkspaceShellBuilder =
    Widget Function({
      required String pageTitle,
      required String activeMenu,
      required Widget child,
    });

PaperlessWorkspaceShellBuilder? _workspaceShellBuilder;
late JsonApiClient Function() createPaperlessApiClient;
late void Function(JsonApiClient) disposePaperlessApiClient;
late Future<String> Function(String) resolvePaperlessMenuName;

typedef PaperlessSettingsBuilder = Widget Function(BuildContext context, String caption);

Widget buildPaperlessSettingsWorkspace(String routeName, PaperlessSettingsBuilder? page) =>
    FutureBuilder<String>(
      future: resolvePaperlessMenuName('82004'),
      builder: (context, snapshot) {
        final caption = snapshot.data;
        if (caption == null) {
          return Center(child: Text(snapshot.hasError ? 'โหลดชื่อเมนูไม่สำเร็จ' : 'กำลังโหลด'));
        }
        return buildPaperlessWorkspaceShell(
          pageTitle: caption,
          activeMenu: routeName,
          child: page?.call(context, caption) ?? const Center(child: Text('อยู่ระหว่างพัฒนา')),
        );
      },
    );

void configurePaperlessFeatureHost(
  PaperlessWorkspaceShellBuilder builder, {
  JsonApiClient Function()? apiClientFactory,
  void Function(JsonApiClient)? apiClientDisposer,
  Future<String> Function(String)? resolveMenuName,
}) {
  _workspaceShellBuilder = builder;
  createPaperlessApiClient = apiClientFactory ??
      () => throw StateError('Paperless API client factory is not configured.');
  disposePaperlessApiClient = apiClientDisposer ??
      (_) => throw StateError('Paperless API client disposer is not configured.');
  resolvePaperlessMenuName = resolveMenuName ?? (code) async => code;
}

Widget buildFormDesignerWorkspace(String routeName) => FutureBuilder<String>(
  future: resolvePaperlessMenuName('82001'),
  builder: (_, snapshot) {
    final caption = snapshot.data ?? 'ออกแบบแบบฟอร์ม';
    return buildPaperlessWorkspaceShell(
      pageTitle: caption,
      activeMenu: routeName,
      child: FormDesignerPage(
        api: createPaperlessApiClient,
        disposeApi: disposePaperlessApiClient,
        caption: caption,
      ),
    );
  },
);

Widget buildPaperlessWorkspaceShell({
  required String pageTitle,
  required String activeMenu,
  required Widget child,
}) {
  final builder = _workspaceShellBuilder;
  if (builder == null) {
    throw StateError('Paperless feature host is not configured.');
  }
  return builder(pageTitle: pageTitle, activeMenu: activeMenu, child: child);
}
