import 'dart:convert';
import 'package:go_router/go_router.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';

import 'purchasing_feature_host.dart';
import 'purchase_approval_timeline_dialog.dart';
import 'purchasing_responsible_badge.dart';
import 'purchasing_route_contract.dart';

class PurchasingWorkQueuePage extends StatefulWidget {
  const PurchasingWorkQueuePage({required this.requesterView, super.key});
  final bool requesterView;

  @override
  State<PurchasingWorkQueuePage> createState() =>
      _PurchasingWorkQueuePageState();
}

class _PurchasingWorkQueuePageState extends State<PurchasingWorkQueuePage> {
  final search = TextEditingController();
  late final Future<dynamic> _responsible = createPurchasingApiClient().get(
    '/api/purchasing/responsibility/for-request',
  );
  static const statusIcons = <String, IconData>{
    'ALL': Icons.inbox_outlined,
    'DRAFT': Icons.edit_note_outlined,
    'PENDING': Icons.hourglass_top_outlined,
    'RETURNED': Icons.assignment_return_outlined,
    'HOLD': Icons.pause_circle_outline,
    'CANCELLED': Icons.cancel_outlined,
    'REJECTED': Icons.highlight_off_outlined,
    'NEW': Icons.mark_email_unread_outlined,
    'RECEIVED': Icons.move_to_inbox_outlined,
    'ASSIGNED': Icons.person_outline,
    'IN_PROGRESS': Icons.pending_actions_outlined,
    'ON_HOLD': Icons.pause_circle_outline,
    'EVALUATED': Icons.rate_review_outlined,
    'WORK_FINISHED': Icons.task_alt_outlined,
    'WAITING_EVALUATION': Icons.rate_review_outlined,
    'COMPLETED': Icons.task_alt_outlined,
    'WAITING_ACKNOWLEDGEMENT': Icons.hourglass_empty,
    'ACKNOWLEDGED': Icons.check_circle_outline,
  };
  final workStatuses = const <String, String>{
    'ALL': 'ทั้งหมด',
    'NEW': 'ยังไม่รับงาน',
    'RECEIVED': 'รับงานแล้ว',
    'ASSIGNED': 'กำหนดผู้รับผิดชอบแล้ว',
    'IN_PROGRESS': 'กำลังดำเนินการ',
    'ON_HOLD': 'หยุดชั่วคราว',
    'RETURNED': 'ตีกลับ',
    'EVALUATED': 'ประเมินแล้ว',
    'WORK_FINISHED': 'รอผู้ขอปิดงาน',
    'WAITING_EVALUATION': 'รอผู้ขอประเมิน',
    'COMPLETED': 'ปิดงานแล้ว',
  };
  final approvalStatuses = const <String, String>{
    'ALL': 'ทั้งหมด',
    'DRAFT': 'แบบร่าง',
    'PENDING': 'รออนุมัติ',
    'RETURNED': 'ตีกลับ',
    'HOLD': 'พักเอกสาร',
    'CANCELLED': 'ยกเลิก',
    'REJECTED': 'ไม่อนุมัติ',
  };
  String selectedStatus = 'ALL';
  int expansionGeneration = 0;
  bool showingBeforeApproval = false;
  bool beforeExpanded = true, afterExpanded = true;
  final Set<String> divisions = {};
  final Set<String> departments = {};
  final Set<String> employees = {};
  final Set<String> urgencies = {};
  List<String> divisionOptions = const [];
  List<String> departmentOptions = const [];
  List<String> employeeOptions = const [];
  String _yearFormat = 'AD';
  bool loading = true;
  bool acknowledgementEnabled = false;
  String? loadError;
  List<Map<String, dynamic>> rows = const [];
  final Map<int, Future<dynamic>> _details = {};
  final Map<int, Map<String, dynamic>> _loadedDetails = {};
  final Set<int> selectedResponsible = {};
  final Map<String, Future<Uint8List>> _images = {};

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      try {
        final setup = await createPurchasingApiClient().get(
          '/api/system/company-setup/runtime',
        );
        if (setup is Map) _yearFormat = '${setup['yearFormat'] ?? 'AD'}';
      } catch (_) {
        _yearFormat = 'AD';
      }
      final result = await createPurchasingApiClient().get(
        '/api/purchasing/requests',
        query: {
          'page': '1',
          'pageSize': '100',
          if (!widget.requesterView) 'approvedOnly': 'true',
          if (!widget.requesterView) 'responsibleQueue': 'true',
        },
      );
      final source = List<Map<String, dynamic>>.from(
        (result['items'] as List? ?? const []).whereType<Map>().map(
          Map<String, dynamic>.from,
        ),
      );
      {
        final total = (result['total'] as num?)?.toInt() ?? source.length;
        for (var page = 2; source.length < total; page++) {
          final next = await createPurchasingApiClient().get(
            '/api/purchasing/requests',
            query: {
              'page': '$page',
              'pageSize': '100',
              if (!widget.requesterView) 'approvedOnly': 'true',
              if (!widget.requesterView) 'responsibleQueue': 'true',
            },
          );
          final items = (next['items'] as List? ?? [])
              .whereType<Map>()
              .map(Map<String, dynamic>.from)
              .toList();
          if (items.isEmpty) break;
          source.addAll(items);
        }
      }
      final inboxIds = <dynamic>{};
      final ownPending = <dynamic, Map>{};
      if (widget.requesterView) {
        final api = createPurchasingApiClient();
        try {
          final responses = await Future.wait([
            api.get('/api/company/purchase-approval/inbox'),
            api.get('/api/company/purchase-approval/my-pending'),
          ]);
          for (final item in (responses[0]['items'] as List).whereType<Map>()) {
            inboxIds.add(item['id']);
          }
          for (final item in (responses[1]['items'] as List).whereType<Map>()) {
            if (item['status'] == 'PENDING') ownPending[item['id']] = item;
          }
        } finally {
          disposePurchasingApiClient(api);
        }
      }
      if (!mounted) return;
      setState(() {
        acknowledgementEnabled = result['acknowledgementEnabled'] == true;
        if (!acknowledgementEnabled &&
            [
              'WAITING_ACKNOWLEDGEMENT',
              'ACKNOWLEDGED',
            ].contains(selectedStatus))
          selectedStatus = 'ALL';
        _details.clear();
        _loadedDetails.clear();
        rows = [
          for (final doc in source)
            if (doc['statusCode'] == 'APPROVED' &&
                doc['taskStates'] is List &&
                (doc['taskStates'] as List).isNotEmpty)
              for (final task in (doc['taskStates'] as List).whereType<Map>())
                _map({
                  ...doc,
                  'queueTaskId': task['id'],
                  'evaluated': task['evaluated'] == true,
                  'workStatus':
                      result['acknowledgementEnabled'] == true &&
                          (task['status'] ?? doc['workStatus']) == 'COMPLETED'
                      ? (task['acknowledged'] == true
                            ? 'ACKNOWLEDGED'
                            : 'WAITING_ACKNOWLEDGEMENT')
                      : task['status'] ?? doc['workStatus'],
                })
            else
              _map({
                ...doc,
                if (ownPending.containsKey(doc['requestId'])) ...{
                  'approverName': ownPending[doc['requestId']]!['approverName'],
                  'submittedAt': ownPending[doc['requestId']]!['submittedAt'],
                },
                if (inboxIds.contains(doc['requestId'])) 'approvalInbox': true,
              }),
        ];
        divisionOptions =
            source
                .map((x) => '${x['divisionName'] ?? ''}')
                .where((x) => x.trim().isNotEmpty)
                .toSet()
                .toList()
              ..sort();
        departmentOptions =
            source
                .map((x) => '${x['departmentName'] ?? ''}')
                .where((x) => x.trim().isNotEmpty)
                .toSet()
                .toList()
              ..sort();
        employeeOptions =
            source
                .map((x) => '${x['requesterName'] ?? ''}')
                .where((x) => x.trim().isNotEmpty)
                .toSet()
                .toList()
              ..sort();
        loading = false;
        loadError = result['queueMessage'] as String?;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _details.clear();
        _images.clear();
        rows = [];
        loading = false;
        loadError =
            'ไม่สามารถโหลดรายการได้ กรุณาตรวจสอบสิทธิ์และฝ่าย/แผนกผู้รับผิดชอบหลัก';
      });
    }
  }

  Map<String, dynamic> _map(Map<String, dynamic> x) {
    return {
      ...x,
      'statusCode': x['statusCode'] == 'SUBMITTED'
          ? 'PENDING'
          : x['statusCode'],
      'workStatus': x['workStatus'] == 'PAUSED' ? 'ON_HOLD' : x['workStatus'],
    };
  }

  bool _isApproved(Map<String, dynamic> row) =>
      '${row['statusCode']}' == 'APPROVED';

  Future<void> _openWork(Map<String, dynamic> row, {int? taskId}) async {
    final api = createPurchasingApiClient();
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => DocumentWorkflowDialog(
          dateFormatter: (date) => formatPurchasingDate(date, _yearFormat),
          documentNumber: row['requestNo']?.toString(),
          loadApproval: () => api.get(
            '/api/company/purchase-approval/${row['requestId']}/timeline',
          ),
          read: (query) => api.get(
            '/api/document-workflow/69002/${row['requestId']}',
            query: {...query, 'responsibleQueue': '${!widget.requesterView}'},
          ),
          load: () => api.get(
            '/api/document-workflow/69002/${row['requestId']}',
            query: {
              if (taskId != null) 'taskId': '$taskId',
              'responsibleQueue': '${!widget.requesterView}',
            },
          ),
          perform: (body) => api.post(
            '/api/document-workflow/69002/${row['requestId']}/actions',
            body: body,
          ),
          onMessage: (message, error) =>
              showPurchasingMessage(context, message: message, error: error),
          onSuccess: () => showPurchasingMessage(
            context,
            message: 'ทำรายการสำเร็จ',
            error: false,
          ),
        ),
      );
      if (mounted) await load();
    } finally {
      disposePurchasingApiClient(api);
    }
  }

  @override
  Widget build(BuildContext context) {
    final statusRows = rows
        .where(
          (x) => showingBeforeApproval
              ? !_isApproved(x) &&
                    (selectedStatus == 'ALL' ||
                        x['statusCode'] == selectedStatus)
              : _isApproved(x) &&
                    (selectedStatus == 'ALL' ||
                        _matchesWorkStatus(x, selectedStatus)),
        )
        .toList();
    // Load the same per-item workflow data used by the cards.
    for (final row in statusRows) {
      if (_isApproved(row)) _requestItems(row);
    }
    final responsibleOptions = <int, String>{};
    for (final row in statusRows) {
      final detail = _loadedDetails[(row['requestId'] as num).toInt()];
      final workflows = detail?['workflows'] as Map?;
      final workflow = workflows?['${row['queueTaskId']}'] as Map?;
      final id = (workflow?['state'] as Map?)?['responsibleUserId'];
      final name = '${workflow?['responsibleName'] ?? ''}'.trim();
      if (id is num && name.isNotEmpty) responsibleOptions[id.toInt()] = name;
    }
    final visible = rows.where((x) {
      final q = search.text.trim().toLowerCase();
      return (showingBeforeApproval
              ? !_isApproved(x) &&
                    (selectedStatus == 'ALL' ||
                        '${x['statusCode']}' == selectedStatus)
              : _isApproved(x) &&
                    (selectedStatus == 'ALL' ||
                        _matchesWorkStatus(x, selectedStatus))) &&
          (selectedResponsible.isEmpty ||
              selectedResponsible.contains(
                ((_loadedDetails[(x['requestId'] as num).toInt()]?['workflows']
                        as Map?)?['${x['queueTaskId']}']
                    as Map?)?['state']?['responsibleUserId'],
              )) &&
          (divisions.isEmpty || divisions.contains('${x['divisionName']}')) &&
          (departments.isEmpty ||
              departments.contains('${x['departmentName']}')) &&
          (employees.isEmpty || employees.contains('${x['requesterName']}')) &&
          (urgencies.isEmpty ||
              urgencies.contains('${x['urgencyLevel'] ?? 'ปกติ'}')) &&
          (q.isEmpty ||
              '${x['requestNo']} ${x['requesterName']}'.toLowerCase().contains(
                q,
              ));
    }).toList();
    final title = widget.requesterView
        ? 'ติดตามงานของฉัน'
        : 'งานจัดซื้อ / งานรับผิดชอบ';
    final menuCode = widget.requesterView
        ? PurchasingMenuCodes.requesterFollowUp
        : PurchasingMenuCodes.responsibleQueue;
    return buildPurchasingWorkspaceShell(
      pageTitle: title,
      activeMenu: menuCode,
      child: Theme(
        data: Theme.of(context).copyWith(
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              textStyle: const TextStyle(fontWeight: FontWeight.w400),
            ),
          ),
          textButtonTheme: TextButtonThemeData(
            style: TextButton.styleFrom(
              textStyle: const TextStyle(fontWeight: FontWeight.w400),
            ),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              textStyle: const TextStyle(fontWeight: FontWeight.w400),
            ),
          ),
        ),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 16),
          children: [
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 4, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          widget.requesterView
                              ? Icons.track_changes_outlined
                              : Icons.assignment_ind_outlined,
                          color: purchasingUiTokens.primaryColor,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: FutureBuilder<String>(
                            future: resolvePurchasingMenuTitle(menuCode, title),
                            builder: (_, snapshot) => Text(
                              snapshot.data ?? title,
                              style: purchasingUiTokens.captionStyle.copyWith(
                                fontSize: 18,
                                fontWeight: FontWeight.w400,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        LaooPageFavoriteButton(menuKey: menuCode),
                        const SizedBox(width: 8),
                        if (!widget.requesterView &&
                            !loading &&
                            loadError == null)
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: PurchasingResponsibleBadge(
                                future: _responsible,
                                topPadding: 0,
                                alignment: WrapAlignment.end,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (loadError != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(loadError!),
                ),
              )
            else if (loading)
              const LinearProgressIndicator()
            else
              LayoutBuilder(
                builder: (_, c) => c.maxWidth < 850
                    ? Column(
                        children: [
                          _statusRail(),
                          const SizedBox(height: 10),
                          _content(visible, responsibleOptions),
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 220, child: _statusRail()),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _content(visible, responsibleOptions),
                          ),
                        ],
                      ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _statusRail() => Column(
    children: [
      if (widget.requesterView) ...[
        _statusCard(
          title: 'สถานะงาน-ก่อนอนุมัติ',
          statuses: approvalStatuses,
          beforeApproval: true,
        ),
        const SizedBox(height: 10),
      ],
      _statusCard(
        title: 'สถานะงาน-หลังอนุมัติ',
        statuses: {
          ...workStatuses,
          if (acknowledgementEnabled) 'WAITING_ACKNOWLEDGEMENT': 'รอรับทราบ',
          if (acknowledgementEnabled) 'ACKNOWLEDGED': 'รับทราบแล้ว',
        },
        beforeApproval: false,
      ),
    ],
  );

  Widget _statusCard({
    required String title,
    required Map<String, String> statuses,
    required bool beforeApproval,
  }) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: purchasingUiTokens.primaryColor.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(4),
            child: InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () => setState(() {
                if (beforeApproval) {
                  beforeExpanded = !beforeExpanded;
                } else {
                  afterExpanded = !afterExpanded;
                }
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontWeight: FontWeight.w400,
                          color: purchasingUiTokens.primaryColor,
                        ),
                      ),
                    ),
                    Icon(
                      (beforeApproval ? beforeExpanded : afterExpanded)
                          ? Icons.expand_less
                          : Icons.expand_more,
                      color: purchasingUiTokens.primaryColor,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (beforeApproval ? beforeExpanded : afterExpanded)
            for (final entry in statuses.entries)
              Padding(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    TextButton(
                      onPressed: () => setState(() {
                        showingBeforeApproval = beforeApproval;
                        selectedStatus = entry.key;
                        expansionGeneration++;
                        selectedResponsible.clear();
                      }),
                      style: TextButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        textStyle: const TextStyle(fontWeight: FontWeight.w400),
                        foregroundColor:
                            [
                              'RETURNED',
                              'ON_HOLD',
                              'HOLD',
                              'CANCELLED',
                              'REJECTED',
                            ].contains(entry.key)
                            ? Colors.red.shade400
                            : null,
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor:
                            showingBeforeApproval == beforeApproval &&
                                selectedStatus == entry.key
                            ? const Color(0xffe5f5f7)
                            : null,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Icon(statusIcons[entry.key], size: 19),
                          const SizedBox(width: 8),
                          Expanded(child: Text(entry.value)),
                          const SizedBox(width: 8),
                          Text('${_statusCount(entry.key, beforeApproval)}'),
                        ],
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: .6,
                      color: purchasingUiTokens.borderColor,
                    ),
                  ],
                ),
              ),
        ],
      ),
    ),
  );

  bool _matchesWorkStatus(Map<String, dynamic> row, String status) =>
      row['workStatus'] == status ||
      (status == 'EVALUATED' && row['evaluated'] == true);

  int _statusCount(String value, bool beforeApproval) {
    final phaseRows = rows.where(
      (row) => beforeApproval ? !_isApproved(row) : _isApproved(row),
    );
    if (value == 'ALL') return phaseRows.length;
    return phaseRows
        .where(
          (row) => beforeApproval
              ? '${row['statusCode']}' == value
              : _matchesWorkStatus(row, value),
        )
        .length;
  }

  Widget _content(
    List<Map<String, dynamic>> visible,
    Map<int, String> responsibleOptions,
  ) {
    final itemWidgets = visible.map(_requestItems).toList();
    final pendingDetails = <Future<dynamic>>{
      for (final row in visible)
        if (row['approvalInbox'] != true &&
            _details[(row['requestId'] as num).toInt()] != null)
          _details[(row['requestId'] as num).toInt()]!,
    };
    return Column(
      children: [
        if (pendingDetails.isNotEmpty)
          FutureBuilder<List<dynamic>>(
            future: Future.wait(
              pendingDetails.map(
                (future) => future.then((value) => value, onError: (_) => null),
              ),
            ),
            builder: (context, snapshot) =>
                snapshot.connectionState == ConnectionState.done
                ? const SizedBox.shrink()
                : const LinearProgressIndicator(),
          ),
        SizedBox(
          width: double.infinity,
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Wrap(
                spacing: 4,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 240,
                    child: TextField(
                      controller: search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'ค้นหาเลขที่เอกสารหรือผู้ขอ',
                        prefixIcon: const Icon(Icons.search),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(4),
                          borderSide: BorderSide(
                            color: purchasingUiTokens.borderColor,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(4),
                          borderSide: BorderSide(
                            color: purchasingUiTokens.primaryColor,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 128,
                    child: _multiSelectButton(
                      'ฝ่าย',
                      divisionOptions,
                      divisions,
                    ),
                  ),
                  SizedBox(
                    width: 128,
                    child: _multiSelectButton(
                      'แผนก',
                      departmentOptions,
                      departments,
                    ),
                  ),
                  SizedBox(
                    width: 128,
                    child: _multiSelectButton(
                      'พนักงาน',
                      employeeOptions,
                      employees,
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      textStyle: const TextStyle(fontSize: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    onPressed: () => _chooseResponsible(responsibleOptions),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          selectedResponsible.isEmpty
                              ? 'ผู้รับผิดชอบ'
                              : 'ผู้รับผิดชอบ (${selectedResponsible.length})',
                        ),
                        const SizedBox(width: 8),
                        const Icon(Icons.search, size: 20),
                        const Icon(Icons.arrow_drop_down),
                      ],
                    ),
                  ),
                  _multiSelectButton('ระดับความต้องการ', const [
                    'ด่วน',
                    'ปกติ',
                    'ต่ำ',
                  ], urgencies),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        visible.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: Text('ไม่พบรายการตามสถานะ')),
              )
            : ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: visible.length,
                separatorBuilder: (_, _) => const SizedBox.shrink(),
                itemBuilder: (_, i) {
                  return itemWidgets[i];
                },
              ),
      ],
    );
  }

  Future<void> _chooseResponsible(Map<int, String> options) async {
    final query = TextEditingController();
    final selected = Set<int>.from(selectedResponsible);
    final result = await showDialog<Set<int>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final entries =
              options.entries
                  .where(
                    (entry) => entry.value.toLowerCase().contains(
                      query.text.trim().toLowerCase(),
                    ),
                  )
                  .toList()
                ..sort((a, b) => a.value.compareTo(b.value));
          return AlertDialog(
            title: const Text('ผู้รับผิดชอบ'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: query,
                    onChanged: (_) => update(() {}),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'ค้นหาผู้รับผิดชอบ',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ListTileTheme(
                      minVerticalPadding: 0,
                      minLeadingWidth: 24,
                      horizontalTitleGap: 4,
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: entries.length + 1,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1, thickness: 0.6),
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            return ListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              contentPadding: EdgeInsets.zero,
                              title: const Text('แสดงทั้งหมด'),
                              onTap: () => Navigator.pop(context, <int>{}),
                            );
                          }
                          final entry = entries[index - 1];
                          return CheckboxListTile(
                            dense: true,
                            visualDensity: const VisualDensity(vertical: -4),
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(entry.value),
                            value: selected.contains(entry.key),
                            onChanged: (checked) => update(() {
                              if (checked == true) {
                                selected.add(entry.key);
                              } else {
                                selected.remove(entry.key);
                              }
                            }),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                onPressed: () => Navigator.pop(context, selected),
                child: const Text('ปิด'),
              ),
            ],
          );
        },
      ),
    );
    query.dispose();
    if (mounted && result != null) {
      setState(() {
        selectedResponsible
          ..clear()
          ..addAll(result);
      });
    }
  }

  Widget _documentAction(Map<String, dynamic> row) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    child: const Text('เปิด'),
    onPressed: () async {
      await context.push(
        Uri(
          path: PurchasingRoutePaths.requests,
          queryParameters: {'actionRequestNo': row['requestNo'].toString()},
        ).toString(),
      );
      if (mounted) await load();
    },
  );

  Widget _requestItems(Map<String, dynamic> row) {
    Future<void> history() async {
      final api = createPurchasingApiClient();
      try {
        final data = await api.get(
          '/api/company/purchase-approval/${row['requestId']}/timeline',
        );
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (_) => PurchaseApprovalTimelineDialog(
            row: row,
            data: Map<String, dynamic>.from(data as Map),
          ),
        );
      } catch (_) {
        if (mounted)
          showPurchasingMessage(
            context,
            message: 'โหลดประวัติการอนุมัติไม่สำเร็จ กรุณาลองอีกครั้ง',
            error: true,
          );
      } finally {
        disposePurchasingApiClient(api);
      }
    }

    if (row['approvalInbox'] == true && !row.containsKey('approverName')) {
      return Card(
        margin: const EdgeInsets.symmetric(vertical: 2),
        child: ListTile(
          leading: _documentAction(row),
          title: Text('${row['requestNo']} · ${row['requesterName'] ?? '-'}'),
          subtitle: Text(
            'รออนุมัติ · ${row['departmentName'] ?? '-'}\nวันที่–เวลาส่งขออนุมัติ ${_dateTime(row['submittedAt'])}',
          ),
          trailing: OutlinedButton(
            onPressed: () async {
              final api = createPurchasingApiClient();
              try {
                await showDialog<bool>(
                  context: context,
                  builder: (_) => purchasingDetailBuilder(api, {
                    ...row,
                    'id': row['requestId'],
                    'statusCode': 'SUBMITTED',
                  }),
                );
                if (mounted) await load();
              } finally {
                disposePurchasingApiClient(api);
              }
            },
            child: const Text('ดูเอกสาร'),
          ),
        ),
      );
    }
    final id = (row['requestId'] as num).toInt();
    final future = _details.putIfAbsent(id, () async {
      final api = createPurchasingApiClient();
      try {
        final detail = Map<String, dynamic>.from(
          await api.get(
                '/api/purchasing/requests/$id',
                query: {'responsibleQueue': '${!widget.requesterView}'},
              )
              as Map,
        );
        if (_isApproved(row)) {
          final items = (detail['details'] as List? ?? const [])
              .whereType<Map>()
              .toList();
          final results = await Future.wait(
            items.map((item) async {
              try {
                return await api.get(
                  '/api/document-workflow/69002/$id',
                  query: {
                    'taskId': '${item['detailId']}',
                    'responsibleQueue': '${!widget.requesterView}',
                  },
                );
              } catch (_) {
                return null;
              }
            }),
          );
          detail['workflows'] = {
            for (var i = 0; i < items.length; i++)
              '${items[i]['detailId']}': results[i],
          };
        }
        if (mounted && _details.containsKey(id)) {
          setState(() => _loadedDetails[id] = detail);
        }
        return detail;
      } finally {
        disposePurchasingApiClient(api);
      }
    });
    return FutureBuilder<dynamic>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ListTile(
            title: Text('${row['requestNo']}'),
            subtitle: const Text('โหลดรายการสินค้าไม่สำเร็จ'),
          );
        }
        if (!snapshot.hasData) return const SizedBox.shrink();
        final detail = Map<String, dynamic>.from(snapshot.data as Map);
        final items = (detail['details'] as List? ?? const [])
            .whereType<Map>()
            .toList();
        return Column(
          children: [
            for (final item in items.where(
              (i) =>
                  row['queueTaskId'] == null ||
                  row['queueTaskId'] == i['detailId'],
            ))
              Card(
                key: ValueKey((id, item['detailId'], expansionGeneration)),
                margin: const EdgeInsets.symmetric(vertical: 2),
                child: ExpansionTile(
                  initiallyExpanded: false,
                  shape: const Border(),
                  collapsedShape: const Border(),
                  title: Row(
                    children: [
                      if (widget.requesterView) ...[
                        _documentAction(row),
                        const SizedBox(width: 8),
                      ],
                      if (_isApproved(row)) ...[
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4),
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed:
                              !widget.requesterView || _hasStarted(detail, item)
                              ? () => _openWork(
                                  row,
                                  taskId: (item['detailId'] as num).toInt(),
                                )
                              : null,
                          child: Text(
                            !widget.requesterView && _canReceive(detail, item)
                                ? 'รับงาน'
                                : widget.requesterView
                                ? 'ดูประวัติและดำเนินการ'
                                : 'ดำเนินการ',
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (widget.requesterView &&
                          (row['statusCode'] == 'PENDING' ||
                              _isApproved(row))) ...[
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4),
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: history,
                          child: const Text('ดูประวัติอนุมัติ'),
                        ),
                        const SizedBox(width: 8),
                      ],
                      _statusBadge(row, detail, item),
                      const Spacer(),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: _responsibleBadge(row, detail, item),
                        ),
                      ),
                    ],
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${row['requestNo']} · ${row['requesterName'] ?? '-'}',
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('${item['itemText'] ?? '-'}'),
                          _coloredBadge(
                            'จำนวน ${item['quantity'] ?? '-'}',
                            small: true,
                          ),
                        ],
                      ),
                      Text('วันที่–เวลาบันทึก ${_dateTime(row['createdAt'])}'),
                      if (row['statusCode'] == 'PENDING')
                        Text('รอ ${row['approverName'] ?? '-'} อนุมัติ'),
                    ],
                  ),
                  childrenPadding: const EdgeInsets.all(14),
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final images =
                            (item['attachments'] as List? ?? const [])
                                .whereType<Map>()
                                .where(
                                  (file) => RegExp(
                                    r'\.(png|jpg|jpeg|webp|gif)$',
                                    caseSensitive: false,
                                  ).hasMatch('${file['name'] ?? ''}'),
                                )
                                .toList();
                        final information = Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text('จำนวน ${item['quantity'] ?? '-'}'),
                            ),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'ฝ่าย / แผนก ${row['divisionName'] ?? '-'} / ${row['departmentName'] ?? '-'}',
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                _isApproved(row)
                                    ? 'วันที่–เวลาอนุมัติ ${_dateTime(row['approvedAt'])} · ผู้อนุมัติ ${row['approverName'] ?? '-'}'
                                    : 'วันที่–เวลาส่งขออนุมัติ ${_dateTime(row['submittedAt'])}',
                              ),
                            ),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              children: [
                                Text(
                                  widget.requesterView
                                      ? 'เวลาดำเนินการตั้งแต่ ส่งขออนุมัติ'
                                      : 'เวลาดำเนินการตั้งแต่ อนุมัติผ่าน',
                                ),
                                _coloredBadge(
                                  _elapsed(
                                    row,
                                    (detail['workflows']
                                            as Map?)?['${item['detailId']}']
                                        as Map?,
                                  ),
                                ),
                              ],
                            ),
                            if (List.generate(
                              3,
                              (index) =>
                                  '${item['referenceUrl${index + 1}'] ?? ''}'
                                      .trim(),
                            ).any((url) => url.isNotEmpty)) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (var index = 1; index <= 3; index++)
                                    if ('${item['referenceUrl$index'] ?? ''}'
                                        .trim()
                                        .isNotEmpty)
                                      OutlinedButton.icon(
                                        icon: const Icon(
                                          Icons.open_in_new,
                                          size: 18,
                                        ),
                                        label: Text(
                                          '\u0e40\u0e1b\u0e34\u0e14\u0e25\u0e34\u0e07\u0e01\u0e4c $index',
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                        ),
                                        onPressed: () async {
                                          final uri = Uri.tryParse(
                                            '${item['referenceUrl$index']}'
                                                .trim(),
                                          );
                                          if (uri != null &&
                                              [
                                                'http',
                                                'https',
                                              ].contains(uri.scheme) &&
                                              uri.host.isNotEmpty &&
                                              await launchUrl(
                                                uri,
                                                webOnlyWindowName: '_blank',
                                              ))
                                            return;
                                          if (context.mounted)
                                            showPurchasingMessage(
                                              context,
                                              message:
                                                  '\u0e40\u0e1b\u0e34\u0e14\u0e25\u0e34\u0e07\u0e01\u0e4c\u0e2d\u0e49\u0e32\u0e07\u0e2d\u0e34\u0e07\u0e44\u0e21\u0e48\u0e44\u0e14\u0e49',
                                              error: true,
                                            );
                                        },
                                      ),
                                ],
                              ),
                            ],
                          ],
                        );
                        final imageCards = Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final file in images) _imageCard(id, file),
                          ],
                        );
                        if (images.isEmpty) return information;
                        if (constraints.maxWidth < 600) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              information,
                              const SizedBox(height: 12),
                              imageCards,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: information),
                            const SizedBox(width: 16),
                            Expanded(child: imageCards),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  bool _canReceive(Map<String, dynamic> detail, Map item) {
    final workflow =
        (detail['workflows'] as Map?)?['${item['detailId']}'] as Map?;
    return (workflow?['actions'] as List?)?.contains('RECEIVE_WORK') == true;
  }

  bool _hasStarted(Map<String, dynamic> detail, Map item) {
    final workflow =
        (detail['workflows'] as Map?)?['${item['detailId']}'] as Map?;
    final status = workflow?['workStatus'];
    return status != null && !['NEW', 'RECEIVED', 'ASSIGNED'].contains(status);
  }

  Widget _coloredBadge(String text, {bool small = false, Color? badgeColor}) {
    final color = badgeColor ?? purchasingUiTokens.primaryColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w400,
          fontSize: small ? 14 : null,
        ),
      ),
    );
  }

  Widget _statusBadge(
    Map<String, dynamic> row,
    Map<String, dynamic> detail,
    Map item,
  ) {
    final workflow =
        (detail['workflows'] as Map?)?['${item['detailId']}'] as Map?;
    final workStatus =
        ['WAITING_ACKNOWLEDGEMENT', 'ACKNOWLEDGED'].contains(row['workStatus'])
        ? (selectedStatus == 'EVALUATED' && row['evaluated'] == true
              ? 'EVALUATED'
              : row['workStatus'])
        : workflow?['workStatus'] == 'PAUSED'
        ? 'ON_HOLD'
        : workflow?['workStatus'];
    final status = _isApproved(row)
        ? (workStatus == 'WAITING_ACKNOWLEDGEMENT'
              ? 'รอรับทราบ'
              : workStatus == 'ACKNOWLEDGED'
              ? 'รับทราบแล้ว'
              : (workStatuses['$workStatus'] ?? '-'))
        : (approvalStatuses['${row['statusCode']}'] ?? '-');
    return _coloredBadge(
      status,
      small: true,
      badgeColor:
          [
            'RETURNED',
            'ON_HOLD',
          ].contains(_isApproved(row) ? workStatus : row['statusCode'])
          ? Colors.red.shade700
          : null,
    );
  }

  Widget _responsibleBadge(
    Map<String, dynamic> row,
    Map<String, dynamic> detail,
    Map item,
  ) {
    final workflow =
        (detail['workflows'] as Map?)?['${item['detailId']}'] as Map?;
    final name = '${workflow?['responsibleName'] ?? ''}'.trim();
    return _coloredBadge(
      'ผู้รับผิดชอบ ${name.isEmpty ? 'ยังไม่กำหนด' : name}',
      small: true,
    );
  }

  Widget _imageCard(int requestId, Map file) {
    final attachmentId = file['attachmentId'];
    final key = '$requestId/$attachmentId';
    final future = _images.putIfAbsent(key, () async {
      final api = createPurchasingApiClient();
      try {
        final data =
            await api.get(
                  '/api/purchasing/requests/$requestId/attachments/$attachmentId',
                  query: {'responsibleQueue': '${!widget.requesterView}'},
                )
                as Map;
        return base64Decode(data['base64'] as String);
      } finally {
        disposePurchasingApiClient(api);
      }
    });
    return FutureBuilder<Uint8List>(
      future: future,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        return Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          color: Theme.of(context).colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(4),
            side: BorderSide(color: purchasingUiTokens.borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: bytes == null
                ? null
                : () => showDialog<void>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      title: const Text('รูปแนบ'),
                      content: InteractiveViewer(child: Image.memory(bytes)),
                      actions: [
                        OutlinedButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const Text('ปิด'),
                        ),
                      ],
                    ),
                  ),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: SizedBox(
                width: 110,
                height: 90,
                child: bytes != null
                    ? Image.memory(
                        bytes,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.broken_image_outlined),
                      )
                    : Center(
                        child: snapshot.hasError
                            ? const Icon(Icons.broken_image_outlined)
                            : const CircularProgressIndicator(),
                      ),
              ),
            ),
          ),
        );
      },
    );
  }

  String _dateTime(dynamic value) {
    final date = DateTime.tryParse('$value')?.toLocal();
    if (date == null) return '-';
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(date.day)}/${two(date.month)}/${date.year} ${two(date.hour)}:${two(date.minute)}';
  }

  String _elapsed(Map<String, dynamic> row, Map? workflow) {
    final start = DateTime.tryParse(
      '${row[widget.requesterView ? 'submittedAt' : 'approvedAt']}',
    )?.toLocal();
    if (start == null) return '-';
    final isCompleted = workflow?['workStatus'] == 'COMPLETED';
    final history = (workflow?['history'] as List? ?? const [])
        .whereType<Map>();
    final close = history.where(
      (event) =>
          ['COMPLETED', 'SAVE_WORK', 'EVALUATE'].contains(event['action']) &&
          event['action'] != 'APPROVED',
    );
    final end = isCompleted
        ? (close.isEmpty
              ? null
              : DateTime.tryParse('${close.first['time']}')?.toLocal())
        : DateTime.now();
    if (end == null || end.isBefore(start)) return '-';
    final duration = end.difference(start);
    return '${duration.inDays} วัน ${duration.inHours % 24} ชั่วโมง ${duration.inMinutes % 60} นาที';
  }

  Widget _multiSelectButton(
    String label,
    List<String> options,
    Set<String> selected,
  ) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      textStyle: const TextStyle(fontSize: 14),
      side: const BorderSide(color: Color(0xffb7c5c8), width: 1),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      foregroundColor: const Color(0xff263238),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    ),
    onPressed: options.isEmpty
        ? null
        : () async {
            final values = await showDialog<Set<String>>(
              context: context,
              builder: (_) => _MultiSelectDialog(
                title: label,
                options: options,
                initial: selected,
              ),
            );
            if (values != null && mounted) {
              setState(() {
                selected
                  ..clear()
                  ..addAll(values);
              });
            }
          },
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(selected.isEmpty ? label : '$label (${selected.length})'),
        const Icon(Icons.arrow_drop_down),
      ],
    ),
  );
}

class _MultiSelectDialog extends StatefulWidget {
  const _MultiSelectDialog({
    required this.title,
    required this.options,
    required this.initial,
  });
  final String title;
  final List<String> options;
  final Set<String> initial;
  @override
  State<_MultiSelectDialog> createState() => _MultiSelectDialogState();
}

class _MultiSelectDialogState extends State<_MultiSelectDialog> {
  late final Set<String> selected = {...widget.initial};
  String query = '';
  @override
  Widget build(BuildContext context) {
    final options = widget.options
        .where((option) => option.toLowerCase().contains(query))
        .toList();
    return AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title),
          const SizedBox(height: 12),
          const Divider(height: 1),
        ],
      ),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              onChanged: (value) =>
                  setState(() => query = value.trim().toLowerCase()),
              decoration: InputDecoration(
                labelText: 'ค้นหา${widget.title}',
                prefixIcon: const Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListTileTheme(
                minVerticalPadding: 0,
                minLeadingWidth: 24,
                horizontalTitleGap: 4,
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: options.length + 1,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, thickness: 0.6),
                  itemBuilder: (_, i) {
                    if (i == 0) {
                      return ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('แสดงทั้งหมด'),
                        onTap: () => Navigator.pop(context, <String>{}),
                      );
                    }
                    final option = options[i - 1];
                    return CheckboxListTile(
                      dense: true,
                      visualDensity: const VisualDensity(vertical: -4),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      value: selected.contains(option),
                      title: Text(option),
                      onChanged: (v) => setState(
                        () => v == true
                            ? selected.add(option)
                            : selected.remove(option),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          onPressed: () => Navigator.pop(context),
          child: const Text('ยกเลิก'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          onPressed: () => Navigator.pop(context, selected),
          child: const Text('เลือก'),
        ),
      ],
    );
  }
}
