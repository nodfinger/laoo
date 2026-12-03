import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';
import 'schedule_group_models.dart';
import 'group_rotation_widgets.dart';
import 'schedule_group_repository.dart';
import '../employee_schedules/employee_schedule_repository.dart';
import '../employee_schedules/employee_schedule_models.dart';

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
  bool canRotate = false;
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
      try {
        final rotationActions = await EmployeeScheduleRepository(api).actions();
        if (mounted)
          setState(
            () => canRotate = rotationActions.view && rotationActions.edit,
          );
      } catch (_) {
        if (mounted) setState(() => canRotate = false);
      }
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

  Widget groupName(ScheduleGroup group) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    runSpacing: 4,
    children: [
      InkWell(
        onTap: canEdit ? () => edit(group) : null,
        child: Text(group.name),
      ),
      if (group.isFixedWeekly)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: timeUiTokens.primaryColor.withAlpha(30),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            'คงที่',
            style: TextStyle(color: timeUiTokens.primaryColor),
          ),
        ),
      if (group.isOnDuty)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: timeUiTokens.primaryColor.withAlpha(30),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            'เข้าเวร',
            style: TextStyle(color: timeUiTokens.primaryColor),
          ),
        ),
    ],
  );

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
            isOnDuty: source.isOnDuty,
            isFixedWeekly: source.isFixedWeekly,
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
              Wrap(
                spacing: 24,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      StatefulBuilder(
                        builder: (c, set) => Checkbox(
                          value: x.active,
                          activeColor: timeUiTokens.primaryColor,
                          onChanged: (v) => set(() => x.active = v ?? false),
                        ),
                      ),
                      const Text('สถานะใช้งาน'),
                    ],
                  ),
                  StatefulBuilder(
                    builder: (context, set) => Wrap(
                      spacing: 24,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Checkbox(
                              value: x.isOnDuty,
                              activeColor: timeUiTokens.primaryColor,
                              onChanged: (value) => set(() {
                                x.isOnDuty = value ?? false;
                                if (x.isOnDuty) x.isFixedWeekly = false;
                              }),
                            ),
                            const Text('เข้าเวร'),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Checkbox(
                              value: x.isFixedWeekly,
                              activeColor: timeUiTokens.primaryColor,
                              onChanged: (value) => set(() {
                                x.isFixedWeekly = value ?? false;
                                if (x.isFixedWeekly) x.isOnDuty = false;
                              }),
                            ),
                            const Text('คงที่ประจำสัปดาห์'),
                          ],
                        ),
                      ],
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
                decoration: const InputDecoration(labelText: 'หมายเหตุ'),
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
              if (x.isOnDuty && x.isFixedWeekly) {
                ScaffoldMessenger.of(c).showSnackBar(
                  const SnackBar(content: Text('กรุณาเลือกเข้าเวรหรือคงที่ประจำสัปดาห์อย่างใดอย่างหนึ่ง')),
                );
                return;
              }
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

  Future<void> assignRotation(ScheduleGroup initialGroup) async {
    if (!canEdit || !canRotate || initialGroup.id == null) return;
    try {
      final options = await EmployeeScheduleRepository(api).lookups();
      if (!mounted) return;
      int? groupId = options.groups.any((item) => item.id == initialGroup.id)
          ? initialGroup.id
          : null;
      int? patternId;
      var anchor = DateTime.now();
      var effective = DateTime.now();
      DateTime? end;
      var rules = await GroupRotationRule.load(api, effective);
      if (!mounted) return;
      var slots = <int>[];
      var phase = 0;
      var reason = '';
      var saving = false;
      final key = GlobalKey<FormState>();
      String dateText(DateTime d) =>
          '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (c, set) {
            final rule = rules[patternId];
            final rotates = rule?.rotates == true;
            final spans = rotates ? rule!.preview(effective) : null;
            final sequence = <int>[
              for (var i = 0; i < slots.length; i++)
                slots[(i + phase) % slots.length],
            ];
            String shiftName(int id) =>
                options.shifts.where((s) => s.id == id).firstOrNull?.name ??
                'กะที่เลิกใช้งาน';
            Future<void> pickDate(String field) async {
              final today = DateTime.now();
              final chosen = await showDatePicker(
                context: c,
                initialDate: field == 'anchor'
                    ? anchor
                    : field == 'end'
                    ? (end ?? effective)
                    : effective,
                firstDate: field == 'anchor'
                    ? DateTime(1900)
                    : DateTime(today.year, today.month, today.day),
                lastDate: DateTime(2100),
              );
              if (chosen != null && field == 'effective') {
                set(() => saving = true);
                try {
                  final next = await GroupRotationRule.load(api, chosen);
                  if (c.mounted)
                    set(() {
                      rules = next;
                      effective = chosen;
                      slots = [...?rules[patternId]?.sequence];
                      phase = 0;
                    });
                } catch (e) {
                  if (c.mounted)
                    await showDialog<void>(
                      context: c,
                      builder: (err) => AlertDialog(
                        title: const Text('โหลดรอบไม่สำเร็จ'),
                        content: Text(timeErrorText(e)),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(err),
                            child: const Text('ปิด'),
                          ),
                        ],
                      ),
                    );
                } finally {
                  if (c.mounted) set(() => saving = false);
                }
                return;
              }
              if (chosen != null)
                set(() {
                  if (field == 'anchor') {
                    anchor = chosen;
                  } else if (field == 'end') {
                    end = chosen;
                  } else {
                    effective = chosen;
                  }
                });
            }

            return TimeActionDialog(
              icon: Icons.autorenew,
              title: 'กำหนดรอบการลงเวลา',
              maxWidth: 600,
              content: AbsorbPointer(
                absorbing: saving,
                child: Form(
                  key: key,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DropdownButtonFormField<int>(
                        initialValue: groupId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'กลุ่มตารางทำงาน *',
                        ),
                        items: [
                          for (final item in options.groups)
                            DropdownMenuItem(
                              value: item.id,
                              child: Text(
                                item.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => set(() => groupId = v),
                        validator: (v) =>
                            v == null ? 'กรุณาเลือกกลุ่มตาราง' : null,
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<int>(
                        initialValue: patternId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'รอบการลงเวลา *',
                        ),
                        items: [
                          for (final item in options.patterns)
                            DropdownMenuItem(
                              value: item.id,
                              child: Text(
                                item.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => set(() {
                          patternId = v;
                          slots = [...?rules[v]?.sequence];
                          phase = 0;
                        }),
                        validator: (v) =>
                            v == null ? 'กรุณาเลือกรอบการลงเวลา' : null,
                      ),
                      const SizedBox(height: 16),
                      if (!rotates)
                        OutlinedButton.icon(
                          onPressed: () => pickDate('anchor'),
                          icon: const Icon(Icons.calendar_today_outlined),
                          label: Text('วันที่เริ่มนับ ${dateText(anchor)}'),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => pickDate('effective'),
                        icon: const Icon(Icons.calendar_today_outlined),
                        label: Text('วันที่เริ่มใช้ ${dateText(effective)}'),
                      ),
                      if (rotates) ...[
                        if (rule!.sequence.isEmpty) ...[
                          const Text(
                            'รอบนี้ยังไม่มีลำดับกะที่บันทึกไว้ เลือกลำดับกะที่จะใช้สำหรับกลุ่มนี้',
                          ),
                          for (var i = 0; i < slots.length; i++)
                            DropdownButtonFormField<int>(
                              key: ValueKey(('slot', i, slots[i])),
                              isExpanded: true,
                              initialValue: slots[i] == 0 ? null : slots[i],
                              decoration: InputDecoration(
                                labelText: 'กะลำดับที่ ${i + 1}',
                              ),
                              items: [
                                for (final x in options.shifts)
                                  DropdownMenuItem(
                                    value: x.id,
                                    child: Text(x.name),
                                  ),
                              ],
                              onChanged: (v) => set(() => slots[i] = v ?? 0),
                            ),
                          Wrap(
                            children: [
                              TextButton(
                                onPressed: slots.length < 4
                                    ? () => set(() => slots.add(0))
                                    : null,
                                child: const Text('เพิ่มกะในลำดับ'),
                              ),
                              if (slots.isNotEmpty)
                                TextButton(
                                  onPressed: () => set(() {
                                    slots.removeLast();
                                    phase = 0;
                                  }),
                                  child: const Text('ลบลำดับสุดท้าย'),
                                ),
                            ],
                          ),
                        ],
                        if (slots.isNotEmpty && !slots.contains(0))
                          DropdownButtonFormField<int>(
                            key: ValueKey((
                              'phase',
                              patternId,
                              phase,
                              slots.length,
                            )),
                            isExpanded: true,
                            initialValue: phase,
                            decoration: const InputDecoration(
                              labelText: 'กะของกลุ่มในช่วงนี้',
                            ),
                            items: [
                              for (var i = 0; i < slots.length; i++)
                                DropdownMenuItem(
                                  value: i,
                                  child: Text(
                                    '${i + 1}. ${shiftName(slots[i])}',
                                  ),
                                ),
                            ],
                            onChanged: (v) => set(() => phase = v ?? 0),
                          ),
                        if (spans!.isEmpty)
                          const Text(
                            'เลือกรอบและวันที่เริ่มใช้ที่อยู่ในปีทำงานของรอบนี้',
                          )
                        else if (sequence.isNotEmpty &&
                            !sequence.contains(0)) ...[
                          Text(
                            'เริ่มใช้กับกลุ่ม ${dateText(effective)} · อยู่ในช่วง ${dateText(spans.first.start)} – ${dateText(spans.first.end)}',
                          ),
                          for (var i = 0; i < spans.length; i++)
                            if (end == null ||
                                !DateUtils.dateOnly(
                                  i == 0 ? effective : spans[i].start.toLocal(),
                                ).isAfter(DateUtils.dateOnly(end!)))
                              Text(
                                '${dateText(i == 0 ? effective : spans[i].start)} – ${dateText([spans[i].end, if (rule.last != null) rule.last!, if (end != null) end!].reduce((a, b) => a.isBefore(b) ? a : b))}   ${shiftName(sequence[i % sequence.length])}',
                              ),
                        ],
                      ],
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => pickDate('end'),
                            icon: const Icon(Icons.calendar_today_outlined),
                            label: Text(
                              end == null
                                  ? 'วันที่สิ้นสุด (ไม่กำหนด)'
                                  : 'วันที่สิ้นสุด ${dateText(end!)}',
                            ),
                          ),
                          if (end != null)
                            IconButton(
                              onPressed: () => set(() => end = null),
                              icon: const Icon(Icons.clear),
                              tooltip: 'ล้างวันที่สิ้นสุด',
                            ),
                        ],
                      ),
                      TextFormField(
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'เหตุผล *',
                        ),
                        validator: (v) => v == null || v.trim().isEmpty
                            ? 'กรุณาระบุเหตุผล'
                            : null,
                        onChanged: (v) => reason = v,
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
                          if (!key.currentState!.validate()) return;
                          if (end != null &&
                              DateUtils.dateOnly(
                                end!,
                              ).isBefore(DateUtils.dateOnly(effective))) {
                            await showDialog<void>(
                              context: dialogContext,
                              builder: (errorContext) => AlertDialog(
                                title: const Text('วันที่ไม่ถูกต้อง'),
                                content: const Text(
                                  'วันที่สิ้นสุดต้องไม่ก่อนวันที่เริ่มใช้ กรุณาเลือกวันที่ใหม่',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(errorContext),
                                    child: const Text('ปิด'),
                                  ),
                                ],
                              ),
                            );
                            return;
                          }
                          if (rotates &&
                              (spans!.isEmpty ||
                                  sequence.isEmpty ||
                                  sequence.contains(0))) {
                            await showDialog<void>(
                              context: c,
                              builder: (err) => AlertDialog(
                                title: const Text('ยังบันทึกรอบไม่ได้'),
                                content: const Text(
                                  'เลือกวันที่ให้ตรงรอบ และกำหนดลำดับกะให้ครบ',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(err),
                                    child: const Text('ปิด'),
                                  ),
                                ],
                              ),
                            );
                            return;
                          }
                          set(() => saving = true);
                          try {
                            if (rotates) {
                              await api.post(
                                '${ScheduleGroupRepository.path}/$groupId/rotation',
                                body: {
                                  'patternId': patternId,
                                  'from': scheduleDate(effective),
                                  'until': end == null
                                      ? null
                                      : scheduleDate(end!),
                                  'sequence': sequence,
                                  'reason': reason.trim(),
                                },
                              );
                            } else
                              await api.post(
                                '${EmployeeScheduleRepository.path}/group-rotations',
                                body: {
                                  'workScheduleGroupId': groupId,
                                  'rotationPatternId': patternId,
                                  'anchorDate': scheduleDate(anchor),
                                  'effectiveFrom': scheduleDate(effective),
                                  if (end != null)
                                    'effectiveTo': scheduleDate(end!),
                                  'reason': reason.trim(),
                                },
                              );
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
                                  '${timeErrorText(e)}\n\nกรุณาตรวจสอบกลุ่ม รอบ และวันที่ แล้วลองใหม่',
                                ),
                                actions: [
                                  OutlinedButton(
                                    onPressed: () =>
                                        Navigator.pop(errorContext),
                                    child: const Text('ปิด'),
                                  ),
                                ],
                              ),
                            );
                          } finally {
                            if (dialogContext.mounted)
                              set(() => saving = false);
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
      if (saved == true && mounted) {
        await load(page: data.page);
        notice('กำหนดรอบการลงเวลาสำเร็จ', false);
      }
    } catch (e) {
      notice(timeErrorText(e), true);
    }
  }

  Future<int?> correctMemberAssignment(
    BuildContext context,
    List<ScheduleGroupMemberOption> candidates,
    Map<int, int> overrides,
    int groupId,
    DateTime effective,
  ) async {
    if (candidates.isEmpty) return null;
    final employee = await showDialog<ScheduleGroupMemberOption>(
      context: context,
      builder: (c) => TimeActionDialog(
        icon: Icons.person_search_outlined,
        title: 'เลือกพนักงานที่ต้องการตรวจสอบ',
        maxWidth: 480,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in candidates)
              Column(
                children: [
                  ListTile(
                    title: Text(item.display),
                    onTap: () => Navigator.pop(c, item),
                  ),
                  Divider(height: 1, color: timeUiTokens.borderColor),
                ],
              ),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('ปิด'),
          ),
        ],
      ),
    );
    if (employee == null || !context.mounted) return null;
    final target = overrides[employee.id] ?? groupId;
    final date = effective.toIso8601String().substring(0, 10);
    String displayDate(String value) {
      final parsed = DateTime.tryParse(value);
      if (parsed == null) return value;
      return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
    }

    try {
      final preview = Map<String, dynamic>.from(
        await api.get(
              '${ScheduleGroupRepository.path}/$target/members/correction',
              query: {'employeeId': '${employee.id}', 'effectiveFrom': date},
            )
            as Map,
      );
      if (!context.mounted) return null;
      final resetVersion = preview['resetVersion'] as String?;
      final reset = resetVersion != null;
      final reason = TextEditingController();
      final approved = await showDialog<bool>(
        context: context,
        builder: (c) => TimeActionDialog(
          icon: reset
              ? Icons.warning_amber_rounded
              : Icons.manage_accounts_outlined,
          destructive: reset,
          title: reset
              ? 'ยืนยันรีเซ็ตตารางเวลาพนักงาน'
              : 'ตรวจสอบและแก้ไขกลุ่มตาราง',
          maxWidth: 560,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(c).colorScheme.primary.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(timeUiTokens.radius),
                ),
                child: Text(
                  'พนักงาน ${employee.display}',
                  style: TextStyle(
                    color: Theme.of(c).colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text('กลุ่มเดิม ${preview['oldGroup']}'),
              if (preview['wasActive'] == false)
                const Text(
                  'รายการเดิมไม่ใช้งาน ระบบจะนำรายการนี้กลับมาใช้เมื่อยืนยัน',
                ),
              Text('กลุ่มใหม่ ${preview['newGroup']}'),
              Text(
                'เริ่มใช้ ${displayDate(date)} · สิ้นสุด ${preview['end'] == null ? 'ยังไม่กำหนด' : displayDate(preview['end'].toString())}',
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: timeUiTokens.borderColor),
              const SizedBox(height: 12),
              Text(
                'งวดที่ปิดแล้ว ${preview['closedCount']} งวด · ผลคำนวณเวลา ${preview['attendanceCount']} รายการ',
              ),
              Text(
                'รายการกะเฉพาะบุคคลในช่วงนี้ ${preview['overrideCount']} รายการ',
              ),
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color:
                      (reset
                              ? Theme.of(c).colorScheme.error
                              : Theme.of(c).colorScheme.primary)
                          .withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(timeUiTokens.radius),
                ),
                child: Text(
                  reset
                      ? 'มีกลุ่มอื่นเริ่มใช้วันที่ ${displayDate(preview['firstLater'] as String)}\n'
                            'เมื่อยืนยัน ระบบจะใช้กลุ่ม ${preview['newGroup']} ตั้งแต่ ${displayDate(date)} เป็นต้นไป '
                            'ยกเลิกกลุ่มที่วางไว้ภายหลัง ${preview['laterCount']} รายการ และยกเลิกเวรรายสัปดาห์หรือกะเฉพาะวัน ${preview['overrideCount']} รายการของพนักงานคนนี้ '
                            'ประวัติก่อนวันเริ่มใช้และเวลาเข้า–ออกจริงจะยังอยู่'
                      : 'กะตามกลุ่มอาจเปลี่ยนตามกลุ่มใหม่ รายการกะเฉพาะบุคคลเดิมยังมีผล',
                  style: reset
                      ? TextStyle(color: Theme.of(c).colorScheme.error)
                      : null,
                ),
              ),
              if ((preview['closedCount'] as num) > 0 ||
                  (preview['attendanceCount'] as num) > 0)
                Text(
                  'ช่วงวันที่นี้มีงวดที่ปิดแล้วหรือมีผลคำนวณเวลา กรุณาตรวจสอบวันเริ่มใช้',
                  style: TextStyle(color: Theme.of(c).colorScheme.error),
                ),
              const SizedBox(height: 16),
              TextField(
                controller: reason,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'เหตุผลการแก้ไข *',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('ย้อนกลับ'),
            ),
            FilledButton(
              onPressed:
                  (preview['closedCount'] as num) > 0 ||
                      (preview['attendanceCount'] as num) > 0
                  ? null
                  : () async {
                      if (reason.text.trim().isEmpty) {
                        await showDialog<void>(
                          context: c,
                          builder: (alertContext) => TimeActionDialog(
                            icon: Icons.error_outline,
                            destructive: true,
                            maxWidth: 480,
                            title: 'กรุณาระบุเหตุผลการแก้ไข',
                            content: const Text(
                              'กรอกเหตุผลการแก้ไขกลุ่มตารางก่อนยืนยันบันทึก',
                            ),
                            actions: [
                              OutlinedButton(
                                onPressed: () => Navigator.pop(alertContext),
                                child: const Text('ปิด'),
                              ),
                            ],
                          ),
                        );
                        return;
                      }
                      if (c.mounted) Navigator.pop(c, true);
                    },
              style: reset
                  ? FilledButton.styleFrom(
                      backgroundColor: Theme.of(c).colorScheme.error,
                    )
                  : null,
              child: Text(reset ? 'ยืนยันรีเซ็ตและบันทึก' : 'ยืนยันบันทึก'),
            ),
          ],
        ),
      );
      if (approved != true || !context.mounted) return null;
      await api.post(
        '${ScheduleGroupRepository.path}/$target/members/correction',
        body: {
          'employeeId': employee.id,
          'effectiveFrom': date,
          'newGroupId': target,
          'rowVersion': preview['rowVersion'],
          if (reset) 'confirmedResetVersion': resetVersion,
          'reason': reason.text.trim(),
        },
      );
      if (mounted) notice('แก้ไขกลุ่มตารางสำเร็จ', false);
      return employee.id;
    } catch (e) {
      if (context.mounted) {
        await showDialog<void>(
          context: context,
          builder: (c) => TimeActionDialog(
            icon: Icons.error_outline,
            destructive: true,
            maxWidth: 560,
            title: 'แก้ไขกลุ่มตารางไม่สำเร็จ',
            content: Text(timeErrorText(e)),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('ปิด'),
              ),
            ],
          ),
        );
      }
      return null;
    }
  }

  Future<void> assignMembers(ScheduleGroup group) async {
    if (!canEdit || group.id == null) return;
    try {
      var lookup = await repo.memberLookup(group.id!);
      final selected = <int>{
        for (final e in lookup.employees)
          if (e.currentGroupId != null) e.id,
      };
      final overrides = <int, int>{
        for (final e in lookup.employees)
          if (e.currentGroupId != null) e.id: e.currentGroupId!,
      };
      final changedMembers = <int>{};
      int? divisionId = lookup.divisions.isEmpty
          ? null
          : lookup.divisions.first.key;
      int? departmentId;
      var membersOnly = false;
      var employeeFilter = '';
      final searchController = TextEditingController();
      var effective = DateTime.now();
      var saving = false;
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, set) {
            final dialogWidth = (MediaQuery.sizeOf(context).width - 112).clamp(
              200.0,
              1100.0,
            );
            final dialogHeight = (MediaQuery.sizeOf(context).height - 190)
                .clamp(360.0, 620.0);
            final compact = dialogWidth < 760;
            final groupMemberCount = lookup.employees
                .where((e) => e.currentGroupId == group.id)
                .length;
            final departmentIds = lookup.employees
                .where((e) => divisionId == null || e.divisionId == divisionId)
                .map((e) => e.departmentId)
                .whereType<int>()
                .toSet();
            final availableDepartments = lookup.departments
                .where((d) => departmentIds.contains(d.key))
                .toList();
            final scoped = lookup.employees
                .where(
                  (e) =>
                      (divisionId == null || e.divisionId == divisionId) &&
                      (departmentId == null || e.departmentId == departmentId),
                )
                .toList();
            final visible = scoped
                .where(
                  (e) =>
                      (!membersOnly || e.currentGroupId == group.id) &&
                      (employeeFilter.isEmpty ||
                          e.name.toLowerCase().contains(employeeFilter) ||
                          e.nick.toLowerCase().contains(employeeFilter)),
                )
                .toList();
            visible.sort(
              (a, b) => (selected.contains(a.id) ? 1 : 0).compareTo(
                selected.contains(b.id) ? 1 : 0,
              ),
            );
            void setAll() => set(() {
              final clear = visible.every((e) => selected.contains(e.id));
              for (final e in visible) {
                changedMembers.add(e.id);
                if (clear) {
                  selected.remove(e.id);
                } else {
                  selected.add(e.id);
                  overrides.putIfAbsent(e.id, () => group.id!);
                }
              }
            });
            Future<void> searchOrganization(bool isDivision) async {
              var query = '';
              final options = isDivision
                  ? lookup.divisions
                  : availableDepartments;
              final choice = await showDialog<int>(
                context: context,
                builder: (searchContext) => StatefulBuilder(
                  builder: (searchContext, setSearch) {
                    final matches = options
                        .where(
                          (item) => item.value.toLowerCase().contains(query),
                        )
                        .toList();
                    return AlertDialog(
                      title: Text(isDivision ? 'ค้นหาฝ่าย' : 'ค้นหาแผนก'),
                      content: SizedBox(
                        width: 420,
                        height: 360,
                        child: Column(
                          children: [
                            TextField(
                              autofocus: true,
                              onChanged: (value) => setSearch(
                                () => query = value.trim().toLowerCase(),
                              ),
                              decoration: InputDecoration(
                                labelText: isDivision
                                    ? 'ค้นหาฝ่าย'
                                    : 'ค้นหาแผนก',
                                prefixIcon: const Icon(Icons.search),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Expanded(
                              child: matches.isEmpty
                                  ? const Center(child: Text('ไม่พบรายการ'))
                                  : ListView.separated(
                                      itemCount: matches.length,
                                      separatorBuilder: (_, _) =>
                                          const Divider(height: 1),
                                      itemBuilder: (_, index) => ListTile(
                                        title: Text(matches[index].value),
                                        onTap: () => Navigator.pop(
                                          searchContext,
                                          matches[index].key,
                                        ),
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(searchContext),
                          child: const Text('ปิด'),
                        ),
                      ],
                    );
                  },
                ),
              );
              if (choice == null || !dialogContext.mounted) return;
              set(() {
                if (isDivision) {
                  divisionId = choice;
                  departmentId = null;
                } else {
                  departmentId = choice;
                }
                membersOnly = false;
                employeeFilter = '';
                searchController.clear();
              });
            }

            return AlertDialog(
              title: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.group_add_outlined),
                      const SizedBox(width: 8),
                      Expanded(child: Text('กำหนดสมาชิก: ${group.name}')),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                ],
              ),
              content: SizedBox(
                width: dialogWidth,
                height: dialogHeight,
                child: Flex(
                  direction: compact ? Axis.vertical : Axis.horizontal,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: compact ? null : 290,
                      height: compact ? 300 : null,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Text(
                                  'เลือกสังกัด',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 12),
                                DropdownButtonFormField<int?>(
                                  key: ValueKey('division-$divisionId'),
                                  value: divisionId,
                                  decoration: InputDecoration(
                                    labelText: 'ฝ่าย',
                                    prefixIcon: IconButton(
                                      tooltip: 'ค้นหาฝ่าย',
                                      icon: const Icon(Icons.search),
                                      onPressed: () => searchOrganization(true),
                                    ),
                                    labelStyle: TextStyle(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                      fontSize: 16,
                                    ),
                                    floatingLabelStyle: TextStyle(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                      fontSize: 16,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                  items: [
                                    const DropdownMenuItem<int?>(
                                      value: null,
                                      child: Text('ทุกฝ่าย'),
                                    ),
                                    ...lookup.divisions.map(
                                      (x) => DropdownMenuItem<int?>(
                                        value: x.key,
                                        child: Text(x.value),
                                      ),
                                    ),
                                  ],
                                  onChanged: (v) => set(() {
                                    divisionId = v;
                                    departmentId = null;
                                    membersOnly = false;
                                    employeeFilter = '';
                                    searchController.clear();
                                  }),
                                ),
                                const SizedBox(height: 12),
                                DropdownButtonFormField<int?>(
                                  key: ValueKey('department-$departmentId'),
                                  value: departmentId,
                                  decoration: InputDecoration(
                                    labelText: 'แผนกตามผังองค์กร',
                                    prefixIcon: IconButton(
                                      tooltip: 'ค้นหาแผนก',
                                      icon: const Icon(Icons.search),
                                      onPressed: () =>
                                          searchOrganization(false),
                                    ),
                                    labelStyle: TextStyle(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                      fontSize: 16,
                                    ),
                                    floatingLabelStyle: TextStyle(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                      fontSize: 16,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                  items: [
                                    const DropdownMenuItem<int?>(
                                      value: null,
                                      child: Text('ทุกแผนก'),
                                    ),
                                    ...availableDepartments.map(
                                      (x) => DropdownMenuItem<int?>(
                                        value: x.key,
                                        child: Text(x.value),
                                      ),
                                    ),
                                  ],
                                  onChanged: (v) => set(() {
                                    departmentId = v;
                                    membersOnly = false;
                                    employeeFilter = '';
                                    searchController.clear();
                                  }),
                                ),
                                const SizedBox(height: 20),
                                OutlinedButton.icon(
                                  onPressed: visible.isEmpty ? null : setAll,
                                  icon: const Icon(Icons.select_all),
                                  label: const Text('ทุกคนในฝ่าย/แผนก'),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  'เริ่มใช้',
                                  style: Theme.of(context).textTheme.labelLarge,
                                ),
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    final d = await showDatePicker(
                                      context: context,
                                      initialDate: effective,
                                      firstDate: DateTime.now(),
                                      lastDate: DateTime(2100),
                                    );
                                    if (d != null) set(() => effective = d);
                                  },
                                  icon: const Icon(
                                    Icons.calendar_today_outlined,
                                  ),
                                  label: Text(
                                    '${effective.day.toString().padLeft(2, '0')}/${effective.month.toString().padLeft(2, '0')}/${effective.year}',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: compact ? 0 : 16, height: compact ? 12 : 0),
                    Expanded(
                      child: Card(
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      membersOnly
                                          ? 'พนักงานในกลุ่มนี้'
                                          : 'พนักงานในสังกัด',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge
                                          ?.copyWith(
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.primary,
                                            fontWeight: FontWeight.bold,
                                          ),
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => set(() {
                                      membersOnly = !membersOnly;
                                      if (membersOnly) {
                                        divisionId = null;
                                        departmentId = null;
                                        employeeFilter = '';
                                        searchController.clear();
                                      }
                                    }),
                                    icon: const Icon(Icons.groups_outlined),
                                    label: Text('$groupMemberCount คน'),
                                    style: TextButton.styleFrom(
                                      backgroundColor: membersOnly
                                          ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                                .withValues(alpha: .10)
                                          : null,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                              child: TextField(
                                controller: searchController,
                                onChanged: (value) => set(
                                  () => employeeFilter = value
                                      .trim()
                                      .toLowerCase(),
                                ),
                                decoration: InputDecoration(
                                  labelText: 'ค้นหาชื่อหรือชื่อเล่น',
                                  prefixIcon: const Icon(Icons.search),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: ListView.separated(
                                separatorBuilder: (_, _) =>
                                    const Divider(height: 1),
                                itemCount: visible.length,
                                itemBuilder: (_, i) {
                                  final e = visible[i];
                                  final isSelected = selected.contains(e.id);
                                  final selectedGroupId = isSelected
                                      ? (overrides[e.id] ?? group.id)
                                      : e.currentGroupId;
                                  final selectedGroupName = lookup.groups
                                      .where((g) => g.key == selectedGroupId)
                                      .map((g) => g.value)
                                      .firstOrNull;
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    child: Row(
                                      children: [
                                        Checkbox(
                                          value: selected.contains(e.id),
                                          onChanged: (v) => set(() {
                                            changedMembers.add(e.id);
                                            if (v == true) {
                                              selected.add(e.id);
                                            } else {
                                              selected.remove(e.id);
                                            }
                                          }),
                                        ),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                e.display,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              Text(
                                                '${e.divisionName} / ${e.departmentName}',
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.bodySmall,
                                              ),
                                              if (selectedGroupId != null)
                                                Text(
                                                  'กลุ่มตาราง: ${selectedGroupName ?? (selectedGroupId == group.id ? group.name : 'ไม่พบชื่อกลุ่ม')}',
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: Theme.of(
                                                      context,
                                                    ).colorScheme.primary,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        SizedBox(
                                          width: 132,
                                          child: OutlinedButton(
                                            onPressed: () {
                                              var groupFilter = '';
                                              showDialog<void>(
                                                context: context,
                                                builder: (c) => StatefulBuilder(
                                                  builder: (c, setGroup) {
                                                    final groups = lookup.groups
                                                        .where(
                                                          (g) => g.value
                                                              .toLowerCase()
                                                              .contains(
                                                                groupFilter,
                                                              ),
                                                        )
                                                        .toList();
                                                    return AlertDialog(
                                                      title: Column(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Text(
                                                            'กำหนดกลุ่มตาราง',
                                                            style: Theme.of(c)
                                                                .textTheme
                                                                .titleLarge
                                                                ?.copyWith(
                                                                  color: Theme.of(c)
                                                                      .colorScheme
                                                                      .primary,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold,
                                                                ),
                                                          ),
                                                          const SizedBox(
                                                            height: 12,
                                                          ),
                                                          const Divider(
                                                            height: 1,
                                                          ),
                                                        ],
                                                      ),
                                                      content: SizedBox(
                                                        width: 440,
                                                        height: 360,
                                                        child: Column(
                                                          children: [
                                                            TextField(
                                                              onChanged:
                                                                  (
                                                                    value,
                                                                  ) => setGroup(
                                                                    () => groupFilter = value
                                                                        .trim()
                                                                        .toLowerCase(),
                                                                  ),
                                                              decoration: InputDecoration(
                                                                labelText:
                                                                    'ค้นหาชื่อกลุ่ม',
                                                                prefixIcon:
                                                                    const Icon(
                                                                      Icons
                                                                          .search,
                                                                    ),
                                                                border: OutlineInputBorder(
                                                                  borderRadius:
                                                                      BorderRadius.circular(
                                                                        4,
                                                                      ),
                                                                ),
                                                                enabledBorder:
                                                                    OutlineInputBorder(
                                                                      borderRadius:
                                                                          BorderRadius.circular(
                                                                            4,
                                                                          ),
                                                                    ),
                                                                focusedBorder:
                                                                    OutlineInputBorder(
                                                                      borderRadius:
                                                                          BorderRadius.circular(
                                                                            4,
                                                                          ),
                                                                    ),
                                                              ),
                                                            ),
                                                            const SizedBox(
                                                              height: 12,
                                                            ),
                                                            Expanded(
                                                              child: ListView.separated(
                                                                itemCount:
                                                                    groups
                                                                        .length,
                                                                separatorBuilder:
                                                                    (_, _) =>
                                                                        const Divider(
                                                                          height:
                                                                              1,
                                                                        ),
                                                                itemBuilder: (_, index) {
                                                                  final g =
                                                                      groups[index];
                                                                  return ListTile(
                                                                    title: Text(
                                                                      g.value,
                                                                    ),
                                                                    onTap: () {
                                                                      overrides[e
                                                                          .id] = g
                                                                          .key;
                                                                      changedMembers
                                                                          .add(
                                                                            e.id,
                                                                          );
                                                                      Navigator.pop(
                                                                        c,
                                                                      );
                                                                      set(
                                                                        () {},
                                                                      );
                                                                    },
                                                                  );
                                                                },
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                      actions: [
                                                        const SizedBox(
                                                          width:
                                                              double.infinity,
                                                          child: Divider(
                                                            height: 1,
                                                          ),
                                                        ),
                                                        TextButton(
                                                          onPressed: () =>
                                                              Navigator.pop(c),
                                                          child: const Text(
                                                            'ปิด',
                                                          ),
                                                        ),
                                                      ],
                                                    );
                                                  },
                                                ),
                                              );
                                            },
                                            child: Text(
                                              overrides[e.id] == group.id
                                                  ? 'กำหนด'
                                                  : 'กลุ่มอื่น',
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Divider(height: 1),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: saving
                              ? null
                              : () => Navigator.pop(dialogContext, false),
                          child: const Text('ยกเลิก'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: saving
                              ? null
                              : () async {
                                  set(() => saving = true);
                                  var persisted = false;
                                  try {
                                    await repo.saveMembers(
                                      group.id!,
                                      effective,
                                      {
                                        for (final id in selected)
                                          if (changedMembers.contains(id))
                                            id: overrides[id] ?? group.id!,
                                      },
                                      {
                                        for (final e in lookup.employees)
                                          if (changedMembers.contains(e.id) &&
                                              !selected.contains(e.id) &&
                                              e.currentGroupId != null)
                                            e.id: e.currentGroupId!,
                                      },
                                    );
                                    persisted = true;
                                    if (mounted) await load(page: data.page);
                                    final refreshed = await repo.memberLookup(
                                      group.id!,
                                    );
                                    if (!dialogContext.mounted) return;
                                    set(() {
                                      lookup = refreshed;
                                      selected
                                        ..clear()
                                        ..addAll(
                                          refreshed.employees
                                              .where(
                                                (e) => e.currentGroupId != null,
                                              )
                                              .map((e) => e.id),
                                        );
                                      overrides
                                        ..clear()
                                        ..addEntries(
                                          refreshed.employees
                                              .where(
                                                (e) => e.currentGroupId != null,
                                              )
                                              .map(
                                                (e) => MapEntry(
                                                  e.id,
                                                  e.currentGroupId!,
                                                ),
                                              ),
                                        );
                                      changedMembers.clear();
                                      if (divisionId != null &&
                                          !refreshed.divisions.any(
                                            (x) => x.key == divisionId,
                                          ))
                                        divisionId = null;
                                      if (departmentId != null &&
                                          !refreshed.employees.any(
                                            (e) =>
                                                e.departmentId ==
                                                    departmentId &&
                                                (divisionId == null ||
                                                    e.divisionId == divisionId),
                                          ))
                                        departmentId = null;
                                    });
                                    notice('กำหนดสมาชิกสำเร็จ', false);
                                  } catch (e) {
                                    if (!dialogContext.mounted) return;
                                    if (persisted) changedMembers.clear();
                                    final errorText = timeErrorText(e);
                                    final duplicateStart = errorText.contains(
                                      'มีประวัติเริ่มใช้กลุ่มในวันที่',
                                    );
                                    final displayError = duplicateStart
                                        ? errorText.replaceFirst(
                                            ' มีประวัติเริ่มใช้กลุ่มในวันที่',
                                            '\nมีประวัติเริ่มใช้กลุ่มในวันที่',
                                          )
                                        : errorText;
                                    final correct = await showDialog<bool>(
                                      context: dialogContext,
                                      builder: (c) => TimeActionDialog(
                                        icon: Icons.error_outline,
                                        destructive: true,
                                        maxWidth: 620,
                                        title: persisted
                                            ? 'บันทึกแล้ว แต่โหลดข้อมูลใหม่ไม่สำเร็จ'
                                            : 'บันทึกข้อมูลไม่สำเร็จ',
                                        content: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(displayError),
                                            const SizedBox(height: 16),
                                            Container(
                                              padding: const EdgeInsets.all(12),
                                              decoration: BoxDecoration(
                                                color: Theme.of(c)
                                                    .colorScheme
                                                    .error
                                                    .withValues(alpha: .08),
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      timeUiTokens.radius,
                                                    ),
                                              ),
                                              child: Text(
                                                persisted
                                                    ? 'กรุณาปิดหน้าต่างและเปิดใหม่เพื่อตรวจสอบข้อมูล'
                                                    : duplicateStart
                                                    ? 'วิธีแก้ไข: ตรวจสอบกลุ่มและวันที่เริ่มใช้เดิมของพนักงาน แล้วเลือกวันที่เริ่มใช้หลังจากวันที่แจ้ง หากต้องการแก้ไขรายการที่เริ่มในวันเดิม ให้กดตรวจสอบและแก้ไขรายการเดิม ข้อมูลที่เลือกยังคงอยู่'
                                                    : 'กรุณาตรวจสอบข้อมูลแล้วลองใหม่ ข้อมูลที่เลือกยังคงอยู่',
                                              ),
                                            ),
                                          ],
                                        ),
                                        actions: [
                                          if (duplicateStart && !persisted)
                                            OutlinedButton(
                                              onPressed: () =>
                                                  Navigator.pop(c, true),
                                              child: const Text(
                                                'ตรวจสอบและแก้ไขรายการเดิม',
                                              ),
                                            ),
                                          OutlinedButton(
                                            onPressed: () =>
                                                Navigator.pop(c, false),
                                            child: const Text('ปิด'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (correct == true &&
                                        dialogContext.mounted) {
                                      final correctedId =
                                          await correctMemberAssignment(
                                            dialogContext,
                                            lookup.employees
                                                .where(
                                                  (e) =>
                                                      changedMembers.contains(
                                                        e.id,
                                                      ) &&
                                                      selected.contains(e.id),
                                                )
                                                .toList(),
                                            overrides,
                                            group.id!,
                                            effective,
                                          );
                                      if (correctedId != null &&
                                          dialogContext.mounted) {
                                        if (mounted)
                                          await load(page: data.page);
                                        final refreshed = await repo
                                            .memberLookup(group.id!);
                                        if (dialogContext.mounted)
                                          set(() {
                                            lookup = refreshed;
                                            changedMembers.remove(correctedId);
                                          });
                                      }
                                    }
                                  } finally {
                                    if (dialogContext.mounted)
                                      set(() => saving = false);
                                  }
                                },
                          icon: const Icon(Icons.save_outlined),
                          label: const Text('บันทึก'),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      );
      searchController.dispose();
    } catch (e) {
      notice(timeErrorText(e), true);
    }
  }

  void compareGroups() => showDialog<void>(
    context: context,
    builder: (_) => RotationComparisonDialog(api),
  );
  Widget _table() => LaooWorkspaceDataTable(
    tokens: timeUiTokens.workspace,
    headingRowColor: WidgetStatePropertyAll(
      timeUiTokens.primaryColor.withValues(alpha: .10),
    ),
    columns: const [
      DataColumn(label: Text('จัดการ')),
      DataColumn(label: Text('ชื่อกลุ่ม'), columnWidth: FlexColumnWidth()),
      DataColumn(label: Text('สมาชิก')),
      DataColumn(label: Text('สถานะ')),
    ],
    rows: [
      for (var index = 0; index < data.items.length; index++)
        DataRow(
          cells: [
            DataCell(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (canEdit)
                    IconButton(
                      tooltip: 'แก้ไข',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => edit(data.items[index]),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  if (canDelete)
                    IconButton(
                      tooltip: 'ลบ',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => remove(data.items[index]),
                      icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
                    ),
                  if (canEdit)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 40,
                      ),
                      padding: EdgeInsets.zero,
                      tooltip: 'กำหนดสมาชิก',
                      onPressed: () => assignMembers(data.items[index]),
                      icon: const Icon(Icons.group_add_outlined),
                    ),
                ],
              ),
            ),
            DataCell(groupName(data.items[index])),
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
                          : cards || MediaQuery.sizeOf(context).width < 1000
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
                                  title: groupName(x),
                                  subtitle: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'สมาชิกปัจจุบัน ${x.members} คน · ${x.active ? 'ใช้งาน' : 'ไม่ใช้งาน'}',
                                      ),
                                      if (canEdit || canDelete)
                                        Wrap(
                                          children: [
                                            if (canEdit)
                                              IconButton(
                                                tooltip: 'แก้ไข',
                                                onPressed: () => edit(x),
                                                icon: const Icon(Icons.edit_outlined),
                                              ),
                                            if (canDelete)
                                              IconButton(
                                                tooltip: 'ลบ',
                                                onPressed: () => remove(x),
                                                icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
                                              ),
                                            if (canEdit)
                                              IconButton(
                                                tooltip: 'กำหนดสมาชิก',
                                                onPressed: () =>
                                                    assignMembers(x),
                                                icon: const Icon(
                                                  Icons.group_add_outlined,
                                                ),
                                              ),
                                          ],
                                        ),
                                    ],
                                  ),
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
