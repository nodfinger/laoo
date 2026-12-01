import 'package:flutter/material.dart';
import 'package:laoo_shared_admin_ui/laoo_shared_admin_ui.dart'
    show FilterHeightSync, filterActionHeightStyle;
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import '../../core/api/api_client.dart';
import '../../core/navigation/navigation_menu_repository.dart';
import '../../core/widgets/timed_snack_bar.dart';
import '../company/ocr/business_card_ocr_ui.dart';
import '../profile/pages/user_profile_dialog.dart'
    show userDefaultViewModeNotifier;
import '../support/presentation/widgets/support_workspace_shell.dart';

const availabilitySecurityGroups = <String, String>{
  'NETWORK': 'Network',
  'SYSTEM': 'System',
  'SECURITY': 'Security',
};
const _severityLabels = <int, String>{0: 'ปกติ', 1: 'รุนแรง', 2: 'รุนแรงมาก'};

class AvailabilitySecurityTypesPage extends StatefulWidget {
  const AvailabilitySecurityTypesPage({super.key});
  @override
  State<AvailabilitySecurityTypesPage> createState() =>
      _AvailabilitySecurityTypesPageState();
}

class _AvailabilitySecurityTypesPageState
    extends State<AvailabilitySecurityTypesPage> {
  final api = ApiClient();
  final search = TextEditingController();
  List<Map<String, dynamic>> items = [];
  String title = '', group = 'NETWORK', query = '';
  bool loading = true, canCreate = false, canEdit = false, canDelete = false;
  int page = 1;
  static const pageSize = 20;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    api.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final menu = await NavigationMenuRepository().findMenu(menuCode: '65003');
      final result = await api.get('/api/company/availability-security-types');
      if (result is! Map || result['items'] is! List) {
        throw StateError('Invalid response');
      }
      if (!mounted) return;
      setState(() {
        title = menu?.name ?? '';
        items = (result['items'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        canCreate = result['create'] == true;
        canEdit = result['edit'] == true;
        canDelete = result['delete'] == true;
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

  Future<void> edit([Map<String, dynamic>? item]) async {
    final name = TextEditingController(text: item?['name']?.toString() ?? '');
    final minutes = TextEditingController(
      text: item?['minutes']?.toString() ?? '',
    );
    final form = GlobalKey<FormState>();
    var chosenGroup = item?['group']?.toString() ?? group;
    var severity = (item?['severity'] as num?)?.toInt() ?? 0;
    var saving = false;
    final t = businessCardOcrUi(context);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, refresh) => LaooActionDialog(
          tokens: t,
          icon: Icons.edit_outlined,
          title: '$title > ${item == null ? 'เพิ่ม' : 'แก้ไข'}',
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: chosenGroup,
                  style: t.tableStyle,
                  decoration: ocrInput(context, 'กลุ่มงาน *'),
                  items: [
                    for (final e in availabilitySecurityGroups.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: saving
                      ? null
                      : (v) => refresh(() => chosenGroup = v!),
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
                  items: [
                    for (final e in _severityLabels.entries)
                      DropdownMenuItem(
                        value: e.key,
                        child: Text('${e.key} = ${e.value}'),
                      ),
                  ],
                  onChanged: saving
                      ? null
                      : (v) => refresh(() => severity = v!),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: minutes,
                  style: t.inputStyle,
                  keyboardType: TextInputType.number,
                  decoration: ocrInput(context, 'นาทีมาตรฐานดำเนินการเสร็จ *'),
                  validator: (v) {
                    final n = int.tryParse(v?.trim() ?? '');
                    return n == null || n < 1
                        ? 'กรุณาระบุจำนวนเต็มตั้งแต่ 1 นาที'
                        : null;
                  },
                ),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: saving ? null : () => Navigator.pop(dialog),
              child: const Text('ยกเลิก'),
            ),
            FilledButton.icon(
              onPressed: saving
                  ? null
                  : () async {
                      if (!form.currentState!.validate()) return;
                      refresh(() => saving = true);
                      try {
                        final body = {
                          'group': chosenGroup,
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
                        if (!dialog.mounted) return;
                        Navigator.pop(dialog);
                        await load();
                        if (mounted) {
                          showTimedSnackBar(
                            context,
                            message: 'บันทึกข้อมูลแล้ว',
                          );
                        }
                      } catch (_) {
                        if (dialog.mounted) {
                          refresh(() => saving = false);
                          showTimedSnackBar(
                            dialog,
                            message:
                                'บันทึกไม่สำเร็จ กรุณาตรวจสอบข้อมูลหรือชื่อประเภทซ้ำ',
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
        title: Row(
          children: [
            Icon(Icons.delete_outline, color: error),
            const SizedBox(width: 8),
            Expanded(
              child: Text('ยืนยันการลบข้อมูล', style: TextStyle(color: error)),
            ),
          ],
        ),
        content: Text('${item['name']}'),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: error),
            onPressed: () => Navigator.pop(d, true),
            icon: const Icon(Icons.delete_outline),
            label: const Text('ลบ'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await api.delete(
        '/api/company/availability-security-types/${item['id']}',
      );
      await load();
      if (mounted) showTimedSnackBar(context, message: 'ลบข้อมูลแล้ว');
    } catch (_) {
      if (mounted) {
        showTimedSnackBar(context, message: 'ลบข้อมูลไม่สำเร็จ', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = businessCardOcrUi(context);
    final filtered = items
        .where(
          (x) =>
              x['group'] == group &&
              '${x['name']}'.toLowerCase().contains(query.toLowerCase()),
        )
        .toList();
    final pages = filtered.isEmpty ? 1 : (filtered.length / pageSize).ceil();
    final current = page.clamp(1, pages);
    final visible = filtered
        .skip((current - 1) * pageSize)
        .take(pageSize)
        .toList();
    Widget actions(Map<String, dynamic> x, {bool card = false}) => Wrap(
      children: [
        if (canEdit)
          card
              ? TextButton.icon(
                  onPressed: () => edit(x),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('แก้ไข'),
                )
              : IconButton(
                  tooltip: 'แก้ไข',
                  onPressed: () => edit(x),
                  icon: Icon(Icons.edit_outlined, color: t.primaryColor),
                ),
        if (canDelete)
          card
              ? TextButton.icon(
                  onPressed: () => remove(x),
                  icon: Icon(
                    Icons.delete_outline,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  label: const Text('ลบ'),
                )
              : IconButton(
                  tooltip: 'ลบ',
                  onPressed: () => remove(x),
                  icon: Icon(
                    Icons.delete_outline,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
      ],
    );
    return SupportWorkspaceShell(
      pageTitle: title,
      activeMenu: 'availabilitySecurityTypes',
      menuScope: WorkspaceMenuScope.company,
      child: LayoutBuilder(
        builder: (context, box) => ValueListenableBuilder<String>(
          valueListenable: userDefaultViewModeNotifier,
          builder: (context, mode, _) {
            final cards = box.maxWidth <= 600 || mode == 'CARD';
            return LaooListWorkspace(
              tokens: t,
              caption: LaooSurfaceCard(
                tokens: t,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: WorkspacePageTitle(
                        title: title,
                        favoriteKey: '65003',
                      ),
                    ),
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
                      width: box.maxWidth < 450 ? box.maxWidth - 45 : 300,
                      child: TextField(
                        key: key,
                        controller: search,
                        decoration: ocrInput(
                          context,
                          'ค้นหาประเภทงาน',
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
                          page = 1;
                        }),
                        icon: const Icon(Icons.filter_alt_off),
                        label: const Text('ล้าง Filter'),
                      ),
                    ),
                    SizedBox(
                      width: 220,
                      child: DropdownButtonFormField<String>(
                        initialValue: group,
                        isExpanded: true,
                        style: t.tableStyle,
                        decoration: ocrInput(context, 'กลุ่มงาน'),
                        items: [
                          for (final e in availabilitySecurityGroups.entries)
                            DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            ),
                        ],
                        onChanged: (value) => setState(() {
                          group = value ?? group;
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
                  : cards
                  ? ListView.separated(
                      itemCount: visible.length,
                      separatorBuilder: (_, index) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final x = visible[i];
                        return LaooSurfaceCard(
                          tokens: t,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              actions(x, card: true),
                              Text('${x['name']}', style: t.sectionStyle),
                              Text(
                                'ระดับความรุนแรง: ${_severityLabels[(x['severity'] as num).toInt()]}',
                              ),
                              Text('นาทีมาตรฐาน: ${x['minutes']}'),
                            ],
                          ),
                        );
                      },
                    )
                  : Padding(
                      padding: const EdgeInsets.all(10),
                      child: LayoutBuilder(
                        builder: (context, c) => SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minWidth: c.maxWidth),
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
                                columns: const [
                                  DataColumn(label: Text('จัดการ')),
                                  DataColumn(label: Text('ประเภทงาน')),
                                  DataColumn(label: Text('ระดับความรุนแรง')),
                                  DataColumn(label: Text('นาทีมาตรฐาน')),
                                ],
                                rows: [
                                  for (final x in visible)
                                    DataRow(
                                      cells: [
                                        DataCell(actions(x)),
                                        DataCell(Text('${x['name']}')),
                                        DataCell(
                                          Text(
                                            _severityLabels[(x['severity']
                                                        as num)
                                                    .toInt()] ??
                                                '-',
                                          ),
                                        ),
                                        DataCell(Text('${x['minutes']}')),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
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
      ),
    );
  }
}
