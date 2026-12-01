import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import '../employee_schedules/employee_schedule_models.dart';
import '../rotation_patterns/annual_calendar.dart';
import '../time/time_feature_host.dart';
import 'schedule_group_repository.dart';

String groupDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

class GroupRotationRule {
  GroupRotationRule(Map row)
    : id = row['id'] as int,
      code = row['rule'] as String?,
      anchor = DateTime.tryParse(row['anchor'] ?? ''),
      first = DateTime.tryParse(row['first'] ?? ''),
      last = DateTime.tryParse(row['last'] ?? ''),
      interval = row['interval'] as int?,
      cuts = row['cuts'] as String?,
      sequence = List<int>.from(row['sequence'] ?? []);
  final int id;
  final String? code, cuts;
  final DateTime? anchor, first, last;
  final int? interval;
  final List<int> sequence;
  bool get rotates => code == 'INTERVAL' || code == 'MONTHLY';
  List<RotationSpan> preview(DateTime from) {
    final d = calendarDay(from);
    if (anchor == null ||
        first == null ||
        last == null ||
        d.isBefore(calendarDay(first!)) ||
        d.isAfter(calendarDay(last!)))
      return [];
    final starts = code == 'MONTHLY'
        ? (cuts ?? '')
              .split(',')
              .map((v) => int.tryParse(v.trim()) ?? 0)
              .toList()
        : [1];
    if (starts.any((x) => x < 1 || x > 28) ||
        starts.toSet().length != starts.length ||
        (code == 'INTERVAL' &&
            (interval == null || interval! < 1 || interval! > 366)))
      return [];
    return [
      for (var y = d.year - 1; y <= calendarDay(last!).year; y++)
        ...rotationSpans(
          year: y,
          anchor: anchor!,
          rule: code == 'MONTHLY'
              ? CalendarRule.monthly
              : CalendarRule.interval,
          interval: interval ?? 7,
          monthlyStarts: starts,
        ).where(
          (s) => !s.end.isBefore(d) && !s.start.isAfter(calendarDay(last!)),
        ),
    ].take(3).toList();
  }

  static Future<Map<int, GroupRotationRule>> load(
    JsonApiClient api,
    DateTime date,
  ) async {
    final list =
        await api.get(
              '${ScheduleGroupRepository.path}/rotation-rules',
              query: {'date': scheduleDate(date)},
            )
            as List;
    return {
      for (final row in list.cast<Map>().map(GroupRotationRule.new))
        row.id: row,
    };
  }
}

class RotationComparisonDialog extends StatefulWidget {
  const RotationComparisonDialog(this.api, {super.key});
  final JsonApiClient api;
  @override
  State<RotationComparisonDialog> createState() => _ComparisonState();
}

class _ComparisonState extends State<RotationComparisonDialog> {
  int? filter;
  DateTime start = DateUtils.dateOnly(DateTime.now());
  late DateTime end = start.add(const Duration(days: 89));
  late Future<List<Map>> rows = fetch();
  Future<List<Map>> fetch() async =>
      (await widget.api.get(
                '${ScheduleGroupRepository.path}/rotation-comparison',
                query: {
                  'from': scheduleDate(start),
                  'until': scheduleDate(end),
                },
              )
              as List)
          .cast<Map>();
  Future<void> dates() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2101),
      initialDateRange: DateTimeRange(start: start, end: end),
    );
    if (!mounted || picked == null) return;
    setState(() {
      start = picked.start;
      end = picked.end;
      filter = null;
      rows = fetch();
    });
  }

  Widget result(List<Map> data) {
    if (data.isEmpty)
      return const Text('ยังไม่มีกลุ่มที่กำหนดรอบในช่วงวันที่นี้');
    final names = <int, String>{};
    final days = <String, Map<int, Map>>{};
    for (final row in data) {
      names[row['id']] = row['name'];
      (days[row['date']] ??= {})[row['id']] = row;
    }
    final ids = names.keys.toList()
      ..sort((a, b) => names[a]!.compareTo(names[b]!));
    final spans = <DataRow>[];
    var first = calendarDay(start);
    var previous = <int, Map>{};
    void add(DateTime last) {
      spans.add(
        DataRow(
          cells: [
            DataCell(Text('${groupDate(first)} – ${groupDate(last)}')),
            for (final id in ids)
              DataCell(
                Text(
                  previous[id] == null
                      ? '—'
                      : '${previous[id]!['shift'] ?? '—'}\n${previous[id]!['pattern']}',
                ),
              ),
          ],
        ),
      );
    }

    for (
      var date = first;
      !date.isAfter(calendarDay(end));
      date = date.add(const Duration(days: 1))
    ) {
      final current = days[scheduleDate(date)] ?? {};
      if (date != first &&
          ids.any(
            (id) => [
              'shift',
              'pattern',
              'period',
            ].any((key) => previous[id]?[key] != current[id]?[key]),
          )) {
        add(date.subtract(const Duration(days: 1)));
        first = date;
      }
      previous = current;
    }
    add(calendarDay(end));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        dividerThickness: .6,
        columns: [
          const DataColumn(label: Text('ช่วงวันที่')),
          for (final id in ids) DataColumn(label: Text(names[id]!)),
        ],
        rows: spans,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TimeActionDialog(
    title: 'ตารางเทียบกลุ่ม',
    icon: Icons.view_week_outlined,
    maxWidth: 1100,
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          onPressed: dates,
          icon: const Icon(Icons.date_range),
          label: Text('${groupDate(start)} – ${groupDate(end)}'),
        ),
        const SizedBox(height: 12),
        FutureBuilder<List<Map>>(
          future: rows,
          builder: (c, s) {
            if (s.connectionState != ConnectionState.done)
              return const CircularProgressIndicator();
            if (s.hasError) return Text(timeErrorText(s.error!));
            final data = s.data!;
            final patterns = <int, String>{
              for (final row in data) row['patternId']: row['pattern'],
            };
            if (patterns.isEmpty) return result(data);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: filter ?? 0,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'รอบการลงเวลา'),
                  items: [
                    const DropdownMenuItem(value: 0, child: Text('ทุกรอบ')),
                    for (final p in patterns.entries)
                      DropdownMenuItem(value: p.key, child: Text(p.value)),
                  ],
                  onChanged: (v) => setState(() => filter = v == 0 ? null : v),
                ),
                const SizedBox(height: 12),
                result(
                  data
                      .where((r) => filter == null || r['patternId'] == filter)
                      .toList(),
                ),
              ],
            );
          },
        ),
      ],
    ),
    actions: [
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('ปิด'),
      ),
    ],
  );
}
