import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import '../rotation_patterns/annual_calendar.dart';
import '../time/time_feature_host.dart';
import 'employee_schedule_models.dart';
import 'employee_schedule_repository.dart';

typedef ReviewRow = Map<String, dynamic>;

class EmployeeReviewPanel extends StatefulWidget {
  const EmployeeReviewPanel({
    super.key,
    required this.api,
    required this.options,
    required this.editable,
  });
  final JsonApiClient api;
  final ScheduleLookups options;
  final bool editable;
  @override
  State<EmployeeReviewPanel> createState() => _ReviewState();
}

class _ReviewState extends State<EmployeeReviewPanel> {
  static const path = EmployeeScheduleRepository.path;
  final today = calendarDay(timeUiTokens.businessDate);
  late DateTime reference = today,
      asOf = today,
      from = DateTime.utc(today.year, today.month),
      to = DateTime.utc(today.year, today.month + 1, 0);
  List<ReviewRow> people = [], days = [];
  int? employee, filter;
  String criterion = 'แผนก', query = '', problem = '', cycleName = '';
  bool cycle = false, offOnly = false, photos = false, loading = true;
  bool dutyEditable = false;
  int loadId = 0, directoryId = 0;
  final images = <int, Future<Uint8List?>>{};
  @override
  void initState() {
    super.initState();
    filter = widget.options.departments.firstOrNull?.id;
    permissions();
    dutyPermissions();
    directory();
  }

  Future<void> dutyPermissions() async {
    try {
      final result = await widget.api.get('$path/duty-roster/lookups') as Map;
      if (mounted) setState(() => dutyEditable = result['canEdit'] == true);
    } catch (_) {
      if (mounted) setState(() => dutyEditable = false);
    }
  }

  Future<void> permissions() async {
    try {
      final points =
          await widget.api.get(
                '/api/company/sub-permissions/current',
                query: {'menuCode': '10001'},
              )
              as List;
      if (mounted) {
        setState(
          () => photos =
              points.contains('*') || points.contains('SHOW_EMPLOYEE_IMAGE'),
        );
      }
    } catch (_) {
      /* Missing photo permission keeps the text-only list. */
    }
  }

  Future<Uint8List?> image(int id) async {
    try {
      final result =
          await widget.api.get('/api/company/employees/$id/image') as Map?;
      final value = result?['imageDataBase64'];
      return value is String ? base64Decode(value) : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<ReviewRow>> fetch(
    String route,
    DateTime start,
    DateTime end,
  ) async =>
      (await widget.api.get(
                route,
                query: {
                  'from': scheduleDate(start),
                  'to': scheduleDate(end),
                  if (route.endsWith('/roster')) 'includeAll': 'true',
                  if (route.endsWith('/review')) 'includeDuty': 'true',
                },
              )
              as List)
          .cast<ReviewRow>();
  Future<void> directory() async {
    final request = ++directoryId;
    ++loadId;
    setState(() {
      loading = true;
      problem = '';
      days = [];
    });
    try {
      final result = await fetch('$path/roster', asOf, asOf);
      if (!mounted || request != directoryId) return;
      setState(() => people = result);
      syncSelection();
    } catch (e) {
      if (mounted && request == directoryId) {
        setState(() {
          people = [];
          employee = null;
          loading = false;
          problem = timeErrorText(e);
        });
      }
    }
  }

  String full(ReviewRow p) => [
    p['name'],
    if ((p['nick'] ?? '').toString().trim().isNotEmpty) '(${p['nick']})',
  ].join(' ');
  String shown(ReviewRow p) => full(p);
  List<ReviewRow> get visible => people.where((p) {
    final value = switch (criterion) {
      'แผนก' => p['department'],
      'กลุ่มทำงาน' => p['groupId'] ?? -1,
      _ => p['dayOff'] == true ? -1 : p['shiftId'] ?? -2,
    };
    return (filter == null || filter == value) &&
        full(p).toLowerCase().contains(query.toLowerCase().trim());
  }).toList();
  void syncSelection() {
    final list = visible;
    final id = list.any((p) => p['employeeId'] == employee)
        ? employee
        : list.firstOrNull?['employeeId'] as int?;
    setState(() => employee = id);
    loadDays();
  }

  String fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  DateTime day(dynamic s) => calendarDay(DateTime.parse(s as String));
  DateTimeRange? span(ReviewRow row) {
    if (row['anchor'] == null || row['rule'] == null) return null;
    final anchor = day(row['anchor']);
    DateTime start, end;
    if (row['rule'] == 'WEEKLY') {
      start = reference.subtract(Duration(days: reference.weekday - 1));
      end = start.add(const Duration(days: 6));
    } else {
      final monthly = row['rule'] == 'MONTHLY';
      if (!monthly && row['rule'] != 'INTERVAL') return null;
      if (!monthly && row['interval'] == null) return null;
      final cuts = monthly
          ? (row['cuts'] ?? '')
                .toString()
                .split(',')
                .map((s) => int.tryParse(s.trim()) ?? 0)
                .toList()
          : [1];
      final spans = [
        for (final year in [reference.year - 1, reference.year])
          ...rotationSpans(
            year: year,
            anchor: anchor,
            rule: monthly ? CalendarRule.monthly : CalendarRule.interval,
            interval: row['interval'] ?? 7,
            monthlyStarts: cuts,
          ),
      ];
      final selected = spans
          .where(
            (s) => !reference.isBefore(s.start) && !reference.isAfter(s.end),
          )
          .firstOrNull;
      if (selected == null) return null;
      start = selected.start;
      end = selected.end;
    }
    if (row['start'] != null && day(row['start']).isAfter(start)) {
      start = day(row['start']);
    }
    if (row['end'] != null && day(row['end']).isBefore(end)) {
      end = day(row['end']);
    }
    return DateTimeRange(start: start, end: end);
  }

  Future<void> loadDays() async {
    final id = employee, request = ++loadId;
    setState(() {
      days = [];
      loading = id != null;
      problem = '';
      cycleName = '';
    });
    if (id == null) return;
    final route = '$path/employees/$id/review';
    try {
      var start = from, end = to;
      if (cycle) {
        final selected = (await fetch(
          route,
          reference,
          reference,
        )).singleOrNull;
        if (!mounted || request != loadId) return;
        final period = selected == null ? null : span(selected);
        if (period == null) {
          setState(() {
            loading = false;
            problem =
                'ไม่พบรอบการลงเวลาที่มีผลในวันที่เลือก กรุณาเลือกวันที่อื่นหรือดูตามช่วงวันที่';
          });
          return;
        }
        start = period.start;
        end = period.end;
        cycleName = '${selected!['pattern']} · ${fmt(start)} – ${fmt(end)}';
      }
      final result = await fetch(route, start, end);
      if (mounted && request == loadId) {
        setState(() {
          days = result;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted && request == loadId) {
        setState(() {
          loading = false;
          problem = timeErrorText(e);
        });
      }
    }
  }

  Future<DateTime?> pick(DateTime date) async {
    final chosen = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
    );
    return chosen == null ? null : calendarDay(chosen);
  }

  Future<DateTimeRange?> pickRange() {
    DateTime? start = from;
    DateTime? end = to;
    return showDialog<DateTimeRange>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => TimeActionDialog(
          title: 'เลือกช่วงวันที่',
          icon: Icons.date_range,
          maxWidth: 420,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: timeUiTokens.primaryColor.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  end == null
                      ? 'เริ่ม ${fmt(start!)} · เลือกวันที่สิ้นสุด'
                      : 'ช่วงที่เลือก  ${fmt(start!)} – ${fmt(end!)}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: timeUiTokens.primaryColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              CalendarDatePicker(
                initialDate: from,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100, 12, 31),
                onDateChanged: (date) => update(() {
                  final selected = calendarDay(date);
                  if (start == null ||
                      end != null ||
                      selected.isBefore(start!)) {
                    start = selected;
                    end = null;
                  } else {
                    end = selected;
                  }
                }),
              ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: end == null
                  ? null
                  : () => Navigator.pop(
                      dialogContext,
                      DateTimeRange(start: start!, end: end!),
                    ),
              child: const Text('ตกลง'),
            ),
          ],
        ),
      ),
    );
  }

  Widget combo<T>(
    String label,
    T value,
    Map<T, String> items,
    ValueChanged<T> change,
  ) => DropdownButtonFormField<T>(
    key: ValueKey((label, value)),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final e in items.entries)
        DropdownMenuItem(
          value: e.key,
          child: Text(e.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) {
      if (v != null) change(v);
    },
  );
  Future<void> edit(ReviewRow row) async {
    final id = employee!;
    final isDuty = row['isOnDuty'] == true;
    final display = shown(people.firstWhere((p) => p['employeeId'] == id));
    final original = row['off'] == true ? -1 : row['shiftId'] as int?;
    final options = {
      for (final s in widget.options.shifts) s.id: s.name,
      -1: 'วันหยุด',
      if (!isDuty && row['version'] != '') -2: 'คืนตารางตามกลุ่มและวันหยุดสาขา',
    };
    int? shift = options.containsKey(original) ? original : null;
    var note = (row['reason'] ?? '').toString(), busy = false, error = '';
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => TimeActionDialog(
          title: 'แก้กะเฉพาะวัน',
          icon: Icons.edit_calendar_outlined,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$display · ${fmt(day(row['date']))}'),
              Text(
                "กะเดิม · ${row['off'] == true ? 'วันหยุด' : row['shiftName'] ?? 'ยังไม่กำหนด'}",
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                initialValue: shift,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'กะใหม่'),
                items: [
                  for (final s in options.entries)
                    DropdownMenuItem(value: s.key, child: Text(s.value)),
                ],
                onChanged: busy ? null : (v) => update(() => shift = v),
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: note,
                enabled: !busy,
                maxLength: 1000,
                decoration: const InputDecoration(labelText: 'หมายเหตุ'),
                onChanged: (s) => note = s,
              ),
              if (error.isNotEmpty)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: busy ? null : () => Navigator.pop(ctx),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: busy || shift == null
                  ? null
                  : () async {
                      update(() {
                        busy = true;
                        error = '';
                      });
                      try {
                        await widget.api.post(
                          isDuty ? '$path/duty-roster' : '$path/employees/$id/review',
                          body: isDuty ? [{
                            'employeeId': id,
                            'workDate': row['date'],
                            'shiftTemplateId': shift! < 0 ? null : shift,
                            'isDayOff': shift == -1,
                            'rowVersion': row['version'],
                            'reason': note.trim(),
                          }] : {
                            'restore': shift == -2,
                            'workDate': row['date'],
                            'shiftTemplateId': shift! < 0 ? null : shift,
                            'isDayOff': shift == -1,
                            'rowVersion': row['version'],
                            'reason': note.trim(),
                          },
                        );
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        if (ctx.mounted) {
                          update(() {
                            busy = false;
                            error = timeErrorText(e);
                          });
                        }
                      }
                    },
              child: const Text('บันทึก'),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) {
      await directory();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('บันทึกกะเฉพาะวันแล้ว')));
      }
    }
  }

  Future<void> searchFilter(Map<int, String> choices) async {
    var search = '';
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final matches = choices.entries
              .where(
                (entry) =>
                    entry.value.toLowerCase().contains(search.toLowerCase()),
              )
              .toList();
          return TimeActionDialog(
            title: 'ค้นหา$criterion',
            icon: Icons.search,
            content: SizedBox(
              width: 420,
              height: 380,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'ค้นหา$criterion',
                      prefixIcon: const Icon(Icons.search),
                    ),
                    onChanged: (value) => update(() => search = value.trim()),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView.separated(
                      itemCount: matches.length,
                      separatorBuilder: (_, _) =>
                          const Divider(height: 1, thickness: .6),
                      itemBuilder: (_, index) => ListTile(
                        title: Text(matches[index].value),
                        onTap: () =>
                            Navigator.pop(dialogContext, matches[index].key),
                      ),
                    ),
                  ),
                  if (matches.isEmpty) const Text('ไม่พบข้อมูล'),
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
    if (!mounted || selected == null) return;
    setState(() => filter = selected == 0 ? null : selected);
    syncSelection();
  }

  Widget sidebar() {
    final items = criterion == 'แผนก'
        ? widget.options.departments
        : criterion == 'กลุ่มทำงาน'
        ? widget.options.groups
        : widget.options.shifts;
    final list = visible;
    final choices = <int, String>{
      0: 'ทั้งหมด',
      for (final i in items) i.id: i.name,
      if (criterion == 'กลุ่มทำงาน') -1: 'ยังไม่มีกลุ่ม',
      if (criterion == 'กะทำงาน') ...{-1: 'วันหยุด', -2: 'ยังไม่กำหนด'},
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('เลือกพนักงาน', style: timeUiTokens.sectionStyle),
        const SizedBox(height: 14),
        combo(
          'ค้นหาตาม',
          criterion,
          {
            for (final c in ['แผนก', 'กลุ่มทำงาน', 'กะทำงาน']) c: c,
          },
          (v) {
            setState(() {
              criterion = v;
              filter = v == 'แผนก'
                  ? widget.options.departments.firstOrNull?.id
                  : null;
            });
            syncSelection();
          },
        ),
        const SizedBox(height: 12),
        TextFormField(
          key: ValueKey((criterion, filter)),
          initialValue: choices[filter ?? 0] ?? 'ทั้งหมด',
          readOnly: true,
          onTap: () => searchFilter(choices),
          decoration: InputDecoration(
            labelText: criterion,
            suffixIcon: IconButton(
              tooltip: 'ค้นหา$criterion',
              onPressed: () => searchFilter(choices),
              icon: const Icon(Icons.search),
            ),
          ),
        ),
        if (criterion == 'กะทำงาน')
          TextButton(
            onPressed: () async {
              final v = await pick(asOf);
              if (v != null && mounted) {
                asOf = v;
                directory();
              }
            },
            child: Text('กะ ณ วันที่ ${fmt(asOf)}'),
          ),
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(
            labelText: 'ค้นหาชื่อหรือชื่อเล่น',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (s) {
            query = s;
            syncSelection();
          },
        ),
        const SizedBox(height: 8),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('ไม่พบพนักงาน'))
              : ListView.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, thickness: 0.6),
                  itemBuilder: (c, i) {
                    final p = list[i], id = p['employeeId'] as int;
                    return ListTile(
                      selected: id == employee,
                      selectedTileColor: timeUiTokens.primaryColor.withValues(
                        alpha: .09,
                      ),
                      leading: photos
                          ? FutureBuilder<Uint8List?>(
                              future: images.putIfAbsent(id, () => image(id)),
                              builder: (_, s) => CircleAvatar(
                                backgroundImage: s.data == null
                                    ? null
                                    : MemoryImage(s.data!),
                                child: s.data == null
                                    ? const Icon(Icons.person_outline)
                                    : null,
                              ),
                            )
                          : null,
                      title: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Text(shown(p)),
                        if (p['isOnDuty'] == true)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: timeUiTokens.primaryColor.withValues(alpha: .12), borderRadius: BorderRadius.circular(4)),
                            child: Text('เวร', style: TextStyle(color: timeUiTokens.primaryColor)),
                          ),
                      ]),
                      subtitle: Text(p['groupName'] ?? 'ยังไม่มีกลุ่ม'),
                      onTap: () {
                        employee = id;
                        loadDays();
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget dateBadge(DateTime d) {
    const labels = [
      'จันทร์',
      'อังคาร',
      'พุธ',
      'พฤหัสบดี',
      'ศุกร์',
      'เสาร์',
      'อาทิตย์',
    ];
    final color = [
      Colors.amber.shade900,
      Colors.pink.shade800,
      Colors.green.shade800,
      Colors.deepOrange.shade800,
      Colors.blue.shade800,
      Colors.purple.shade800,
      Colors.red.shade800,
    ][d.weekday - 1];
    return Row(
      children: [
        Text(fmt(d)),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            labels[d.weekday - 1],
            style: TextStyle(color: color, fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget detail() {
    final p = people.where((p) => p['employeeId'] == employee).firstOrNull;
    final holidays = days.where((d) => d['off'] == true).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (p != null) ...[
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(shown(p), style: timeUiTokens.captionStyle),
                    Text(
                      [
                        widget.options.departments
                                .where((d) => d.id == p['department'])
                                .firstOrNull
                                ?.name ??
                            'ยังไม่ระบุแผนก',
                        p['groupName'] ?? 'ยังไม่มีกลุ่ม',
                      ].join(' · '),
                    ),
                  ],
                ),
              ),
              if (photos)
                FutureBuilder<Uint8List?>(
                  future: images.putIfAbsent(
                    p['employeeId'] as int,
                    () => image(p['employeeId'] as int),
                  ),
                  builder: (_, snapshot) => CircleAvatar(
                    radius: 28,
                    backgroundImage: snapshot.data == null
                        ? null
                        : MemoryImage(snapshot.data!),
                    child: snapshot.data == null
                        ? const Icon(Icons.person_outline)
                        : null,
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 235,
              child: combo(
                'ตรวจสอบตาม',
                cycle,
                {true: 'รอบการลงเวลาของพนักงาน', false: 'ช่วงวันที่'},
                (v) {
                  cycle = v;
                  loadDays();
                },
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.date_range),
              label: Text(
                cycle
                    ? 'วันที่ในรอบ ${fmt(reference)}'
                    : '${fmt(from)} – ${fmt(to)}',
              ),
              onPressed: () async {
                if (cycle) {
                  final v = await pick(reference);
                  if (v == null || !mounted) return;
                  reference = v;
                } else {
                  final v = await pickRange();
                  if (v == null || !mounted) return;
                  from = calendarDay(v.start);
                  to = calendarDay(v.end);
                }
                loadDays();
              },
            ),
          ],
        ),
        if (cycleName.isNotEmpty || !cycle)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              cycle ? cycleName : 'ช่วงที่เลือก  ${fmt(from)} – ${fmt(to)}',
              style: TextStyle(
                color: timeUiTokens.primaryColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        const SizedBox(height: 12),
        const Divider(thickness: .6),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('ตารางทำงานรายวัน', style: timeUiTokens.sectionStyle),
            FilterChip(
              label: const Text('เฉพาะวันหยุด'),
              selected: offOnly,
              backgroundColor: Theme.of(
                context,
              ).colorScheme.error.withValues(alpha: .10),
              selectedColor: Theme.of(
                context,
              ).colorScheme.error.withValues(alpha: .20),
              labelStyle: TextStyle(color: Theme.of(context).colorScheme.error),
              checkmarkColor: Theme.of(context).colorScheme.error,
              onSelected: (v) => setState(() => offOnly = v),
            ),
            Text('${days.length} วัน'),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.error.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'วันหยุด $holidays วัน',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (loading)
          const LinearProgressIndicator()
        else if (problem.isNotEmpty)
          Text(problem)
        else if (days.isEmpty || offOnly && holidays == 0)
          Text(offOnly ? 'ไม่พบวันหยุดในช่วงที่เลือก' : 'ไม่พบข้อมูล')
        else
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: DataTable(
                      columnSpacing: 20,
                      horizontalMargin: 10,
                      dividerThickness: .6,
                      headingRowColor: WidgetStatePropertyAll(
                        timeUiTokens.primaryColor.withValues(alpha: .12),
                      ),
                      columns: [
                        for (final h in [
                          'วันที่ทำงาน',
                          'กะที่ใช้',
                          'เวลาเข้า – ออก',
                          'วันหยุด',
                          'ที่มา',
                          'หมายเหตุ',
                          'จัดการ',
                        ])
                          DataColumn(label: Text(h)),
                      ],
                      rows: [
                        for (final d in days)
                          if (!offOnly || d['off'] == true)
                            DataRow(
                              cells: [
                                DataCell(dateBadge(day(d['date']))),
                                DataCell(
                                  Text(
                                    d['off'] == true
                                        ? 'วันหยุด'
                                        : d['shiftName'] ?? 'ยังไม่กำหนด',
                                  ),
                                ),
                                DataCell(Text(d['times'] ?? '—')),
                                DataCell(
                                  d['off'] == true
                                      ? const Icon(
                                          Icons.check,
                                          color: Colors.red,
                                          semanticLabel: 'วันหยุด',
                                        )
                                      : const Text('—'),
                                ),
                                DataCell(Text(d['source'] ?? '—')),
                                DataCell(
                                  SizedBox(
                                    width: 110,
                                    child: Text(
                                      d['reason'] ?? '—',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                                DataCell(
                                  d['locked'] == true
                                      ? const Text('ปิดงวดแล้ว')
                                      : day(d['date']).isBefore(today) ||
                                            !(d['isOnDuty'] == true ? dutyEditable : widget.editable)
                                      ? const Text('อ่านอย่างเดียว')
                                      : TextButton(
                                          onPressed: () => edit(d),
                                          child: const Text('แก้ไข'),
                                        ),
                                ),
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
    );
  }

  Widget pane(Widget child) => ColoredBox(
    color: Colors.white,
    child: Padding(padding: const EdgeInsets.all(12), child: child),
  );
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (c, size) {
      if (size.maxWidth < 780) {
        return ListView(
          children: [
            SizedBox(height: 370, child: pane(sidebar())),
            const SizedBox(height: 8),
            SizedBox(height: 600, child: pane(detail())),
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 320, child: pane(sidebar())),
          const SizedBox(width: 8),
          Expanded(child: pane(detail())),
        ],
      );
    },
  );
}
