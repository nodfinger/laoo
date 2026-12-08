import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import '../time/time_feature_host.dart';
import 'time_correction_repository.dart';
import 'correction_pdf_preview.dart'
    if (dart.library.html) 'correction_pdf_preview_web.dart';

String timeTypesText(dynamic value) {
  final codes = value?.toString().split(',') ?? const <String>[];
  if (codes.isEmpty) return '—';
  return codes
      .map(
        (code) => switch (code) {
          'IN' => 'เวลาเข้างาน',
          'OUT' => 'เวลาออกงาน',
          _ => code,
        },
      )
      .join(', ');
}

class TimeCorrectionPage extends StatefulWidget {
  const TimeCorrectionPage({
    required this.menuCode,
    required this.mode,
    super.key,
  });
  final String menuCode;
  final String mode;

  @override
  State<TimeCorrectionPage> createState() => _TimeCorrectionPageState();
}

class _TimeCorrectionPageState extends State<TimeCorrectionPage> {
  late final JsonApiClient api;
  late final TimeCorrectionRepository repo;
  Map<String, dynamic>? actions;
  List<Map<String, dynamic>> items = [];
  int total = 0;
  int page = 1;
  String? status;
  DateTimeRange? dateRange;
  Map<String, dynamic> filterLookups = {};
  final Map<String, Set<String>> selectedFilters = {};
  bool cards = false;
  bool loading = true;
  String? message;
  bool messageError = false;

  bool get approval => widget.mode == 'approval';

  @override
  void initState() {
    super.initState();
    final today = timeUiTokens.businessDate;
    dateRange = DateTimeRange(
      start: DateTime(today.year, today.month, 1),
      end: DateTime(today.year, today.month + 1, 0),
    );
    api = createTimeApiClient();
    repo = TimeCorrectionRepository(api, widget.mode);
    status = approval ? 'PENDING' : null;
    initialize();
  }

  @override
  void dispose() {
    disposeTimeApiClient(api);
    super.dispose();
  }

  Future<void> initialize() async {
    try {
      final value = await repo.actions();
      if (value['view'] != true) {
        throw StateError('ไม่มีสิทธิ์ดูข้อมูลหน้าจอนี้');
      }
      if (mounted) setState(() => actions = value);
      final lookups = await repo.lookups();
      if (mounted) setState(() => filterLookups = lookups);
      await load();
    } catch (error) {
      showMessage(timeErrorText(error), true);
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> pickFilterDates() async {
    DateTime start = dateRange!.start;
    DateTime? end = dateRange!.end;
    final picked = await showDialog<DateTimeRange>(
      context: context,
      builder: (context) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(
            primary: timeUiTokens.primaryColor,
            surface: Colors.white,
          ),
          datePickerTheme: const DatePickerThemeData(
            backgroundColor: Colors.white,
            rangePickerBackgroundColor: Colors.white,
          ),
        ),
        child: StatefulBuilder(
          builder: (context, update) => TimeActionDialog(
            title: 'เลือกช่วงวันที่',
            icon: Icons.date_range,
            maxWidth: 420,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  color: timeUiTokens.primaryColor.withValues(alpha: .10),
                  child: Text(
                    end == null
                        ? '${displayDate(dateValue(start))} · เลือกวันที่สิ้นสุด'
                        : '${displayDate(dateValue(start))} – ${displayDate(dateValue(end!))}',
                  ),
                ),
                CalendarDatePicker(
                  initialDate: dateRange!.start,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100, 12, 31),
                  onDateChanged: (date) => update(() {
                    if (end != null || date.isBefore(start)) {
                      start = date;
                      end = null;
                    } else {
                      end = date;
                    }
                  }),
                ),
              ],
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('ยกเลิก'),
              ),
              FilledButton(
                onPressed: end == null
                    ? null
                    : () => Navigator.pop(
                        context,
                        DateTimeRange(start: start, end: end!),
                      ),
                child: const Text('ตกลง'),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) setState(() => dateRange = picked);
  }

  Future<void> load({int targetPage = 1}) async {
    setState(() => loading = true);
    try {
      final value = await repo.list(
        status: approval ? 'PENDING' : null,
        filters: {
          for (final entry in selectedFilters.entries)
            if (entry.value.isNotEmpty) entry.key: entry.value.join(','),
          if (dateRange != null) 'fromDate': dateValue(dateRange!.start),
          if (dateRange != null) 'toDate': dateValue(dateRange!.end),
        },
        page: targetPage,
        pageSize: timePageSize,
      );
      if (!mounted) return;
      setState(() {
        items = (value['items'] as List? ?? const [])
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        total = (value['total'] as num?)?.toInt() ?? 0;
        page = (value['page'] as num?)?.toInt() ?? targetPage;
      });
    } catch (error) {
      showMessage(timeErrorText(error), true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void showMessage(String value, bool error) => setState(() {
    message = value;
    messageError = error;
  });

  Future<void> create() async {
    try {
      final lookups = await repo.lookups(forCreate: true);
      final formMode = lookups['formMode'] as String? ?? widget.mode;
      final formRepo = TimeCorrectionRepository(api, formMode);
      if (!mounted) return;
      final value = await showDialog<Map<String, dynamic>>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _CorrectionDialog(
          mode: formMode,
          lookups: lookups,
          loadSessions: formRepo.sessions,
          submit: formRepo.submit,
        ),
      );
      if (value == null) return;
      await load();
      showMessage(
        value['statusCode'] == 'APPROVED'
            ? 'บันทึกและอนุมัติคำขอสำเร็จ'
            : 'ส่งคำขอสำเร็จ',
        false,
      );
    } catch (error) {
      showMessage(timeErrorText(error), true);
    }
  }

  Future<void> open(Map<String, dynamic> row) async {
    try {
      final detail = await repo.get(row['requestId'] as int);
      if (!mounted) return;
      final decision = await showDialog<_DecisionResult>(
        context: context,
        builder: (_) => _RequestDetailDialog(
          value: detail,
          canApprove: approval && actions?['approve'] == true,
          canCancel:
              widget.mode == 'self' &&
              actions?['cancel'] == true &&
              row['statusCode'] == 'PENDING',
        ),
      );
      if (decision == null) return;
      final header = Map<String, dynamic>.from(detail['header'] as Map);
      if (decision.code == 'CANCELLED') {
        await repo.cancel(
          row['requestId'] as int,
          rowVersion: header['rowVersion'] as String,
          reason: decision.reason,
        );
      } else {
        await repo.decide(
          row['requestId'] as int,
          decision: decision.code,
          rowVersion: header['rowVersion'] as String,
          reason: decision.reason,
        );
      }
      await load(targetPage: page);
      showMessage('ดำเนินการคำขอสำเร็จ', false);
    } catch (error) {
      showMessage(timeErrorText(error), true);
    }
  }

  static const filterLabels = {
    'divisions': 'ฝ่าย',
    'departments': 'แผนก',
    'employees': 'พนักงาน',
    'reasons': 'เหตุผล',
    'timeTypes': 'ประเภทเวลา',
    'proxyReasons': 'เหตุผลปรับแทน',
    'statuses': 'สถานะคำขอ',
  };

  List<MapEntry<String, String>> _filterOptions(String key) {
    final people = (filterLookups['employees'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    if (key == 'divisions' || key == 'departments') {
      final prefix = key == 'divisions' ? 'division' : 'department';
      final units = <String, String>{};
      for (final person in people) {
        if (person['${prefix}Id'] != null && person['${prefix}Name'] != null) {
          units['${person['${prefix}Id']}'] = '${person['${prefix}Name']}';
        }
      }
      return units.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    }
    if (key == 'employees') {
      return people.map((p) => MapEntry('${p['id']}', '${p['name']}')).toList();
    }
    if (key == 'timeTypes')
      return const [
        MapEntry('IN', 'เวลาเข้างาน'),
        MapEntry('OUT', 'เวลาออกงาน'),
      ];
    if (key == 'statuses')
      return const [
        MapEntry('PENDING', 'รออนุมัติ'),
        MapEntry('APPROVED', 'อนุมัติแล้ว'),
        MapEntry('REJECTED', 'ไม่อนุมัติ'),
        MapEntry('CANCELLED', 'ยกเลิก'),
      ];
    final name = key == 'reasons' ? 'adjustmentReasons' : 'onBehalfReasons';
    return (filterLookups[name] as List? ?? const [])
        .whereType<Map>()
        .map((item) => MapEntry('${item['id']}', '${item['name']}'))
        .toList();
  }

  Widget _filterControl(String key, String label) {
    final selected = selectedFilters[key] ?? <String>{};
    final options = _filterOptions(key);
    final display = selected.isEmpty
        ? 'ทั้งหมด'
        : selected.length == 1
        ? options
                  .where((item) => selected.contains(item.key))
                  .map((item) => item.value)
                  .firstOrNull ??
              'เลือกแล้ว 1 รายการ'
        : 'เลือกแล้ว ${selected.length} รายการ';
    return InkWell(
      onTap: () => _chooseFilter(key, label),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.search),
        ),
        child: Text(display, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }

  Future<void> _chooseFilter(String key, String label) async {
    final chosen = Set<String>.of(selectedFilters[key] ?? {});
    final controller = TextEditingController();
    final options = _filterOptions(key);
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          backgroundColor: Colors.white,
          title: Text('ค้นหา$label'),
          content: SizedBox(
            width: 520,
            height: 420,
            child: Column(
              children: [
                TextField(
                  controller: controller,
                  decoration: const InputDecoration(
                    labelText: 'ค้นหา',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (_) => update(() {}),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      CheckboxListTile(
                        value: chosen.isEmpty,
                        activeColor: timeUiTokens.primaryColor,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text('ล้างค่าและแสดงทั้งหมด'),
                        onChanged: (_) => update(chosen.clear),
                      ),
                      for (final option in options.where(
                        (item) => item.value.toLowerCase().contains(
                          controller.text.trim().toLowerCase(),
                        ),
                      ))
                        Column(
                          children: [
                            const Divider(height: 0.6, thickness: 0.6),
                            CheckboxListTile(
                              value: chosen.contains(option.key),
                              activeColor: timeUiTokens.primaryColor,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(option.value),
                              onChanged: (value) => update(() {
                                if (value == true) {
                                  chosen.add(option.key);
                                } else {
                                  chosen.remove(option.key);
                                }
                              }),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, chosen),
              child: const Text('ตกลง'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (result != null && mounted)
      setState(() => selectedFilters[key] = result);
  }

  Widget rowActions(Map<String, dynamic> row) {
    final editable =
        widget.mode == 'proxy' &&
        row['isOwner'] == true &&
        row['statusCode'] == 'PENDING';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'ดูรายละเอียด',
          icon: const Icon(Icons.visibility_outlined),
          onPressed: () => open(row),
        ),
        if (editable && actions?['edit'] == true)
          IconButton(
            tooltip: 'แก้ไขหมายเหตุ',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => changePending(row, false),
          ),
        if (editable && actions?['delete'] == true)
          IconButton(
            tooltip: 'ยกเลิกคำขอ',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => changePending(row, true),
          ),
      ],
    );
  }

  Future<void> changePending(Map<String, dynamic> row, bool cancel) async {
    var remark = row['remark'] as String? ?? '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: cancel ? const BorderSide(color: Colors.red) : BorderSide.none,
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(cancel ? 'ยกเลิกคำขอปรับเวลา' : 'แก้ไขหมายเหตุการปรับเวลา'),
            const SizedBox(height: 16),
            const Divider(height: 1),
          ],
        ),
        titleTextStyle: cancel
            ? Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(color: Colors.red)
            : null,
        content: cancel
            ? Text(
                'ยืนยันการยกเลิกคำขอของ ${row['employeeName']} วันที่ ${displayDate(row['workDate'] as String)}?',
              )
            : TextFormField(
                initialValue: remark,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'หมายเหตุการปรับเวลา',
                ),
                onChanged: (value) => remark = value,
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('ปิด'),
          ),
          FilledButton(
            style: cancel
                ? FilledButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                  )
                : null,
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(cancel ? 'ยืนยัน' : 'บันทึก'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await repo.changePending(
        row['requestId'] as int,
        rowVersion: row['rowVersion'] as String,
        cancel: cancel,
        remark: cancel ? null : remark,
      );
      if (!mounted) return;
      await load(targetPage: page);
      if (mounted)
        showMessage(cancel ? 'ยกเลิกคำขอแล้ว' : 'บันทึกหมายเหตุแล้ว', false);
    } catch (error) {
      if (mounted) showMessage(timeErrorText(error), true);
    }
  }

  Widget _buildCards() => ListView.separated(
    padding: timeUiTokens.cardPadding,
    itemCount: items.length,
    separatorBuilder: (_, _) => SizedBox(height: timeUiTokens.itemSpacing),
    itemBuilder: (context, index) {
      final row = items[index];
      return Card(
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: timeUiTokens.primaryColor.withValues(alpha: .1),
            foregroundColor: timeUiTokens.primaryColor,
            child: Text('${(page - 1) * timePageSize + index + 1}'),
          ),
          title: Text('${row['employeeCode']} — ${row['employeeName']}'),
          subtitle: Text(
            '${displayDate('${row['workDate']}')} · ${row['reasonName']}\n'
            'แผนก ${row['departmentName'] ?? '—'} · ประเภทเวลา ${timeTypesText(row['timeTypes'])}\n'
            'ผู้ทำรายการ ${row['actorName'] ?? '—'} · เหตุผลปรับแทน ${row['onBehalfReasonName'] ?? '—'}\n'
            '${statusText('${row['statusCode']}')}',
          ),
          trailing: rowActions(row),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final caption = actions?['caption'] as String? ?? '';
    final pageCount = total == 0 ? 1 : (total / timePageSize).ceil();
    return buildTimeWorkspaceShell(
      pageTitle: caption,
      activeMenu: widget.menuCode,
      child: Stack(
        children: [
          LaooListWorkspace(
            tokens: timeUiTokens.workspace,
            caption: TimeCaptionCard(
              api: api,
              menuCode: widget.menuCode,
              caption: caption,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LaooListCardToggle(
                    tokens: timeUiTokens.workspace,
                    cards: cards,
                    onChanged: (value) => setState(() => cards = value),
                  ),
                  if (!approval && actions?['create'] == true) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 48,
                      child: FilledButton.icon(
                        onPressed: create,
                        icon: const Icon(Icons.add),
                        label: const Text('สร้างคำขอ'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            filter: Wrap(
              spacing: 12,
              runSpacing: 16,
              children: [
                for (final start in [true, false])
                  SizedBox(
                    width: 200,
                    child: InkWell(
                      onTap: pickFilterDates,
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: start ? 'ตั้งแต่วันที่' : 'ถึงวันที่',
                          suffixIcon: const Icon(Icons.calendar_month_outlined),
                        ),
                        child: Text(
                          displayDate(
                            dateValue(
                              start ? dateRange!.start : dateRange!.end,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                FilledButton.icon(
                  onPressed: loading ? null : () => load(),
                  icon: const Icon(Icons.search),
                  label: const Text('ค้นหา'),
                ),
                for (final entry in filterLabels.entries)
                  if (!approval || entry.key != 'statuses')
                    SizedBox(
                      width: 240,
                      child: _filterControl(entry.key, entry.value),
                    ),
              ],
            ),
            table: Padding(
              padding: const EdgeInsets.all(10),
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : cards
                  ? _buildCards()
                  : LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minWidth: constraints.maxWidth,
                          ),
                          child: DataTable(
                            horizontalMargin: 12,
                            columnSpacing: 12,
                            headingTextStyle: timeUiTokens.tableStyle.copyWith(
                              color: timeUiTokens.primaryColor,
                              fontWeight: FontWeight.w700,
                            ),
                            dataTextStyle: timeUiTokens.tableStyle,
                            dividerThickness: 1,
                            border: TableBorder(
                              horizontalInside: BorderSide(
                                color: timeUiTokens.borderColor,
                              ),
                              bottom: BorderSide(
                                color: timeUiTokens.borderColor,
                              ),
                            ),
                            headingRowColor: WidgetStatePropertyAll(
                              timeUiTokens.primaryColor.withValues(alpha: 0.10),
                            ),
                            columns: const [
                              DataColumn(label: Text('ID')),
                              DataColumn(label: Text('จัดการ')),
                              DataColumn(label: Text('วันที่ทำงาน')),
                              DataColumn(label: Text('แผนก')),
                              DataColumn(label: Text('พนักงาน')),
                              DataColumn(label: Text('ประเภทเวลา')),
                              DataColumn(label: Text('เหตุผล')),
                              DataColumn(label: Text('เหตุผลปรับแทน')),
                              DataColumn(label: Text('ผู้ทำรายการ')),
                              DataColumn(label: Text('สถานะ')),
                            ],
                            rows: items
                                .map(
                                  (row) => DataRow(
                                    cells: [
                                      DataCell(
                                        Text(
                                          '${(page - 1) * timePageSize + items.indexOf(row) + 1}',
                                        ),
                                      ),
                                      DataCell(rowActions(row)),
                                      DataCell(
                                        Text(displayDate('${row['workDate']}')),
                                      ),
                                      DataCell(
                                        Text('${row['departmentName'] ?? '—'}'),
                                      ),
                                      DataCell(
                                        Text(
                                          '${row['employeeCode']} — ${row['employeeName']}',
                                        ),
                                      ),
                                      DataCell(
                                        Text(timeTypesText(row['timeTypes'])),
                                      ),
                                      DataCell(
                                        SizedBox(
                                          width: 110,
                                          child: Text(
                                            '${row['reasonName']}',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          '${row['onBehalfReasonName'] ?? '—'}',
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          row['actorName'] as String? ?? '—',
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          statusText('${row['statusCode']}'),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ),
                    ),
            ),
            pagination: TimePaginationCard(
              tokens: timeUiTokens.workspace,
              page: page,
              pageCount: pageCount,
              pageSize: timePageSize,
              total: total,
              onPrevious: page > 1 ? () => load(targetPage: page - 1) : null,
              onNext: page < pageCount
                  ? () => load(targetPage: page + 1)
                  : null,
            ),
          ),
          if (message != null)
            Positioned(
              right: 16,
              top: 16,
              child: buildTimeMessage(
                message: message!,
                error: messageError,
                onClose: () => setState(() => message = null),
              ),
            ),
        ],
      ),
    );
  }
}

Future<bool> openAttendanceCorrection(
  BuildContext context,
  JsonApiClient api, {
  VoidCallback? onSaved,
  String? employeeCode,
  DateTime? workDate,
}) async {
  final repo = TimeCorrectionRepository(api, 'review');
  final lookups = await repo.lookups(forCreate: true);
  if (!context.mounted) return false;
  if (lookups['formMode'] != 'proxy')
    throw StateError('ไม่มีสิทธิ์ปรับเวลาแทนพนักงาน');
  int? employeeId;
  if (employeeCode != null) {
    for (final employee in lookups['employees'] as List) {
      if (employee['code'] == employeeCode) employeeId = employee['id'] as int;
    }
    if (employeeId == null)
      throw StateError('พนักงานอยู่นอกขอบเขตความรับผิดชอบ');
  }
  final result = await showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _CorrectionDialog(
      mode: 'proxy',
      lookups: lookups,
      onSaved: onSaved,
      loadSessions: repo.sessions,
      submit: repo.submit,
      initialEmployeeId: employeeId,
      initialWorkDate: workDate,
    ),
  );
  return result != null;
}

class _CorrectionDialog extends StatefulWidget {
  const _CorrectionDialog({
    required this.mode,
    required this.lookups,
    required this.loadSessions,
    required this.submit,
    this.onSaved,
    this.initialEmployeeId,
    this.initialWorkDate,
  });
  final VoidCallback? onSaved;
  final int? initialEmployeeId;
  final DateTime? initialWorkDate;
  final String mode;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) submit;
  final Map<String, dynamic> lookups;
  final Future<List<Map<String, dynamic>>> Function(int, DateTime) loadSessions;
  @override
  State<_CorrectionDialog> createState() => _CorrectionDialogState();
}

class _CorrectionDialogState extends State<_CorrectionDialog> {
  final key = GlobalKey<FormState>();
  final remark = TextEditingController();
  final onBehalfRemark = TextEditingController();
  final attachments = <PlatformFile>[];
  DateTime requestDate = timeUiTokens.businessDate;
  int sessionLoad = 0;
  bool submitting = false;
  String? submitError;
  String? successMessage;
  Map<String, dynamic>? lastResult;
  DateTime workDate = timeUiTokens.businessDate;
  int? employeeId;
  int? reasonId;
  int? onBehalfId;
  int? sessionRuleId;
  String endpoint = 'IN';
  List<Map<String, dynamic>> sessions = [];
  bool sessionsLoading = false;
  String? detailError;

  List<Map<String, dynamic>> lookup(String name) =>
      (widget.lookups[name] as List? ?? const [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();

  Map<String, dynamic>? selected(List<Map<String, dynamic>> values, int? id) {
    for (final value in values) {
      if (value['id'] == id) return value;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    employeeId = widget.initialEmployeeId;
    workDate = widget.initialWorkDate ?? workDate;
    final employees = lookup('employees');
    if (widget.mode == 'self' && employees.isNotEmpty) {
      employeeId = employees.first['id'] as int;
    }
    loadSessions();
  }

  @override
  void dispose() {
    remark.dispose();
    onBehalfRemark.dispose();
    super.dispose();
  }

  Future<void> pickDate(bool request) async {
    final value = await showDatePicker(
      context: context,
      initialDate: request ? requestDate : workDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (value != null && mounted) {
      if (request) {
        setState(() => requestDate = value);
        return;
      }
      setState(() => workDate = value);
      await loadSessions();
    }
  }

  Future<void> loadSessions() async {
    final employee = employeeId;
    if (employee == null) return;
    final version = ++sessionLoad;
    setState(() {
      sessionsLoading = true;
      sessions = [];
      sessionRuleId = null;
      detailError = null;
    });
    try {
      final value = await widget.loadSessions(employee, workDate);
      if (!mounted || version != sessionLoad) return;
      setState(() {
        sessions = value;
        sessionRuleId = value.isEmpty ? null : value.first['id'] as int;
      });
    } catch (error) {
      if (mounted && version == sessionLoad) {
        setState(() => detailError = timeErrorText(error));
      }
    } finally {
      if (mounted && version == sessionLoad) {
        setState(() => sessionsLoading = false);
      }
    }
  }

  Map<String, dynamic>? get requestedDetail {
    final session = selected(sessions, sessionRuleId);
    if (session == null) return null;
    final dayOffset =
        (endpoint == 'OUT' ? session['outDayOffset'] : session['inDayOffset'])
            as int;
    final scheduledTime =
        (endpoint == 'OUT' ? session['outTime'] : session['inTime']) as String;
    final date = workDate.add(Duration(days: dayOffset));
    return {
      'attendanceSessionRuleId': sessionRuleId,
      'sessionName': session['name'],
      'endpointCode': endpoint,
      'originalDateTime': null,
      'requestedDateTime': '${dateValue(date)}T$scheduledTime',
    };
  }

  String employeeName(Map<String, dynamic> item) {
    final full = item['name']?.toString() ?? '';
    final nick = item['nickName']?.toString().trim() ?? '';
    if (nick.isEmpty) return full;
    return switch (widget.lookups['employeeNameDisplay']) {
      'NICK' => nick,
      'FULL' || null => full,
      _ => '$full ($nick)',
    };
  }

  Future<Set<int>?> chooseOrganization(
    String label,
    Map<int, String> options,
    Set<int> selected,
  ) {
    final chosen = Set<int>.of(selected);
    var query = '';
    return showDialog<Set<int>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => TimeActionDialog(
          icon: Icons.search,
          title: 'ค้นหา$label',
          maxWidth: 500,
          scrollable: false,
          content: SizedBox(
            width: 500,
            height: 360,
            child: Column(
              children: [
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'ค้นหา',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (value) =>
                      update(() => query = value.trim().toLowerCase()),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      CheckboxListTile(
                        controlAffinity: ListTileControlAffinity.leading,
                        activeColor: timeUiTokens.primaryColor,
                        value: chosen.isEmpty,
                        title: const Text('ล้างค่าและแสดงทั้งหมด'),
                        onChanged: (_) => update(chosen.clear),
                      ),
                      for (final option in options.entries.where(
                        (entry) => entry.value.toLowerCase().contains(query),
                      )) ...[
                        const Divider(height: .6, thickness: .6),
                        CheckboxListTile(
                          controlAffinity: ListTileControlAffinity.leading,
                          activeColor: timeUiTokens.primaryColor,
                          value: chosen.contains(option.key),
                          title: Text(option.value),
                          onChanged: (value) => update(() {
                            if (value == true) {
                              chosen.add(option.key);
                            } else {
                              chosen.remove(option.key);
                            }
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, chosen),
              child: const Text('ตกลง'),
            ),
          ],
        ),
      ),
    );
  }

  Widget picker(
    String label,
    List<Map<String, dynamic>> items,
    int? value,
    void Function(int) change, {
    String Function(Map<String, dynamic>)? display,
    bool required = true,
  }) {
    String name(Map<String, dynamic> item) =>
        display?.call(item) ?? item['name'].toString();
    final current = selected(items, value);
    return FormField<int>(
      key: ValueKey((label, value)),
      initialValue: value,
      validator: required ? requiredValue : null,
      builder: (field) => InkWell(
        onTap: items.isEmpty
            ? null
            : () async {
                var query = '';
                var divisions = <int>{};
                var departments = <int>{};
                final result = await showDialog<int>(
                  context: context,
                  builder: (ctx) => StatefulBuilder(
                    builder: (ctx, update) {
                      final matches = items
                          .where(
                            (item) =>
                                name(item).toLowerCase().contains(query) &&
                                (divisions.isEmpty ||
                                    divisions.contains(item['divisionId'])) &&
                                (departments.isEmpty ||
                                    departments.contains(item['departmentId'])),
                          )
                          .toList();
                      return TimeActionDialog(
                        icon: Icons.search,
                        title: 'ค้นหา$label',
                        maxWidth: 500,
                        scrollable: false,
                        content: SizedBox(
                          width: 500,
                          height: 320,
                          child: Column(
                            children: [
                              if (label == 'พนักงาน') ...[
                                Row(
                                  children: [
                                    for (final organization in [
                                      'ฝ่าย',
                                      'แผนก',
                                    ]) ...[
                                      if (organization == 'แผนก')
                                        const SizedBox(width: 12),
                                      Expanded(
                                        child: Builder(
                                          builder: (context) {
                                            final isDivision =
                                                organization == 'ฝ่าย';
                                            final idKey = isDivision
                                                ? 'divisionId'
                                                : 'departmentId';
                                            final nameKey = isDivision
                                                ? 'divisionName'
                                                : 'departmentName';
                                            final selected = isDivision
                                                ? divisions
                                                : departments;
                                            final options = <int, String>{
                                              for (final item in items)
                                                if (item[idKey] is int &&
                                                    item[nameKey] != null)
                                                  item[idKey] as int:
                                                      item[nameKey].toString(),
                                            };
                                            return InkWell(
                                              onTap: () async {
                                                final result =
                                                    await chooseOrganization(
                                                      organization,
                                                      options,
                                                      selected,
                                                    );
                                                if (result != null)
                                                  update(() {
                                                    if (isDivision) {
                                                      divisions = result;
                                                    } else {
                                                      departments = result;
                                                    }
                                                  });
                                              },
                                              child: InputDecorator(
                                                decoration: InputDecoration(
                                                  labelText: organization,
                                                  suffixIcon: const Icon(
                                                    Icons.search,
                                                  ),
                                                ),
                                                child: Text(
                                                  selected.isEmpty
                                                      ? 'ทั้งหมด'
                                                      : 'เลือกแล้ว ${selected.length} รายการ',
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 16),
                              ],
                              TextField(
                                autofocus: true,
                                decoration: const InputDecoration(
                                  prefixIcon: Icon(Icons.search),
                                  labelText: 'ค้นหา',
                                ),
                                onChanged: (v) => update(
                                  () => query = v.trim().toLowerCase(),
                                ),
                              ),
                              Expanded(
                                child: ListView.separated(
                                  itemCount: matches.length,
                                  separatorBuilder: (_, _) =>
                                      const Divider(height: 1, thickness: .6),
                                  itemBuilder: (_, i) => ListTile(
                                    title: Text(name(matches[i])),
                                    onTap: () =>
                                        Navigator.pop(ctx, matches[i]['id']),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('ปิด'),
                          ),
                        ],
                      );
                    },
                  ),
                );
                if (mounted && result != null) change(result);
              },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: required ? '$label *' : label,
            errorText: field.errorText,
            suffixIcon: const Icon(Icons.search),
          ),
          child: Text(current == null ? '' : name(current)),
        ),
      ),
    );
  }

  Widget dateField(bool request) => InkWell(
    onTap: () => pickDate(request),
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: request ? 'วันที่ขอ *' : 'วันที่ทำงาน *',
        suffixIcon: const Icon(Icons.calendar_month_outlined),
      ),
      child: Text(displayDate(dateValue(request ? requestDate : workDate))),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final employees = lookup('employees');
    final reasons = lookup('adjustmentReasons');
    final proxyReasons = lookup('onBehalfReasons');
    return TimeActionDialog(
      icon: Icons.edit_calendar_outlined,
      title: widget.mode == 'self'
          ? 'คำขอปรับเวลาของฉัน'
          : 'คำขอปรับเวลาแทนพนักงาน',
      maxWidth: 760,
      scrollable: false,
      content: SizedBox(
        width: 760,
        child: Stack(
          children: [
            Form(
              key: key,
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('ข้อมูลคำขอ', style: timeUiTokens.sectionStyle),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final narrow = constraints.maxWidth < 600;
                        final dateWidth = narrow ? constraints.maxWidth : 220.0;
                        final employeeWidth = narrow
                            ? constraints.maxWidth
                            : constraints.maxWidth - dateWidth - 16;
                        return Wrap(
                          spacing: 16,
                          runSpacing: 16,
                          children: [
                            SizedBox(width: dateWidth, child: dateField(true)),
                            SizedBox(
                              width: employeeWidth,
                              child: widget.mode == 'proxy'
                                  ? picker('พนักงาน', employees, employeeId, (
                                      id,
                                    ) {
                                      setState(() => employeeId = id);
                                      loadSessions();
                                    }, display: employeeName)
                                  : Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: .09),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        employees.isEmpty
                                            ? 'ไม่พบพนักงานของผู้ใช้'
                                            : employeeName(employees.first),
                                      ),
                                    ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    const SizedBox(height: 18),
                    Text(
                      'รายการเวลาที่ขอปรับ',
                      style: timeUiTokens.sectionStyle,
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final narrow = constraints.maxWidth < 600;
                        return Wrap(
                          spacing: 12,
                          runSpacing: 16,
                          children: [
                            SizedBox(
                              width: narrow
                                  ? constraints.maxWidth
                                  : constraints.maxWidth - 354,
                              child: picker(
                                'รอบเวลาตามตารางทำงาน',
                                sessions,
                                sessionRuleId,
                                (id) => setState(() => sessionRuleId = id),
                                required: false,
                                display: (item) =>
                                    "${item['name']} (${item['inTime']}–${item['outTime']})",
                              ),
                            ),
                            SizedBox(
                              width: narrow ? constraints.maxWidth : 200,
                              child: dateField(false),
                            ),
                            SizedBox(
                              width: 130,
                              child: DropdownButtonFormField<String>(
                                initialValue: endpoint,
                                decoration: const InputDecoration(
                                  labelText: 'จุดเวลา',
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'IN',
                                    child: Text('เข้างาน'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'OUT',
                                    child: Text('ออกงาน'),
                                  ),
                                ],
                                onChanged: (value) =>
                                    setState(() => endpoint = value ?? 'IN'),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    picker(
                      'เหตุผลที่ปรับ',
                      reasons,
                      reasonId,
                      (id) => setState(() => reasonId = id),
                    ),
                    if (widget.mode == 'proxy') ...[
                      const SizedBox(height: 16),
                      picker(
                        'เหตุผลที่ขอแทน',
                        proxyReasons,
                        onBehalfId,
                        (id) => setState(() => onBehalfId = id),
                      ),
                    ],
                    if (sessionsLoading) const LinearProgressIndicator(),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: remark,
                      maxLines: 1,
                      decoration: const InputDecoration(
                        labelText: 'หมายเหตุการปรับเวลา',
                      ),
                    ),
                    if (widget.mode == 'proxy') ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: onBehalfRemark,
                        maxLines: 1,
                        decoration: const InputDecoration(
                          labelText: 'หมายเหตุการขอแทน',
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    FormField<List<PlatformFile>>(
                      validator: (_) =>
                          attachments.isEmpty &&
                              (selected(
                                        reasons,
                                        reasonId,
                                      )?['requireEvidence'] ==
                                      true ||
                                  selected(
                                        proxyReasons,
                                        onBehalfId,
                                      )?['requireEvidence'] ==
                                      true)
                          ? 'กรุณาแนบหลักฐาน'
                          : null,
                      builder: (state) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'หลักฐานอ้างอิง',
                            style: timeUiTokens.sectionStyle,
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.attach_file),
                            label: const Text('แนบรูปหรือไฟล์'),
                            onPressed: () async {
                              final result = await FilePicker.platform
                                  .pickFiles(
                                    withData: true,
                                    allowMultiple: true,
                                  );
                              if (!mounted || result == null) return;
                              setState(
                                () => attachments.addAll(
                                  result.files.where(
                                    (f) => f.bytes?.isNotEmpty == true,
                                  ),
                                ),
                              );
                              state.didChange(attachments);
                            },
                          ),
                          if (state.hasError)
                            Text(
                              state.errorText!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          if (attachments.isNotEmpty)
                            const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final file in attachments)
                                _EvidenceCard(
                                  file: file,
                                  onRemove: () {
                                    setState(() => attachments.remove(file));
                                    state.didChange(attachments);
                                  },
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (submitting) const LinearProgressIndicator(),
                  ],
                ),
              ),
            ),
            if (detailError != null ||
                submitError != null ||
                successMessage != null)
              Positioned(
                top: 0,
                right: 0,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: buildTimeMessage(
                    message: submitError ?? detailError ?? successMessage!,
                    error: submitError != null || detailError != null,
                    onClose: () => setState(() {
                      detailError = null;
                      submitError = null;
                      successMessage = null;
                    }),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: submitting
              ? null
              : () => Navigator.pop(context, lastResult),
          child: const Text('ยกเลิก'),
        ),
        FilledButton.icon(
          onPressed: submitting
              ? null
              : () async {
                  if (key.currentState?.validate() != true) {
                    setState(() => submitError = 'กรุณาตรวจสอบข้อมูลที่จำเป็น');
                    return;
                  }
                  if (requestedDetail == null) {
                    setState(() => detailError = 'กรุณาเพิ่มรายการเวลา');
                    return;
                  }
                  setState(() {
                    submitting = true;
                    submitError = null;
                    successMessage = null;
                  });
                  try {
                    final result = await widget.submit({
                      'employeeId': widget.mode == 'self' ? null : employeeId,
                      'workDate': dateValue(workDate),
                      'timeAdjustmentReasonId': reasonId,
                      'onBehalfReasonId': widget.mode == 'proxy'
                          ? onBehalfId
                          : null,
                      'requestRemark': remark.text.trim(),
                      'onBehalfRemark': widget.mode == 'proxy'
                          ? onBehalfRemark.text.trim()
                          : null,
                      'requestDate': dateValue(requestDate),
                      'attachments': [
                        for (final file in attachments)
                          {
                            'name': file.name,
                            'data': base64Encode(file.bytes!),
                          },
                      ],
                      'details': [requestedDetail!],
                    });
                    if (!mounted) return;
                    key.currentState?.reset();
                    remark.clear();
                    onBehalfRemark.clear();
                    setState(() {
                      lastResult = result;
                      submitting = false;
                      employeeId = widget.mode == 'self' && employees.isNotEmpty
                          ? employees.first['id'] as int
                          : null;
                      requestDate = timeUiTokens.businessDate;
                      workDate = timeUiTokens.businessDate;
                      reasonId = null;
                      onBehalfId = null;
                      sessionRuleId = null;
                      sessionLoad++;
                      sessionsLoading = false;
                      endpoint = 'IN';
                      sessions = [];
                      attachments.clear();
                      detailError = null;
                      submitError = null;
                      successMessage = result['statusCode'] == 'APPROVED'
                          ? 'บันทึกและอนุมัติคำขอสำเร็จ'
                          : 'บันทึกข้อมูลลงเวลาแล้ว รออนุมัติก่อนคำนวณ';
                    });
                    widget.onSaved?.call();
                    if (widget.mode == 'self') loadSessions();
                  } catch (error) {
                    if (mounted)
                      setState(() {
                        submitting = false;
                        submitError = timeErrorText(error);
                      });
                  }
                },
          icon: const Icon(Icons.send_outlined),
          label: const Text('ส่งคำขอ'),
        ),
      ],
    );
  }
}

class _EvidenceCard extends StatelessWidget {
  const _EvidenceCard({required this.file, this.onRemove});
  final PlatformFile file;
  final VoidCallback? onRemove;
  @override
  Widget build(BuildContext context) {
    final bytes = file.bytes!;
    final image = {
      'jpg',
      'jpeg',
      'png',
      'webp',
      'gif',
      'bmp',
    }.contains(file.extension?.toLowerCase());
    return SizedBox(
      width: 156,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide(color: Theme.of(context).dividerColor),
        ),
        child: Column(
          children: [
            InkWell(
              onTap: () async {
                if (image) {
                  await showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(file.name),
                      content: SizedBox(
                        width: 640,
                        height: 420,
                        child: InteractiveViewer(
                          maxScale: 6,
                          child: Image.memory(
                            bytes,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) =>
                                const Text('เปิดภาพไม่ได้'),
                          ),
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('ปิด'),
                        ),
                      ],
                    ),
                  );
                } else if (file.extension?.toLowerCase() == 'pdf' &&
                    supportsPdfPreview) {
                  await showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(file.name),
                      content: SizedBox(
                        width: 700,
                        height: 520,
                        child: correctionPdfPreview(bytes),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('ปิด'),
                        ),
                      ],
                    ),
                  );
                } else {
                  await FilePicker.platform.saveFile(
                    fileName: file.name,
                    bytes: bytes,
                  );
                }
              },
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  children: [
                    SizedBox(
                      height: 70,
                      width: 144,
                      child: image
                          ? Image.memory(
                              bytes,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) =>
                                  const Icon(Icons.insert_drive_file),
                            )
                          : const Icon(Icons.insert_drive_file),
                    ),
                    Text(
                      file.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
            if (onRemove != null)
              TextButton(onPressed: onRemove, child: const Text('ลบ')),
          ],
        ),
      ),
    );
  }
}

class _RequestDetailDialog extends StatefulWidget {
  const _RequestDetailDialog({
    required this.value,
    required this.canApprove,
    required this.canCancel,
  });
  final Map<String, dynamic> value;
  final bool canApprove;
  final bool canCancel;
  @override
  State<_RequestDetailDialog> createState() => _RequestDetailDialogState();
}

class _RequestDetailDialogState extends State<_RequestDetailDialog> {
  final reason = TextEditingController();
  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final header = Map<String, dynamic>.from(widget.value['header'] as Map);
    final details = (widget.value['details'] as List? ?? const [])
        .map((x) => Map<String, dynamic>.from(x as Map))
        .toList();
    return TimeActionDialog(
      icon: Icons.approval_outlined,
      title: 'คำขอ #${header['requestId']}',
      maxWidth: 760,
      scrollable: true,
      content: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${header['employeeCode']} — ${header['employeeName']}',
              style: timeUiTokens.sectionStyle,
            ),
            Text(
              'วันที่ทำงาน ${displayDate('${header['workDate']}')} · ${header['adjustmentReasonName']}',
            ),
            const SizedBox(height: 12),
            ...details.map(
              (x) => ListTile(
                dense: true,
                leading: const Icon(Icons.schedule_outlined),
                title: Text(
                  '${x['sessionName']} — ${x['endpointCode'] == 'IN' ? 'เข้างาน' : 'ออกงาน'}',
                ),
                subtitle: Text(
                  '${x['requestedDateTime']}'.replaceFirst('T', ' '),
                ),
              ),
            ),
            if (header['requestDate'] != null)
              Text("วันที่ขอ ${displayDate(header['requestDate'].toString())}"),
            if ((widget.value['attachments'] as List? ?? []).isNotEmpty)
              Wrap(
                children: [
                  for (final item in widget.value['attachments'])
                    Builder(
                      builder: (_) {
                        final bytes = base64Decode(item['data']);
                        return _EvidenceCard(
                          file: PlatformFile(
                            name: item['name'],
                            size: bytes.length,
                            bytes: bytes,
                          ),
                        );
                      },
                    ),
                ],
              ),
            if (widget.canApprove || widget.canCancel) ...[
              const SizedBox(height: 12),
              TextField(
                controller: reason,
                decoration: InputDecoration(
                  labelText: widget.canCancel
                      ? 'เหตุผลยกเลิก'
                      : 'เหตุผลกรณีไม่อนุมัติ',
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('ปิด'),
        ),
        if (widget.canCancel)
          TextButton(
            onPressed: () {
              if (reason.text.trim().isNotEmpty) {
                Navigator.pop(
                  context,
                  _DecisionResult('CANCELLED', reason.text.trim()),
                );
              }
            },
            child: const Text('ยกเลิกคำขอ'),
          ),
        if (widget.canApprove)
          TextButton(
            onPressed: () {
              if (reason.text.trim().isNotEmpty) {
                Navigator.pop(
                  context,
                  _DecisionResult('REJECTED', reason.text.trim()),
                );
              }
            },
            child: const Text('ไม่อนุมัติ'),
          ),
        if (widget.canApprove)
          FilledButton.icon(
            onPressed: () =>
                Navigator.pop(context, const _DecisionResult('APPROVED', '')),
            icon: const Icon(Icons.check),
            label: const Text('อนุมัติ'),
          ),
      ],
    );
  }
}

class _DecisionResult {
  const _DecisionResult(this.code, this.reason);
  final String code;
  final String reason;
}

String dateValue(DateTime value) =>
    '${value.year}-${two(value.month)}-${two(value.day)}';
String two(int value) => value.toString().padLeft(2, '0');
String displayDate(String value) {
  final parts = value.substring(0, 10).split('-');
  return parts.length == 3 ? '${parts[2]}/${parts[1]}/${parts[0]}' : value;
}

String statusText(String value) => switch (value) {
  'PENDING' => 'รออนุมัติ',
  'APPROVED' => 'อนุมัติแล้ว',
  'REJECTED' => 'ไม่อนุมัติ',
  'CANCELLED' => 'ยกเลิก',
  _ => value,
};
String? requiredValue(Object? value) =>
    value == null ? 'กรุณาระบุข้อมูล' : null;
String? requiredText(String? value) =>
    value == null || value.trim().isEmpty ? 'กรุณาระบุข้อมูล' : null;
