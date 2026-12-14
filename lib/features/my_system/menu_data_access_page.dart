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

class MenuDataAccessPage extends StatefulWidget {
  const MenuDataAccessPage({super.key, this.menuCode, this.formId}) : assert(formId == null || menuCode == '82002');
  final int? formId;
  final String? menuCode;
  @override
  State<MenuDataAccessPage> createState() => _MenuDataAccessPageState();
}

class _MenuDataAccessPageState extends State<MenuDataAccessPage> {
  final _api = ApiClient();
  final _search = TextEditingController();
  List<Map<String, dynamic>> _rows = [];
  String _query = '', _title = 'การเข้าถึงข้อมูล';
  String? _systemFilter;
  bool? _overrideFilter;
  bool _loading = true, _canManage = false, _card = false;
  String? _error;
  int _page = 0;
  static const _pageSize = 10;

  @override
  void initState() {
    super.initState();
    if (widget.formId != null) return;
    _load();
    if (widget.menuCode == null) _loadTitle();
  }

  Future<void> _loadTitle() async {
    final menu = await NavigationMenuRepository().findMenu(menuCode: '10010');
    if (mounted && menu != null) setState(() => _title = menu.name);
  }

  @override
  void dispose() {
    _search.dispose();
    _api.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await _api.get('/api/company/menu-data-access');
      if (data is! Map || data['rows'] is! List) {
        throw StateError('Invalid response');
      }
      if (!mounted) return;
      setState(() {
        _rows = (data['rows'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _canManage = data['canManage'] == true;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'ไม่สามารถโหลดข้อมูลได้ กรุณาตรวจสอบสิทธิ์และลองใหม่';
        });
      }
    }
  }

  Future<void> _responsible(Map<String, dynamic> row) async {
    try {
      final result = await _api.get(
        '/api/company/menu-data-access/${row['code']}/responsible-org-units',
      );
      if (!mounted || result is! Map) return;
      final units = (result['units'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final selected = (result['selected'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      var search = '';
      var saving = false;
      await showDialog<void>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (dialog, update) {
            final divisions = units.where((u) => u['type'] == 'DIV').toList();
            return AlertDialog(
              title: Text('ผู้รับผิดชอบ · ${row['name']}'),
              content: SizedBox(
                width: 680,
                height: 520,
                child: Column(
                  children: [
                    const Divider(thickness: .6),
                    TextField(
                      decoration: const InputDecoration(
                        labelText: 'ค้นหาฝ่ายหรือแผนก',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (v) =>
                          update(() => search = v.trim().toLowerCase()),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView(
                        children: [
                          for (final division in divisions)
                            if ('${division['name']}'.toLowerCase().contains(
                                  search,
                                ) ||
                                units.any(
                                  (u) =>
                                      u['type'] == 'DEP' &&
                                      u['parentId'] == division['id'] &&
                                      '${u['name']}'.toLowerCase().contains(
                                        search,
                                      ),
                                )) ...[
                              CheckboxListTile(
                                title: Text('${division['name']} (ทั้งฝ่าย)'),
                                value: selected.any(
                                  (s) =>
                                      s['divisionId'] == division['id'] &&
                                      s['departmentId'] == null,
                                ),
                                onChanged: saving
                                    ? null
                                    : (v) => update(() {
                                        selected.removeWhere(
                                          (s) =>
                                              s['divisionId'] == division['id'],
                                        );
                                        if (v == true)
                                          selected.add({
                                            'divisionId': division['id'],
                                            'departmentId': null,
                                          });
                                      }),
                              ),
                              const Divider(height: 1, thickness: .6),
                              for (final dep in units.where(
                                (u) =>
                                    u['type'] == 'DEP' &&
                                    u['parentId'] == division['id'] &&
                                    (search.isEmpty ||
                                        '${division['name']}'
                                            .toLowerCase()
                                            .contains(search) ||
                                        '${u['name']}'.toLowerCase().contains(
                                          search,
                                        )),
                              )) ...[
                                CheckboxListTile(
                                  contentPadding: const EdgeInsets.only(
                                    left: 32,
                                    right: 16,
                                  ),
                                  title: Text('${dep['name']}'),
                                  value: selected.any(
                                    (s) =>
                                        s['divisionId'] == division['id'] &&
                                        s['departmentId'] == dep['id'],
                                  ),
                                  onChanged: saving
                                      ? null
                                      : (v) => update(() {
                                          selected.removeWhere(
                                            (s) =>
                                                s['divisionId'] ==
                                                    division['id'] &&
                                                (s['departmentId'] == null ||
                                                    s['departmentId'] ==
                                                        dep['id']),
                                          );
                                          if (v == true)
                                            selected.add({
                                              'divisionId': division['id'],
                                              'departmentId': dep['id'],
                                            });
                                        }),
                                ),
                                const Divider(height: 1, thickness: .6),
                              ],
                            ],
                        ],
                      ),
                    ),
                    const Divider(thickness: .6),
                  ],
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: saving ? null : () => Navigator.pop(dialog),
                  child: const Text('ยกเลิก'),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          update(() => saving = true);
                          try {
                            await _api.put(
                              '/api/company/menu-data-access/${row['code']}/responsible-org-units',
                              body: selected,
                            );
                            if (dialog.mounted) Navigator.pop(dialog);
                            if (mounted)
                              showTimedSnackBar(
                                context,
                                message: 'บันทึกผู้รับผิดชอบแล้ว',
                              );
                          } catch (_) {
                            if (dialog.mounted) update(() => saving = false);
                            if (mounted)
                              showTimedSnackBar(
                                context,
                                message:
                                    'บันทึกไม่สำเร็จ กรุณาตรวจสอบข้อมูลและสิทธิ์',
                                error: true,
                              );
                          }
                        },
                  child: const Text('บันทึก'),
                ),
              ],
            );
          },
        ),
      );
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'โหลดผู้รับผิดชอบไม่สำเร็จ',
          error: true,
        );
    }
  }

  Future<void> _configure(Map<String, dynamic> row) async {
    final effective = row['effective'];
    if (effective is! Map) return;
    final values = Map<String, dynamic>.from(effective);
    await showDialog<void>(
      context: context,
      builder: (_) => _editor(row, values),
    );
  }

  Widget _editor(
    Map<String, dynamic> row,
    Map<String, dynamic> values, {
    bool inline = false,
  }) {
    final worker = row['code'] == '69003';
    var saving = false;
    return StatefulBuilder(
      builder: (dialogContext, update) {
        final primary = Theme.of(dialogContext).colorScheme.primary;
        Widget part(
          String title,
          String prefix, {
          bool showDivider = true,
        }) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(dialogContext).textTheme.titleMedium),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: ValueKey('$prefix-${values['${prefix}Scope']}'),
              initialValue:
                  [
                    'SELF',
                    'DEPARTMENT',
                    'DIVISION',
                  ].contains(values['${prefix}Scope'])
                  ? values['${prefix}Scope'] as String
                  : null,
              hint: const Text('กรุณาเลือกขอบเขต'),
              decoration: ocrInput(dialogContext, 'ขอบเขตข้อมูล'),
              items: const [
                DropdownMenuItem(value: 'SELF', child: Text('เฉพาะของตัวเอง')),
                DropdownMenuItem(value: 'DEPARTMENT', child: Text('ภายในแผนก')),
                DropdownMenuItem(value: 'DIVISION', child: Text('ภายในฝ่าย')),
              ],
              onChanged: saving
                  ? null
                  : (value) => update(() {
                      values['${prefix}Scope'] = value;
                      if (value == 'SELF') {
                        values['${prefix}Staff'] = false;
                        values['${prefix}ExcludeSupervisorOwned'] = false;
                        values['${prefix}Head'] = false;
                        values['${prefix}Manager'] = false;
                      } else if (value == 'DIVISION') {
                        values['${prefix}Head'] = false;
                      }
                    }),
            ),
            Wrap(
              children: [
                for (final (field, label, allowed) in [
                  (
                    'Staff',
                    prefix == 'view'
                        ? (worker
                              ? 'เห็นงานของพนักงานระดับเดียวกันได้'
                              : 'เจ้าหน้าที่เข้าถึงได้')
                        : prefix == 'edit'
                        ? 'เจ้าหน้าที่แก้ไขได้'
                        : 'เจ้าหน้าที่ลบได้',
                    values['${prefix}Scope'] != 'SELF',
                  ),
                  (
                    'ExcludeSupervisorOwned',
                    'ไม่อนุญาตให้เข้าถึงของหัวหน้า/ผู้จัดการ',
                    values['${prefix}Scope'] != 'SELF' &&
                        values['${prefix}Staff'] == true,
                  ),
                  (
                    'Head',
                    prefix == 'view'
                        ? 'หัวหน้าแผนกเข้าถึงได้'
                        : prefix == 'edit'
                        ? 'หัวหน้าแผนกแก้ไขได้'
                        : 'หัวหน้าแผนกลบได้',
                    values['${prefix}Scope'] == 'DEPARTMENT',
                  ),
                  (
                    'Manager',
                    prefix == 'view'
                        ? 'ผู้จัดการเข้าถึงได้'
                        : prefix == 'edit'
                        ? 'ผู้จัดการแก้ไขได้'
                        : 'ผู้จัดการลบได้',
                    values['${prefix}Scope'] != 'SELF',
                  ),
                ])
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Checkbox(
                        value: allowed && values['$prefix$field'] == true,
                        onChanged: !saving && allowed
                            ? (value) => update(() {
                                values['$prefix$field'] = value == true;
                                if (field == 'Staff' && value != true)
                                  values['${prefix}ExcludeSupervisorOwned'] =
                                      false;
                              })
                            : null,
                      ),
                      Text(label),
                    ],
                  ),
              ],
            ),
            if (showDivider) const Divider(thickness: .6),
          ],
        );
        Future<void> save(bool reset) async {
          if (reset) {
            final confirmed = await showDialog<bool>(
              context: dialogContext,
              builder: (context) => AlertDialog(
                title: Row(
                  children: [
                    Icon(
                      Icons.restore,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        worker
                            ? 'ยืนยันล้างการกำหนดสิทธิ์'
                            : 'ยืนยันคืนค่าส่วนกลาง',
                      ),
                    ),
                  ],
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Divider(thickness: .6),
                    const SizedBox(height: 12),
                    Text('คืนค่านโยบายของ ${row['name']} ตามค่ากลางหรือไม่'),
                    const SizedBox(height: 12),
                    const Divider(thickness: .6),
                  ],
                ),
                actions: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('ยกเลิก'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('ยืนยัน'),
                  ),
                ],
              ),
            );
            if (confirmed != true || !dialogContext.mounted) return;
          }
          if (!reset) {
            if (!mounted) return;
            for (final prefix in ['view', 'edit', 'delete']) {
              final scope = values['${prefix}Scope'];
              if (!['SELF', 'DEPARTMENT', 'DIVISION'].contains(scope)) {
                showTimedSnackBar(
                  context,
                  message: 'กรุณาเลือกขอบเขตการเข้าถึงทั้งสามรายการ',
                  error: true,
                );
                return;
              }
            }
          }
          update(() => saving = true);
          var resetCompleted = false;
          try {
            final path = '/api/company/menu-data-access/${row['code']}';
            if (reset) {
              await _api.delete(path);
              resetCompleted = true;
              final data = await _api.get('/api/company/menu-data-access');
              if (data is! Map || data['rows'] is! List) {
                throw StateError('Invalid response');
              }
              final refreshed = (data['rows'] as List)
                  .whereType<Map>()
                  .where((item) => item['code'] == row['code'])
                  .firstOrNull;
              if (refreshed == null || refreshed['effective'] is! Map) {
                throw StateError('Default policy unavailable');
              }
              if (!dialogContext.mounted) return;
              update(() {
                values
                  ..clear()
                  ..addAll(
                    Map<String, dynamic>.from(refreshed['effective'] as Map),
                  );
                saving = false;
              });
              if (mounted) {
                showTimedSnackBar(
                  context,
                  message: worker
                      ? 'ล้างการกำหนดสิทธิ์แล้ว'
                      : 'คืนค่าส่วนกลางแล้ว',
                );
                await _load();
              }
              return;
            } else {
              await _api.put(path, body: values);
            }
            if (!dialogContext.mounted) return;
            if (!inline) Navigator.of(dialogContext).pop();
            if (inline) update(() => saving = false);
            if (!mounted) return;
            showTimedSnackBar(
              context,
              message: reset
                  ? 'คืนค่าส่วนกลางแล้ว'
                  : 'บันทึกการเข้าถึงข้อมูลแล้ว',
            );
            await _load();
          } catch (_) {
            if (dialogContext.mounted) update(() => saving = false);
            if (mounted) {
              showTimedSnackBar(
                context,
                message: resetCompleted
                    ? 'คืนค่าแล้ว แต่โหลดค่าล่าสุดไม่สำเร็จ กรุณาปิดและเปิดหน้าจอใหม่'
                    : 'ทำรายการไม่สำเร็จ กรุณาตรวจสอบสิทธิ์และลองใหม่',
                error: true,
              );
            }
          }
        }

        if (inline)
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.menuCode != '66001') ...[
                    Text(
                      'การเข้าถึงข้อมูล · ${row['name']}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Divider(),
                  ],
                  if (worker && row['hasOverride'] != true)
                    const Text('ยังไม่ได้กำหนดสิทธิ์ฝ่ายดำเนินงาน'),
                  AbsorbPointer(
                    absorbing: !_canManage,
                    child: LayoutBuilder(
                      builder: (context, c) {
                        final groups = [
                          part(
                            'การแสดงข้อมูล',
                            'view',
                            showDivider: c.maxWidth < 900,
                          ),
                          part(
                            worker ? 'การดำเนินงาน' : 'การแก้ไขข้อมูล',
                            'edit',
                            showDivider: c.maxWidth < 900,
                          ),
                          if (!worker)
                            part(
                              'การลบข้อมูล',
                              'delete',
                              showDivider: c.maxWidth < 900,
                            ),
                        ];
                        return c.maxWidth < 900
                            ? Column(children: groups)
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (final g in groups)
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: g,
                                      ),
                                    ),
                                ],
                              );
                      },
                    ),
                  ),
                  const Divider(),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: saving || !_canManage
                            ? null
                            : () => save(true),
                        child: Text(
                          worker ? 'ล้างการกำหนดสิทธิ์' : 'คืนค่าส่วนกลาง',
                        ),
                      ),
                      FilledButton(
                        onPressed: saving || !_canManage
                            ? null
                            : () => save(false),
                        child: const Text('บันทึก'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          title: Row(
            children: [
              Icon(Icons.security, color: primary),
              const SizedBox(width: 10),
              Expanded(child: Text('กำหนดการเข้าถึง > ${row['name']}')),
            ],
          ),
          content: SizedBox(
            width: 760,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Divider(thickness: .6),
                  const SizedBox(height: 12),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'หมายเหตุ\n'
                      '1. เฉพาะของตัวเอง : ผู้ใช้อื่นจะเข้าถึงข้อมูลของผู้บันทึกไม่ได้\n'
                      'ภายในแผนก : ผู้ใช้ทุกคนที่สังกัดแผนกเดียวกับผู้บันทึก สามารถเข้าถึงข้อมูลได้\n'
                      'ภายในฝ่าย : ผู้ใช้ทุกคนที่สังกัดฝ่ายเดียวกับผู้บันทึก สามารถเข้าถึงข้อมูลได้\n'
                      '2. กรณีในฝ่าย : หัวหน้าไม่มีสิทธิ์ดำเนินการ ต้องเป็น ผจก.เท่านั้น',
                    ),
                  ),
                  const SizedBox(height: 16),
                  part('การแสดงข้อมูล', 'view'),
                  part(worker ? 'การดำเนินงาน' : 'การแก้ไขข้อมูล', 'edit'),
                  if (!worker) part('การลบข้อมูล', 'delete'),
                ],
              ),
            ),
          ),
          actions: [
            SizedBox(
              width: 760,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: primary,
                        ),
                        onPressed: saving ? null : () => save(true),
                        child: Text(
                          worker ? 'ล้างการกำหนดสิทธิ์' : 'คืนค่าส่วนกลาง',
                        ),
                      ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: primary,
                        ),
                        onPressed: saving
                            ? null
                            : () => Navigator.pop(dialogContext),
                        child: const Text('ยกเลิก'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: primary,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: saving ? null : () => save(false),
                        child: const Text('บันทึก'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  String _updatedAt(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return '-';
    String two(int number) => number.toString().padLeft(2, '0');
    return '${two(date.day)}/${two(date.month)}/${date.year} ${two(date.hour)}:${two(date.minute)}';
  }

  Widget _tableText(String value) => Tooltip(
    message: value,
    child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
  );

  Widget _policyIndicator(
    BuildContext context,
    bool overridden, {
    bool worker = false,
  }) => worker && !overridden
      ? const Text('ยังไม่ได้กำหนด')
      : Tooltip(
          message: overridden ? 'กำหนดเฉพาะเมนู' : 'ใช้ส่วนกลาง',
          child: overridden
              ? Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.red.shade100,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'เฉพาะเมนู',
                    style: TextStyle(color: Colors.red.shade900),
                  ),
                )
              : Icon(
                  Icons.check_circle,
                  color: businessCardOcrUi(context).primaryColor,
                ),
        );

  @override
  Widget build(BuildContext context) {
    if (widget.formId case final int id) {
      return FormPolicyEditor(key: ValueKey(id), formId: id, kind: 'access');
    }
    if (widget.menuCode != null) {
      if (_loading) return const LinearProgressIndicator();
      final row = _rows
          .where((r) => r['code'].toString() == widget.menuCode)
          .firstOrNull;
      if (row == null || row['effective'] is! Map)
        return Text(_error ?? 'เมนูนี้ยังไม่มีการกำหนดการเข้าถึงข้อมูล');
      return _editor(
        row,
        row['effective'] as Map<String, dynamic>,
        inline: true,
      );
    }
    final filtered = _rows
        .where(
          (r) =>
              (_systemFilter == null || r['project'] == _systemFilter) &&
              (_overrideFilter == null ||
                  (r['hasOverride'] == true) == _overrideFilter) &&
              '${r['project']} ${r['group']} ${r['name']} ${r['code']}'
                  .toLowerCase()
                  .contains(_query.toLowerCase()),
        )
        .toList();
    final pages = ((filtered.length + _pageSize - 1) ~/ _pageSize).clamp(
      1,
      999999,
    );
    final current = _page.clamp(0, pages - 1);
    final visible = filtered.skip(current * _pageSize).take(_pageSize).toList();
    return ValueListenableBuilder<WorkspaceThemePreset>(
      valueListenable: workspaceThemeController,
      builder: (context, _, _) => SupportWorkspaceShell(
        pageTitle: _title,
        activeMenu: '10010',
        menuScope: WorkspaceMenuScope.company,
        child: LayoutBuilder(
          builder: (context, available) {
            const columnWidths = <double>[70, 85, 110, 90, 150, 110, 160, 180];
            final tableWidth =
                available.maxWidth -
                2 * LaooLayout.cardMargin -
                2 * LaooLayout.cardPadding;
            final textScale = MediaQuery.textScalerOf(
              context,
            ).scale(1).clamp(1.0, double.infinity);
            final minimumTableWidth =
                columnWidths.reduce((a, b) => a + b) * textScale;
            final forcedCard =
                tableWidth < 600 || tableWidth < minimumTableWidth;
            final showCards = forcedCard || _card;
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
                            title: _title,
                            favoriteKey: '10010',
                          ),
                        ),
                        if (!forcedCard)
                          LaooListCardToggle(
                            tokens: businessCardOcrUi(context),
                            cards: _card,
                            onChanged: (value) => setState(() => _card = value),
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
                            width: 340,
                            child: TextField(
                              key: key,
                              controller: _search,
                              decoration: ocrInput(
                                context,
                                'ค้นหาชื่อระบบหรือเมนู',
                                icon: Icons.search,
                              ),
                              onSubmitted: (_) => setState(() {
                                _query = _search.text.trim();
                                _page = 0;
                              }),
                            ),
                          ),
                          SizedBox(
                            width: 190,
                            child: DropdownButtonFormField<String>(
                              key: ValueKey('system-$_systemFilter'),
                              initialValue: _systemFilter,
                              isExpanded: true,
                              decoration: ocrInput(context, 'ระบบ'),
                              items: [
                                const DropdownMenuItem(
                                  value: null,
                                  child: Text('ทุกระบบ'),
                                ),
                                for (final system
                                    in (_rows
                                        .map((row) => row['project'])
                                        .whereType<String>()
                                        .toSet()
                                        .toList()
                                      ..sort()))
                                  DropdownMenuItem(
                                    value: system,
                                    child: Text(system),
                                  ),
                              ],
                              onChanged: (value) => setState(() {
                                _systemFilter = value;
                                _page = 0;
                              }),
                            ),
                          ),
                          SizedBox(
                            width: 190,
                            child: DropdownButtonFormField<bool>(
                              key: ValueKey('policy-$_overrideFilter'),
                              initialValue: _overrideFilter,
                              isExpanded: true,
                              decoration: ocrInput(context, 'ส่วนกลาง'),
                              items: const [
                                DropdownMenuItem(
                                  value: null,
                                  child: Text('ทั้งหมด'),
                                ),
                                DropdownMenuItem(
                                  value: false,
                                  child: Text('ใช้ส่วนกลาง'),
                                ),
                                DropdownMenuItem(
                                  value: true,
                                  child: Text('เฉพาะเมนู'),
                                ),
                              ],
                              onChanged: (value) => setState(() {
                                _overrideFilter = value;
                                _page = 0;
                              }),
                            ),
                          ),
                          SizedBox(
                            height: height,
                            child: FilledButton.icon(
                              style: filterActionHeightStyle(height),
                              onPressed: () => setState(() {
                                _query = _search.text.trim();
                                _page = 0;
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
                                _search.clear();
                                _query = '';
                                _systemFilter = null;
                                _overrideFilter = null;
                                _page = 0;
                              }),
                              icon: const Icon(Icons.filter_alt_off_outlined),
                              label: const Text('ล้าง Filter'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: LaooLayout.cardSpacing),
                  Expanded(
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : _error != null
                          ? Center(child: Text(_error!))
                          : Padding(
                              padding: const EdgeInsets.all(10),
                              child: showCards
                                  ? ListView.separated(
                                      itemCount: visible.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(height: 8),
                                      itemBuilder: (context, index) {
                                        final row = visible[index];
                                        return Card(
                                          margin: EdgeInsets.zero,
                                          elevation: 0,
                                          color: Colors.white,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                              14,
                                              10,
                                              8,
                                              10,
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        '${row['name']}',
                                                        style: Theme.of(context)
                                                            .textTheme
                                                            .titleMedium
                                                            ?.copyWith(
                                                              color:
                                                                  businessCardOcrUi(
                                                                    context,
                                                                  ).primaryColor,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                      ),
                                                    ),
                                                    IconButton(
                                                      tooltip:
                                                          'กำหนดการเข้าถึง',
                                                      onPressed: _canManage
                                                          ? () =>
                                                                _configure(row)
                                                          : null,
                                                      icon: const Icon(
                                                        Icons.settings_outlined,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 8),
                                                Text(
                                                  'ID: ${row['code'] ?? '-'}',
                                                ),
                                                const SizedBox(height: 6),
                                                Text('ระบบ: ${row['project']}'),
                                                const SizedBox(height: 6),
                                                TextButton.icon(
                                                  onPressed:
                                                      _canManage &&
                                                          row['allowResponsibleOrgUnit'] ==
                                                              true
                                                      ? () => _responsible(row)
                                                      : null,
                                                  icon: const Icon(
                                                    Icons.group_outlined,
                                                  ),
                                                  label: const Text(
                                                    'กำหนดผู้รับผิดชอบ',
                                                  ),
                                                ),
                                                const SizedBox(height: 6),
                                                Row(
                                                  children: [
                                                    const Text('ส่วนกลาง: '),
                                                    _policyIndicator(
                                                      context,
                                                      row['hasOverride'] ==
                                                          true,
                                                      worker:
                                                          row['code'] ==
                                                          '69003',
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  'พนักงานแก้ไขล่าสุด: ${row['updatedByName'] ?? '-'}',
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  'วันที่-เวลาแก้ไขล่าสุด: ${_updatedAt(row['updatedAt'])}',
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    )
                                  : SingleChildScrollView(
                                      child: DataTable(
                                        horizontalMargin: 8,
                                        columnSpacing: 20,
                                        headingRowColor: WidgetStatePropertyAll(
                                          businessCardOcrUi(
                                            context,
                                          ).primaryColor.withValues(alpha: .12),
                                        ),
                                        headingTextStyle: TextStyle(
                                          color: businessCardOcrUi(
                                            context,
                                          ).primaryColor,
                                          fontSize: LaooTypography.tableHeader,
                                          fontWeight: FontWeight.w700,
                                        ),
                                        dividerThickness: .6,
                                        columns: [
                                          for (final (index, label) in <String>[
                                            'กำหนดค่า',
                                            'ID',
                                            'ระบบ',
                                            'รับผิดชอบ',
                                            'เมนู',
                                            'ส่วนกลาง',
                                            'พนักงานแก้ไขล่าสุด',
                                            'วันที่-เวลาแก้ไขล่าสุด',
                                          ].indexed)
                                            DataColumn(
                                              columnWidth: FlexColumnWidth(
                                                columnWidths[index],
                                              ),
                                              label: Expanded(
                                                child: Text(
                                                  label,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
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
                                                          'กำหนดการเข้าถึง',
                                                      onPressed: _canManage
                                                          ? () =>
                                                                _configure(row)
                                                          : null,
                                                      icon: const Icon(
                                                        Icons.settings_outlined,
                                                      ),
                                                    ),
                                                  ),
                                                  DataCell(
                                                    _tableText(
                                                      '${row['code'] ?? '-'}',
                                                    ),
                                                  ),
                                                  DataCell(
                                                    _tableText(
                                                      '${row['project']}',
                                                    ),
                                                  ),
                                                  DataCell(
                                                    IconButton(
                                                      tooltip:
                                                          'กำหนดผู้รับผิดชอบ',
                                                      onPressed:
                                                          _canManage &&
                                                              row['allowResponsibleOrgUnit'] ==
                                                                  true
                                                          ? () => _responsible(
                                                              row,
                                                            )
                                                          : null,
                                                      icon: const Icon(
                                                        Icons.group_outlined,
                                                      ),
                                                    ),
                                                  ),
                                                  DataCell(
                                                    _tableText(
                                                      '${row['name']}',
                                                    ),
                                                  ),
                                                  DataCell(
                                                    _policyIndicator(
                                                      context,
                                                      row['hasOverride'] ==
                                                          true,
                                                      worker:
                                                          row['code'] ==
                                                          '69003',
                                                    ),
                                                  ),
                                                  DataCell(
                                                    _tableText(
                                                      '${row['updatedByName'] ?? '-'}',
                                                    ),
                                                  ),
                                                  DataCell(
                                                    _tableText(
                                                      _updatedAt(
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
                  const SizedBox(height: LaooLayout.cardSpacing),
                  LaooPaginationCard(
                    tokens: businessCardOcrUi(context),
                    borderless: true,
                    page: current + 1,
                    pageCount: pages,
                    pageSize: _pageSize,
                    total: filtered.length,
                    onPrevious: current > 0
                        ? () => setState(() => _page = current - 1)
                        : null,
                    onNext: current + 1 < pages
                        ? () => setState(() => _page = current + 1)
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
