import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';
import 'schedule_group_models.dart';
import 'schedule_group_repository.dart';

class ScheduleGroupPage extends StatefulWidget {
  const ScheduleGroupPage({super.key});
  @override
  State<ScheduleGroupPage> createState() => _State();
}

class _State extends State<ScheduleGroupPage> {
  final search = TextEditingController();
  late final JsonApiClient api;
  late final ScheduleGroupRepository repo;
  ScheduleGroupActions? actions;
  ScheduleGroupResult data = const ScheduleGroupResult(
    total: 0,
    page: 1,
    pageSize: 30,
    items: [],
  );
  bool loading = true;
  bool? active = true;
  bool cards = false;
  String? message;
  bool error = false;
  bool get canCreate => actions?.screenType == 1 && actions?.create == true;
  bool get canEdit => actions?.screenType == 1 && actions?.edit == true;
  bool get canDelete => actions?.screenType == 1 && actions?.delete == true;
  @override
  void initState() {
    super.initState();
    api = createTimeApiClient();
    repo = ScheduleGroupRepository(api);
    init();
  }

  @override
  void dispose() {
    search.dispose();
    disposeTimeApiClient(api);
    super.dispose();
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
      final a = await repo.actions();
      if (!a.view) throw StateError('ไม่มีสิทธิ์ดูข้อมูลหน้าจอนี้');
      setState(() => actions = a);
      await load();
    } catch (e) {
      notice(timeErrorText(e), true);
      setState(() => loading = false);
    }
  }

  Future<void> load({int page = 1}) async {
    setState(() => loading = true);
    try {
      final x = await repo.list(
        search: search.text,
        active: active,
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

  Future<void> edit([ScheduleGroup? source]) async {
    if (source == null ? !canCreate : !canEdit) return;
    final x = source == null
        ? ScheduleGroup(
            code: 'GROUP-${DateTime.now().microsecondsSinceEpoch}',
            name: '',
          )
        : ScheduleGroup(
            id: source.id,
            code: source.code,
            name: source.name,
            description: source.description,
            active: source.active,
            members: source.members,
            rowVersion: source.rowVersion,
          );
    final key = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => TimeActionDialog(
        icon: Icons.group_work_outlined,
        title:
            "${actions?.caption ?? ''} > ${x.id == null ? 'เพิ่ม' : 'แก้ไข'}",
        content: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Text('สถานะ'),
                  const SizedBox(width: 8),
                  StatefulBuilder(
                    builder: (c, set) => Switch(
                      value: x.active,
                      onChanged: (v) => set(() => x.active = v),
                    ),
                  ),
                ],
              ),
              SizedBox(height: timeUiTokens.popupFieldSpacing),
              TextFormField(
                initialValue: x.name,
                decoration: const InputDecoration(labelText: 'ชื่อกลุ่ม *'),
                validator: (v) =>
                    v!.trim().isEmpty ? 'กรุณาระบุชื่อกลุ่ม' : null,
                onChanged: (v) => x.name = v,
              ),
              SizedBox(height: timeUiTokens.popupFieldSpacing),
              TextFormField(
                initialValue: x.description,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'รายละเอียด'),
                onChanged: (v) => x.description = v,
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
            onPressed: () {
              if (key.currentState!.validate()) Navigator.pop(c, true);
            },
            icon: const Icon(Icons.save_outlined),
            label: const Text('บันทึก'),
          ),
        ],
      ),
    );
    if (saved != true) return;
    try {
      await repo.save(x);
      await load(page: data.page);
      notice('บันทึกข้อมูลสำเร็จ', false);
    } catch (e) {
      notice(timeErrorText(e), true);
    }
  }

  Future<void> remove(ScheduleGroup x) async {
    if (!canDelete) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => TimeDeleteDialog(itemLabel: x.name),
    );
    if (ok != true || !mounted) return;
    try {
      await repo.delete(x);
      await load(page: data.page);
      notice('ลบข้อมูลสำเร็จ', false);
    } catch (e) {
      notice(timeErrorText(e), true);
    }
  }

  Future<void> assignMembers(ScheduleGroup group) async {
    if (!canEdit || group.id == null) return;
    try {
      final lookup = await repo.memberLookup(group.id!);
      final selected = <int>{
        for (final e in lookup.employees)
          if (e.currentGroupId == group.id) e.id,
      };
      final overrides = <int, int>{
        for (final e in lookup.employees)
          if (e.currentGroupId != null) e.id: e.currentGroupId!,
      };
      int? divisionId;
      int? departmentId;
      int? rightDepartmentId;
      var employeeFilter = '';
      var effective = DateTime.now();
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, set) {
            final dialogWidth = (MediaQuery.sizeOf(context).width - 48).clamp(360.0, 1100.0);
            final dialogHeight = (MediaQuery.sizeOf(context).height - 190).clamp(360.0, 620.0);
            final scoped = lookup.employees
                .where((e) =>
                    (divisionId == null || e.divisionId == divisionId) &&
                    (departmentId == null || e.departmentId == departmentId))
                .toList();
            final departmentCounts = <int, int>{};
            final departmentNames = <int, String>{};
            for (final e in scoped) {
              if (e.departmentId != null) {
                departmentCounts[e.departmentId!] = (departmentCounts[e.departmentId!] ?? 0) + 1;
                departmentNames[e.departmentId!] = e.departmentName;
              }
            }
            final visible = scoped
                .where((e) =>
                    (rightDepartmentId == null || e.departmentId == rightDepartmentId) &&
                    (employeeFilter.isEmpty || e.name.toLowerCase().contains(employeeFilter) || e.nick.toLowerCase().contains(employeeFilter)))
                .toList();
            void setAll() => set(() {
                  final clear = visible.every((e) => selected.contains(e.id));
                  for (final e in visible) {
                    if (clear) { selected.remove(e.id); } else { selected.add(e.id); overrides.putIfAbsent(e.id, () => group.id!); }
                  }
                });
            return AlertDialog(
              title: Column(mainAxisSize: MainAxisSize.min, children: [Row(children: [
                const Icon(Icons.group_add_outlined),
                const SizedBox(width: 8),
                Expanded(child: Text('กำหนดสมาชิก: ${group.name}')),
              ]), const SizedBox(height: 12), const Divider(height: 1)]),
              content: SizedBox(
                width: dialogWidth,
                height: dialogHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: dialogWidth < 760 ? dialogWidth : 290,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text('เลือกสังกัด', style: TextStyle(fontWeight: FontWeight.bold)),
                              const SizedBox(height: 12),
                              DropdownButtonFormField<int?>(
                                value: divisionId,
                                decoration: InputDecoration(labelText: 'ฝ่าย', labelStyle: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 16), floatingLabelStyle: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 16), border: OutlineInputBorder(borderRadius: BorderRadius.circular(4))),
                                items: [
                                  const DropdownMenuItem<int?>(value: null, child: Text('ทุกฝ่าย')),
                                  ...lookup.divisions.map((x) => DropdownMenuItem<int?>(value: x.key, child: Text(x.value))),
                                ],
                                onChanged: (v) => set(() { divisionId = v; rightDepartmentId = null; }),
                              ),
                              const SizedBox(height: 12),
                              DropdownButtonFormField<int?>(
                                value: departmentId,
                                decoration: InputDecoration(labelText: 'แผนกตามผังองค์กร', labelStyle: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 16), floatingLabelStyle: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 16), border: OutlineInputBorder(borderRadius: BorderRadius.circular(4))),
                                items: [
                                  const DropdownMenuItem<int?>(value: null, child: Text('ทุกแผนก')),
                                  ...lookup.departments.map((x) => DropdownMenuItem<int?>(value: x.key, child: Text(x.value))),
                                ],
                                onChanged: (v) => set(() { departmentId = v; rightDepartmentId = null; }),
                              ),
                              const SizedBox(height: 20),
                              OutlinedButton.icon(onPressed: visible.isEmpty ? null : setAll, icon: const Icon(Icons.select_all), label: const Text('ทุกคนในฝ่าย/แผนก')),
                              const SizedBox(height: 8),
                              Text('เลือกแล้ว ${selected.length} คน', style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                              const Spacer(),
                              Text('เริ่มใช้', style: Theme.of(context).textTheme.labelLarge),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final d = await showDatePicker(context: context, initialDate: effective, firstDate: DateTime.now(), lastDate: DateTime(2100));
                                  if (d != null) set(() => effective = d);
                                },
                                icon: const Icon(Icons.calendar_today_outlined),
                                label: Text('${effective.day.toString().padLeft(2, '0')}/${effective.month.toString().padLeft(2, '0')}/${effective.year}'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Card(
                        child: Column(children: [
                          Padding(padding: const EdgeInsets.all(12), child: Row(children: [Text('พนักงานในสังกัด', style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold)), const Spacer(), Text('${visible.length} คน', style: TextStyle(color: Theme.of(context).colorScheme.primary))])),
                          Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), child: TextField(onChanged: (value) => set(() => employeeFilter = value.trim().toLowerCase()), decoration: InputDecoration(labelText: 'ค้นหาชื่อหรือชื่อเล่น', prefixIcon: const Icon(Icons.search), border: OutlineInputBorder(borderRadius: BorderRadius.circular(4)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(4)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(4))))),
                          if (departmentNames.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    ChoiceChip(
                                      label: Text('ทุกแผนก ${scoped.length}'),
                                      selected: rightDepartmentId == null,
                                      onSelected: (_) => set(() => rightDepartmentId = null),
                                    ),
                                    const SizedBox(width: 8),
                                    for (final entry in departmentNames.entries) ...[
                                      ChoiceChip(
                                        label: Text('${entry.value} ${departmentCounts[entry.key] ?? 0}'),
                                        selected: rightDepartmentId == entry.key,
                                        onSelected: (_) => set(() => rightDepartmentId = entry.key),
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          const Divider(height: 1),
                          Expanded(
                            child: ListView.separated(
                              separatorBuilder: (_, _) => const Divider(height: 1),
                              itemCount: visible.length,
                              itemBuilder: (_, i) {
                                final e = visible[i];
                                return Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  child: Row(children: [
                                    Checkbox(value: selected.contains(e.id), onChanged: (v) => set(() => v == true ? selected.add(e.id) : selected.remove(e.id))),
                                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(e.display, overflow: TextOverflow.ellipsis), Text('${e.divisionName} / ${e.departmentName}', overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall)])),
                                    const SizedBox(width: 8),
                                    SizedBox(width: 132, child: OutlinedButton(
                                      onPressed: () {
                                        var groupFilter = '';
                                        showDialog<void>(context: context, builder: (c) => StatefulBuilder(builder: (c, setGroup) {
                                          final groups = lookup.groups.where((g) => g.value.toLowerCase().contains(groupFilter)).toList();
                                          return AlertDialog(
                                            title: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [Text('กำหนดกลุ่มตาราง', style: Theme.of(c).textTheme.titleLarge?.copyWith(color: Theme.of(c).colorScheme.primary, fontWeight: FontWeight.bold)), const SizedBox(height: 12), const Divider(height: 1)]),
                                            content: SizedBox(width: 440, height: 360, child: Column(children: [TextField(onChanged: (value) => setGroup(() => groupFilter = value.trim().toLowerCase()), decoration: InputDecoration(labelText: 'ค้นหาชื่อกลุ่ม', prefixIcon: const Icon(Icons.search), border: OutlineInputBorder(borderRadius: BorderRadius.circular(4)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(4)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(4)))), const SizedBox(height: 12), Expanded(child: ListView.separated(itemCount: groups.length, separatorBuilder: (_, _) => const Divider(height: 1), itemBuilder: (_, index) { final g = groups[index]; return ListTile(title: Text(g.value), onTap: () { overrides[e.id] = g.key; Navigator.pop(c); set(() {}); }); }))])),
                                            actions: [const SizedBox(width: double.infinity, child: Divider(height: 1)), TextButton(onPressed: () => Navigator.pop(c), child: const Text('ปิด'))],
                                          );
                                        }));
                                      },
                                      child: Text(overrides[e.id] == group.id ? 'กำหนด' : 'กลุ่มอื่น', overflow: TextOverflow.ellipsis),
                                    )),
                                  ]),
                                );
                              },
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                const SizedBox(width: double.infinity, child: Divider(height: 1)),
                TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('ยกเลิก')),
                FilledButton.icon(onPressed: () => Navigator.pop(dialogContext, true), icon: const Icon(Icons.save_outlined), label: const Text('บันทึก')),
              ],
            );
          },
        ),
      );
      if (saved != true) return;
      await repo.saveMembers(group.id!, effective, {for (final id in selected) id: overrides[id] ?? group.id!});
      await load(page: data.page); notice('กำหนดสมาชิกสำเร็จ', false);
    } catch (e) { notice(timeErrorText(e), true); }
  }

  Widget _table() => LaooWorkspaceDataTable(
    tokens: timeUiTokens.workspace,
    headingRowColor: WidgetStatePropertyAll(
      timeUiTokens.primaryColor.withValues(alpha: .10),
    ),
    columns: const [
      LaooWorkspaceTableColumns.id,
      DataColumn(label: Text('จัดการ'), columnWidth: FixedColumnWidth(184)),
      DataColumn(label: Text('ชื่อกลุ่ม'), columnWidth: FlexColumnWidth()),
      DataColumn(label: Text('สมาชิก')),
      DataColumn(label: Text('สถานะ')),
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
                    IconButton(visualDensity: VisualDensity.compact, constraints: const BoxConstraints(minWidth: 36, minHeight: 40), padding: EdgeInsets.zero, tooltip:'กำหนดสมาชิก',onPressed:()=>assignMembers(data.items[index]),icon:const Icon(Icons.group_add_outlined)),
                  if (canEdit)
                    IconButton(
                      visualDensity: VisualDensity.compact, constraints: const BoxConstraints(minWidth: 36, minHeight: 40), padding: EdgeInsets.zero,
                      tooltip: 'แก้ไข',
                      onPressed: () => edit(data.items[index]),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  if (canDelete)
                    IconButton(
                      visualDensity: VisualDensity.compact, constraints: const BoxConstraints(minWidth: 36, minHeight: 40), padding: EdgeInsets.zero,
                      tooltip: 'ลบ',
                      onPressed: () => remove(data.items[index]),
                      icon: Icon(
                        Icons.delete_outline,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
            DataCell(Text(data.items[index].name)),
            DataCell(Text('${data.items[index].members}')),
            DataCell(Text(data.items[index].active ? 'ใช้งาน' : 'ไม่ใช้งาน')),
          ],
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final caption = actions?.caption ?? 'กลุ่มตารางทำงาน';
    final pages = data.total == 0 ? 1 : (data.total / data.pageSize).ceil();
    return buildTimeWorkspaceShell(
      pageTitle: caption,
      activeMenu: TimeMenuCodes.scheduleGroups,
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
                    menuCode: TimeMenuCodes.scheduleGroups,
                    caption: caption,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        LaooListCardToggle(
                          tokens: timeUiTokens.workspace,
                          cards: cards,
                          onChanged: (value) => setState(() => cards = value),
                        ),
                        if (canCreate) ...[
                          SizedBox(width: timeUiTokens.itemSpacing),
                          SizedBox(
                            height: 48,
                            child: FilledButton.icon(
                              onPressed: () => edit(),
                              icon: const Icon(Icons.add),
                              label: const Text('เพิ่ม'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: timeUiTokens.cardPadding,
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        children: [
                          SizedBox(
                            width: 300,
                            child: TextField(
                              controller: search,
                              onSubmitted: (_) => load(),
                              decoration: const InputDecoration(
                                labelText: 'ค้นหาชื่อกลุ่ม',
                                prefixIcon: Icon(Icons.search),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 180,
                            child: DropdownButtonFormField<bool?>(
                              initialValue: active,
                              decoration: const InputDecoration(
                                labelText: 'สถานะ',
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: true,
                                  child: Text('ใช้งาน'),
                                ),
                                DropdownMenuItem(
                                  value: false,
                                  child: Text('ไม่ใช้งาน'),
                                ),
                                DropdownMenuItem(
                                  value: null,
                                  child: Text('ทั้งหมด'),
                                ),
                              ],
                              onChanged: (v) => setState(() => active = v),
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: loading ? null : () => load(),
                            icon: const Icon(Icons.search),
                            label: const Text('ค้นหา'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: timeUiTokens.itemSpacing),
                  Expanded(
                    child: Card(
                      margin: EdgeInsets.zero,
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
                                  title: Text(x.name),
                                  subtitle: Text(
                                    'สมาชิกปัจจุบัน ${x.members} คน · ${x.active ? 'ใช้งาน' : 'ไม่ใช้งาน'}',
                                  ),
                                  trailing: canEdit || canDelete
                                      ? Wrap(
                                          children: [
                                            if (canEdit) IconButton(tooltip:'กำหนดสมาชิก',onPressed:()=>assignMembers(x),icon:const Icon(Icons.group_add_outlined)),
                                            if (canEdit)
                                              IconButton(
                                                tooltip: 'แก้ไข',
                                                onPressed: () => edit(x),
                                                icon: const Icon(
                                                  Icons.edit_outlined,
                                                ),
                                              ),
                                            if (canDelete)
                                              IconButton(
                                                tooltip: 'ลบ',
                                                onPressed: () => remove(x),
                                                icon: Icon(
                                                  Icons.delete_outline,
                                                  color: Theme.of(
                                                    context,
                                                  ).colorScheme.error,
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
                    pageCount: pages,
                    pageSize: data.pageSize,
                    total: data.total,
                    onPrevious: data.page > 1
                        ? () => load(page: data.page - 1)
                        : null,
                    onNext: data.page < pages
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
