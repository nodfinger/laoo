import 'dart:convert';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import 'purchasing_feature_host.dart';

typedef _Row = Map<String, dynamic>;
const _groups = {
  'owner': 'ผู้รับผิดชอบ',
  'ownerDiv': 'ฝ่ายผู้รับผิดชอบ',
  'ownerDept': 'แผนกผู้รับผิดชอบ',
  'requester': 'ผู้ขอ',
  'requestDiv': 'ฝ่ายผู้ขอ',
  'requestDept': 'แผนกผู้ขอ',
};
const _labels = [
  'ปิดงานในเวลา',
  'ปิดงานเกินเวลา',
  'ยังไม่ปิดในเวลา',
  'ยังไม่ปิดเกินเวลา',
  'ไม่มีข้อมูลเวลา',
];
const _colors = [
  Color(0xff159f96),
  Color(0xffe55757),
  Color(0xff77b9e4),
  Color(0xffe9a65b),
  Color(0xffa8b1b5),
];
const _columns = {
  'name': 'เอกสาร / สินค้า',
  'requester': 'ผู้ขอ',
  'owner': 'ผู้รับผิดชอบ',
  'status': 'สถานะเวลา',
  'time': 'เวลาจริง / มาตรฐาน',
  'steps': 'เวลาแต่ละขั้นตอน',
  'score': 'คะแนน',
};
int _category(_Row r) {
  final actual = r['elapsedMs'] as num?, limit = r['limitMs'] as num?;
  if (actual == null || limit == null) return 4;
  return (r['closed'] == true ? 0 : 2) + (actual > limit ? 1 : 0);
}

String _time(num? ms) {
  if (ms == null) return '—';
  final minutes = ms ~/ 60000;
  return minutes < 60
      ? '$minutes นาที'
      : '${minutes ~/ 60} ชม. ${minutes % 60} นาที';
}

String _average(List<_Row> rows) {
  final scores = rows.map((r) => r['score']).whereType<num>().toList();
  return scores.isEmpty
      ? '—'
      : (scores.reduce((a, b) => a + b) / scores.length).toStringAsFixed(2);
}

class PurchasingPerformancePage extends StatefulWidget {
  const PurchasingPerformancePage({super.key});
  @override
  State<PurchasingPerformancePage> createState() => _PerformanceState();
}

class _PerformanceState extends State<PurchasingPerformancePage> {
  final api = createPurchasingApiClient();
  late Future<List<_Row>> report;
  String title = 'สรุปผลการทำงานจัดซื้อ', group = 'owner', view = 'ตาราง';
  String graph = 'กราฟแท่งแนวนอน (%)';
  final hiddenEmployees = <String>{};
  bool comparison = false;
  bool combinedEmployees = false;
  final timeComparison = <int>{0, 1, 2, 3, 4};
  final ratingComparison = <int>{0, 1, 2, 3, 4};
  final timeChartKey = GlobalKey();
  final ratingChartKey = GlobalKey();
  bool exporting = false;
  List<String> columns = _columns.keys.toList();
  final filters = <String, Set<String>>{};
  DateTimeRange? range = currentMonth();
  static DateTimeRange currentMonth() {
    final now = DateTime.now();
    return DateTimeRange(
      start: DateTime(now.year, now.month),
      end: DateTime(now.year, now.month + 1, 0),
    );
  }

  int? selected;
  String? drill;
  @override
  void initState() {
    super.initState();
    report = load();
    resolvePurchasingMenuTitle('69005', title).then((v) {
      if (mounted) setState(() => title = v);
    });
    preferences();
    purchasingListDisplayRevision?.addListener(preferences);
  }

  Future<void> preferences() async {
    try {
      final p = await api.get('/api/user-list-display/69005') as Map;
      final order = {
        ...(p['order'] as List? ?? []).whereType<String>(),
        ..._columns.keys,
      };
      final hidden = p['hidden'] as List? ?? [];
      if (mounted)
        setState(
          () => columns = order
              .where(
                (k) =>
                    _columns.containsKey(k) &&
                    (k == 'name' || !hidden.contains(k)),
              )
              .toList(),
        );
    } catch (_) {
      /* Default columns remain available. */
    }
  }

  Future<List<_Row>> load() async {
    final result = await api.get('/api/purchasing/performance') as Map;
    return (result['rows'] as List).cast<_Row>();
  }

  @override
  void dispose() {
    purchasingListDisplayRevision?.removeListener(preferences);
    disposePurchasingApiClient(api);
    super.dispose();
  }

  String keyOf(_Row r, String k) =>
      '${r[k == 'owner' || k == 'requester' ? '${k}Id' : k] ?? ''}';
  String labelOf(_Row r, String k) => '${r[k] ?? 'ไม่ระบุ'}';
  Future<void> selectFilter(String key, List<_Row> rows) async {
    final options = {
      for (final row in rows) keyOf(row, key): labelOf(row, key),
    };
    final selectedValues = {...?filters[key]};
    var search = '';
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final matches = options.entries
              .where((entry) => entry.value.toLowerCase().contains(search))
              .toList();
          return AlertDialog(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_groups[key]!),
                const SizedBox(height: 12),
                const Divider(height: 1),
              ],
            ),
            content: SizedBox(
              width: 360,
              height: 360,
              child: Column(
                children: [
                  TextField(
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'ค้นหา${_groups[key]}',
                    ),
                    onChanged: (value) =>
                        update(() => search = value.trim().toLowerCase()),
                  ),
                  TextButton(
                    onPressed: () => update(selectedValues.clear),
                    child: const Text('แสดงทั้งหมด'),
                  ),
                  Expanded(
                    child: ListView.separated(
                      itemCount: matches.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final entry = matches[index];
                        return CheckboxListTile(
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                          title: Text(entry.value),
                          value: selectedValues.contains(entry.key),
                          onChanged: (checked) => update(() {
                            if (checked == true) {
                              selectedValues.add(entry.key);
                            } else {
                              selectedValues.remove(entry.key);
                            }
                          }),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('ยกเลิก'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, selectedValues),
                child: const Text('เลือก'),
              ),
            ],
          );
        },
      ),
    );
    if (result != null && mounted) {
      setState(() {
        if (result.isEmpty) {
          filters.remove(key);
        } else {
          filters[key] = result;
        }
        drill = null;
      });
    }
  }

  Widget section(String caption, Widget body, {EdgeInsetsGeometry? margin}) =>
      Card(
        margin: margin ?? const EdgeInsets.only(top: 4),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (caption.isNotEmpty) ...[
                Text(caption, style: Theme.of(context).textTheme.titleMedium),
                const Divider(height: 20),
              ],
              body,
            ],
          ),
        ),
      );
  Widget table(List<String> headers, List<List<Widget>> rows) =>
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowColor: WidgetStatePropertyAll(
            purchasingUiTokens.primaryColor.withValues(alpha: .10),
          ),
          columns: [for (final h in headers) DataColumn(label: Text(h))],
          rows: [
            for (final row in rows)
              DataRow(cells: [for (final c in row) DataCell(c)]),
          ],
        ),
      );
  Future<void> pickRange() async {
    DateTime? start = range?.start;
    DateTime? end = range?.end;
    final result = await showDialog<DateTimeRange>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('เลือกช่วงวันที่'),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  start == null
                      ? 'เลือกวันเริ่มต้น'
                      : end == null
                      ? 'เลือกวันสิ้นสุด'
                      : '${formatPurchasingDate(start!, 'AD')} – ${formatPurchasingDate(end!, 'AD')}',
                ),
                CalendarDatePicker(
                  initialDate: start ?? DateTime.now(),
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                  onDateChanged: (date) => update(() {
                    if (start == null || end != null) {
                      start = date;
                      end = null;
                    } else if (date.isBefore(start!)) {
                      end = start;
                      start = date;
                    } else {
                      end = date;
                    }
                  }),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('ยกเลิก'),
            ),
            TextButton(
              onPressed: start == null || end == null
                  ? null
                  : () => Navigator.pop(
                      context,
                      DateTimeRange(start: start!, end: end!),
                    ),
              child: const Text('เลือก'),
            ),
          ],
        ),
      ),
    );
    if (result != null && mounted)
      setState(() {
        range = result;
        drill = null;
      });
  }

  @override
  Widget build(BuildContext context) => buildPurchasingWorkspaceShell(
    pageTitle: title,
    activeMenu: '69005',
    child: FutureBuilder<List<_Row>>(
      future: report,
      builder: (context, s) {
        if (s.connectionState != ConnectionState.done)
          return const Center(child: CircularProgressIndicator());
        if (s.hasError)
          return Center(
            child: TextButton(
              onPressed: () => setState(() => report = load()),
              child: const Text('โหลดสรุปผลไม่สำเร็จ · ลองใหม่'),
            ),
          );
        final all = s.data ?? [];
        final base = all.where((r) {
          if (!filters.entries.every((e) => e.value.contains(keyOf(r, e.key))))
            return false;
          final date = DateTime.tryParse('${r['approved']}')?.toLocal();
          return range == null ||
              (date != null &&
                  !DateUtils.dateOnly(date).isBefore(range!.start) &&
                  !DateUtils.dateOnly(date).isAfter(range!.end));
        }).toList();
        final rows = base
            .where((r) => selected == null || _category(r) == selected)
            .toList();
        final buckets = <String, List<_Row>>{};
        for (final r in rows) {
          (buckets[keyOf(r, group)] ??= []).add(r);
        }
        final visible = rows.where(
          (r) => drill == null || keyOf(r, group) == drill,
        );
        final rated = rows.where((r) => r['score'] != null).length;
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(
                      Icons.bar_chart,
                      color: purchasingUiTokens.primaryColor,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        title,
                        style: purchasingUiTokens.captionStyle,
                      ),
                    ),
                    const LaooPageFavoriteButton(menuKey: '69005'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            section(
              '',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final requesterRow in [false, true]) ...[
                    if (requesterRow) const SizedBox(height: 8),
                    LayoutBuilder(
                      builder: (_, size) {
                        final columns = size.maxWidth >= 850
                            ? 4
                            : size.maxWidth >= 450
                            ? 2
                            : 1;
                        final width =
                            (size.maxWidth - 12 * (columns - 1)) / columns;
                        return Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (!requesterRow)
                              SizedBox(
                                width: width,
                                child: InkWell(
                                  onTap: pickRange,
                                  child: InputDecorator(
                                    decoration: const InputDecoration(
                                      labelText: 'วันที่อนุมัติ',
                                      border: OutlineInputBorder(),
                                      suffixIcon: Icon(
                                        Icons.calendar_today_outlined,
                                      ),
                                    ),
                                    child: Text(
                                      range == null
                                          ? 'วันที่อนุมัติ'
                                          : '${formatPurchasingDate(range!.start, 'AD')} – ${formatPurchasingDate(range!.end, 'AD')}',
                                    ),
                                  ),
                                ),
                              ),
                            for (final k
                                in (requesterRow
                                    ? ['requester', 'requestDiv', 'requestDept']
                                    : ['owner', 'ownerDiv', 'ownerDept']))
                              SizedBox(
                                width: width,
                                child: InkWell(
                                  onTap: () => selectFilter(k, all),
                                  child: InputDecorator(
                                    decoration: InputDecoration(
                                      labelText: _groups[k],
                                      border: const OutlineInputBorder(),
                                      suffixIcon: const Icon(
                                        Icons.arrow_drop_down,
                                      ),
                                    ),
                                    child: Text(
                                      filters[k] == null
                                          ? 'ทั้งหมด'
                                          : filters[k]!.length == 1
                                          ? labelOf(
                                              all.firstWhere(
                                                (r) =>
                                                    keyOf(r, k) ==
                                                    filters[k]!.first,
                                              ),
                                              k,
                                            )
                                          : 'เลือก ${filters[k]!.length} รายการ',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ),
                            if (requesterRow)
                              SizedBox(
                                height: 50,
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 50),
                                    maximumSize: const Size(
                                      double.infinity,
                                      50,
                                    ),
                                    fixedSize: const Size.fromHeight(50),
                                  ),
                                  onPressed: () => setState(() {
                                    filters.clear();
                                    hiddenEmployees.clear();
                                    range = currentMonth();
                                    selected = null;
                                    drill = null;
                                  }),
                                  child: const Text('ล้างตัวกรอง'),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ],
              ),
              margin: EdgeInsets.zero,
            ),
            section(
              'เวลารวมทั้งงาน',
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (_, size) {
                      final across = size.maxWidth >= 780
                          ? 5
                          : size.maxWidth >= 310
                          ? 2
                          : 1;
                      return Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (var i = 0; i < _labels.length; i++)
                            SizedBox(
                              width:
                                  (size.maxWidth - (across - 1) * 8) / across,
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  alignment: Alignment.centerLeft,
                                  minimumSize: const Size(0, 112),
                                  maximumSize: const Size(double.infinity, 112),
                                  fixedSize: const Size.fromHeight(112),
                                  padding: const EdgeInsets.all(12),
                                  backgroundColor: selected == i
                                      ? purchasingUiTokens.primaryColor
                                            .withValues(alpha: .10)
                                      : null,
                                ),
                                onPressed: () => setState(() {
                                  selected = selected == i ? null : i;
                                  drill = null;
                                }),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_labels[i]),
                                    Text(
                                      '${base.where((r) => _category(r) == i).length}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineSmall
                                          ?.copyWith(
                                            color: [1, 3].contains(i)
                                                ? Colors.red
                                                : null,
                                          ),
                                    ),
                                    const Text('รายการ'),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'เวลาฝ่ายจัดซื้อหักช่วงพักและรอผู้ขอ · เลือกกลุ่มเพื่อดูรายการ',
                  ),
                ],
              ),
            ),
            section(
              'คะแนนประเมิน',
              Wrap(
                spacing: 16,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  badge('คะแนนเฉลี่ย ${_average(rows)} / 5'),
                  Text('ประเมินแล้ว $rated รายการ'),
                  Text('ยังไม่ประเมิน ${rows.length - rated} รายการ'),
                ],
              ),
            ),
            section(
              'สรุปตามกลุ่ม',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DefaultTabController(
                    length: 2,
                    child: TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      onTap: (i) => setState(() {
                        view = i == 0 ? 'ตาราง' : 'กราฟ';
                        if (i == 0) comparison = false;
                        drill = null;
                      }),
                      tabs: const [
                        Tab(text: 'ตาราง'),
                        Tab(text: 'กราฟ'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final e in _groups.entries.where(
                        (e) => e.key != 'requester',
                      ))
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: group == e.key && !comparison
                                ? purchasingUiTokens.primaryColor.withValues(
                                    alpha: .12,
                                  )
                                : null,
                          ),
                          onPressed: () => setState(() {
                            group = e.key;
                            comparison = false;
                            drill = null;
                          }),
                          child: Text(e.key == 'owner' ? 'พนักงาน' : e.value),
                        ),
                      if (view == 'กราฟ')
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: comparison
                                ? purchasingUiTokens.primaryColor.withValues(
                                    alpha: .12,
                                  )
                                : null,
                          ),
                          onPressed: () => setState(() {
                            group = 'owner';
                            comparison = true;
                            drill = null;
                          }),
                          child: const Text('เปรียบเทียบผู้รับผิดชอบ'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (view == 'กราฟ' && !comparison) ...[
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 290,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'รูปแบบกราฟ',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                isExpanded: true,
                                isDense: true,
                                value: graph,
                                items: [
                                  for (final v in const [
                                    'กราฟแท่งแนวนอน (%)',
                                    'กราฟแท่งแนวตั้ง (%)',
                                    'กราฟวงกลม (%)',
                                  ])
                                    DropdownMenuItem(value: v, child: Text(v)),
                                ],
                                onChanged: (v) {
                                  if (v != null) setState(() => graph = v);
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (buckets.isEmpty)
                    const Text('ไม่พบรายการตามตัวกรอง')
                  else if (view == 'ตาราง')
                    table(
                      [_groups[group]!, 'ทั้งหมด', ..._labels, 'คะแนนเฉลี่ย'],
                      [
                        for (final b in buckets.entries)
                          [
                            TextButton(
                              onPressed: () => setState(
                                () => drill = drill == b.key ? null : b.key,
                              ),
                              child: Text(labelOf(b.value.first, group)),
                            ),
                            Text('${b.value.length}'),
                            for (var i = 0; i < 5; i++)
                              [1, 3].contains(i)
                                  ? badge(
                                      '${b.value.where((r) => _category(r) == i).length}',
                                      late: true,
                                    )
                                  : Text(
                                      '${b.value.where((r) => _category(r) == i).length}',
                                    ),
                            Text(_average(b.value)),
                          ],
                      ],
                    )
                  else
                    graphs(buckets),
                ],
              ),
            ),
            section(
              '',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'รายการสินค้า',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      badge(
                        [
                          selected == null ? 'ทุกสถานะ' : _labels[selected!],
                          if (drill != null && visible.isNotEmpty)
                            labelOf(visible.first, group),
                          '${visible.length} รายการ',
                        ].join(' · '),
                        late: selected == 1 || selected == 3,
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  table(
                    [for (final c in columns) _columns[c]!],
                    [
                      for (final r in visible)
                        [for (final c in columns) cell(r, c)],
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
  Widget graphs(Map<String, List<_Row>> buckets) {
    final shown = buckets.entries
        .where((b) => group != 'owner' || !hiddenEmployees.contains(b.key))
        .toList();
    final charts = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (comparison)
          Wrap(
            spacing: 8,
            children: [
              for (final combined in [false, true])
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: combinedEmployees == combined
                        ? purchasingUiTokens.primaryColor.withValues(alpha: .12)
                        : null,
                  ),
                  onPressed: () => setState(() => combinedEmployees = combined),
                  child: Text(combined ? 'รวมพนักงานที่เลือก' : 'แยกพนักงาน'),
                ),
            ],
          ),
        for (final rating in [false, true]) ...[
          if (comparison) ...[
            const SizedBox(height: 12),
            Text(
              rating
                  ? 'เลือกหัวข้อคะแนนที่ต้องการเปรียบเทียบ'
                  : 'เลือกหัวข้อเวลาที่ต้องการเปรียบเทียบ',
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (var i = 0; i < 5; i++)
                  FilterChip(
                    label: Text(rating ? '${i + 1} คะแนน' : _labels[i]),
                    selected: (rating ? ratingComparison : timeComparison)
                        .contains(i),
                    onSelected: (selected) => setState(() {
                      final choices = rating
                          ? ratingComparison
                          : timeComparison;
                      if (selected) {
                        choices.add(i);
                      } else {
                        choices.remove(i);
                      }
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: exporting || shown.isEmpty
                    ? null
                    : () => exportChart(rating, false),
                icon: const Icon(Icons.image_outlined),
                label: const Text('ส่งออกเป็นรูปภาพ'),
              ),
              OutlinedButton.icon(
                onPressed: exporting || shown.isEmpty
                    ? null
                    : () => exportChart(rating, true),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('ส่งออกเป็น PDF'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          RepaintBoundary(
            key: rating ? ratingChartKey : timeChartKey,
            child: ColoredBox(
              color: Colors.white,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    rating
                        ? 'ผลด้านคะแนน · คะแนนประเมินจากผู้ขอ (1–5 คะแนน)'
                        : 'ผลด้านเวลา · งานในเวลาและงานเกินเวลามาตรฐาน',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Divider(),
                  Text(
                    rating
                        ? 'สัดส่วนระดับคะแนนจากงานที่ประเมินแล้วในแต่ละกลุ่ม'
                        : 'สัดส่วนต่อจำนวนรายการทั้งหมดในแต่ละกลุ่ม',
                  ),
                  const SizedBox(height: 8),
                  if (!rating && !comparison)
                    Wrap(
                      spacing: 12,
                      children: [
                        for (var i = 0; i < _labels.length; i++)
                          _legend(_labels[i], _colors[i]),
                      ],
                    ),
                  if (shown.isEmpty) const Text('เลือกพนักงานเพื่อแสดงกราฟ'),
                  if (comparison && shown.isNotEmpty)
                    comparisonChart(shown, rating)
                  else if (!comparison)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final b in shown)
                          _GroupGraph(
                            name: labelOf(b.value.first, group),
                            rows: b.value,
                            rating: rating,
                            graph: graph,
                            onTap: () => setState(
                              () => drill = drill == b.key ? null : b.key,
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
    if (group != 'owner') return charts;
    final picker = Card.outlined(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: BorderSide(color: purchasingUiTokens.borderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('พนักงานที่แสดงกราฟ'),
            for (final (index, b) in buckets.entries.indexed) ...[
              if (index > 0) const Divider(height: 1),
              CheckboxListTile(
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(labelOf(b.value.first, group)),
                value: !hiddenEmployees.contains(b.key),
                onChanged: (checked) => setState(() {
                  if (checked == true) {
                    hiddenEmployees.remove(b.key);
                  } else {
                    hiddenEmployees.add(b.key);
                    if (drill == b.key) drill = null;
                  }
                }),
              ),
            ],
          ],
        ),
      ),
    );
    return LayoutBuilder(
      builder: (_, size) => size.maxWidth < 680
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [picker, const SizedBox(height: 12), charts],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 200, child: picker),
                const SizedBox(width: 16),
                Expanded(child: charts),
              ],
            ),
    );
  }

  Widget comparisonChart(
    List<MapEntry<String, List<_Row>>> shown,
    bool rating,
  ) {
    final choices = rating ? ratingComparison : timeComparison;
    final colors = rating
        ? const [
            Color(0xffc44e52),
            Color(0xffd6813b),
            Color(0xffcca72b),
            Color(0xff61a887),
            Color(0xff167769),
          ]
        : _colors;
    final groups = combinedEmployees
        ? [
            MapEntry('รวมพนักงานที่เลือก', [
              for (final entry in shown) ...entry.value,
            ]),
          ]
        : shown
              .map(
                (entry) =>
                    MapEntry(labelOf(entry.value.first, group), entry.value),
              )
              .toList();
    if (choices.isEmpty) return const Text('เลือกหัวข้อเพื่อแสดงกราฟ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          rating
              ? 'ร้อยละคิดจากรายการที่ประเมินแล้วของ${combinedEmployees ? 'พนักงานที่เลือกทั้งหมด' : 'พนักงานแต่ละคน'}'
              : 'ร้อยละคิดจากรายการทั้งหมดของ${combinedEmployees ? 'พนักงานที่เลือกทั้งหมด' : 'พนักงานแต่ละคน'}',
        ),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (var i = 0; i < 5; i++)
              if (choices.contains(i))
                _legend(rating ? '${i + 1} คะแนน' : _labels[i], colors[i]),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: purchasingUiTokens.borderColor),
            borderRadius: BorderRadius.circular(4),
          ),
          padding: const EdgeInsets.all(12),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final entry in groups)
                  Builder(
                    builder: (context) {
                      final rows = rating
                          ? entry.value.where((r) => r['score'] is num).toList()
                          : entry.value;
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Column(
                          children: [
                            SizedBox(
                              height: 220,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  for (var i = 0; i < 5; i++)
                                    if (choices.contains(i))
                                      Builder(
                                        builder: (_) {
                                          final count = rows
                                              .where(
                                                (r) => rating
                                                    ? r['score'] == i + 1
                                                    : _category(r) == i,
                                              )
                                              .length;
                                          final percent = rows.isEmpty
                                              ? 0.0
                                              : count * 100 / rows.length;
                                          return SizedBox(
                                            width: 68,
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.end,
                                              children: [
                                                SizedBox(
                                                  height: 40,
                                                  child: FittedBox(
                                                    fit: BoxFit.scaleDown,
                                                    child: Text(
                                                      '$count รายการ\n${percent.toStringAsFixed(1)}%',
                                                      textAlign:
                                                          TextAlign.center,
                                                      style: Theme.of(
                                                        context,
                                                      ).textTheme.labelSmall,
                                                    ),
                                                  ),
                                                ),
                                                Container(
                                                  width: 22,
                                                  height: percent * 1.8,
                                                  color: colors[i],
                                                ),
                                              ],
                                            ),
                                          );
                                        },
                                      ),
                                ],
                              ),
                            ),
                            badge(entry.key),
                            Text(
                              '${rows.length} รายการ${rating ? 'ที่ประเมินแล้ว' : ''}',
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> exportChart(bool rating, bool pdf) async {
    setState(() => exporting = true);
    ui.Image? image;
    ui.Image? paddedImage;
    try {
      final boundary =
          (rating ? ratingChartKey : timeChartKey).currentContext
                  ?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null || boundary.debugNeedsPaint) {
        throw StateError('กราฟยังไม่พร้อมส่งออก');
      }
      image = await boundary.toImage(pixelRatio: 2);
      const inset = 48.0;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawColor(Colors.white, BlendMode.src);
      canvas.drawImage(image, const Offset(inset, inset), Paint());
      final picture = recorder.endRecording();
      try {
        paddedImage = await picture.toImage(
          image.width + inset.toInt(),
          image.height + inset.toInt(),
        );
      } finally {
        picture.dispose();
      }
      final data = await paddedImage.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('สร้างรูปภาพไม่สำเร็จ');
      var bytes = data.buffer.asUint8List();
      if (pdf) {
        final document = pw.Document();
        final chartImage = pw.MemoryImage(bytes);
        final width = paddedImage.width.toDouble() / 2;
        final height = paddedImage.height.toDouble() / 2;
        final scale = (height > 14000 ? 14000 / height : 1.0);
        document.addPage(
          pw.Page(
            pageFormat: PdfPageFormat(
              width * scale,
              height * scale,
              marginAll: 0,
            ),
            build: (_) => pw.Image(chartImage, fit: pw.BoxFit.contain),
          ),
        );
        bytes = await document.save();
      }
      final extension = pdf ? 'pdf' : 'png';
      await FilePicker.platform.saveFile(
        dialogTitle: 'บันทึกผลการทำงาน',
        fileName: 'purchase-${rating ? 'rating' : 'time'}.$extension',
        type: FileType.custom,
        allowedExtensions: [extension],
        bytes: bytes,
      );
    } catch (_) {
      if (mounted) {
        showPurchasingMessage(
          context,
          message: 'ส่งออกผลการทำงานไม่สำเร็จ',
          error: true,
        );
      }
    } finally {
      image?.dispose();
      paddedImage?.dispose();
      if (mounted) setState(() => exporting = false);
    }
  }

  Widget badge(String label, {bool late = false}) {
    final color = late ? Colors.red : purchasingUiTokens.primaryColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(label, style: TextStyle(color: color)),
    );
  }

  Widget cell(_Row r, String col) {
    if (col == 'time' && [1, 3].contains(_category(r))) {
      return badge(
        '${_time(r['elapsedMs'])} / ${_time(r['limitMs'])}',
        late: true,
      );
    }
    if (col == 'status')
      return badge(_labels[_category(r)], late: [1, 3].contains(_category(r)));
    if (col == 'requester' || col == 'owner') {
      final prefix = col == 'requester' ? 'request' : 'owner';
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(labelOf(r, col)),
          Text(
            '${labelOf(r, "${prefix}Div")} / ${labelOf(r, "${prefix}Dept")}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      );
    }
    if (col == 'steps')
      return TextButton(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (context) {
            final standards =
                jsonDecode(r['stageLimits'] as String? ?? '{}') as Map;
            return AlertDialog(
              title: Text('${r['document']} · ${r['item']}'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final e in {
                    'receive': 'รับงาน',
                    'assign': 'กำหนดผู้รับผิดชอบ',
                    'start': 'เริ่มงาน',
                    'close': 'ปิดงาน',
                  }.entries)
                    Builder(
                      builder: (_) {
                        final actual = r['${e.key}Ms'] as num?,
                            d = standards[e.key] as Map?;
                        final limit = (d?['value'] as num?) == null
                            ? null
                            : (d!['value'] as num) *
                                  ({
                                        'day': 86400000,
                                        'hour': 3600000,
                                        'minute': 60000,
                                      }[d['unit']] ??
                                      0);
                        return ListTile(
                          tileColor:
                              actual != null && limit != null && actual > limit
                              ? Colors.red.shade100
                              : null,
                          title: Text(e.value),
                          subtitle: Text('${_time(actual)} / ${_time(limit)}'),
                        );
                      },
                    ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('ปิด'),
                ),
              ],
            );
          },
        ),
        child: const Text('ดูเวลา'),
      );
    return Text(switch (col) {
      'name' => '${r['document']} · ${r['item']}',
      'time' => '${_time(r['elapsedMs'])} / ${_time(r['limitMs'])}',
      'status' => _labels[_category(r)],
      'score' => r['score'] == null ? 'ยังไม่ประเมิน' : '${r['score']} / 5',
      _ => labelOf(r, col),
    });
  }
}

Widget _legend(String label, Color color) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Icon(Icons.circle, size: 8, color: color),
    const SizedBox(width: 5),
    Flexible(child: Text(label)),
  ],
);

class _GroupGraph extends StatelessWidget {
  const _GroupGraph({
    required this.name,
    required this.rows,
    required this.rating,
    required this.graph,
    required this.onTap,
  });
  final String name, graph;
  final List<_Row> rows;
  final bool rating;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final colors = rating
        ? const [
            Color(0xffc44e52),
            Color(0xffd6813b),
            Color(0xffcca72b),
            Color(0xff61a887),
            Color(0xff167769),
          ]
        : _colors;
    final counts = List<int>.generate(
      5,
      (i) => rows
          .where((r) => rating ? r['score'] == i + 1 : _category(r) == i)
          .length,
    );
    final total = counts.fold(0, (a, b) => a + b);
    double fraction(int i) => total == 0 ? 0 : counts[i] / total;
    String pct(int i) =>
        '${double.parse((100 * fraction(i)).toStringAsFixed(1)).toString().replaceFirst(RegExp(r'\.0$'), '')}%';
    final horizontal = graph == 'กราฟแท่งแนวนอน (%)';
    final pie = graph == 'กราฟวงกลม (%)';
    final groupButton = TextButton(
      style: TextButton.styleFrom(
        backgroundColor: purchasingUiTokens.primaryColor.withValues(alpha: .10),
      ),
      onPressed: onTap,
      child: Text(name),
    );
    final bar = SizedBox(
      height: 26,
      child: Row(
        children: [
          for (var i = 0; i < counts.length; i++)
            if (counts[i] > 0)
              Expanded(
                flex: counts[i],
                child: Tooltip(
                  message:
                      '${rating ? "${i + 1} คะแนน" : _labels[i]} · ${counts[i]} รายการ (${pct(i)})',
                  child: ColoredBox(
                    color: colors[i],
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          pct(i),
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
    return SizedBox(
      width: !rating && horizontal ? double.infinity : 290,
      child: Card.outlined(
        margin: const EdgeInsets.only(top: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide(color: purchasingUiTokens.borderColor),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: !rating && horizontal
              ? LayoutBuilder(
                  builder: (_, size) => size.maxWidth < 460
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [groupButton, bar, Text('$total รายการ')],
                        )
                      : Row(
                          children: [
                            Flexible(child: groupButton),
                            const SizedBox(width: 12),
                            Expanded(flex: 4, child: bar),
                            const SizedBox(width: 12),
                            Text('$total รายการ'),
                          ],
                        ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (rating || pie) groupButton,
                    if (rating)
                      Text(
                        'เฉลี่ย ${_average(rows)} / 5 · ประเมินแล้ว $total รายการ',
                      )
                    else
                      Text('$total รายการ'),
                    const Divider(),
                    if (total == 0)
                      const Text('ยังไม่มีผลประเมิน')
                    else if (pie)
                      SizedBox(
                        height: 108,
                        child: PieChart(
                          PieChartData(
                            centerSpaceRadius: 0,
                            sectionsSpace: 0,
                            sections: [
                              for (var i = 0; i < 5; i++)
                                if (counts[i] > 0)
                                  PieChartSectionData(
                                    value: counts[i].toDouble(),
                                    color: colors[i],
                                    radius: 50,
                                    showTitle: false,
                                  ),
                            ],
                          ),
                        ),
                      )
                    else if (horizontal)
                      bar
                    else
                      SizedBox(
                        height: (rating ? 108.0 : 180.0) + 48,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (var i = 0; i < 5; i++)
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        '${counts[i]} รายการ\n${pct(i)}',
                                        textAlign: TextAlign.center,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.labelSmall,
                                      ),
                                    ),
                                    Container(
                                      color: colors[i],
                                      width: 22,
                                      height:
                                          (rating ? 108 : 180) * fraction(i),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (!rating && !pie) Center(child: groupButton),
                    if (total > 0 && (rating || pie)) ...[
                      const SizedBox(height: 8),
                      for (var i = 0; i < 5; i++)
                        _legend(
                          '${rating ? "${i + 1} คะแนน" : _labels[i]} · ${counts[i]} รายการ (${pct(i)})',
                          colors[i],
                        ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}
