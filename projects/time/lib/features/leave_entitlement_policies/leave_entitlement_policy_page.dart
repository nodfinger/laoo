import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';
import '../leave_types/leave_type_page.dart';
import '../leave_types/leave_type_repository.dart';
import 'leave_entitlement_policy_repository.dart';

class LeaveEntitlementPolicyPage extends StatefulWidget {
  const LeaveEntitlementPolicyPage({super.key});
  @override
  State<LeaveEntitlementPolicyPage> createState() =>
      _LeaveEntitlementPolicyPageState();
}

class _LeaveEntitlementPolicyPageState
    extends State<LeaveEntitlementPolicyPage> {
  late final dynamic api;
  late final LeaveEntitlementPolicyRepository repo;
  Map<String, dynamic>? actions;
  List<Map<String, dynamic>> types = [], items = [];
  int? selectedType;
  bool? active = true;
  int total = 0, page = 1;
  bool loading = true, error = false, cards = false;
  String? message;
  @override
  void initState() {
    super.initState();
    api = createTimeApiClient();
    repo = LeaveEntitlementPolicyRepository(api);
    initialize();
  }

  @override
  void dispose() {
    disposeTimeApiClient(api);
    super.dispose();
  }

  Future<void> initialize() async {
    try {
      actions = await repo.actions();
      types = await repo.leaveTypes();
      await load();
    } catch (e) {
      notice(timeErrorText(e), true);
    }
  }

  Future<void> load({int target = 1}) async {
    setState(() => loading = true);
    try {
      final v = await repo.list(
        leaveTypeId: selectedType,
        active: active,
        page: target,
        pageSize: timePageSize,
      );
      if (!mounted) return;
      setState(() {
        page = (v['page'] as num?)?.toInt() ?? target;
        total = (v['total'] as num?)?.toInt() ?? 0;
        items = (v['items'] as List? ?? [])
            .map((x) => Map<String, dynamic>.from(x as Map))
            .toList();
      });
    } catch (e) {
      notice(timeErrorText(e), true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void notice(String x, bool e) => setState(() {
    message = x;
    error = e;
  });
  Future<void> edit([Map<String, dynamic>? item]) async {
    if (actions?['screenType'] != 1 ||
        actions?[item == null ? 'create' : 'edit'] != true) {
      return;
    }
    final value = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PolicyDialog(
        caption: actions?['caption'] as String? ?? '',
        types: types,
        item: item,
        api: api,
        reloadTypes: repo.leaveTypes,
      ),
    );
    try {
      types = await repo.leaveTypes();
      if (value == null) {
        if (mounted) setState(() {});
        return;
      }
      await repo.save(value);
      await load(target: page);
      notice('บันทึกเกณฑ์สิทธิ์สำเร็จ', false);
    } catch (e) {
      notice(timeErrorText(e), true);
    }
  }

  Future<void> remove(Map<String, dynamic> item) async {
    if (actions?['screenType'] != 1 || actions?['delete'] != true) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => TimeDeleteDialog(
        itemLabel: "${item['leaveTypeName']} — ${item['policyName']}",
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await repo.delete(item);
      await load(target: page > 1 && items.length == 1 ? page - 1 : page);
      notice('ลบเกณฑ์สิทธิ์ลาสำเร็จ', false);
    } catch (e) {
      notice(timeErrorText(e), true);
    }
  }

  Future<void> adjustEmployee() async {
    if (actions?['screenType'] != 1 || actions?['edit'] != true) return;
    List<Map<String, dynamic>> employees;
    try {
      final result = await api.get('/api/time/leave-balances/adjustment-employees') as List;
      employees = result.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (e) {
      notice(timeErrorText(e), true);
      return;
    }
    if (!mounted) return;
    if (employees.isEmpty || types.isEmpty) {
      notice('ไม่พบพนักงานหรือประเภทลาที่สามารถปรับสิทธิ์', true);
      return;
    }
    int employeeId = employees.first['id'] as int;
    int leaveTypeId = types.first['id'] as int;
    String amount = '', reason = '', problem = '';
    bool saving = false;
    final random = Random.secure();
    String newCorrelation() {
      final bytes = List<int>.generate(16, (_) => random.nextInt(256));
      bytes[6] = (bytes[6] & 15) | 64;
      bytes[8] = (bytes[8] & 63) | 128;
      final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      return '${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
    }
    var correlation = newCorrelation();
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, update) => TimeActionDialog(
          icon: Icons.person_outline,
          title: 'ปรับสิทธิ์การลารายบุคคล',
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(height: timeUiTokens.popupFieldSpacing),
            DropdownButtonFormField<int>(
              initialValue: employeeId, isExpanded: true,
              decoration: const InputDecoration(labelText: 'พนักงาน'),
              items: [for (final e in employees) DropdownMenuItem(value: e['id'] as int, child: Text("${e['code']} - ${e['name']}"))],
              onChanged: saving ? null : (value) => update(() { employeeId = value!; correlation = newCorrelation(); }),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: leaveTypeId, isExpanded: true,
              decoration: const InputDecoration(labelText: 'ประเภทการลา'),
              items: [for (final t in types) DropdownMenuItem(value: t['id'] as int, child: Text('${t['name']}'))],
              onChanged: saving ? null : (value) => update(() { leaveTypeId = value!; correlation = newCorrelation(); }),
            ),
            const SizedBox(height: 12),
            TextField(
              enabled: !saving,
              decoration: const InputDecoration(labelText: 'จำนวนปรับเพิ่มหรือลด', helperText: 'ใช้เครื่องหมายลบเมื่อลดสิทธิ์'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              onChanged: (value) { amount = value; correlation = newCorrelation(); },
            ),
            const SizedBox(height: 12),
            TextField(enabled: !saving, maxLength: 1000,
              decoration: const InputDecoration(labelText: 'เหตุผล'),
              onChanged: (value) { reason = value; correlation = newCorrelation(); }),
            if (problem.isNotEmpty) Text(problem, style: TextStyle(color: Theme.of(dialogContext).colorScheme.error)),
          ]),
          actions: [
            OutlinedButton(onPressed: saving ? null : () => Navigator.pop(dialogContext, false), child: const Text('ยกเลิก')),
            FilledButton(onPressed: saving ? null : () async {
              final number = num.tryParse(amount);
              if (number == null || number == 0 || reason.trim().isEmpty) {
                update(() => problem = 'กรุณาระบุจำนวนและเหตุผล');
                return;
              }
              update(() { saving = true; problem = ''; });
              try {
                await api.post('/api/time/leave-balances/adjustment', body: {
                  'employeeId': employeeId, 'leaveTypeId': leaveTypeId,
                  'quantity': number, 'reason': reason.trim(), 'correlationId': correlation,
                });
                if (dialogContext.mounted) Navigator.pop(dialogContext, true);
              } catch (e) {
                if (dialogContext.mounted) update(() { saving = false; problem = timeErrorText(e); });
              }
            }, child: Text(saving ? 'กำลังบันทึก...' : 'บันทึก')),
          ],
        ),
      ),
    );
    if (saved == true && mounted) notice('ปรับสิทธิ์รายบุคคลสำเร็จ', false);
  }

  @override
  Widget build(BuildContext context) {
    final caption = actions?['caption'] as String? ?? '';
    final pages = total == 0 ? 1 : (total / timePageSize).ceil();
    final showActions =
        actions?['screenType'] == 1 &&
        (actions?['edit'] == true || actions?['delete'] == true);
    return buildTimeWorkspaceShell(
      pageTitle: caption,
      activeMenu: TimeMenuCodes.leaveEntitlementPolicies,
      child: Stack(
        children: [
          LaooListWorkspace(
            tokens: timeUiTokens.workspace,
            caption: TimeCaptionCard(
              api: api,
              menuCode: TimeMenuCodes.leaveEntitlementPolicies,
              caption: caption,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (actions?['screenType'] == 1 && actions?['edit'] == true) ...[
                    OutlinedButton.icon(onPressed: adjustEmployee, icon: const Icon(Icons.person_outline), label: const Text('ปรับสิทธิ์รายบุคคล')),
                    SizedBox(width: timeUiTokens.itemSpacing),
                  ],
                  LaooListCardToggle(
                    tokens: timeUiTokens.workspace,
                    cards: cards,
                    onChanged: (value) => setState(() => cards = value),
                  ),
                  if (actions?['screenType'] == 1 &&
                      actions?['create'] == true) ...[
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
                  width: 280,
                  child: DropdownButtonFormField<int?>(
                    initialValue: selectedType,
                    isExpanded: true,
                    style: timeUiTokens.inputStyle,
                    decoration: const InputDecoration(labelText: 'ประเภทการลา'),
                    items: [
                      const DropdownMenuItem(
                        value: null,
                        child: Text('ทั้งหมด'),
                      ),
                      ...types.map(
                        (x) => DropdownMenuItem(
                          value: x['id'] as int,
                          child: Text(
                            '${x['name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                    onChanged: (v) => setState(() => selectedType = v),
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
                    onChanged: (v) => setState(() => active = v),
                  ),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    fixedSize: const Size.fromHeight(48),
                  ),
                  onPressed: loading ? null : () => load(),
                  icon: const Icon(Icons.search),
                  label: const Text('ค้นหา'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    fixedSize: const Size.fromHeight(48),
                  ),
                  onPressed: () {
                    setState(() {
                      selectedType = null;
                      active = true;
                    });
                    load();
                  },
                  icon: const Icon(Icons.filter_alt_off_outlined),
                  label: const Text('ล้าง Filter'),
                ),
              ],
            ),
            table: loading
                ? const Center(child: CircularProgressIndicator())
                : items.isEmpty
                ? const Center(child: Text('ไม่พบข้อมูล'))
                : Padding(
                    padding: timeUiTokens.cardPadding,
                    child: LayoutBuilder(
                      builder: (context, c) =>
                          cards ||
                              c.maxWidth <
                                  timeUiTokens.workspace.compactBreakpoint
                          ? ListView.builder(
                              itemCount: items.length,
                              itemBuilder: (context, index) =>
                                  _mobileCard(items[index], index),
                            )
                          : SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(minWidth: c.maxWidth),
                                child: DataTable(
                                  dataRowMinHeight: 52,
                                  dataRowMaxHeight: double.infinity,
                                  headingTextStyle: timeUiTokens.tableStyle
                                      .copyWith(
                                        color: timeUiTokens.primaryColor,
                                        fontWeight: FontWeight.w700,
                                      ),
                                  dataTextStyle: timeUiTokens.tableStyle,
                                  dividerThickness: 0.6,
                                  headingRowColor: WidgetStatePropertyAll(
                                    timeUiTokens.primaryColor.withValues(
                                      alpha: 0.10,
                                    ),
                                  ),
                                  border: TableBorder(
                                    horizontalInside: BorderSide(
                                      color: timeUiTokens.borderColor,
                                    ),
                                    bottom: BorderSide(
                                      color: timeUiTokens.borderColor,
                                    ),
                                  ),
                                  columns: [
                                    LaooWorkspaceTableColumns.id,
                                    if (showActions)
                                      const DataColumn(label: Text('จัดการ')),
                                    const DataColumn(label: Text('ประเภทการลา')),
                                    const DataColumn(label: Text('เกณฑ์')),
                                    const DataColumn(label: Text('สิทธิ์')),
                                    const DataColumn(label: Text('เริ่มใช้')),
                                    const DataColumn(label: Text('สิ้นสุด')),
                                    const DataColumn(label: Text('สถานะ')),
                                  ],
                                  rows: items.asMap().entries.map((e) {
                                    final x = e.value;
                                    return DataRow(
                                      cells: [
                                        DataCell(
                                          Text(
                                            '${(page - 1) * timePageSize + e.key + 1}',
                                          ),
                                        ),
                                        if (showActions)
                                          DataCell(
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (actions?['screenType'] == 1 &&
                                                    actions?['edit'] == true)
                                                  IconButton(
                                                    tooltip: 'สร้าง Version ใหม่',
                                                    onPressed: () => edit(x),
                                                    icon: const Icon(
                                                      Icons.edit_outlined,
                                                    ),
                                                  ),
                                                if (actions?['screenType'] == 1 &&
                                                    actions?['delete'] == true)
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
                                            ),
                                          ),
                                        DataCell(Text('${x['leaveTypeName']}')),
                                        DataCell(Text('${x['policyName']}')),
                                        DataCell(
                                          Text(
                                            _quantityLabel(x),
                                          ),
                                        ),
                                        DataCell(Text(_date(x['effectiveFrom']))),
                                        DataCell(
                                          Text(
                                            x['effectiveTo'] == null
                                                ? '-'
                                                : _date(x['effectiveTo']),
                                          ),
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

  String _date(dynamic v) {
    final date = DateTime.tryParse(v?.toString() ?? '');
    if (date == null) return '-';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  String _quantityLabel(Map<String, dynamic> item) {
    try {
      final json = item['eligibilityRuleJson'];
      if (json is String && (jsonDecode(json) as Map)['serviceTiers'] is List) {
        final tiers = List<Map>.from((jsonDecode(json) as Map)['serviceTiers'] as List)
          ..sort((a, b) => (a['months'] as num).compareTo(b['months'] as num));
        String age(int months) => '${months ~/ 12} ปี ${months % 12} เดือน';
        return [
          for (var i = 0; i < tiers.length; i++)
            '${age((tiers[i]['months'] as num).toInt())}'
            '${i + 1 < tiers.length ? ' ถึงก่อน ${age((tiers[i + 1]['months'] as num).toInt())}' : ' ขึ้นไป'}'
            ' · ${tiers[i]['quantity']} วัน/ปี',
        ].join('\n');
      }
    } catch (_) {}
    return "${item['entitlementQuantity']} ${item['unitCode'] == 'DAY' ? 'วัน' : 'นาที'}";
  }

  Widget _mobileCard(Map<String, dynamic> item, int index) {
    final theme = Theme.of(context);
    final canEdit = actions?['screenType'] == 1 && actions?['edit'] == true;
    final canDelete = actions?['screenType'] == 1 && actions?['delete'] == true;
    return Card(
      margin: EdgeInsets.only(bottom: timeUiTokens.workspace.sectionSpacing),
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(timeUiTokens.workspace.radius),
        side: BorderSide(color: timeUiTokens.borderColor),
      ),
      child: Padding(
        padding: timeUiTokens.workspace.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${(page - 1) * timePageSize + index + 1}. ${item['policyName']}',
              style: theme.textTheme.titleMedium,
            ),
            SizedBox(height: timeUiTokens.itemSpacing),
            Text('${item['leaveTypeName']}'),
            Text(
              _quantityLabel(item),
            ),
            Text(
              '${_date(item['effectiveFrom'])} - ${item['effectiveTo'] == null ? '-' : _date(item['effectiveTo'])}',
            ),
            Text(item['isActive'] == true ? 'ใช้งาน' : 'ไม่ใช้งาน'),
            if (canEdit || canDelete)
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  children: [
                    if (canEdit)
                      IconButton(
                        tooltip: 'สร้าง Version ใหม่',
                        onPressed: () => edit(item),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    if (canDelete)
                      IconButton(
                        tooltip: 'ลบ',
                        onPressed: () => remove(item),
                        icon: Icon(
                          Icons.delete_outline,
                          color: theme.colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PolicyDialog extends StatefulWidget {
  const _PolicyDialog({required this.caption, required this.types, required this.api, required this.reloadTypes, this.item});
  final String caption;
  final List<Map<String, dynamic>> types;
  final dynamic api;
  final Future<List<Map<String, dynamic>>> Function() reloadTypes;
  final Map<String, dynamic>? item;
  @override
  State<_PolicyDialog> createState() => _PolicyDialogState();
}

class _PolicyDialogState extends State<_PolicyDialog> {
  final key = GlobalKey<FormState>();
  late int typeId;
  late List<Map<String, dynamic>> availableTypes;
  Map<String, dynamic>? typeActions;
  late final TextEditingController name, quantity, minimumServiceDays;
  final List<({TextEditingController years, TextEditingController months, TextEditingController quantity})> tiers = [];
  bool useTiers = false;
  late DateTime effectiveFrom;
  DateTime? effectiveTo;
  late bool active;
  @override
  void initState() {
    super.initState();
    availableTypes = List.of(widget.types);
    loadTypeActions();
    typeId = widget.item?['leaveTypeId'] as int? ??
        (widget.types.isEmpty ? 0 : widget.types.first['id'] as int);
    name = TextEditingController(text: widget.item?['policyName'] as String?);
    quantity = TextEditingController(
      text: '${widget.item?['entitlementQuantity'] ?? ''}',
    );
    var days = 0;
    try {
      final rules = widget.item?['eligibilityRuleJson'] as String?;
      if (rules != null) {
        final parsed = jsonDecode(rules) as Map;
        days = parsed['minimumServiceDays'] as int? ?? 0;
        final stored = parsed['serviceTiers'];
        if (stored is List) {
          useTiers = true;
          for (final tier in stored.whereType<Map>()) {
            final months = (tier['months'] as num).toInt();
            addTier(months ~/ 12, months % 12, '${tier['quantity']}');
          }
        }
      }
    } catch (_) {}
    minimumServiceDays = TextEditingController(text: '$days');
    if (tiers.isEmpty) addTier(0, 0, '');
    effectiveFrom =
        DateTime.tryParse('${widget.item?['effectiveFrom'] ?? ''}') ??
        DateTime.now();
    effectiveTo = widget.item?['effectiveTo'] == null
        ? null
        : DateTime.tryParse('${widget.item?['effectiveTo']}');
    active = widget.item?['isActive'] as bool? ?? true;
  }

  Future<void> loadTypeActions() async {
    try {
      final result = await LeaveTypeRepository(widget.api).actions();
      if (mounted) setState(() => typeActions = result);
    } catch (_) {
      if (mounted) setState(() => typeActions = null);
    }
  }

  @override
  void dispose() {
    name.dispose();
    quantity.dispose();
    minimumServiceDays.dispose();
    for (final tier in tiers) {
      tier.years.dispose();
      tier.months.dispose();
      tier.quantity.dispose();
    }
    super.dispose();
  }

  void addTier(int years, int months, String amount) {
    tiers.add((
      years: TextEditingController(text: '$years'),
      months: TextEditingController(text: '$months'),
      quantity: TextEditingController(text: amount),
    ));
  }

  Future<void> selectLeaveType() async {
    final selected = await showDialog<int>(
      context: context,
      builder: (_) => _LeaveTypeLookup(api: widget.api, actions: typeActions!),
    );
    try {
      final refreshed = await widget.reloadTypes();
      if (!mounted) return;
      setState(() {
        availableTypes = refreshed;
        if (selected != null && refreshed.any((type) => type['id'] == selected)) {
          typeId = selected;
        } else if (!refreshed.any((type) => type['id'] == typeId) && refreshed.isNotEmpty) {
          typeId = refreshed.first['id'] as int;
        }
      });
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(timeErrorText(error))));
    }
  }

  Future<void> pick(bool start) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: start ? effectiveFrom : (effectiveTo ?? effectiveFrom),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() {
        if (start) {
          effectiveFrom = picked;
        } else {
          effectiveTo = picked;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => TimeActionDialog(
    icon: Icons.rule_outlined,
    title:
        '${widget.caption} > ${widget.item == null ? 'เพิ่ม' : 'สร้าง Version ใหม่'}',
    content: Form(
      key: key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.item != null)
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'ระบบจะเก็บ Version เดิมไว้จนถึงวันก่อนวันที่เริ่มใช้ใหม่',
              ),
            ),
          SizedBox(height: timeUiTokens.itemSpacing),
          Row(
            children: [
              const Text('สถานะ'),
              const SizedBox(width: 8),
              Switch(
                value: active,
                activeTrackColor: timeUiTokens.primaryColor,
                activeThumbColor: Colors.white,
                onChanged: (v) => setState(() => active = v),
              ),
            ],
          ),
          SizedBox(height: timeUiTokens.itemSpacing),
          if (typeActions?['view'] == true)
            InkWell(
              onTap: selectLeaveType,
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'ประเภทการลา', suffixIcon: Icon(Icons.search)),
                child: Text(
                  availableTypes.where((type) => type['id'] == typeId).firstOrNull?['name']?.toString() ?? 'เลือกประเภทการลา',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
          else DropdownButtonFormField<int>(
            initialValue: availableTypes.any((type) => type['id'] == typeId) ? typeId : null,
            isExpanded: true,
            style: timeUiTokens.inputStyle,
            decoration: const InputDecoration(labelText: 'ประเภทการลา'),
            items: availableTypes
                .map(
                  (x) => DropdownMenuItem(
                    value: x['id'] as int,
                    child: Text(
                      '${x['name']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => typeId = v ?? typeId),
          ),
          SizedBox(height: timeUiTokens.popupFieldSpacing),
          TextFormField(
            controller: name,
            style: timeUiTokens.inputStyle,
            decoration: const InputDecoration(labelText: 'ชื่อเกณฑ์ *'),
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'กรุณาระบุข้อมูล' : null,
          ),
          SizedBox(height: timeUiTokens.itemSpacing),
          Row(
            children: [
              const Flexible(child: Text('กำหนดสิทธิ์ตามขั้นอายุงาน')),
              const SizedBox(width: 8),
              Switch(
                value: useTiers,
                activeTrackColor: timeUiTokens.primaryColor,
                activeThumbColor: Colors.white,
                onChanged: (value) => setState(() => useTiers = value),
              ),
            ],
          ),
          SizedBox(height: timeUiTokens.itemSpacing),
          if (!useTiers) TextFormField(
            controller: quantity,
            style: timeUiTokens.inputStyle,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'จำนวนสิทธิ์ *'),
            validator: (v) => num.tryParse(v ?? '') == null || num.parse(v!) < 0
                ? 'กรุณาระบุจำนวนที่ถูกต้อง'
                : null,
          ),
          if (!useTiers) SizedBox(height: timeUiTokens.popupFieldSpacing + 6),
          if (!useTiers) TextFormField(
            controller: minimumServiceDays,
            style: timeUiTokens.inputStyle,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'อายุงานขั้นต่ำ (วัน)',
              helperText: '0 = ใช้ได้ตั้งแต่เริ่มงาน',
            ),
            validator: (v) => int.tryParse(v ?? '') == null || int.parse(v!) < 0
                ? 'กรุณาระบุจำนวนวันตั้งแต่ 0 ขึ้นไป'
                : null,
          ),
          if (useTiers) ...[
            const Align(alignment: Alignment.centerLeft, child: Text('อายุงานขั้นต่ำและสิทธิ์ต่อปี')),
            for (var i = 0; i < tiers.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 22),
                child: Row(children: [
                  Expanded(child: TextFormField(
                    controller: tiers[i].years,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'ปี'),
                    validator: (value) => int.tryParse(value ?? '') == null || int.parse(value!) < 0 || int.parse(value) > 83 ? 'ไม่ถูกต้อง' : null,
                  )),
                  const SizedBox(width: 8),
                  Expanded(child: TextFormField(
                    controller: tiers[i].months,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'เดือน'),
                    validator: (value) => int.tryParse(value ?? '') == null || int.parse(value!) < 0 || int.parse(value) > 11 ? '0–11' : null,
                  )),
                  const SizedBox(width: 8),
                  Expanded(child: TextFormField(
                    controller: tiers[i].quantity,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'สิทธิ์ (วัน/ปี)'),
                    validator: (value) => num.tryParse(value ?? '') == null || num.parse(value!) < 0 ? 'ไม่ถูกต้อง' : null,
                  )),
                  IconButton(
                    tooltip: 'ลบขั้น',
                    onPressed: tiers.length == 1 ? null : () => setState(() {
                      final tier = tiers.removeAt(i);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        tier.years.dispose();
                        tier.months.dispose();
                        tier.quantity.dispose();
                      });
                    }),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ]),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => addTier(0, 0, '')),
                icon: const Icon(Icons.add),
                label: const Text('เพิ่มขั้นอายุงาน'),
              ),
            ),
          ],
          SizedBox(height: timeUiTokens.popupFieldSpacing),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => pick(true),
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text('เริ่มใช้ ${_format(effectiveFrom)}'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => pick(false),
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(
                    effectiveTo == null
                        ? 'สิ้นสุด (ไม่กำหนด)'
                        : _format(effectiveTo!),
                  ),
                ),
              ),
            ],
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
          if (!availableTypes.any((type) => type['id'] == typeId)) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('กรุณาเลือกประเภทการลาที่ใช้งาน')));
            return;
          }
          if (useTiers) {
            final selectedType = availableTypes.firstWhere((type) => type['id'] == typeId);
            if (selectedType['unitCode'] != 'DAY') {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ขั้นอายุงานรองรับประเภทลาที่มีหน่วยเป็นวัน')));
              return;
            }
            final offsets = tiers.map((tier) => int.parse(tier.years.text) * 12 + int.parse(tier.months.text)).toList();
            if (offsets.toSet().length != offsets.length) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('อายุงานขั้นต่ำซ้ำกัน')));
              return;
            }
          }
          Navigator.pop(context, {
            'id': widget.item?['id'],
            'leaveTypeId': typeId,
            'policyName': name.text.trim(),
            'entitlementQuantity': useTiers ? 0 : num.parse(quantity.text),
            'eligibilityRuleJson': useTiers ? jsonEncode({
              'serviceTiers': [
                for (final tier in tiers) {
                  'months': int.parse(tier.years.text) * 12 + int.parse(tier.months.text),
                  'quantity': num.parse(tier.quantity.text),
                },
              ],
            }) : int.parse(minimumServiceDays.text) == 0
                ? null
                : jsonEncode({
                    'minimumServiceDays': int.parse(minimumServiceDays.text),
                  }),
            'effectiveFrom': _iso(effectiveFrom),
            'effectiveTo': effectiveTo == null ? null : _iso(effectiveTo!),
            'isActive': active,
            'rowVersion': widget.item?['rowVersion'],
          });
        },
        icon: const Icon(Icons.save_outlined),
        label: const Text('บันทึก'),
      ),
    ],
  );
  String _format(DateTime x) =>
      '${x.day.toString().padLeft(2, '0')}/${x.month.toString().padLeft(2, '0')}/${x.year}';
  String _iso(DateTime x) =>
      '${x.year.toString().padLeft(4, '0')}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
}

class _LeaveTypeLookup extends StatefulWidget {
  const _LeaveTypeLookup({required this.api, required this.actions});
  final dynamic api;
  final Map<String, dynamic> actions;

  @override
  State<_LeaveTypeLookup> createState() => _LeaveTypeLookupState();
}

class _LeaveTypeLookupState extends State<_LeaveTypeLookup> {
  late final LeaveTypeRepository repository;
  final search = TextEditingController();
  List<Map<String, dynamic>> items = [];
  bool loading = true;
  String? problem;
  int requestId = 0;

  @override
  void initState() {
    super.initState();
    repository = LeaveTypeRepository(widget.api);
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final current = ++requestId;
    final query = search.text;
    setState(() { loading = true; problem = null; });
    try {
      final result = <Map<String, dynamic>>[];
      var page = 1;
      var total = 0;
      do {
        final response = await repository.list(search: query, active: true, page: page, pageSize: 100);
        if (!mounted || current != requestId) return;
        total = (response['total'] as num).toInt();
        final rows = (response['items'] as List).map((row) => Map<String, dynamic>.from(row as Map)).toList();
        result.addAll(rows);
        if (rows.isEmpty) break;
        page++;
      } while (result.length < total);
      if (mounted && current == requestId) setState(() { items = result; loading = false; });
    } catch (error) {
      if (mounted && current == requestId) setState(() { loading = false; problem = timeErrorText(error); });
    }
  }

  Future<void> edit([Map<String, dynamic>? item]) async {
    if (widget.actions['screenType'] != 1 || widget.actions[item == null ? 'create' : 'edit'] != true) return;
    var draft = item;
    while (mounted) {
      final value = await showDialog<Map<String, dynamic>>(
        context: context,
        barrierDismissible: false,
        builder: (_) => LeaveTypeDialog(caption: widget.actions['caption'] as String? ?? 'ประเภทการลา', item: draft),
      );
      if (value == null) return;
      try {
        await repository.save(value);
        if (mounted) await load();
        return;
      } catch (error) {
        if (!mounted) return;
        draft = value;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(timeErrorText(error))));
      }
    }
  }

  Future<void> remove(Map<String, dynamic> item) async {
    if (widget.actions['screenType'] != 1 || widget.actions['delete'] != true) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => TimeDeleteDialog(itemLabel: item['leaveTypeName']?.toString() ?? ''),
    );
    if (confirmed != true) return;
    try {
      await repository.delete(item['id'] as int, item['rowVersion'] as String);
      if (mounted) await load();
    } catch (error) {
      if (mounted) setState(() => problem = timeErrorText(error));
    }
  }

  @override
  Widget build(BuildContext context) => TimeActionDialog(
    icon: Icons.search,
    title: 'ค้นหาประเภทการลา',
    maxWidth: 600,
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(height: timeUiTokens.popupFieldSpacing),
      TextField(
        controller: search,
        decoration: const InputDecoration(labelText: 'ค้นหาชื่อหรือรหัส', prefixIcon: Icon(Icons.search)),
        onChanged: (_) => load(),
      ),
      if (problem != null) Text(problem!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      SizedBox(height: 280, child: loading
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
              ? const Center(child: Text('ไม่พบประเภทการลา'))
              : ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return ListTile(
                      title: Text('${item['leaveTypeName']}'),
                      subtitle: Text('${item['leaveTypeCode']}'),
                      onTap: () => Navigator.pop(context, item['id'] as int),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (widget.actions['screenType'] == 1 && widget.actions['edit'] == true)
                          IconButton(tooltip: 'แก้ไข', onPressed: () => edit(item), icon: const Icon(Icons.edit_outlined)),
                        if (widget.actions['screenType'] == 1 && widget.actions['delete'] == true)
                          IconButton(tooltip: 'ลบ', onPressed: () => remove(item), icon: const Icon(Icons.delete_outline)),
                      ]),
                    );
                  },
                )),
    ]),
    actions: [
      if (widget.actions['screenType'] == 1 && widget.actions['create'] == true)
        OutlinedButton.icon(onPressed: () => edit(), icon: const Icon(Icons.add), label: const Text('เพิ่ม')),
      OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('ปิด')),
    ],
  );
}
