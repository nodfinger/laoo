import 'package:flutter/material.dart';
import '../employee_schedules/employee_schedule_models.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../employee_schedules/employee_schedule_repository.dart';
import '../time/time_feature_host.dart';

typedef _Cell = Map<String, dynamic>;

class WeeklyRosterDialog extends StatefulWidget {
  const WeeklyRosterDialog({super.key, required this.repository})
    : pageTitle = null;
  const WeeklyRosterDialog.page({
    super.key,
    required this.repository,
    required String title,
  }) : pageTitle = title;
  final String? pageTitle;
  final EmployeeScheduleRepository repository;
  @override
  State<WeeklyRosterDialog> createState() => _WeeklyRosterState();
}

class _WeeklyRosterState extends State<WeeklyRosterDialog> {
  late DateTime start;
  bool month = true, busy = true;
  String search = '', error = '';
  String? successMessage;
  int department = 0, group = 0;
  int? selectedEmployee;
  bool individualView = false, onlyDayOff = false;
  DateTime? individualFrom, individualTo;
  bool departmentInitialized = false;
  ScheduleLookups? options;
  List<_Cell> rows = [];
  final pending = <String, _Cell>{};
  static const weekdays = ['จ.', 'อ.', 'พ.', 'พฤ.', 'ศ.', 'ส.', 'อา.'];
  static const thaiMonths = [
    'มกราคม', 'กุมภาพันธ์', 'มีนาคม', 'เมษายน', 'พฤษภาคม', 'มิถุนายน',
    'กรกฎาคม', 'สิงหาคม', 'กันยายน', 'ตุลาคม', 'พฤศจิกายน', 'ธันวาคม',
  ];
  String get path => widget.pageTitle == null
      ? '${EmployeeScheduleRepository.path}/roster'
      : '${EmployeeScheduleRepository.path}/duty-roster';
  bool canEdit = true;
  String? menuCaption;
  static const lastMonthKey = 'time.weekly_roster.last_month';
  String label(DateTime d) => scheduleDate(d).split('-').reversed.join('/');
  String key(_Cell r) => "${r['employeeId']}/${r['date']}";
  DateTime day(int offset) =>
      DateTime(start.year, start.month, start.day + offset);
  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    start = DateTime(now.year, now.month);
    restoreMonth();
  }

  Future<void> restoreMonth() async {
    final preferences = await SharedPreferences.getInstance();
    final saved = DateTime.tryParse(preferences.getString(lastMonthKey) ?? '');
    if (!mounted) return;
    if (saved != null) start = DateTime(saved.year, saved.month);
    individualFrom ??= DateTime(start.year, start.month);
    individualTo ??= DateTime(start.year, start.month + 1, 0);
    await load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = '';
      rows = [];
    });
    try {
      if (widget.pageTitle != null) {
        final data = Map<String, dynamic>.from(
          await widget.repository.api.get('$path/lookups') as Map,
        );
        options = ScheduleLookups.fromJson(data);
        canEdit = data['canEdit'] == true;
        menuCaption = data['caption'] as String?;
      } else {
        options ??= await widget.repository.lookups(dutyGroups: true);
      }
      final from = individualView && individualFrom != null
          ? DateUtils.dateOnly(individualFrom!)
          : start;
      final end = individualView && individualTo != null
          ? DateUtils.dateOnly(individualTo!)
          : month
          ? DateTime(start.year, start.month + 1, 0)
          : day(6);
      final result =
          await widget.repository.api.get(
                path,
                query: {'from': scheduleDate(from), 'to': scheduleDate(end)},
              )
              as List;
      if (mounted) {
        setState(() {
          rows = result.map((r) => _Cell.from(r as Map)).toList();
          final available = departments;
          if (!departmentInitialized || !available.containsKey(department)) {
            department = available.keys.firstWhere(
              (id) => id != 0,
              orElse: () => 0,
            );
            departmentInitialized = department != 0;
          }
          final people = individualPeople(rows);
          if (selectedEmployee == null ||
              !people.any((r) => r['employeeId'] == selectedEmployee)) {
            selectedEmployee = people.isEmpty ? null : people.first['employeeId'] as int;
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = timeErrorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> move(DateTime value, bool monthly) async {
    month = monthly;
    start = monthly
        ? DateTime(value.year, value.month)
        : DateUtils.dateOnly(value);
    if (individualView && monthly) {
      individualFrom = start;
      individualTo = DateTime(start.year, start.month + 1, 0);
    }
    if (monthly) {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(lastMonthKey, scheduleDate(start));
      if (!mounted) return;
    }
    await load();
  }

  Widget filter(
    String title,
    int value,
    Map<int, String> values,
    ValueChanged<int> change, {
    bool externalLabel = false,
  }) {
    return SizedBox(
      width: 230,
      child: InkWell(
        onTap: () async {
          var query = '';
          final selected = await showDialog<int>(
            context: context,
            builder: (c) => StatefulBuilder(
              builder: (c, update) => TimeActionDialog(
                icon: Icons.search,
                title: 'ค้นหา$title',
                content: SizedBox(
                  width: 420,
                  height: 360,
                  child: Column(
                    children: [
                      TextField(
                        decoration: const InputDecoration(
                          labelText: 'ค้นหา',
                          prefixIcon: Icon(Icons.search),
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) =>
                            update(() => query = v.trim().toLowerCase()),
                      ),
                      Expanded(
                        child: ListView(
                          children: [
                            for (final e in values.entries.where(
                              (e) => e.value.toLowerCase().contains(query),
                            ))
                              Column(
                                children: [
                                  ListTile(
                                    title: Text(e.value),
                                    onTap: () => Navigator.pop(c, e.key),
                                  ),
                                  const Divider(height: 1, thickness: 0.6),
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
                    onPressed: () => Navigator.pop(c),
                    child: const Text('ปิด'),
                  ),
                ],
              ),
            ),
          );
          if (selected != null && mounted) change(selected);
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: externalLabel ? null : title,
            isDense: externalLabel,
            suffixIcon: const Icon(Icons.search),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(4)),
          ),
          child: Text(
            values[value] ?? '',
            style: Theme.of(context).textTheme.bodyMedium,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }

  Widget find(String title, ValueChanged<String> change) => SizedBox(
    width: 210,
    child: TextField(
      decoration: InputDecoration(
        labelText: title,
        prefixIcon: const Icon(Icons.search),
        border: const OutlineInputBorder(),
      ),
      onChanged: change,
    ),
  );
  bool matches(_Cell r, int dep, String query) =>
      (dep == 0 || r['department'] == dep) &&
      "${r['name']} ${r['nick'] ?? ''}".toLowerCase().contains(
        query.trim().toLowerCase(),
      );
  bool groupMatches(_Cell r) =>
      r['isOnDuty'] == true && (group == 0 || r['groupId'] == group);
  Map<int, String> dutyDepartments(List<_Cell> source) {
    final ids = source
        .where((row) => row['isOnDuty'] == true)
        .map((row) => row['department'])
        .whereType<int>()
        .toSet();
    return {
      0: 'ทุกแผนก',
      for (final item in options!.departments)
        if (ids.contains(item.id)) item.id: item.name,
    };
  }

  Map<int, String> get departments => dutyDepartments(rows);
  List<_Cell> individualPeople(List<_Cell> source) {
    final result = <int, _Cell>{};
    for (final row in source) {
      if (row['isOnDuty'] == true &&
          matches(row, department, search) &&
          (group == 0 || row['groupId'] == group)) {
        result[row['employeeId'] as int] = row;
      }
    }
    return result.values.toList()
      ..sort((a, b) => employeeName(a).compareTo(employeeName(b)));
  }

  void keepSelectedEmployee() {
    final people = individualPeople(rows);
    if (!people.any((r) => r['employeeId'] == selectedEmployee)) {
      selectedEmployee = people.isEmpty ? null : people.first['employeeId'] as int;
    }
  }
  int? savedSelection(_Cell row) =>
      row['dayOff'] == true ? -1 : row['shiftId'] as int?;
  String employeeName(_Cell row) {
    final name = (row['name'] as String? ?? '').trim();
    final nick = (row['nick'] as String? ?? '').trim();
    if (name.isEmpty) return nick.isEmpty ? '-' : nick;
    return nick.isEmpty ? name : '$name ($nick)';
  }

  Widget editor(
    _Cell r,
    VoidCallback refresh, {
    double? width = 120,
    bool dense = false,
    bool summary = false,
    bool searchable = false,
  }) {
    final id = key(r), draft = pending[id];
    final frozen =
        !canEdit ||
        r['locked'] == true ||
        DateTime.parse(r['date']).isBefore(DateUtils.dateOnly(DateTime.now()));
    final unset = r['weeklyRoster'] == true ? -2 : -3;
    final saved = savedSelection(r);
    final selected = draft?['value'] as int? ?? saved ?? unset;
    final choices = <int, String>{
      unset: 'ยังไม่กำหนด',
      -1: 'วันหยุด',
      for (final shift in options!.shifts) shift.id: shift.name,
    };
    if (saved != null && !choices.containsKey(saved)) {
      choices[saved] = r['shiftName'] as String? ?? 'กะเดิม';
    }
    final textStyle = Theme.of(context).textTheme.bodySmall;
    Widget choiceLabel(int value) => Text(
      "${choices[value]}${value == saved && r['overridden'] == true ? ' •' : ''}",
      overflow: TextOverflow.ellipsis,
      style: textStyle?.copyWith(color: value == -1 ? Colors.red : null),
    );
    void select(int value) {
      setState(() {
        if (value == -3 || (r['overridden'] == true && value == saved)) {
          pending.remove(id);
        } else {
          pending[id] = {
            ...r,
            'value': value,
            'markUnassigned': summary && value == -2,
          };
        }
      });
      refresh();
    }

    final menu = PopupMenuButton<int>(
      key: ValueKey('roster-shift/$id'),
      enabled: !frozen,
      tooltip: 'เลือกกะทำงาน',
      initialValue: selected,
      itemBuilder: (_) => [
        for (final value in choices.keys)
          PopupMenuItem<int>(value: value, child: choiceLabel(value)),
      ],
      onSelected: select,
      child: SizedBox(
        height: dense ? 34 : 44,
        child: Row(
          children: [
            if (frozen) const Icon(Icons.lock_outline, size: 14),
            Expanded(child: choiceLabel(selected)),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    );
    return SizedBox(
      width: width,
      child: searchable
          ? Row(
              children: [
                Expanded(child: menu),
                IconButton(
                  icon: const Icon(Icons.search, size: 20),
                  tooltip: 'ค้นหากะทำงาน',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  onPressed: frozen
                      ? null
                      : () async {
                          var query = '';
                          final value = await showDialog<int>(
                            context: context,
                            builder: (c) => StatefulBuilder(
                              builder: (c, update) => TimeActionDialog(
                                icon: Icons.search,
                                title: 'ค้นหากะทำงาน',
                                content: SizedBox(
                                  height: 360,
                                  child: Column(
                                    children: [
                                      TextField(
                                        decoration: const InputDecoration(
                                          labelText: 'ค้นหากะทำงาน',
                                          prefixIcon: Icon(Icons.search),
                                          border: OutlineInputBorder(),
                                        ),
                                        onChanged: (v) => update(
                                          () => query = v.trim().toLowerCase(),
                                        ),
                                      ),
                                      Expanded(
                                        child: ListView(
                                          children: [
                                            for (final entry
                                                in choices.entries.where(
                                                  (e) => e.value
                                                      .toLowerCase()
                                                      .contains(query),
                                                ))
                                              Column(
                                                children: [
                                                  ListTile(
                                                    title: choiceLabel(
                                                      entry.key,
                                                    ),
                                                    onTap: () => Navigator.pop(
                                                      c,
                                                      entry.key,
                                                    ),
                                                  ),
                                                  const Divider(
                                                    height: 1,
                                                    thickness: 0.6,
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
                                    onPressed: () => Navigator.pop(c),
                                    child: const Text('ปิด'),
                                  ),
                                ],
                              ),
                            ),
                          );
                          if (value != null && mounted) select(value);
                        },
                ),
              ],
            )
          : menu,
    );
  }

  void fillWeek(List<_Cell> days) {
    final first = days.first;
    final value =
        pending[key(first)]?['value'] as int? ??
        (first['dayOff'] == true ? -1 : first['shiftId'] as int?);
    final today = DateUtils.dateOnly(DateTime.now());
    final unavailable = days.any(
      (r) =>
          !groupMatches(r) ||
          r['locked'] == true ||
          DateTime.parse(r['date']).isBefore(today),
    );
    if (value == null || unavailable) {
      showDialog<void>(
        context: context,
        builder: (c) => TimeActionDialog(
          icon: Icons.warning_amber,
          title: value == null
              ? 'ยังไม่ได้กำหนดกะวันแรก'
              : 'ไม่สามารถกำหนดครบ 7 วัน',
          content: Text(
            value == null
                ? 'กรุณากำหนดกะหรือวันหยุดของวันแรกก่อนใช้ช่วยกำหนด'
                : 'มีวันที่ผ่านมาแล้ว ปิดงวด หรือไม่ได้อยู่ในกลุ่มเข้าเวร กรุณาตรวจสอบช่วงวันที่',
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('ปิด'),
            ),
          ],
        ),
      );
      return;
    }
    setState(() {
      for (final r in days) {
        if (r['overridden'] == true &&
            (r['dayOff'] == true ? value == -1 : r['shiftId'] == value)) {
          pending.remove(key(r));
        } else {
          pending[key(r)] = {...r, 'value': value};
        }
      }
    });
  }

  Widget weekly() {
    final people = <int, List<_Cell>>{};
    for (final r in rows) {
      if (matches(r, department, search)) {
        (people[r['employeeId']] ??= []).add(r);
      }
    }
    people.removeWhere((_, days) => !days.any(groupMatches));
    if (people.isEmpty)
      return const Center(child: Text('ไม่พบพนักงานตามตัวกรอง'));
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SingleChildScrollView(
            child: SizedBox(
              width: constraints.maxWidth < 1040 ? 1040 : constraints.maxWidth,
              child: DataTable(
                headingRowColor: WidgetStatePropertyAll(
                  timeUiTokens.primaryColor.withAlpha(20),
                ),
                dividerThickness: 0.6,
                columnSpacing: 16,
                dataRowMinHeight: 54,
                dataRowMaxHeight: 54,
                horizontalMargin: 8,
                dataTextStyle: Theme.of(context).textTheme.bodySmall,
                headingTextStyle: Theme.of(context).textTheme.bodySmall,
                columns: [
                  const DataColumn(
                    columnWidth: FixedColumnWidth(210),
                    label: Text('พนักงาน'),
                  ),
                  const DataColumn(
                    columnWidth: FixedColumnWidth(112),
                    label: Flexible(
                      child: Text(
                        'กลุ่มตาราง',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  for (var i = 0; i < 7; i++)
                    DataColumn(
                      columnWidth: FlexColumnWidth(),
                      label: Flexible(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              weekdays[day(i).weekday - 1],
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: timeUiTokens.primaryColor,
                              ),
                            ),
                            Text(
                              label(day(i)),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
                rows: [
                  for (final days in people.values)
                    DataRow(
                      cells: [
                        DataCell(
                          SizedBox(
                            width: double.infinity,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Tooltip(
                                  message:
                                      'กำหนดวันที่แรก และกดที่ปุ่มกำหนด เพื่อใช้เป็นต้นแบบกำหนดในวันต่อไป',
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      minimumSize: const Size(0, 32),
                                      textStyle: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                    onPressed: canEdit
                                        ? () => fillWeek(days)
                                        : null,
                                    child: const Text('กำหนด'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    employeeName(days.first),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        DataCell(
                          Padding(
                            padding: const EdgeInsets.only(right: 20),
                            child: Text(
                              days
                                  .map((r) => r['groupName'] ?? 'ยังไม่มีกลุ่ม')
                                  .toSet()
                                  .join('\n'),
                            ),
                          ),
                        ),
                        for (final r in days)
                          DataCell(
                            Container(
                              height: double.infinity,
                              color:
                                  DateTime.parse(
                                    r['date'],
                                  ).difference(start).inDays.isEven
                                  ? timeUiTokens.primaryColor.withAlpha(12)
                                  : null,
                              alignment: Alignment.centerLeft,
                              child: groupMatches(r)
                                  ? Container(
                                      height: 34,
                                      alignment: Alignment.center,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: timeUiTokens.borderColor,
                                        ),
                                      ),
                                      child: editor(
                                        r,
                                        () {},
                                        dense: true,
                                        width: double.infinity,
                                      ),
                                    )
                                  : const Text('—'),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> openDay(DateTime date, {bool summary = false}) async {
    var dep = 0;
    var selectedGroup = summary ? group : 0, query = search;
    List<_Cell>? dayRows;
    String? loadError;
    bool savingDay = false;
    try {
      final result =
          await widget.repository.api.get(
                path,
                query: {'from': scheduleDate(date), 'to': scheduleDate(date)},
              )
              as List;
      dayRows = result.map((r) => _Cell.from(r as Map)).toList();
      final availableDepartments = dutyDepartments(dayRows);
      dep = summary && availableDepartments.containsKey(department)
          ? department
          : availableDepartments.keys.firstWhere(
              (id) => id != 0,
              orElse: () => 0,
            );
    } catch (e) {
      loadError = timeErrorText(e);
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final records = (dayRows ?? <_Cell>[])
              .where(
                (r) =>
                    r['date'] == scheduleDate(date) &&
                    r['isOnDuty'] == true &&
                    (!summary || r['weeklyRoster'] == true) &&
                    (selectedGroup == 0 ||
                        (selectedGroup == -1
                            ? r['groupId'] == null
                            : r['groupId'] == selectedGroup)) &&
                    matches(r, dep, query),
              )
              .toList();
          final grouped = <Object?, List<_Cell>>{};
          for (final row in records) {
            (grouped[row['groupId']] ??= []).add(row);
          }
          final recordKeys = records.map(key).toSet();
          return TimeActionDialog(
            icon: Icons.event,
            title: summary
                ? 'สรุปเวรตามกลุ่มตาราง · ${label(date)}'
                : 'กำหนดเวรวันที่ ${label(date)}',
            maxWidth: 740,
            content: Column(
              children: [
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    filter(
                      'แผนก',
                      dep,
                      dutyDepartments(dayRows ?? []),
                      (v) => update(() => dep = v),
                    ),
                    filter('กลุ่มตารางทำงาน', selectedGroup, {
                      0: 'ทุกกลุ่ม',
                      -1: 'ยังไม่มีกลุ่ม',
                      for (final g in options!.groups) g.id: g.name,
                    }, (v) => update(() => selectedGroup = v)),
                    TextFormFieldWrapper(
                      initial: search,
                      onChanged: (v) => update(() => query = v),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(),
                const SizedBox(height: 12),
                if (loadError != null)
                  Text(
                    'โหลดข้อมูลไม่สำเร็จ: $loadError',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  )
                else if (records.isEmpty)
                  const Text('ไม่พบพนักงานตามตัวกรอง'),
                if (summary)
                  for (final entries in grouped.values)
                    Card(
                      child: ExpansionTile(
                        initiallyExpanded: false,
                        shape: const Border(),
                        collapsedShape: const Border(),
                        title: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(entries.first['groupName'] ?? 'ยังไม่มีกลุ่ม'),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: timeUiTokens.primaryColor.withValues(
                                  alpha: .10,
                                ),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '${entries.length} คน',
                                style: TextStyle(
                                  color: timeUiTokens.primaryColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        children: [
                          for (final row in entries)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    color: timeUiTokens.primaryColor.withAlpha(
                                      35,
                                    ),
                                    width: 0.6,
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(child: Text(employeeName(row))),
                                  if (canEdit &&
                                      row['weeklyRoster'] == true) ...[
                                    OutlinedButton(
                                      onPressed:
                                          row['locked'] == true ||
                                              DateTime.parse(
                                                row['date'],
                                              ).isBefore(
                                                DateUtils.dateOnly(
                                                  DateTime.now(),
                                                ),
                                              )
                                          ? null
                                          : () {
                                              setState(
                                                () => pending[key(row)] = {
                                                  ...row,
                                                  'value': -2,
                                                  'markUnassigned': true,
                                                },
                                              );
                                              update(() {});
                                            },
                                      child: const Text('ยกเลิกกำหนด'),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Container(
                                    height: 40,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.outline,
                                      ),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: editor(
                                      row,
                                      () => update(() {}),
                                      width: 160,
                                      dense: true,
                                      summary: true,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                if (!summary && records.isNotEmpty)
                  LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minWidth: constraints.maxWidth,
                        ),
                        child: DataTable(
                          headingRowColor: WidgetStatePropertyAll(
                            timeUiTokens.primaryColor.withAlpha(20),
                          ),
                          dividerThickness: 0.6,
                          columns: [
                            const DataColumn(label: Text('พนักงาน')),
                            const DataColumn(label: Text('กลุ่มตาราง')),
                            DataColumn(
                              label: Row(
                                children: [
                                  const Text('กะทำงาน'),
                                  const SizedBox(width: 8),
                                  Tooltip(
                                    message:
                                        'กำหนดกะของพนักงานคนแรก แล้วกดปุ่มนี้เพื่อกำหนดให้พนักงานที่เหลือ',
                                    child: OutlinedButton(
                                      onPressed: !canEdit || records.isEmpty
                                          ? null
                                          : () {
                                              final first = records.first;
                                              final value =
                                                  pending[key(first)]?['value']
                                                      as int? ??
                                                  (first['dayOff'] == true
                                                      ? -1
                                                      : first['shiftId']
                                                            as int?);
                                              final today = DateUtils.dateOnly(
                                                DateTime.now(),
                                              );
                                              final unavailable = records.any(
                                                (r) =>
                                                    r['locked'] == true ||
                                                    DateTime.parse(
                                                      r['date'],
                                                    ).isBefore(today),
                                              );
                                              if (value == null ||
                                                  unavailable) {
                                                showDialog<void>(
                                                  context: context,
                                                  builder: (c) => TimeActionDialog(
                                                    icon: Icons.warning_amber,
                                                    title:
                                                        'ไม่สามารถช่วยกำหนดได้',
                                                    content: Text(
                                                      value == null
                                                          ? 'กรุณากำหนดกะหรือวันหยุดของพนักงานคนแรกก่อน'
                                                          : 'มีวันที่ย้อนหลังหรืองวดที่ปิดแล้ว กรุณาเลือกวันที่ที่แก้ไขได้',
                                                    ),
                                                    actions: [
                                                      OutlinedButton(
                                                        onPressed: () =>
                                                            Navigator.pop(c),
                                                        child: const Text(
                                                          'ปิด',
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                );
                                                return;
                                              }
                                              setState(() {
                                                for (final r in records.skip(
                                                  1,
                                                )) {
                                                  if (r['overridden'] == true &&
                                                      (r['dayOff'] == true
                                                          ? value == -1
                                                          : r['shiftId'] ==
                                                                value)) {
                                                    pending.remove(key(r));
                                                  } else {
                                                    pending[key(r)] = {
                                                      ...r,
                                                      'value': value,
                                                    };
                                                  }
                                                }
                                              });
                                              update(() {});
                                            },
                                      child: const Text('ช่วยกำหนด'),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          rows: [
                            for (final r in records)
                              DataRow(
                                cells: [
                                  DataCell(
                                    SizedBox(
                                      width: 240,
                                      child: Text(employeeName(r)),
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      r['groupName'] as String? ??
                                          'ยังไม่มีกลุ่ม',
                                    ),
                                  ),
                                  DataCell(
                                    Container(
                                      height: 40,
                                      alignment: Alignment.centerLeft,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.outline,
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: editor(
                                        r,
                                        () => update(() {}),
                                        width: null,
                                        dense: true,
                                        searchable: true,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (records.any(
                  (r) =>
                      r['locked'] == true ||
                      DateTime.parse(
                        r['date'],
                      ).isBefore(DateUtils.dateOnly(DateTime.now())),
                ))
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      '🔒 วันที่ย้อนหลังหรืองวดที่ปิดแล้วไม่สามารถแก้ไขได้',
                    ),
                  ),
              ],
            ),
            actions: [
              OutlinedButton(
                onPressed: savingDay ? null : () => Navigator.pop(context),
                child: const Text('ปิด'),
              ),
              FilledButton(
                onPressed:
                    savingDay ||
                        !pending.values.any(
                          (r) =>
                              r['date'] == scheduleDate(date) &&
                              (!summary || recordKeys.contains(key(r))),
                        )
                    ? null
                    : () async {
                        final changes = pending.values
                            .where(
                              (r) =>
                                  r['date'] == scheduleDate(date) &&
                                  (!summary || recordKeys.contains(key(r))),
                            )
                            .toList();
                        update(() => savingDay = true);
                        try {
                          await widget.repository.api.post(
                            path,
                            body: [
                              for (final r in changes)
                                {
                                  'employeeId': r['employeeId'],
                                  'workDate': r['date'],
                                  'isDayOff': r['value'] == -1,
                                  'restoreWeekly': r['value'] == -2,
                                  'markUnassigned': r['markUnassigned'] == true,
                                  'shiftTemplateId': (r['value'] as int) < 0
                                      ? null
                                      : r['value'],
                                  'rowVersion': r['version'],
                                  'reason': 'จัดเวรรายสัปดาห์',
                                },
                            ],
                          );
                          if (!mounted || !context.mounted) return;
                          setState(() {
                            for (final r in changes) {
                              pending.remove(key(r));
                            }
                          });
                          try {
                            final result =
                                await widget.repository.api.get(
                                      path,
                                      query: {
                                        'from': scheduleDate(date),
                                        'to': scheduleDate(date),
                                      },
                                    )
                                    as List;
                            final refreshed = result
                                .map((r) => _Cell.from(r as Map))
                                .toList();
                            if (!mounted || !context.mounted) return;
                            setState(() {
                              rows.removeWhere(
                                (r) => r['date'] == scheduleDate(date),
                              );
                              rows.addAll(refreshed);
                            });
                            update(() => dayRows = refreshed);
                          } catch (e) {
                            if (context.mounted)
                              update(
                                () => loadError =
                                    'บันทึกสำเร็จ แต่โหลดข้อมูลล่าสุดไม่สำเร็จ: ${timeErrorText(e)}',
                              );
                          }
                          if (context.mounted) {
                            await showDialog<void>(
                              context: context,
                              builder: (c) => TimeActionDialog(
                                icon: Icons.check_circle_outline,
                                title: 'บันทึกข้อมูลสำเร็จ',
                                content: const Text(
                                  'บันทึกการจัดเวรเรียบร้อยแล้ว',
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
                        } catch (e) {
                          if (!context.mounted) return;
                          await showDialog<void>(
                            context: context,
                            builder: (c) => TimeActionDialog(
                              icon: Icons.error_outline,
                              title: 'บันทึกข้อมูลไม่สำเร็จ',
                              content: Text(timeErrorText(e)),
                              actions: [
                                OutlinedButton(
                                  onPressed: () => Navigator.pop(c),
                                  child: const Text('ปิด'),
                                ),
                              ],
                            ),
                          );
                        } finally {
                          if (context.mounted) update(() => savingDay = false);
                        }
                      },
                child: const Text('บันทึก'),
              ),
            ],
          );
        },
      ),
    );
    if (mounted) await load();
  }

  Widget calendar() {
    final assigned = <String, Set<int>>{};
    for (final row in rows) {
      if (row['weeklyRoster'] == true &&
          matches(row, department, search) &&
          groupMatches(row)) {
        (assigned[row['date']] ??= <int>{}).add(row['employeeId'] as int);
      }
    }
    final cellHeight = MediaQuery.sizeOf(context).width <= 560 ? 56.0 : 80.0;
    final length = DateTime(start.year, start.month + 1, 0).day,
        offset = start.weekday - 1;
    return SingleChildScrollView(
      child: Table(
        border: TableBorder.all(
          color: timeUiTokens.primaryColor.withAlpha(55),
          width: 0.6,
        ),
        children: [
          TableRow(
            decoration: BoxDecoration(
              color: timeUiTokens.primaryColor.withAlpha(20),
            ),
            children: [
              for (final w in weekdays)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: Text(
                      w,
                      style: TextStyle(
                        color: timeUiTokens.primaryColor,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          for (var i = 0; i < (offset + length + 6) ~/ 7; i++)
            TableRow(
              children: [
                for (var j = 0; j < 7; j++)
                  if (i * 7 + j - offset + 1 < 1 ||
                      i * 7 + j - offset + 1 > length)
                    Container(
                      height: cellHeight,
                      color: Colors.grey.withAlpha(12),
                    )
                  else
                    InkWell(
                      onTap: () => openDay(day(i * 7 + j - offset)),
                      child: SizedBox(
                        height: cellHeight,
                        child: Padding(
                          padding: EdgeInsets.all(cellHeight == 56 ? 4 : 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${i * 7 + j - offset + 1}',
                                style: TextStyle(
                                  color: timeUiTokens.primaryColor,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (assigned[scheduleDate(
                                        day(i * 7 + j - offset),
                                      )]
                                      ?.isNotEmpty ??
                                  false)
                                InkWell(
                                  onTap: () => openDay(
                                    day(i * 7 + j - offset),
                                    summary: true,
                                  ),
                                  child: Container(
                                    margin: const EdgeInsets.only(top: 4),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: timeUiTokens.primaryColor
                                          .withAlpha(25),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      '${assigned[scheduleDate(day(i * 7 + j - offset))]!.length} คน',
                                      style: TextStyle(
                                        color: timeUiTokens.primaryColor,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
              ],
            ),
        ],
      ),
    );
  }

  _Cell? individualRow(DateTime date) {
    for (final row in rows) {
      if (row['employeeId'] == selectedEmployee &&
          row['date'] == scheduleDate(date) &&
          (group == 0 || row['groupId'] == group || row['isOnDuty'] != true)) return row;
    }
    return null;
  }

  String shiftDetails(_Cell row) {
    if (row['isOnDuty'] != true) return 'ไม่อยู่ในกลุ่มเข้าเวรตามวันที่เลือก';
    final name = row['shiftName'] as String?;
    if (name == null || name.isEmpty) return row['dayOff'] == true ? 'วันหยุด' : 'ยังไม่กำหนด';
    final sessions = row['sessions'] as List?;
    if (sessions != null && sessions.isNotEmpty) {
      String time(Object? value, Object? offset) {
        final days = (offset as num?)?.toInt() ?? 0;
        return '${value ?? ''}${days > 0 ? ' (+$days วัน)' : ''}';
      }
      final details = <String>[];
      for (final item in sessions.whereType<Map>()) {
        var sessionName = (item['name'] as String? ?? '').trim();
        if (sessionName.startsWith(name)) {
          sessionName = sessionName.substring(name.length).replaceFirst(RegExp(r'^[\s\-–:]+'), '');
        }
        final prefix = sessionName.isEmpty ? '' : '$sessionName ';
        details.add('$prefix${time(item['inTime'], item['inOffset'])}–${time(item['outTime'], item['outOffset'])}');
      }
      return [name, ...details].join('\n');
    }
    final session = row['sessionName'] as String?;
    final inTime = row['sessionIn'] as String?;
    final outTime = row['sessionOut'] as String?;
    final timing = inTime == null || outTime == null
        ? ''
        : ' · ${session ?? 'รอบลงเวลา'} $inTime–$outTime';
    return '$name$timing';
  }

  Future<void> showShiftReview() async {
    final from = individualView ? (individualFrom ?? start) : start;
    final to = individualView
        ? (individualTo ?? DateTime(start.year, start.month + 1, 0))
        : month ? DateTime(start.year, start.month + 1, 0) : day(6);
    final grouped = <String, Map<int, List<_Cell>>>{};
    for (final row in rows) {
      final shiftId = row['shiftId'] as int?;
      if (row['isOnDuty'] != true || row['dayOff'] == true || shiftId == null ||
          !matches(row, department, search) || !groupMatches(row)) continue;
      final date = row['date'] as String;
      ((grouped[date] ??= {})[shiftId] ??= []).add(row);
    }
    final dates = grouped.keys.toList()..sort();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => TimeActionDialog(
        icon: Icons.calendar_view_week,
        title: 'ตรวจสอบตามรอบลงเวลา',
        maxWidth: 900,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: timeUiTokens.primaryColor.withAlpha(20),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text('ช่วงวันที่ ${label(from)} – ${label(to)}',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            if (pending.isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text('แสดงข้อมูลที่บันทึกแล้ว กรุณาบันทึกเวรที่แก้ไขเพื่อดูข้อมูลล่าสุด'),
              ),
            if (dates.isEmpty)
              const Padding(padding: EdgeInsets.only(top: 20), child: Text('ไม่พบกะทำงานในช่วงวันที่เลือก')),
            for (final date in dates) ...[
              Padding(
                padding: const EdgeInsets.only(top: 20, bottom: 10),
                child: Text(label(DateTime.parse(date)),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              ),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 900 ? 4 :
                      constraints.maxWidth >= 550 ? 2 : 1;
                  final cardWidth = (constraints.maxWidth - 12 * (columns - 1)) / columns;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final entries in grouped[date]!.values)
                        SizedBox(
                          width: cardWidth,
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border.all(color: timeUiTokens.primaryColor.withAlpha(35)),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: ExpansionTile(
                              initiallyExpanded: false,
                              backgroundColor: timeUiTokens.primaryColor.withAlpha(10),
                              collapsedBackgroundColor: timeUiTokens.primaryColor.withAlpha(20),
                              title: Text(entries.first['shiftName'] ?? 'กะทำงาน',
                                  style: const TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Text('${entries.length} คน'),
                              childrenPadding: const EdgeInsets.all(12),
                              children: [
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(shiftDetails(entries.first).replaceFirst(
                                        RegExp(r'^[^\n?]+(?:\n| ? )?'), ''),
                                        style: Theme.of(context).textTheme.bodySmall),
                                      const SizedBox(height: 8),
                                      for (final row in entries)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 4),
                                          child: Text(employeeName(row)),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
        actions: [OutlinedButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('ปิด'))],
      ),
    );
  }

  Future<void> editIndividualDay(DateTime date, _Cell row) async {
    if (!canEdit || row['isOnDuty'] != true || row['locked'] == true ||
        DateTime.parse(row['date']).isBefore(DateUtils.dateOnly(DateTime.now()))) return;
    final saved = savedSelection(row);
    final choices = <int, String>{
      -3: 'ยังไม่กำหนด',
      -1: 'วันหยุด',
      for (final shift in options!.shifts) shift.id: shift.name,
    };
    if (saved != null && !choices.containsKey(saved)) {
      choices[saved] = row['shiftName'] as String? ?? 'กะเดิม';
    }
    final from = individualFrom ?? start;
    final to = individualTo ?? DateTime(start.year, start.month + 1, 0);
    final dates = [for (var d = from; !d.isAfter(to); d = DateTime(d.year, d.month, d.day + 1)) d];
    bool editable(_Cell? r, DateTime d) => r != null && r['isOnDuty'] == true &&
        r['locked'] != true && !d.isBefore(DateUtils.dateOnly(DateTime.now()));
    final eligible = dates.where((d) => editable(individualRow(d), d)).map(scheduleDate).toSet();
    final selectedDates = <String>{scheduleDate(date)};
    String dayFilter = 'all';
    int? dayValue(_Cell? r) => r == null ? null : (pending[key(r)]?['value'] as int? ?? savedSelection(r));
    var selection = pending[key(row)]?['value'] as int? ?? saved ?? -3;
    var saving = false;
    String? saveError;
    String? saveNotice;
    final savedDates = <String>{};
    final didSave = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => StatefulBuilder(builder: (c, update) => PopScope(canPop: !saving, child: TimeActionDialog(
        icon: Icons.event,
        title: 'กำหนดเวรรายบุคคล',
        maxWidth: 800,
        content: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Wrap(spacing: 24, runSpacing: 4, children: [
            Text('พนักงาน: ${employeeName(row)}', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            Text('ช่วงวันที่ ${label(from)} – ${label(to)}'),
          ]),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
          key: ValueKey(selection),
          value: selection,
          decoration: const InputDecoration(labelText: 'กะทำงาน'),
          items: [
            for (final e in choices.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) { if (v != null) update(() => selection = v); },
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilterChip(selected: dayFilter == 'work', onSelected: (_) => update(() => dayFilter = dayFilter == 'work' ? 'all' : 'work'), backgroundColor: timeUiTokens.primaryColor.withAlpha(30), label: Text('วันทำงาน ${dates.where((d) => (dayValue(individualRow(d)) ?? -1) >= 0).length} วัน')),
            FilterChip(selected: dayFilter == 'off', onSelected: (_) => update(() => dayFilter = dayFilter == 'off' ? 'all' : 'off'), backgroundColor: Theme.of(context).colorScheme.error.withAlpha(35), label: Text('วันหยุด ${dates.where((d) => dayValue(individualRow(d)) == -1).length} วัน')),
          ]),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            const Text('เลือกวันที่ต้องการกำหนด'),
            Checkbox(value: eligible.isNotEmpty && selectedDates.length == eligible.length,
              onChanged: (v) => update(() { selectedDates.clear(); if (v == true) selectedDates.addAll(eligible); })),
            const Text('เลือกทุกวันที่แก้ไขได้'),
            const SizedBox(width: 16),
            const Text('เลือกกะทำงาน → เลือกวันที่ทำงาน → กดปุ่มบันทึก'),
          ]),
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= 680 ? 4 : constraints.maxWidth >= 360 ? 2 : 1;
            final blockWidth = (constraints.maxWidth - (columns - 1) * 8) / columns;
            return Wrap(spacing: 8, runSpacing: 8, children: [
            for (final d in dates.where((d) { final v = dayValue(individualRow(d)); return dayFilter == 'all' || (dayFilter == 'off' ? v == -1 : v != null && v >= 0); })) Builder(builder: (context) {
              final id = scheduleDate(d);
              final current = individualRow(d);
              final checked = selectedDates.contains(id);
              final daySelection = checked && selection != -3 ? selection : dayValue(current);
              final isOff = daySelection == -1;
              final enabled = editable(current, d);
              final shifts = options!.shifts.where((s) => s.id == daySelection);
              final status = isOff ? 'วันหยุด' : daySelection == null ? 'ยังไม่กำหนด' : shifts.isNotEmpty ? shifts.first.name : current?['shiftName'] as String? ?? 'กะเดิม';
              void toggle() {
                update(() {
                  if (checked) { selectedDates.remove(id); } else {
                    selectedDates.add(id);
                  }
                });
              }
              return InkWell(
                onTap: enabled ? toggle : null,
                child: Container(width: blockWidth, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  decoration: BoxDecoration(
                    color: isOff ? Theme.of(context).colorScheme.error.withAlpha(35) : daySelection != null ? timeUiTokens.primaryColor.withAlpha(35) : enabled ? timeUiTokens.primaryColor.withAlpha(12) : Theme.of(context).disabledColor.withAlpha(20),
                    border: Border.all(color: checked ? timeUiTokens.primaryColor : timeUiTokens.borderColor),
                    borderRadius: BorderRadius.circular(4)),
                  child: Row(children: [
                    Checkbox(value: checked, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap, visualDensity: VisualDensity.compact, onChanged: enabled ? (_) => toggle() : null),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(weekdays[d.weekday - 1]), Text(label(d), maxLines: 1, style: Theme.of(context).textTheme.bodySmall), Align(alignment: Alignment.centerLeft, child: Container(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2), decoration: BoxDecoration(color: daySelection == null ? null : (isOff ? Theme.of(context).colorScheme.error : timeUiTokens.primaryColor).withAlpha(35), borderRadius: BorderRadius.circular(4)), child: Text(status, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall)))])),
                  ])),
              );
            }),
            ]);
          }),
          if (saveError != null) Text(saveError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (error.isNotEmpty) OutlinedButton(onPressed: saving ? null : () async {
            update(() => saving = true);
            await load();
            if (c.mounted) update(() { saving = false; saveError = error.isEmpty ? null : 'โหลดข้อมูลไม่สำเร็จ: $error'; });
          }, child: const Text('โหลดข้อมูลใหม่')),
          if (saveNotice != null) Text(saveNotice!, style: TextStyle(color: timeUiTokens.primaryColor)),
        ]),
        actions: [
          OutlinedButton(onPressed: saving ? null : () => Navigator.pop(c), child: const Text('ปิด')),
          FilledButton(onPressed: saving || error.isNotEmpty || selectedDates.isEmpty || selection == -3 ? null : () async {
            update(() { saving = true; saveError = null; saveNotice = null; });
            try {
              final targets = dates.where((d) => selectedDates.contains(scheduleDate(d))).map(individualRow).whereType<_Cell>().toList();
              await widget.repository.api.post(path, body: [
                for (final target in targets) {
                  'employeeId': target['employeeId'], 'workDate': target['date'],
                  'isDayOff': selection == -1, 'restoreWeekly': false,
                  'markUnassigned': false, 'shiftTemplateId': selection < 0 ? null : selection,
                  'rowVersion': target['version'] ?? '', 'reason': 'จัดเวรรายสัปดาห์',
                },
              ]);
              savedDates.addAll(targets.map(key));
              for (final id in savedDates) { pending.remove(id); }
              savedDates.clear();
              await load();
              if (c.mounted) update(() {
                saving = false;
                selectedDates.clear();
                if (error.isNotEmpty) {
                  saveError = 'บันทึกสำเร็จ แต่โหลดข้อมูลล่าสุดไม่สำเร็จ: $error';
                } else {
                  saveNotice = 'บันทึกการจัดเวรสำเร็จ';
                }
              });
            } catch (e) {
              if (c.mounted) update(() { saving = false; saveError = 'บันทึกไม่สำเร็จ: ${timeErrorText(e)}'; });
            }
          }, child: Text(saving ? 'กำลังบันทึก...' : 'บันทึก')),
        ],
      ))),
    );
    if (didSave != true || !mounted) return;
    for (final id in savedDates) { pending.remove(id); }
    await load();
    if (mounted) setState(() {
      if (error.isNotEmpty) {
        error = 'บันทึกสำเร็จ แต่โหลดข้อมูลล่าสุดไม่สำเร็จ: $error';
      } else {
        successMessage = 'บันทึกการจัดเวรสำเร็จ';
      }
    });
  }

  Future<void> applyIndividualRange() async {
    final from = individualFrom, to = individualTo;
    if (from == null || to == null || to.isBefore(from) || to.difference(from).inDays > 30) {
      setState(() => error = 'ช่วงวันที่ต้องไม่เกิน 31 วัน และวันที่เริ่มต้องไม่เกินวันที่สิ้นสุด');
      return;
    }
    await load();
  }

  Future<void> copyIndividualRoster() async {
    if (!canEdit || selectedEmployee == null) return;
    final sourceId = selectedEmployee!;
    final from = individualFrom ?? start;
    final to = individualTo ?? DateTime(start.year, start.month + 1, 0);
    final today = DateUtils.dateOnly(DateTime.now());
    final copyFrom = from.isBefore(today) ? today : from;
    final people = <int, _Cell>{};
    for (final r in rows) {
      if (r['isOnDuty'] == true && r['employeeId'] != sourceId) people[r['employeeId'] as int] = r;
    }
    var query = '';
    int? targetId;
    var copying = false;
    String? problem;
    String? copySuccess;
    var refreshNeeded = false;
    await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (c) => StatefulBuilder(builder: (c, update) => PopScope(canPop: !copying, child: TimeActionDialog(
        icon: Icons.copy, title: 'คัดลอกตารางเวร', maxWidth: 650,
        content: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: timeUiTokens.primaryColor.withAlpha(20), borderRadius: BorderRadius.circular(4)),
            child: Wrap(spacing: 24, runSpacing: 4, children: [
              Text('ต้นแบบ: ${employeeName(rows.firstWhere((r) => r['employeeId'] == sourceId))}', style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(copyFrom.isAfter(to) ? 'ช่วงวันที่เลือกผ่านมาแล้วทั้งหมด' : 'ช่วงวันที่ ${label(copyFrom)} – ${label(to)}', style: const TextStyle(fontWeight: FontWeight.bold)),
            ]),
          ),
          const SizedBox(height: 12),
          TextField(decoration: const InputDecoration(labelText: 'ค้นหาพนักงานปลายทาง', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()),
            onChanged: (v) => update(() => query = v.trim().toLowerCase())),
          SizedBox(height: 250, child: ListView(children: [
            for (final entry in people.entries.where((e) => employeeName(e.value).toLowerCase().contains(query)))
              ListTile(title: Text(employeeName(entry.value)), selected: targetId == entry.key,
                trailing: targetId == entry.key ? const Icon(Icons.check) : null,
                onTap: copying ? null : () => update(() => targetId = entry.key)),
          ])),
          if (problem != null) Text(problem!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (copySuccess != null) Text(copySuccess!, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
        ]),
        actions: [
          OutlinedButton(onPressed: copying ? null : () => Navigator.pop(c), child: const Text('ปิด')),
          FilledButton(onPressed: copying || refreshNeeded || targetId == null || copyFrom.isAfter(to) ? null : () async {
            final target = targetId!;
            final versions = <String, String>{};
            for (var d = copyFrom; !d.isAfter(to); d = DateTime(d.year,d.month,d.day + 1)) {
              final matches = rows.where((r) => r['employeeId'] == target && r['date'] == scheduleDate(d) && r['isOnDuty'] == true);
              if (matches.isEmpty) { update(() => problem = 'พนักงานปลายทางไม่ได้อยู่ในกลุ่มเข้าเวรตลอดช่วงวันที่เลือก'); return; }
              versions[scheduleDate(d)] = matches.first['version'] as String? ?? '';
            }
            final confirmed = await showDialog<bool>(context: c, builder: (confirmContext) => TimeActionDialog(
              icon: Icons.warning_amber, title: 'ยืนยันคัดลอกตารางเวร',
              content: Text('คัดลอกเวรไปยัง ${employeeName(people[target]!)} ช่วง ${label(copyFrom)} – ${label(to)}\nรวมวันที่ยังไม่กำหนด และแทนที่ตารางเดิมหรือไม่?${copyFrom != from ? '\nวันที่ก่อนปัจจุบันจะไม่ถูกเปลี่ยนแปลง' : ''}'),
              actions: [OutlinedButton(onPressed: () => Navigator.pop(confirmContext, false), child: const Text('ยกเลิก')),
                FilledButton(onPressed: () => Navigator.pop(confirmContext, true), child: const Text('ยืนยัน'))]));
            if (confirmed != true || !c.mounted) return;
            update(() { copying = true; problem = null; copySuccess = null; });
            try {
              await widget.repository.api.post('$path/copy', body: {'sourceEmployeeId': sourceId, 'targetEmployeeId': target,
                'from': scheduleDate(copyFrom), 'to': scheduleDate(to), 'targetVersions': versions});
              try {
                final result = await widget.repository.api.get(path, query: {
                  'from': scheduleDate(from), 'to': scheduleDate(to),
                }) as List;
                if (mounted) setState(() => rows = result.map((r) => _Cell.from(r as Map)).toList());
                if (c.mounted) update(() { copying = false; copySuccess = 'คัดลอกตารางเวรสำเร็จ'; });
              } catch (e) {
                if (c.mounted) update(() {
                  copying = false;
                  refreshNeeded = true;
                  problem = 'คัดลอกสำเร็จ แต่โหลดข้อมูลล่าสุดไม่สำเร็จ ${timeErrorText(e)} กรุณาปิดและโหลดตารางใหม่';
                });
              }
            } catch (e) { if (c.mounted) update(() { copying = false; problem = timeErrorText(e); }); }
          }, child: Text(copying ? 'กำลังคัดลอก...' : 'คัดลอกตารางเวร')),
        ],
      ))));
    if (refreshNeeded && mounted) await load();
  }

  Widget individualCalendar() {
    final people = individualPeople(rows);
    final person = people.firstWhere(
      (r) => r['employeeId'] == selectedEmployee,
      orElse: () => <String, dynamic>{},
    );
    final selectedPerson = person.isEmpty ? null : person;
    final from = individualFrom ?? start;
    final to = individualTo ?? DateTime(start.year, start.month + 1, 0);
    final dates = [for (var d = from; !d.isAfter(to); d = d.add(const Duration(days: 1))) d];
    var work = 0, off = 0;
    for (final date in dates) {
      final row = individualRow(date);
      final draft = row == null ? null : pending[key(row)]?['value'] as int?;
      if (draft == -1 || (draft == null && row?['dayOff'] == true)) {
        off++;
      } else if ((draft != null && draft >= 0) || (draft == null && row?['shiftId'] != null)) {
        work++;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(selectedPerson == null ? 'ยังไม่ได้เลือกพนักงาน' : employeeName(selectedPerson),
                style: Theme.of(context).textTheme.titleMedium),
            OutlinedButton.icon(onPressed: !canEdit || busy || selectedPerson == null ? null : copyIndividualRoster,
              icon: const Icon(Icons.copy), label: const Text('คัดลอกตารางเวร')),
            Text('ทำงาน $work วัน'),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.error.withAlpha(35),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text('วันหยุด $off วัน', style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontWeight: FontWeight.w700,
              )),
            ),
            FilterChip(label: const Text('แสดงเฉพาะวันหยุด'), selected: onlyDayOff,
              onSelected: (v) => setState(() => onlyDayOff = v)),
            OutlinedButton(onPressed: () async {
              final value = await showDatePicker(context: context, initialDate: from,
                firstDate: DateTime(1900), lastDate: DateTime(2199));
              if (value != null && mounted) setState(() => individualFrom = value);
            }, child: Text('ตั้งแต่ ${label(from)}')),
            OutlinedButton(onPressed: () async {
              final value = await showDatePicker(context: context, initialDate: to,
                firstDate: DateTime(1900), lastDate: DateTime(2199));
              if (value != null && mounted) setState(() => individualTo = value);
            }, child: Text('ถึง ${label(to)}')),
            FilledButton(onPressed: busy ? null : applyIndividualRange, child: const Text('แสดงช่วงวันที่')),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: SingleChildScrollView(
            child: Table(
              border: TableBorder.all(color: timeUiTokens.borderColor, width: .6),
              children: [
                TableRow(decoration: BoxDecoration(color: timeUiTokens.primaryColor.withAlpha(20)),
                  children: [for (final w in weekdays) Padding(padding: const EdgeInsets.all(10), child: Center(child: Text(w))) ]),
                for (var i = 0; i < (dates.length + (from.weekday - 1) + 6) ~/ 7; i++)
                  TableRow(children: [for (var j = 0; j < 7; j++) (() {
                    final index = i * 7 + j - from.weekday + 1;
                    if (index < 0 || index >= dates.length) return const SizedBox(height: 92);
                    final date = dates[index];
                    final row = individualRow(date);
                    final draft = row == null ? null : pending[key(row)]?['value'] as int?;
                    final isOff = draft == -1 || (draft == null && row?['dayOff'] == true);
                    final hidden = onlyDayOff && !isOff;
                    final draftShifts = options!.shifts.where((s) => s.id == draft);
                    final labelText = row == null
                        ? 'ยังไม่กำหนด'
                        : row['isOnDuty'] != true
                        ? 'ไม่อยู่ในกลุ่ม'
                        : isOff
                        ? 'วันหยุด'
                        : draft != null && draftShifts.isNotEmpty
                        ? draftShifts.first.name
                        : row['shiftName'] ?? 'ยังไม่กำหนด';
                    return InkWell(onTap: row == null ? null : () => editIndividualDay(date, row),
                      child: SizedBox(height: 92, child: Padding(padding: const EdgeInsets.all(8), child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                        children: [Text('${date.day}', style: TextStyle(color: timeUiTokens.primaryColor, fontWeight: FontWeight.w600)),
                          if (!hidden) Tooltip(message: draft != null ? '$labelText · ยังไม่บันทึก' : row == null ? 'ยังไม่กำหนด' : shiftDetails(row), child: Container(margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(color: isOff ? Theme.of(context).colorScheme.error.withAlpha(20) : timeUiTokens.primaryColor.withAlpha(20), borderRadius: BorderRadius.circular(4)), child: Text(draft == null ? labelText : '$labelText •', overflow: TextOverflow.ellipsis))) ]))));
                  })()]),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> save() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => TimeActionDialog(
        icon: Icons.fact_check_outlined,
        title: 'ยืนยันการจัดเวร',
        maxWidth: 680,
        content: Text(
          pending.values.any((r) => r['overridden'] == true)
              ? 'ยืนยันบันทึกการจัดเวร ${pending.length} รายการ โดยแทนที่เวรเฉพาะวันเดิมที่เลือกไว้?'
              : 'ยืนยันบันทึกการจัดเวร ${pending.length} รายการ?',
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
      busy = true;
      error = '';
    });
    try {
      await widget.repository.api.post(
        path,
        body: [
          for (final r in pending.values)
            {
              'employeeId': r['employeeId'],
              'workDate': r['date'],
              'isDayOff': r['value'] == -1,
              'restoreWeekly': r['value'] == -2,
              'markUnassigned': r['markUnassigned'] == true,
              'shiftTemplateId': (r['value'] as int) < 0 ? null : r['value'],
              'rowVersion': r['version'],
              'reason': 'จัดเวรรายสัปดาห์',
            },
        ],
      );
      if (!mounted) return;
      pending.clear();
      await load();
      if (mounted) setState(() => successMessage = 'บันทึกการจัดเวรสำเร็จ');
    } catch (e) {
      if (mounted)
        setState(() {
          busy = false;
          error = timeErrorText(e);
        });
    }
  }

  Widget viewTabs() => Wrap(
    spacing: 4,
    children: [
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 50),
          maximumSize: const Size(double.infinity, 50),
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
        onPressed: busy || error.isNotEmpty ? null : showShiftReview,
        icon: const Icon(Icons.calendar_view_week),
        label: const Text('ตรวจสอบตามรอบลงเวลา'),
      ),
      for (final view in [
        (true, false, 'ปฏิทินรายเดือน'),
        (false, false, 'ตาราง'),
        (true, true, 'รายบุคคล'),
      ])
        Semantics(
          selected: month == view.$1 && individualView == view.$2,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 50),
              maximumSize: const Size(double.infinity, 50),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              foregroundColor: timeUiTokens.primaryColor,
              backgroundColor: month == view.$1 && individualView == view.$2
                  ? timeUiTokens.primaryColor.withAlpha(23)
                  : Colors.white,
              side: BorderSide(
                color: month == view.$1 && individualView == view.$2
                    ? timeUiTokens.primaryColor
                    : timeUiTokens.borderColor,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            onPressed: busy
                ? null
                : () {
                    if (month != view.$1 || individualView != view.$2) {
                      individualView = view.$2;
                      if (individualView) {
                        individualFrom ??= DateTime(start.year, start.month);
                        individualTo ??= DateTime(start.year, start.month + 1, 0);
                        month = true;
                        load();
                      } else {
                        move(start, view.$1);
                      }
                    }
                  },
            child: Text(view.$3),
          ),
        ),
    ],
  );

  Widget periodControl() {
    Widget arrow(int direction) => SizedBox(
      width: 32,
      height: 40,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
        ),
        onPressed: busy
            ? null
            : () => move(
                month
                    ? DateTime(start.year, start.month + direction)
                    : day(direction * 7),
                month,
              ),
        child: Icon(
          direction < 0 ? Icons.chevron_left : Icons.chevron_right,
          semanticLabel: direction < 0 ? 'ก่อนหน้า' : 'ถัดไป',
        ),
      ),
    );
    return Row(
      children: [
        arrow(-1),
        const SizedBox(width: 4),
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4),
            ),
            onPressed: busy
                ? null
                : () async {
                    final date = month ? await chooseMonth() : await showDatePicker(
                      context: context,
                      initialDate: start,
                      firstDate: DateTime(1900),
                      lastDate: DateTime(2199),
                    );
                    if (date != null && mounted) await move(date, month);
                  },
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                month
                    ? '${thaiMonths[start.month - 1]} ${start.year}'
                    : '${label(start)} – ${label(day(6))}',
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        arrow(1),
      ],
    );
  }

  Future<DateTime?> chooseMonth() {
    var year = start.year;
    return showDialog<DateTime>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => TimeActionDialog(
          icon: Icons.calendar_month,
          title: 'เลือกเดือนและปี',
          content: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(onPressed: year > 1900 ? () => update(() => year--) : null, icon: const Icon(Icons.chevron_left)),
                Text('$year', style: Theme.of(context).textTheme.titleMedium),
                IconButton(onPressed: year < 2199 ? () => update(() => year++) : null, icon: const Icon(Icons.chevron_right)),
              ]),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (var i = 0; i < 12; i++)
                  SizedBox(width: 110, child: OutlinedButton(
                    onPressed: () => Navigator.pop(c, DateTime(year, i + 1)),
                    child: Text(thaiMonths[i]),
                  )),
              ]),
            ]),
          ),
          actions: [OutlinedButton(onPressed: () => Navigator.pop(c), child: const Text('ปิด'))],
        ),
      ),
    );
  }

  Widget rosterFilters() => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final columns = width > (individualView ? 1100 : 900)
          ? (individualView ? 5 : 4)
          : width > 560
          ? 2
          : 1;
      final space = width - (columns - 1) * 8;
      Widget field(String title, double weight, Widget child) => SizedBox(
        width: columns == 4 ? space * weight / 4.4 : space / columns,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            SizedBox(height: 50, child: child),
          ],
        ),
      );
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          field(month ? 'เดือน' : 'ช่วงวันที่', 1.1, periodControl()),
          field(
            'แผนก',
            1,
            filter(
              'แผนก',
              department,
              departments,
              (v) => setState(() {
                department = v;
                departmentInitialized = true;
                keepSelectedEmployee();
              }),
              externalLabel: true,
            ),
          ),
          field(
            'กลุ่มตารางทำงาน',
            1,
            filter(
              'กลุ่มตารางทำงาน',
              group,
              {
                0: 'ทุกกลุ่ม',
                -1: 'ยังไม่มีกลุ่ม',
                for (final g in options!.groups) g.id: g.name,
              },
              (v) => setState(() {
                group = v;
                keepSelectedEmployee();
              }),
              externalLabel: true,
            ),
          ),
          if (individualView)
            field(
              'พนักงานที่เลือก',
              1.3,
              filter(
                'พนักงาน',
                selectedEmployee ?? 0,
                {
                  0: 'เลือกพนักงาน',
                  for (final person in individualPeople(rows))
                    person['employeeId'] as int: employeeName(person),
                },
                (v) => setState(() => selectedEmployee = v == 0 ? null : v),
                externalLabel: true,
              ),
            ),
          field(
            'ค้นหาพนักงาน',
            1.3,
            Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                height: 40,
                child: TextField(
                  expands: true,
                  minLines: null,
                  maxLines: null,
                  decoration: const InputDecoration(
                    hintText: 'ค้นหาชื่อหรือชื่อเล่น',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() {
                    search = v;
                    keepSelectedEmployee();
                  }),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        TimeActionDialog(
          icon: Icons.calendar_view_week,
          title: menuCaption ?? widget.pageTitle ?? 'จัดเวร',
          fullPage: widget.pageTitle != null,
          headerActions: viewTabs(),
          maxWidth: 1450,
          maxHeight: 840,
          scrollable: false,
          content: SizedBox(
            width: double.maxFinite,
            height: widget.pageTitle == null ? 580 : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (options != null) rosterFilters(),
                const SizedBox(height: 16),
                if (error.isNotEmpty)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                Expanded(
                  child: busy
                      ? const Center(child: CircularProgressIndicator())
                      : rows.isEmpty && error.isNotEmpty
                      ? Center(
                          child: OutlinedButton(
                            onPressed: load,
                            child: const Text('โหลดใหม่'),
                          ),
                        )
                      : individualView
                      ? individualCalendar()
                      : month
                      ? calendar()
                      : weekly(),
                ),
                if (!month) const Text('• เวรเฉพาะวัน    🔒 วันที่แก้ไขไม่ได้'),
              ],
            ),
          ),
          actions: [
            if (widget.pageTitle == null)
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () async {
                        if (pending.isNotEmpty) {
                          final discard = await showDialog<bool>(
                            context: context,
                            builder: (c) => TimeActionDialog(
                              icon: Icons.close,
                              title: 'ปิดโดยไม่บันทึก?',
                              content: Text(
                                'มีเวรที่ยังไม่บันทึก ${pending.length} รายการ',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(c, false),
                                  child: const Text('กลับ'),
                                ),
                                OutlinedButton(
                                  onPressed: () => Navigator.pop(c, true),
                                  child: const Text('ปิด'),
                                ),
                              ],
                            ),
                          );
                          if (discard != true) return;
                        }
                        if (context.mounted) Navigator.pop(context);
                      },
                child: const Text('ปิด'),
              ),
            TextButton(
              onPressed: busy || pending.isEmpty
                  ? null
                  : () => setState(pending.clear),
              child: const Text('คืนค่าที่แก้ไข'),
            ),
            FilledButton(
              onPressed: busy || pending.isEmpty ? null : save,
              child: const Text('บันทึก'),
            ),
          ],
        ),
        if (successMessage != null)
          Positioned(
            top: 20,
            right: 20,
            child: buildTimeMessage(
              message: successMessage!,
              error: false,
              onClose: () {
                if (mounted) setState(() => successMessage = null);
              },
            ),
          ),
      ],
    );
  }
}

class TextFormFieldWrapper extends StatelessWidget {
  const TextFormFieldWrapper({
    super.key,
    required this.initial,
    required this.onChanged,
  });
  final String initial;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 210,
    child: TextFormField(
      initialValue: initial,
      onChanged: onChanged,
      decoration: const InputDecoration(
        labelText: 'ค้นหาชื่อหรือชื่อเล่น',
        prefixIcon: Icon(Icons.search),
        border: OutlineInputBorder(),
      ),
    ),
  );
}
