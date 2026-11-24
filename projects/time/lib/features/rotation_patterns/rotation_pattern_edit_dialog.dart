import 'package:flutter/material.dart';
import '../time/time_feature_host.dart';
import 'rotation_pattern_models.dart';
import 'rotation_pattern_repository.dart';

class RotationPatternEditDialog extends StatefulWidget {
  const RotationPatternEditDialog({
    super.key,
    required this.value,
    required this.shifts,
    required this.repo,
    required this.canDelete,
  });
  final RotationPattern value;
  final List<ShiftOption> shifts;
  final RotationPatternRepository repo;
  final bool canDelete;

  @override
  State<RotationPatternEditDialog> createState() =>
      _RotationPatternEditDialogState();
}

class _RotationPatternEditDialogState extends State<RotationPatternEditDialog> {
  late RotationPattern value;
  late RotationPattern original;
  late TextEditingController name;
  late DateTime effectiveDate;
  List<Map<String, dynamic>> years = [];
  bool busy = false, dirty = false;
  int yearFieldVersion = 0;
  String? message;

  RotationPattern copy(RotationPattern p) => RotationPattern(
    id: p.id,
    code: p.code,
    name: p.name,
    description: p.description,
    active: p.active,
    effectiveFrom: p.effectiveFrom,
    cycleDays: p.cycleDays,
    rowVersion: p.rowVersion,
    days: [
      for (final d in p.days)
        RotationDay(dayNo: d.dayNo, dayOff: d.dayOff, shiftId: d.shiftId),
    ],
  );
  DateTime get today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  Map<String, dynamic>? get selectedYear {
    for (final row in years) {
      if (row['id'] == value.id) return row;
    }
    return null;
  }

  bool get isAnnual => selectedYear?['isAnnual'] == true;
  String fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  @override
  void initState() {
    super.initState();
    value = copy(widget.value);
    original = copy(value);
    name = TextEditingController(text: value.name);
    effectiveDate = value.effectiveFrom.isBefore(today)
        ? today
        : value.effectiveFrom;
    loadYears();
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> loadYears() async {
    try {
      final result = await widget.repo.annualYears(value.id!);
      if (mounted) setState(() => years = result);
    } catch (e) {
      if (mounted) setState(() => message = timeErrorText(e));
    }
  }

  Future<bool> confirm(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => TimeActionDialog(
          icon: Icons.help_outline,
          title: title,
          content: Text(text),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('ยืนยัน'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> changeYear(int id) async {
    if (id == value.id) return;
    if (dirty &&
        !await confirm(
          'ยืนยันเปลี่ยนปี',
          'ข้อมูลที่แก้ไขและยังไม่บันทึกจะถูกยกเลิก ต้องการเปลี่ยนปีหรือไม่',
        )) {
      if (mounted) setState(() => yearFieldVersion++);
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final result = await widget.repo.get(id);
      if (!mounted) return;
      setState(() {
        value = copy(result);
        original = copy(result);
        name.text = value.name;
        effectiveDate = value.effectiveFrom.isBefore(today)
            ? today
            : value.effectiveFrom;
        dirty = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          message = timeErrorText(e);
          yearFieldVersion++;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> remove({required bool all}) async {
    if (!widget.canDelete || !isAnnual || busy) return;
    final year = selectedYear!['year'] as int;
    if (!await confirm(
      'ยืนยันการลบรอบรายปี',
      all
          ? 'ลบรอบอนาคตที่ยังไม่ผูกกลุ่มทั้งหมดในชุด ${value.name} หรือไม่'
          : 'ลบรอบปี $year ที่ยังไม่เริ่มใช้และยังไม่ผูกกลุ่มในชุด ${value.name} หรือไม่',
    )) {
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final count = await widget.repo.deleteAnnualBatch(
        value,
        year: all ? null : year,
      );
      if (!mounted) return;
      if (count > 0) {
        Navigator.pop(context, true);
        return;
      }
      setState(() => message = 'ไม่มีรอบอนาคตที่ยังไม่ผูกกลุ่มให้ลบ');
    } catch (e) {
      if (mounted) setState(() => message = timeErrorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    final text = name.text.trim();
    if (text.isEmpty || text.length > 150) {
      setState(() => message = 'กรุณาระบุชื่อรอบไม่เกิน 150 ตัวอักษร');
      return;
    }
    if (effectiveDate.isBefore(today)) {
      setState(() => message = 'กรุณาเลือกวันที่เริ่มใช้การแก้ไขตั้งแต่วันนี้');
      return;
    }
    if (value.days.any((d) => !d.dayOff && d.shiftId == null)) {
      setState(() => message = 'กรุณาเลือกตารางทำงานให้ครบทุกวัน');
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final updated = copy(value)
        ..name = text
        ..effectiveFrom = effectiveDate;
      await widget.repo.save(updated);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => message = timeErrorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final first = DateTime.tryParse(
      selectedYear?['firstDate']?.toString() ?? '',
    );
    return TimeActionDialog(
      icon: Icons.edit_calendar_outlined,
      title: 'แก้ไขรอบการลงเวลา',
      maxWidth: 1150,
      maxHeight: 720,
      scrollable: false,
      content: SizedBox(
        width: 1100,
        height: 500,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 12),
            if (message != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  message!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 300,
                  child: TextField(
                    controller: name,
                    enabled: !busy,
                    maxLength: 150,
                    onChanged: (_) => setState(() => dirty = true),
                    decoration: const InputDecoration(
                      labelText: 'ชื่อรอบ *',
                      counterText: '',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const Text('สถานะใช้งาน'),
                Switch(
                  value: value.active,
                  onChanged: busy
                      ? null
                      : (v) => setState(() {
                          value.active = v;
                          dirty = true;
                        }),
                ),
                if (isAnnual)
                  SizedBox(
                    width: 160,
                    child: DropdownButtonFormField<int>(
                      key: ValueKey('year-${value.id}-$yearFieldVersion'),
                      initialValue: value.id,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'ประจำปี',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final y in years)
                          DropdownMenuItem(
                            value: y['id'] as int,
                            child: Text('${y['year']}'),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (id) {
                              if (id != null) changeYear(id);
                            },
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: busy || !dirty
                        ? null
                        : () async {
                            if (!await confirm(
                              'ยืนยันเริ่มต้นใหม่',
                              'ล้างการแก้ไขที่ยังไม่ได้บันทึกหรือไม่',
                            )) {
                              return;
                            }
                            if (mounted) {
                              setState(() {
                                value = copy(original);
                                name.text = value.name;
                                effectiveDate =
                                    value.effectiveFrom.isBefore(today)
                                    ? today
                                    : value.effectiveFrom;
                                dirty = false;
                                message = null;
                              });
                            }
                          },
                    icon: const Icon(Icons.restart_alt),
                    label: const Text('เริ่มต้นใหม่'),
                  ),
                  const SizedBox(width: 12),
                  if (widget.canDelete) ...[
                    OutlinedButton.icon(
                      onPressed: busy || !isAnnual
                          ? null
                          : () => remove(all: false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      ),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('ลบเฉพาะปีที่เลือก'),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: busy || !isAnnual
                          ? null
                          : () => remove(all: true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      ),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('ลบทั้งหมดที่ยังไม่ได้ใช้งาน'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'วันที่เริ่มใช้ข้อมูลเดิม: ${fmt(original.effectiveFrom)}',
                ),
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: effectiveDate,
                            firstDate: today,
                            lastDate:
                                effectiveDate.isAfter(
                                  DateTime(today.year + 10, 12, 31),
                                )
                                ? effectiveDate
                                : DateTime(today.year + 10, 12, 31),
                          );
                          if (picked != null && mounted) {
                            setState(() {
                              effectiveDate = picked;
                              dirty = true;
                            });
                          }
                        },
                  icon: const Icon(Icons.calendar_month),
                  label: Text('วันที่เริ่มใช้การแก้ไข: ${fmt(effectiveDate)}'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              isAnnual
                  ? 'ตารางรายวันที่บันทึกไว้ในปีที่เลือก'
                  : 'ข้อมูลเดิมไม่ระบุวันที่ต้นฉบับ จึงแสดงตามลำดับในรอบ',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Container(
              color: timeUiTokens.primaryColor.withValues(alpha: .10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  const SizedBox(width: 55, child: Text('ID')),
                  SizedBox(
                    width: 150,
                    child: Text(isAnnual ? 'วันที่' : 'ลำดับในรอบ'),
                  ),
                  const SizedBox(width: 85, child: Text('วันหยุด')),
                  const Expanded(child: Text('ตารางทำงาน')),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                itemCount: value.days.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final d = value.days[i];
                  final known = widget.shifts.any((s) => s.id == d.shiftId);
                  final date = first?.add(Duration(days: d.dayNo - 1));
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        SizedBox(width: 55, child: Text('${i + 1}')),
                        SizedBox(
                          width: 150,
                          child: Text(
                            isAnnual && date != null
                                ? fmt(date)
                                : 'วันที่ ${d.dayNo}',
                          ),
                        ),
                        SizedBox(
                          width: 85,
                          child: d.dayOff
                              ? Align(
                                  alignment: Alignment.centerLeft,
                                  child: Tooltip(
                                    message: 'วันหยุด',
                                    child: Icon(
                                      Icons.beach_access_outlined,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.error,
                                    ),
                                  ),
                                )
                              : const Text('–'),
                        ),
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            key: ValueKey(
                              '${value.id}-${d.dayNo}-${d.dayOff}-${d.shiftId}',
                            ),
                            initialValue: d.dayOff ? 0 : d.shiftId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: 0,
                                child: Text('วันหยุด'),
                              ),
                              if (d.shiftId != null && !known)
                                DropdownMenuItem(
                                  value: d.shiftId,
                                  child: const Text(
                                    'ตารางเดิม (ไม่พร้อมใช้งาน)',
                                  ),
                                ),
                              for (final s in widget.shifts)
                                DropdownMenuItem(
                                  value: s.id,
                                  child: Text(
                                    s.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: busy
                                ? null
                                : (v) => setState(() {
                                    d.dayOff = v == 0;
                                    d.shiftId = v == 0 ? null : v;
                                    dirty = true;
                                  }),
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
      actions: [
        OutlinedButton(
          onPressed: busy
              ? null
              : () async {
                  if (dirty &&
                      !await confirm(
                        'ยืนยันย้อนกลับ',
                        'มีข้อมูลที่แก้ไขและยังไม่บันทึก ต้องการออกหรือไม่',
                      )) {
                    return;
                  }
                  if (context.mounted) Navigator.pop(context, false);
                },
          child: const Text('ย้อนกลับ'),
        ),
        FilledButton(
          onPressed: busy || !dirty ? null : save,
          child: const Text('บันทึก'),
        ),
      ],
    );
  }
}
