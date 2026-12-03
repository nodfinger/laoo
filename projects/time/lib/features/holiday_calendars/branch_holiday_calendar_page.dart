import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';

class BranchHolidayCalendarPage extends StatefulWidget {
  const BranchHolidayCalendarPage({super.key});
  @override
  State<BranchHolidayCalendarPage> createState() =>
      _BranchHolidayCalendarPageState();
}

class _BranchHolidayCalendarPageState extends State<BranchHolidayCalendarPage> {
  late final JsonApiClient api;
  final search = TextEditingController();
  Map<String, dynamic>? actions;
  List<Map<String, dynamic>> branches = [], items = [];
  int? branchId;
  int year = DateTime.now().year;
  int page = 1, total = 0;
  bool loading = true, cards = false, messageError = false;
  String? message;
  bool get canCreate =>
      actions?['screenType'] == 1 && actions?['create'] == true;
  bool get canEdit => actions?['screenType'] == 1 && actions?['edit'] == true;
  bool get canDelete =>
      actions?['screenType'] == 1 && actions?['delete'] == true;

  @override
  void initState() {
    super.initState();
    api = createTimeApiClient();
    _init();
  }

  @override
  void dispose() {
    search.dispose();
    disposeTimeApiClient(api);
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final a = Map<String, dynamic>.from(
        await api.get('/api/time/holiday-calendars/assignments/actions') as Map,
      );
      if (a['view'] != true) throw StateError('ไม่มีสิทธิ์ดูข้อมูลหน้าจอนี้');
      final b = Map<String, dynamic>.from(
        await api.get('/api/time/holiday-calendars/branches') as Map,
      );
      branches = (b['items'] as List? ?? const [])
          .map((x) => Map<String, dynamic>.from(x as Map))
          .toList();
      if (mounted) setState(() => actions = a);
      await load();
    } catch (e) {
      show(timeErrorText(e), true);
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> load({int targetPage = 1}) async {
    if (!mounted) return;
    setState(() => loading = true);
    try {
      final result = Map<String, dynamic>.from(
        await api.get(
              '/api/time/branch-holidays',
              query: {
                'page': '$targetPage',
                'pageSize': '$timePageSize',
                'year': '$year',
                if (branchId != null) 'branchId': '$branchId',
                if (search.text.trim().isNotEmpty) 'search': search.text.trim(),
              },
            )
            as Map,
      );
      if (!mounted) return;
      setState(() {
        page = (result['page'] as num).toInt();
        total = (result['total'] as num).toInt();
        items = (result['items'] as List)
            .map((x) => Map<String, dynamic>.from(x as Map))
            .toList();
      });
    } catch (e) {
      show(timeErrorText(e), true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void show(String text, bool error) {
    if (mounted) {
      setState(() {
        message = text;
        messageError = error;
      });
    }
  }

  Future<void> edit([Map<String, dynamic>? item]) async {
    if (item == null ? !canCreate : !canEdit) return;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _HolidayDialog(
        caption: actions?['caption'] as String? ?? '',
        branches: branches,
        selectedBranch: branchId,
        item: item,
      ),
    );
    if (result == null) return;
    try {
      final response = item == null
          ? await api.post('/api/time/branch-holidays', body: result)
          : await api.put(
              '/api/time/branch-holidays/${item['id']}',
              body: result,
            );
      await load(targetPage: page);
      final notice = response is Map ? response['notice']?.toString() : null;
      show('บันทึกข้อมูลสำเร็จ${notice == null ? '' : ' • $notice'}', false);
    } catch (e) {
      show(timeErrorText(e), true);
    }
  }

  Future<void> remove(Map<String, dynamic> item) async {
    if (!canDelete) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => TimeDeleteDialog(itemLabel: '${item['holidayName']}'),
    );
    if (ok != true) return;
    try {
      final response = await api.delete(
        '/api/time/branch-holidays/${item['id']}',
        query: {'rowVersion': '${item['rowVersion']}'},
      );
      await load(targetPage: page > 1 && items.length == 1 ? page - 1 : page);
      final notice = response is Map ? response['notice']?.toString() : null;
      show('ลบข้อมูลสำเร็จ${notice == null ? '' : ' • $notice'}', false);
    } catch (e) {
      show(timeErrorText(e), true);
    }
  }

  Future<void> copyHolidays() async {
    if (!canCreate) return;
    final request = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CopyHolidayDialog(branches: branches),
    );
    if (request == null) return;
    try {
      final result = Map<String, dynamic>.from(
        await api.post('/api/time/branch-holidays/copy', body: request) as Map,
      );
      if (!mounted) return;
      setState(() {
        year = request['year'] as int;
        branchId = request['targetBranchId'] as int;
      });
      await load();
      show(
        'คัดลอกแล้ว ${result['created']} รายการ • ข้ามวันที่มีอยู่แล้ว ${result['skipped']} รายการ',
        false,
      );
    } catch (e) {
      show(timeErrorText(e), true);
    }
  }

  String formatDate(dynamic value) {
    final d = DateTime.tryParse('$value');
    if (d == null) return '-';
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  Widget holidayDateLabel(dynamic value) {
    final date = DateTime.tryParse('$value');
    if (date == null) return const Text('-');
    const weekdays = [
      'จันทร์',
      'อังคาร',
      'พุธ',
      'พฤหัสบดี',
      'ศุกร์',
      'เสาร์',
      'อาทิตย์',
    ];
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: timeUiTokens.primaryColor.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            weekdays[date.weekday - 1],
            style: timeUiTokens.tableStyle.copyWith(
              color: timeUiTokens.primaryColor,
            ),
          ),
        ),
        Text(formatDate(value), style: timeUiTokens.tableStyle),
      ],
    );
  }

  Future<void> recalculate() async {
    final selectedBranch = branchId;
    if (selectedBranch == null || !canEdit) return;
    final day = await showDatePicker(
      context: context,
      initialDate: timeUiTokens.businessDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (day == null || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => TimeActionDialog(
        icon: Icons.calculate_outlined,
        title: 'ยืนยันคำนวณเวลาใหม่',
        content: Text(
          'คำนวณผลวันที่ ${formatDate(day.toIso8601String())} เฉพาะพนักงานในขอบเขตสิทธิ์และงวดที่ยังไม่ปิดหรือไม่',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('คำนวณ'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final date =
          '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
      final response = Map<String, dynamic>.from(
        await api.post(
              '/api/time/branch-holidays/recalculate',
              body: {'branchId': selectedBranch, 'workDate': date},
            )
            as Map,
      );
      show(
        'คำนวณผลเวลาแล้ว ${response['recalculated']} คน (เฉพาะงวดที่ยังไม่ปิด)',
        false,
      );
    } catch (e) {
      show(timeErrorText(e), true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final caption = actions?['caption']?.toString() ?? 'ปฏิทินวันหยุดสาขา';
    final showCards = cards || MediaQuery.sizeOf(context).width <= 600;
    return buildTimeWorkspaceShell(
      pageTitle: caption,
      activeMenu: TimeMenuCodes.branchHolidayCalendars,
      child: Stack(
        children: [
          Positioned.fill(
            child: LaooListWorkspace(
              tokens: timeUiTokens.workspace,
              caption: TimeCaptionCard(
                api: api,
                menuCode: TimeMenuCodes.branchHolidayCalendars,
                caption: caption,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (MediaQuery.sizeOf(context).width > 600)
                      LaooListCardToggle(
                        tokens: timeUiTokens.workspace,
                        cards: cards,
                        onChanged: (x) => setState(() => cards = x),
                      ),
                    if (canCreate) ...[
                      SizedBox(width: timeUiTokens.itemSpacing),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          fixedSize: const Size.fromHeight(48),
                        ),
                        onPressed: copyHolidays,
                        icon: const Icon(Icons.content_copy_outlined),
                        label: const Text('คัดลอกวันหยุด'),
                      ),
                      SizedBox(width: timeUiTokens.itemSpacing),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          fixedSize: const Size.fromHeight(48),
                        ),
                        onPressed: () => edit(),
                        icon: const Icon(Icons.add),
                        label: const Text('เพิ่ม'),
                      ),
                    ],
                  ],
                ),
              ),
              filter: Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 160,
                    child: DropdownButtonFormField<int>(
                      initialValue: year,
                      decoration: const InputDecoration(labelText: 'ประจำปี'),
                      style: timeUiTokens.inputStyle,
                      items: [
                        for (
                          var y = DateTime.now().year + 1;
                          y >= DateTime.now().year - 10;
                          y--
                        )
                          DropdownMenuItem(value: y, child: Text('$y')),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() => year = value);
                        load();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 260,
                    child: DropdownButtonFormField<int?>(
                      initialValue: branchId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'สาขา'),
                      style: timeUiTokens.inputStyle,
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('ทุกสาขา'),
                        ),
                        ...branches.map(
                          (x) => DropdownMenuItem<int?>(
                            value: (x['branchId'] as num).toInt(),
                            child: Text('${x['branchName']}'),
                          ),
                        ),
                      ],
                      onChanged: (x) {
                        setState(() => branchId = x);
                        load();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 300,
                    child: TextField(
                      controller: search,
                      onSubmitted: (_) => load(),
                      decoration: const InputDecoration(
                        labelText: 'ค้นหาวันที่หรือชื่อวันหยุด',
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: loading ? null : () => load(),
                    icon: const Icon(Icons.search),
                    label: const Text('ค้นหา'),
                  ),
                  if (canEdit)
                    OutlinedButton.icon(
                      onPressed: branchId == null ? null : recalculate,
                      icon: const Icon(Icons.calculate_outlined),
                      label: const Text('คำนวณเวลาใหม่'),
                    ),
                ],
              ),
              table: loading
                  ? const Center(child: CircularProgressIndicator())
                  : items.isEmpty
                  ? const Center(child: Text('ไม่พบข้อมูล'))
                  : showCards
                  ? ListView.separated(
                      padding: timeUiTokens.cardPadding,
                      itemCount: items.length,
                      separatorBuilder: (_, _) =>
                          SizedBox(height: timeUiTokens.itemSpacing),
                      itemBuilder: (_, i) => Card(
                        child: ListTile(
                          title: Text('${items[i]['holidayName']}'),
                          subtitle: Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text('${items[i]['branchName']}'),
                              holidayDateLabel(items[i]['holidayDate']),
                            ],
                          ),
                          trailing: _buttons(items[i]),
                        ),
                      ),
                    )
                  : Padding(
                      padding: timeUiTokens.cardPadding,
                      child: LayoutBuilder(
                        builder: (_, constraints) => SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minWidth: constraints.maxWidth,
                            ),
                            child: DataTable(
                              headingTextStyle: timeUiTokens.tableStyle.copyWith(
                                color: timeUiTokens.primaryColor,
                                fontWeight: FontWeight.w700,
                              ),
                              dataTextStyle: timeUiTokens.tableStyle,
                              headingRowColor: WidgetStatePropertyAll(
                                timeUiTokens.primaryColor.withValues(alpha: .10),
                              ),
                              border: TableBorder(
                                horizontalInside: BorderSide(
                                  color: timeUiTokens.borderColor,
                                ),
                              ),
                              columns: const [
                                DataColumn(label: Text('จัดการ')),
                                DataColumn(label: Text('สาขา')),
                                DataColumn(label: Text('วันที่')),
                                DataColumn(label: Text('วันหยุด')),
                              ],
                              rows: items
                                  .map(
                                    (x) => DataRow(
                                      cells: [
                                        DataCell(_buttons(x)),
                                        DataCell(Text('${x['branchName']}')),
                                        DataCell(
                                          holidayDateLabel(x['holidayDate']),
                                        ),
                                        DataCell(Text('${x['holidayName']}')),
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
                pageCount: total == 0 ? 1 : (total / timePageSize).ceil(),
                pageSize: timePageSize,
                total: total,
                onPrevious: page > 1 ? () => load(targetPage: page - 1) : null,
                onNext: page * timePageSize < total
                    ? () => load(targetPage: page + 1)
                    : null,
              ),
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

  Widget _buttons(Map<String, dynamic> item) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (item['isLocked'] == true)
        const Tooltip(
          message: 'ปิดงวดแล้ว ไม่สามารถแก้ไขหรือลบได้',
          child: Icon(Icons.lock_outline),
        ),
      if (canEdit && item['isLocked'] != true)
        IconButton(
          onPressed: () => edit(item),
          tooltip: 'แก้ไข',
          icon: const Icon(Icons.edit_outlined),
        ),
      if (canDelete && item['isLocked'] != true)
        IconButton(
          onPressed: () => remove(item),
          tooltip: 'ลบ',
          icon: Icon(
            Icons.delete_outline,
            color: Theme.of(context).colorScheme.error,
          ),
        ),
    ],
  );
}

class _CopyHolidayDialog extends StatefulWidget {
  const _CopyHolidayDialog({required this.branches});
  final List<Map<String, dynamic>> branches;
  @override
  State<_CopyHolidayDialog> createState() => _CopyHolidayDialogState();
}

class _CopyHolidayDialogState extends State<_CopyHolidayDialog> {
  final form = GlobalKey<FormState>();
  int year = DateTime.now().year;
  int? source, target;
  @override
  Widget build(BuildContext context) => TimeActionDialog(
    icon: Icons.content_copy_outlined,
    title: 'คัดลอกวันหยุด',
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<int>(
            initialValue: year,
            decoration: const InputDecoration(labelText: 'ประจำปี *'),
            style: timeUiTokens.inputStyle,
            items: [
              for (final y in [DateTime.now().year, DateTime.now().year + 1])
                DropdownMenuItem(value: y, child: Text('$y')),
            ],
            onChanged: (value) => setState(() => year = value ?? year),
          ),
          SizedBox(height: timeUiTokens.popupFieldSpacing),
          branchField(
            'สาขาต้นแบบ *',
            source,
            (value) => setState(() {
              source = value;
              if (target == source) target = null;
            }),
          ),
          SizedBox(height: timeUiTokens.popupFieldSpacing),
          branchField(
            'คัดลอกไปสาขา *',
            target,
            (value) => setState(() => target = value),
            excludedBranch: source,
          ),
        ],
      ),
    ),
    actions: [
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('ยกเลิก'),
      ),
      FilledButton.icon(
        onPressed: () {
          if (form.currentState?.validate() != true) return;
          Navigator.pop(context, {
            'year': year,
            'sourceBranchId': source,
            'targetBranchId': target,
          });
        },
        icon: const Icon(Icons.content_copy_outlined),
        label: const Text('คัดลอก'),
      ),
    ],
  );

  Widget branchField(
    String label,
    int? value,
    ValueChanged<int?> onChanged, {
    int? excludedBranch,
  }) => DropdownButtonFormField<int>(
    key: ValueKey('$label-$excludedBranch'),
    initialValue: value,
    isExpanded: true,
    style: timeUiTokens.inputStyle,
    decoration: InputDecoration(labelText: label),
    items: widget.branches
        .where(
          (branch) => (branch['branchId'] as num).toInt() != excludedBranch,
        )
        .map(
          (branch) => DropdownMenuItem<int>(
            value: (branch['branchId'] as num).toInt(),
            child: Text(
              '${branch['branchName']}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        )
        .toList(),
    onChanged: onChanged,
    validator: (value) => value == null
        ? 'กรุณาเลือกสาขา'
        : source != null && source == target
        ? 'กรุณาเลือกสาขาที่ต่างกัน'
        : null,
  );
}

class _HolidayDialog extends StatefulWidget {
  const _HolidayDialog({
    required this.caption,
    required this.branches,
    this.selectedBranch,
    this.item,
  });
  final List<Map<String, dynamic>> branches;
  final String caption;
  final int? selectedBranch;
  final Map<String, dynamic>? item;
  @override
  State<_HolidayDialog> createState() => _HolidayDialogState();
}

class _HolidayDialogState extends State<_HolidayDialog> {
  final form = GlobalKey<FormState>();
  late final TextEditingController name;
  int? branch;
  late DateTime date;
  @override
  void initState() {
    super.initState();
    name = TextEditingController(text: widget.item?['holidayName']?.toString());
    branch =
        (widget.item?['branchId'] as num?)?.toInt() ?? widget.selectedBranch;
    date =
        DateTime.tryParse('${widget.item?['holidayDate'] ?? ''}') ??
        timeUiTokens.businessDate;
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  String get dateValue =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  @override
  Widget build(BuildContext context) => TimeActionDialog(
    icon: Icons.calendar_month_outlined,
    title: '${widget.caption} > ${widget.item == null ? 'เพิ่ม' : 'แก้ไข'}',
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<int>(
            initialValue: branch,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'สาขา *'),
            style: timeUiTokens.inputStyle,
            items: widget.branches
                .map(
                  (x) => DropdownMenuItem<int>(
                    value: (x['branchId'] as num).toInt(),
                    child: Text('${x['branchName']}'),
                  ),
                )
                .toList(),
            onChanged: widget.item == null
                ? (x) => setState(() => branch = x)
                : null,
            validator: (x) => x == null ? 'กรุณาเลือกสาขา' : null,
          ),
          SizedBox(height: timeUiTokens.popupFieldSpacing),
          InkWell(
            onTap: () async {
              final x = await showDatePicker(
                context: context,
                initialDate: date,
                firstDate: DateTime(1900),
                lastDate: DateTime(2200),
              );
              if (x != null && mounted) setState(() => date = x);
            },
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: 'วันที่ *',
                suffixIcon: Icon(Icons.calendar_today_outlined),
              ),
              child: Text(
                '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}',
              ),
            ),
          ),
          SizedBox(height: timeUiTokens.popupFieldSpacing),
          TextFormField(
            controller: name,
            maxLength: 200,
            style: timeUiTokens.inputStyle,
            decoration: const InputDecoration(
              labelText: 'ชื่อวันหยุด *',
              counterText: '',
            ),
            validator: (x) =>
                x == null || x.trim().isEmpty ? 'กรุณาระบุชื่อวันหยุด' : null,
          ),
        ],
      ),
    ),
    actions: [
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('ยกเลิก'),
      ),
      FilledButton.icon(
        onPressed: () {
          if (form.currentState?.validate() != true) return;
          Navigator.pop(context, {
            'branchId': branch,
            'holidayDate': dateValue,
            'holidayName': name.text.trim(),
            'rowVersion': widget.item?['rowVersion'],
          });
        },
        icon: const Icon(Icons.save_outlined),
        label: const Text('บันทึก'),
      ),
    ],
  );
}
