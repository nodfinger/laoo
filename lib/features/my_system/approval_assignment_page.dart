import 'form_policy_editor.dart';
import 'package:flutter/material.dart';
import 'package:laoo_shared_admin_ui/laoo_shared_admin_ui.dart'
    show FilterHeightSync, filterActionHeightStyle;
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import '../../app/theme/laoo_design_tokens.dart';
import '../../app/theme/laoo_typography.dart';
import '../../app/theme/workspace_theme_presets.dart';
import '../../core/api/api_client.dart';
import '../../core/navigation/navigation_menu_repository.dart';
import '../../core/widgets/timed_snack_bar.dart';
import '../company/ocr/business_card_ocr_ui.dart';
import '../support/presentation/widgets/support_workspace_shell.dart';
import 'personal_approval_dialog.dart';
import 'approval_ending_dialog.dart';
import 'post_approval_events_dialog.dart';

class ApprovalAssignmentPage extends StatefulWidget {
  const ApprovalAssignmentPage({
    super.key,
    this.embedded = false,
    this.menuCode,
    this.formId,
  }) : assert(formId == null || menuCode == '82002');
  final int? formId;
  final bool embedded;
  final String? menuCode;
  @override
  State<ApprovalAssignmentPage> createState() => _ApprovalAssignmentPageState();
}

class _ApprovalAssignmentPageState extends State<ApprovalAssignmentPage> {
  final api = ApiClient();
  final search = TextEditingController();
  List<Map<String, dynamic>> rows = [], patterns = [];
  String query = '', project = '', title = 'กำหนดการอนุมัติ';
  bool loading = true, canManage = false, cards = false;
  final Set<String> savingSwitches = {};
  String? error;
  int page = 0;
  static const pageSize = 10;

  @override
  void initState() {
    super.initState();
    if (widget.formId != null) return;
    load();
    loadTitle();
  }

  Future<void> loadTitle() async {
    final menu = await NavigationMenuRepository().findMenu(menuCode: '68002');
    if (mounted && menu != null) setState(() => title = menu.name);
  }

  Future<void> setApprovalEnabled(
    Map<String, dynamic> row,
    bool enabled,
  ) async {
    final code = row['code'] as String;
    setState(() => savingSwitches.add(code));
    try {
      await api.put(
        '/api/company/approval-assignment/${Uri.encodeComponent(code)}/enabled',
        body: {'enabled': enabled},
      );
      if (!mounted) return;
      setState(() => row['approvalEnabled'] = enabled);
      showTimedSnackBar(context, message: 'บันทึกการเปิด–ปิดการอนุมัติแล้ว');
      await load();
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'บันทึกการเปิด–ปิดไม่สำเร็จ กรุณาลองใหม่',
          error: true,
        );
    } finally {
      if (mounted) setState(() => savingSwitches.remove(code));
    }
  }

  Widget approvalSwitch(Map<String, dynamic> row) => Switch(
    value: row['approvalEnabled'] != false,
    activeThumbColor: businessCardOcrUi(context).primaryColor,
    onChanged: canManage && !savingSwitches.contains(row['code'])
        ? (value) => setApprovalEnabled(row, value)
        : null,
  );

  Future<void> editPostApprovalEvents(Map<String, dynamic> row) async {
    final path =
        '/api/company/approval-assignment/${Uri.encodeComponent(row['code'])}/post-approval';
    try {
      final data = await api.get(path);
      if (!mounted) return;
      final selected = await showDialog<Set<String>>(
        context: context,
        builder: (_) => PostApprovalEventsDialog(
          purchase: row['code'].toString() == '69002',
          initial: (data['events'] as List).map((e) => '$e').toSet(),
          canEdit: canEditOptions(row),
        ),
      );
      if (selected == null || !mounted) return;
      await api.put(path, body: {'events': selected.toList()});
      if (mounted)
        showTimedSnackBar(context, message: 'บันทึกเหตุการณ์หลังอนุมัติแล้ว');
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'ไม่สามารถกำหนดเหตุการณ์หลังอนุมัติได้',
          error: true,
        );
    }
  }

  Widget postApprovalButton(Map<String, dynamic> row) => IconButton(
    tooltip: 'กำหนดหลังอนุมัติ',
    icon: const Icon(Icons.checklist),
    onPressed: canEditOptions(row) ? () => editPostApprovalEvents(row) : null,
  );

  bool isSaveAndApprove(Map<String, dynamic> row) {
    final type = '${row['patternType'] ?? ''}'.trim().toUpperCase();
    final name = '${row['patternName'] ?? ''}';
    return type == 'IMMEDIATE' ||
        type == 'SAVE_AND_APPROVE' ||
        name.contains('บันทึกและอนุมัติ');
  }

  bool canEditOptions(Map<String, dynamic> row) =>
      canManage &&
      row['approvalEnabled'] != false &&
      !savingSwitches.contains(row['code']);

  Widget immediateApprovalControl(Map<String, dynamic> row) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'กำหนดพนักงานอนุมัติทันที',
        icon: const Icon(Icons.person_outline),
        onPressed:
            canManage &&
                row['approvalEnabled'] != false &&
                const ['66001', '69002'].contains(row['code'])
            ? () => editImmediateEmployees(row)
            : null,
      ),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: businessCardOcrUi(context).primaryColor.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          '${row['immediateCount'] ?? 0} คน',
          maxLines: 1,
          softWrap: false,
        ),
      ),
    ],
  );

  Future<void> editImmediateEmployees(Map<String, dynamic> row) async {
    try {
      final path =
          '/api/company/approval-assignment/${Uri.encodeComponent(row['code'])}/immediate-employees';
      final data = await api.get(path);
      final employees = List<Map<String, dynamic>>.from(
        data['employees'] as List,
      );
      final selected = employees
          .where((e) => e['selected'] == true)
          .map((e) => e['id'])
          .toSet();
      if (!mounted) return;
      var term = '';
      final departments =
          employees
              .map((e) => '${e['department'] ?? ''}'.trim())
              .where((name) => name.isNotEmpty)
              .toSet()
              .toList()
            ..sort();
      String? department = departments.isEmpty ? null : departments.first;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dc) => StatefulBuilder(
          builder: (dc, update) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
            title: Text('อนุมัติทันที · ${row['name']}'),
            content: SizedBox(
              width: 600,
              height: 420,
              child: Column(
                children: [
                  const Divider(),
                  const Text(
                    'พนักงานที่เลือกบันทึกเอกสารของตนเองแล้วอนุมัติทันที เฉพาะเมนูนี้',
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: department,
                    isExpanded: true,
                    decoration: ocrInput(dc, 'แผนก'),
                    items: departments
                        .map(
                          (name) =>
                              DropdownMenuItem(value: name, child: Text(name)),
                        )
                        .toList(),
                    onChanged: (value) => update(() => department = value),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'ค้นหาพนักงาน / แผนก',
                    ),
                    onChanged: (v) =>
                        update(() => term = v.trim().toLowerCase()),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final employee in employees.where(
                          (e) =>
                              (department == null ||
                                  '${e['department'] ?? ''}'.trim() ==
                                      department) &&
                              '${e['name']} ${e['department']}'
                                  .toLowerCase()
                                  .contains(term),
                        )) ...[
                          CheckboxListTile(
                            value: selected.contains(employee['id']),
                            title: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                Text('${employee['name']}'),
                                if ('${employee['department'] ?? ''}'
                                    .trim()
                                    .isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: businessCardOcrUi(
                                        dc,
                                      ).primaryColor.withValues(alpha: .12),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      '${employee['department']}',
                                      style: TextStyle(
                                        color: businessCardOcrUi(
                                          dc,
                                        ).primaryColor,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            onChanged: (v) => update(() {
                              if (v == true) {
                                selected.add(employee['id']);
                              } else {
                                selected.remove(employee['id']);
                              }
                            }),
                          ),
                          const Divider(height: 1),
                        ],
                      ],
                    ),
                  ),
                  const Divider(),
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
                onPressed: () => Navigator.pop(dc, false),
                child: const Text('ปิด'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                onPressed: () => Navigator.pop(dc, true),
                child: const Text('บันทึก'),
              ),
            ],
          ),
        ),
      );
      if (accepted != true) return;
      await api.put(path, body: {'employeeIds': selected.toList()});
      await load();
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'บันทึกพนักงานอนุมัติทันทีไม่สำเร็จ',
          error: true,
        );
    }
  }

  Future<void> configureDocumentActions(Map<String, dynamic> row) async {
    var allowReturn = row['allowReturn'] == true;
    var allowCancel = row['allowCancel'] == true;
    var allowHold = row['allowHold'] == true;
    var returnMode = row['returnRestartMode'] as String? ?? 'RESTART';
    final selected = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('รูปแบบเอกสาร'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Divider(thickness: .6),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'ตีกลับ',
                    style: TextStyle(fontSize: LaooTypography.inputText),
                  ),
                  value: allowReturn,
                  onChanged: (v) => update(() => allowReturn = v == true),
                ),
                DropdownButtonFormField<String>(
                  initialValue: returnMode,
                  decoration: ocrInput(context, 'ตีกลับและขออนุมัติใหม่'),
                  style: TextStyle(
                    fontSize: LaooTypography.comboBox,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(
                      value: 'RESTART',
                      child: Text('ย้อนลำดับที่ 1'),
                    ),
                    DropdownMenuItem(
                      value: 'CONTINUE',
                      child: Text('ไม่ต้องย้อน'),
                    ),
                    DropdownMenuItem(
                      value: 'CHOOSE',
                      child: Text('กำหนดเองทุกครั้ง'),
                    ),
                  ],
                  onChanged: allowReturn
                      ? (value) =>
                            update(() => returnMode = value ?? returnMode)
                      : null,
                ),
                const Divider(height: 16, thickness: .6),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'ยกเลิก',
                    style: TextStyle(fontSize: LaooTypography.inputText),
                  ),
                  value: allowCancel,
                  onChanged: (v) => update(() => allowCancel = v == true),
                ),
                const Divider(height: 1, thickness: .6),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Hold',
                    style: TextStyle(fontSize: LaooTypography.inputText),
                  ),
                  value: allowHold,
                  onChanged: (v) => update(() => allowHold = v == true),
                ),
                const Divider(thickness: .6),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('ปิด'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, {
                'allowReturn': allowReturn,
                'allowCancel': allowCancel,
                'allowHold': allowHold,
                'returnRestartMode': returnMode,
              }),
              child: const Text('บันทึก'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null) return;
    try {
      await api.put(
        '/api/company/approval-assignment/${Uri.encodeComponent(row['code'] as String)}/document-actions',
        body: selected,
      );
      if (!mounted) return;
      setState(() => row.addAll(selected));
      showTimedSnackBar(context, message: 'บันทึกรูปแบบเอกสารแล้ว');
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'บันทึกรูปแบบเอกสารไม่สำเร็จ',
          error: true,
        );
    }
  }

  Widget documentActionsButton(Map<String, dynamic> row) => IconButton(
    tooltip: 'กำหนดรูปแบบเอกสาร',
    onPressed: canEditOptions(row) ? () => configureDocumentActions(row) : null,
    icon: const Icon(Icons.tune_outlined),
  );

  Widget delegationScope(Map<String, dynamic> row) => DropdownButton<String>(
    value: row['delegateScope'] as String? ?? 'NONE',
    isExpanded: true,
    items: const [
      DropdownMenuItem(value: 'NONE', child: Text('ไม่ได้')),
      DropdownMenuItem(value: 'DEPARTMENT', child: Text('แผนกเดียวกัน')),
      DropdownMenuItem(value: 'DIVISION', child: Text('ฝ่ายเดียวกัน')),
    ],
    onChanged: !canEditOptions(row) || savingSwitches.contains(row['code'])
        ? null
        : (value) async {
            if (value == null) return;
            final code = row['code'] as String;
            setState(() => savingSwitches.add(code));
            try {
              await api.put(
                '/api/company/approval-assignment/${Uri.encodeComponent(code)}/delegate-scope',
                body: {'scope': value},
              );
              if (mounted) {
                setState(() => row['delegateScope'] = value);
                showTimedSnackBar(context, message: 'ทำรายการสำเร็จ');
              }
            } catch (_) {
              if (mounted)
                showTimedSnackBar(
                  context,
                  message: 'บันทึกการส่งแทนไม่สำเร็จ',
                  error: true,
                );
            } finally {
              if (mounted) setState(() => savingSwitches.remove(code));
            }
          },
  );

  @override
  void dispose() {
    search.dispose();
    api.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final data = await api.get('/api/company/approval-assignment');
      if (data is! Map || data['rows'] is! List || data['patterns'] is! List) {
        throw StateError('Invalid response');
      }
      if (!mounted) return;
      setState(() {
        rows = (data['rows'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where(
              (row) => widget.menuCode != null
                  ? row['code'].toString() == widget.menuCode
                  : !widget.embedded || row['project'] == 'ระบบจัดซื้อ',
            )
            .toList();
        patterns = (data['patterns'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        canManage = data['canManage'] == true;
        loading = false;
        error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'โหลดรายการไม่สำเร็จ กรุณาตรวจสอบสิทธิ์และลองใหม่';
        });
      }
    }
  }

  Future<void> configure(Map<String, dynamic> row) async {
    if (patterns.isEmpty) {
      showTimedSnackBar(
        context,
        message: 'ยังไม่มีรูปแบบอนุมัติ กรุณากำหนดรูปแบบก่อน',
        error: true,
      );
      return;
    }
    String? selected = patterns.any((p) => p['code'] == row['patternCode'])
        ? row['patternCode'] as String?
        : null;
    bool saving = false;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Row(
            children: [
              Icon(
                Icons.settings_outlined,
                color: businessCardOcrUi(context).primaryColor,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text('กำหนดการอนุมัติ > ${row['name']}')),
            ],
          ),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Divider(thickness: .6),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selected,
                  isExpanded: true,
                  style: TextStyle(
                    fontSize: LaooTypography.comboBox,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                  decoration: ocrInput(context, 'รูปแบบการอนุมัติ'),
                  items: patterns
                      .map(
                        (p) => DropdownMenuItem<String>(
                          value: p['code'] as String,
                          child: Text(
                            '${p['name']}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: saving
                      ? null
                      : (value) => update(() => selected = value),
                ),
                const SizedBox(height: 12),
                const Divider(thickness: .6),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: saving
                  ? null
                  : () => Navigator.pop(dialogContext, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton.icon(
              onPressed: saving
                  ? null
                  : () async {
                      if (selected == null) {
                        showTimedSnackBar(
                          context,
                          message: 'กรุณาเลือกรูปแบบการอนุมัติ',
                          error: true,
                        );
                        return;
                      }
                      update(() => saving = true);
                      try {
                        await api.put(
                          '/api/company/approval-assignment/${Uri.encodeComponent(row['code'] as String)}',
                          body: {'patternCode': selected},
                        );
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, true);
                        }
                      } catch (_) {
                        if (context.mounted) {
                          update(() => saving = false);
                          showTimedSnackBar(
                            context,
                            message:
                                'บันทึกไม่สำเร็จ กรุณาตรวจสอบสิทธิ์และลองใหม่',
                            error: true,
                          );
                        }
                      }
                    },
              icon: const Icon(Icons.save_outlined),
              label: const Text('บันทึก'),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) {
      showTimedSnackBar(context, message: 'บันทึกการกำหนดอนุมัติเรียบร้อยแล้ว');
      await load();
    }
  }

  Future<void> configureEnding(Map<String, dynamic> row) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => ApprovalEndingDialog(
        api: api,
        menuCode: row['code'] as String,
        menuName: '${row['name']}',
        canManage: canManage,
      ),
    );
    if (saved == true && mounted)
      showTimedSnackBar(context, message: 'บันทึกคำลงท้ายเรียบร้อยแล้ว');
  }

  Future<void> configurePersonal(Map<String, dynamic> row) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => PersonalApprovalDialog(
        api: api,
        menuCode: row['code'] as String,
        menuName: row['name'] as String,
      ),
    );
    if (mounted) await load();
    if (mounted && result == true) {
      showTimedSnackBar(
        context,
        message: 'บันทึกการอนุมัติเฉพาะบุคคลเรียบร้อยแล้ว',
      );
    }
  }

  Widget personalAction(Map<String, dynamic> row, {bool card = false}) {
    final primary = businessCardOcrUi(context).primaryColor;
    final count = (row['personalCount'] as num?)?.toInt() ?? 0;
    final lockedBySaveAndApprove = isSaveAndApprove(row);
    final canConfigure = canEditOptions(row);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (card)
          TextButton(
            onPressed: canConfigure ? () => configurePersonal(row) : null,
            child: const Text('เฉพาะบุคคล'),
          )
        else
          IconButton(
            tooltip: lockedBySaveAndApprove
                ? 'บันทึกและอนุมัติทันทีไม่รองรับการกำหนดเฉพาะบุคคล'
                : 'กำหนดการอนุมัติเฉพาะบุคคล',
            onPressed: canConfigure ? () => configurePersonal(row) : null,
            icon: Icon(
              Icons.person_outline,
              color: canConfigure ? primary : null,
            ),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: primary.withValues(alpha: .1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '$count คน',
            style: TextStyle(color: primary, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _tableText(String value) => Tooltip(
    message: value,
    child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
  );

  String _formatUpdatedAt(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return '-';
    String two(int number) => number.toString().padLeft(2, '0');
    return '${two(date.day)}/${two(date.month)}/${date.year} ${two(date.hour)}:${two(date.minute)}';
  }

  Widget wrapContent(Widget child) => widget.embedded
      ? child
      : SupportWorkspaceShell(
          pageTitle: title,
          activeMenu: '68002',
          menuScope: WorkspaceMenuScope.company,
          child: child,
        );

  @override
  Widget build(BuildContext context) {
    if (widget.formId case final int id) {
      return FormPolicyEditor(key: ValueKey(id), formId: id, kind: 'approval');
    }
    final systems = rows.map((r) => '${r['project']}').toSet().toList()..sort();
    final filtered = rows
        .where(
          (r) =>
              (project.isEmpty || r['project'] == project) &&
              '${r['project']} ${r['name']}'.toLowerCase().contains(
                query.toLowerCase(),
              ),
        )
        .toList();
    final pages = ((filtered.length + pageSize - 1) ~/ pageSize).clamp(
      1,
      999999,
    );
    final current = page.clamp(0, pages - 1);
    final visible = widget.embedded
        ? filtered
        : filtered.skip(current * pageSize).take(pageSize).toList();
    return ValueListenableBuilder<WorkspaceThemePreset>(
      valueListenable: workspaceThemeController,
      builder: (context, _, _) => wrapContent(
        LayoutBuilder(
          builder: (context, constraints) {
            const columnWidths = <double>[
              72,
              55,
              110,
              90,
              130,
              90,
              65,
              95,
              120,
              100,
              150,
              120,
              135,
            ];
            final tableWidth =
                constraints.maxWidth -
                2 * LaooLayout.cardMargin -
                2 * LaooLayout.cardPadding;
            final forceCards = tableWidth < 1150;
            final showCards = forceCards || cards;
            final tokens = businessCardOcrUi(context);
            return Padding(
              padding: const EdgeInsets.all(LaooLayout.cardMargin),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!widget.embedded) ...[
                    WorkspaceSectionCard(
                      child: Row(
                        children: [
                          Expanded(
                            child: WorkspacePageTitle(
                              title: title,
                              favoriteKey: '68002',
                            ),
                          ),
                          if (!forceCards)
                            LaooListCardToggle(
                              tokens: tokens,
                              cards: cards,
                              onChanged: (v) => setState(() => cards = v),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: LaooLayout.cardSpacing),
                    WorkspaceSectionCard(
                      child: FilterHeightSync(
                        builder: (context, key, height) => Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SizedBox(
                              height: 48,
                              width:
                                  (constraints.maxWidth -
                                          2 * LaooLayout.cardMargin -
                                          2 * LaooLayout.cardPadding)
                                      .clamp(0.0, 340.0),
                              child: TextField(
                                key: key,
                                controller: search,
                                decoration: ocrInput(
                                  context,
                                  'ค้นหาชื่อระบบหรือเมนู',
                                  icon: Icons.search,
                                ),
                                onSubmitted: (_) => setState(() {
                                  query = search.text.trim();
                                  page = 0;
                                }),
                              ),
                            ),
                            SizedBox(
                              height: 50,
                              child: FilledButton.icon(
                                style: filterActionHeightStyle(50),
                                onPressed: () => setState(() {
                                  query = search.text.trim();
                                  page = 0;
                                }),
                                icon: const Icon(Icons.search),
                                label: const Text('ค้นหา'),
                              ),
                            ),
                            SizedBox(
                              height: 50,
                              child: OutlinedButton.icon(
                                style: filterActionHeightStyle(50),
                                onPressed: () => setState(() {
                                  search.clear();
                                  query = '';
                                  project = '';
                                  page = 0;
                                }),
                                icon: const Icon(Icons.filter_alt_off_outlined),
                                label: const Text('ล้าง Filter'),
                              ),
                            ),
                            SizedBox(
                              width:
                                  (constraints.maxWidth -
                                          2 * LaooLayout.cardMargin -
                                          2 * LaooLayout.cardPadding)
                                      .clamp(0.0, 240.0),
                              child: DropdownButtonFormField<String>(
                                key: ValueKey(project),
                                initialValue: project,
                                isExpanded: true,
                                style: TextStyle(
                                  fontSize: LaooTypography.comboBox,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurface,
                                ),
                                decoration: ocrInput(context, 'ระบบ'),
                                items: [
                                  const DropdownMenuItem(
                                    value: '',
                                    child: Text('ทั้งหมด'),
                                  ),
                                  for (final name in systems)
                                    DropdownMenuItem(
                                      value: name,
                                      child: Text(
                                        name,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: (v) => setState(() {
                                  project = v ?? '';
                                  page = 0;
                                }),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: LaooLayout.cardSpacing),
                  ],
                  Expanded(
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: loading
                          ? const Center(child: CircularProgressIndicator())
                          : error != null
                          ? Center(child: Text(error!))
                          : visible.isEmpty
                          ? const Center(child: Text('ไม่พบข้อมูล'))
                          : Padding(
                              padding: const EdgeInsets.all(
                                LaooLayout.cardPadding,
                              ),
                              child: showCards
                                  ? ListView.separated(
                                      itemCount: visible.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(height: 8),
                                      itemBuilder: (context, index) {
                                        final row = visible[index];
                                        return Card(
                                          margin: EdgeInsets.zero,
                                          child: Padding(
                                            padding: const EdgeInsets.all(12),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        '${row['name']}',
                                                        style: TextStyle(
                                                          color: tokens
                                                              .primaryColor,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                        ),
                                                      ),
                                                    ),
                                                    TextButton(
                                                      onPressed:
                                                          canEditOptions(row)
                                                          ? () => configure(row)
                                                          : null,
                                                      child: const Text(
                                                        'กำหนด',
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                personalAction(row, card: true),
                                                Row(
                                                  children: [
                                                    const Text('หลังอนุมัติ'),
                                                    postApprovalButton(row),
                                                  ],
                                                ),
                                                TextButton.icon(
                                                  onPressed: () =>
                                                      configureEnding(row),
                                                  icon: const Icon(
                                                    Icons.edit_note_outlined,
                                                  ),
                                                  label: const Text('ลงท้าย'),
                                                ),
                                                const SizedBox(height: 6),
                                                Text('ระบบ: ${row['project']}'),
                                                Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    const Text(
                                                      'เปิดใช้งานอนุมัติ',
                                                    ),
                                                    approvalSwitch(row),
                                                  ],
                                                ),
                                                Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    const Text('อนุมัติทันที'),
                                                    immediateApprovalControl(
                                                      row,
                                                    ),
                                                  ],
                                                ),
                                                Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    const Text('รูปแบบ'),
                                                    documentActionsButton(row),
                                                  ],
                                                ),
                                                SizedBox(
                                                  width: 200,
                                                  child: delegationScope(row),
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  'เงื่อนไข: ${row['patternName'] ?? 'ยังไม่กำหนด'}',
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  'ผู้กำหนดค่าล่าสุด: ${row['updatedByName'] ?? '-'}',
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  'วันที่-เวลากำหนดล่าสุด: ${_formatUpdatedAt(row['updatedAt'])}',
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    )
                                  : SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: SizedBox(
                                        width: tableWidth,
                                        child: SingleChildScrollView(
                                          child: DataTable(
                                            horizontalMargin: 4,
                                            columnSpacing: 6,
                                            headingRowColor:
                                                WidgetStatePropertyAll(
                                                  tokens.primaryColor
                                                      .withValues(alpha: .12),
                                                ),
                                            headingTextStyle: TextStyle(
                                              color: tokens.primaryColor,
                                              fontSize:
                                                  LaooTypography.tableHeader,
                                              fontWeight: FontWeight.w700,
                                            ),
                                            dividerThickness: .6,
                                            columns: [
                                              for (final (index, label)
                                                  in <String>[
                                                    'เปิดใช้งาน',
                                                    'กำหนดค่า',
                                                    'เฉพาะบุคคล',
                                                    'ระบบ',
                                                    'อนุมัติทันที',
                                                    'หลังอนุมัติ',
                                                    'รูปแบบ',
                                                    'ส่งแทน',
                                                    'เมนู',
                                                    'ลงท้าย',
                                                    'เงื่อนไข',
                                                    'ผู้กำหนดค่าล่าสุด',
                                                    'วันที่-เวลากำหนดล่าสุด',
                                                  ].indexed)
                                                DataColumn(
                                                  columnWidth: FlexColumnWidth(
                                                    columnWidths[index],
                                                  ),
                                                  label: Expanded(
                                                    child: Tooltip(
                                                      message: label,
                                                      child: Text(
                                                        label,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                            rows: visible
                                                .map(
                                                  (row) => DataRow(
                                                    cells: [
                                                      DataCell(
                                                        approvalSwitch(row),
                                                      ),
                                                      DataCell(
                                                        IconButton(
                                                          tooltip:
                                                              'กำหนดการอนุมัติ',
                                                          onPressed:
                                                              canEditOptions(
                                                                row,
                                                              )
                                                              ? () => configure(
                                                                  row,
                                                                )
                                                              : null,
                                                          icon: Icon(
                                                            Icons
                                                                .settings_outlined,
                                                            color:
                                                                canEditOptions(
                                                                  row,
                                                                )
                                                                ? tokens
                                                                      .primaryColor
                                                                : null,
                                                          ),
                                                        ),
                                                      ),
                                                      DataCell(
                                                        personalAction(row),
                                                      ),
                                                      DataCell(
                                                        _tableText(
                                                          '${row['project']}',
                                                        ),
                                                      ),
                                                      DataCell(
                                                        immediateApprovalControl(
                                                          row,
                                                        ),
                                                      ),
                                                      DataCell(
                                                        postApprovalButton(row),
                                                      ),
                                                      DataCell(
                                                        documentActionsButton(
                                                          row,
                                                        ),
                                                      ),
                                                      DataCell(
                                                        delegationScope(row),
                                                      ),
                                                      DataCell(
                                                        _tableText(
                                                          '${row['name']}',
                                                        ),
                                                      ),
                                                      DataCell(
                                                        IconButton(
                                                          tooltip:
                                                              'กำหนดคำลงท้าย',
                                                          onPressed: () =>
                                                              configureEnding(
                                                                row,
                                                              ),
                                                          icon: Icon(
                                                            Icons
                                                                .edit_note_outlined,
                                                            color: tokens
                                                                .primaryColor,
                                                          ),
                                                        ),
                                                      ),
                                                      DataCell(
                                                        _tableText(
                                                          '${row['patternName'] ?? 'ยังไม่กำหนด'}',
                                                        ),
                                                      ),
                                                      DataCell(
                                                        _tableText(
                                                          '${row['updatedByName'] ?? '-'}',
                                                        ),
                                                      ),
                                                      DataCell(
                                                        _tableText(
                                                          _formatUpdatedAt(
                                                            row['updatedAt'],
                                                          ),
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
                    ),
                  ),
                  if (!widget.embedded) ...[
                    const SizedBox(height: LaooLayout.cardSpacing),
                    LaooPaginationCard(
                      tokens: tokens,
                      borderless: true,
                      page: current + 1,
                      pageCount: pages,
                      pageSize: pageSize,
                      total: filtered.length,
                      onPrevious: current > 0
                          ? () => setState(() => page = current - 1)
                          : null,
                      onNext: current + 1 < pages
                          ? () => setState(() => page = current + 1)
                          : null,
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
