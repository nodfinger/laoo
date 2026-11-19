// ignore_for_file: prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_admin_ui/laoo_shared_admin_ui.dart'
    show FilterHeightSync, filterActionHeightStyle;
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'intranet_feature_host.dart';
import 'intranet_greeting_ratio.dart';
import 'intranet_public_editor.dart';
import 'intranet_template_setup.dart';
import 'inline_video_stub.dart' if (dart.library.html) 'inline_video_web.dart';
import 'video_open_stub.dart' if (dart.library.html) 'video_open_web.dart';

part 'intranet_content_view.dart';
part 'intranet_home_views.dart';
part 'intranet_birthday_layout.dart';
part 'intranet_holidays.dart';
part 'intranet_birthday_cards.dart';

class IntranetPage extends StatefulWidget {
  const IntranetPage({required this.menuCode, required this.title, super.key});
  final String menuCode;
  final String title;

  @override
  State<IntranetPage> createState() => _IntranetPageState();
}

class _IntranetPageState extends State<IntranetPage> {
  final publicEditorKey = GlobalKey<IntranetPublicEditorState>();
  final publicEditorActions = ValueNotifier<(bool, bool, bool)>((
    false,
    false,
    false,
  ));
  void updateHolidayView(VoidCallback callback) => setState(callback);
  late final JsonApiClient api = createIntranetApiClient();
  late Future<Map<String, dynamic>> future;
  final search = TextEditingController();
  final days = TextEditingController();
  static const contentTypes = [
    'ANNOUNCEMENT',
    'DOCUMENT',
    'NEWS',
    'ACTIVITY',
    'VIDEO',
  ];
  final contentPublishDays = {
    for (final code in contentTypes) code: TextEditingController(),
  };
  final contentRecentLimits = {
    for (final code in contentTypes) code: TextEditingController(),
  };
  final birthdayDays = TextEditingController();
  final birthdayBefore = TextEditingController();
  final birthdayAfter = TextEditingController();
  String birthdayDisplayMode = 'DAYS';
  String birthdayCardDisplayMode = 'AUTO', welcomeCardDisplayMode = 'AUTO';
  final newEmployeeDays = TextEditingController();
  final newsImageMax = TextEditingController();
  final newsSliderSeconds = TextEditingController();
  final videoSliderSeconds = TextEditingController(text: '5');
  final activityImageMax = TextEditingController();
  final activityCardWidth = TextEditingController();
  final activityCardHeight = TextEditingController();
  String activityTitlePosition = 'TOP';
  final videoMax = TextEditingController();
  List<Map<String, dynamic>> otherServices = [];
  int nextServiceDraftKey = 0;
  final Map<String, TextEditingController> greetingTextFields = {};
  final Map<String, Uint8List> greetingImages = {};
  final Map<String, String> greetingImageTypes = {};
  final Map<String, String> greetingImageNames = {};
  String title = '';
  String status = '';
  String displayedFilter = '';
  String contentTypeFilter = '';
  String approvalSearch = '';
  String approvalStatus = 'PENDING_APPROVAL';
  String type = '';
  int page = 1;
  bool cards = false;
  String holidayBranch = '';
  String birthdayMonthFilter = '';
  late String welcomeMonthFilter = '${DateTime.now().month}';
  late int welcomeYearFilter = DateTime.now().year;
  String birthdayDivision = '';
  String birthdayDepartment = '';
  List<String> contentFieldOrder = const [];
  Set<String> hiddenContentFields = const {};
  bool contentActionOnRight = false;
  bool settingsReady = false;
  bool showCentralMenus = false;
  final Map<String, bool> contentApproval = {};
  final Map<String, int?> contentDefaultApprovers = {};
  bool birthdayEnabled = false;
  bool birthdayAllowLike = true;
  bool birthdayAllowMessage = true;
  bool birthdayAllowImage = true;
  bool newEmployeeWelcomeEnabled = false;
  bool newEmployeeWelcomeAllowLike = true;
  bool newEmployeeWelcomeAllowMessage = true;
  bool newEmployeeWelcomeAllowImage = true;
  bool annualHolidayEnabled = false;
  bool otherServicesEnabled = false;
  bool newsEnabled = false;
  String newsDisplayMode = 'CARD';
  String videoDisplayMode = 'SLIDER';
  bool videoEnabled = false;
  bool activityPhotosEnabled = false;
  static const pageSize = 10;

  @override
  void initState() {
    super.initState();
    cards = intranetDefaultViewMode.toUpperCase() == 'CARD';
    title = widget.title;
    future = _load();
    if (widget.menuCode == '43002' ||
        widget.menuCode == '43007' ||
        widget.menuCode == '43008') {
      intranetListDisplayRevision?.addListener(_loadContentDisplayPreferences);
      _loadContentDisplayPreferences();
    }
    resolveIntranetMenuTitle(widget.menuCode, title).then((value) {
      if (mounted) setState(() => title = value);
    });
  }

  Future<Map<String, dynamic>> _load() async {
    const base = '/api/company/intranet';
    final actions = widget.menuCode == '43004'
        ? const <String, dynamic>{}
        : await api.get(base + '/actions/' + widget.menuCode);
    final options = widget.menuCode == '43001' || widget.menuCode == '43002'
        ? await api.get(base + '/options')
        : const <String, dynamic>{};
    dynamic data;
    if (widget.menuCode == '43001') {
      data = await api.get(base + '/settings');
    } else if (widget.menuCode == '43007' || widget.menuCode == '43008') {
      data = await api.get(
        base +
            (widget.menuCode == '43008'
                ? '/welcome-cards?'
                : '/birthday-cards?') +
            Uri(
              queryParameters: {
                'page': '$page',
                'pageSize': '$pageSize',
                if (search.text.trim().isNotEmpty) 'search': search.text.trim(),
                if (widget.menuCode == '43008') 'month': welcomeMonthFilter,
                if (widget.menuCode == '43008') 'year': '$welcomeYearFilter',
                if (widget.menuCode == '43007' &&
                    birthdayMonthFilter.isNotEmpty)
                  'month': birthdayMonthFilter,
                if (birthdayDivision.isNotEmpty) 'divisionId': birthdayDivision,
                if (birthdayDepartment.isNotEmpty)
                  'departmentId': birthdayDepartment,
              },
            ).query,
      );
    } else if (widget.menuCode == '43006') {
      data = await api.get(
        base +
            '/annual-holidays?' +
            Uri(
              queryParameters: {
                'page': '$page',
                'pageSize': '$pageSize',
                if (search.text.trim().isNotEmpty) 'search': search.text.trim(),
                if (holidayBranch.isNotEmpty) 'branchId': holidayBranch,
              },
            ).query,
      );
    } else if (widget.menuCode == '43002') {
      final query = Uri(
        queryParameters: {
          if (search.text.trim().isNotEmpty) 'search': search.text.trim(),
          if (status.isNotEmpty) 'status': status,
          if (displayedFilter.isNotEmpty) 'displayed': displayedFilter,
          if (contentTypeFilter.isNotEmpty) 'type': contentTypeFilter,
          'page': page.toString(),
          'pageSize': pageSize.toString(),
        },
      ).query;
      data = await api.get(base + '/contents?' + query);
    } else if (widget.menuCode == '43003') {
      data = await api.get(
        base +
            '/approvals?' +
            Uri(queryParameters: {'status': approvalStatus}).query,
      );
    } else if (widget.menuCode == '43004') {
      final query = Uri(
        queryParameters: {
          if (search.text.trim().isNotEmpty) 'search': search.text.trim(),
          if (type.isNotEmpty) 'type': type,
        },
      ).query;
      data = await api.get(base + '/home?' + query);
    } else {
      data = await api.get(base + '/reports');
    }
    return {'data': data, 'actions': actions, 'options': options};
  }

  void reload() {
    setState(() {
      future = _load();
    });
  }

  Future<void> _loadContentDisplayPreferences() async {
    try {
      final result = await api.get('/api/user-list-display/${widget.menuCode}');
      if (!mounted || result is! Map) return;
      setState(() {
        contentFieldOrder =
            (result['order'] is List ? result['order'] as List : const [])
                .whereType<String>()
                .toList();
        hiddenContentFields =
            (result['hidden'] is List ? result['hidden'] as List : const [])
                .whereType<String>()
                .toSet();
        contentActionOnRight = result['actionOnRight'] == true;
      });
    } catch (_) {
      // Use the default layout if preferences cannot be loaded.
    }
  }

  Future<void> run(Future<dynamic> Function() action, String message) async {
    try {
      await action();
      if (!mounted) return;
      showIntranetMessage(context, message: message);
      reload();
    } catch (error) {
      if (!mounted) return;
      showIntranetMessage(context, message: error.toString(), error: true);
    }
  }

  @override
  void dispose() {
    publicEditorActions.dispose();
    if (widget.menuCode == '43002' ||
        widget.menuCode == '43007' ||
        widget.menuCode == '43008') {
      intranetListDisplayRevision?.removeListener(
        _loadContentDisplayPreferences,
      );
    }
    search.dispose();
    days.dispose();
    for (final controller in contentPublishDays.values) {
      controller.dispose();
    }
    for (final controller in contentRecentLimits.values) {
      controller.dispose();
    }
    birthdayDays.dispose();
    birthdayBefore.dispose();
    birthdayAfter.dispose();
    newEmployeeDays.dispose();
    newsImageMax.dispose();
    newsSliderSeconds.dispose();
    videoSliderSeconds.dispose();
    activityImageMax.dispose();
    activityCardWidth.dispose();
    activityCardHeight.dispose();
    videoMax.dispose();
    for (final controller in greetingTextFields.values) {
      controller.dispose();
    }
    disposeIntranetApiClient(api);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => buildIntranetWorkspaceShell(
    pageTitle: title,
    activeMenu: widget.menuCode,
    child: Padding(
      padding: intranetUiTokens.contentMargin,
      child: FutureBuilder<Map<String, dynamic>>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return frame(stateCard('กำลังโหลดข้อมูล...'));
          }
          if (snapshot.hasError) {
            return frame(stateCard('โหลดข้อมูลไม่สำเร็จ', retry: true));
          }
          final result = snapshot.data!;
          final data = mapOf(result['data']);
          final actions = mapOf(result['actions']);
          final options = mapOf(result['options']);
          if (widget.menuCode == '43001')
            return settingsView(data, actions, options);
          if (widget.menuCode == '43002')
            return contentsView(data, actions, options);
          if (widget.menuCode == '43006') return holidaysView(data, actions);
          if (widget.menuCode == '43007' || widget.menuCode == '43008')
            return birthdayCardsView(data, actions);
          if (widget.menuCode == '43003')
            return approvalsView(rowsOf(result['data']), actions);
          if (widget.menuCode == '43004') return homeView(data);
          return reportsView(data);
        },
      ),
    ),
  );

  Widget caption({Widget? trailing}) => LaooCaptionCard(
    tokens: intranetUiTokens,
    leading: Icon(
      Icons.campaign_outlined,
      color: intranetUiTokens.primaryColor,
    ),
    caption: title,
    trailing: trailing,
  );

  Widget frame(Widget child) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      caption(),
      SizedBox(height: intranetUiTokens.sectionSpacing),
      Expanded(child: child),
    ],
  );

  Widget stateCard(String text, {bool retry = false}) => LaooSurfaceCard(
    tokens: intranetUiTokens,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.dynamic_feed_outlined,
            size: 44,
            color: intranetUiTokens.primaryColor,
          ),
          const SizedBox(height: 12),
          Text(text),
          if (retry) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: reload,
              icon: const Icon(Icons.replay_outlined),
              label: const Text('ลองอีกครั้ง'),
            ),
          ],
        ],
      ),
    ),
  );

  InputDecoration input(String label, {IconData? icon}) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(4),
      borderSide: BorderSide(color: intranetUiTokens.borderColor),
    );
    return InputDecoration(
      labelText: label,
      labelStyle: intranetUiTokens.inputStyle,
      floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) {
        return intranetUiTokens.inputStyle.copyWith(
          fontSize: (intranetUiTokens.tableStyle.fontSize ?? 14) / .75,
          color: states.contains(WidgetState.disabled)
              ? Theme.of(context).disabledColor
              : intranetUiTokens.primaryColor,
        );
      }),
      prefixIcon: icon == null ? null : Icon(icon),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(
          color: intranetUiTokens.primaryColor,
          width: 1.5,
        ),
      ),
    );
  }

  static Map<String, dynamic> mapOf(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
  static List<Map<String, dynamic>> rowsOf(dynamic value) => value is List
      ? value.map((item) => Map<String, dynamic>.from(item as Map)).toList()
      : <Map<String, dynamic>>[];
  static String textOf(Map row, String key, [String fallback = '-']) =>
      (row[key] ?? fallback).toString();
  static int intOf(dynamic value) =>
      value is num ? value.toInt() : int.tryParse(value.toString()) ?? 0;
  static int idOf(Map row) => intOf(row['id']);
  static String dateOf(dynamic value) {
    final text = (value ?? '-').toString();
    return text.length >= 16
        ? text.substring(0, 16).replaceFirst('T', ' ')
        : text;
  }

  static String statusLabel(String value) =>
      const {
        'DRAFT': 'ฉบับร่าง',
        'PENDING_APPROVAL': 'รออนุมัติ',
        'PUBLISHED': 'เผยแพร่',
        'RETURNED': 'ส่งกลับแก้ไข',
      }[value] ??
      value;
  static String typeLabel(String value) =>
      const {
        'NEWS': 'ข่าว',
        'ANNOUNCEMENT': 'ประกาศ',
        'ACTIVITY': 'กิจกรรม',
        'DOCUMENT': 'เอกสาร',
        'HOLIDAY': 'วันหยุดประจำปี',
        'VIDEO': 'Video',
      }[value] ??
      value;
}
