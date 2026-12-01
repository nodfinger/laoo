import 'package:flutter/material.dart';
import '../employee_schedules/employee_schedule_models.dart';
import '../employee_schedules/employee_schedule_repository.dart';
import '../time/time_feature_host.dart';
import 'rotation_pattern_models.dart';

class FixedWeeklyGroupDialog extends StatefulWidget {
  const FixedWeeklyGroupDialog({
    super.key,
    required this.pattern,
    required this.options,
    required this.repository,
  });
  final RotationPattern pattern;
  final ScheduleLookups options;
  final EmployeeScheduleRepository repository;

  @override
  State<FixedWeeklyGroupDialog> createState() => _FixedWeeklyGroupDialogState();
}

class _FixedWeeklyGroupDialogState extends State<FixedWeeklyGroupDialog> {
  final selected = <int>{};
  final search = TextEditingController();
  late DateTime effective = DateUtils.dateOnly(DateTime.now());
  bool saving = false;
  String? error;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  String dateText(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  Future<void> save() async {
    if (selected.isEmpty) {
      setState(() => error = 'กรุณาเลือกกลุ่มตารางทำงาน');
      return;
    }
    final names = widget.options.groups
        .where((group) => selected.contains(group.id))
        .map((group) => group.name)
        .join(', ');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => TimeActionDialog(
        icon: Icons.help_outline,
        title: 'ยืนยันกำหนดรอบให้กลุ่ม',
        content: Text(
          '${widget.pattern.name}\nเริ่มใช้ ${dateText(effective)}\n$names',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('ย้อนกลับ'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('ยืนยันบันทึก'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.repository.api.post(
        '${EmployeeScheduleRepository.path}/fixed-weekly-groups',
        body: {
          'patternId': widget.pattern.id,
          'effectiveFrom': scheduleDate(effective),
          'groupIds': selected.toList(),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        final message = timeErrorText(e);
        setState(() => error = message);
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('บันทึกข้อมูลไม่สำเร็จ'),
            content: Text(
              '$message\nกรุณาตรวจสอบกลุ่มและวันที่เริ่มใช้ แล้วลองอีกครั้ง',
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('ปิด'),
              ),
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = widget.options.groups
        .where((g) => g.name.toLowerCase().contains(search.text.toLowerCase()))
        .toList();
    final pattern = widget.pattern;
    final dayIndexes =
        List.generate(
          pattern.days.length < 7 ? pattern.days.length : 7,
          (index) => index,
        )..sort(
          (a, b) => pattern.effectiveFrom
              .add(Duration(days: a))
              .weekday
              .compareTo(pattern.effectiveFrom.add(Duration(days: b)).weekday),
        );
    return TimeActionDialog(
      icon: Icons.groups_outlined,
      title: 'กำหนดกลุ่มให้รอบคงที่ · ${pattern.name}',
      maxWidth: 1000,
      content: SizedBox(
        width: 900,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('ตารางประจำสัปดาห์'),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final i in dayIndexes)
                    Chip(
                      label: Text(
                        '${const ['จ.', 'อ.', 'พ.', 'พฤ.', 'ศ.', 'ส.', 'อา.'][pattern.effectiveFrom.add(Duration(days: i)).weekday - 1]}  ${pattern.days[i].dayOff ? 'วันหยุด' : widget.options.shifts.where((s) => s.id == pattern.days[i].shiftId).map((s) => s.name).firstOrNull ?? 'ยังไม่กำหนด'}',
                        style: pattern.days[i].dayOff
                            ? TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              )
                            : null,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: saving
                    ? null
                    : () async {
                        final date = await showDatePicker(
                          context: context,
                          initialDate: effective,
                          firstDate: DateUtils.dateOnly(DateTime.now()),
                          lastDate: DateTime(2100),
                        );
                        if (date != null) setState(() => effective = date);
                      },
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text('วันที่เริ่มใช้ ${dateText(effective)}'),
              ),
              const SizedBox(height: 16),
              const Text('เลือกกลุ่มตารางทำงาน'),
              const SizedBox(height: 8),
              TextField(
                controller: search,
                decoration: const InputDecoration(
                  labelText: 'ค้นหาชื่อกลุ่ม',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              for (final group in groups)
                Column(
                  children: [
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(group.name),
                      value: selected.contains(group.id),
                      onChanged: saving
                          ? null
                          : (value) => setState(() {
                              if (value == true) {
                                selected.add(group.id);
                              } else {
                                selected.remove(group.id);
                              }
                            }),
                    ),
                    Divider(
                      height: 1,
                      thickness: 0.6,
                      color: timeUiTokens.borderColor,
                    ),
                  ],
                ),
              Text('เลือกแล้ว ${selected.length} กลุ่ม'),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('ปิด'),
        ),
        FilledButton(
          onPressed: saving ? null : save,
          child: const Text('ตรวจสอบก่อนบันทึก'),
        ),
      ],
    );
  }
}
