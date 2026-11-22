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

class ApprovalAssignmentPage extends StatefulWidget {
  const ApprovalAssignmentPage({super.key});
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

  Widget submitAfterSaveSwitch(Map<String, dynamic> row) => Switch(
    value: row['submitAfterSave'] == true,
    activeThumbColor: businessCardOcrUi(context).primaryColor,
    onChanged:
        canManage &&
            row['approvalEnabled'] != false &&
            !savingSwitches.contains(row['code'])
        ? (value) async {
            final code = row['code'] as String;
            setState(() => savingSwitches.add(code));
            try {
              await api.put(
                '/api/company/approval-assignment/${Uri.encodeComponent(code)}/submit-after-save',
                body: {'enabled': value},
              );
              if (mounted) setState(() => row['submitAfterSave'] = value);
            } catch (_) {
              if (mounted)
                showTimedSnackBar(
                  context,
                  message: 'บันทึกตัวเลือกไม่สำเร็จ',
                  error: true,
                );
            } finally {
              if (mounted) setState(() => savingSwitches.remove(code));
            }
          }
        : null,
  );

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
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'ยกเลิก',
                    style: TextStyle(fontSize: LaooTypography.inputText),
                  ),
                  value: allowCancel,
                  onChanged: (v) => update(() => allowCancel = v == true),
                ),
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
    onPressed: canManage ? () => configureDocumentActions(row) : null,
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
    onChanged: !canManage || savingSwitches.contains(row['code'])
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
              if (mounted) setState(() => row['delegateScope'] = value);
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
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (card)
          TextButton(
            onPressed: canManage ? () => configurePersonal(row) : null,
            child: const Text('เฉพาะบุคคล'),
          )
        else
          IconButton(
            tooltip: 'กำหนดการอนุมัติเฉพาะบุคคล',
            onPressed: canManage ? () => configurePersonal(row) : null,
            icon: Icon(Icons.person_outline, color: canManage ? primary : null),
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

  @override
  Widget build(BuildContext context) {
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
    final visible = filtered.skip(current * pageSize).take(pageSize).toList();
    return ValueListenableBuilder<WorkspaceThemePreset>(
      valueListenable: workspaceThemeController,
      builder: (context, _, _) => SupportWorkspaceShell(
        pageTitle: title,
        activeMenu: '68002',
        menuScope: WorkspaceMenuScope.company,
        child: LayoutBuilder(
          builder: (context, constraints) {
            const columnWidths = <double>[
              55,
              110,
              90,
              72,
              100,
              65,
              120,
              100,
              55,
              110,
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
                                color: Theme.of(context).colorScheme.onSurface,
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
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'ค่าการเปิด–ปิดจะนำไปใช้เมื่อเชื่อมขั้นตอนอนุมัติของแต่ละเมนูแล้ว',
                    ),
                  ),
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
                                                      onPressed: canManage
                                                          ? () => configure(row)
                                                          : null,
                                                      child: const Text(
                                                        'กำหนด',
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                personalAction(row, card: true),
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
                                                    const Text('ส่งอนุมัติ'),
                                                    submitAfterSaveSwitch(row),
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
                                                    'กำหนดค่า',
                                                    'เฉพาะบุคคล',
                                                    'ระบบ',
                                                    'เปิดใช้งาน',
                                                    'ส่งอนุมัติ',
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
                                                        IconButton(
                                                          tooltip:
                                                              'กำหนดการอนุมัติ',
                                                          onPressed: canManage
                                                              ? () => configure(
                                                                  row,
                                                                )
                                                              : null,
                                                          icon: Icon(
                                                            Icons
                                                                .settings_outlined,
                                                            color: canManage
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
                                                        approvalSwitch(row),
                                                      ),
                                                      DataCell(
                                                        submitAfterSaveSwitch(
                                                          row,
                                                        ),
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
              ),
            );
          },
        ),
      ),
    );
  }
}
