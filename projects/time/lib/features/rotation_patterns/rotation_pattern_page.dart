import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';
import '../employee_schedules/employee_schedule_models.dart';
import '../employee_schedules/employee_schedule_repository.dart';
import '../schedule_groups/schedule_group_repository.dart';
import 'annual_plan_dialog.dart';
import 'rotation_pattern_models.dart';
import 'rotation_pattern_repository.dart';
import 'rotation_pattern_edit_dialog.dart';
import 'annual_calendar.dart';
import 'period_split_dialog.dart';
import 'shift_change_history.dart';
import 'weekly_roster_dialog.dart';
import 'fixed_weekly_group_dialog.dart';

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
  bool canChangeEmployeeShift = false;
  bool canAssignGroups = false;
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
      try {
        final scheduleActions = await EmployeeScheduleRepository(api).actions();
        if (mounted) {
          setState(() {
            canChangeEmployeeShift =
                scheduleActions.view &&
                scheduleActions.edit &&
                scheduleActions.screenType == 1;
          });
        }
        final groupActions = await ScheduleGroupRepository(api).actions();
        if (mounted) {
          setState(() {
            canAssignGroups =
                canChangeEmployeeShift &&
                groupActions.view &&
                groupActions.edit &&
                groupActions.screenType == 1;
          });
        }
      } catch (_) {
        if (mounted) notice('ไม่สามารถตรวจสอบสิทธิ์เปลี่ยนกะเฉพาะวัน', true);
      }
      if (mounted) setState(() => canPlan = a.create && a.screenType == 1);
    } catch (e) {
      notice(timeErrorText(e), true);
      if (mounted) setState(() => loading = false);
    }
  }

  Future<int?> searchScheduleOption(
    BuildContext context,
    String label,
    List<ScheduleOption> items,
  ) {
    var query = '';
    return showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setSearchState) {
          final matches = items
              .where(
                (item) => item.name.toLowerCase().contains(query.toLowerCase()),
              )
              .toList();
          return TimeActionDialog(
            icon: Icons.search,
            title: 'ค้นหา$label',
            content: SizedBox(
              width: 420,
              height: 360,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'ค้นหา$label',
                      prefixIcon: const Icon(Icons.search),
                    ),
                    onChanged: (value) =>
                        setSearchState(() => query = value.trim()),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: matches.isEmpty
                        ? const Center(child: Text('ไม่พบข้อมูล'))
                        : ListView(
                            children: [
                              for (final item in matches)
                                Column(
                                  children: [
                                    ListTile(
                                      title: Text(item.name),
                                      onTap: () =>
                                          Navigator.pop(dialogContext, item.id),
                                    ),
                                    Divider(
                                      height: 1,
                                      thickness: 0.6,
                                      color: Theme.of(context).dividerColor,
                                    ),
                                  ],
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

  Future<void> changeEmployeeShift() async {
    final scheduleRepo = EmployeeScheduleRepository(api);
    try {
      final options = await scheduleRepo.lookups();
      if (!mounted) return;
      int? employee;
      int? shift;
      int? department = options.departments.firstOrNull?.id;
      var employees = department == null
          ? options.employees
          : (await scheduleRepo.lookups(departmentId: department)).employees;
      if (!mounted) return;
      bool loadingEmployees = false;
      bool off = false;
      bool saving = false;
      var date = DateUtils.dateOnly(DateTime.now());
      var reason = '';
      final formKey = GlobalKey<FormState>();
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => TimeActionDialog(
            icon: Icons.edit_calendar_outlined,
            title: 'เปลี่ยนกะเฉพาะวัน',
            maxWidth: 1450,
            content: Theme(
              data: Theme.of(dialogContext).copyWith(
                inputDecorationTheme: Theme.of(dialogContext)
                    .inputDecorationTheme
                    .copyWith(
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(4),
                        borderSide: BorderSide(
                          color: Theme.of(dialogContext).dividerColor,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(4),
                        borderSide: BorderSide(
                          color: timeUiTokens.primaryColor,
                        ),
                      ),
                      labelStyle: TextStyle(
                        color: timeUiTokens.primaryColor,
                        fontSize: 18,
                      ),
                      floatingLabelStyle: TextStyle(
                        color: timeUiTokens.primaryColor,
                        fontSize: 18,
                      ),
                    ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final history = SizedBox(
                    height: 560,
                    child: ShiftChangeHistory(
                      searchOption: searchScheduleOption,
                      repo: scheduleRepo,
                      options: options,
                    ),
                  );
                  final form = SizedBox(
                    width: constraints.maxWidth < 330
                        ? constraints.maxWidth
                        : 330,
                    height: 560,
                    child: SingleChildScrollView(
                      child: Form(
                        key: formKey,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'เลือกพนักงานและวันที่ต้องการเปลี่ยนกะ วันอื่นใช้ตารางเดิม หากกะข้ามเที่ยงคืน ให้เลือกวันที่เริ่มกะ',
                            ),
                            SizedBox(
                              height: timeUiTokens.popupFieldSpacing + 8,
                            ),
                            DropdownButtonFormField<int>(
                              key: ValueKey(('department', department)),
                              initialValue: department,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: 'แผนก',
                                suffixIcon: IconButton(
                                  tooltip: 'ค้นหาแผนก',
                                  icon: const Icon(Icons.search),
                                  onPressed: loadingEmployees
                                      ? null
                                      : () async {
                                          final selected =
                                              await searchScheduleOption(
                                                dialogContext,
                                                'แผนก',
                                                options.departments,
                                              );
                                          if (selected == null) return;
                                          setDialogState(() {
                                            department = selected;
                                            employee = null;
                                            loadingEmployees = true;
                                          });
                                          try {
                                            final filtered = await scheduleRepo
                                                .lookups(
                                                  departmentId: selected,
                                                  workDate: date,
                                                );
                                            if (dialogContext.mounted)
                                              setDialogState(() {
                                                employees = filtered.employees;
                                                loadingEmployees = false;
                                              });
                                          } catch (e) {
                                            if (dialogContext.mounted) {
                                              setDialogState(() {
                                                employees = [];
                                                loadingEmployees = false;
                                              });
                                              notice(timeErrorText(e), true);
                                            }
                                          }
                                        },
                                ),
                              ),
                              items: [
                                const DropdownMenuItem<int>(
                                  value: null,
                                  child: Text('ทุกแผนก'),
                                ),
                                for (final item in options.departments)
                                  DropdownMenuItem(
                                    value: item.id,
                                    child: Text(
                                      item.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: loadingEmployees
                                  ? null
                                  : (value) async {
                                      setDialogState(() {
                                        department = value;
                                        employee = null;
                                        loadingEmployees = true;
                                      });
                                      try {
                                        final filtered = await scheduleRepo
                                            .lookups(
                                              departmentId: value,
                                              workDate: date,
                                            );
                                        if (dialogContext.mounted)
                                          setDialogState(() {
                                            employees = filtered.employees;
                                            loadingEmployees = false;
                                          });
                                      } catch (e) {
                                        if (dialogContext.mounted) {
                                          setDialogState(() {
                                            employees = [];
                                            loadingEmployees = false;
                                          });
                                          notice(timeErrorText(e), true);
                                        }
                                      }
                                    },
                            ),
                            SizedBox(
                              height: timeUiTokens.popupFieldSpacing + 8,
                            ),
                            DropdownButtonFormField<int>(
                              initialValue: employee,
                              isExpanded: true,
                              key: ValueKey(('employee', employee)),
                              decoration: InputDecoration(
                                labelText: 'พนักงาน *',
                                suffixIcon: IconButton(
                                  tooltip: 'ค้นหาพนักงาน',
                                  icon: const Icon(Icons.search),
                                  onPressed: loadingEmployees
                                      ? null
                                      : () async {
                                          final selected =
                                              await searchScheduleOption(
                                                dialogContext,
                                                'พนักงาน',
                                                employees,
                                              );
                                          if (selected != null)
                                            setDialogState(
                                              () => employee = selected,
                                            );
                                        },
                                ),
                              ),
                              items: [
                                for (final item in employees)
                                  DropdownMenuItem(
                                    value: item.id,
                                    child: Text(
                                      item.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              validator: (value) =>
                                  value == null ? 'กรุณาเลือกพนักงาน' : null,
                              onChanged: (value) =>
                                  setDialogState(() => employee = value),
                            ),
                            SizedBox(
                              height: timeUiTokens.popupFieldSpacing + 8,
                            ),
                            InkWell(
                              onTap: loadingEmployees || saving
                                  ? null
                                  : () async {
                                      final picked = await showDatePicker(
                                        context: dialogContext,
                                        initialDate: date,
                                        firstDate: DateUtils.dateOnly(
                                          DateTime.now(),
                                        ),
                                        lastDate: DateTime(
                                          DateTime.now().year + 5,
                                          12,
                                          31,
                                        ),
                                        builder: (context, child) => Theme(
                                          data: Theme.of(context).copyWith(
                                            datePickerTheme: Theme.of(context)
                                                .datePickerTheme
                                                .copyWith(
                                                  backgroundColor: Colors.white,
                                                ),
                                          ),
                                          child: child!,
                                        ),
                                      );
                                      if (picked == null ||
                                          !dialogContext.mounted)
                                        return;
                                      setDialogState(() {
                                        date = picked;
                                        employee = null;
                                        loadingEmployees = true;
                                        employees = [];
                                      });
                                      try {
                                        final options = await scheduleRepo
                                            .lookups(
                                              departmentId: department,
                                              workDate: date,
                                            );
                                        if (dialogContext.mounted)
                                          setDialogState(() {
                                            employees = options.employees;
                                            if (!employees.any(
                                              (item) => item.id == employee,
                                            ))
                                              employee = null;
                                          });
                                      } catch (e) {
                                        employee = null;
                                        if (dialogContext.mounted)
                                          notice(timeErrorText(e), true);
                                      } finally {
                                        if (dialogContext.mounted)
                                          setDialogState(
                                            () => loadingEmployees = false,
                                          );
                                      }
                                    },
                              child: InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: 'วันที่เปลี่ยนกะ *',
                                  suffixIcon: Icon(
                                    Icons.calendar_month_outlined,
                                  ),
                                ),
                                child: Text(dateText(date)),
                              ),
                            ),
                            SizedBox(
                              height: timeUiTokens.popupFieldSpacing + 8,
                            ),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('กำหนดเป็นวันหยุด'),
                              value: off,
                              onChanged: (value) =>
                                  setDialogState(() => off = value ?? false),
                            ),
                            if (!off)
                              DropdownButtonFormField<int>(
                                initialValue: shift,
                                isExpanded: true,
                                key: ValueKey(('shift', shift)),
                                decoration: InputDecoration(
                                  labelText: 'กะใหม่ *',
                                  suffixIcon: IconButton(
                                    tooltip: 'ค้นหากะทำงาน',
                                    icon: const Icon(Icons.search),
                                    onPressed: () async {
                                      final selected =
                                          await searchScheduleOption(
                                            dialogContext,
                                            'กะทำงาน',
                                            options.shifts,
                                          );
                                      if (selected != null)
                                        setDialogState(() => shift = selected);
                                    },
                                  ),
                                ),
                                items: [
                                  for (final item in options.shifts)
                                    DropdownMenuItem(
                                      value: item.id,
                                      child: Text(
                                        item.name,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                validator: (value) =>
                                    value == null ? 'กรุณาเลือกกะใหม่' : null,
                                onChanged: (value) =>
                                    setDialogState(() => shift = value),
                              ),
                            SizedBox(
                              height: timeUiTokens.popupFieldSpacing + 8,
                            ),
                            TextFormField(
                              maxLines: 3,
                              decoration: const InputDecoration(
                                labelText: 'เหตุผล',
                              ),
                              onChanged: (value) => reason = value,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                  if (constraints.maxWidth < 800) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [history, const SizedBox(height: 24), form],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: history),
                      const SizedBox(width: 16),
                      form,
                      const SizedBox(width: 16),
                    ],
                  );
                },
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('ยกเลิก'),
              ),
              FilledButton.icon(
                onPressed: saving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setDialogState(() => saving = true);
                        try {
                          await scheduleRepo.override(
                            employeeId: employee!,
                            date: date,
                            dayOff: off,
                            shiftId: shift,
                            reason: reason,
                          );
                          if (!dialogContext.mounted) return;
                          Navigator.pop(dialogContext);
                          notice(
                            'บันทึกตารางเฉพาะวันที่ ${dateText(date)} สำเร็จ',
                            false,
                          );
                        } catch (e) {
                          if (!dialogContext.mounted) return;
                          setDialogState(() => saving = false);
                          await showDialog<void>(
                            context: dialogContext,
                            builder: (errorContext) => TimeActionDialog(
                              icon: Icons.error_outline,
                              title: 'บันทึกข้อมูลไม่สำเร็จ',
                              destructive: true,
                              content: Text(
                                '${timeErrorText(e)}\n\nกรุณาตรวจสอบพนักงาน วันที่ กะ และเหตุผล แล้วลองอีกครั้ง',
                              ),
                              actions: [
                                OutlinedButton(
                                  onPressed: () => Navigator.pop(errorContext),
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
    } catch (e) {
      notice(timeErrorText(e), true);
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

  Future<void> renamePattern(RotationPattern item) async {
    if (!canEdit || item.id == null) return;
    var name = '';
    var saving = false;
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (c, set) => TimeActionDialog(
          icon: Icons.edit_outlined,
          title: 'แก้ไขชื่อรอบการลงเวลา',
          content: SizedBox(
            width: 480,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InputDecorator(
                    decoration: const InputDecoration(labelText: 'ชื่อเดิม'),
                    child: Text(item.name),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    autofocus: true,
                    maxLength: 150,
                    decoration: const InputDecoration(labelText: 'ชื่อใหม่ *'),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'กรุณาระบุชื่อใหม่'
                        : null,
                    onChanged: (value) => name = value,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving
                  ? null
                  : () => Navigator.pop(dialogContext, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton.icon(
              onPressed: saving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      set(() => saving = true);
                      try {
                        await repo.rename(item, name.trim());
                        if (dialogContext.mounted)
                          Navigator.pop(dialogContext, true);
                      } catch (e) {
                        if (!dialogContext.mounted) return;
                        await showDialog<void>(
                          context: dialogContext,
                          builder: (errorContext) => TimeActionDialog(
                            icon: Icons.error_outline,
                            title: 'บันทึกข้อมูลไม่สำเร็จ',
                            destructive: true,
                            content: Text(
                              '${timeErrorText(e)}\n\nกรุณาตรวจสอบชื่อหรือโหลดรายการใหม่ แล้วลองอีกครั้ง',
                            ),
                            actions: [
                              OutlinedButton(
                                onPressed: () => Navigator.pop(errorContext),
                                child: const Text('ปิด'),
                              ),
                            ],
                          ),
                        );
                      } finally {
                        if (dialogContext.mounted) set(() => saving = false);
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
      await load(page: data.page);
      notice('แก้ไขชื่อรอบสำเร็จ', false);
    }
  }

  bool hasPeriods(RotationPattern x) =>
      x.ruleCode == 'INTERVAL' || x.ruleCode == 'MONTHLY';

  Future<void> assignFixedGroups(RotationPattern item) async {
    try {
      final repository = EmployeeScheduleRepository(api);
      final results = await Future.wait([
        repo.get(item.id!),
        repository.lookups(),
      ]);
      if (!mounted) return;
      final saved = await showDialog<bool>(
        context: context,
        builder: (_) => FixedWeeklyGroupDialog(
          pattern: results[0] as RotationPattern,
          options: results[1] as ScheduleLookups,
          repository: repository,
        ),
      );
      if (saved == true && mounted) notice('กำหนดรอบให้กลุ่มสำเร็จ', false);
    } catch (e) {
      notice(timeErrorText(e), true);
    }
  }

  Future<void> showPeriods(RotationPattern item) async {
    try {
      final results = await Future.wait([
        repo.get(item.id!),
        repo.annualYears(item.id!),
      ]);
      final pattern = results[0] as RotationPattern;
      final years = results[1] as List<Map<String, dynamic>>;
      final yearInfo = years.where((x) => x['id'] == item.id).firstOrNull;
      final first = DateTime.tryParse(yearInfo?['firstDate']?.toString() ?? '');
      if (first == null ||
          pattern.ruleAnchor == null ||
          item.scheduleYear == null ||
          pattern.days.isEmpty) {
        throw StateError(
          'ข้อมูลช่วงวันที่หรือรูปแบบไม่ครบ กรุณาตรวจสอบข้อมูลรอบที่บันทึกไว้',
        );
      }
      final starts = pattern.ruleCode == 'MONTHLY'
          ? (pattern.ruleBoundaries ?? '')
                .split(',')
                .map((s) => int.tryParse(s.trim()))
                .toList()
          : <int?>[1];
      if (starts.any((x) => x == null) ||
          (pattern.ruleCode == 'INTERVAL' && pattern.ruleInterval == null)) {
        throw StateError('ข้อมูลรูปแบบรอบไม่ครบ กรุณาตรวจสอบการกำหนดรอบ');
      }
      final spans = rotationSpans(
        year: item.scheduleYear!,
        anchor: pattern.ruleAnchor!,
        rule: pattern.ruleCode == 'INTERVAL'
            ? CalendarRule.interval
            : CalendarRule.monthly,
        interval: pattern.ruleInterval ?? 7,
        monthlyStarts: starts.cast<int>(),
      );
      final firstDay = calendarDay(first);
      final lastDay = firstDay.add(Duration(days: pattern.days.length - 1));
      final rows = spans
          .where((s) => !s.end.isBefore(firstDay) && !s.start.isAfter(lastDay))
          .toList();
      final info =
          await api.get(
                '${RotationPatternRepository.path}/${item.id}/period-counts',
              )
              as Map;
      final counts = Map<String, int>.from(info['counts'] as Map);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (c) => PeriodSplitDialog(
          repo: repo,
          id: item.id!,
          caption: '${item.name} ? ${item.ruleName} ? ${item.scheduleYear}',
          periods: [
            for (final row in rows)
              (
                start: row.start.isBefore(firstDay) ? firstDay : row.start,
                end: row.end.isAfter(lastDay) ? lastDay : row.end,
              ),
          ],
          counts: counts,
          shifts: shifts,
          editable: info['editable'] == true && item.active,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => TimeActionDialog(
          icon: Icons.error_outline,
          title: 'ไม่สามารถแสดงช่วงวันที่',
          destructive: true,
          content: Text(
            '${timeErrorText(e)}\nกรุณาตรวจสอบข้อมูลรอบแล้วลองใหม่',
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('ปิด'),
            ),
          ],
        ),
      );
    }
  }

  Widget _table() => LaooWorkspaceDataTable(
    tokens: timeUiTokens.workspace,
    headingRowColor: WidgetStatePropertyAll(
      timeUiTokens.primaryColor.withValues(alpha: .10),
    ),
    columns: const [
      LaooWorkspaceTableColumns.id,
      DataColumn(label: Text('จัดการ'), columnWidth: FixedColumnWidth(160)),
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
                  if (hasPeriods(data.items[index]))
                    IconButton(
                      tooltip: 'ดูช่วงวันที่',
                      onPressed: () => showPeriods(data.items[index]),
                      icon: const Icon(Icons.calendar_month_outlined),
                    ),
                  if (data.items[index].ruleCode == 'WEEKLY' &&
                      canEdit &&
                      canAssignGroups)
                    IconButton(
                      tooltip: 'กำหนดกลุ่ม',
                      onPressed: () => assignFixedGroups(data.items[index]),
                      icon: const Icon(Icons.group_add_outlined),
                    ),
                ],
              ),
            ),
            DataCell(
              InkWell(
                onTap: canEdit ? () => renamePattern(data.items[index]) : null,
                child: Text(
                  data.items[index].name,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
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
                        IconButton(
                          tooltip: 'คู่มือการใช้งาน',
                          style: IconButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4),
                            ),
                            foregroundColor: timeUiTokens.primaryColor,
                          ),
                          icon: const Icon(Icons.menu_book_outlined),
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (dialogContext) => TimeActionDialog(
                              icon: Icons.menu_book_outlined,
                              title: 'อธิบายความหมาย',
                              maxWidth: 620,
                              content: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (final item in <(String, String, String)>[
                                    (
                                      'จัดเวร',
                                      'ระบบแสดงเฉพาะพนักงานในกลุ่มตารางทำงานประเภทเข้าเวร โดยพนักงานกลุ่มนี้จะไม่แสดงในการกำหนดรอบการลงเวลาประเภทอื่น',
                                      'เหมาะสำหรับพนักงานที่เวลาทำงานไม่แน่นอน เช่น รปภ. วันที่ 01/01/2026 เข้ากะเช้า และวันที่ 02/01/2026 เข้ากะบ่าย',
                                    ),
                                    (
                                      'เปลี่ยนกะเฉพาะวัน',
                                      'กำหนดกะใหม่หรือวันหยุดให้พนักงานในวันที่เลือก พร้อมดูประวัติการเปลี่ยนกะ',
                                      'เหมาะสำหรับการเปลี่ยนเวลาทำงานบางวัน เช่น ปกติเข้ากะเช้า แต่วันที่ 01/01/2026 ย้ายมาเข้ากะบ่าย',
                                    ),
                                    (
                                      'รูปปฏิทินที่รายการ',
                                      'แสดงช่วงวันที่ของรอบการลงเวลา และกำหนดกะของแต่ละกลุ่มในแต่ละช่วงวันที่ สำหรับรอบสลับทุก N วันและช่วงวันที่ประจำเดือน',
                                      'เหมาะสำหรับโรงงาน โรงพยาบาล หรือองค์กรที่หมุนเวียนกะตามรอบ เช่น ทุก 15 วัน หรือทุกวันที่ 5 และ 20',
                                    ),
                                  ]) ...[
                                    Row(
                                      children: [
                                        if (item.$1 ==
                                            'รูปปฏิทินที่รายการ') ...[
                                          Icon(
                                            Icons.calendar_month_outlined,
                                            color: timeUiTokens.primaryColor,
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                        ],
                                        Expanded(
                                          child: Text(
                                            item.$1,
                                            style: Theme.of(dialogContext)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  color:
                                                      timeUiTokens.primaryColor,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(item.$2),
                                    const SizedBox(height: 6),
                                    Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text: 'เหมาะสำหรับ',
                                            style: TextStyle(
                                              color: timeUiTokens.primaryColor,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          TextSpan(
                                            text: item.$3.substring(
                                              'เหมาะสำหรับ'.length,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    const Divider(thickness: 0.6),
                                    const SizedBox(height: 12),
                                  ],
                                ],
                              ),
                              actions: [
                                OutlinedButton(
                                  onPressed: () => Navigator.pop(dialogContext),
                                  child: const Text('ปิด'),
                                ),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(width: timeUiTokens.itemSpacing),
                        if (canChangeEmployeeShift) ...[
                          SizedBox(
                            height: 48,
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.calendar_view_week),
                              label: const Text(
                                'จัดเวร-กลุ่มตารางทำงานแบบเข้าเวร',
                              ),
                              onPressed: () => showDialog<void>(
                                context: context,
                                barrierDismissible: false,
                                builder: (_) => WeeklyRosterDialog(
                                  repository: EmployeeScheduleRepository(api),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: timeUiTokens.itemSpacing),
                          SizedBox(
                            height: 48,
                            child: OutlinedButton.icon(
                              onPressed: changeEmployeeShift,
                              icon: const Icon(Icons.edit_calendar_outlined),
                              label: const Text('เปลี่ยนกะเฉพาะวัน'),
                            ),
                          ),
                          SizedBox(width: timeUiTokens.itemSpacing),
                        ],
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
                                  title: InkWell(
                                    onTap: canEdit
                                        ? () => renamePattern(x)
                                        : null,
                                    child: Text(x.name),
                                  ),
                                  subtitle: Text(
                                    'ปี: ${x.scheduleYear ?? '-'} · รูปแบบ: ${x.ruleName} · เริ่มนับ: ${dateText(x.ruleAnchor)} · ช่วง: ${spanText(x)}\nผู้แก้ล่าสุด: ${x.updatedBy ?? '-'} · ${updatedText(x.updatedAt)}',
                                  ),
                                  trailing:
                                      canEdit || canDelete || hasPeriods(x)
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
                                            if (hasPeriods(x))
                                              IconButton(
                                                tooltip: 'ดูช่วงวันที่',
                                                onPressed: () => showPeriods(x),
                                                icon: const Icon(
                                                  Icons.calendar_month_outlined,
                                                ),
                                              ),
                                            if (x.ruleCode == 'WEEKLY' &&
                                                canEdit &&
                                                canAssignGroups)
                                              IconButton(
                                                tooltip: 'กำหนดกลุ่ม',
                                                onPressed: () =>
                                                    assignFixedGroups(x),
                                                icon: const Icon(
                                                  Icons.group_add_outlined,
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
