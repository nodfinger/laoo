import 'package:flutter/material.dart';
import '../employee_schedules/employee_schedule_models.dart';
import '../employee_schedules/employee_schedule_repository.dart';
import '../time/time_feature_host.dart';
import 'rotation_pattern_models.dart';

class FixedWeeklyGroupDialog extends StatefulWidget {
  const FixedWeeklyGroupDialog({
    super.key,
    required this.pattern,
    required this.repository,
  });
  final RotationPattern pattern;
  final EmployeeScheduleRepository repository;

  @override
  State<FixedWeeklyGroupDialog> createState() => _FixedWeeklyGroupDialogState();
}

class _FixedWeeklyGroupDialogState extends State<FixedWeeklyGroupDialog> {
  late DateTime effective = DateUtils.dateOnly(timeUiTokens.businessDate);
  String mode = 'CUT_OFF_DAY';
  int cutoff = 25;
  bool saving = false;
  bool loading = true;
  String? rowVersion;
  bool loadFailed = false;
  int loadVersion = 0;
  List<Map<String, dynamic>> groups = [];
  final selectedGroups = <int>{};
  String groupSearch = '';
  String get endpoint =>
      "${EmployeeScheduleRepository.path}/weekly-calculation/${widget.pattern.id}";
  late final ranges = <DateTimeRange>[
    DateTimeRange(start: effective, end: effective),
  ];

  @override
  void initState() {
    super.initState();
    loadPeriods();
  }

  Future<void> loadPeriods() async {
    final version = ++loadVersion;
    setState(() {
      loading = true;
      loadFailed = false;
      error = null;
    });
    try {
      final data = await widget.repository.api.get(endpoint) as Map;
      if (!mounted || version != loadVersion) return;
      groups = (data['groups'] as List? ?? [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      selectedGroups
        ..clear()
        ..addAll(
          groups
              .where((group) => group['selected'] == true)
              .map((group) => (group['id'] as num).toInt()),
        );
      if (data['configured'] == true) {
        effective = DateTime.parse(data['effectiveFrom']);
        mode = data['mode'];
        cutoff = data['cutOffDay'] ?? 25;
        rowVersion = data['rowVersion'];
        if (mode == 'CUSTOM_CALENDAR') {
          ranges.clear();
          for (final r in data['ranges']) {
            ranges.add(
              DateTimeRange(
                start: DateTime.parse(r['startDate']),
                end: DateTime.parse(r['endDate']),
              ),
            );
          }
        }
      }
    } catch (e) {
      if (!mounted || version != loadVersion) return;
      loadFailed = true;
      error = timeErrorText(e);
    } finally {
      if (mounted && version == loadVersion) setState(() => loading = false);
    }
  }

  List<DateTimeRange> get preview {
    if (mode == 'CUSTOM_CALENDAR') {
      return [
        for (final r in ordered)
          if (!r.end.isBefore(effective))
            DateTimeRange(
              start: r.start.isBefore(effective) ? effective : r.start,
              end: r.end,
            ),
      ];
    }
    final result = <DateTimeRange>[];
    var start = effective;
    for (var i = 0; i < 3; i++) {
      final end = mode == 'HALF_MONTH'
          ? (start.day <= 15
                ? DateTime(start.year, start.month, 15)
                : DateTime(start.year, start.month + 1, 0))
          : DateTime(
              start.year,
              start.month + (start.day > cutoff ? 1 : 0),
              cutoff,
            );
      result.add(DateTimeRange(start: start, end: end));
      start = DateTime(end.year, end.month, end.day + 1);
    }
    return result;
  }

  List<DateTimeRange> get ordered =>
      ranges.toList()..sort((a, b) => a.start.compareTo(b.start));
  String span(DateTimeRange r) => '${dateText(r.start)} – ${dateText(r.end)}';
  String? issue(DateTimeRange r) {
    if (r.end.isBefore(effective)) return 'งวดสิ้นสุดก่อนวันที่เริ่มใช้';
    if (ranges.any(
      (other) =>
          !identical(other, r) &&
          !other.start.isAfter(r.end) &&
          !other.end.isBefore(r.start),
    ))
      return 'ช่วงวันที่ทับกับงวดอื่น';
    return null;
  }

  List<String> get gaps {
    if (mode != 'CUSTOM_CALENDAR') return [];
    var expected = effective;
    final notes = <String>[];
    for (final r in preview) {
      if (r.start.isAfter(expected))
        notes.add(
          'ยังไม่มีงวด ${span(DateTimeRange(start: expected, end: DateTime(r.start.year, r.start.month, r.start.day - 1)))}',
        );
      if (!r.end.isBefore(expected))
        expected = DateTime(r.end.year, r.end.month, r.end.day + 1);
    }
    return notes;
  }

  Future<DateTime?> pick(DateTime date, {DateTime? first, DateTime? last}) =>
      showDatePicker(
        context: context,
        initialDate: date,
        firstDate: first ?? DateTime(2000),
        lastDate: last ?? DateTime(2100, 12, 31),
        builder: (context, child) => Theme(
          data: Theme.of(context).copyWith(
            datePickerTheme: const DatePickerThemeData(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
            ),
          ),
          child: child!,
        ),
      );

  String? error;

  String dateText(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  Future<void> save() async {
    if (preview.isEmpty ||
        mode == 'CUSTOM_CALENDAR' && ranges.any((r) => issue(r) != null)) {
      setState(() => error = 'กรุณาตรวจสอบช่วงวันที่ก่อนบันทึก');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.repository.api.put(
        endpoint,
        body: {
          'effectiveFrom': scheduleDate(effective),
          'rowVersion': rowVersion,
          'groupIds': selectedGroups.toList(),
          'period': {
            'mode': mode,
            if (mode == 'CUT_OFF_DAY') 'cutOffDay': cutoff,
            if (mode == 'CUSTOM_CALENDAR')
              'ranges': [
                for (final r in ordered)
                  {
                    'startDate': scheduleDate(r.start),
                    'endDate': scheduleDate(r.end),
                  },
              ],
          },
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = timeErrorText(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final periodPanel = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: timeUiTokens.borderColor),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'เลือกกลุ่มตารางทำงาน',
                    style: timeUiTokens.sectionStyle.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    color: timeUiTokens.primaryColor.withValues(alpha: .08),
                    child: Text('เลือกแล้ว ${selectedGroups.length} กลุ่ม'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'ค้นหาชื่อกลุ่ม',
                ),
                onChanged: (value) =>
                    setState(() => groupSearch = value.trim().toLowerCase()),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 170),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final group in groups.where(
                        (g) => g['name'].toString().toLowerCase().contains(
                          groupSearch,
                        ),
                      ))
                        Column(
                          children: [
                            CheckboxListTile(
                              controlAffinity: ListTileControlAffinity.leading,
                              contentPadding: EdgeInsets.zero,
                              activeColor: timeUiTokens.primaryColor,
                              title: Text(group['name'].toString()),
                              value: selectedGroups.contains(
                                (group['id'] as num).toInt(),
                              ),
                              onChanged: (value) => setState(() {
                                final id = (group['id'] as num).toInt();
                                if (value == true) {
                                  selectedGroups.add(id);
                                } else {
                                  selectedGroups.remove(id);
                                }
                              }),
                            ),
                            Divider(
                              height: 1,
                              thickness: .6,
                              color: timeUiTokens.borderColor,
                            ),
                          ],
                        ),
                      if (groups
                          .where(
                            (g) => g['name'].toString().toLowerCase().contains(
                              groupSearch,
                            ),
                          )
                          .isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text('ไม่พบกลุ่มตารางทำงานประเภทคงที่'),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'รอบคำนวณเวลา',
          style: timeUiTokens.sectionStyle.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth >= 380
                ? (box.maxWidth - 10) / 2
                : box.maxWidth;
            return Wrap(
              spacing: 10,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: width,
                  child: InkWell(
                    onTap: () async {
                      final value = await pick(effective);
                      if (value != null && mounted) {
                        setState(() => effective = value);
                      }
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'วันที่เริ่มใช้',
                        suffixIcon: Icon(Icons.calendar_today_outlined),
                      ),
                      child: Text(dateText(effective)),
                    ),
                  ),
                ),
                SizedBox(
                  width: width,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    dropdownColor: Colors.white,
                    value: mode,
                    decoration: const InputDecoration(labelText: 'รูปแบบงวด'),
                    items: const [
                      DropdownMenuItem(
                        value: 'CUT_OFF_DAY',
                        child: Text('ตัดงวดรายเดือน'),
                      ),
                      DropdownMenuItem(
                        value: 'HALF_MONTH',
                        child: Text('แบ่งครึ่งเดือน'),
                      ),
                      DropdownMenuItem(
                        value: 'CUSTOM_CALENDAR',
                        child: Text('กำหนดวันที่เอง'),
                      ),
                    ],
                    onChanged: (v) => setState(() => mode = v!),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        if (mode == 'CUT_OFF_DAY')
          DropdownButtonFormField<int>(
            dropdownColor: Colors.white,
            value: cutoff,
            decoration: const InputDecoration(labelText: 'วันที่ตัดงวด'),
            items: [
              for (var i = 1; i <= 27; i++)
                DropdownMenuItem(value: i, child: Text('$i')),
            ],
            onChanged: (v) => setState(() => cutoff = v!),
          ),
        if (mode == 'CUSTOM_CALENDAR') ...[
          for (final r in ranges) ...[
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: () async {
                    final d = await pick(r.start);
                    if (d != null && mounted)
                      setState(
                        () =>
                            ranges[ranges.indexWhere(
                              (item) => identical(item, r),
                            )] = DateTimeRange(
                              start: d,
                              end: r.end.isBefore(d) ? d : r.end,
                            ),
                      );
                  },
                  child: Text('ตั้งแต่ ${dateText(r.start)}'),
                ),
                OutlinedButton(
                  onPressed: () async {
                    final d = await pick(r.end, first: r.start);
                    if (d != null && mounted)
                      setState(
                        () =>
                            ranges[ranges.indexWhere(
                              (item) => identical(item, r),
                            )] = DateTimeRange(
                              start: r.start,
                              end: d,
                            ),
                      );
                  },
                  child: Text('ถึง ${dateText(r.end)}'),
                ),
                IconButton(
                  tooltip: 'ลบงวด',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(
                    () => ranges.removeWhere((item) => identical(item, r)),
                  ),
                ),
              ],
            ),
            if (issue(r) != null)
              Text(
                issue(r)!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const Divider(thickness: .6),
          ],
          TextButton.icon(
            onPressed: () {
              final last = ordered.lastOrNull?.end;
              final start = last == null
                  ? effective
                  : DateTime(last.year, last.month, last.day + 1);
              setState(
                () => ranges.add(DateTimeRange(start: start, end: start)),
              );
            },
            icon: const Icon(Icons.add),
            label: const Text('เพิ่มงวด'),
          ),
        ],
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          color: timeUiTokens.primaryColor.withValues(alpha: .07),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'ตัวอย่างช่วงวันที่',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              for (final r in preview) Text(span(r)),
              for (final gap in gaps) Text(gap),
            ],
          ),
        ),
      ],
    );
    return TimeActionDialog(
      icon: Icons.calendar_month_outlined,
      title: 'กำหนดรอบคำนวณเวลาทำงาน',
      maxWidth: 650,
      maxHeight: MediaQuery.sizeOf(context).height * .92,
      headerActions: IconButton(
        tooltip: 'ปิด',
        onPressed: saving ? null : () => Navigator.pop(context),
        icon: const Icon(Icons.close),
      ),
      content: AbsorbPointer(
        absorbing: saving,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (loading) const LinearProgressIndicator() else periodPanel,
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (loadFailed)
              TextButton(
                onPressed: loadPeriods,
                child: const Text('โหลดข้อมูลอีกครั้ง'),
              ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('ปิด'),
        ),
        FilledButton(
          onPressed: saving || loading || loadFailed ? null : save,
          child: const Text('บันทึกรอบคำนวณ'),
        ),
      ],
    );
  }
}
