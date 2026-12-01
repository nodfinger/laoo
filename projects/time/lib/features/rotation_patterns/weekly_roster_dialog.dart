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
  bool departmentInitialized = false;
  ScheduleLookups? options;
  List<_Cell> rows = [];
  final pending = <String, _Cell>{};
  static const weekdays = ['จ.', 'อ.', 'พ.', 'พฤ.', 'ศ.', 'ส.', 'อา.'];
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
      final end = month ? DateTime(start.year, start.month + 1, 0) : day(6);
      final result =
          await widget.repository.api.get(
                path,
                query: {'from': scheduleDate(start), 'to': scheduleDate(end)},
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
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> move(DateTime value, bool monthly) async {
    month = monthly;
    start = monthly
        ? DateTime(value.year, value.month)
        : DateUtils.dateOnly(value);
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
          error = e.toString();
        });
    }
  }

  Widget viewTabs() => Wrap(
    spacing: 4,
    children: [
      for (final view in [(true, 'ปฏิทินรายเดือน'), (false, 'ตาราง')])
        Semantics(
          selected: month == view.$1,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 50),
              maximumSize: const Size(double.infinity, 50),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              foregroundColor: timeUiTokens.primaryColor,
              backgroundColor: month == view.$1
                  ? timeUiTokens.primaryColor.withAlpha(23)
                  : Colors.white,
              side: BorderSide(
                color: month == view.$1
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
                    if (month != view.$1) move(start, view.$1);
                  },
            child: Text(view.$2),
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
                    final date = await showDatePicker(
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
                    ? MaterialLocalizations.of(context).formatMonthYear(start)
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

  Widget rosterFilters() => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final columns = width > 900
          ? 4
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
              (v) => setState(() => group = v),
              externalLabel: true,
            ),
          ),
          field(
            'ค้นหาพนักงาน',
            1.3,
            TextField(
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
              onChanged: (v) => setState(() => search = v),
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
