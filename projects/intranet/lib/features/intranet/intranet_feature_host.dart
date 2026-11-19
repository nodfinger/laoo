import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'dart:typed_data';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';

typedef IntranetWorkspaceShellBuilder =
    Widget Function({
      required String pageTitle,
      required String activeMenu,
      required Widget child,
    });

IntranetWorkspaceShellBuilder? _workspaceShellBuilder;
JsonApiClient Function()? _apiFactory;
void Function(JsonApiClient)? _apiDisposer;
LaooWorkspaceUiTokens Function()? _tokens;
Future<String> Function(String, String)? _title;
void Function(BuildContext, {required String message, required bool error})?
_message;
Listenable? _displayRevision;
ValueListenable<String>? _defaultViewMode;
Future<dynamic> Function(String, Uint8List, String)? _upload;
Future<List<int>> Function(String)? _videoBytes;

void configureIntranetFeatureHost(
  IntranetWorkspaceShellBuilder builder, {
  JsonApiClient Function()? apiClientFactory,
  void Function(JsonApiClient)? apiClientDisposer,
  LaooWorkspaceUiTokens Function()? uiTokensProvider,
  Future<String> Function(String menuCode, String fallback)? menuTitleResolver,
  void Function(
    BuildContext context, {
    required String message,
    required bool error,
  })?
  messagePresenter,
  Listenable? listDisplayRevision,
  ValueListenable<String>? defaultViewMode,
  Future<dynamic> Function(String, Uint8List, String)? upload,
  Future<List<int>> Function(String)? videoBytes,
}) {
  _workspaceShellBuilder = builder;
  _apiFactory = apiClientFactory;
  _apiDisposer = apiClientDisposer;
  _tokens = uiTokensProvider;
  _title = menuTitleResolver;
  _message = messagePresenter;
  _displayRevision = listDisplayRevision;
  _defaultViewMode = defaultViewMode;
  _upload = upload;
  _videoBytes = videoBytes;
}

Future<List<int>> loadIntranetVideo(String path) =>
    _videoBytes?.call(path) ??
    (throw StateError('Intranet video is not configured.'));

Future<dynamic> uploadIntranetFile(String path, Uint8List bytes, String name) =>
    _upload?.call(path, bytes, name) ??
    (throw StateError('Intranet upload is not configured.'));

Listenable? get intranetListDisplayRevision => _displayRevision;
String get intranetDefaultViewMode => _defaultViewMode?.value ?? 'LIST';

JsonApiClient createIntranetApiClient() =>
    _apiFactory?.call() ??
    (throw StateError('Intranet API client is not configured.'));
void disposeIntranetApiClient(JsonApiClient client) =>
    _apiDisposer?.call(client);
LaooWorkspaceUiTokens get intranetUiTokens =>
    _tokens?.call() ??
    (throw StateError('Intranet UI tokens are not configured.'));
Future<String> resolveIntranetMenuTitle(String code, String fallback) =>
    _title?.call(code, fallback) ?? Future.value(fallback);
void showIntranetMessage(
  BuildContext context, {
  required String message,
  bool error = false,
}) => _message?.call(context, message: message, error: error);

Widget buildIntranetWorkspaceShell({
  required String pageTitle,
  required String activeMenu,
  required Widget child,
}) {
  final builder = _workspaceShellBuilder;
  if (builder == null) {
    throw StateError('Intranet feature host is not configured.');
  }
  return builder(pageTitle: pageTitle, activeMenu: activeMenu, child: child);
}
