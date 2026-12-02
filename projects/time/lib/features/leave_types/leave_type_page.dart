import 'package:flutter/material.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';
import 'leave_type_repository.dart';

class LeaveTypePage extends StatefulWidget {
  const LeaveTypePage({super.key});
  @override
  State<LeaveTypePage> createState() => _LeaveTypePageState();
}

class _LeaveTypePageState extends State<LeaveTypePage> {
  final search = TextEditingController();
  late final dynamic api;
  late final LeaveTypeRepository repo;
  Map<String, dynamic>? actions;
  List<Map<String, dynamic>> items = [];
  int total = 0, page = 1;
  bool? active = true;
  bool loading = true, error = false, cards = false;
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
    repo = LeaveTypeRepository(api);
    initialize();
  }

  @override
  void dispose() {
    search.dispose();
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
      await load();
    } catch (e) {
      notice(timeErrorText(e), true);
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> load({int target = 1}) async {
    setState(() => loading = true);
    try {
      final value = await repo.list(
        search: search.text,
        active: active,
        page: target,
        pageSize: timePageSize,
      );
      if (!mounted) return;
      setState(() {
        page = (value['page'] as num?)?.toInt() ?? target;
        total = (value['total'] as num?)?.toInt() ?? 0;
        items = (value['items'] as List? ?? [])
            .map((x) => Map<String, dynamic>.from(x as Map))
            .toList();
      });
    } catch (e) {
      notice(timeErrorText(e), true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void notice(String value, bool isError) {
    if (!mounted) return;
    setState(() {
      message = value;
      error = isError;
    });
  }

  Future<void> edit([Map<String, dynamic>? item]) async {
    if (item == null ? !canCreate : !canEdit) return;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => LeaveTypeDialog(
        caption: actions?['caption'] as String? ?? '',
        item: item,
      ),
    );
    if (result == null) return;
    try {
      await repo.save(result);
      await load(target: page);
      notice('บันทึกข้อมูลสำเร็จ', false);
    } catch (e) {
      notice(timeErrorText(e), true);
    }
  }

  Future<void> remove(Map<String, dynamic> item) async {
    if (!canDelete) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => TimeDeleteDialog(itemLabel: '${item['leaveTypeName']}'),
    );
    if (ok != true || !mounted) return;
    try {
      await repo.delete(item['id'] as int, item['rowVersion'] as String);
      await load(target: items.length == 1 && page > 1 ? page - 1 : page);
      notice('ลบข้อมูลสำเร็จ', false);
    } catch (e) {
      notice(timeErrorText(e), true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final caption = actions?['caption'] as String? ?? '';
    final pages = total == 0 ? 1 : (total / timePageSize).ceil();
    return buildTimeWorkspaceShell(
      pageTitle: caption,
      activeMenu: TimeMenuCodes.leaveTypes,
      child: Stack(
        children: [
          LaooListWorkspace(
            tokens: timeUiTokens.workspace,
            caption: TimeCaptionCard(
              api: api,
              menuCode: TimeMenuCodes.leaveTypes,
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
              spacing: timeUiTokens.itemSpacing,
              runSpacing: timeUiTokens.itemSpacing,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                SizedBox(
                  width: 300,
                  child: TextField(
                    controller: search,
                    onSubmitted: (_) => load(),
                    decoration: const InputDecoration(
                      labelText: 'ค้นหา',
                      prefixIcon: Icon(Icons.search),
                    ),
                  ),
                ),
                SizedBox(
                  width: 180,
                  child: DropdownButtonFormField<bool?>(
                    initialValue: active,
                    style: timeUiTokens.inputStyle,
                    decoration: const InputDecoration(labelText: 'สถานะ'),
                    items: const [
                      DropdownMenuItem(value: true, child: Text('ใช้งาน')),
                      DropdownMenuItem(value: false, child: Text('ไม่ใช้งาน')),
                      DropdownMenuItem(value: null, child: Text('ทั้งหมด')),
                    ],
                    onChanged: (value) {
                      setState(() => active = value);
                      load();
                    },
                  ),
                ),
                FilledButton.icon(
                  onPressed: loading ? null : () => load(),
                  icon: const Icon(Icons.search),
                  label: const Text('ค้นหา'),
                ),
                OutlinedButton(
                  onPressed: () {
                    search.clear();
                    setState(() => active = true);
                    load();
                  },
                  child: const Text('ล้าง Filter'),
                ),
              ],
            ),
            table: loading
                ? const Center(child: CircularProgressIndicator())
                : cards
                ? _buildCards()
                : Padding(
                    padding: timeUiTokens.cardPadding,
                    child: LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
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
                            dividerThickness: 0.6,
                            headingRowColor: WidgetStatePropertyAll(
                              timeUiTokens.primaryColor.withValues(alpha: 0.10),
                            ),
                            border: TableBorder(
                              horizontalInside: BorderSide(
                                color: timeUiTokens.borderColor,
                              ),
                              bottom: BorderSide(color: timeUiTokens.borderColor),
                            ),
                            columns: const [
                              LaooWorkspaceTableColumns.id,
                              DataColumn(label: Text('จัดการ')),
                              DataColumn(label: Text('ประเภทการลา')),
                              DataColumn(label: Text('หน่วย')),
                              DataColumn(label: Text('ได้รับค่าจ้าง')),
                              DataColumn(label: Text('สถานะ')),
                            ],
                            rows: items.asMap().entries.map((entry) {
                              final x = entry.value;
                              return DataRow(
                                cells: [
                                  DataCell(
                                    Text(
                                      '${(page - 1) * timePageSize + entry.key + 1}',
                                    ),
                                  ),
                                  DataCell(
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (canEdit)
                                          IconButton(
                                            onPressed: () => edit(x),
                                            icon: const Icon(Icons.edit_outlined),
                                          ),
                                        if (canDelete)
                                          IconButton(
                                            onPressed: () => remove(x),
                                            icon: Icon(
                                              Icons.delete_outline,
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.error,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  DataCell(Text('${x['leaveTypeName']}')),
                                  DataCell(
                                    Text(x['unitCode'] == 'DAY' ? 'วัน' : 'นาที'),
                                  ),
                                  DataCell(
                                    Text(x['isPaid'] == true ? 'ใช่' : 'ไม่ใช่'),
                                  ),
                                  DataCell(
                                    Text(
                                      x['isActive'] == true
                                          ? 'ใช้งาน'
                                          : 'ไม่ใช้งาน',
                                    ),
                                  ),
                                ],
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    ),
                  ),
            pagination: TimePaginationCard(
              tokens: timeUiTokens.workspace,
              page: page,
              pageCount: pages,
              pageSize: timePageSize,
              total: total,
              onPrevious: page > 1 ? () => load(target: page - 1) : null,
              onNext: page < pages ? () => load(target: page + 1) : null,
            ),
          ),
          if (message != null)
            Positioned(
              right: 16,
              top: 16,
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

  Widget _buildCards() => ListView.separated(
    padding: timeUiTokens.cardPadding,
    itemCount: items.length,
    separatorBuilder: (_, _) => SizedBox(height: timeUiTokens.itemSpacing),
    itemBuilder: (context, index) {
      final item = items[index];
      return Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: timeUiTokens.primaryColor.withValues(alpha: .1),
            foregroundColor: timeUiTokens.primaryColor,
            child: Text('${(page - 1) * timePageSize + index + 1}'),
          ),
          title: Text('${item['leaveTypeName']}'),
          subtitle: Text(
            '${item['unitCode'] == 'DAY' ? 'วัน' : 'นาที'} · '
            '${item['isPaid'] == true ? 'ได้รับค่าจ้าง' : 'ไม่ได้รับค่าจ้าง'} · '
            '${item['isActive'] == true ? 'ใช้งาน' : 'ไม่ใช้งาน'}',
          ),
          trailing: canEdit || canDelete
              ? Wrap(
                  children: [
                    if (canEdit)
                      IconButton(
                        tooltip: 'แก้ไข',
                        onPressed: () => edit(item),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    if (canDelete)
                      IconButton(
                        tooltip: 'ลบ',
                        onPressed: () => remove(item),
                        icon: Icon(
                          Icons.delete_outline,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                )
              : null,
        ),
      );
    },
  );
}

class LeaveTypeDialog extends StatefulWidget {
  const LeaveTypeDialog({required this.caption, this.item, super.key});
  final String caption;
  final Map<String, dynamic>? item;
  @override
  State<LeaveTypeDialog> createState() => _LeaveTypeDialogState();
}

class _LeaveTypeDialogState extends State<LeaveTypeDialog> {
  final key = GlobalKey<FormState>();
  late final TextEditingController name;
  late String unit;
  late bool paid, remark, evidence, active;
  @override
  void initState() {
    super.initState();
    name = TextEditingController(
      text: widget.item?['leaveTypeName'] as String?,
    );
    unit = widget.item?['unitCode'] as String? ?? 'DAY';
    paid = widget.item?['isPaid'] as bool? ?? true;
    remark = widget.item?['requireRemark'] as bool? ?? false;
    evidence = widget.item?['requireEvidence'] as bool? ?? false;
    active = widget.item?['isActive'] as bool? ?? true;
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TimeActionDialog(
    icon: Icons.event_note_outlined,
    title: '${widget.caption} > ${widget.item == null ? 'เพิ่ม' : 'แก้ไข'}',
    content: Form(
      key: key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Text('สถานะ'),
              const SizedBox(width: 8),
              Switch(
                value: active,
                onChanged: (v) => setState(() => active = v),
              ),
            ],
          ),
          SizedBox(height: timeUiTokens.popupFieldSpacing),
          TextFormField(
            controller: name,
            style: timeUiTokens.inputStyle,
            decoration: const InputDecoration(labelText: 'ชื่อประเภทลา *'),
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'กรุณาระบุข้อมูล' : null,
          ),
          SizedBox(height: timeUiTokens.popupFieldSpacing),
          DropdownButtonFormField<String>(
            initialValue: unit,
            style: timeUiTokens.inputStyle,
            decoration: const InputDecoration(labelText: 'หน่วยสิทธิ์ลา'),
            items: const [
              DropdownMenuItem(value: 'DAY', child: Text('วัน')),
              DropdownMenuItem(value: 'MINUTE', child: Text('นาที')),
            ],
            onChanged: (v) => setState(() => unit = v ?? 'DAY'),
          ),
          SizedBox(height: timeUiTokens.popupFieldSpacing),
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 16,
              children: [
                _option('ได้รับค่าจ้าง', paid, (v) => setState(() => paid = v)),
                _option(
                  'บังคับระบุหมายเหตุ',
                  remark,
                  (v) => setState(() => remark = v),
                ),
                _option(
                  'บังคับแนบหลักฐาน',
                  evidence,
                  (v) => setState(() => evidence = v),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    actions: [
      OutlinedButton(
        style: OutlinedButton.styleFrom(fixedSize: const Size(124, 48)),
        onPressed: () => Navigator.pop(context),
        child: const Text('ยกเลิก'),
      ),
      FilledButton.icon(
        style: FilledButton.styleFrom(fixedSize: const Size(124, 48)),
        onPressed: () {
          if (key.currentState?.validate() != true) return;
          Navigator.pop(context, {
            'id': widget.item?['id'],
            'leaveTypeCode': widget.item?['leaveTypeCode'],
            'leaveTypeName': name.text.trim(),
            'unitCode': unit,
            'isPaid': paid,
            'requireRemark': remark,
            'requireEvidence': evidence,
            'isActive': active,
            'rowVersion': widget.item?['rowVersion'],
          });
        },
        icon: const Icon(Icons.save_outlined),
        label: const Text('บันทึก'),
      ),
    ],
  );

  Widget _option(String label, bool value, ValueChanged<bool> onChanged) =>
      InkWell(
        onTap: () => onChanged(!value),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Checkbox(value: value, onChanged: (v) => onChanged(v ?? false)),
            Text(label),
          ],
        ),
      );
}
