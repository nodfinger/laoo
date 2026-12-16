import 'features/my_system/approval_assignment_page.dart' as purchase_approval_settings;
import 'features/my_system/menu_data_access_page.dart' as purchase_access;
import 'dart:convert';
import 'dart:typed_data';
import 'features/profile/pages/user_profile_dialog.dart'
    show userDefaultViewModeNotifier;

import 'package:flutter/material.dart';
import 'features/support/document_number_format/document_number_format_page.dart';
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
import 'package:laoo_patrol/patrol_feature.dart';
import 'package:laoo_digital_checklist/digital_checklist_feature.dart';
import 'package:laoo_intranet/intranet_feature.dart';
import 'package:laoo_paperless/paperless_feature.dart';
import 'package:laoo_purchasing/purchasing_feature.dart';
import 'package:laoo_sap_pms/sap_pms_feature.dart';
import 'features/home/presentation/pages/purchase_approval_detail_dialog.dart';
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
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import 'package:printing/printing.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;

import 'app/laoo_app.dart';
import 'app/theme/laoo_design_tokens.dart';
import 'app/theme/laoo_typography.dart';
import 'app/theme/workspace_theme_presets.dart';
import 'core/api/api_client.dart';
import 'core/api/api_exception.dart';
import 'core/auth/app_auth_controller.dart';
import 'core/config/app_config.dart';
import 'core/company_setup/company_setup_controller.dart';
import 'core/company_setup/company_date_formatter.dart';
import 'core/navigation/navigation_menu_repository.dart';
import 'core/navigation/navigation_icon_resolver.dart';
import 'core/widgets/auto_dismiss_message.dart';
import 'core/widgets/list_display_preferences.dart';
import 'core/widgets/timed_snack_bar.dart';
import 'features/support/presentation/widgets/support_workspace_shell.dart';
import 'features/visitor/visitor_slip_pdf_service.dart';

Future<dynamic> _schoolGuardianRequest(
  String path, {
  Map<String, dynamic>? body,
  String? token,
}) async {
  final uri = Uri.parse(AppConfig.apiBaseUrl).resolve(path);
  final headers = <String, String>{
    'Accept': 'application/json',
    if (body != null) 'Content-Type': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };
  final response = body == null
      ? await http
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 30))
      : await http
            .post(uri, headers: headers, body: jsonEncode(body))
            .timeout(const Duration(seconds: 30));
  final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
  if (response.statusCode < 200 || response.statusCode >= 300) {
    final message = decoded is Map<String, dynamic>
        ? decoded['message']?.toString()
        : null;
    throw ApiException(
      message: message ?? 'ไม่สามารถเชื่อมต่อระบบโรงเรียนได้',
      statusCode: response.statusCode,
      details: decoded,
    );
  }
  return decoded;
}

void main() {
  configureDigitalChecklistFeature(
    shell: _buildMeetingWorkspaceShell,
    api: ApiClient.new,
    dispose: (client) => (client as ApiClient).dispose(),
    upload: (path, {required fileName, required bytes, required fields}) async {
      final client = ApiClient();
      try {
        return await client.upload(
          path,
          fileName: fileName,
          bytes: bytes,
          fields: fields,
        );
      } finally {
        client.dispose();
      }
    },
    tokens: _surveyWorkspaceTokens,
    title: (code, fallback) => NavigationMenuRepository().resolveMenuName(
      menuCode: code,
      fallback: fallback,
    ),
    message: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
  );
  configurePatrolFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    uiTokensProvider: _surveyWorkspaceTokens,
  );
  configureSchoolFoodFeatureHost(
    shell: _buildMeetingWorkspaceShell,
    api: ApiClient.new,
    dispose: (client) => (client as ApiClient).dispose(),
    tokens: _surveyWorkspaceTokens,
    portalRequest: _schoolGuardianRequest,
    reportExport: (path, query, fileName) async {
      final client = ApiClient();
      try {
        final bytes = await client.getBytes(path, query: query);
        await FilePicker.platform.saveFile(
          fileName: fileName,
          type: FileType.custom,
          allowedExtensions: const ['csv'],
          bytes: Uint8List.fromList(bytes),
        );
      } finally {
        client.dispose();
      }
    },
    dateText: (value) {
      final setup = companySetupController.current;
      return setup == null
          ? CompanyDateFormatter.formatDateByYearFormat(value, 'AD')
          : CompanyDateFormatter.formatDate(value, setup);
    },
    message: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
  );
  configureSportFeatureHost(
    shell: _buildMeetingWorkspaceShell,
    api: ApiClient.new,
    dispose: (client) => (client as ApiClient).dispose(),
    tokens: _surveyWorkspaceTokens,
    menuIcon: (name) => NavigationIconResolver.resolve(name),
    message: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
  );
  configureMarketFeatureHost(
    shell: _buildMeetingWorkspaceShell,
    api: ApiClient.new,
    dispose: (client) => (client as ApiClient).dispose(),
    tokens: _surveyWorkspaceTokens,
    menuIcon: (name) => NavigationIconResolver.resolve(name),
    dateText: (value) {
      final setup = companySetupController.current;
      return setup == null
          ? CompanyDateFormatter.formatDateByYearFormat(value, 'AD')
          : CompanyDateFormatter.formatDate(value, setup);
    },
    errorText: (error, action) {
      if (error is ApiException) {
        final description = error.description;
        return '$actionไม่สำเร็จ: ${error.message}\nรายละเอียดเพิ่มเติม: ${description ?? 'ตรวจสอบข้อมูลและลองอีกครั้ง'}';
      }
      return '$actionไม่สำเร็จ กรุณาตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง\nรายละเอียดเพิ่มเติม: หากยังพบปัญหาให้ติดต่อผู้ดูแลระบบ';
    },
    message: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
  );
  configureRentalFeatureHost(
    shell: _buildMeetingWorkspaceShell,
    api: ApiClient.new,
    dispose: (client) => (client as ApiClient).dispose(),
    upload: (path, {required fileName, required bytes, required fields}) {
      final client = ApiClient();
      return client
          .upload(path, fileName: fileName, bytes: bytes, fields: fields)
          .whenComplete(client.dispose);
    },
    download: (path, {required fileName}) async {
      final client = ApiClient();
      try {
        final bytes = await client.getBytes(path);
        await FilePicker.platform.saveFile(
          fileName: fileName,
          bytes: Uint8List.fromList(bytes),
        );
      } finally {
        client.dispose();
      }
    },
    tokens: _surveyWorkspaceTokens,
    menuIcon: (name) => NavigationIconResolver.resolve(name),
    errorText: (error, action) {
      if (error is ApiException) {
        return '$actionไม่สำเร็จ: ${error.message}\nรายละเอียดเพิ่มเติม: ${error.description ?? 'ตรวจสอบข้อมูลและลองใหม่'}';
      }
      return '$actionไม่สำเร็จ กรุณาตรวจสอบข้อมูลและลองใหม่\nรายละเอียดเพิ่มเติม: หากยังพบปัญหาให้ติดต่อผู้ดูแลระบบ';
    },
    message: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
  );
  configureBookingFeatureHost(
    shell: _buildMeetingWorkspaceShell,
    api: ApiClient.new,
    dispose: (client) => (client as ApiClient).dispose(),
    tokens: _surveyWorkspaceTokens,
    menuIcon: (name) => NavigationIconResolver.resolve(name),
    errorText: (error, action) {
      if (error is ApiException) {
        return '$actionไม่สำเร็จ: ${error.message} ${error.description ?? ''}';
      }
      return '$actionไม่สำเร็จ กรุณาลองอีกครั้ง';
    },
    message: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
  );
  configurePetFeatureHost(
    shell: _buildMeetingWorkspaceShell,
    api: ApiClient.new,
    dispose: (client) => (client as ApiClient).dispose(),
    tokens: _surveyWorkspaceTokens,
    menuIcon: (name) => NavigationIconResolver.resolve(name),
    dateFormat: (date) {
      final setup = companySetupController.current;
      return setup == null
          ? CompanyDateFormatter.formatDateByYearFormat(date, 'AD')
          : CompanyDateFormatter.formatDate(date, setup);
    },
    upload: (path, {required fileName, required bytes, required fields}) {
      final client = ApiClient();
      return client
          .upload(path, fileName: fileName, bytes: bytes, fields: fields)
          .whenComplete(client.dispose);
    },
    download: (path) async {
      final client = ApiClient();
      try {
        return await client.getBytes(path);
      } finally {
        client.dispose();
      }
    },
    errorText: (error, action) {
      if (error is ApiException) {
        return '$actionไม่สำเร็จ: ${error.message}\nรายละเอียดเพิ่มเติม: ${error.description ?? 'ตรวจสอบข้อมูลและลองใหม่'}';
      }
      return '$actionไม่สำเร็จ กรุณาตรวจสอบข้อมูลและลองใหม่\nรายละเอียดเพิ่มเติม: หากยังพบปัญหาให้ติดต่อผู้ดูแลระบบ';
    },
    message: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
  );
  configureSiteFeatureHost(
    shell: _buildMeetingWorkspaceShell,
    api: ApiClient.new,
    dispose: (client) => (client as ApiClient).dispose(),
    tokens: _surveyWorkspaceTokens,
    menuIcon: (name) => NavigationIconResolver.resolve(name),
    errorText: (error, action) {
      if (error is ApiException) {
        return '$actionไม่สำเร็จ: ${error.message} ${error.description ?? ''}';
      }
      return '$actionไม่สำเร็จ กรุณาลองอีกครั้ง';
    },
    message: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    upload: (path, {required fileName, required bytes, required fields}) {
      final client = ApiClient();
      return client
          .upload(path, fileName: fileName, bytes: bytes, fields: fields)
          .whenComplete(client.dispose);
    },
    download: (path) async {
      final client = ApiClient();
      try {
        return await client.getBytes(path);
      } finally {
        client.dispose();
      }
    },
    publicApiBaseUrl: AppConfig.apiBaseUrl,
    draftScope: () {
      final session = appAuthController.session;
      if (session?.userType != 'COMPANY_USER' ||
          session?.companyId == null ||
          session?.userId == null) {
        return null;
      }
      return '${session!.companyId}:${session.userId}';
    },
  );
  configureSchoolFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    uiTokensProvider: _surveyWorkspaceTokens,
    guardianLogin: (body) =>
        _schoolGuardianRequest('/api/school/guardian/login', body: body),
    guardianPortal: (token) =>
        _schoolGuardianRequest('/api/school/guardian/portal', token: token),
  );
  configureProviderFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    uiTokensProvider: _surveyWorkspaceTokens,
    upload: (path, {required fileName, required bytes, fields}) {
      final client = ApiClient();
      return client
          .upload(path, fileName: fileName, bytes: bytes, fields: fields)
          .whenComplete(client.dispose);
    },
  );
  configureMemoFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    upload: (path, {required fileName, required bytes, fields}) {
      final client = ApiClient();
      return client
          .upload(
            path,
            fileName: fileName,
            bytes: Uint8List.fromList(bytes),
            fields: fields,
          )
          .whenComplete(client.dispose);
    },
    uiTokensProvider: _surveyWorkspaceTokens,
  );
  configureKnowledgeFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    uiTokensProvider: _surveyWorkspaceTokens,
    upload: (path, {required fileName, required bytes, fields}) {
      final client = ApiClient();
      return client
          .upload(path, fileName: fileName, bytes: bytes, fields: fields)
          .whenComplete(client.dispose);
    },
  );
  configureFiveSFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    upload: (path, {required fileName, required bytes, fields}) {
      final client = ApiClient();
      return client
          .upload(path, fileName: fileName, bytes: bytes, fields: fields)
          .whenComplete(client.dispose);
    },
    uiTokensProvider: () {
      final theme = workspaceThemeController.value;
      return LaooWorkspaceUiTokens(
        contentMargin: const EdgeInsets.all(LaooLayout.cardMargin),
        cardPadding: const EdgeInsets.all(LaooLayout.cardPadding),
        sectionSpacing: 6,
        captionFilterSpacing: 6,
        itemSpacing: 6,
        radius: LaooRadius.xs,
        compactBreakpoint: 900,
        paginationHeight: LaooLayout.paginationCardHeight,
        captionStyle: LaooTypography.screenCaptionStyle,
        sectionStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.sectionTitle,
          height: LaooTypography.titleLineHeight,
          fontWeight: LaooTypography.emphasizedWeight,
          color: LaooColors.textPrimary,
        ),
        inputStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.inputText,
          height: LaooTypography.inputLineHeight,
          color: LaooColors.textPrimary,
        ),
        tableStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.tableBody,
          height: LaooTypography.bodyLineHeight,
          color: LaooColors.textPrimary,
        ),
        buttonStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.button,
          fontWeight: LaooTypography.emphasizedWeight,
        ),
        buttonHeight: LaooTypography.buttonHeight,
        primaryColor: theme.primary,
        borderColor: theme.border,
        backgroundColor: LaooColors.background,
      );
    },
  );
  configureSurveyFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    uiTokensProvider: _surveyWorkspaceTokens,
  );
  configureExpenseFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    uiTokensProvider: _surveyWorkspaceTokens,
  );
  configureProjectFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    uiTokensProvider: _surveyWorkspaceTokens,
  );
  configureDocumentControlFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    uiTokensProvider: _surveyWorkspaceTokens,
    upload: (path, {required fileName, required bytes, fields}) {
      final client = ApiClient();
      return client
          .upload(path, fileName: fileName, bytes: bytes, fields: fields)
          .whenComplete(client.dispose);
    },
    filePresenter:
        (
          context, {
          required path,
          required fileName,
          required contentType,
          required download,
        }) async {
          final client = ApiClient();
          try {
            final bytes = await client.getBytes(path);
            if (download) {
              await Printing.sharePdf(
                bytes: Uint8List.fromList(bytes),
                filename: fileName,
              );
              return;
            }
            if (contentType.toLowerCase().contains('pdf')) {
              if (!context.mounted) return;
              await showDialog<void>(
                context: context,
                builder: (previewContext) => Dialog(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: SizedBox(
                    width: 900,
                    height: 720,
                    child: PdfPreview(
                      build: (_) async => Uint8List.fromList(bytes),
                      canChangeOrientation: false,
                      canChangePageFormat: false,
                      canDebug: false,
                    ),
                  ),
                ),
              );
              return;
            }
            await Printing.sharePdf(
              bytes: Uint8List.fromList(bytes),
              filename: fileName,
            );
          } finally {
            client.dispose();
          }
        },
  );
  configureIntranetFeatureHost(
    _buildMeetingWorkspaceShell,
    defaultViewMode: userDefaultViewModeNotifier,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    listDisplayRevision: listDisplayPreferencesRevision,
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    videoBytes: (path) {
      final client = ApiClient();
      return client.getBytes(path).whenComplete(client.dispose);
    },
    upload: (path, bytes, fileName) {
      final client = ApiClient();
      return client
          .upload(
            path,
            fileName: fileName,
            bytes: bytes,
            timeout: const Duration(minutes: 30),
          )
          .whenComplete(client.dispose);
    },
    uiTokensProvider: _surveyWorkspaceTokens,
  );
  configurePaperlessFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    resolveMenuName: (code) => NavigationMenuRepository()
        .resolveMenuName(menuCode: code, fallback: code),
  );
  configurePurchasingFeatureHost(
    _buildMeetingWorkspaceShell,
    approvalBuilder: () => const purchase_approval_settings.ApprovalAssignmentPage(embedded: true),
    numberFormatBuilder: () => const DocumentNumberFormatPage(embedded: true, menuCode: '69002'),
    accessBuilder: (code) => purchase_access.MenuDataAccessPage(menuCode: code),
    detailBuilder: (client, row) => PurchaseApprovalDetailDialog(
      api: client as ApiClient,
      summary: row,
      fromList: true,
    ),
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    listDisplayRevision: listDisplayPreferencesRevision,
    dateFormatter: CompanyDateFormatter.formatDateByYearFormat,
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    uiTokensProvider: _surveyWorkspaceTokens,
    upload: (path, bytes, fileName, fields) {
      final client = ApiClient();
      return client
          .upload(path, fileName: fileName, bytes: bytes, fields: fields)
          .whenComplete(client.dispose);
    },
  );
  configureSapPmsFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    uiTokensProvider: _surveyWorkspaceTokens,
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
  );
  configureVoteFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
  );
  configurePosFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    uiTokensProvider: _surveyWorkspaceTokens,
  );
  configureSalesFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    uiTokensProvider: () {
      final theme = workspaceThemeController.value;
      return LaooWorkspaceUiTokens(
        contentMargin: const EdgeInsets.all(LaooLayout.cardMargin),
        cardPadding: const EdgeInsets.all(LaooLayout.cardPadding),
        sectionSpacing: LaooLayout.listSectionSpacing,
        captionFilterSpacing: LaooLayout.listSectionSpacing,
        itemSpacing: LaooLayout.listItemSpacing,
        radius: LaooRadius.xs,
        compactBreakpoint: 900,
        paginationHeight: LaooLayout.paginationCardHeight,
        captionStyle: LaooTypography.screenCaptionStyle,
        sectionStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.sectionTitle,
          height: LaooTypography.titleLineHeight,
          fontWeight: LaooTypography.emphasizedWeight,
          color: LaooColors.textPrimary,
        ),
        inputStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.inputText,
          height: LaooTypography.inputLineHeight,
          color: LaooColors.textPrimary,
        ),
        tableStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.tableBody,
          height: LaooTypography.bodyLineHeight,
          color: LaooColors.textPrimary,
        ),
        buttonStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.button,
          fontWeight: LaooTypography.emphasizedWeight,
        ),
        buttonHeight: LaooTypography.buttonHeight,
        primaryColor: theme.primary,
        borderColor: theme.border,
        backgroundColor: LaooColors.background,
      );
    },
  );
  configureEvaluationFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    errorText: (error) =>
        error is ApiException ? error.message : 'กรุณาลองใหม่อีกครั้ง',
    dateTimeText: (value) {
      final setup = companySetupController.current;
      final date = setup == null
          ? CompanyDateFormatter.formatDateByYearFormat(value, 'AD')
          : CompanyDateFormatter.formatDate(value, setup);
      final hour = value.hour.toString().padLeft(2, '0');
      final minute = value.minute.toString().padLeft(2, '0');
      return '$date $hour:$minute';
    },
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    uiTokensProvider: () {
      final theme = workspaceThemeController.value;
      return EvaluationUiTokens(
        contentMargin: const EdgeInsets.all(LaooLayout.cardMargin),
        cardPadding: const EdgeInsets.all(LaooLayout.cardPadding),
        sectionSpacing: LaooLayout.listSectionSpacing,
        itemSpacing: LaooLayout.listItemSpacing,
        radius: LaooRadius.xs,
        popupHeaderMinHeight: LaooLayout.popupHeaderMinHeight,
        popupFieldSpacing: LaooLayout.popupFieldSpacing,
        buttonHeight: LaooTypography.buttonHeight,
        paginationCardHeight: LaooLayout.paginationCardHeight,
        compactBreakpoint: 900,
        captionStyle: LaooTypography.screenCaptionStyle,
        sectionStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.sectionTitle,
          height: LaooTypography.titleLineHeight,
          fontWeight: LaooTypography.emphasizedWeight,
          color: LaooColors.textPrimary,
        ),
        inputStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.inputText,
          height: LaooTypography.inputLineHeight,
          color: LaooColors.textPrimary,
        ),
        buttonStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.button,
          fontWeight: LaooTypography.emphasizedWeight,
        ),
        primaryColor: theme.primary,
        borderColor: theme.border,
        backgroundColor: LaooColors.background,
        popupSurfaceColor: LaooColors.white,
        dangerColor: LaooColors.error,
        dangerSurfaceColor: LaooColors.error.withValues(alpha: 0.08),
      );
    },
  );
  configureMeetingFeatureHost(_buildMeetingWorkspaceShell);
  configureQualityFeatureHost(_buildMeetingWorkspaceShell, apiClientFactory: ApiClient.new, apiClientDisposer: (client) => (client as ApiClient).dispose(), showMessage: (context, message, error) => showTimedSnackBar(context, message: message, error: error), pageSize: (card) => card ? (companySetupController.current?.rowCardStd ?? 12) : companySetupController.pageSize, formatDate: (date) => CompanyDateFormatter.formatDateByYearFormat(date, companySetupController.current?.yearFormat ?? 'AD'));
  configureServiceWorkspaceShell(_buildMeetingWorkspaceShell);
  configureServiceAlertPrimary(() => workspaceThemeController.value.primary);
  configureServiceAlertDuration(() => companySetupController.alertDuration);
  configureGatePassFeatureHost(
    _buildMeetingWorkspaceShell,
    listDisplayRevision: listDisplayPreferencesRevision,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    menuTitleResolver: (menuCode, fallback) => NavigationMenuRepository()
        .resolveMenuName(menuCode: menuCode, fallback: fallback),
    messagePresenter: (context, {required message, required error}) =>
        showTimedSnackBar(context, message: message, error: error),
    upload: (path, {required fileName, required bytes}) {
      final client = ApiClient();
      return client
          .upload(path, fileName: fileName, bytes: bytes)
          .whenComplete(client.dispose);
    },
    uiTokensProvider: () {
      final theme = workspaceThemeController.value;
      return GatePassUiTokens(
        contentMargin: const EdgeInsets.all(LaooLayout.cardMargin),
        cardPadding: const EdgeInsets.all(LaooLayout.cardPadding),
        sectionSpacing: LaooLayout.listSectionSpacing,
        itemSpacing: LaooLayout.listItemSpacing,
        radius: LaooRadius.xs,
        buttonHeight: LaooTypography.buttonHeight,
        paginationCardHeight: LaooLayout.paginationCardHeight,
        compactBreakpoint: 900,
        captionStyle: LaooTypography.screenCaptionStyle,
        sectionStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.sectionTitle,
          height: LaooTypography.titleLineHeight,
          fontWeight: LaooTypography.emphasizedWeight,
          color: LaooColors.textPrimary,
        ),
        inputStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.inputText,
          height: LaooTypography.inputLineHeight,
          color: LaooColors.textPrimary,
        ),
        tableStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.tableBody,
          height: LaooTypography.bodyLineHeight,
          color: LaooColors.textPrimary,
        ),
        buttonStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.button,
          fontWeight: LaooTypography.emphasizedWeight,
        ),
        primaryColor: theme.primary,
        borderColor: theme.border,
      );
    },
  );
  configureTimeFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    errorText: (error) =>
        error is ApiException ? error.message : error.toString(),
    messageBuilder: ({required message, required error, required onClose}) =>
        AutoDismissMessage(message: message, error: error, onClose: onClose),
    pageSizeProvider: () => companySetupController.pageSize,
    listLayout: const TimeListLayout(
      contentMargin: EdgeInsets.all(LaooLayout.cardMargin),
      cardPadding: EdgeInsets.all(LaooLayout.cardPadding),
      cardSpacing: LaooLayout.cardSpacing,
      paginationHeight: LaooLayout.paginationCardHeight,
      captionStyle: LaooTypography.screenCaptionStyle,
    ),
    uiTokensProvider: () {
      final theme = workspaceThemeController.value;
      return TimeUiTokens(
        paginationButtonSize: LaooLayout.paginationButtonSize,
        dialogInsetPadding: LaooLayout.dialogInsetPadding,
        popupHeaderMinHeight: LaooLayout.popupHeaderMinHeight,
        popupFieldSpacing: LaooLayout.popupFieldSpacing,
        contentMargin: const EdgeInsets.all(LaooLayout.cardMargin),
        cardPadding: const EdgeInsets.all(LaooLayout.cardPadding),
        cardSpacing: LaooLayout.cardSpacing,
        itemSpacing: 6,
        radius: LaooRadius.xs,
        compactBreakpoint: 900,
        paginationHeight: LaooLayout.paginationCardHeight,
        captionStyle: LaooTypography.screenCaptionStyle,
        sectionStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.sectionTitle,
          height: LaooTypography.titleLineHeight,
          fontWeight: LaooTypography.emphasizedWeight,
          color: LaooColors.textPrimary,
        ),
        inputStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.inputText,
          height: LaooTypography.inputLineHeight,
          color: LaooColors.textPrimary,
        ),
        inputLabelStyle: TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.materialFloatingLabelSource,
          height: LaooTypography.bodyLineHeight,
          color: theme.primary,
        ),
        tableStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.tableBody,
          height: LaooTypography.bodyLineHeight,
          color: LaooColors.textPrimary,
        ),
        buttonStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.button,
          fontWeight: LaooTypography.emphasizedWeight,
        ),
        buttonHeight: LaooTypography.buttonHeight,
        primaryColor: theme.primary,
        borderColor: theme.border,
        backgroundColor: LaooColors.background,
        businessDate: DateTime.now(),
      );
    },
  );
  configureTrainingFeatureHost(
    _buildMeetingWorkspaceShell,
    apiClientFactory: ApiClient.new,
    apiClientDisposer: (client) => (client as ApiClient).dispose(),
    errorText: (error) =>
        error is ApiException ? error.message : error.toString(),
    messageBuilder: ({required message, required error, required onClose}) =>
        AutoDismissMessage(message: message, error: error, onClose: onClose),
    pageSizeProvider: () => companySetupController.pageSize,
    uiTokensProvider: () {
      final theme = workspaceThemeController.value;
      return TrainingUiTokens(
        popupFieldSpacing: LaooLayout.popupFieldSpacing,
        popupHeaderMinHeight: LaooLayout.popupHeaderMinHeight,
        paginationButtonSize: LaooLayout.paginationButtonSize,
        dialogInsetPadding: LaooLayout.dialogInsetPadding,
        workspace: LaooWorkspaceUiTokens(
          contentMargin: const EdgeInsets.all(LaooLayout.cardMargin),
          cardPadding: const EdgeInsets.all(LaooLayout.cardPadding),
          sectionSpacing: LaooLayout.listSectionSpacing,
          captionFilterSpacing: 6,
          itemSpacing: 6,
          radius: LaooRadius.xs,
          compactBreakpoint: 900,
          paginationHeight: LaooLayout.paginationCardHeight,
          captionStyle: LaooTypography.screenCaptionStyle,
          sectionStyle: const TextStyle(
            fontFamily: LaooTypography.fontFamily,
            fontFamilyFallback: LaooTypography.fontFallback,
            fontSize: LaooTypography.sectionTitle,
            height: LaooTypography.titleLineHeight,
            fontWeight: LaooTypography.emphasizedWeight,
            color: LaooColors.textPrimary,
          ),
          inputStyle: const TextStyle(
            fontFamily: LaooTypography.fontFamily,
            fontFamilyFallback: LaooTypography.fontFallback,
            fontSize: LaooTypography.inputText,
            height: LaooTypography.inputLineHeight,
            color: LaooColors.textPrimary,
          ),
          tableStyle: const TextStyle(
            fontFamily: LaooTypography.fontFamily,
            fontFamilyFallback: LaooTypography.fontFallback,
            fontSize: LaooTypography.tableBody,
            height: LaooTypography.bodyLineHeight,
            color: LaooColors.textPrimary,
          ),
          buttonStyle: const TextStyle(
            fontFamily: LaooTypography.fontFamily,
            fontFamilyFallback: LaooTypography.fontFallback,
            fontSize: LaooTypography.button,
            fontWeight: LaooTypography.emphasizedWeight,
          ),
          buttonHeight: LaooTypography.buttonHeight,
          primaryColor: theme.primary,
          borderColor: theme.border,
          backgroundColor: LaooColors.background,
        ),
        primaryColor: theme.primary,
        borderColor: theme.border,
      );
    },
  );
  configureVisitorFeatureHost(
    _buildMeetingWorkspaceShell,
    noticePresenter: (context, message, error) =>
        showTimedSnackBar(context, message: message, error: error),
    uiTokensProvider: () => const VisitorUiTokens(
      cardMargin: LaooLayout.cardMargin,
      cardPadding: LaooLayout.cardPadding,
      cardSpacing: LaooLayout.cardSpacing,
      listSectionSpacing: LaooLayout.listSectionSpacing,
      listItemSpacing: LaooLayout.listItemSpacing,
      paginationCardHeight: LaooLayout.paginationCardHeight,
      paginationButtonSize: LaooLayout.paginationButtonSize,
      popupFieldSpacing: LaooLayout.popupFieldSpacing,
      dialogInsetPadding: LaooLayout.dialogInsetPadding,
      popupHeaderMinHeight: LaooLayout.popupHeaderMinHeight,
      radius: LaooRadius.xs,
      buttonHeight: LaooTypography.buttonHeight,
      buttonFontSize: LaooTypography.button,
      floatingLabelSource: LaooTypography.materialFloatingLabelSource,
      captionStyle: LaooTypography.screenCaptionStyle,
    ),
    slipPresenter: (context, {required visit, required company, companyLogo}) =>
        VisitorSlipPdfService.print(
          visit: visit,
          company: company,
          companyLogo: companyLogo,
        ),
  );
  runApp(const LaooApp());
}

LaooWorkspaceUiTokens _surveyWorkspaceTokens() {
  final theme = workspaceThemeController.value;
  return LaooWorkspaceUiTokens(
    contentMargin: const EdgeInsets.all(LaooLayout.cardMargin),
    cardPadding: const EdgeInsets.all(LaooLayout.cardPadding),
    sectionSpacing: LaooLayout.listSectionSpacing,
    captionFilterSpacing: LaooLayout.listSectionSpacing,
    itemSpacing: LaooLayout.listItemSpacing,
    radius: LaooRadius.xs,
    compactBreakpoint: 900,
    paginationHeight: LaooLayout.paginationCardHeight,
    captionStyle: LaooTypography.screenCaptionStyle,
    sectionStyle: const TextStyle(
      fontFamily: LaooTypography.fontFamily,
      fontFamilyFallback: LaooTypography.fontFallback,
      fontSize: LaooTypography.sectionTitle,
      height: LaooTypography.titleLineHeight,
      fontWeight: LaooTypography.emphasizedWeight,
      color: LaooColors.textPrimary,
    ),
    inputStyle: const TextStyle(
      fontFamily: LaooTypography.fontFamily,
      fontFamilyFallback: LaooTypography.fontFallback,
      fontSize: LaooTypography.inputText,
      height: LaooTypography.inputLineHeight,
      color: LaooColors.textPrimary,
    ),
    tableStyle: const TextStyle(
      fontFamily: LaooTypography.fontFamily,
      fontFamilyFallback: LaooTypography.fontFallback,
      fontSize: LaooTypography.tableBody,
      height: LaooTypography.bodyLineHeight,
      color: LaooColors.textPrimary,
    ),
    buttonStyle: const TextStyle(
      fontFamily: LaooTypography.fontFamily,
      fontFamilyFallback: LaooTypography.fontFallback,
      fontSize: LaooTypography.button,
      fontWeight: LaooTypography.emphasizedWeight,
    ),
    buttonHeight: LaooTypography.buttonHeight,
    primaryColor: theme.primary,
    borderColor: theme.border,
    backgroundColor: LaooColors.background,
  );
}

Widget _buildMeetingWorkspaceShell({
  required String pageTitle,
  required String activeMenu,
  required Widget child,
}) {
  return SupportWorkspaceShell(
    menuScope: WorkspaceMenuScope.company,
    pageTitle: pageTitle,
    activeMenu: activeMenu,
    child: child,
  );
}
