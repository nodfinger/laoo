import 'dart:convert';
import 'dart:math';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:laoo_shared_admin_ui/laoo_shared_admin_ui.dart'
    show FilterHeightSync, filterActionHeightStyle;
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';

import '../../app/theme/laoo_design_tokens.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/auth/app_auth_controller.dart';
import '../../core/company_setup/company_date_formatter.dart';
import '../../core/company_setup/company_setup_controller.dart';
import '../../core/navigation/navigation_menu_repository.dart';
import '../../core/widgets/list_display_preferences.dart';
import '../../core/widgets/timed_snack_bar.dart';
import 'travel_attachment_open.dart';
import 'travel_claim_table_columns.dart';
import 'travel_approval_confirmation_dialog.dart';
import 'approval_manual_selection_dialog.dart';
import 'travel_approval_timeline_dialog.dart';
import 'travel_attachment_selection.dart';
import '../../core/notifications/notification_revision.dart';
import '../company/ocr/business_card_ocr_ui.dart';
import '../support/presentation/widgets/support_workspace_shell.dart';
import '../home/presentation/pages/travel_approval_detail_dialog.dart';

class TravelClaimPage extends StatefulWidget {
  const TravelClaimPage({
    super.key,
    this.initialClaimId,
    this.initialNotificationId,
  });
  final int? initialClaimId;
  final int? initialNotificationId;
  @override
  State<TravelClaimPage> createState() => _TravelClaimPageState();
}

class _TravelClaimPageState extends State<TravelClaimPage> {
  final api = ApiClient(), search = TextEditingController();
  final form = GlobalKey<FormState>();
  final fields = <String, TextEditingController>{
    for (final k in [
      'origin',
      'destination',
      'purpose',
      'workPlace',
      'mapUrl',
      'distance',
      'registration',
      'nights',
      'toll',
      'parking',
      'transport',
      'startTime',
      'endTime',
    ])
      k: TextEditingController(),
  };
  List<Map<String, dynamic>> items = [],
      vehicles = [],
      routes = [],
      rates = [],
      fares = [],
      attachments = [],
      organizations = [];
  final pendingFiles = <PlatformFile>[];
  bool pickingFiles = false;
  final savedImageBytes = <String, Future<Uint8List>>{};
  final cardDetails = <int, Future<dynamic>>{};
  Map<int, Map<String, dynamic>> approvalInbox = {};
  Uint8List? attachmentPreview;
  String? attachmentPreviewName;
  int attachmentPreviewRevision = 0;
  ListDisplayPreferences preferences = const ListDisplayPreferences();
  String title = 'เบิกค่าเดินทาง', query = '';
  Map<String, dynamic>? approvalConfiguration;
  bool approvalConfigurationFailed = false;
  String? filterDivision, filterDepartment, filterFlatRoute;
  final filterClaimants = <String>{},
      filterDates = <String>{},
      filterStatuses = <String>{};
  bool loading = true,
      cards = false,
      editing = false,
      saving = false,
      canCreate = false,
      canEdit = false,
      canDelete = false,
      canPrint = false,
      approvalEnabled = false;
  int page = 1;
  int? claimId, routeId;
  String? vehicle;
  String number = '';
  DateTime claimDate = DateTime.now();
  DateTime? start, end;
  double? lodgingRate, ownerLodging, savedRate, savedFlat, savedLodging;
  int? savedRoute, savedNights;
  String? savedVehicle;
  bool isInterbranch = false;
  bool readOnly = false;
  Map<String, dynamic>? editingRow;
  String requestKey = '';
  bool _initialClaimHandled = false;

  String newRequestKey() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  @override
  void initState() {
    super.initState();
    final userId = appAuthController.session?.userId;
    if (userId != null) filterClaimants.add('$userId');
    listDisplayPreferencesRevision.addListener(loadPreferences);
    load();
  }

  @override
  void didUpdateWidget(covariant TravelClaimPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialClaimId != null &&
        (widget.initialClaimId != oldWidget.initialClaimId ||
            widget.initialNotificationId != oldWidget.initialNotificationId)) {
      _initialClaimHandled = false;
      load();
    }
  }

  @override
  void dispose() {
    listDisplayPreferencesRevision.removeListener(loadPreferences);
    for (final c in fields.values) {
      c.dispose();
    }
    search.dispose();
    api.dispose();
    super.dispose();
  }

  Future<void> loadPreferences() async {
    try {
      final x = await api.get('/api/user-list-display/66001');
      if (mounted && x is Map) {
        setState(
          () => preferences = ListDisplayPreferences.fromJson(
            Map<String, dynamic>.from(x),
          ),
        );
      }
    } catch (_) {}
  }

  List<Map<String, dynamic>> maps(dynamic x) => x is List
      ? x.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : [];
  Future<void> load() async {
    cardDetails.clear();
    try {
      final config = await api.get(
        '/api/company/travel-claims/approval-configuration',
      );
      if (mounted && config is Map) {
        setState(() {
          approvalConfiguration = Map<String, dynamic>.from(config);
          approvalConfigurationFailed = false;
        });
      }
    } catch (_) {
      if (mounted)
        setState(() {
          approvalConfiguration = null;
          approvalConfigurationFailed = true;
        });
    }
    try {
      final menu = await NavigationMenuRepository().findMenu(menuCode: '66001');
      if (mounted && menu != null && menu.name.trim().isNotEmpty) {
        setState(() => title = menu.name);
      }
    } catch (_) {
      // Keep the screen caption even if navigation metadata is unavailable.
    }
    try {
      final data = await api.get('/api/company/travel-claims');
      if (data is! Map) throw StateError('response');
      var inbox = <int, Map<String, dynamic>>{};
      if (data['approvalEnabled'] == true) {
        try {
          final response = await api.get(
            '/api/company/travel-claims/approval-inbox',
          );
          if (response is! List) throw StateError('Invalid approval inbox');
          inbox = {
            for (final row in maps(response))
              if (row['id'] is num) (row['id'] as num).toInt(): row,
          };
        } catch (_) {
          if (mounted) {
            showTimedSnackBar(
              context,
              message: 'โหลดรายการรออนุมัติไม่สำเร็จ กรุณาลองใหม่',
              error: true,
            );
          }
        }
      }
      if (!mounted) return;
      setState(() {
        items = maps(data['items']);
        approvalInbox = inbox;
        approvalEnabled = data['approvalEnabled'] == true;
        if (!approvalEnabled) filterStatuses.clear();
        organizations = maps(data['organizations']);
        if (filterDivision != null &&
            !organizations.any(
              (r) => '${r['id']}' == filterDivision && r['type'] == 'DIV',
            )) {
          filterDivision = null;
        }
        if (filterDepartment != null &&
            !organizations.any(
              (r) =>
                  '${r['id']}' == filterDepartment &&
                  r['type'] == 'DEP' &&
                  (filterDivision == null ||
                      '${r['parentId']}' == filterDivision),
            )) {
          filterDepartment = null;
        }
        filterDates.removeWhere(
          (date) => !items.any((r) => '${r['date']}' == date),
        );
        vehicles = maps(data['vehicles']);
        routes = maps(data['routes']);
        rates = maps(data['rates']);
        fares = maps(data['fares']);
        lodgingRate = (data['lodging'] as num?)?.toDouble();
        canCreate = data['create'] == true;
        canEdit = data['edit'] == true;
        canDelete = data['delete'] == true;
        canPrint = data['print'] == true;
        loading = false;
      });
      await loadPreferences();
      if (mounted && !_initialClaimHandled && widget.initialClaimId != null) {
        _initialClaimHandled = true;
        final matches = items
            .where((row) => row['id'] == widget.initialClaimId)
            .toList();
        if (matches.isNotEmpty &&
            (matches.first['status'] == 'RETURNED' ||
                matches.first['status'] == 'DRAFT') &&
            matches.first['canEdit'] == true) {
          await open(matches.first);
          if (mounted &&
              editing &&
              claimId == widget.initialClaimId &&
              widget.initialNotificationId != null) {
            try {
              await api.post(
                '/api/notifications/${widget.initialNotificationId}/read',
              );
              notificationRevision.value++;
            } catch (_) {
              if (mounted)
                showTimedSnackBar(
                  context,
                  message: 'เปิดเอกสารแล้ว แต่บันทึกการรับทราบไม่สำเร็จ',
                  error: true,
                );
            }
          }
        } else if (mounted) {
          showTimedSnackBar(
            context,
            message:
                'ไม่พบเอกสารตีกลับที่สามารถแก้ไขได้ กรุณาตรวจสอบสิทธิ์หรือสถานะเอกสาร',
            error: true,
          );
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() => loading = false);
        final message = error is ApiException
            ? switch (error.statusCode) {
                401 => 'หมดเวลาการเข้าสู่ระบบ กรุณาเข้าสู่ระบบใหม่',
                403 => 'ไม่มีสิทธิ์ดูใบเบิกค่าเดินทาง กรุณาติดต่อผู้ดูแลระบบ',
                int code when code >= 500 =>
                  'ระบบไม่สามารถโหลดใบเบิกค่าเดินทางได้ กรุณาติดต่อผู้ดูแลระบบ',
                _ => error.message,
              }
            : 'ไม่สามารถโหลดใบเบิกค่าเดินทางได้ กรุณาตรวจสอบการเชื่อมต่อแล้วลองใหม่';
        showTimedSnackBar(context, message: message, error: true);
      }
    }
  }

  String displayDate(DateTime d) => CompanyDateFormatter.formatDateByYearFormat(
    d,
    companySetupController.current?.yearFormat ?? 'AD',
  );

  String displayField(Map<String, dynamic> row, String key) {
    if (key == 'submittedOnBehalf') return row[key] == true ? 'ส่งแทน' : '-';
    if (key == 'origin') {
      String place(String field) {
        final value = '${row[field] ?? ''}'.trim();
        return value.isEmpty ? '-' : value;
      }

      return '${place('origin')} - ${place('destination')}';
    }
    if (key == 'status') {
      return switch (row['status']) {
        'DRAFT' => 'ฉบับร่าง',
        'PENDING' => 'รออนุมัติ',
        'APPROVED' => 'อนุมัติแล้ว',
        'REJECTED' => 'ไม่อนุมัติ',
        'RETURNED' => 'ตีกลับ',
        'CANCELLED' => 'ยกเลิก',
        'HOLD' => 'Hold',
        _ => '${row['status'] ?? '-'}',
      };
    }
    if (key == 'lastSavedAt') {
      final parsed = DateTime.tryParse('${row[key] ?? ''}')?.toLocal();
      if (parsed == null) return '-';
      String two(int value) => value.toString().padLeft(2, '0');
      return '${displayDate(parsed)} ${two(parsed.hour)}:${two(parsed.minute)}';
    }
    if (key == 'travelDates') {
      final from = DateTime.tryParse('${row['travelStart'] ?? ''}');
      final to = DateTime.tryParse('${row['travelEnd'] ?? ''}');
      return '${from == null ? '-' : displayDate(from)} - ${to == null ? '-' : displayDate(to)}';
    }
    final value = row[key];
    if (key == 'date' && value is String) {
      final parsed = DateTime.tryParse(value);
      if (parsed != null) return displayDate(parsed);
    }
    if (key == 'total' && value is num) return formatMoney(value);
    if (value is String && value.trim().isEmpty) return '-';
    return '${value ?? '-'}';
  }

  String formatMoney(num value) {
    final parts = value.toStringAsFixed(2).split('.');
    final integer = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return '$integer.${parts[1]}';
  }

  String displayTableField(Map<String, dynamic> row, String key) {
    if (key == 'total' && row[key] is num) {
      return (row[key] as num)
          .toStringAsFixed(0)
          .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
    }
    return displayField(row, key);
  }

  String iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  double amount(String key) => double.tryParse(fields[key]!.text.trim()) ?? 0;
  bool get samePricing =>
      claimId != null && routeId == savedRoute && vehicle == savedVehicle;
  double? get effectiveLodging =>
      claimId != null && ((savedNights ?? 0) > 0 || amount('nights') == 0)
      ? savedLodging
      : (claimId == null ? lodgingRate : ownerLodging);
  double? get rate {
    if (samePricing) return savedRate;
    for (final r in rates) {
      if (r['code'] == vehicle) return (r['rate'] as num).toDouble();
    }
    return null;
  }

  double? get flat {
    if (samePricing) return savedFlat;
    for (final r in fares) {
      if (r['routeId'] == routeId && r['code'] == vehicle) {
        return (r['amount'] as num).toDouble();
      }
    }
    return null;
  }

  int get days =>
      start == null || end == null ? 0 : end!.difference(start!).inDays + 1;
  double get fuel =>
      (flat ?? (amount('distance') * (rate ?? 0))) * (days < 0 ? 0 : days);
  double get total =>
      fuel +
      (effectiveLodging ?? 0) * amount('nights') +
      amount('toll') +
      amount('parking') +
      amount('transport');
  void resetForm() {
    for (final c in fields.values) {
      c.clear();
    }
    for (final k in ['distance', 'nights', 'toll', 'parking', 'transport']) {
      fields[k]!.text = '0';
    }
    pendingFiles.clear();
    attachments = [];
    savedImageBytes.clear();
    attachmentPreviewRevision++;
    attachmentPreview = null;
    attachmentPreviewName = null;
    claimId = null;
    routeId = null;
    requestKey = newRequestKey();
    readOnly = false;
    isInterbranch = false;
    vehicle = null;
    savedRate = savedFlat = savedLodging = null;
    ownerLodging = null;
    savedRoute = savedNights = null;
    savedVehicle = null;
    number = '';
    claimDate = DateTime.now();
    start = claimDate;
    end = claimDate;
  }

  Future<void> open([Map<String, dynamic>? row]) async {
    editingRow = row;
    resetForm();
    readOnly = row != null && row['canEdit'] != true;
    if (row == null) {
      try {
        final defaults = await api.get(
          '/api/company/travel-claims/vehicle-default',
        );
        if (defaults is Map) {
          final code = defaults['vehicle']?.toString().trim();
          if (code != null &&
              code.isNotEmpty &&
              vehicles.any((v) => '${v['code']}' == code)) {
            vehicle = code;
          }
          fields['registration']!.text =
              defaults['registration']?.toString() ?? '';
          fields['startTime']!.text = defaults['startTime']?.toString() ?? '';
        }
      } catch (_) {
        if (mounted) {
          showTimedSnackBar(
            context,
            message: 'ไม่สามารถโหลดข้อมูลรถเริ่มต้น กรุณาระบุข้อมูลรถ',
            error: true,
          );
        }
      }
    } else {
      try {
        final d = await api.get('/api/company/travel-claims/${row['id']}');
        if (d is! Map || d['item'] is! Map) throw StateError('response');
        final x = Map<String, dynamic>.from(d['item']);
        claimId = x['id'] as int;
        number = '${x['number']}';
        claimDate = DateTime.parse(x['date']);
        start = DateTime.parse(x['start']);
        end = DateTime.parse(x['end']);
        routeId = x['routeId'] as int?;
        isInterbranch = x['isInterbranch'] == true;
        vehicle = x['vehicle'] as String?;
        savedRoute = routeId;
        savedVehicle = vehicle;
        savedRate = (x['rate'] as num?)?.toDouble();
        savedFlat = (x['flat'] as num?)?.toDouble();
        savedLodging = (x['lodgingRate'] as num?)?.toDouble();
        savedNights = x['nights'] as int?;
        ownerLodging = (d['ownerLodging'] as num?)?.toDouble();
        for (final k in fields.keys) {
          fields[k]!.text = '${x[k] ?? ''}';
        }
        attachments = maps(d['attachments']);
      } catch (_) {
        if (mounted) {
          showTimedSnackBar(
            context,
            message: 'โหลดใบเบิกไม่สำเร็จ กรุณาลองใหม่',
            error: true,
          );
        }
        return;
      }
    }
    if (mounted) setState(() => editing = true);
  }

  Future<void> choosePreviousClaim() async {
    final approved = items
        .where((item) => item['approvalStatus'] == 'APPROVED')
        .toList();
    final selected = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('เลือกจากรายการที่ผ่านมา'),
        content: SizedBox(
          width: 900,
          child: approved.isEmpty
              ? const Text('ไม่มีรายการที่ผ่านการอนุมัติ')
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Divider(thickness: .6),
                      for (final item in approved) ...[
                        ListTile(
                          title: Text(
                            '${item['number']}  ·  ${displayDate(DateTime.parse(item['date']))}',
                          ),
                          subtitle: Text(
                            '${item['origin']} → ${item['destination']}  ·  ${NumberFormat('#,##0.00').format(item['total'] ?? 0)} บาท\nวัตถุประสงค์: ${item['purpose'] ?? '-'}',
                          ),
                          trailing: TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: businessCardOcrUi(
                                context,
                              ).primaryColor,
                            ),
                            onPressed: () => Navigator.pop(dialogContext, item),
                            child: const Text('เลือก'),
                          ),
                        ),
                        const Divider(thickness: .6, height: 1),
                      ],
                    ],
                  ),
                ),
        ),
        actions: [
          const Divider(thickness: .6),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('ปิด'),
          ),
        ],
      ),
    );
    if (selected == null || !mounted) return;
    try {
      final response = await api.get(
        '/api/company/travel-claims/${selected['id']}',
      );
      if (response is! Map || response['item'] is! Map)
        throw StateError('response');
      final item = Map<String, dynamic>.from(response['item']);
      if (!mounted) return;
      setState(() {
        routeId = item['routeId'] as int?;
        isInterbranch = item['isInterbranch'] == true;
        vehicle = item['vehicle'] as String?;
        for (final key in fields.keys) {
          fields[key]!.text = '${item[key] ?? ''}';
        }
      });
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'โหลดรายการที่ผ่านมาไม่สำเร็จ กรุณาลองใหม่',
          error: true,
        );
    }
  }

  Future<void> chooseFiles() async {
    if (pickingFiles) return;
    setState(() => pickingFiles = true);
    FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
        allowMultiple: true,
        withData: true,
      );
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'เลือกไฟล์ไม่สำเร็จ กรุณาตรวจสอบไฟล์และลองอีกครั้ง',
          error: true,
        );
      return;
    } finally {
      if (mounted) setState(() => pickingFiles = false);
    }
    if (result == null) return;
    if (!mounted) return;
    final selection = validateTravelAttachments(
      result.files,
      pendingBytes: pendingFiles.fold<int>(0, (sum, file) => sum + file.size),
    );
    final valid = selection.accepted;
    setState(() {
      pendingFiles.addAll(valid);
      final firstImage = valid
          .where((f) => isImageAttachment(f.name) && f.bytes != null)
          .firstOrNull;
      if (firstImage != null) {
        attachmentPreviewRevision++;
        attachmentPreview = firstImage.bytes;
        attachmentPreviewName = firstImage.name;
      }
    });
    if (selection.rejected.isNotEmpty) {
      final rejected = selection.rejected.map((f) => f.name).join(', ');
      showTimedSnackBar(
        context,
        message:
            'แนบไฟล์ไม่ได้: $rejected\nไฟล์ต้องอ่านได้และมีขนาดไม่เกิน 2 MB ต่อไฟล์ รวมไม่เกิน 20 MB',
        error: true,
      );
    }
  }

  Future<void> save({bool submitAfterSaving = false}) async {
    if (!(form.currentState?.validate() ?? false)) return;
    final startDate = start;
    final endDate = end;
    if (startDate == null || endDate == null) {
      showTimedSnackBar(
        context,
        message: 'กรุณาเลือกวันที่เริ่มและวันที่สิ้นสุด',
        error: true,
      );
      return;
    }
    if (endDate.isBefore(startDate)) {
      showTimedSnackBar(
        context,
        message: 'วันที่สิ้นสุดต้องไม่ก่อนวันที่เริ่มเดินทาง',
        error: true,
      );
      return;
    }
    if (iso(startDate) == iso(endDate) &&
        fields['startTime']!.text.isNotEmpty &&
        fields['endTime']!.text.isNotEmpty &&
        fields['endTime']!.text.compareTo(fields['startTime']!.text) < 0) {
      showTimedSnackBar(
        context,
        message: 'เวลาสิ้นสุดต้องไม่ก่อนเวลาเริ่มเดินทาง',
        error: true,
      );
      return;
    }
    if (vehicle == null || (flat == null && rate == null)) {
      showTimedSnackBar(
        context,
        message: 'กรุณาเลือกประเภทรถที่มีอัตราค่าเดินทาง',
        error: true,
      );
      return;
    }
    if (amount('nights') > 0 && effectiveLodging == null) {
      showTimedSnackBar(
        context,
        message: 'ไม่พบอัตราค่าที่พักตามระดับตำแหน่ง กรุณาติดต่อผู้ดูแล',
        error: true,
      );
      return;
    }
    setState(() => saving = true);
    try {
      final body = {
        'claimDate': iso(claimDate),
        'routeId': routeId,
        'origin': fields['origin']!.text.trim(),
        'destination': fields['destination']!.text.trim(),
        'purpose': fields['purpose']!.text.trim(),
        'workPlace': fields['workPlace']!.text.trim(),
        'mapUrl': fields['mapUrl']!.text.trim(),
        'distanceKm': amount('distance'),
        'startDate': iso(startDate),
        'endDate': iso(endDate),
        'startTime': fields['startTime']!.text.isEmpty
            ? null
            : '${fields['startTime']!.text}:00',
        'endTime': fields['endTime']!.text.isEmpty
            ? null
            : '${fields['endTime']!.text}:00',
        'vehicleTypeCode': vehicle,
        'vehicleRegistration': fields['registration']!.text.trim(),
        'nights': int.tryParse(fields['nights']!.text) ?? 0,
        'toll': amount('toll'),
        'parking': amount('parking'),
        'publicTransport': amount('transport'),
        'isInterbranch': isInterbranch,
        'requestKey': requestKey,
        'attachments': pendingFiles
            .map((f) => {'name': f.name, 'base64': base64Encode(f.bytes!)})
            .toList(),
      };
      final response = claimId == null
          ? await api.post('/api/company/travel-claims', body: body)
          : await api.put('/api/company/travel-claims/$claimId', body: body);
      if (response is! Map || response['id'] == null) {
        throw StateError('response');
      }
      claimId = (response['id'] as num).toInt();
      number = '${response['number']}';
      pendingFiles.clear();
      if (!mounted) return;
      showTimedSnackBar(
        context,
        message: response['immediateApproved'] == true
            ? 'บันทึกและอนุมัติใบเบิกค่าเดินทางแล้ว'
            : 'บันทึกใบเบิกค่าเดินทางเรียบร้อยแล้ว',
      );
      try {
        final refreshed = await api.get('/api/company/travel-claims/$claimId');
        if (refreshed is Map) attachments = maps(refreshed['attachments']);
      } catch (_) {
        // The document is already saved; attachment refresh can be retried.
      }
      if (mounted) setState(() {});
      await load();
      editingRow = null;
      for (final item in items) {
        if (item['id'] == claimId) {
          editingRow = item;
          break;
        }
      }
      if (mounted &&
          response['immediateApproved'] != true &&
          submitAfterSaving &&
          approvalEnabled &&
          editingRow?['canSubmit'] == true) {
        await reviewAndSubmit({'id': claimId, 'number': number});
      } else if (mounted && submitAfterSaving) {
        showTimedSnackBar(
          context,
          message:
              'บันทึกเอกสารแล้ว แต่ยังส่งอนุมัติไม่ได้ กรุณาตรวจสอบสิทธิ์และสถานะ',
          error: true,
        );
      }
    } catch (error) {
      if (mounted) {
        showTimedSnackBar(
          context,
          message: error is ApiException
              ? error.message
              : 'บันทึกใบเบิกและไฟล์แนบไม่สำเร็จ\nรายละเอียดเพิ่มเติม: กรุณาตรวจสอบข้อมูลและการเชื่อมต่อแล้วลองใหม่',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> download(Map<String, dynamic> f) async {
    try {
      await openTravelPdf(
        '${f['name']}',
        () async => Uint8List.fromList(
          await api.getBytes(
            '/api/company/travel-claims/$claimId/attachments/${f['id']}',
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        showTimedSnackBar(
          context,
          message: 'เปิดไฟล์ไม่สำเร็จ กรุณาลองใหม่',
          error: true,
        );
      }
    }
  }

  bool isImageAttachment(String name) =>
      RegExp(r'\.(jpe?g|png|webp)$', caseSensitive: false).hasMatch(name);

  Future<Uint8List> savedImage(Map<String, dynamic> file) {
    final documentId = claimId;
    final fileId = file['id'];
    return savedImageBytes.putIfAbsent('$documentId:$fileId', () async {
      final bytes = await api.getBytes(
        '/api/company/travel-claims/$documentId/attachments/$fileId',
      );
      return Uint8List.fromList(bytes);
    });
  }

  Future<void> previewSavedAttachment(Map<String, dynamic> file) async {
    final revision = ++attachmentPreviewRevision;
    try {
      final bytes = await savedImage(file);
      if (!mounted || revision != attachmentPreviewRevision) return;
      showAttachmentImage(Uint8List.fromList(bytes), '${file['name']}');
    } catch (_) {
      if (mounted && revision == attachmentPreviewRevision) {
        showTimedSnackBar(
          context,
          message: 'ไม่สามารถแสดงรูปภาพได้ กรุณาตรวจสอบสิทธิ์และลองใหม่',
          error: true,
        );
      }
    }
  }

  Future<void> previewCardAttachment(
    int documentId,
    Map<String, dynamic> file,
  ) async {
    final name = '${file['name']}';
    Future<Uint8List> bytes() async => Uint8List.fromList(
      await api.getBytes(
        '/api/company/travel-claims/$documentId/attachments/${file['id']}',
      ),
    );
    try {
      if (isImageAttachment(name)) {
        final image = await bytes();
        if (mounted) showAttachmentImage(image, name);
      } else {
        await openTravelPdf(name, bytes);
      }
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'เปิดไฟล์แนบไม่สำเร็จ กรุณาลองอีกครั้ง',
          error: true,
        );
    }
  }

  void showAttachmentImage(Uint8List bytes, String name) {
    final accent = businessCardOcrUi(context).primaryColor;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        title: Row(
          children: [
            Icon(Icons.image_outlined, color: accent),
            const SizedBox(width: 8),
            Expanded(child: Text(name)),
          ],
        ),
        content: SizedBox(
          width: 700,
          height: min(500.0, MediaQuery.sizeOf(dialogContext).height * 0.6),
          child: Column(
            children: [
              const Divider(thickness: 0.6),
              Expanded(
                child: InteractiveViewer(
                  child: Image.memory(bytes, fit: BoxFit.contain),
                ),
              ),
              const Divider(thickness: 0.6),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('ปิด'),
          ),
        ],
      ),
    );
  }

  Future<bool> confirmDelete(String name) async {
    final danger = Theme.of(context).colorScheme.error;
    return await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
              side: BorderSide(color: danger),
            ),
            title: Row(
              children: [
                Icon(Icons.delete_outline, color: danger),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'ยืนยันการลบข้อมูล',
                    style: TextStyle(
                      color: danger,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  color: danger.withValues(alpha: .1),
                  child: Text(name),
                ),
                const SizedBox(height: 12),
                const Text('ข้อมูลที่ลบไม่สามารถเรียกคืนได้'),
                const Divider(thickness: .6),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('ยกเลิก'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: danger),
                onPressed: () => Navigator.pop(dialog, true),
                icon: const Icon(Icons.delete_outline),
                label: const Text('ลบ'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> removeClaim(Map<String, dynamic> row) async {
    if (!await confirmDelete('${row['number']}') || !mounted) return;
    try {
      await api.delete('/api/company/travel-claims/${row['id']}');
      if (mounted) {
        showTimedSnackBar(context, message: 'ลบใบเบิกเรียบร้อยแล้ว');
        await load();
      }
    } catch (_) {
      if (mounted) {
        showTimedSnackBar(
          context,
          message: 'ลบใบเบิกไม่สำเร็จ กรุณาตรวจสอบสิทธิ์และลองใหม่',
          error: true,
        );
      }
    }
  }

  Future<void> removeAttachment(Map<String, dynamic> attachment) async {
    if (!await confirmDelete('${attachment['name']}') || !mounted) return;
    try {
      await api.delete(
        '/api/company/travel-claims/$claimId/attachments/${attachment['id']}',
      );
      if (mounted) {
        setState(() {
          attachments.remove(attachment);
          savedImageBytes.remove('$claimId:${attachment['id']}');
          attachmentPreviewRevision++;
          attachmentPreview = null;
          attachmentPreviewName = null;
        });
        showTimedSnackBar(context, message: 'ลบไฟล์แนบเรียบร้อยแล้ว');
      }
    } catch (_) {
      if (mounted) {
        showTimedSnackBar(
          context,
          message: 'ลบไฟล์แนบไม่สำเร็จ กรุณาตรวจสอบสิทธิ์และลองใหม่',
          error: true,
        );
      }
    }
  }

  Future<void> printClaim([int? targetId]) async {
    final id = targetId ?? claimId;
    if (id == null) return;
    try {
      final result = await api.get('/api/company/travel-claims/$id/print');
      if (result is! Map || result['item'] is! Map) {
        throw StateError('missing claim');
      }
      final item = Map<String, dynamic>.from(result['item'] as Map);
      Uint8List? logoBytes;
      try {
        final logo = await api.get('/api/company-setup/logo');
        if (logo is Map && logo['image'] is String) {
          logoBytes = base64Decode(logo['image'] as String);
        }
      } catch (_) {
        // Printing remains available before a company logo has been configured.
      }
      final fontData = await rootBundle.load(
        'assets/fonts/NotoSansThai-Variable.ttf',
      );
      final font = pw.Font.ttf(fontData.buffer.asByteData());
      final doc = pw.Document(
        theme: pw.ThemeData.withFont(
          base: font,
          bold: font,
        ).copyWith(defaultTextStyle: const pw.TextStyle(fontSize: 9)),
      );
      String date(String key) {
        final d = DateTime.tryParse('${item[key] ?? ''}');
        return d == null ? '-' : displayDate(d);
      }

      String money(String key) => (item[key] as num? ?? 0).toStringAsFixed(2);
      final info = result['printInfo'] is Map
          ? Map<String, dynamic>.from(result['printInfo'] as Map)
          : <String, dynamic>{};
      final vehicleInfo = vehicles
          .where((v) => v['code'] == item['vehicle'])
          .firstOrNull;
      String value(dynamic v) => v == null || '$v'.trim().isEmpty ? '-' : '$v';
      pw.Widget line(String text) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 5),
        child: pw.Text(text),
      );
      pw.Widget pair(String left, String right) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 5),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(child: pw.Text(left)),
            pw.SizedBox(width: 12),
            pw.Expanded(child: pw.Text(right)),
          ],
        ),
      );
      pw.Widget travelPair(
        String leftLabel,
        String leftValue,
        String rightLabel,
        String rightValue,
      ) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 8),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.SizedBox(width: 78, child: pw.Text(leftLabel)),
                  pw.Expanded(child: pw.Text(leftValue)),
                ],
              ),
            ),
            pw.SizedBox(width: 16),
            pw.Expanded(
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.SizedBox(width: 88, child: pw.Text(rightLabel)),
                  pw.Expanded(child: pw.Text(rightValue)),
                ],
              ),
            ),
          ],
        ),
      );
      final start = DateTime.tryParse('${item['start'] ?? ''}');
      final end = DateTime.tryParse('${item['end'] ?? ''}');
      final days = start != null && end != null && !end.isBefore(start)
          ? end.difference(start).inDays + 1
          : null;
      pw.Widget signature(String label) => pw.Expanded(
        child: pw.Column(
          children: [
            pw.SizedBox(height: 32),
            pw.Text('................................................'),
            pw.Text(label),
            pw.Text('วันที่ ........../........../..........'),
          ],
        ),
      );
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(32),
          build: (_) => [
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.SizedBox(
                  width: 80,
                  height: 48,
                  child: logoBytes == null
                      ? pw.SizedBox()
                      : pw.Image(
                          pw.MemoryImage(logoBytes),
                          fit: pw.BoxFit.contain,
                        ),
                ),
                pw.Expanded(
                  child: pw.Column(
                    children: [
                      pw.Text(
                        value(info['companyName']),
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(
                          fontSize: 13,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Text(
                        value(info['address']),
                        textAlign: pw.TextAlign.center,
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(width: 80),
              ],
            ),
            pw.SizedBox(height: 8),
            pw.Center(
              child: pw.Text(
                'ใบอนุมัติเบิก-จ่ายค่าใช้จ่ายในการเดินทาง',
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.SizedBox(height: 10),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text('เลขที่เอกสาร: ${value(item['number'])}'),
                  pw.Text('วันที่: ${date('date')}'),
                ],
              ),
            ),
            pw.SizedBox(height: 10),
            line('เรื่อง ขออนุมัติเบิกค่าใช้จ่ายในการเดินทาง'),
            line(
              'เรียน ..............................................................',
            ),
            pw.SizedBox(height: 10),
            pair(
              'ข้าพเจ้า ${value(info['claimant'])}',
              'ตำแหน่ง ${value(info['position'])}',
            ),
            pair(
              'รหัสพนักงาน ${value(info['employeeCode'])}',
              'ฝ่าย ${value(info['division'])}',
            ),
            pw.SizedBox(height: 10),
            line(
              'ข้าพเจ้าขอเบิกค่าใช้จ่ายในการเดินทางไปปฏิบัติงานนอกสถานที่ ดังนี้',
            ),
            pw.SizedBox(height: 4),
            travelPair(
              'สถานที่ต้นทาง',
              value(item['origin']),
              'สถานที่ปฏิบัติงาน',
              value(item['workPlace']),
            ),
            travelPair(
              'ระหว่างวันที่',
              date('start'),
              'ถึงวันที่',
              date('end'),
            ),
            line('รวมวันที่ไปปฏิบัติงานนอกสถานที่ จำนวน ${days ?? '-'} วัน'),
            pw.SizedBox(height: 5),
            line('วัตถุประสงค์ในการปฏิบัติงานครั้งนี้ เพื่อ'),
            pw.Padding(
              padding: const pw.EdgeInsets.only(left: 20, bottom: 8),
              child: pw.Text(value(item['purpose'])),
            ),
            pw.SizedBox(height: 8),
            pw.Text(
              'ค่าใช้จ่ายที่ขออนุมัติ',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
            pw.Divider(thickness: 0.6),
            line(
              'ประเภทรถ: ${value(vehicleInfo?['name'] ?? item['vehicle'])}     ทะเบียน: ${value(item['registration'])}',
            ),
            line(
              'ระยะทาง: ${value(item['distance'])} กม.     อัตราต่อกิโลเมตร: ${value(item['rate'])} บาท',
            ),
            for (final entry in <MapEntry<String, String>>[
              MapEntry('ค่าเดินทาง / ค่าน้ำมัน', money('fuel')),
              MapEntry('ค่าทางด่วน', money('toll')),
              MapEntry('ค่าที่จอดรถ', money('parking')),
              MapEntry(
                'ค่าที่พัก (${value(item['nights'])} คืน)',
                money('lodging'),
              ),
              MapEntry('ค่ายานพาหนะสาธารณะ', money('transport')),
            ])
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 3),
                child: pw.Row(
                  children: [
                    pw.Expanded(child: pw.Text(entry.key)),
                    pw.Text('${entry.value} บาท'),
                  ],
                ),
              ),
            pw.Divider(thickness: 0.6),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text(
                'รวมจำนวนเงินที่ขอเบิกทั้งสิ้น ${money('total')} บาท',
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.SizedBox(height: 12),
            line('หมายเหตุ: โปรดแนบเอกสารประกอบการพิจารณา'),
            pw.Row(children: [signature('ผู้ขอเบิก'), signature('ผู้อนุมัติ')]),
            pw.SizedBox(height: 18),
            pw.Table(
              border: pw.TableBorder.all(width: 0.6),
              children: [
                pw.TableRow(
                  children: [
                    for (final label in [
                      'ผู้จ่ายเงิน',
                      'ผู้รับเงิน',
                      'ผู้ตรวจสอบบัญชี',
                    ])
                      pw.Container(
                        height: 65,
                        alignment: pw.Alignment.bottomCenter,
                        padding: const pw.EdgeInsets.all(5),
                        child: pw.Text(label),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      );
      await Printing.layoutPdf(
        name: 'travel-claim-${item['number']}.pdf',
        onLayout: (_) => doc.save(),
      );
    } catch (error) {
      if (mounted) {
        showTimedSnackBar(
          context,
          message: error is ApiException
              ? error.message
              : 'ไม่สามารถพิมพ์ใบเบิกค่าเดินทางได้ กรุณาลองใหม่',
          error: true,
        );
      }
    }
  }

  final _approvalInProgress = <int>{};

  Future<bool> confirmApprovalAction(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Divider(thickness: .6),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(message),
              ),
              const Divider(thickness: .6),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('ยืนยัน'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> withdrawApproval(Map<String, dynamic> row) async {
    if (!await confirmApprovalAction(
          'ย้อนกลับ',
          'ต้องการนำใบเบิก ${row['number']} กลับเป็นฉบับร่างหรือไม่',
        ) ||
        !mounted)
      return;
    try {
      await api.post(
        '/api/company/travel-claims/${row['id']}/withdraw-approval',
        body: {},
      );
      if (!mounted) return;
      setState(() => editing = false);
      showTimedSnackBar(context, message: 'นำใบเบิกกลับเป็นฉบับร่างแล้ว');
      await load();
    } catch (error) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: error is ApiException ? error.message : 'ย้อนกลับไม่สำเร็จ',
          error: true,
        );
    }
  }

  Future<void> documentAction(Map<String, dynamic> row, String action) async {
    final label = switch (action) {
      'HOLD' => 'พักเอกสาร',
      'RESUME' => 'ปลด Hold',
      _ => 'ยกเลิกเอกสาร',
    };
    if (!await confirmApprovalAction(
          label,
          'ต้องการ$label ${row['number']} หรือไม่',
        ) ||
        !mounted)
      return;
    try {
      await api.post(
        '/api/company/travel-claims/${row['id']}/document-action',
        body: {'action': action},
      );
      if (!mounted) return;
      setState(() {
        editing = false;
        editingRow = null;
      });
      showTimedSnackBar(context, message: '$label เรียบร้อยแล้ว');
      await load();
    } catch (error) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: error is ApiException ? error.message : 'ดำเนินการไม่สำเร็จ',
          error: true,
        );
    }
  }

  Widget documentActions(Map<String, dynamic> row) => PopupMenuButton<String>(
    tooltip: 'จัดการสถานะเอกสาร',
    padding: EdgeInsets.zero,
    iconSize: 22,
    onSelected: (value) => documentAction(row, value),
    itemBuilder: (_) => [
      if (row['canHold'] == true)
        const PopupMenuItem(value: 'HOLD', child: Text('Hold')),
      if (row['canResume'] == true)
        const PopupMenuItem(value: 'RESUME', child: Text('ปลด Hold')),
      if (row['canCancel'] == true)
        const PopupMenuItem(value: 'CANCEL', child: Text('ยกเลิกเอกสาร')),
    ],
  );

  Future<void> reviewAndSubmit(Map<String, dynamic> row) async {
    final id = (row['id'] as num).toInt();
    if (!_approvalInProgress.add(id)) return;
    setState(() {});
    try {
      final path = '/api/company/travel-claims/$id/personal-approval';
      final review = await api.get(path);
      var recipients = (review['recipients'] as List).cast<Map>();
      var historyConfirmed = false;
      if (!mounted) return;
      if (review['mode'] == 'MANUAL') {
        final employees = (review['employees'] as List).cast<Map>();
        final history = (review['history'] as List).cast<Map>();
        final chosen = await showDialog<List<int>>(
          context: context,
          builder: (_) => ApprovalManualSelectionDialog(
            documentNumber: '${row['number']}',
            employees: employees,
            history: history,
            onConfirmedHistory: () => historyConfirmed = true,
            historySummary: (item) =>
                'การเดินทาง: ${item['origin']} → ${item['destination']}\nวัตถุประสงค์: ${item['purpose'] ?? '-'}',
          ),
        );
        if (chosen == null || !mounted) return;
        recipients = [
          for (final id in chosen)
            employees.firstWhere((employee) => employee['employeeId'] == id),
        ];
      }
      if (recipients.isEmpty) {
        showTimedSnackBar(
          context,
          message: 'ไม่พบลำดับผู้อนุมัติ กรุณาตรวจสอบการตั้งค่า',
          error: true,
        );
        return;
      }
      final confirmed =
          historyConfirmed ||
          (await showDialog<bool>(
                context: context,
                builder: (_) => TravelApprovalConfirmationDialog(
                  number: '${row['number']}',
                  recipients: recipients,
                  futureSegments:
                      (review['futureSegments'] as List? ?? const [])
                          .cast<Map>(),
                ),
              )) ==
              true;
      if (!confirmed || !mounted) return;
      await api.post(
        path,
        body: {
          'routeKey': review['routeKey'],
          'employeeIds': [for (final p in recipients) p['employeeId']],
        },
      );
      if (!mounted) return;
      setState(() {
        editing = false;
        editingRow = null;
      });
      showTimedSnackBar(
        context,
        message: 'ส่งใบเบิกค่าเดินทางเพื่ออนุมัติแล้ว',
      );
      await load();
    } catch (error) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: error is ApiException
              ? error.message
              : 'ตรวจสอบการส่งอนุมัติไม่สำเร็จ',
          error: true,
        );
    } finally {
      _approvalInProgress.remove(id);
      if (mounted) setState(() {});
    }
  }

  Widget rowActions(Map<String, dynamic> row) => IconButtonTheme(
    data: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(32, 36),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (canPrint && row['id'] is num)
          IconButton(
            onPressed: () => printClaim((row['id'] as num).toInt()),
            icon: Icon(
              Icons.print_outlined,
              color: businessCardOcrUi(context).primaryColor,
            ),
            tooltip: 'พิมพ์',
          ),
        if (row['approvalStatus'] == 'APPROVED')
          IconButton(
            tooltip: 'ดำเนินงานหลังอนุมัติ',
            icon: const Icon(Icons.checklist),
            onPressed: () => showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (_) => DocumentWorkflowDialog(
                dateFormatter: (date) =>
                    CompanyDateFormatter.formatDateByYearFormat(
                      date,
                      companySetupController.current?.yearFormat ?? 'AD',
                    ),
                documentNumber: row['number']?.toString(),
                createdAt: row['createdAt'],
                creatorName: row['ownerName']?.toString(),
                loadApproval: () => api.get(
                  '/api/company/travel-claims/${row['id']}/approval-timeline',
                ),
                read: (query) => api.get(
                  '/api/document-workflow/66001/${row['id']}',
                  query: query,
                ),
                load: () =>
                    api.get('/api/document-workflow/66001/${row['id']}'),
                perform: (body) => api.post(
                  '/api/document-workflow/66001/${row['id']}/actions',
                  body: body,
                ),
                onMessage: (message, error) =>
                    showTimedSnackBar(context, message: message, error: error),
                onSuccess: () =>
                    showTimedSnackBar(context, message: 'ทำรายการสำเร็จ'),
              ),
            ),
          ),
        if (row['canEdit'] != true)
          IconButton(
            onPressed: () => open(row),
            icon: Icon(
              Icons.visibility_outlined,
              color: businessCardOcrUi(context).primaryColor,
            ),
            tooltip: 'ดูข้อมูล',
          ),
        if (row['canEdit'] == true)
          IconButton(
            onPressed: () => open(row),
            icon: Icon(
              Icons.edit_outlined,
              color: businessCardOcrUi(context).primaryColor,
            ),
            tooltip: 'แก้ไข',
          ),
        if (row['canDelete'] == true)
          IconButton(
            onPressed: () => removeClaim(row),
            icon: Icon(
              Icons.delete_outline,
              color: Theme.of(context).colorScheme.error,
            ),
            tooltip: 'ลบ',
          ),
        if (row['canSubmit'] == true && approvalEnabled)
          IconButton(
            tooltip: 'ส่งอนุมัติ',
            icon: const Icon(Icons.send_outlined),
            onPressed: _approvalInProgress.contains(row['id'])
                ? null
                : () => reviewAndSubmit(row),
          ),
        if (row['canWithdraw'] == true)
          IconButton(
            tooltip: 'ย้อนกลับเป็นฉบับร่าง',
            icon: const Icon(Icons.undo),
            onPressed: () => withdrawApproval(row),
          ),
        if (approvalEnabled && row['id'] is num)
          IconButton(
            tooltip: 'สายการอนุมัติ',
            icon: Icon(
              Icons.account_tree_outlined,
              color: businessCardOcrUi(context).primaryColor,
            ),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => TravelApprovalTimelineDialog(
                api: api,
                id: (row['id'] as num).toInt(),
              ),
            ),
          ),
        if (row['canHold'] == true ||
            row['canResume'] == true ||
            row['canCancel'] == true)
          SizedBox(width: 32, height: 36, child: documentActions(row)),
        if (row['id'] is num &&
            approvalInbox.containsKey((row['id'] as num).toInt()))
          IconButton(
            tooltip: 'พิจารณาอนุมัติ',
            icon: Icon(
              Icons.fact_check_outlined,
              color: businessCardOcrUi(context).primaryColor,
            ),
            onPressed: () async {
              final result = await showDialog<String>(
                context: context,
                builder: (_) => TravelApprovalDetailDialog(
                  api: api,
                  summary: approvalInbox[(row['id'] as num).toInt()]!,
                ),
              );
              if (result != null && mounted) {
                showTimedSnackBar(
                  context,
                  message: travelApprovalResultMessage(result),
                );
                await load();
              }
            },
          ),
      ],
    ),
  );

  Widget input(
    BuildContext context,
    String key,
    String label, {
    bool required = false,
    bool numeric = false,
  }) => TextFormField(
    controller: fields[key],
    keyboardType: numeric
        ? const TextInputType.numberWithOptions(decimal: true)
        : TextInputType.text,
    decoration: ocrInput(context, label).copyWith(
      suffixIcon: key == 'purpose' && !readOnly
          ? IconButton(
              icon: const Icon(Icons.search),
              tooltip: 'ค้นหาวัตถุประสงค์',
              onPressed: _choosePurpose,
            )
          : null,
    ),
    style: businessCardOcrUi(context).inputStyle,
    onChanged: (_) => setState(() {
      if ((key == 'origin' || key == 'destination') && routeId != null) {
        final route = routes.where((r) => r['id'] == routeId).firstOrNull;
        if (route != null &&
            (fields['origin']!.text != '${route['origin']}' ||
                fields['destination']!.text != '${route['destination']}')) {
          routeId = null;
        }
      }
    }),
    validator: (v) {
      if (required && (v == null || v.trim().isEmpty)) return 'กรุณาระบุ$label';
      if (numeric) {
        final n = double.tryParse(v ?? '');
        if (n == null ||
            n < 0 ||
            !RegExp(
              key == 'nights' ? r'^\d+$' : r'^\d+(\.\d{1,2})?$',
            ).hasMatch(v ?? '')) {
          return 'กรุณาระบุตัวเลขที่ถูกต้อง';
        }
      }
      return null;
    },
  );
  Future<void> _choosePurpose() async {
    try {
      final response = await api.get('/api/company/travel-claims/purposes');
      if (!mounted) return;
      final choices = response is List
          ? response.whereType<String>().toList()
          : <String>[];
      var query = '';
      final selected = await showDialog<String>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            title: const Text('ค้นหาวัตถุประสงค์ปฏิบัติงาน'),
            content: SizedBox(
              width: 480,
              height: 360,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: ocrInput(context, 'ค้นหา', icon: Icons.search),
                    onChanged: (value) =>
                        update(() => query = value.trim().toLowerCase()),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final value in choices.where(
                          (value) => value.toLowerCase().contains(query),
                        )) ...[
                          ListTile(
                            title: Text(
                              value,
                              style: const TextStyle(fontSize: 16),
                            ),
                            onTap: () => Navigator.pop(dialog, value),
                          ),
                          const Divider(height: 1, thickness: .6),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('ปิด'),
              ),
            ],
          ),
        ),
      );
      if (mounted && selected != null)
        setState(() => fields['purpose']!.text = selected);
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'โหลดวัตถุประสงค์ไม่สำเร็จ กรุณาลองอีกครั้ง',
          error: true,
        );
    }
  }

  Widget dateInput(
    BuildContext context,
    String label,
    DateTime? value,
    ValueChanged<DateTime> change,
  ) => OutlinedButton.icon(
    onPressed: () async {
      final d = await showDatePicker(
        context: context,
        initialDate: value ?? claimDate,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
        builder: (context, child) => Theme(
          data: Theme.of(context).copyWith(
            datePickerTheme: Theme.of(context).datePickerTheme.copyWith(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
                side: BorderSide(color: Theme.of(context).dividerColor),
              ),
            ),
          ),
          child: child!,
        ),
      );
      if (d != null) setState(() => change(d));
    },
    icon: const Icon(Icons.calendar_today_outlined),
    label: Text('$label ${value == null ? '' : displayDate(value)}'),
  );
  Widget timeInput(BuildContext context, String key, String label) {
    final controller = fields[key]!;
    final primary = businessCardOcrUi(context).primaryColor;
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.datetime,
      style: businessCardOcrUi(context).inputStyle,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9:]')),
        LengthLimitingTextInputFormatter(5),
      ],
      decoration: ocrInput(context, label).copyWith(
        hintText: 'HH:mm',
        suffixIcon: IconButton(
          tooltip: 'เลือกเวลา',
          icon: Icon(Icons.access_time, color: primary),
          onPressed: () async {
            final parts = controller.text.split(':');
            final hour = parts.length == 2 ? int.tryParse(parts[0]) : null;
            final minute = parts.length == 2 ? int.tryParse(parts[1]) : null;
            final initial =
                hour != null && hour < 24 && minute != null && minute < 60
                ? TimeOfDay(hour: hour, minute: minute)
                : TimeOfDay.now();
            final value = await showTimePicker(
              context: context,
              initialTime: initial,
              builder: (context, child) {
                final theme = Theme.of(context);
                return MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(alwaysUse24HourFormat: true),
                  child: Theme(
                    data: theme.copyWith(
                      timePickerTheme: theme.timePickerTheme.copyWith(
                        backgroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                          side: BorderSide(color: theme.dividerColor),
                        ),
                      ),
                    ),
                    child: child!,
                  ),
                );
              },
            );
            if (value != null && mounted) {
              controller.text =
                  '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
            }
          },
        ),
      ),
      validator: (value) =>
          value == null ||
              value.isEmpty ||
              RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(value)
          ? null
          : 'ระบุเวลาเป็น HH:mm',
    );
  }

  Widget fieldRow(
    List<Widget> children, {
    double threeColumnBreakpoint = 1000,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth < 600
          ? 1
          : children.length > 2 && constraints.maxWidth < threeColumnBreakpoint
          ? 2
          : children.length;
      final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
      return Wrap(
        spacing: 12,
        runSpacing: 14,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
  Widget block(
    BuildContext context,
    String label,
    List<Widget> children, {
    Widget? trailing,
  }) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(label, style: Theme.of(context).textTheme.titleMedium),
              ?trailing,
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    ),
  );
  Widget gap() => const SizedBox(height: 14);
  Widget editor(BuildContext context) {
    final t = businessCardOcrUi(context);
    return Form(
      key: form,
      child: ListView(
        padding: const EdgeInsets.all(LaooLayout.cardMargin),
        children: [
          LaooSurfaceCard(
            tokens: t,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final actions = Wrap(
                  spacing: 8,
                  children: [
                    if (claimId == null)
                      OutlinedButton.icon(
                        onPressed: saving || pickingFiles
                            ? null
                            : choosePreviousClaim,
                        icon: const Icon(Icons.history),
                        label: const Text('เลือกจากรายการที่ผ่านมา'),
                      ),
                    OutlinedButton(
                      onPressed: saving || pickingFiles
                          ? null
                          : () => setState(() => editing = false),
                      child: const Text('ยกเลิก'),
                    ),
                    if (!readOnly)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: t.primaryColor,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: saving || pickingFiles ? null : save,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(
                          approvalConfiguration?['immediate'] == true
                              ? 'บันทึกพร้อมอนุมัติ'
                              : 'บันทึก',
                        ),
                      ),
                    if (approvalEnabled &&
                        approvalConfiguration?['immediate'] != true &&
                        (claimId == null
                            ? canCreate
                            : editingRow?['canSubmit'] == true))
                      OutlinedButton.icon(
                        onPressed: saving || pickingFiles
                            ? null
                            : () => save(submitAfterSaving: true),
                        icon: const Icon(Icons.send_outlined),
                        label: const Text('ส่งอนุมัติ'),
                      ),
                    if (claimId != null && editingRow?['canWithdraw'] == true)
                      OutlinedButton.icon(
                        onPressed: saving
                            ? null
                            : () => withdrawApproval(editingRow!),
                        icon: const Icon(Icons.undo),
                        label: const Text('ย้อนกลับ'),
                      ),
                    if (claimId != null &&
                        (editingRow?['canHold'] == true ||
                            editingRow?['canResume'] == true ||
                            editingRow?['canCancel'] == true))
                      documentActions(editingRow!),
                    if (claimId != null && canPrint)
                      OutlinedButton.icon(
                        onPressed: saving ? null : printClaim,
                        icon: const Icon(Icons.print_outlined),
                        label: const Text('พิมพ์'),
                      ),
                  ],
                );
                final caption = WorkspacePageTitle(
                  title:
                      '$title > ${claimId == null
                          ? 'เพิ่ม'
                          : readOnly
                          ? 'ดูข้อมูล'
                          : 'แก้ไข'}',
                  favoriteKey: '66001',
                );
                if (constraints.maxWidth < 420) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      caption,
                      const SizedBox(height: 8),
                      Align(alignment: Alignment.centerRight, child: actions),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: caption),
                    const SizedBox(width: 8),
                    actions,
                  ],
                );
              },
            ),
          ),
          gap(),
          IgnorePointer(
            ignoring: readOnly,
            child: block(context, 'ข้อมูลการเดินทาง', [
              fieldRow([
                InputDecorator(
                  decoration: ocrInput(context, 'เลขที่เอกสาร'),
                  child: Text(
                    number.isEmpty ? 'สร้างอัตโนมัติเมื่อบันทึก' : number,
                    style: t.inputStyle,
                  ),
                ),
                dateInput(context, 'วันที่บันทึกเอกสาร', claimDate, (d) {
                  claimDate = d;
                  if (claimId == null) {
                    start ??= d;
                    end ??= d;
                  }
                }),
                dateInput(context, 'วันที่เริ่มเดินทาง', start, (d) {
                  start = d;
                  end = d;
                }),
                timeInput(context, 'startTime', 'เวลาเริ่ม'),
                dateInput(context, 'วันที่สิ้นสุด', end, (d) => end = d),
                timeInput(context, 'endTime', 'เวลาสิ้นสุด'),
                Card(
                  margin: EdgeInsets.zero,
                  color: t.primaryColor.withValues(alpha: 0.10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('ยอดเบิกรวม', style: t.tableStyle),
                        Text(
                          '฿${total.toStringAsFixed(2)}',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                color: t.primaryColor,
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                        Text(
                          'จำนวนวัน ${days < 0 ? 0 : days} วัน',
                          style: t.tableStyle.copyWith(color: t.primaryColor),
                        ),
                      ],
                    ),
                  ),
                ),
              ]),
              gap(),
              fieldRow([
                Builder(
                  builder: (context) {
                    final selected = routes
                        .where((r) => r['id'] == routeId)
                        .firstOrNull;
                    final label = routeId == null
                        ? 'ไม่ระบุ'
                        : selected == null
                        ? 'เส้นทางเดิม (ไม่อยู่ในรายการปัจจุบัน)'
                        : "${selected['origin']} → ${selected['destination']}";
                    return TextFormField(
                      key: ValueKey('route:$routeId'),
                      initialValue: label,
                      readOnly: true,
                      decoration: ocrInput(
                        context,
                        'เส้นทางเหมาจ่าย (ถ้ามี)',
                      ).copyWith(suffixIcon: const Icon(Icons.search)),
                      onTap: () async {
                        var query = '';
                        final choice = await showDialog<String>(
                          context: context,
                          builder: (dialog) => StatefulBuilder(
                            builder: (context, update) => AlertDialog(
                              title: const Text('เส้นทางเหมาจ่าย'),
                              content: SizedBox(
                                width: 420,
                                height: 360,
                                child: Column(
                                  children: [
                                    TextField(
                                      autofocus: true,
                                      decoration: ocrInput(
                                        context,
                                        'ค้นหาเส้นทาง',
                                        icon: Icons.search,
                                      ),
                                      onChanged: (value) => update(
                                        () =>
                                            query = value.trim().toLowerCase(),
                                      ),
                                    ),
                                    Expanded(
                                      child: ListView(
                                        children: [
                                          ListTile(
                                            title: const Text('ไม่ระบุ'),
                                            onTap: () =>
                                                Navigator.pop(dialog, ''),
                                          ),
                                          for (final route in routes.where(
                                            (r) =>
                                                "${r['origin']} ${r['destination']}"
                                                    .toLowerCase()
                                                    .contains(query),
                                          ))
                                            ListTile(
                                              title: Text(
                                                "${route['origin']} → ${route['destination']}",
                                              ),
                                              onTap: () => Navigator.pop(
                                                dialog,
                                                '${route['id']}',
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dialog),
                                  child: const Text('ปิด'),
                                ),
                              ],
                            ),
                          ),
                        );
                        if (choice == null || !mounted) return;
                        setState(() {
                          routeId = choice.isEmpty
                              ? null
                              : int.tryParse(choice);
                          final route = routes
                              .where((r) => r['id'] == routeId)
                              .firstOrNull;
                          if (route != null) {
                            fields['origin']!.text = '${route['origin']}';
                            fields['destination']!.text =
                                '${route['destination']}';
                            fields['workPlace']!.text =
                                '${route['destination']}';
                            fields['distance']!.text = '${route['distance']}';
                          }
                        });
                      },
                    );
                  },
                ),
                input(context, 'origin', 'สถานที่ต้นทาง *', required: true),
                input(
                  context,
                  'destination',
                  'สถานที่ปลายทาง *',
                  required: true,
                ),
              ]),
              gap(),
              fieldRow([
                input(
                  context,
                  'purpose',
                  'วัตถุประสงค์ปฏิบัติงาน *',
                  required: true,
                ),
                input(
                  context,
                  'workPlace',
                  'สถานที่ปฏิบัติงาน *',
                  required: true,
                ),
              ]),
              gap(),
              input(context, 'mapUrl', 'Link Map (ถ้ามี)'),
              gap(),
              fieldRow([
                DropdownButtonFormField<String>(
                  initialValue: vehicle,
                  decoration: ocrInput(context, 'ประเภทรถ *'),
                  items: [
                    if (vehicle != null &&
                        !vehicles.any((v) => v['code'] == vehicle))
                      DropdownMenuItem(
                        value: vehicle,
                        child: const Text(
                          'ประเภทรถเดิม (ไม่มีในรายการปัจจุบัน)',
                        ),
                      ),
                    for (final v in vehicles)
                      DropdownMenuItem(
                        value: '${v['code']}',
                        child: Text('${v['name']}'),
                      ),
                  ],
                  onChanged: (v) => setState(() => vehicle = v),
                  validator: (v) => v == null ? 'กรุณาเลือกประเภทรถ' : null,
                ),
                input(context, 'registration', 'ทะเบียนรถ *', required: true),
                input(
                  context,
                  'distance',
                  'ระยะทาง (กม.) ต่อวัน *',
                  required: true,
                  numeric: true,
                ),
              ]),
              gap(),
              Text(
                'อัตราต่อกิโลเมตร: ${rate?.toStringAsFixed(2) ?? 'ไม่กำหนด'}   ค่าเหมาจ่าย: ${flat?.toStringAsFixed(2) ?? 'ไม่มี'}   รวมค่าน้ำมัน: ${fuel.toStringAsFixed(2)} บาท',
              ),
              const SizedBox(height: 6),
              const Text(
                'ข้อมูลรถ: 1. อ่านจากการเบิกล่าสุด  2. อ่านจากข้อมูลพนักงาน',
              ),
            ]),
          ),
          gap(),
          LayoutBuilder(
            builder: (context, constraints) {
              final sideBySide = constraints.maxWidth >= 1100;
              final expenseWidth = sideBySide
                  ? (constraints.maxWidth - 12) * .62
                  : constraints.maxWidth;
              final attachmentWidth = sideBySide
                  ? (constraints.maxWidth - 12) * .38
                  : constraints.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 14,
                crossAxisAlignment: WrapCrossAlignment.start,
                children: [
                  SizedBox(
                    width: expenseWidth,
                    child: IgnorePointer(
                      ignoring: readOnly,
                      child: block(context, 'ข้อมูลการเบิกจ่าย', [
                        fieldRow([
                          input(
                            context,
                            'toll',
                            'ค่าทางด่วน (บาท)',
                            numeric: true,
                          ),
                          input(
                            context,
                            'parking',
                            'ค่าที่จอดรถ (บาท)',
                            numeric: true,
                          ),
                          input(
                            context,
                            'transport',
                            'ค่ายานพาหนะสาธารณะ (บาท)',
                            numeric: true,
                          ),
                        ], threeColumnBreakpoint: 700),
                        gap(),
                        fieldRow([
                          InputDecorator(
                            decoration: ocrInput(
                              context,
                              'ค่าที่พักต่อคืน (บาท)',
                            ),
                            child: Text(
                              effectiveLodging?.toStringAsFixed(2) ??
                                  'ไม่กำหนด',
                              style: t.inputStyle,
                            ),
                          ),
                          input(
                            context,
                            'nights',
                            'จำนวนคืนที่พัก',
                            numeric: true,
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: t.primaryColor.withValues(alpha: .10),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'รวมค่าที่พัก (บาท)',
                                  style: t.tableStyle.copyWith(
                                    color: t.primaryColor,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  ((effectiveLodging ?? 0) * amount('nights'))
                                      .toStringAsFixed(2),
                                  style: t.inputStyle.copyWith(
                                    color: t.primaryColor,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ], threeColumnBreakpoint: 700),
                      ]),
                    ),
                  ),
                  SizedBox(
                    width: attachmentWidth,
                    child: block(context, 'ไฟล์ประกอบ', [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final narrow = constraints.maxWidth < 700;
                          final left = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!readOnly)
                                OutlinedButton.icon(
                                  onPressed: saving || pickingFiles
                                      ? null
                                      : chooseFiles,
                                  icon: const Icon(Icons.attach_file),
                                  label: const Text('เลือกไฟล์รูปหรือ PDF'),
                                ),
                              const SizedBox(height: 8),
                              if (pickingFiles || saving) ...[
                                const LinearProgressIndicator(),
                                const SizedBox(height: 6),
                                Text(
                                  pickingFiles
                                      ? 'กำลังเตรียมไฟล์'
                                      : 'กำลังบันทึกข้อมูลและไฟล์',
                                ),
                                const SizedBox(height: 8),
                              ],
                              const Text(
                                'รองรับ JPG, PNG, WEBP และ PDF ไม่เกิน 2 MB ต่อไฟล์ รวมไม่เกิน 20 MB',
                              ),
                            ],
                          );
                          final right = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (pendingFiles.isEmpty && attachments.isEmpty)
                                const Text('ยังไม่มีไฟล์ประกอบ'),
                              for (final f in pendingFiles)
                                Card(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: ListTile(
                                    leading:
                                        isImageAttachment(f.name) &&
                                            f.bytes != null
                                        ? InkWell(
                                            onTap: () => showAttachmentImage(
                                              f.bytes!,
                                              f.name,
                                            ),
                                            child: Image.memory(
                                              f.bytes!,
                                              width: 64,
                                              height: 64,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) =>
                                                  const Icon(
                                                    Icons.broken_image_outlined,
                                                  ),
                                            ),
                                          )
                                        : const Icon(
                                            Icons.picture_as_pdf_outlined,
                                          ),
                                    title: isImageAttachment(f.name)
                                        ? null
                                        : Text(f.name),
                                    onTap: f.bytes == null
                                        ? null
                                        : () async {
                                            if (isImageAttachment(f.name)) {
                                              showAttachmentImage(
                                                f.bytes!,
                                                f.name,
                                              );
                                            } else {
                                              try {
                                                await openTravelPdf(
                                                  f.name,
                                                  () async => f.bytes!,
                                                );
                                              } catch (_) {
                                                if (mounted) {
                                                  showTimedSnackBar(
                                                    this.context,
                                                    message:
                                                        'เปิดไฟล์ไม่สำเร็จ กรุณาลองใหม่',
                                                    error: true,
                                                  );
                                                }
                                              }
                                            }
                                          },
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: isImageAttachment(f.name)
                                              ? 'ขยายรูป'
                                              : 'เปิดเอกสาร',
                                          onPressed: f.bytes == null
                                              ? null
                                              : () async {
                                                  if (isImageAttachment(
                                                    f.name,
                                                  )) {
                                                    showAttachmentImage(
                                                      f.bytes!,
                                                      f.name,
                                                    );
                                                  } else {
                                                    try {
                                                      await openTravelPdf(
                                                        f.name,
                                                        () async => f.bytes!,
                                                      );
                                                    } catch (_) {
                                                      if (mounted)
                                                        showTimedSnackBar(
                                                          this.context,
                                                          message:
                                                              'เปิดเอกสารไม่สำเร็จ',
                                                          error: true,
                                                        );
                                                    }
                                                  }
                                                },
                                          icon: Icon(
                                            isImageAttachment(f.name)
                                                ? Icons.zoom_in
                                                : Icons.open_in_new,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'ลบไฟล์ที่เลือก',
                                          onPressed: saving || readOnly
                                              ? null
                                              : () => setState(() {
                                                  pendingFiles.remove(f);
                                                  attachmentPreviewRevision++;
                                                  attachmentPreview = null;
                                                  attachmentPreviewName = null;
                                                }),
                                          icon: const Icon(Icons.close),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              for (final f in attachments)
                                Card(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: ListTile(
                                    leading: isImageAttachment('${f['name']}')
                                        ? FutureBuilder<Uint8List>(
                                            future: savedImage(f),
                                            builder: (context, snapshot) {
                                              if (snapshot.hasError) {
                                                return const Icon(
                                                  Icons.broken_image_outlined,
                                                );
                                              }
                                              if (!snapshot.hasData) {
                                                return const SizedBox(
                                                  width: 64,
                                                  height: 64,
                                                  child: Center(
                                                    child:
                                                        CircularProgressIndicator(),
                                                  ),
                                                );
                                              }
                                              return Image.memory(
                                                snapshot.data!,
                                                width: 64,
                                                height: 64,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, _, _) =>
                                                    const Icon(
                                                      Icons
                                                          .broken_image_outlined,
                                                    ),
                                              );
                                            },
                                          )
                                        : const Icon(
                                            Icons.picture_as_pdf_outlined,
                                          ),
                                    title: isImageAttachment('${f['name']}')
                                        ? null
                                        : Text('${f['name']}'),
                                    onTap: () =>
                                        isImageAttachment('${f['name']}')
                                        ? previewSavedAttachment(f)
                                        : download(f),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip:
                                              isImageAttachment('${f['name']}')
                                              ? 'ขยายรูป'
                                              : 'เปิดเอกสาร',
                                          onPressed: () =>
                                              isImageAttachment('${f['name']}')
                                              ? previewSavedAttachment(f)
                                              : download(f),
                                          icon: Icon(
                                            isImageAttachment('${f['name']}')
                                                ? Icons.zoom_in
                                                : Icons.open_in_new,
                                          ),
                                        ),
                                        if (!readOnly && canEdit)
                                          IconButton(
                                            onPressed: saving
                                                ? null
                                                : () => removeAttachment(f),
                                            icon: Icon(
                                              Icons.delete_outline,
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.error,
                                            ),
                                            tooltip: 'ลบไฟล์',
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          );
                          if (narrow) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                left,
                                const SizedBox(height: 16),
                                right,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: left),
                              const SizedBox(width: 24),
                              Expanded(child: right),
                            ],
                          );
                        },
                      ),
                    ]),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = businessCardOcrUi(context);
    Map<String, String> options(
      String idKey,
      String nameKey,
      Iterable<Map<String, dynamic>> source,
    ) {
      final result = <String, String>{};
      for (final row in source) {
        final id = row[idKey];
        final name = '${row[nameKey] ?? ''}'.trim();
        if (id != null && name.isNotEmpty) result['$id'] = name;
      }
      final entries = result.entries.toList()
        ..sort((a, b) => a.value.compareTo(b.value));
      return Map.fromEntries(entries);
    }

    Widget searchFilter(
      String label,
      String? selected,
      Map<String, String> choices,
      ValueChanged<String?> onSelected, {
      double width = 150,
    }) {
      return SizedBox(
        width: width,
        child: TextFormField(
          key: ValueKey('$label:$selected'),
          initialValue: choices[selected] ?? 'ทั้งหมด',
          readOnly: true,
          decoration: ocrInput(
            context,
            label,
          ).copyWith(suffixIcon: const Icon(Icons.search)),
          onTap: () async {
            var term = '';
            final result = await showDialog<String>(
              context: context,
              builder: (dialog) => StatefulBuilder(
                builder: (context, update) => AlertDialog(
                  title: Text('ค้นหา$label'),
                  content: SizedBox(
                    width: 420,
                    height: 360,
                    child: Column(
                      children: [
                        TextField(
                          autofocus: true,
                          decoration: ocrInput(
                            context,
                            'ค้นหา',
                            icon: Icons.search,
                          ),
                          onChanged: (value) =>
                              update(() => term = value.trim().toLowerCase()),
                        ),
                        Expanded(
                          child: ListView(
                            children: [
                              ListTile(
                                title: const Text('ทั้งหมด'),
                                onTap: () => Navigator.pop(dialog, ''),
                              ),
                              const Divider(height: 1, thickness: .6),
                              for (final entry in choices.entries.where(
                                (entry) =>
                                    entry.value.toLowerCase().contains(term),
                              )) ...[
                                ListTile(
                                  title: Text(
                                    entry.value,
                                    style: const TextStyle(fontSize: 16),
                                  ),
                                  onTap: () => Navigator.pop(dialog, entry.key),
                                ),
                                const Divider(height: 1, thickness: .6),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: const Text('ปิด'),
                    ),
                  ],
                ),
              ),
            );
            if (result != null && mounted)
              onSelected(result.isEmpty ? null : result);
          },
        ),
      );
    }

    Widget multiFilter(
      String label,
      Set<String> selected,
      Map<String, String> choices, {
      double width = 150,
    }) {
      final labels = selected
          .where(choices.containsKey)
          .map((key) => choices[key]!)
          .join(', ');
      return SizedBox(
        width: width,
        child: TextFormField(
          key: ValueKey('$label:$labels'),
          initialValue: labels.isEmpty ? 'ทั้งหมด' : labels,
          readOnly: true,
          decoration: ocrInput(
            context,
            label,
          ).copyWith(suffixIcon: const Icon(Icons.search)),
          onTap: () async {
            final pending = Set<String>.of(selected);
            var term = '';
            final result = await showDialog<Set<String>>(
              context: context,
              builder: (dialog) => StatefulBuilder(
                builder: (context, update) => AlertDialog(
                  title: Text('เลือก$label'),
                  content: SizedBox(
                    width: 420,
                    height: 360,
                    child: Column(
                      children: [
                        TextField(
                          decoration: ocrInput(
                            context,
                            'ค้นหา',
                            icon: Icons.search,
                          ),
                          onChanged: (value) =>
                              update(() => term = value.trim().toLowerCase()),
                        ),
                        Expanded(
                          child: ListView(
                            children: [
                              CheckboxListTile(
                                title: const Text('ทั้งหมด'),
                                value: pending.isEmpty,
                                onChanged: (_) => update(pending.clear),
                              ),
                              const Divider(height: 1, thickness: .6),
                              for (final entry in choices.entries.where(
                                (entry) =>
                                    entry.value.toLowerCase().contains(term),
                              )) ...[
                                CheckboxListTile(
                                  title: Text(
                                    entry.value,
                                    style: const TextStyle(fontSize: 16),
                                  ),
                                  value: pending.contains(entry.key),
                                  onChanged: (checked) => update(() {
                                    if (checked == true) {
                                      pending.add(entry.key);
                                    } else {
                                      pending.remove(entry.key);
                                    }
                                  }),
                                ),
                                const Divider(height: 1, thickness: .6),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    OutlinedButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: const Text('ยกเลิก'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialog, pending),
                      child: const Text('เลือก'),
                    ),
                  ],
                ),
              ),
            );
            if (result != null && mounted) {
              setState(() {
                selected
                  ..clear()
                  ..addAll(result);
                page = 1;
              });
            }
          },
        ),
      );
    }

    final relatedItems = items.where(
      (row) =>
          (filterDivision == null ||
              '${row['divisionId']}' == filterDivision) &&
          (filterDepartment == null ||
              '${row['departmentId']}' == filterDepartment) &&
          (filterClaimants.isEmpty ||
              filterClaimants.contains('${row['claimantId']}')),
    );
    final divisions = options(
      'id',
      'name',
      organizations.where(
        (r) =>
            r['type'] == 'DIV' &&
            (filterDepartment == null && filterClaimants.isEmpty ||
                relatedItems.any(
                  (item) => '${item['divisionId']}' == '${r['id']}',
                )),
      ),
    );
    final departments = options(
      'id',
      'name',
      organizations.where(
        (r) =>
            r['type'] == 'DEP' &&
            (filterDivision == null || '${r['parentId']}' == filterDivision) &&
            (filterClaimants.isEmpty ||
                relatedItems.any(
                  (item) => '${item['departmentId']}' == '${r['id']}',
                )),
      ),
    );
    final claimants = options(
      'claimantId',
      'claimant',
      items.where(
        (r) =>
            (filterDivision == null ||
                '${r['divisionId']}' == filterDivision) &&
            (filterDepartment == null ||
                '${r['departmentId']}' == filterDepartment),
      ),
    );
    final session = appAuthController.session;
    if (session?.userId != null &&
        filterClaimants.contains('${session!.userId}')) {
      claimants.putIfAbsent(
        '${session.userId}',
        () => session.displayName?.trim().isNotEmpty == true
            ? session.displayName!
            : session.username ?? '',
      );
    }
    final dates =
        items
            .map((r) => '${r['date'] ?? ''}')
            .where((s) => DateTime.tryParse(s) != null)
            .toSet()
            .toList()
          ..sort((a, b) => b.compareTo(a));
    final flatRoutes = <String, String>{};
    for (final item in items) {
      if (item['flatRouteId'] != null) {
        flatRoutes['${item['flatRouteId']}'] =
            '${item['origin']} → ${item['destination']}';
      }
    }
    final visible = items
        .where(
          (r) =>
              '${r['number']} ${r['origin']} ${r['destination']} ${r['purpose']}'
                  .toLowerCase()
                  .contains(query.toLowerCase()) &&
              (filterDivision == null ||
                  '${r['divisionId']}' == filterDivision) &&
              (filterDepartment == null ||
                  '${r['departmentId']}' == filterDepartment) &&
              (filterClaimants.isEmpty ||
                  filterClaimants.contains('${r['claimantId']}')) &&
              (filterFlatRoute == null ||
                  '${r['flatRouteId']}' == filterFlatRoute) &&
              (filterDates.isEmpty || filterDates.contains('${r['date']}')) &&
              (!approvalEnabled ||
                  filterStatuses.isEmpty ||
                  filterStatuses.contains(r['status'])),
        )
        .toList();
    final pageSize = companySetupController.pageSize > 0
        ? companySetupController.pageSize.clamp(1, 200)
        : 20;
    final pages = visible.isEmpty ? 1 : (visible.length / pageSize).ceil();
    final current = page.clamp(1, pages);
    final startAt = (current - 1) * pageSize;
    final rows = visible.skip(startAt).take(pageSize).toList();
    final cols = preferences
        .resolve(travelClaimDisplayFields)
        .where((field) => preferences.isVisible(field) && field.key != 'status')
        .toList();
    final showListStatus = preferences.isVisible(
      travelClaimDisplayFields.firstWhere((field) => field.key == 'status'),
    );
    return SupportWorkspaceShell(
      pageTitle: title,
      activeMenu: 'mySystemTravel',
      menuScope: WorkspaceMenuScope.company,
      child: editing
          ? editor(context)
          : LayoutBuilder(
              builder: (context, constraints) {
                // Widths include cell padding and the visible action buttons.
                final tableWidth =
                    constraints.maxWidth -
                    t.contentMargin.horizontal -
                    2 * LaooLayout.cardPadding;
                final forcedCard = tableWidth < 600;
                return LaooListWorkspace(
                  tokens: t,
                  caption: LaooSurfaceCard(
                    tokens: t,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final buttons = Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!forcedCard)
                              LaooListCardToggle(
                                tokens: t,
                                cards: cards,
                                onChanged: (v) => setState(() => cards = v),
                              ),
                            if (canCreate && !forcedCard)
                              const SizedBox(width: 8),
                            if (canCreate)
                              FilledButton.icon(
                                onPressed:
                                    approvalConfiguration?['missingPositionLevel'] ==
                                            true ||
                                        approvalConfigurationFailed
                                    ? null
                                    : () => open(),
                                icon: const Icon(Icons.add),
                                label: const Text('เพิ่ม'),
                              ),
                          ],
                        );
                        final caption = Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 12,
                              children: [
                                WorkspacePageTitle(
                                  title: title,
                                  favoriteKey: '66001',
                                ),
                                if (approvalConfiguration?['missingPositionLevel'] ==
                                    true)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.error,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      'ไม่พบระดับตำแหน่ง',
                                      style: TextStyle(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onError,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            if (approvalConfigurationFailed)
                              const Text('ตรวจสอบการตั้งค่าอนุมัติไม่สำเร็จ'),
                            if (approvalConfiguration?['enabled'] == true)
                              Text(
                                approvalConfiguration?['configured'] != true
                                    ? 'ยังไม่ได้กำหนดรูปแบบการอนุมัติ'
                                    : approvalConfiguration?['personal'] == true
                                    ? 'การอนุมัติของคุณ: กำหนดผู้อนุมัติเฉพาะบุคคล'
                                    : 'การอนุมัติของคุณ: ${approvalConfiguration?['patternName'] ?? ''}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        );
                        if (constraints.maxWidth < 420) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              caption,
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: buttons,
                              ),
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: caption),
                            const SizedBox(width: 8),
                            buttons,
                          ],
                        );
                      },
                    ),
                  ),
                  filter: LayoutBuilder(
                    builder: (context, filterConstraints) {
                      final filterWidth = filterConstraints.maxWidth;
                      final firstWidth = filterWidth >= 700
                          ? (filterWidth - 320) / 2
                          : filterWidth;
                      final dateWidth = filterWidth >= 700
                          ? 170.0
                          : filterWidth;
                      final statusWidth = filterWidth >= 700
                          ? 150.0
                          : filterWidth;
                      final secondWidth = filterWidth >= 900
                          ? (filterWidth -
                                    dateWidth -
                                    (approvalEnabled ? statusWidth : 0) -
                                    (approvalEnabled ? 32 : 24)) /
                                3
                          : filterWidth >= 700
                          ? (filterWidth - 24) / 4
                          : filterWidth;
                      return FilterHeightSync(
                        builder: (context, key, height) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                SizedBox(
                                  width: firstWidth,
                                  child: TextField(
                                    key: key,
                                    controller: search,
                                    decoration: ocrInput(
                                      context,
                                      'ค้นหาเลขที่ เส้นทาง หรือวัตถุประสงค์',
                                      icon: Icons.search,
                                    ),
                                    onSubmitted: (_) => setState(() {
                                      query = search.text;
                                      page = 1;
                                    }),
                                  ),
                                ),
                                SizedBox(
                                  height: height,
                                  child: FilledButton.icon(
                                    style: filterActionHeightStyle(height),
                                    onPressed: () => setState(() {
                                      query = search.text;
                                      page = 1;
                                    }),
                                    icon: const Icon(Icons.search),
                                    label: const Text('ค้นหา'),
                                  ),
                                ),
                                SizedBox(
                                  height: height,
                                  child: OutlinedButton.icon(
                                    style: filterActionHeightStyle(height),
                                    onPressed: () => setState(() {
                                      search.clear();
                                      query = '';
                                      filterDivision = filterDepartment =
                                          filterFlatRoute = null;
                                      filterClaimants.clear();
                                      filterDates.clear();
                                      filterStatuses.clear();
                                      page = 1;
                                    }),
                                    icon: const Icon(Icons.filter_alt_off),
                                    label: const Text('ล้าง Filter'),
                                  ),
                                ),
                                searchFilter(
                                  'เส้นทางเหมาจ่าย',
                                  filterFlatRoute,
                                  flatRoutes,
                                  (value) => setState(() {
                                    filterFlatRoute = value;
                                    page = 1;
                                  }),
                                  width: firstWidth,
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (approvalEnabled)
                                  multiFilter('สถานะ', filterStatuses, const {
                                    'DRAFT': 'ฉบับร่าง',
                                    'PENDING': 'รออนุมัติ',
                                    'APPROVED': 'อนุมัติแล้ว',
                                    'REJECTED': 'ไม่อนุมัติ',
                                    'RETURNED': 'ตีกลับ',
                                    'CANCELLED': 'ยกเลิก',
                                    'HOLD': 'Hold',
                                  }, width: statusWidth),
                                searchFilter(
                                  'ฝ่าย',
                                  filterDivision,
                                  divisions,
                                  (value) => setState(() {
                                    filterDivision = value;
                                    filterDepartment = null;
                                    filterClaimants.clear();
                                    page = 1;
                                  }),
                                  width: secondWidth,
                                ),
                                searchFilter(
                                  'แผนก',
                                  filterDepartment,
                                  departments,
                                  (value) => setState(() {
                                    filterDepartment = value;
                                    filterClaimants.clear();
                                    page = 1;
                                  }),
                                  width: secondWidth,
                                ),
                                multiFilter(
                                  'ชื่อผู้ทำรายการ',
                                  filterClaimants,
                                  claimants,
                                  width: secondWidth,
                                ),
                                multiFilter('วันที่บันทึก', filterDates, {
                                  for (final date in dates)
                                    date: displayDate(DateTime.parse(date)),
                                }, width: dateWidth),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  table: loading
                      ? const Center(child: CircularProgressIndicator())
                      : rows.isEmpty
                      ? const Center(child: Text('ไม่พบข้อมูล'))
                      : (forcedCard || cards)
                      ? ListView.separated(
                          itemCount: rows.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 2),
                          itemBuilder: (context, i) {
                            final r = rows[i];
                            return Card(
                              margin: EdgeInsets.zero,
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: LayoutBuilder(
                                  builder: (context, _) {
                                    final textStyle = t.tableStyle;
                                    Widget value(String label, String text) =>
                                        Text.rich(
                                          TextSpan(
                                            style: textStyle,
                                            children: [
                                              TextSpan(
                                                text: '$label: ',
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              TextSpan(text: text),
                                            ],
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        );
                                    final actions = rowActions(r);
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Wrap(
                                          spacing: 24,
                                          runSpacing: 6,
                                          children: [
                                            for (final field in cols) ...[
                                              if (field.key == 'number' &&
                                                  showListStatus)
                                                value(
                                                  'สถานะ',
                                                  displayField(r, 'status'),
                                                ),
                                              if (field.key ==
                                                      'submittedOnBehalf' &&
                                                  r['submittedOnBehalf'] ==
                                                      true)
                                                value(field.label, '✓')
                                              else if (field.key !=
                                                  'submittedOnBehalf')
                                                value(
                                                  field.label,
                                                  displayField(r, field.key),
                                                ),
                                            ],
                                          ],
                                        ),
                                        FutureBuilder<dynamic>(
                                          future: cardDetails.putIfAbsent(
                                            r['id'] as int,
                                            () => api.get(
                                              '/api/company/travel-claims/${r['id']}',
                                            ),
                                          ),
                                          builder: (context, snapshot) {
                                            if (snapshot.hasError)
                                              return const Text(
                                                'โหลดรายละเอียดและไฟล์แนบไม่สำเร็จ',
                                              );
                                            if (!snapshot.hasData)
                                              return const LinearProgressIndicator();
                                            final data = snapshot.data;
                                            if (data is! Map ||
                                                data['item'] is! Map)
                                              return const Text(
                                                'ไม่พบรายละเอียด',
                                              );
                                            final detail =
                                                Map<String, dynamic>.from(
                                                  data['item'] as Map,
                                                );
                                            final files = maps(
                                              data['attachments'],
                                            );
                                            const categories = {
                                              'fuel': 'ค่าน้ำมัน',
                                              'toll': 'ค่าทางด่วน',
                                              'parking': 'ค่าจอดรถ',
                                              'transport': 'ค่าพาหนะสาธารณะ',
                                              'lodging': 'ค่าที่พัก',
                                            };
                                            return Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                const SizedBox(height: 6),
                                                if (cols.any(
                                                  (field) =>
                                                      field.key ==
                                                      'travelDates',
                                                ))
                                                  Wrap(
                                                    spacing: 24,
                                                    runSpacing: 6,
                                                    children: [
                                                      value(
                                                        'เวลาเริ่ม',
                                                        '${detail['startTime'] ?? '-'}',
                                                      ),
                                                      value(
                                                        'เวลาสิ้นสุด',
                                                        '${detail['endTime'] ?? '-'}',
                                                      ),
                                                    ],
                                                  ),
                                                Wrap(
                                                  spacing: 20,
                                                  runSpacing: 6,
                                                  crossAxisAlignment:
                                                      WrapCrossAlignment.center,
                                                  children: [
                                                    Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 8,
                                                            vertical: 4,
                                                          ),
                                                      color: t.primaryColor
                                                          .withValues(
                                                            alpha: .12,
                                                          ),
                                                      child: Text(
                                                        'ค่าใช้จ่าย',
                                                        style: textStyle
                                                            .copyWith(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              color: t
                                                                  .primaryColor,
                                                            ),
                                                      ),
                                                    ),
                                                    for (final entry
                                                        in categories.entries)
                                                      if ((detail[entry.key]
                                                                  as num? ??
                                                              0) >
                                                          0)
                                                        Text(
                                                          '${entry.value}: ${formatMoney(detail[entry.key] as num)} บาท',
                                                          style: textStyle
                                                              .copyWith(
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                              ),
                                                        ),
                                                    actions,
                                                  ],
                                                ),
                                                if (files.isNotEmpty)
                                                  Wrap(
                                                    spacing: 8,
                                                    children: [
                                                      for (final file in files)
                                                        TextButton.icon(
                                                          onPressed: () =>
                                                              previewCardAttachment(
                                                                r['id'] as int,
                                                                file,
                                                              ),
                                                          icon: const Icon(
                                                            Icons.attach_file,
                                                          ),
                                                          label: Text(
                                                            isImageAttachment(
                                                                  '${file['name']}',
                                                                )
                                                                ? 'รูปภาพ'
                                                                : '${file['name']}',
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                              ],
                                            );
                                          },
                                        ),
                                        const Divider(
                                          height: 12,
                                          thickness: .6,
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                            );
                          },
                        )
                      : Padding(
                          padding: const EdgeInsets.all(LaooLayout.cardPadding),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SizedBox(
                              width: tableWidth,
                              child: SingleChildScrollView(
                                child: DataTable(
                                  horizontalMargin: 4,
                                  columnSpacing: 6,
                                  dividerThickness: .6,
                                  headingTextStyle: t.tableStyle.copyWith(
                                    color: t.primaryColor,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  dataTextStyle: t.tableStyle,
                                  headingRowColor: WidgetStatePropertyAll(
                                    t.primaryColor.withValues(alpha: .12),
                                  ),
                                  columns: [
                                    const DataColumn(
                                      columnWidth: travelClaimIdWidth,
                                      label: Expanded(
                                        child: Text(
                                          'ID',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                    if (!preferences.actionOnRight)
                                      const DataColumn(
                                        columnWidth: travelClaimActionWidth,
                                        label: Expanded(
                                          child: Text(
                                            'Action',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                    for (final c in cols)
                                      DataColumn(
                                        columnWidth: FlexColumnWidth(
                                          c.key == 'origin'
                                              ? 1.6
                                              : c.key == 'number'
                                              ? 1.4
                                              : 1,
                                        ),
                                        label: Expanded(
                                          child: Tooltip(
                                            message: c.label,
                                            child: Text(
                                              c.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (preferences.actionOnRight)
                                      const DataColumn(
                                        columnWidth: travelClaimActionWidth,
                                        label: Expanded(
                                          child: Text(
                                            'Action',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                  ],
                                  rows: [
                                    for (var i = 0; i < rows.length; i++)
                                      DataRow(
                                        cells: [
                                          DataCell(Text('${startAt + i + 1}')),
                                          if (!preferences.actionOnRight)
                                            DataCell(rowActions(rows[i])),
                                          for (final c in cols)
                                            DataCell(
                                              Tooltip(
                                                message: displayTableField(
                                                  rows[i],
                                                  c.key,
                                                ),
                                                child:
                                                    c.key == 'submittedOnBehalf'
                                                    ? (rows[i]['submittedOnBehalf'] ==
                                                              true
                                                          ? Icon(
                                                              Icons.check,
                                                              color: t
                                                                  .primaryColor,
                                                            )
                                                          : const SizedBox.shrink())
                                                    : c.key == 'number' &&
                                                          showListStatus
                                                    ? Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          Flexible(
                                                            child: Text(
                                                              displayField(
                                                                rows[i],
                                                                'status',
                                                              ),
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                color: t
                                                                    .primaryColor,
                                                              ),
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                            width: 8,
                                                          ),
                                                          Flexible(
                                                            child: Text(
                                                              displayTableField(
                                                                rows[i],
                                                                c.key,
                                                              ),
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                            ),
                                                          ),
                                                        ],
                                                      )
                                                    : Text(
                                                        displayTableField(
                                                          rows[i],
                                                          c.key,
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                              ),
                                            ),
                                          if (preferences.actionOnRight)
                                            DataCell(rowActions(rows[i])),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                  pagination: LaooPaginationCard(
                    tokens: t,
                    borderless: true,
                    page: current,
                    pageCount: pages,
                    pageSize: pageSize,
                    total: visible.length,
                    onPrevious: current > 1
                        ? () => setState(() => page = current - 1)
                        : null,
                    onNext: current < pages
                        ? () => setState(() => page = current + 1)
                        : null,
                  ),
                );
              },
            ),
    );
  }
}
