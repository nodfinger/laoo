import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';
import 'employee_schedule_models.dart';
import 'employee_review_panel.dart';
import 'employee_schedule_repository.dart';

class EmployeeSchedulePage extends StatefulWidget {
  const EmployeeSchedulePage({super.key});
  @override
  State<EmployeeSchedulePage> createState() => _State();
}

class _State extends State<EmployeeSchedulePage> {
  final search = TextEditingController();
  late final JsonApiClient api;
  late final EmployeeScheduleRepository repo;
  ScheduleActions? actions;
  ScheduleLookups? options;
  EmployeeScheduleResult data = const EmployeeScheduleResult(
    total: 0,
    page: 1,
    pageSize: 30,
    items: [],
  );
  bool loading = true;
  bool cards = false;
  bool managingGroups = false;
  int? departmentId, groupId;
  String? message;
  bool error = false;
  bool get canEdit => actions?.screenType == 1 && actions?.edit == true;
  bool get canDelete => actions?.screenType == 1 && actions?.delete == true;
  @override
  void initState() {
    super.initState();
    api = createTimeApiClient();
    repo = EmployeeScheduleRepository(api);
    init();
  }

  @override
  void dispose() {
    search.dispose();
    disposeTimeApiClient(api);
    super.dispose();
  }

  Future<void> inspectDay(EmployeeScheduleRow employee) async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    try {
      final row =
          await api.get(
                '${EmployeeScheduleRepository.path}/employees/${employee.employeeId}/day',
                query: {'date': scheduleDate(date)},
              )
              as Map;
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(employee.fullName),
          content: Text(
            [
              MaterialLocalizations.of(ctx).formatFullDate(date),
              'กลุ่ม ${row["workGroup"] ?? "–"}',
              '${row["source"]} · ${row["shift"] ?? "–"}',
              if (row["start"] != null)
                'ช่วงที่ใช้ ${row["start"]} ถึง ${row["end"] ?? "ไม่กำหนด"}',
              if (row["reason"] != null) 'เหตุผล ${row["reason"]}',
            ].join('\n'),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ปิด'),
            ),
          ],
        ),
      );
    } catch (e) {
      notice(timeErrorText(e), true);
    }
  }

  void notice(String x, bool e) {
    if (mounted) {
      setState(() {
        message = x;
        error = e;
      });
    }
  }

  Future<void> init() async {
    try {
      final x = await Future.wait([repo.actions(), repo.lookups()]);
      final a = x[0] as ScheduleActions;
      if (!a.view) throw StateError('ไม่มีสิทธิ์ดูข้อมูลหน้าจอนี้');
      if (a.screenType != 1) {
        throw StateError('ประเภทหน้าจอไม่ตรงกับเมนู กรุณาติดต่อผู้ดูแลระบบ');
      }
      if (!mounted) return;
      setState(() {
        actions = a;
        options = x[1] as ScheduleLookups;
      });
    } catch (e) {
      if (!mounted) return;
      notice(timeErrorText(e), true);
      setState(() => loading = false);
    }
  }

  Future<void> load({int page = 1}) async {
    setState(() => loading = true);
    try {
      final x = await repo.list(
        search: search.text,
        departmentId: departmentId,
        groupId: groupId,
        page: page,
        pageSize: timePageSize,
      );
      if (mounted) setState(() => data = x);
    } catch (e) {
      notice(timeErrorText(e), true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> searchFilter(
    String label,
    List<ScheduleOption> choices, {
    required bool department,
  }) async {
    var query = '';
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final matches = choices
              .where(
                (item) => item.name.toLowerCase().contains(query.toLowerCase()),
              )
              .toList();
          return TimeActionDialog(
            icon: Icons.search,
            title: 'ค้นหา$label',
            content: SizedBox(
              width: 420,
              height: 380,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'ค้นหา$label',
                      prefixIcon: const Icon(Icons.search),
                    ),
                    onChanged: (value) =>
                        setDialogState(() => query = value.trim()),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView(
                      children: [
                        ListTile(
                          title: const Text('ทั้งหมด'),
                          onTap: () => Navigator.pop(dialogContext, -1),
                        ),
                        for (final item in matches)
                          ListTile(
                            title: Text(item.name),
                            onTap: () => Navigator.pop(dialogContext, item.id),
                          ),
                        if (matches.isEmpty)
                          const ListTile(title: Text('ไม่พบข้อมูล')),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('ปิด'),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || selected == null) return;
    setState(() {
      if (department) {
        departmentId = selected == -1 ? null : selected;
      } else {
        groupId = selected == -1 ? null : selected;
      }
    });
    await load();
  }

  Future<int?> selectScheduleGroup(
    BuildContext context,
    List<ScheduleOption> groups,
  ) {
    var query = '';
    return showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final matches = groups
              .where(
                (group) =>
                    group.name.toLowerCase().contains(query.toLowerCase()),
              )
              .toList();
          return TimeActionDialog(
            icon: Icons.search,
            title: 'ค้นหากลุ่มตาราง',
            content: SizedBox(
              width: 420,
              height: 360,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'ค้นหากลุ่มตาราง',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (value) =>
                        setDialogState(() => query = value.trim()),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: matches.isEmpty
                        ? const Center(child: Text('ไม่พบข้อมูล'))
                        : ListView(
                            children: [
                              for (final group in matches)
                                ListTile(
                                  title: Text(group.name),
                                  onTap: () =>
                                      Navigator.pop(dialogContext, group.id),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('ปิด'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> form(String mode, {EmployeeScheduleRow? row}) async {
    if (!canEdit || options == null) return;
    final o = options!;
    int? employee = row?.employeeId, group = row?.groupId, pattern, shift;
    bool off = false;
    var date = DateTime(
      DateTime.now().year,
      DateTime.now().month,
      DateTime.now().day,
    );
    var reason = '';
    List<Map<String, dynamic>> history = [];
    if (mode == 'assign' && row != null) {
      try {
        final response =
            await api.get(
                  '${EmployeeScheduleRepository.path}/employees/${row.employeeId}/group-history',
                )
                as List;
        history = response
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
      } catch (e) {
        notice('ไม่สามารถโหลดประวัติกลุ่ม: ${timeErrorText(e)}', true);
        return;
      }
      if (!mounted) return;
    }
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => TimeActionDialog(
          icon: Icons.calendar_month_outlined,
          maxWidth: mode == 'assign' && row != null ? 900 : 480,
          title: mode == 'assign'
              ? 'จัดพนักงานเข้ากลุ่ม'
              : mode == 'rotate'
              ? 'กำหนด Rotation ให้กลุ่ม'
              : 'เปลี่ยนกะเฉพาะวัน',
          content: SizedBox(
            width: row != null && mode == 'assign' ? 760 : 480,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (row != null && mode == 'assign') ...[
                  Expanded(
                    child: SizedBox(
                      height: 330,
                      child: ListView(
                        children: [
                          Text(
                            'ประวัติกลุ่มตาราง',
                            style: Theme.of(c).textTheme.titleMedium,
                          ),
                          if (history.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('ยังไม่มีประวัติ'),
                            ),
                          for (final item in history)
                            ListTile(
                              leading: Icon(
                                Icons.radio_button_checked,
                                color: timeUiTokens.primaryColor,
                              ),
                              title: Text(item['groupName']?.toString() ?? '-'),
                              subtitle: Text(
                                '${_historyDate(item['effectiveFrom'])} – ${item['effectiveTo'] == null ? 'ปัจจุบัน/ไม่กำหนด' : _historyDate(item['effectiveTo'])}\nเหตุผล: ${item['reason']?.toString().trim().isNotEmpty == true ? item['reason'] : '-'}',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 20),
                ],
                Expanded(
                  child: Form(
                    key: key,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (mode == 'override') ...[
                          const Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'เลือกพนักงานและวันที่ต้องการเปลี่ยนกะ วันอื่นใช้ตารางเดิม หากกะข้ามเที่ยงคืน ให้เลือกวันที่เริ่มกะ',
                            ),
                          ),
                          SizedBox(height: timeUiTokens.popupFieldSpacing),
                        ],
                        if (mode == 'assign' && row != null)
                          InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'พนักงาน',
                            ),
                            child: Text(row.fullName),
                          )
                        else if (mode != 'rotate')
                          drop(
                            'พนักงาน *',
                            employee,
                            o.employees,
                            (v) => set(() => employee = v),
                          ),
                        if (mode != 'override') ...[
                          SizedBox(height: timeUiTokens.popupFieldSpacing),
                          DropdownButtonFormField<int>(
                            key: ValueKey(('assign-group', group)),
                            initialValue: group,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: 'กลุ่มตาราง *',
                              suffixIcon: IconButton(
                                tooltip: 'ค้นหากลุ่มตาราง',
                                icon: const Icon(Icons.search),
                                onPressed: () async {
                                  final result = await selectScheduleGroup(
                                    c,
                                    o.groups,
                                  );
                                  if (result != null) set(() => group = result);
                                },
                              ),
                            ),
                            items: [
                              for (final item in o.groups)
                                DropdownMenuItem(
                                  value: item.id,
                                  child: Text(
                                    item.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            validator: (value) =>
                                value == null ? 'กรุณาเลือกกลุ่มตาราง' : null,
                            onChanged: (value) => set(() => group = value),
                          ),
                        ],
                        if (mode == 'rotate') ...[
                          SizedBox(height: timeUiTokens.popupFieldSpacing),
                          drop(
                            'รูปแบบหมุนกะ *',
                            pattern,
                            o.patterns,
                            (v) => set(() => pattern = v),
                          ),
                        ],
                        SizedBox(height: timeUiTokens.popupFieldSpacing),
                        InkWell(
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: c,
                              initialDate: date,
                              firstDate: DateTime(
                                DateTime.now().year,
                                DateTime.now().month,
                                DateTime.now().day,
                              ),
                              lastDate: DateTime(
                                DateTime.now().year + 5,
                                12,
                                31,
                              ),
                            );
                            if (picked != null) set(() => date = picked);
                          },
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: mode == 'override'
                                  ? 'วันที่เปลี่ยนกะ *'
                                  : 'วันที่เริ่มใช้ *',
                              suffixIcon: const Icon(
                                Icons.calendar_month_outlined,
                              ),
                            ),
                            child: Text(_historyDate(scheduleDate(date))),
                          ),
                        ),
                        if (mode == 'override') ...[
                          SizedBox(height: timeUiTokens.popupFieldSpacing),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('กำหนดเป็นวันหยุด'),
                            value: off,
                            onChanged: (v) => set(() => off = v!),
                          ),
                          if (!off)
                            drop(
                              'กะใหม่ *',
                              shift,
                              o.shifts,
                              (v) => set(() => shift = v),
                            ),
                        ],
                        SizedBox(height: timeUiTokens.popupFieldSpacing),
                        TextFormField(
                          maxLines: 3,
                          decoration: InputDecoration(
                            labelText: mode == 'assign' ? 'เหตุผล' : 'เหตุผล *',
                          ),
                          validator: (v) =>
                              mode != 'assign' && v!.trim().isEmpty
                              ? 'กรุณาระบุเหตุผล'
                              : null,
                          onChanged: (v) => reason = v,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton.icon(
              onPressed: () async {
                if (!key.currentState!.validate()) return;
                try {
                  if (mode == 'assign') {
                    await repo.assign(
                      employeeId: employee!,
                      groupId: group!,
                      date: date,
                      reason: reason,
                    );
                  } else if (mode == 'rotate') {
                    await repo.rotate(
                      groupId: group!,
                      patternId: pattern!,
                      date: date,
                      reason: reason,
                    );
                  } else {
                    await repo.override(
                      employeeId: employee!,
                      date: date,
                      dayOff: off,
                      shiftId: shift,
                      reason: reason,
                    );
                  }
                  if (c.mounted) Navigator.pop(c, true);
                } catch (e) {
                  if (!c.mounted) return;
                  await showDialog<void>(
                    context: c,
                    builder: (ctx) => TimeActionDialog(
                      icon: Icons.error_outline,
                      title: 'บันทึกข้อมูลไม่สำเร็จ',
                      destructive: true,
                      content: Text(
                        mode == 'override'
                            ? '${timeErrorText(e)}\n\nกรุณาตรวจสอบพนักงาน วันที่เปลี่ยนกะ กะใหม่หรือวันหยุด และเหตุผล แล้วลองบันทึกอีกครั้ง'
                            : '${timeErrorText(e)}\n\nกรุณาตรวจสอบวันที่เริ่มใช้ กลุ่มตาราง และเหตุผล แล้วลองบันทึกอีกครั้ง',
                      ),
                      actions: [
                        OutlinedButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('ปิด'),
                        ),
                      ],
                    ),
                  );
                }
              },
              icon: const Icon(Icons.save_outlined),
              label: const Text('บันทึก'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await load(page: data.page);
    notice(
      mode == 'override'
          ? 'บันทึกตารางเฉพาะวันที่ ${_historyDate(scheduleDate(date))} สำเร็จ'
          : 'บันทึกข้อมูลสำเร็จ',
      false,
    );
  }

  String _historyDate(Object? value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return '-';
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  Future<void> remove(EmployeeScheduleRow row) async {
    if (!canDelete || row.assignmentId == null || row.rowVersion == null) {
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => TimeDeleteDialog(
        itemLabel:
            "${row.employeeCode} — ${row.fullName} / ${row.groupName ?? '-'}",
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await repo.deleteAssignment(row.assignmentId!, row.rowVersion!);
      await load(
        page: data.page > 1 && data.items.length == 1
            ? data.page - 1
            : data.page,
      );
      notice('ลบการจัดตารางสำเร็จ', false);
    } catch (e) {
      notice(timeErrorText(e), true);
    }
  }

  Widget drop(
    String label,
    int? value,
    List<ScheduleOption> items,
    ValueChanged<int?> change,
  ) => DropdownButtonFormField<int>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: items
        .map(
          (x) => DropdownMenuItem(
            value: x.id,
            child: Text(
              '${x.code} — ${x.name}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        )
        .toList(),
    validator: (v) => v == null ? 'กรุณาเลือกข้อมูล' : null,
    onChanged: change,
  );
  Widget _table() => LaooWorkspaceDataTable(
    tokens: timeUiTokens.workspace,
    headingRowColor: WidgetStatePropertyAll(
      timeUiTokens.primaryColor.withValues(alpha: .10),
    ),
    columns: const [
      LaooWorkspaceTableColumns.id,
      DataColumn(label: Text('จัดการ'), columnWidth: FixedColumnWidth(112)),
      DataColumn(label: Text('กลุ่มตาราง')),
      DataColumn(label: Text('ชื่อพนักงาน'), columnWidth: FlexColumnWidth()),
      DataColumn(label: Text('ชื่อเล่น')),
    ],
    rows: [
      for (var index = 0; index < data.items.length; index++)
        DataRow(
          cells: [
            DataCell(Text('${(data.page - 1) * data.pageSize + index + 1}')),
            DataCell(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (canEdit)
                    IconButton(
                      tooltip: 'จัดเข้ากลุ่ม',
                      onPressed: () => form('assign', row: data.items[index]),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                ],
              ),
            ),
            DataCell(Text(data.items[index].groupName ?? '-')),
            DataCell(Text(data.items[index].fullName)),
            DataCell(
              Text(
                data.items[index].nickName?.trim().isNotEmpty == true
                    ? data.items[index].nickName!
                    : '-',
              ),
            ),
          ],
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final caption = actions?.caption ?? 'ตารางพนักงานรายบุคคล';
    if (!managingGroups) {
      return buildTimeWorkspaceShell(
        pageTitle: caption,
        activeMenu: TimeMenuCodes.employeeSchedules,
        child: Padding(
          padding: timeUiTokens.contentMargin,
          child: Column(
            children: [
              TimeCaptionCard(
                api: api,
                menuCode: TimeMenuCodes.employeeSchedules,
                caption: caption,
                trailing: canEdit
                    ? OutlinedButton.icon(
                        onPressed: () {
                          setState(() => managingGroups = true);
                          load();
                        },
                        icon: const Icon(Icons.group_outlined),
                        label: const Text('จัดเข้ากลุ่ม'),
                      )
                    : null,
              ),
              const SizedBox(height: 8),
              Expanded(
                child: options != null && actions?.view == true
                    ? EmployeeReviewPanel(
                        api: api,
                        options: options!,
                        editable: canEdit,
                      )
                    : Center(
                        child: message != null
                            ? Text(message!)
                            : const CircularProgressIndicator(),
                      ),
              ),
            ],
          ),
        ),
      );
    }
    return buildTimeWorkspaceShell(
      pageTitle: caption,
      activeMenu: TimeMenuCodes.employeeSchedules,
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: timeUiTokens.contentMargin,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TimeCaptionCard(
                    api: api,
                    menuCode: TimeMenuCodes.employeeSchedules,
                    caption: caption,
                    trailing: LaooListCardToggle(
                      tokens: timeUiTokens.workspace,
                      cards: cards,
                      onChanged: (value) => setState(() => cards = value),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => managingGroups = false),
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('กลับหน้ารายบุคคล'),
                    ),
                  ),
                  LaooFilterCard(
                    tokens: timeUiTokens.workspace,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (canEdit)
                          Wrap(
                            spacing: timeUiTokens.itemSpacing,
                            runSpacing: timeUiTokens.itemSpacing,
                            children: [
                              FilledButton.icon(
                                onPressed: () => form('assign'),
                                icon: const Icon(Icons.group_add_outlined),
                                label: const Text('จัดเข้ากลุ่ม'),
                              ),
                            ],
                          ),
                        if (canEdit) SizedBox(height: timeUiTokens.cardSpacing),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            SizedBox(
                              width: 320,
                              child: TextField(
                                controller: search,
                                onSubmitted: (_) => load(),
                                decoration: InputDecoration(
                                  labelText: 'ค้นหาชื่อจริงหรือชื่อเล่น',
                                  prefixIcon: const Icon(Icons.search),
                                  suffixIcon: IconButton(
                                    onPressed: () => load(),
                                    icon: const Icon(Icons.search),
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 200,
                              child: DropdownButtonFormField<int>(
                                key: ValueKey(('department', departmentId)),
                                initialValue: departmentId,
                                decoration: InputDecoration(
                                  labelText: 'แผนก',
                                  suffixIcon: IconButton(
                                    tooltip: 'ค้นหาแผนก',
                                    icon: const Icon(Icons.search),
                                    onPressed: () => searchFilter(
                                      'แผนก',
                                      options?.departments ?? [],
                                      department: true,
                                    ),
                                  ),
                                ),
                                items: [
                                  const DropdownMenuItem<int>(
                                    value: null,
                                    child: Text('ทั้งหมด'),
                                  ),
                                  for (final d
                                      in options?.departments ??
                                          <ScheduleOption>[])
                                    DropdownMenuItem(
                                      value: d.id,
                                      child: Text(
                                        d.name,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: (value) {
                                  setState(() => departmentId = value);
                                  load();
                                },
                              ),
                            ),
                            SizedBox(
                              width: 200,
                              child: DropdownButtonFormField<int>(
                                key: ValueKey(('group', groupId)),
                                initialValue: groupId,
                                decoration: InputDecoration(
                                  labelText: 'กลุ่มตาราง',
                                  suffixIcon: IconButton(
                                    tooltip: 'ค้นหากลุ่มตาราง',
                                    icon: const Icon(Icons.search),
                                    onPressed: () => searchFilter(
                                      'กลุ่มตาราง',
                                      options?.groups ?? [],
                                      department: false,
                                    ),
                                  ),
                                ),
                                items: [
                                  const DropdownMenuItem<int>(
                                    value: null,
                                    child: Text('ทั้งหมด'),
                                  ),
                                  for (final g
                                      in options?.groups ?? <ScheduleOption>[])
                                    DropdownMenuItem(
                                      value: g.id,
                                      child: Text(
                                        g.name,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: (value) {
                                  setState(() => groupId = value);
                                  load();
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: timeUiTokens.itemSpacing),
                  Expanded(
                    child: Card(
                      child: loading
                          ? const Center(child: CircularProgressIndicator())
                          : data.items.isEmpty
                          ? const Center(child: Text('ไม่พบข้อมูล'))
                          : cards
                          ? ListView.separated(
                              itemCount: data.items.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (c, i) {
                                final x = data.items[i];
                                return ListTile(
                                  leading: CircleAvatar(
                                    child: Text(
                                      '${(data.page - 1) * data.pageSize + i + 1}',
                                    ),
                                  ),
                                  title: Text(
                                    '${x.groupName ?? 'ยังไม่มีกลุ่ม'} — ${x.fullName}',
                                  ),
                                  subtitle: Text(
                                    'ชื่อเล่น: ${x.nickName?.trim().isNotEmpty == true ? x.nickName : '-'}',
                                  ),
                                  trailing: canEdit
                                      ? Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (canEdit)
                                              IconButton(
                                                tooltip: 'จัดเข้ากลุ่ม',
                                                onPressed: () =>
                                                    form('assign', row: x),
                                                icon: const Icon(
                                                  Icons.edit_outlined,
                                                ),
                                              ),
                                          ],
                                        )
                                      : null,
                                );
                              },
                            )
                          : _table(),
                    ),
                  ),
                  SizedBox(height: timeUiTokens.itemSpacing),
                  TimePaginationCard(
                    tokens: timeUiTokens.workspace,
                    page: data.page,
                    pageCount: data.total == 0
                        ? 1
                        : (data.total / data.pageSize).ceil(),
                    pageSize: data.pageSize,
                    total: data.total,
                    onPrevious: data.page > 1
                        ? () => load(page: data.page - 1)
                        : null,
                    onNext: data.page * data.pageSize < data.total
                        ? () => load(page: data.page + 1)
                        : null,
                  ),
                ],
              ),
            ),
          ),
          if (message != null)
            Positioned(
              top: 12,
              right: 12,
              child: buildTimeMessage(
                message: message!,
                error: error,
                onClose: () => setState(() => message = null),
              ),
            ),
        ],
      ),
    );
  }
}
