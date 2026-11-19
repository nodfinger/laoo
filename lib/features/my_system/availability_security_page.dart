import 'dart:async';
import 'package:flutter/material.dart';
import 'package:laoo_shared_admin_ui/laoo_shared_admin_ui.dart'
    show FilterHeightSync, filterActionHeightStyle;
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import '../../core/api/api_client.dart';
import '../../core/company_setup/company_date_formatter.dart';
import '../../core/company_setup/company_setup_controller.dart';
import '../../core/navigation/navigation_menu_repository.dart';
import '../../core/widgets/timed_snack_bar.dart';
import '../company/ocr/business_card_ocr_ui.dart';
import '../support/presentation/widgets/support_workspace_shell.dart';
import 'availability_security_types_page.dart' show availabilitySecurityGroups;

const _statusLabels = <int, String>{
  0: 'รอดำเนินการ',
  1: 'ระหว่างดำเนินการ',
  2: 'ดำเนินการเสร็จ',
  3: 'ยกเลิก',
};

class AvailabilitySecurityPage extends StatefulWidget {
  const AvailabilitySecurityPage({super.key});
  @override
  State<AvailabilitySecurityPage> createState() =>
      _AvailabilitySecurityPageState();
}

class _AvailabilitySecurityPageState extends State<AvailabilitySecurityPage> {
  final api = ApiClient(), search = TextEditingController();
  List<Map<String, dynamic>> items = [], types = [], employees = [];
  String title = '', query = '', filterGroup = '';
  int? filterStatus, currentEmployee;
  int page = 1;
  bool loading = true, canCreate = false, canEdit = false, canDelete = false;
  String filterTiming = '';
  Timer? refreshTimer;
  static const pageSize = 20;
  @override
  void initState() {
    super.initState();
    load();
    refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && items.any((x) => x['status'] == 1)) setState(() {});
    });
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    api.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final menu = await NavigationMenuRepository().findMenu(menuCode: '65004');
      final raw = await api.get('/api/company/availability-security');
      if (raw is! Map ||
          raw['items'] is! List ||
          raw['types'] is! List ||
          raw['employees'] is! List) {
        throw StateError('Invalid response');
      }
      if (!mounted) return;
      List<Map<String, dynamic>> rows(Object? value) => (value as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      setState(() {
        title = menu?.name ?? '';
        items = rows(raw['items']);
        types = rows(raw['types']);
        employees = rows(raw['employees']);
        currentEmployee = (raw['currentEmployee'] as num?)?.toInt();
        canCreate = raw['create'] == true;
        canEdit = raw['edit'] == true;
        canDelete = raw['delete'] == true;
        loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => loading = false);
        showTimedSnackBar(
          context,
          message: 'โหลดข้อมูลไม่สำเร็จ กรุณาตรวจสอบสิทธิ์แล้วลองใหม่',
          error: true,
        );
      }
    }
  }

  String formatDate(Object? value) {
    final d = DateTime.tryParse(value?.toString() ?? '');
    if (d == null) return '-';
    String n(int v) => v.toString().padLeft(2, '0');
    final date = CompanyDateFormatter.formatDateByYearFormat(
      d,
      companySetupController.current?.yearFormat ?? 'AD',
    );
    return '$date ${n(d.hour)}:${n(d.minute)}';
  }

  Future<DateTime?> dateTime(BuildContext ctx, DateTime initial) async {
    final day = await showDatePicker(
      context: ctx,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (day == null || !ctx.mounted) return null;
    final time = await showTimePicker(
      context: ctx,
      initialTime: TimeOfDay.fromDateTime(initial),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    return time == null
        ? null
        : DateTime(day.year, day.month, day.day, time.hour, time.minute);
  }

  Future<int?> chooseEmployee() async {
    var term = '';
    return showDialog<int>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, update) {
          final found = employees
              .where(
                (e) => '${e['code']} ${e['name']}'.toLowerCase().contains(
                  term.toLowerCase(),
                ),
              )
              .toList();
          return AlertDialog(
            title: const Text('ค้นหาผู้แจ้ง'),
            content: SizedBox(
              width: 440,
              height: 400,
              child: Column(
                children: [
                  TextField(
                    decoration: ocrInput(
                      d,
                      'ค้นหารหัสหรือชื่อพนักงาน',
                      icon: Icons.search,
                    ),
                    onChanged: (v) => update(() => term = v),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView.separated(
                      itemCount: found.length,
                      separatorBuilder: (_, i) => const Divider(height: 1),
                      itemBuilder: (context, i) => ListTile(
                        title: Text('${found[i]['name']}'),
                        subtitle: Text('${found[i]['code']}'),
                        onTap: () =>
                            Navigator.pop(d, (found[i]['id'] as num).toInt()),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(d),
                child: const Text('ยกเลิก'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<bool> _editType(String group, Map<String, dynamic>? item) async {
    final name = TextEditingController(text: item?['name']?.toString() ?? '');
    final minutes = TextEditingController(
      text: item?['minutes']?.toString() ?? '',
    );
    final form = GlobalKey<FormState>();
    final t = businessCardOcrUi(context);
    var severity = (item?['severity'] as num?)?.toInt() ?? 0;
    var saving = false;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, update) => LaooActionDialog(
          tokens: t,
          icon: Icons.edit_outlined,
          title: 'ประเภทAvailability > ${item == null ? 'เพิ่ม' : 'แก้ไข'}',
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: availabilitySecurityGroups[group],
                  readOnly: true,
                  style: t.inputStyle,
                  decoration: ocrInput(context, 'กลุ่มงาน'),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: name,
                  style: t.inputStyle,
                  maxLength: 200,
                  buildCounter:
                      (
                        _, {
                        required currentLength,
                        required isFocused,
                        required maxLength,
                      }) => null,
                  decoration: ocrInput(context, 'ประเภทงาน *'),
                  validator: (v) =>
                      (v?.trim().isEmpty ?? true) ? 'กรุณาระบุประเภทงาน' : null,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<int>(
                  initialValue: severity,
                  style: t.tableStyle,
                  decoration: ocrInput(context, 'ระดับความรุนแรง *'),
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('0 = ปกติ')),
                    DropdownMenuItem(value: 1, child: Text('1 = รุนแรง')),
                    DropdownMenuItem(value: 2, child: Text('2 = รุนแรงมาก')),
                  ],
                  onChanged: saving ? null : (v) => update(() => severity = v!),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: minutes,
                  style: t.inputStyle,
                  keyboardType: TextInputType.number,
                  decoration: ocrInput(context, 'นาทีมาตรฐานดำเนินการเสร็จ *'),
                  validator: (v) {
                    final n = int.tryParse(v?.trim() ?? '');
                    return n == null || n < 1 || n > 2147483647
                        ? 'กรุณาระบุจำนวนเต็มตั้งแต่ 1 นาที'
                        : null;
                  },
                ),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: saving ? null : () => Navigator.pop(dialog, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton.icon(
              onPressed: saving
                  ? null
                  : () async {
                      if (!form.currentState!.validate()) return;
                      update(() => saving = true);
                      try {
                        final body = {
                          'group': group,
                          'name': name.text.trim(),
                          'severity': severity,
                          'minutes': int.parse(minutes.text.trim()),
                        };
                        if (item == null) {
                          await api.post(
                            '/api/company/availability-security-types',
                            body: body,
                          );
                        } else {
                          await api.put(
                            '/api/company/availability-security-types/${item['id']}',
                            body: body,
                          );
                        }
                        if (dialog.mounted) Navigator.pop(dialog, true);
                      } catch (_) {
                        if (dialog.mounted) {
                          update(() => saving = false);
                          showTimedSnackBar(
                            dialog,
                            message:
                                'บันทึกไม่สำเร็จ กรุณาตรวจสอบสิทธิ์และข้อมูล',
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
    name.dispose();
    minutes.dispose();
    return result == true;
  }

  Future<bool> _manageTypes(String group) async {
    var changed = false;
    var selectedGroup = group;
    var rows = <Map<String, dynamic>>[];
    var allowCreate = false,
        allowEdit = false,
        allowDelete = false,
        loading = true;
    if (!mounted) return false;
    final t = businessCardOcrUi(context);
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, update) {
          Future<void> refresh() async {
            try {
              final data = await api.get(
                '/api/company/availability-security-types',
              );
              if (!dialog.mounted || data is! Map || data['items'] is! List) {
                return;
              }
              update(() {
                rows = (data['items'] as List)
                    .whereType<Map>()
                    .map((e) => Map<String, dynamic>.from(e))
                    .toList();
                allowCreate = data['create'] == true;
                allowEdit = data['edit'] == true;
                allowDelete = data['delete'] == true;
                loading = false;
              });
            } catch (_) {
              if (dialog.mounted) {
                update(() => loading = false);
                showTimedSnackBar(
                  dialog,
                  message: 'โหลดประเภทงานไม่สำเร็จ กรุณาตรวจสอบสิทธิ์',
                  error: true,
                );
              }
            }
          }

          if (loading) {
            loading = false;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (dialog.mounted) refresh();
            });
          }
          final visible = rows
              .where((e) => e['group'] == selectedGroup)
              .toList();
          return LaooActionDialog(
            tokens: t,
            icon: Icons.category_outlined,
            title: 'ประเภทAvailability',
            content: SizedBox(
              width: 440,
              height: 350,
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: selectedGroup,
                          style: t.tableStyle,
                          isExpanded: true,
                          decoration: ocrInput(context, 'กลุ่มงาน'),
                          items: [
                            for (final e in availabilitySecurityGroups.entries)
                              DropdownMenuItem(
                                value: e.key,
                                child: Text(e.value),
                              ),
                          ],
                          onChanged: (v) =>
                              update(() => selectedGroup = v ?? selectedGroup),
                        ),
                      ),
                      if (allowCreate) ...[
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: () async {
                            if (await _editType(selectedGroup, null)) {
                              changed = true;
                              await refresh();
                            }
                          },
                          icon: const Icon(Icons.add),
                          label: const Text('เพิ่ม'),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: visible.isEmpty
                        ? const Center(child: Text('ไม่มีรายการ'))
                        : LayoutBuilder(
                            builder: (context, constraints) => SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  minWidth: constraints.maxWidth,
                                ),
                                child: SingleChildScrollView(
                                  child: DataTable(
                                    headingTextStyle: t.tableStyle.copyWith(
                                      color: t.primaryColor,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    dataTextStyle: t.tableStyle,
                                    headingRowColor: WidgetStatePropertyAll(
                                      t.primaryColor.withValues(alpha: .12),
                                    ),
                                    dividerThickness: .6,
                                    columns: const [
                                      DataColumn(label: Text('จัดการ')),
                                      DataColumn(label: Text('ชื่อประเภท')),
                                    ],
                                    rows: [
                                      for (final row in visible)
                                        DataRow(
                                          cells: [
                                            DataCell(
                                              Wrap(
                                                children: [
                                                  if (allowEdit)
                                                    IconButton(
                                                      tooltip: 'แก้ไข',
                                                      onPressed: () async {
                                                        if (await _editType(
                                                          selectedGroup,
                                                          row,
                                                        )) {
                                                          changed = true;
                                                          await refresh();
                                                        }
                                                      },
                                                      icon: Icon(
                                                        Icons.edit_outlined,
                                                        color: t.primaryColor,
                                                      ),
                                                    ),
                                                  if (allowDelete)
                                                    IconButton(
                                                      tooltip: 'ลบ',
                                                      onPressed: () async {
                                                        final error = Theme.of(
                                                          context,
                                                        ).colorScheme.error;
                                                        final yes = await showDialog<bool>(
                                                          context: context,
                                                          builder: (d) => AlertDialog(
                                                            title: Text(
                                                              'ยืนยันการลบข้อมูล',
                                                              style: TextStyle(
                                                                color: error,
                                                              ),
                                                            ),
                                                            content: Text(
                                                              '${row['name']}',
                                                            ),
                                                            actions: [
                                                              OutlinedButton(
                                                                onPressed: () =>
                                                                    Navigator.pop(
                                                                      d,
                                                                      false,
                                                                    ),
                                                                child:
                                                                    const Text(
                                                                      'ยกเลิก',
                                                                    ),
                                                              ),
                                                              FilledButton(
                                                                style: FilledButton.styleFrom(
                                                                  backgroundColor:
                                                                      error,
                                                                ),
                                                                onPressed: () =>
                                                                    Navigator.pop(
                                                                      d,
                                                                      true,
                                                                    ),
                                                                child:
                                                                    const Text(
                                                                      'ลบ',
                                                                    ),
                                                              ),
                                                            ],
                                                          ),
                                                        );
                                                        if (yes != true ||
                                                            !dialog.mounted) {
                                                          return;
                                                        }
                                                        try {
                                                          await api.delete(
                                                            '/api/company/availability-security-types/${row['id']}',
                                                          );
                                                          changed = true;
                                                          await refresh();
                                                        } catch (_) {
                                                          if (dialog.mounted) {
                                                            showTimedSnackBar(
                                                              dialog,
                                                              message:
                                                                  'ลบไม่สำเร็จ ประเภทงานอาจมีรายการใช้งานอยู่หรือไม่มีสิทธิ์ลบ',
                                                              error: true,
                                                            );
                                                          }
                                                        }
                                                      },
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
                                            DataCell(Text('${row['name']}')),
                                          ],
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('ปิด'),
              ),
            ],
          );
        },
      ),
    );
    return changed;
  }

  Future<void> edit([Map<String, dynamic>? item]) async {
    var canManageTypes = false;
    try {
      final permission = await api.get(
        '/api/company/availability-security-types',
      );
      if (permission is Map) {
        canManageTypes =
            permission['create'] == true ||
            permission['edit'] == true ||
            permission['delete'] == true;
      }
    } catch (_) {
      // Type selection remains available when the user cannot manage types.
    }
    if (!mounted) return;
    final details = TextEditingController(
      text: item?['details']?.toString() ?? '',
    );
    final note = TextEditingController(text: item?['note']?.toString() ?? '');
    final form = GlobalKey<FormState>();
    var group = item?['group']?.toString() ?? 'NETWORK';
    int? type = (item?['typeId'] as num?)?.toInt();
    var typeRevision = 0;
    int? reporter = (item?['reporterId'] as num?)?.toInt() ?? currentEmployee;
    var saving = false;
    final t = businessCardOcrUi(context);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (d) => StatefulBuilder(
        builder: (d, update) {
          final available = types.where((x) => x['group'] == group).toList();
          final employee = employees
              .where((x) => (x['id'] as num).toInt() == reporter)
              .firstOrNull;
          return LaooActionDialog(
            tokens: t,
            icon: Icons.edit_outlined,
            title: '$title > ${item == null ? 'เพิ่ม' : 'แก้ไข'}',
            content: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: group,
                    style: t.tableStyle,
                    decoration: ocrInput(context, 'กลุ่มงาน *'),
                    items: [
                      for (final e in availabilitySecurityGroups.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: saving
                        ? null
                        : (v) => update(() {
                            group = v!;
                            type = null;
                          }),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          key: ValueKey('$group-$typeRevision'),
                          initialValue: type,
                          isExpanded: true,
                          style: t.tableStyle,
                          decoration: ocrInput(context, 'ประเภทงาน *'),
                          items: [
                            for (final x in available)
                              DropdownMenuItem(
                                value: (x['id'] as num).toInt(),
                                child: Text(
                                  '${x['name']}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          validator: (v) =>
                              v == null ? 'กรุณาเลือกประเภทงาน' : null,
                          onChanged: saving
                              ? null
                              : (v) => update(() => type = v),
                        ),
                      ),
                      if (canManageTypes)
                        IconButton(
                          tooltip: 'จัดการประเภทงาน',
                          icon: Icon(
                            Icons.settings_outlined,
                            color: t.primaryColor,
                          ),
                          onPressed: saving
                              ? null
                              : () async {
                                  final changed = await _manageTypes(group);
                                  if (!changed || !d.mounted) return;
                                  try {
                                    final refreshed = await api.get(
                                      '/api/company/availability-security',
                                    );
                                    if (!d.mounted ||
                                        refreshed is! Map ||
                                        refreshed['types'] is! List) {
                                      return;
                                    }
                                    final values = (refreshed['types'] as List)
                                        .whereType<Map>()
                                        .map(
                                          (e) => Map<String, dynamic>.from(e),
                                        )
                                        .toList();
                                    setState(() => types = values);
                                    update(() {
                                      if (!values.any(
                                        (x) =>
                                            x['id'] == type &&
                                            x['group'] == group,
                                      )) {
                                        type = null;
                                      }
                                      typeRevision++;
                                    });
                                  } catch (_) {
                                    if (d.mounted) {
                                      showTimedSnackBar(
                                        d,
                                        message: 'โหลดประเภทงานใหม่ไม่สำเร็จ',
                                        error: true,
                                      );
                                    }
                                  }
                                },
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    key: ValueKey(reporter),
                    initialValue: employee == null ? '' : '${employee['name']}',
                    readOnly: true,
                    style: t.inputStyle,
                    decoration: ocrInput(
                      context,
                      'ชื่อผู้แจ้ง *',
                    ).copyWith(suffixIcon: const Icon(Icons.search)),
                    validator: (_) =>
                        reporter == null ? 'กรุณาเลือกผู้แจ้ง' : null,
                    onTap: saving
                        ? null
                        : () async {
                            final result = await chooseEmployee();
                            if (result != null) update(() => reporter = result);
                          },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: details,
                    style: t.inputStyle,
                    minLines: 2,
                    maxLines: 3,
                    maxLength: 2000,
                    buildCounter:
                        (
                          _, {
                          required currentLength,
                          required isFocused,
                          required maxLength,
                        }) => null,
                    decoration: ocrInput(context, 'รายละเอียด *'),
                    validator: (v) => (v?.trim().isEmpty ?? true)
                        ? 'กรุณาระบุรายละเอียด'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: note,
                    style: t.inputStyle,
                    minLines: 1,
                    maxLines: 2,
                    maxLength: 2000,
                    buildCounter:
                        (
                          _, {
                          required currentLength,
                          required isFocused,
                          required maxLength,
                        }) => null,
                    decoration: ocrInput(context, 'หมายเหตุ'),
                  ),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: saving ? null : () => Navigator.pop(d),
                child: const Text('ยกเลิก'),
              ),
              FilledButton.icon(
                onPressed: saving
                    ? null
                    : () async {
                        if (!form.currentState!.validate()) return;
                        update(() => saving = true);
                        try {
                          final body = {
                            'typeId': type,
                            'reporterId': reporter,
                            'details': details.text.trim(),
                            'note': note.text.trim(),
                          };
                          if (item == null) {
                            await api.post(
                              '/api/company/availability-security',
                              body: body,
                            );
                          } else {
                            await api.put(
                              '/api/company/availability-security/${item['id']}',
                              body: body,
                            );
                          }
                          if (!d.mounted) return;
                          Navigator.pop(d);
                          await load();
                          if (mounted) {
                            showTimedSnackBar(
                              context,
                              message: 'บันทึกข้อมูลแล้ว',
                            );
                          }
                        } catch (_) {
                          if (d.mounted) {
                            update(() => saving = false);
                            showTimedSnackBar(
                              d,
                              message:
                                  'บันทึกไม่สำเร็จ กรุณาตรวจสอบข้อมูลและเวลาเริ่ม',
                              error: true,
                            );
                          }
                        }
                      },
                icon: const Icon(Icons.save_outlined),
                label: const Text('บันทึก'),
              ),
            ],
          );
        },
      ),
    );
    details.dispose();
    note.dispose();
  }

  Future<void> transition(Map<String, dynamic> item, int target) async {
    final t = businessCardOcrUi(context);
    var start = DateTime.now();
    var end = DateTime.now();
    final note = TextEditingController();
    var busy = false;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (d) => StatefulBuilder(
        builder: (d, update) => LaooActionDialog(
          tokens: t,
          icon: target == 3
              ? Icons.cancel_outlined
              : Icons.check_circle_outline,
          title: target == 1
              ? 'ยืนยันเริ่มงาน'
              : target == 2
              ? 'ปิดงาน'
              : 'ยืนยันยกเลิกงาน',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${item['type']} — ${item['details']}'),
              if (target == 1) ...[
                const SizedBox(height: 16),
                TextFormField(
                  key: ValueKey(start),
                  initialValue: formatDate(start.toIso8601String()),
                  readOnly: true,
                  style: t.inputStyle,
                  decoration: ocrInput(context, 'วันที่–เวลา เริ่มงาน *')
                      .copyWith(
                        suffixIcon: const Icon(Icons.calendar_today_outlined),
                      ),
                  onTap: () async {
                    final value = await dateTime(d, start);
                    if (value != null) update(() => start = value);
                  },
                ),
              ],
              if (target == 2) ...[
                const SizedBox(height: 16),
                TextFormField(
                  key: ValueKey(end),
                  initialValue: formatDate(end.toIso8601String()),
                  readOnly: true,
                  style: t.inputStyle,
                  decoration: ocrInput(context, 'วันที่–เวลา งานเสร็จ *')
                      .copyWith(
                        suffixIcon: const Icon(Icons.calendar_today_outlined),
                      ),
                  onTap: () async {
                    final value = await dateTime(d, end);
                    if (value != null) update(() => end = value);
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: note,
                  style: t.inputStyle,
                  maxLength: 2000,
                  buildCounter:
                      (
                        _, {
                        required currentLength,
                        required isFocused,
                        required maxLength,
                      }) => null,
                  minLines: 2,
                  maxLines: 3,
                  decoration: ocrInput(context, 'หมายเหตุปิดงาน'),
                ),
              ],
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: busy ? null : () => Navigator.pop(d, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      final recordedStart = DateTime.tryParse(
                        item['startAt']?.toString() ?? '',
                      );
                      if (target == 2 &&
                          (recordedStart == null ||
                              end.isBefore(recordedStart))) {
                        showTimedSnackBar(
                          d,
                          message:
                              'กรุณาเริ่มงานก่อน และระบุเวลาสิ้นสุดไม่ก่อนเวลาเริ่มงาน',
                          error: true,
                        );
                        return;
                      }
                      update(() => busy = true);
                      try {
                        await api.post(
                          '/api/company/availability-security/${item['id']}/transition',
                          body: {
                            'status': target,
                            if (target == 1) 'startAt': start.toIso8601String(),
                            if (target == 2) 'endAt': end.toIso8601String(),
                            if (target == 2) 'closeNote': note.text.trim(),
                          },
                        );
                        if (d.mounted) Navigator.pop(d, true);
                      } catch (_) {
                        if (d.mounted) {
                          update(() => busy = false);
                          showTimedSnackBar(
                            d,
                            message:
                                'เปลี่ยนสถานะไม่สำเร็จ กรุณาโหลดข้อมูลใหม่',
                            error: true,
                          );
                        }
                      }
                    },
              child: const Text('ยืนยัน'),
            ),
          ],
        ),
      ),
    );
    note.dispose();
    if (ok == true && mounted) {
      await load();
      if (mounted) showTimedSnackBar(context, message: 'เปลี่ยนสถานะแล้ว');
    }
  }

  Future<void> remove(Map<String, dynamic> item) async {
    final error = Theme.of(context).colorScheme.error;
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide(color: error),
        ),
        title: Text('ยืนยันการลบข้อมูล', style: TextStyle(color: error)),
        content: Text('${item['type']} — ${item['details']}'),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: error),
            onPressed: () => Navigator.pop(d, true),
            child: const Text('ลบ'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await api.delete('/api/company/availability-security/${item['id']}');
      await load();
    } catch (_) {
      if (mounted) {
        showTimedSnackBar(context, message: 'ลบข้อมูลไม่สำเร็จ', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = businessCardOcrUi(context);
    Duration? elapsed(Map<String, dynamic> x) {
      final start = DateTime.tryParse(x['startAt']?.toString() ?? '');
      final end = DateTime.tryParse(x['endAt']?.toString() ?? '');
      final status = (x['status'] as num).toInt();
      if (start == null || (end == null && status != 1)) return null;
      final duration = (end ?? DateTime.now()).difference(start);
      return duration.isNegative ? Duration.zero : duration;
    }

    bool? overdue(Map<String, dynamic> x) {
      final duration = elapsed(x);
      final standard = (x['standardMinutes'] as num?)?.toInt();
      if (duration == null || standard == null) return null;
      return duration > Duration(minutes: standard);
    }

    String durationText(Duration? d) {
      if (d == null) return '-';
      final minutes = d.inMinutes;
      return '${minutes ~/ 60} ชม ${minutes % 60} นาที';
    }

    final filtered = items
        .where(
          (x) =>
              (filterGroup.isEmpty || x['group'] == filterGroup) &&
              (filterStatus == null || x['status'] == filterStatus) &&
              (filterTiming.isEmpty ||
                  (overdue(x) != null &&
                      overdue(x) == (filterTiming == 'overdue'))) &&
              '${x['type']} ${x['details']} ${x['reporter']}'
                  .toLowerCase()
                  .contains(query.toLowerCase()),
        )
        .toList();
    final pages = filtered.isEmpty ? 1 : (filtered.length / pageSize).ceil();
    final current = page.clamp(1, pages);
    final visible = filtered
        .skip((current - 1) * pageSize)
        .take(pageSize)
        .toList();
    Widget actions(Map<String, dynamic> x, {bool card = false}) {
      final status = (x['status'] as num).toInt();
      Widget action(
        String label,
        IconData icon,
        VoidCallback tap, {
        bool danger = false,
      }) => card
          ? TextButton.icon(
              onPressed: tap,
              icon: Icon(
                icon,
                color: danger
                    ? Theme.of(context).colorScheme.error
                    : t.primaryColor,
              ),
              label: Text(label),
            )
          : IconButton(
              tooltip: label,
              onPressed: tap,
              icon: Icon(
                icon,
                color: danger
                    ? Theme.of(context).colorScheme.error
                    : t.primaryColor,
              ),
            );
      return Wrap(
        children: [
          if (canEdit) action('แก้ไข', Icons.edit_outlined, () => edit(x)),
          if (canEdit && status == 0)
            action(
              'เริ่มงาน',
              Icons.play_arrow_outlined,
              () => transition(x, 1),
            ),
          if (canEdit && status == 1)
            action('ปิดงาน', Icons.task_alt, () => transition(x, 2)),
          if (canEdit && (status == 0 || status == 1))
            action('ยกเลิกงาน', Icons.cancel_outlined, () => transition(x, 3)),
          if (canDelete)
            action('ลบ', Icons.delete_outline, () => remove(x), danger: true),
        ],
      );
    }

    return SupportWorkspaceShell(
      pageTitle: title,
      activeMenu: 'availabilitySecurity',
      menuScope: WorkspaceMenuScope.company,
      child: LayoutBuilder(
        builder: (context, box) {
          return LaooListWorkspace(
            tokens: t,
            caption: LaooSurfaceCard(
              tokens: t,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: WorkspacePageTitle(
                      title: title,
                      favoriteKey: '65004',
                    ),
                  ),
                  if (canCreate) const SizedBox(width: 8),
                  if (canCreate)
                    FilledButton.icon(
                      onPressed: () => edit(),
                      icon: const Icon(Icons.add),
                      label: const Text('เพิ่ม'),
                    ),
                ],
              ),
            ),
            filter: FilterHeightSync(
              builder: (context, key, height) => Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: box.maxWidth < 450 ? box.maxWidth - 45 : 260,
                    child: TextField(
                      key: key,
                      controller: search,
                      decoration: ocrInput(
                        context,
                        'ค้นหารายละเอียดหรือผู้แจ้ง',
                        icon: Icons.search,
                      ),
                      onSubmitted: (_) => setState(() {
                        query = search.text.trim();
                        page = 1;
                      }),
                    ),
                  ),
                  SizedBox(
                    height: height,
                    child: FilledButton.icon(
                      style: filterActionHeightStyle(height),
                      onPressed: () => setState(() {
                        query = search.text.trim();
                        page = 1;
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
                        search.clear();
                        query = '';
                        filterGroup = '';
                        filterStatus = null;
                        filterTiming = '';
                        page = 1;
                      }),
                      icon: const Icon(Icons.filter_alt_off),
                      label: const Text('ล้าง Filter'),
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(filterGroup),
                      initialValue: filterGroup,
                      style: t.tableStyle,
                      decoration: ocrInput(context, 'กลุ่มงาน'),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('ทั้งหมด'),
                        ),
                        for (final e in availabilitySecurityGroups.entries)
                          DropdownMenuItem(value: e.key, child: Text(e.value)),
                      ],
                      onChanged: (v) => setState(() {
                        filterGroup = v ?? '';
                        page = 1;
                      }),
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: DropdownButtonFormField<int?>(
                      key: ValueKey(filterStatus),
                      initialValue: filterStatus,
                      style: t.tableStyle,
                      decoration: ocrInput(context, 'สถานะ'),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('ทั้งหมด'),
                        ),
                        for (final e in _statusLabels.entries)
                          DropdownMenuItem<int?>(
                            value: e.key,
                            child: Text(e.value),
                          ),
                      ],
                      onChanged: (v) => setState(() {
                        filterStatus = v;
                        page = 1;
                      }),
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(filterTiming),
                      initialValue: filterTiming,
                      style: t.tableStyle,
                      decoration: ocrInput(context, 'เทียบเวลามาตรฐาน'),
                      items: const [
                        DropdownMenuItem(value: '', child: Text('ทั้งหมด')),
                        DropdownMenuItem(
                          value: 'ontime',
                          child: Text('ในเวลา'),
                        ),
                        DropdownMenuItem(
                          value: 'overdue',
                          child: Text('เกินเวลา'),
                        ),
                      ],
                      onChanged: (v) => setState(() {
                        filterTiming = v ?? '';
                        page = 1;
                      }),
                    ),
                  ),
                ],
              ),
            ),
            table: loading
                ? const Center(child: CircularProgressIndicator())
                : visible.isEmpty
                ? const Center(child: Text('ไม่พบข้อมูล'))
                : ListView.separated(
                    itemCount: visible.length,
                    separatorBuilder: (_, i) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final x = visible[i];
                      final isOverdue = overdue(x);
                      final standard = (x['standardMinutes'] as num?)?.toInt();
                      final status = (x['status'] as num).toInt();
                      Widget field(String label, Object? value) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '$label: ${value == null || value.toString().isEmpty ? '-' : value}',
                        ),
                      );
                      return LaooSurfaceCard(
                        tokens: t,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            actions(x, card: true),
                            field('สถานะ', _statusLabels[status]),
                            field(
                              'กลุ่มงาน',
                              availabilitySecurityGroups[x['group']],
                            ),
                            field('ประเภทงาน', x['type']),
                            field(
                              'ระดับความรุนแรง',
                              const {
                                0: 'ปกติ',
                                1: 'รุนแรง',
                                2: 'รุนแรงมาก',
                              }[x['severity']],
                            ),
                            field(
                              'วันที่–เวลา เริ่มงาน',
                              formatDate(x['startAt']),
                            ),
                            field(
                              'วันที่–เวลา สิ้นสุด',
                              formatDate(x['endAt']),
                            ),
                            field('ผู้แจ้ง', x['reporter']),
                            field('รายละเอียด', x['details']),
                            field('หมายเหตุ', x['note']),
                            field('หมายเหตุปิดงาน', x['closeNote']),
                            field(
                              'เวลามาตรฐาน',
                              standard == null
                                  ? null
                                  : durationText(Duration(minutes: standard)),
                            ),
                            field(
                              status == 1
                                  ? 'เวลาที่ใช้จริง (กำลังดำเนินงาน)'
                                  : 'เวลาที่ใช้จริง',
                              durationText(elapsed(x)),
                            ),
                            Text(
                              'เทียบเวลามาตรฐาน: ${isOverdue == null
                                  ? '-'
                                  : isOverdue
                                  ? 'เกินเวลา'
                                  : 'ในเวลา'}',
                              style: TextStyle(
                                color: isOverdue == true
                                    ? Theme.of(context).colorScheme.error
                                    : t.primaryColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
            pagination: LaooPaginationCard(
              tokens: t,
              borderless: true,
              page: current,
              pageCount: pages,
              pageSize: pageSize,
              total: filtered.length,
              onPrevious: current > 1
                  ? () => setState(() => page = current - 1)
                  : null,
              onNext: current < pages
                  ? () => setState(() => page = current + 1)
                  : null,
            ),
          );
        },
      ),
    );
  }
}
