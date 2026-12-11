import 'package:flutter/widgets.dart';

typedef PaperlessWorkspaceShellBuilder =
    Widget Function({
      required String pageTitle,
      required String activeMenu,
      required Widget child,
    });

PaperlessWorkspaceShellBuilder? _workspaceShellBuilder;

void configurePaperlessFeatureHost(
  PaperlessWorkspaceShellBuilder builder,
) {
  _workspaceShellBuilder = builder;
}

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
