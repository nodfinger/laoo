import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';
import '../employee_schedules/employee_schedule_models.dart';
import 'annual_plan_dialog.dart';
import 'rotation_pattern_models.dart';
import 'rotation_pattern_repository.dart';
import 'rotation_pattern_edit_dialog.dart';

class RotationPatternPage extends StatefulWidget {
  const RotationPatternPage({super.key});
  @override
  State<RotationPatternPage> createState() => _State();
}

class _State extends State<RotationPatternPage> {
  final search = TextEditingController();
  final currentYear = DateTime.now().year;
  late int? year = currentYear;
  final yearFilterKey = GlobalKey<FormFieldState<int>>();
  bool? active = true;
  String? ruleCode;
  String dateText(DateTime? d) => d == null
      ? '-'
      : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  String updatedText(DateTime? d) => d == null
      ? '-'
      : '${dateText(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  String spanText(RotationPattern x) => x.ruleCode == 'INTERVAL'
      ? '${x.ruleInterval ?? '-'} วัน'
      : (x.ruleBoundaries ?? '-');
  late final JsonApiClient api;
  late final RotationPatternRepository repo;
  RotationActions? actions;
  List<ShiftOption> shifts = [];
  RotationResult data = const RotationResult(
    total: 0,
    page: 1,
    pageSize: 30,
    items: [],
  );
  bool loading = true;
  bool cards = false;
  bool canPlan = false;
  String? message;
  bool error = false;
  bool get canCreate => actions?.screenType == 1 && actions?.create == true;
  bool get canEdit => actions?.screenType == 1 && actions?.edit == true;
  bool get canDelete => actions?.screenType == 1 && actions?.delete == true;
  @override
  void initState() {
    super.initState();
    api = createTimeApiClient();
    repo = RotationPatternRepository(api);
    init();
  }

  @override
  void dispose() {
    search.dispose();
    disposeTimeApiClient(api);
    super.dispose();
  }

  void notice(String s, bool e) {
    if (mounted) {
      setState(() {
        message = s;
        error = e;
      });
    }
  }

  Future<void> init() async {
    try {
      final values = await Future.wait([repo.actions(), repo.shifts()]);
      final a = values[0] as RotationActions;
      if (!a.view) throw StateError('ไม่มีสิทธิ์ดูข้อมูลหน้าจอนี้');
      if (!mounted) return;
      setState(() {
        actions = a;
        shifts = values[1] as List<ShiftOption>;
      });
      await load();
      if (mounted) setState(() => canPlan = a.create && a.screenType == 1);
    } catch (e) {
      notice(timeErrorText(e), true);
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> annualPlan() async {
    try {
      final options = ScheduleLookups(
        employees: const [],
        groups: const [],
        patterns: const [],
        shifts: [
          for (final shift in shifts)
            ScheduleOption(shift.id, shift.code, shift.name),
        ],
      );
      if (!mounted) return;
      if (options.shifts.isEmpty) {
        notice('กรุณากำหนดกะทำงานก่อนสร้างตาราง', true);
        return;
      }
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            AnnualPlanDialog(api: api, lookups: options, canDelete: canDelete),
      );
      if (saved == true && mounted) {
        await load();
        notice('อัปเดตข้อมูลรอบรายปีแล้ว', false);
      }
    } catch (e) {
      notice(timeErrorText(e), true);
    }
  }

  Future<void> load({int page = 1}) async {
    setState(() => loading = true);
    try {
      final x = await repo.list(
        page: page,
        pageSize: timePageSize,
        search: search.text,
        active: active,
        ruleCode: ruleCode,
        year: year,
      );
      if (mounted) setState(() => data = x);
    } catch (e) {
      notice(timeErrorText(e), true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> edit([RotationPattern? row]) async {
    if (row == null ? !canCreate : !canEdit) return;
    var x = RotationPattern.empty();
    if (row == null) x.code = 'ROT-${DateTime.now().microsecondsSinceEpoch}';
    if (row != null) {
      try {
        x = await repo.get(row.id!);
      } catch (e) {
        notice(timeErrorText(e), true);
        return;
      }
    }
    final years = await repo.annualYears(x.id!);
    final selected = years.where((y) => y['id'] == x.id).firstOrNull;
    final start = DateTime.tryParse(selected?['firstDate']?.toString() ?? '');
    if (!mounted) return;
    if (start == null) {
      notice('ไม่พบวันที่ต้นฉบับของรอบ กรุณาตรวจสอบข้อมูล', true);
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => selected?['isAnnual'] != true
          ? RotationPatternEditDialog(
              value: x,
              shifts: shifts,
              repo: repo,
              canDelete: canDelete,
            )
          : AnnualPlanDialog(
              api: api,
              lookups: ScheduleLookups(
                employees: [],
                groups: [],
                patterns: [],
                shifts: [
                  for (final s in shifts) ScheduleOption(s.id, s.code, s.name),
                ],
              ),
              canDelete: false,
              editValue: x,
              scheduleStart: start,
            ),
    );
    if (saved == true && mounted) {
      await load(page: data.page);
      notice('อัปเดตข้อมูลสำเร็จ', false);
    }
  }

  Future<void> remove(RotationPattern x) async {
    if (!canDelete) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => TimeDeleteDialog(itemLabel: x.name),
    );
    if (ok == true && mounted) {
      try {
        await repo.delete(x);
        await load(
          page: data.items.length == 1 && data.page > 1
              ? data.page - 1
              : data.page,
        );
        notice('ลบข้อมูลสำเร็จ', false);
      } catch (e) {
        notice(timeErrorText(e), true);
      }
    }
  }

  Widget _table() => LaooWorkspaceDataTable(
    tokens: timeUiTokens.workspace,
    headingRowColor: WidgetStatePropertyAll(
      timeUiTokens.primaryColor.withValues(alpha: .10),
    ),
    columns: const [
      LaooWorkspaceTableColumns.id,
      DataColumn(label: Text('จัดการ'), columnWidth: FixedColumnWidth(112)),
      DataColumn(label: Text('ชื่อรูปแบบ'), columnWidth: FixedColumnWidth(260)),
      DataColumn(label: Text('ปี')),
      DataColumn(label: Text('รูปแบบ')),
      DataColumn(label: Text('เริ่มนับ')),
      DataColumn(label: Text('ช่วง')),
      DataColumn(label: Text('ผู้แก้ล่าสุด')),
      DataColumn(label: Text('วันที่-เวลาแก้ไข')),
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
                    IconButton(
                      tooltip: 'แก้ไข',
                      onPressed: () => edit(data.items[index]),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  if (canDelete)
                    IconButton(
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
            DataCell(
              Text(data.items[index].name, overflow: TextOverflow.ellipsis),
            ),
            DataCell(Text('${data.items[index].scheduleYear ?? '-'}')),
            DataCell(Text(data.items[index].ruleName)),
            DataCell(Text(dateText(data.items[index].ruleAnchor))),
            DataCell(Text(spanText(data.items[index]))),
            DataCell(Text(data.items[index].updatedBy ?? '-')),
            DataCell(Text(updatedText(data.items[index].updatedAt))),
            DataCell(Text(data.items[index].active ? 'ใช้งาน' : 'ไม่ใช้งาน')),
          ],
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final caption = actions?.caption ?? 'รูปแบบหมุนกะ';
    return buildTimeWorkspaceShell(
      pageTitle: caption,
      activeMenu: TimeMenuCodes.rotationPatterns,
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
                    menuCode: TimeMenuCodes.rotationPatterns,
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
                              onPressed: canPlan ? annualPlan : null,
                              icon: const Icon(Icons.add),
                              label: const Text('เพิ่ม'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(height: timeUiTokens.itemSpacing),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: timeUiTokens.cardPadding,
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          SizedBox(
                            width: 320,
                            child: TextField(
                              controller: search,
                              decoration: const InputDecoration(
                                labelText: 'ค้นหาชื่อ',
                                prefixIcon: Icon(Icons.search),
                              ),
                              onSubmitted: (_) => load(),
                            ),
                          ),
                          SizedBox(
                            width: 120,
                            child: DropdownButtonFormField<int>(
                              key: yearFilterKey,
                              initialValue: year,
                              decoration: const InputDecoration(
                                labelText: 'ปี',
                              ),
                              items: [
                                const DropdownMenuItem<int>(
                                  child: Text('ทั้งหมด'),
                                ),
                                for (
                                  var option = currentYear + 10;
                                  option >= currentYear - 10;
                                  option--
                                )
                                  DropdownMenuItem(
                                    value: option,
                                    child: Text('$option'),
                                  ),
                              ],
                              onChanged: (value) =>
                                  setState(() => year = value),
                            ),
                          ),
                          SizedBox(
                            width: 200,
                            child: DropdownButtonFormField<bool?>(
                              initialValue: active,
                              decoration: const InputDecoration(
                                labelText: 'สถานะ',
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: null,
                                  child: Text('ทั้งหมด'),
                                ),
                                DropdownMenuItem(
                                  value: true,
                                  child: Text('ใช้งาน'),
                                ),
                                DropdownMenuItem(
                                  value: false,
                                  child: Text('ไม่ใช้งาน'),
                                ),
                              ],
                              onChanged: (value) =>
                                  setState(() => active = value),
                            ),
                          ),
                          SizedBox(
                            width: 220,
                            child: DropdownButtonFormField<String>(
                              initialValue: ruleCode,
                              decoration: const InputDecoration(
                                labelText: 'รูปแบบ',
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: null,
                                  child: Text('ทั้งหมด'),
                                ),
                                DropdownMenuItem(
                                  value: 'WEEKLY',
                                  child: Text('ประจำสัปดาห์'),
                                ),
                                DropdownMenuItem(
                                  value: 'INTERVAL',
                                  child: Text('สลับทุก N วัน'),
                                ),
                                DropdownMenuItem(
                                  value: 'MONTHLY',
                                  child: Text('ช่วงวันที่ประจำเดือน'),
                                ),
                              ],
                              onChanged: (v) => setState(() => ruleCode = v),
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: () => load(),
                            icon: const Icon(Icons.search),
                            label: const Text('ค้นหา'),
                          ),
                          OutlinedButton(
                            onPressed: () {
                              search.clear();
                              yearFilterKey.currentState?.didChange(
                                currentYear,
                              );
                              setState(() {
                                year = currentYear;
                                active = true;
                                ruleCode = null;
                              });
                              load();
                            },
                            child: const Text('ล้าง Filter'),
                          ),
                        ],
                      ),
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
                                  title: Text(x.name),
                                  subtitle: Text(
                                    'ปี: ${x.scheduleYear ?? '-'} · รูปแบบ: ${x.ruleName} · เริ่มนับ: ${dateText(x.ruleAnchor)} · ช่วง: ${spanText(x)}\nผู้แก้ล่าสุด: ${x.updatedBy ?? '-'} · ${updatedText(x.updatedAt)}',
                                  ),
                                  trailing: canEdit || canDelete
                                      ? Wrap(
                                          children: [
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
