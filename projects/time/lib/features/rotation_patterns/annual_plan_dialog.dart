import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import '../employee_schedules/employee_schedule_models.dart';
import '../employee_schedules/employee_schedule_repository.dart';
import '../shift_templates/shift_template_repository.dart';
import '../time/time_feature_host.dart';
import 'annual_calendar.dart';
import 'rotation_pattern_models.dart';
import 'rotation_pattern_repository.dart';

class AnnualPlanDialog extends StatefulWidget {
  const AnnualPlanDialog({
    super.key,
    required this.lookups,
    required this.api,
    required this.canDelete,
    this.editValue,
    this.scheduleStart,
  });
  final ScheduleLookups lookups;
  final JsonApiClient api;
  final bool canDelete;
  final RotationPattern? editValue;
  final DateTime? scheduleStart;
  @override
  State<AnnualPlanDialog> createState() => _AnnualPlanDialogState();
}

class _AnnualPlanDialogState extends State<AnnualPlanDialog> {
  final yearNow = DateTime.now().year;
  late int year = yearNow;
  late int endYear = yearNow;
  late int displayYear = yearNow;
  late DateTime anchor = DateTime.utc(year);
  var rule = CalendarRule.interval;
  final interval = TextEditingController(text: '7');
  final name = TextEditingController();
  bool active = true;
  final boundaries = TextEditingController(text: '5,21');
  final groups = <int, int>{0: 0};
  List<int> sequence = [0];
  final Set<int> defaultDaysOff = {};
  final Map<(int, int), Set<int>> daysOff = {};
  final overrides = <(int, int), int>{};
  List<RotationSpan> preview = [];
  List<DateTime> workYearEnds = [];
  List<int> periodIndexes = [];
  bool busy = false;
  bool deletedSaved = false;
  int step = 1;
  String error = '';
  String info = '';
  static const weekdays = [
    'จันทร์',
    'อังคาร',
    'พุธ',
    'พฤหัสบดี',
    'ศุกร์',
    'เสาร์',
    'อาทิตย์',
  ];
  late DateTime effectiveDate;
  bool ruleConfirmed = true;
  bool anchorConfirmed = true;
  bool get editing => widget.editValue != null;
  @override
  void initState() {
    super.initState();
    final v = widget.editValue;
    final now = DateTime.now();
    effectiveDate = DateTime(now.year, now.month, now.day);
    if (v == null) return;
    if (v.effectiveFrom.isAfter(effectiveDate)) effectiveDate = v.effectiveFrom;
    name.text = v.name;
    active = v.active;
    year = endYear = displayYear = widget.scheduleStart!.year;
    anchor = calendarDay(v.ruleAnchor ?? widget.scheduleStart!);
    ruleConfirmed = const [
      'WEEKLY',
      'INTERVAL',
      'MONTHLY',
    ].contains(v.ruleCode);
    anchorConfirmed = v.ruleAnchor != null;
    rule = switch (v.ruleCode) {
      'WEEKLY' => CalendarRule.weekly,
      'MONTHLY' => CalendarRule.monthly,
      _ => CalendarRule.interval,
    };
    interval.text = '${v.ruleInterval ?? 7}';
    final workShifts = v.days
        .where((d) => !d.dayOff && d.shiftId != null)
        .map((d) => d.shiftId!)
        .toSet();
    if (v.shiftSequence?.isNotEmpty == true) {
      sequence = [...v.shiftSequence!];
    } else if (workShifts.length == 1) {
      sequence = [workShifts.single];
    }
    for (var weekday = 1; weekday <= 7; weekday++) {
      final recorded = v.days
          .where(
            (d) =>
                widget.scheduleStart!
                    .add(Duration(days: d.dayNo - 1))
                    .weekday ==
                weekday,
          )
          .toList();
      if (recorded.isNotEmpty && recorded.every((d) => d.dayOff))
        defaultDaysOff.add(weekday);
    }
    boundaries.text = v.ruleBoundaries ?? '5,21';
    info =
        'กำหนดตารางทำงานและวันหยุดที่จะใช้ตั้งแต่วันที่แก้ไข แล้วตรวจสอบก่อนบันทึก';
  }

  @override
  void dispose() {
    interval.dispose();
    name.dispose();
    boundaries.dispose();
    super.dispose();
  }

  String date(DateTime d) => '${d.day}/${d.month}/${d.year}';
  Future<void> goToStep(int next) async {
    if (next > 1 &&
        step == 1 &&
        !editing &&
        ruleConfirmed &&
        anchorConfirmed &&
        name.text.trim().isNotEmpty) {
      final now = DateTime.now();
      final today = calendarDay(now);
      final start = calendarDay(anchor);
      if (start.isBefore(today)) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => TimeActionDialog(
            icon: Icons.warning_amber_outlined,
            title: 'วันที่เริ่มนับเป็นวันที่ย้อนหลัง',
            content: SizedBox(
              width: 520,
              child: Text(
                'วันที่เริ่มนับ ${listDate(start)} ก่อนวันที่ปัจจุบัน ${listDate(today)} '
                '${today.difference(start).inDays} วัน\n\n'
                'ระบบจะใช้วันที่นี้เป็นจุดเริ่มนับและสร้างรอบตามช่วงปีที่เลือก จึงอาจมีตารางย้อนหลัง '
                'ตารางทำงานที่เลือกต้องมีผลใช้งานในทุกวันที่สร้าง และข้อมูลที่ปิดงวดแล้วต้องรักษาตามเงื่อนไขของระบบ\n\n'
                'ตรวจสอบวันที่เริ่มนับและช่วงปี หากต้องการเปลี่ยนวันที่ให้กด “กลับไปแก้ไข” '
                'หากต้องการสร้างรอบย้อนหลังตามวันที่นี้ให้กด “ดำเนินการต่อ”',
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('กลับไปแก้ไข'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('ดำเนินการต่อ'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      }
    }
    if (!mounted) return;
    setState(() {
      if (next > 1 &&
          (!ruleConfirmed || !anchorConfirmed || name.text.trim().isEmpty)) {
        step = 1;
        error = 'กรุณาระบุชื่อรอบและยืนยันรูปแบบก่อนดำเนินการต่อ';
      } else {
        error = '';
        step = next;
      }
    });
  }

  String listDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year.toString().padLeft(4, '0')}';

  Future<void> deleteSaved({required bool all}) async {
    try {
      final repository = RotationPatternRepository(widget.api);
      final saved = <RotationPattern>[];
      var page = 1;
      while (true) {
        final result = await repository.list(
          page: page,
          pageSize: 100,
          search: name.text.trim(),
          active: null,
        );
        saved.addAll(result.items);
        if (saved.length >= result.total || result.items.isEmpty) break;
        page++;
      }
      if (!mounted) return;
      final selected = await showDialog<RotationPattern>(
        context: context,
        builder: (ctx) => TimeActionDialog(
          icon: Icons.search,
          title: 'เลือกชุดรอบที่บันทึกแล้ว',
          content: SizedBox(
            width: 600,
            height: 360,
            child: saved.isEmpty
                ? const Center(child: Text('ไม่พบรอบที่บันทึกแล้ว'))
                : ListView.separated(
                    itemCount: saved.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) => ListTile(
                      title: Text(saved[i].name),
                      onTap: () => Navigator.pop(ctx, saved[i]),
                    ),
                  ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ปิด'),
            ),
          ],
        ),
      );
      if (selected == null || !mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => TimeActionDialog(
          icon: Icons.delete_outline,
          title: 'ยืนยันการลบรอบรายปี',
          content: Text(
            all
                ? 'ลบรอบอนาคตที่ยังไม่ผูกกลุ่มทั้งหมดในชุด ${selected.name} หรือไม่'
                : 'ลบรอบปี $displayYear ที่ยังไม่เริ่มใช้และยังไม่ผูกกลุ่มในชุด ${selected.name} หรือไม่',
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('ลบ'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final count = await repository.deleteAnnualBatch(
        selected,
        year: all ? null : displayYear,
      );
      if (!mounted) return;
      setState(() {
        deletedSaved = deletedSaved || count > 0;
        error = '';
        info = count == 0
            ? 'ไม่มีรอบอนาคตที่ยังไม่ผูกกลุ่มให้ลบ'
            : 'ลบรอบแล้ว $count รายการ';
      });
    } catch (e) {
      if (mounted) setState(() => error = timeErrorText(e));
    }
  }

  Future<void> chooseShift(int index) async {
    var query = '';
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final items = widget.lookups.shifts
              .where((s) => s.name.toLowerCase().contains(query.toLowerCase()))
              .toList();
          return TimeActionDialog(
            icon: Icons.search,
            title: 'ค้นหาตารางทำงาน',
            content: SizedBox(
              width: 600,
              height: 420,
              child: Column(
                children: [
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'ค้นหาชื่อตารางทำงาน',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (value) => update(() => query = value.trim()),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: items.isEmpty
                        ? const Center(child: Text('ไม่พบตารางทำงาน'))
                        : ListView.separated(
                            itemCount: items.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (_, i) => ListTile(
                              title: Text(
                                items[i].name,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                              onTap: () =>
                                  Navigator.pop(dialogContext, items[i].id),
                            ),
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
    if (mounted && selected != null) setState(() => sequence[index] = selected);
  }

  Future<void> showShiftDetails(int id) async {
    try {
      final detail = await ShiftTemplateRepository(widget.api).get(id);
      if (!mounted) return;
      String at(int day, String time) => '$time${day == 1 ? ' วันถัดไป' : ''}';
      Widget timeLine(
        String label,
        String start,
        String end,
        String standard,
      ) => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('$label  $start – $end  ·  มาตรฐาน '),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: timeUiTokens.primaryColor.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(standard),
          ),
        ],
      );
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => TimeActionDialog(
          icon: Icons.schedule,
          title: 'รายการลงเวลา ${detail.name}',
          content: SizedBox(
            width: 650,
            child: detail.rules.isEmpty
                ? const Text('ไม่มีรอบลงเวลา')
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'สายได้ ${detail.late} นาที  ·  ออกก่อนได้ ${detail.early} นาที',
                      ),
                      const SizedBox(height: 12),
                      for (final rule in detail.rules) ...[
                        Text(
                          '${rule.type == 'BREAK'
                              ? 'พัก'
                              : rule.type == 'OT'
                              ? 'OT'
                              : 'ทำงาน'} - ${rule.name}',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        timeLine(
                          'เข้า',
                          at(rule.inStartDay, rule.inStart),
                          at(rule.inEndDay, rule.inEnd),
                          at(rule.inDay, rule.inTime),
                        ),
                        timeLine(
                          'ออก',
                          at(rule.outStartDay, rule.outStart),
                          at(rule.outEndDay, rule.outEnd),
                          at(rule.outDay, rule.outTime),
                        ),
                        const Divider(height: 24),
                      ],
                    ],
                  ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('ปิด'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = timeErrorText(e));
    }
  }

  int shift(int group, int i) {
    final index = rule == CalendarRule.weekly
        ? preview[i].phase
        : periodIndexes[i];
    final key = rule == CalendarRule.weekly ? -index - 1 : i;
    final selected = sequence.where((id) => id > 0).toList();
    return overrides[(group, key)] ??
        (rule == CalendarRule.weekly && defaultDaysOff.contains(index + 1)
            ? 0
            : (selected.isEmpty ? -1 : selected[index % selected.length]));
  }

  Widget combo<T>(
    String label,
    T value,
    Map<T, String> options,
    ValueChanged<T> change, {
    double width = 205,
    bool showLabel = true,
    bool enabled = true,
  }) => SizedBox(
    width: width,
    child: DropdownButtonFormField<T>(
      key: ValueKey((label, value)),
      initialValue: value,
      isExpanded: true,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 14),
      decoration: InputDecoration(
        labelText: showLabel ? label : null,
        border: const OutlineInputBorder(),
        isDense: true,
        floatingLabelStyle: timeUiTokens.inputLabelStyle,
      ),
      items: options.entries
          .map(
            (e) => DropdownMenuItem(
              value: e.key,
              child: Text(e.value, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: busy || !enabled
          ? null
          : (v) {
              if (v != null) setState(() => change(v));
            },
    ),
  );
  Map<int, String> get shifts => {
    -1: 'เลือกตารางทำงาน',
    0: 'วันหยุด',
    for (final s in widget.lookups.shifts) s.id: s.name,
  };

  Future<void> generate() async {
    if (name.text.trim().isEmpty || name.text.trim().length > 150) {
      setState(() => error = 'กรุณาระบุชื่อรอบไม่เกิน 150 ตัวอักษร');
      return;
    }
    try {
      if (endYear < year) {
        throw const FormatException('ปีสิ้นสุดต้องไม่น้อยกว่าปีเริ่มต้น');
      }
      if (endYear > year + 2) {
        throw const FormatException('กำหนดได้ไม่เกิน 3 ปีรวมปีเริ่มต้น');
      }
      if (sequence.any((id) => id == 0) && sequence.any((id) => id > 0)) {
        throw const FormatException('กรุณาเลือกตารางทำงานให้ครบทุกลำดับ');
      }
      if (defaultDaysOff.isEmpty && sequence.every((id) => id == 0)) {
        setState(() {
          error = 'กรุณากำหนดวันหยุดหรือตารางทำงานก่อนสร้างช่วงวันที่';
        });
        return;
      }
      final spans = <RotationSpan>[];
      final yearEnds = <DateTime>[];
      for (var y = year; y <= endYear; y++) {
        final yearSpans = rotationSpans(
          year: y,
          anchor: anchor,
          rule: rule,
          interval: rule == CalendarRule.interval
              ? int.tryParse(interval.text) ?? 0
              : 7,
          monthlyStarts: rule == CalendarRule.monthly
              ? boundaries.text
                    .split(',')
                    .map((x) => int.parse(x.trim()))
                    .toList()
              : [1],
        );
        if (yearSpans.isNotEmpty) {
          spans.addAll(yearSpans);
          yearEnds.add(yearSpans.last.end);
        }
      }
      if (spans.isEmpty) {
        throw const FormatException('วันที่เริ่มอยู่หลังปีที่เลือก');
      }
      if (defaultDaysOff.isEmpty) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => TimeActionDialog(
            icon: Icons.help_outline,
            title: 'ยืนยันการสร้างช่วงวันที่',
            content: const Text(
              'ยังไม่ได้กำหนดวันหยุดประจำสัปดาห์ ต้องการสร้างช่วงวันที่ต่อหรือไม่',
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
        if (confirmed != true || !mounted) return;
      }
      final indexes = <int>[];
      var period = -1;
      for (var i = 0; i < spans.length; i++) {
        final continuesAcrossYear =
            i > 0 &&
            spans[i - 1].end.year != spans[i].start.year &&
            spans[i - 1].phase == spans[i].phase;
        if (!continuesAcrossYear) period++;
        indexes.add(period);
      }
      setState(() {
        preview = spans;
        workYearEnds = yearEnds;
        periodIndexes = indexes;
        overrides.clear();
        daysOff.clear();
        displayYear = year;
        step = 3;
        error = '';
      });
    } on FormatException catch (e) {
      setState(() => error = e.message);
    } on ArgumentError {
      setState(
        () => error =
            'จำนวนวันต้องอยู่ระหว่าง 1–366 และวันเริ่มรายเดือนต้องไม่ซ้ำ อยู่ระหว่าง 1–28',
      );
    }
  }

  Future<void> showSaveError(String message) async {
    final invalidShift =
        message.contains('ยังไม่เริ่มใช้') || message.contains('หมดอายุ');
    final missingShift = message.contains('เลือกตารางทำงานให้ครบ');
    final description = invalidShift
        ? 'ตารางทำงานบางรายการยังไม่เริ่มใช้หรือหมดอายุในช่วงวันที่เลือก'
        : message;
    final advice = invalidShift
        ? 'ตรวจวันที่เริ่มใช้และวันสิ้นสุดของตารางทำงานที่เลือก แล้วกลับไปขั้นตอนที่ 1 เพื่อปรับวันที่เริ่มนับ หรือกลับไปขั้นตอนที่ 3 เพื่อเลือกตารางทำงานที่ครอบคลุมช่วงวันที่ จากนั้นสร้างช่วงวันที่ใหม่และบันทึกอีกครั้ง'
        : missingShift
        ? 'กลับไปขั้นตอนที่ 3 แล้วเลือกตารางทำงานให้ครบทุกช่วงวันที่ก่อนบันทึก'
        : 'ตรวจสอบข้อมูลและช่วงวันที่ แล้วลองบันทึกอีกครั้ง หากยังไม่สำเร็จให้ติดต่อผู้ดูแลระบบ';
    await showDialog<void>(
      context: context,
      builder: (ctx) => TimeActionDialog(
        icon: Icons.error_outline,
        title: 'บันทึกข้อมูลไม่สำเร็จ',
        destructive: true,
        content: SizedBox(
          width: 560,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(description),
              const SizedBox(height: 16),
              Text(
                'แนะนำการแก้ไข',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Text(advice),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ปิด'),
          ),
        ],
      ),
    );
  }

  Future<void> save() async {
    for (final group in groups.keys) {
      for (var i = 0; i < preview.length; i++) {
        if (shift(group, i) < 0) {
          await showSaveError('กรุณาเลือกตารางทำงานให้ครบทุกช่วงและกลุ่ม');
          return;
        }
      }
    }
    setState(() {
      busy = true;
      error = '';
    });
    final body = {
      'name': name.text.trim(),
      'isActive': active,
      'ruleCode': rule.name.toUpperCase(),
      'ruleAnchor': scheduleDate(anchor),
      'ruleInterval': rule == CalendarRule.interval
          ? int.tryParse(interval.text)
          : null,
      'ruleBoundaries': rule == CalendarRule.monthly
          ? boundaries.text.trim()
          : null,
      'start': scheduleDate(preview.first.start),
      'end': scheduleDate(preview.last.end),
      'shiftSequence': sequence.where((id) => id > 0).toList(),
      'workYearEnds': workYearEnds.map(scheduleDate).toList(),
      'days': [
        for (final g in groups.keys) ...[
          for (var i = 0; i < preview.length; i++)
            for (
              var j = 0;
              j <= preview[i].end.difference(preview[i].start).inDays;
              j++
            )
              (shift(g, i) == 0 ||
                      (rule != CalendarRule.weekly &&
                          (daysOff[(g, i)] ?? defaultDaysOff).contains(
                            preview[i].start.add(Duration(days: j)).weekday,
                          )))
                  ? null
                  : shift(g, i),
        ],
      ],
    };
    const path = '${EmployeeScheduleRepository.path}/annual-pattern';
    try {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => TimeActionDialog(
          icon: Icons.help_outline,
          title: editing
              ? 'ยืนยันแก้ไขรอบการลงเวลา'
              : 'ยืนยันสร้างรอบการลงเวลา',
          content: Text(
            '${name.text.trim()} · ${date(preview.first.start)} ถึง ${date(preview.last.end)}',
          ),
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
      );
      if (yes != true || !mounted) return;
      if (editing) {
        final old = widget.editValue!;
        final start = calendarDay(widget.scheduleStart!);
        final end = start.add(Duration(days: old.cycleDays - 1));
        if (calendarDay(effectiveDate).isAfter(end)) {
          throw StateError('วันที่เริ่มใช้การแก้ไขอยู่หลังวันสุดท้ายของรอบ');
        }
        final expanded = <DateTime, int?>{};
        final generated = body['days'] as List;
        for (var i = 0; i < generated.length; i++) {
          expanded[calendarDay(preview.first.start).add(Duration(days: i))] =
              generated[i] as int?;
        }
        final updated = RotationPattern(
          id: old.id,
          code: old.code,
          name: name.text.trim(),
          description: old.description,
          active: active,
          effectiveFrom: effectiveDate,
          cycleDays: old.cycleDays,
          shiftSequence: sequence.where((id) => id > 0).toList(),
          rowVersion: old.rowVersion,
          ruleCode: rule.name.toUpperCase(),
          ruleAnchor: anchor,
          ruleInterval: rule == CalendarRule.interval
              ? int.parse(interval.text)
              : null,
          ruleBoundaries: rule == CalendarRule.monthly ? boundaries.text : null,
          days: [
            for (final d in old.days)
              RotationDay(dayNo: d.dayNo, dayOff: d.dayOff, shiftId: d.shiftId),
          ],
        );
        for (final d in updated.days) {
          final date = start.add(Duration(days: d.dayNo - 1));
          if (date.isBefore(calendarDay(effectiveDate))) continue;
          if (!expanded.containsKey(date))
            throw StateError(
              'ตารางที่สร้างไม่ครอบคลุมวันที่แก้ไข กรุณาตรวจวันที่เริ่มนับ',
            );
          d.shiftId = expanded[date];
          d.dayOff = d.shiftId == null;
        }
        await RotationPatternRepository(widget.api).save(updated);
      } else {
        await widget.api.post(path, body: body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) await showSaveError(timeErrorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> saveName() async {
    final newName = name.text.trim();
    if (newName.isEmpty || newName.length > 150) {
      setState(() => error = 'กรุณาระบุชื่อรอบไม่เกิน 150 ตัวอักษร');
      return;
    }
    setState(() => busy = true);
    try {
      await RotationPatternRepository(
        widget.api,
      ).rename(widget.editValue!, newName);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) await showSaveError(timeErrorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<Widget> settings() => [
    Row(
      children: [
        const Text('สถานะใช้งาน'),
        const SizedBox(width: 8),
        Switch(
          value: active,
          onChanged: busy ? null : (v) => setState(() => active = v),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: TextField(
            controller: name,
            onChanged: (_) {
              if (error.isNotEmpty) setState(() => error = '');
            },
            maxLength: 150,
            decoration: const InputDecoration(
              labelText: 'ชื่อรอบ *',
              border: OutlineInputBorder(),
              counterText: '',
            ),
          ),
        ),
        if (editing) ...[
          const SizedBox(width: 10),
          OutlinedButton(
            onPressed: busy ? null : saveName,
            child: const Text('บันทึกชื่อ'),
          ),
        ],
      ],
    ),
    const SizedBox(height: 20),
    Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        combo(
          'รูปแบบ',
          ruleConfirmed ? rule : null,
          const <CalendarRule?, String>{
            null: 'เลือกรูปแบบเดิม',
            CalendarRule.weekly: 'ประจำสัปดาห์',
            CalendarRule.interval: 'สลับทุก N วัน',
            CalendarRule.monthly: 'ช่วงวันที่ประจำเดือน',
          },
          (v) {
            if (v == null) return;
            rule = v;
            ruleConfirmed = true;
            preview = [];
          },
          enabled: !editing || widget.editValue?.ruleCode == null,
        ),
        combo(
          'เริ่มปี',
          year,
          {
            if (editing)
              year: '$year'
            else
              for (int y = yearNow; y <= yearNow + 5; y++) y: '$y',
          },
          (v) {
            year = v;
            if (endYear < year || endYear > year + 2) endYear = year;
            preview = [];
          },
          width: 135,
        ),
        combo(
          'ถึงปี',
          endYear,
          {for (int y = year; y <= (editing ? year : year + 2); y++) y: '$y'},
          (v) {
            endYear = v;
            preview = [];
          },
          width: 135,
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.calendar_month),
          label: Text(
            anchorConfirmed
                ? 'เริ่มนับ ${listDate(anchor)}'
                : 'เลือกวันที่เริ่มนับ *',
          ),
          onPressed: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: anchor,
              firstDate: DateTime(2000),
              lastDate: DateTime(yearNow + 6),
              builder: (context, child) => TimeWorkspaceTheme(child: child!),
            );
            if (mounted && d != null) {
              setState(() {
                anchor = calendarDay(d);
                anchorConfirmed = true;
                preview = [];
              });
            }
          },
        ),
        if (rule != CalendarRule.weekly)
          SizedBox(
            width: 190,
            child: TextField(
              controller: rule == CalendarRule.interval ? interval : boundaries,
              onChanged: (_) => setState(() => preview = []),
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: rule == CalendarRule.interval
                    ? 'สลับทุกกี่วัน'
                    : 'วันเริ่มแต่ละช่วง (1–28)',
              ),
            ),
          ),
      ],
    ),
    const SizedBox(height: 12),
    LayoutBuilder(
      builder: (context, constraints) {
        final options = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('สลับตารางทำงานอัตโนมัติ'),
            const SizedBox(height: 12),
            const Text('ช่วยกำหนดวันหยุดประจำสัปดาห์'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (var i = 0; i < 7; i++)
                  FilterChip(
                    label: Text(weekdays[i]),
                    selected: defaultDaysOff.contains(i + 1),
                    selectedColor: Theme.of(context).colorScheme.errorContainer,
                    checkmarkColor: Theme.of(
                      context,
                    ).colorScheme.onErrorContainer,
                    labelStyle: TextStyle(
                      color: defaultDaysOff.contains(i + 1)
                          ? Theme.of(context).colorScheme.onErrorContainer
                          : null,
                    ),
                    onSelected: (v) => setState(() {
                      if (v) {
                        defaultDaysOff.add(i + 1);
                      } else {
                        defaultDaysOff.remove(i + 1);
                      }
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < sequence.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        combo(
                          'ตารางทำงานเริ่มต้นที่ ${i + 1}',
                          sequence[i],
                          {
                            0: 'เลือกตารางทำงาน',
                            for (final s in widget.lookups.shifts) s.id: s.name,
                          },
                          (v) => sequence[i] = v,
                          width: 320,
                        ),
                        IconButton(
                          tooltip: 'ค้นหาตารางทำงาน',
                          onPressed: busy ? null : () => chooseShift(i),
                          icon: const Icon(Icons.search),
                        ),
                        IconButton(
                          tooltip: 'ดูรายการลงเวลา',
                          onPressed: busy || sequence[i] == 0
                              ? null
                              : () => showShiftDetails(sequence[i]),
                          icon: const Icon(Icons.visibility_outlined),
                        ),
                      ],
                    ),
                  ),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    OutlinedButton(
                      onPressed: sequence.length < 4
                          ? () => setState(() => sequence.add(0))
                          : null,
                      child: const Text('เพิ่มลำดับตารางทำงาน'),
                    ),
                    if (sequence.length > 1)
                      OutlinedButton(
                        onPressed: () => setState(() => sequence.removeLast()),
                        child: const Text('ลบลำดับสุดท้าย'),
                      ),
                  ],
                ),
              ],
            ),
          ],
        );
        return options;
      },
    ),
  ];

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: TimeActionDialog(
      icon: Icons.calendar_month_outlined,
      title: editing
          ? 'แก้ไขรอบการลงเวลา'
          : (preview.isEmpty
                ? 'สร้างรอบการลงเวลารายปี'
                : 'ตรวจตารางก่อนบันทึก'),
      maxWidth: step == 3 ? 1150 : 1000,
      maxHeight: 720,
      scrollable: false,
      content: SizedBox(
        width: step == 3 ? 1100 : 950,
        height: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error.isNotEmpty)
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (info.isNotEmpty) Text(info),
            if (editing)
              Row(
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.edit_calendar, size: 16),
                    label: Text(
                      'เริ่มใช้ ${listDate(effectiveDate)}',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    onPressed: busy
                        ? null
                        : () async {
                            final now = DateTime.now();
                            final minimum = DateTime(
                              now.year,
                              now.month,
                              now.day,
                            );
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: effectiveDate,
                              firstDate: minimum,
                              lastDate: DateTime(
                                (year > effectiveDate.year
                                        ? year
                                        : effectiveDate.year) +
                                    1,
                                12,
                                31,
                              ),
                            );
                            if (picked != null && mounted) {
                              setState(() => effectiveDate = picked);
                            }
                          },
                  ),
                ],
              ),
            if (editing)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Text(
                  'ตารางเดิมใช้ถึงวันก่อนวันที่เลือก และตารางที่แก้ไขจะเริ่มใช้ตั้งแต่วันนี้เป็นต้นไป '
                  'วันที่นี้กำหนดวันมีผล ไม่ใช่วันที่เริ่มนับรอบ',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final entry in const {
                  1: 'รูปแบบและช่วงปี',
                  2: 'ตารางทำงานและวันหยุด',
                  3: 'ตรวจสอบรอบรายปี',
                }.entries)
                  ChoiceChip(
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                    label: Text(
                      '${entry.key}. ${entry.value}',
                      style: Theme.of(context).textTheme.labelLarge,
                      maxLines: 1,
                      softWrap: false,
                    ),
                    selected: step == entry.key,
                    selectedColor: timeUiTokens.primaryColor.withValues(
                      alpha: .16,
                    ),
                    checkmarkColor: timeUiTokens.primaryColor,
                    labelStyle: TextStyle(
                      color: step == entry.key
                          ? timeUiTokens.primaryColor
                          : null,
                    ),
                    onSelected: busy ? null : (_) => goToStep(entry.key),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: ListView(
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final controls = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (step == 1) ...settings().take(3),
                          if (step == 1) ...[
                            const SizedBox(height: 24),
                            Text(
                              'ลำดับการทำงาน',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              '1. ระบุชื่อรอบและเลือกรูปแบบ ช่วงปี และวันที่เริ่มนับ\n'
                              '2. กำหนดวันหยุดและลำดับตารางทำงาน แล้วกดช่วยสร้างช่วงวันที่\n'
                              '3. ตรวจสอบรอบแต่ละปีและบันทึกตาราง',
                            ),
                          ],
                          if (step == 2) ...settings().skip(4),
                          const SizedBox(height: 12),
                          if (step == 3)
                            Wrap(
                              spacing: 16,
                              runSpacing: 12,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (preview.isNotEmpty || widget.canDelete) ...[
                                  const Text('รายการรอบการลงเวลา'),
                                  combo(
                                    'ประจำปี',
                                    displayYear,
                                    {
                                      for (int y = year; y <= endYear; y++)
                                        y: '$y',
                                    },
                                    (v) => displayYear = v,
                                    width: 140,
                                  ),
                                ],
                                OutlinedButton.icon(
                                  onPressed: busy || preview.isEmpty
                                      ? null
                                      : () => setState(() {
                                          preview.clear();
                                          periodIndexes.clear();
                                          overrides.clear();
                                          daysOff.clear();
                                          error = '';
                                          info = '';
                                        }),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Theme.of(
                                      context,
                                    ).colorScheme.error,
                                    side: BorderSide(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.error,
                                    ),
                                  ),
                                  icon: const Icon(Icons.restart_alt),
                                  label: const Text('เริ่มต้นใหม่'),
                                ),
                                if (widget.canDelete) ...[
                                  OutlinedButton.icon(
                                    onPressed: null,
                                    icon: const Icon(Icons.delete_outline),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Theme.of(
                                        context,
                                      ).colorScheme.error,
                                      side: BorderSide(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.error,
                                      ),
                                    ),
                                    label: const Text('ลบเฉพาะปีที่เลือก'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: null,
                                    icon: const Icon(Icons.delete_outline),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Theme.of(
                                        context,
                                      ).colorScheme.error,
                                      side: BorderSide(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.error,
                                      ),
                                    ),
                                    label: const Text(
                                      'ลบทั้งหมดที่ยังไม่ได้ใช้งาน',
                                    ),
                                  ),
                                ],
                              ],
                            ),
                        ],
                      );
                      final results = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (step == 3 && preview.isNotEmpty) ...[
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (rule != CalendarRule.weekly)
                                      Container(
                                        width: double.infinity,
                                        color: timeUiTokens.primaryColor
                                            .withValues(alpha: .10),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 14,
                                        ),
                                        child: SingleChildScrollView(
                                          scrollDirection: Axis.horizontal,
                                          child: Row(
                                            children: [
                                              SizedBox(
                                                width: 42,
                                                child: Text('ID'),
                                              ),
                                              SizedBox(
                                                width: 202,
                                                child: Text(
                                                  'รอบวันที่บันทึกเวลา',
                                                ),
                                              ),
                                              SizedBox(
                                                width: 217,
                                                child: Text('ตารางทำงาน'),
                                              ),
                                              Text('วันหยุด'),
                                            ],
                                          ),
                                        ),
                                      ),
                                    if (rule == CalendarRule.weekly)
                                      for (final g in const [
                                        ScheduleOption(0, '', ''),
                                      ]) ...[
                                        for (
                                          var weekday = 0;
                                          weekday < 7;
                                          weekday++
                                        )
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 6,
                                            ),
                                            child: Wrap(
                                              spacing: 12,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                SizedBox(
                                                  width: 100,
                                                  child: Text(
                                                    weekdays[weekday],
                                                  ),
                                                ),
                                                combo(
                                                  'ตารางทำงาน',
                                                  overrides[(
                                                        g.id,
                                                        -weekday - 1,
                                                      )] ??
                                                      (defaultDaysOff.contains(
                                                            weekday + 1,
                                                          )
                                                          ? 0
                                                          : (sequence
                                                                    .where(
                                                                      (id) =>
                                                                          id >
                                                                          0,
                                                                    )
                                                                    .isEmpty
                                                                ? -1
                                                                : sequence
                                                                      .where(
                                                                        (id) =>
                                                                            id >
                                                                            0,
                                                                      )
                                                                      .toList()[weekday %
                                                                      sequence
                                                                          .where(
                                                                            (
                                                                              id,
                                                                            ) =>
                                                                                id >
                                                                                0,
                                                                          )
                                                                          .length])),
                                                  shifts,
                                                  (v) =>
                                                      overrides[(
                                                            g.id,
                                                            -weekday - 1,
                                                          )] =
                                                          v,
                                                ),
                                              ],
                                            ),
                                          ),
                                      ]
                                    else
                                      for (var i = 0; i < preview.length; i++)
                                        if (preview[i].start.year ==
                                            displayYear)
                                          for (final g in const [
                                            ScheduleOption(0, '', ''),
                                          ])
                                            Column(
                                              children: [
                                                Container(
                                                  width: double.infinity,
                                                  margin:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 5,
                                                      ),
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 14,
                                                        horizontal: 8,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: Colors.white,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          4,
                                                        ),
                                                  ),
                                                  child: SingleChildScrollView(
                                                    scrollDirection:
                                                        Axis.horizontal,
                                                    child: Wrap(
                                                      spacing: 12,
                                                      runSpacing: 8,
                                                      crossAxisAlignment:
                                                          WrapCrossAlignment
                                                              .center,
                                                      children: [
                                                        SizedBox(
                                                          width: 30,
                                                          child: Text(
                                                            '${preview.take(i).where((span) => span.start.year == displayYear).length + 1}',
                                                          ),
                                                        ),
                                                        SizedBox(
                                                          width: 190,
                                                          child: Text(
                                                            '${listDate(preview[i].start)} – ${listDate(preview[i].end)}',
                                                          ),
                                                        ),
                                                        combo(
                                                          'ตารางทำงาน',
                                                          shift(g.id, i),
                                                          shifts,
                                                          (v) =>
                                                              overrides[(
                                                                    g.id,
                                                                    i,
                                                                  )] =
                                                                  v,
                                                          showLabel: false,
                                                        ),
                                                        for (
                                                          var d = 1;
                                                          d <= 7;
                                                          d++
                                                        )
                                                          FilterChip(
                                                            label: Text(
                                                              weekdays[d - 1],
                                                            ),
                                                            selectedColor:
                                                                Theme.of(
                                                                      context,
                                                                    )
                                                                    .colorScheme
                                                                    .errorContainer,
                                                            checkmarkColor:
                                                                Theme.of(
                                                                      context,
                                                                    )
                                                                    .colorScheme
                                                                    .onErrorContainer,
                                                            labelStyle: TextStyle(
                                                              color:
                                                                  (daysOff[(
                                                                            g.id,
                                                                            i,
                                                                          )] ??
                                                                          defaultDaysOff)
                                                                      .contains(
                                                                        d,
                                                                      )
                                                                  ? Theme.of(
                                                                          context,
                                                                        )
                                                                        .colorScheme
                                                                        .onErrorContainer
                                                                  : null,
                                                            ),
                                                            selected:
                                                                (daysOff[(
                                                                          g.id,
                                                                          i,
                                                                        )] ??
                                                                        defaultDaysOff)
                                                                    .contains(
                                                                      d,
                                                                    ),
                                                            onSelected: (v) =>
                                                                setState(() {
                                                                  final selected =
                                                                      daysOff.putIfAbsent(
                                                                        (
                                                                          g.id,
                                                                          i,
                                                                        ),
                                                                        () => {
                                                                          ...defaultDaysOff,
                                                                        },
                                                                      );
                                                                  if (v) {
                                                                    selected
                                                                        .add(d);
                                                                  } else {
                                                                    selected
                                                                        .remove(
                                                                          d,
                                                                        );
                                                                  }
                                                                }),
                                                          ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                                const Divider(),
                                              ],
                                            ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          controls,
                          const SizedBox(height: 4),
                          results,
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => Navigator.pop(context, deletedSaved),
                icon: const Icon(Icons.close),
                label: const Text('ปิด'),
              ),
              if (step > 1)
                OutlinedButton(
                  onPressed: busy ? null : () => setState(() => step--),
                  child: const Text('ย้อนกลับ'),
                ),
              FilledButton(
                onPressed: busy
                    ? null
                    : step == 1
                    ? () => goToStep(2)
                    : step == 2
                    ? generate
                    : (preview.isEmpty ? null : save),
                child: Text(
                  step == 1
                      ? 'ถัดไป'
                      : step == 2
                      ? 'ช่วยสร้างช่วงวันที่'
                      : 'บันทึกตาราง',
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
