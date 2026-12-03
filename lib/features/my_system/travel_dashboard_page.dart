import 'dart:convert';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../app/theme/laoo_design_tokens.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/app_auth_controller.dart';
import '../../core/widgets/chart_display_preferences.dart';
import '../../core/company_setup/company_date_formatter.dart';
import '../../core/company_setup/company_setup_controller.dart';
import '../home/presentation/pages/travel_approval_detail_dialog.dart';
import '../support/presentation/widgets/support_workspace_shell.dart';
import 'travel_dashboard_data.dart';
import 'travel_approval_timeline_dialog.dart';

class TravelDashboardPage extends StatefulWidget {
  const TravelDashboardPage({super.key});
  @override
  State<TravelDashboardPage> createState() => _TravelDashboardPageState();
}

class _TravelDashboardPageState extends State<TravelDashboardPage> {
  final api = ApiClient();
  final prefs = SharedPreferencesAsync();
  final keys = [
    'division',
    'department',
    'employee',
    'route',
    'non_flat_route',
    'vehicle',
  ];
  final labels = const {
    'division': 'ฝ่าย',
    'department': 'แผนก',
    'employee': 'พนักงาน',
    'route': 'เส้นทางเหมาจ่าย',
    'non_flat_route': 'เส้นทางไม่เหมาจ่าย',
    'vehicle': 'ประเภทรถ',
  };
  final selections = <String, Set<String>>{
    for (final k in [
      'division',
      'department',
      'employee',
      'route',
      'vehicle',
      'type',
    ])
      k: <String>{},
  };
  final hidden = <String>{};
  final collapsed = <String>{};
  final modes = <String, String>{};
  late List<String> order;
  List<TravelDashboardRow> all = [];
  bool loading = true, failed = false, filtersOpen = true;
  bool groupGraph = false;
  String groupChartMode = 'horizontal';
  final selectedGroups = <String>{'employee'};
  DateTimeRange? dateRange;
  int top = 10;
  int graphColumns = 2;
  static const statusLabels = <String, String>{
    'DRAFT': 'ฉบับร่าง',
    'PENDING': 'รออนุมัติ',
    'APPROVED': 'อนุมัติแล้ว',
    'REJECTED': 'ไม่อนุมัติ',
    'RETURNED': 'ตีกลับ',
    'CANCELLED': 'ยกเลิก',
    'HOLD': 'พักเอกสาร',
  };
  String? get prefKey {
    final session = appAuthController.session;
    if (session?.companyId == null || session?.userId == null) return null;
    return 'travel.dashboard.${session!.companyId}.${session.userId}';
  }

  @override
  void initState() {
    super.initState();
    dateRange = _currentMonth();
    order = List.of(keys);
    userDefaultChartModeNotifier.addListener(_chartDefaultChanged);
    _load();
    _loadPrefs();
  }

  @override
  void dispose() {
    userDefaultChartModeNotifier.removeListener(_chartDefaultChanged);
    api.dispose();
    super.dispose();
  }

  void _chartDefaultChanged() {
    if (mounted) setState(() {});
  }

  String? get _allChartMode {
    final selected = keys
        .map(
          (key) => normalizeChartMode(
            modes[key] ?? userDefaultChartModeNotifier.value,
          ),
        )
        .toSet();
    return selected.length == 1 ? selected.first : null;
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final response = await api.get('/api/company/travel-claims/dashboard');
      final items = (response['items'] as List).cast<Map<String, dynamic>>();
      final rows = items
          .map(TravelDashboardRow.fromJson)
          .where((row) => row.status == 'APPROVED')
          .toList();
      if (mounted) {
        setState(() {
          all = rows;
          loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          failed = true;
          loading = false;
        });
      }
    }
  }

  Future<void> _loadPrefs() async {
    final key = prefKey;
    if (key == null) return;
    try {
      final text = await prefs.getString(key);
      if (text == null) return;
      final data = jsonDecode(text) as Map<String, dynamic>;
      final saved = (data['order'] as List)
          .whereType<String>()
          .where(keys.contains)
          .toSet()
          .toList();
      for (final k in keys) {
        if (!saved.contains(k)) saved.add(k);
      }
      if (!mounted) return;
      setState(() {
        order = saved;
        hidden.addAll(
          (data['hidden'] as List).whereType<String>().where(keys.contains),
        );
        modes.addAll(Map<String, String>.from(data['modes'] as Map));
        final savedColumns = data['graphColumns'];
        if (savedColumns is int && [2, 3, 4].contains(savedColumns)) {
          graphColumns = savedColumns;
        }
      });
    } catch (_) {
      /* Invalid stored preferences fall back to defaults. */
    }
  }

  Future<void> _savePrefs() async {
    final key = prefKey;
    if (key != null) {
      await prefs.setString(
        key,
        jsonEncode({
          'order': order,
          'hidden': hidden.toList(),
          'modes': modes,
          'graphColumns': graphColumns,
        }),
      );
    }
  }

  String value(TravelDashboardRow r, String key) => switch (key) {
    'division' => r.division,
    'department' => r.department,
    'employee' => r.employee,
    'route' => r.route,
    'non_flat_route' => r.route,
    'vehicle' => r.vehicle,
    'type' => r.flatFare ? 'เหมาจ่าย' : 'ตามระยะทาง',
    _ => '',
  };
  List<TravelDashboardRow> get filtered {
    final f = TravelDashboardFilter(
      divisions: selections['division']!,
      departments: selections['department']!,
      employees: selections['employee']!,
      vehicles: selections['vehicle']!,
      routes: selections['route']!,
      types: selections['type']!,
      from: dateRange?.start,
      to: dateRange?.end,
    );
    return all.where(f.matches).toList();
  }

  Future<void> _pickFilter(String key) async {
    final options =
        all
            .where((r) => key != 'route' || r.flatFare)
            .map((r) => value(r, key))
            .where((x) => x.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final pending = Set<String>.of(selections[key]!);
    var query = '';
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text('เลือก${labels[key] ?? 'ประเภทการเดินทาง'}'),
          content: SizedBox(
            width: 500,
            height: (MediaQuery.sizeOf(context).height - 260).clamp(
              120.0,
              400.0,
            ),
            child: Column(
              children: [
                const Divider(height: 1, thickness: .6),
                const SizedBox(height: 16),
                TextField(
                  onChanged: (value) =>
                      update(() => query = value.trim().toLowerCase()),
                  decoration: const InputDecoration(
                    labelText: 'ค้นหาข้อมูล',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(4)),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final visible = options
                          .where((item) => item.toLowerCase().contains(query))
                          .toList();
                      if (visible.isEmpty) {
                        return const Center(child: Text('ไม่พบข้อมูล'));
                      }
                      return ListView.separated(
                        itemCount: visible.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, thickness: .6),
                        itemBuilder: (context, index) {
                          final item = visible[index];
                          return CheckboxListTile(
                            value: pending.contains(item),
                            title: Text(item),
                            onChanged: (checked) => update(() {
                              if (checked == true) {
                                pending.add(item);
                              } else {
                                pending.remove(item);
                              }
                            }),
                          );
                        },
                      );
                    },
                  ),
                ),
                const Divider(height: 1, thickness: .6),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('ตกลง'),
            ),
          ],
        ),
      ),
    );
    if (result == true && mounted) setState(() => selections[key] = pending);
  }

  DateTimeRange _currentMonth() {
    final now = DateTime.now();
    return DateTimeRange(
      start: DateTime(now.year, now.month),
      end: DateTime(now.year, now.month + 1, 0),
    );
  }

  Future<void> _date() async {
    DateTime? start = dateRange?.start;
    DateTime? end = dateRange?.end;
    final result = await showDialog<DateTimeRange>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('เลือกช่วงวันที่เดินทาง'),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  start == null
                      ? 'เลือกวันที่เริ่มต้น'
                      : end == null
                      ? 'เลือกวันที่สิ้นสุด'
                      : '${DateFormat('dd/MM/yyyy').format(start!)} – ${DateFormat('dd/MM/yyyy').format(end!)}',
                ),
                CalendarDatePicker(
                  initialDate: start ?? DateTime.now(),
                  firstDate: DateTime(2000),
                  lastDate: DateTime(9998, 12, 31),
                  onDateChanged: (value) => update(() {
                    if (start == null || end != null) {
                      start = value;
                      end = null;
                    } else if (value.isBefore(start!)) {
                      end = start;
                      start = value;
                    } else {
                      end = value;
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
    if (result != null && mounted) setState(() => dateRange = result);
  }

  Future<void> _details(List<TravelDashboardRow> rows, String title) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 700,
          height: (MediaQuery.sizeOf(context).height - 260).clamp(120.0, 500.0),
          child: Column(
            children: [
              const Divider(height: 1, thickness: .6),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(
                  children: [
                    for (final r in rows) ...[
                      ListTile(
                        title: Text(r.number),
                        subtitle: Text(
                          '${r.employee} · ${r.division} / ${r.department}\n${r.route} · ${statusLabels[r.status] ?? r.status} · ${NumberFormat('#,##0.##').format(r.total)} บาท\nวัตถุประสงค์: ${r.purpose.trim().isEmpty ? '-' : r.purpose}',
                        ),
                        trailing: Wrap(
                          spacing: 4,
                          children: [
                            TextButton(
                              onPressed: () => showDialog<void>(
                                context: context,
                                builder: (_) => TravelApprovalTimelineDialog(
                                  api: api,
                                  id: r.id,
                                ),
                              ),
                              child: const Text('ดูประวัติ'),
                            ),
                            TextButton(
                              onPressed: () => showDialog<void>(
                                context: context,
                                builder: (_) => TravelApprovalDetailDialog(
                                  api: api,
                                  summary: {'id': r.id, 'number': r.number},
                                  readOnly: true,
                                ),
                              ),
                              child: const Text('ดูเอกสาร'),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1, thickness: .6),
                    ],
                  ],
                ),
              ),
              const Divider(height: 1, thickness: .6),
            ],
          ),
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

  Widget _graph(List<MapEntry<String, double>> values, String mode) {
    if (values.isEmpty) {
      return const SizedBox(
        height: 100,
        child: Center(child: Text('ไม่พบข้อมูลตามตัวกรอง')),
      );
    }
    final maxValue = values.map((e) => e.value).reduce((a, b) => a > b ? a : b);
    final safeMax = maxValue <= 0 ? 1.0 : maxValue;
    final color = Theme.of(context).colorScheme.primary;
    if (mode == 'circle') {
      final sum = values.fold<double>(0, (a, b) => a + b.value);
      if (sum <= 0) return const Text('ยอดรวมเป็นศูนย์');
      return SizedBox(
        height: 160,
        child: PieChart(
          PieChartData(
            sections: [
              for (var i = 0; i < values.length; i++)
                PieChartSectionData(
                  value: values[i].value,
                  color: Colors.primaries[i % Colors.primaries.length],
                  title: '${(values[i].value / sum * 100).toStringAsFixed(0)}%',
                  radius: 55,
                ),
            ],
          ),
        ),
      );
    }
    if (mode == 'line') {
      return SizedBox(
        height: 160,
        child: LineChart(
          LineChartData(
            minY: 0,
            maxY: safeMax * 1.2,
            titlesData: const FlTitlesData(show: false),
            lineBarsData: [
              LineChartBarData(
                spots: [
                  for (var i = 0; i < values.length; i++)
                    FlSpot(i.toDouble(), values[i].value),
                ],
                color: color,
                barWidth: 3,
              ),
            ],
          ),
        ),
      );
    }
    if (mode == 'vertical') {
      return SizedBox(
        height: 160,
        child: BarChart(
          BarChartData(
            maxY: safeMax * 1.2,
            titlesData: const FlTitlesData(show: false),
            barGroups: [
              for (var i = 0; i < values.length; i++)
                BarChartGroupData(
                  x: i,
                  barRods: [
                    BarChartRodData(
                      toY: values[i].value,
                      color: color,
                      width: 14,
                    ),
                  ],
                ),
            ],
          ),
        ),
      );
    }
    return Column(
      children: [
        for (final e in values)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(e.key)),
                    Text(NumberFormat('#,##0.##').format(e.value)),
                  ],
                ),
                const SizedBox(height: 5),
                LinearProgressIndicator(value: e.value / safeMax),
              ],
            ),
          ),
      ],
    );
  }

  Widget _card(String key, List<TravelDashboardRow> rows) {
    final scoped = switch (key) {
      'route' => rows.where((r) => r.flatFare),
      'non_flat_route' => rows.where((r) => !r.flatFare),
      _ => rows,
    };
    final ranked = rankTravelAmounts(scoped, (r) => value(r, key), top);
    return Card(
      key: ValueKey(key),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => setState(() {
                if (!collapsed.add(key)) collapsed.remove(key);
              }),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'สรุป${labels[key]}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'ย้ายขึ้น',
                    onPressed:
                        order.where((k) => !hidden.contains(k)).first == key
                        ? null
                        : () => _moveCard(key, -1),
                    icon: const Icon(Icons.arrow_upward, size: 20),
                  ),
                  IconButton(
                    tooltip: 'ย้ายลง',
                    onPressed:
                        order.where((k) => !hidden.contains(k)).last == key
                        ? null
                        : () => _moveCard(key, 1),
                    icon: const Icon(Icons.arrow_downward, size: 20),
                  ),
                  DropdownButton<String>(
                    style: Theme.of(context).textTheme.bodyMedium,
                    value: normalizeChartMode(
                      modes[key] ?? userDefaultChartModeNotifier.value,
                    ),
                    items: [
                      for (final mode in chartModes.keys)
                        DropdownMenuItem(
                          value: mode,
                          child: chartModeLabel(mode),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => modes[key] = v);
                      _savePrefs();
                    },
                  ),
                  IconButton(
                    tooltip: 'ซ่อน',
                    onPressed: () {
                      setState(() => hidden.add(key));
                      _savePrefs();
                    },
                    icon: const Icon(Icons.visibility_off_outlined),
                  ),
                  Icon(
                    collapsed.contains(key)
                        ? Icons.expand_more
                        : Icons.expand_less,
                  ),
                ],
              ),
            ),
            if (!collapsed.contains(key)) ...[
              _graph(
                ranked,
                normalizeChartMode(
                  modes[key] ?? userDefaultChartModeNotifier.value,
                ),
              ),
              if (normalizeChartMode(
                    modes[key] ?? userDefaultChartModeNotifier.value,
                  ) !=
                  'horizontal')
                for (final e in ranked)
                  Text(
                    '${e.key} · ${NumberFormat('#,##0.##').format(e.value)} บาท',
                  ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () =>
                      _details(scoped.toList(), 'รายละเอียด${labels[key]}'),
                  child: const Text('ดูรายละเอียด'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _groupSummary(List<TravelDashboardRow> rows, String selectedGroup) {
    final scoped = switch (selectedGroup) {
      'route' => rows.where((row) => row.flatFare),
      'non_flat_route' => rows.where((row) => !row.flatFare),
      _ => rows,
    };
    final entries = rankTravelAmounts(
      scoped,
      (row) => value(row, selectedGroup),
      scoped.length,
    );
    if (groupGraph) {
      return Container(
        constraints: const BoxConstraints(maxWidth: 470),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('สรุป${labels[selectedGroup]}'),
            _graph(entries, groupChartMode),
            if (groupChartMode != 'horizontal')
              for (var i = 0; i < entries.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Icon(
                        Icons.square,
                        size: 12,
                        color: groupChartMode == 'circle'
                            ? Colors.primaries[i % Colors.primaries.length]
                            : Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(entries[i].key)),
                      Text(NumberFormat('#,##0.##').format(entries[i].value)),
                    ],
                  ),
                ),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowColor: WidgetStatePropertyAll(
          Theme.of(context).colorScheme.primary.withValues(alpha: .12),
        ),
        columns: [
          DataColumn(label: Text(labels[selectedGroup]!)),
          const DataColumn(label: Text('จำนวนเอกสาร'), numeric: true),
          const DataColumn(label: Text('ยอดรวม (บาท)'), numeric: true),
        ],
        rows: [
          for (final entry in entries)
            DataRow(
              cells: [
                DataCell(Text(entry.key)),
                DataCell(
                  Text(
                    '${scoped.where((row) => value(row, selectedGroup).trim() == entry.key).length}',
                  ),
                ),
                DataCell(Text(NumberFormat('#,##0.##').format(entry.value))),
              ],
            ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, String key) => InkWell(
    onTap: () => setState(() {
      if (!collapsed.add(key)) collapsed.remove(key);
    }),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          Icon(collapsed.contains(key) ? Icons.expand_more : Icons.expand_less),
        ],
      ),
    ),
  );

  void _moveCard(String key, int direction) {
    setState(() {
      final visible = order.where((k) => !hidden.contains(k)).toList();
      final index = visible.indexOf(key);
      final target = index + direction;
      if (index < 0 || target < 0 || target >= visible.length) return;
      visible.removeAt(index);
      visible.insert(target, key);
      order = [...visible, ...order.where(hidden.contains)];
    });
    _savePrefs();
  }

  @override
  Widget build(BuildContext context) {
    final allRows = filtered.where((r) => r.status == 'APPROVED').toList();
    final rows = allRows;
    final listedRows = allRows;
    final total = rows.fold<double>(0, (a, b) => a + b.total);
    return SupportWorkspaceShell(
      pageTitle: 'Dashboard เบิกค่าเดินทาง',
      activeMenu: 'travelDashboard',
      menuScope: WorkspaceMenuScope.company,
      child: loading
          ? const Center(child: CircularProgressIndicator())
          : failed
          ? Center(
              child: TextButton(
                onPressed: _load,
                child: const Text('โหลดข้อมูลอีกครั้ง'),
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(LaooLayout.cardMargin),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      title: const WorkspacePageTitle(
                        title: 'Dashboard เบิกค่าเดินทาง',
                        favoriteKey: '67003',
                      ),
                      subtitle: const Text(
                        'ภาพรวมตามสิทธิ์การเข้าถึงและสายผู้บังคับบัญชา',
                      ),
                      onTap: () => setState(() => filtersOpen = !filtersOpen),
                      trailing: IconButton(
                        onPressed: () =>
                            setState(() => filtersOpen = !filtersOpen),
                        icon: Icon(
                          filtersOpen ? Icons.expand_less : Icons.expand_more,
                        ),
                        tooltip: 'ย่อหรือขยายตัวกรอง',
                      ),
                    ),
                  ),
                  if (filtersOpen) ...[
                    const SizedBox(height: 8),
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: _date,
                              child: Text(
                                dateRange == null
                                    ? 'ช่วงวันที่เดินทาง'
                                    : 'วันที่เดินทาง: ${DateFormat('dd/MM/yyyy').format(dateRange!.start)} – ${DateFormat('dd/MM/yyyy').format(dateRange!.end)}',
                              ),
                            ),
                            for (final k in [
                              'division',
                              'department',
                              'employee',
                              'type',
                              'route',
                              'vehicle',
                            ])
                              OutlinedButton(
                                onPressed: () => _pickFilter(k),
                                child: Text(
                                  '${labels[k] ?? 'ประเภท'}: ${selections[k]!.isEmpty ? 'ทั้งหมด' : '${selections[k]!.length} รายการ'}',
                                ),
                              ),
                            OutlinedButton(
                              onPressed: () => setState(() {
                                for (final s in selections.values) {
                                  s.clear();
                                }
                                dateRange = _currentMonth();
                              }),
                              child: const Text('ล้างตัวกรอง'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              'สรุปค่าเดินทางที่อนุมัติแล้ว',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          Text(
                            'ยอดเงินและกราฟคิดเฉพาะเอกสารอนุมัติแล้ว',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final count = constraints.maxWidth < 600
                                  ? 1
                                  : constraints.maxWidth < 950
                                  ? 2
                                  : 4;
                              final width =
                                  (constraints.maxWidth - (count - 1) * 12) /
                                  count;
                              return Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                children: [
                                  for (final p in [
                                    (
                                      'ยอดรวม',
                                      '${NumberFormat('#,##0.##').format(total)} บาท',
                                    ),
                                    ('เอกสาร', '${rows.length} รายการ'),
                                    (
                                      'พนักงาน',
                                      '${rows.map((r) => r.employee).toSet().length} คน',
                                    ),
                                    (
                                      'เฉลี่ยต่อเอกสาร',
                                      '${NumberFormat('#,##0.##').format(rows.isEmpty ? 0 : total / rows.length)} บาท',
                                    ),
                                  ])
                                    SizedBox(
                                      width: width,
                                      child: Card(
                                        margin: EdgeInsets.zero,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                          side: BorderSide(
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.outlineVariant,
                                            width: .6,
                                          ),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.all(18),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(p.$1),
                                              const SizedBox(height: 8),
                                              Text(
                                                p.$2,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleLarge
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _sectionHeader('สรุปตามกลุ่ม', 'section_groups'),
                          if (!collapsed.contains('section_groups')) ...[
                            const Divider(),
                            Row(
                              children: [
                                for (final graph in [false, true])
                                  Container(
                                    decoration: BoxDecoration(
                                      border: Border(
                                        bottom: BorderSide(
                                          color: groupGraph == graph
                                              ? Theme.of(
                                                  context,
                                                ).colorScheme.primary
                                              : Colors.transparent,
                                          width: 3,
                                        ),
                                      ),
                                    ),
                                    child: TextButton(
                                      onPressed: () =>
                                          setState(() => groupGraph = graph),
                                      style: TextButton.styleFrom(
                                        foregroundColor: groupGraph == graph
                                            ? Theme.of(
                                                context,
                                              ).colorScheme.primary
                                            : Theme.of(
                                                context,
                                              ).colorScheme.onSurfaceVariant,
                                      ),
                                      child: Text(graph ? 'กราฟ' : 'ตาราง'),
                                    ),
                                  ),
                              ],
                            ),
                            const Divider(height: 1),
                            const SizedBox(height: 16),
                            if (groupGraph) ...[
                              SizedBox(
                                width: 220,
                                child: DropdownButtonFormField<String>(
                                  initialValue: groupChartMode,
                                  decoration: const InputDecoration(
                                    labelText: 'รูปแบบกราฟ',
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.all(
                                        Radius.circular(4),
                                      ),
                                    ),
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'horizontal',
                                      child: Text('แท่งแนวนอน'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'vertical',
                                      child: Text('แท่งแนวตั้ง'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'circle',
                                      child: Text('วงกลม'),
                                    ),
                                  ],
                                  onChanged: (value) {
                                    if (value != null)
                                      setState(() => groupChartMode = value);
                                  },
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final key in [
                                  'employee',
                                  'division',
                                  'department',
                                  'route',
                                  'non_flat_route',
                                  'vehicle',
                                ])
                                  OutlinedButton(
                                    onPressed: () => setState(() {
                                      if (!selectedGroups.add(key)) {
                                        selectedGroups.remove(key);
                                      }
                                    }),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor:
                                          selectedGroups.contains(key)
                                          ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                                .withValues(alpha: .12)
                                          : null,
                                    ),
                                    child: Text(labels[key]!),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                for (final key in [
                                  'employee',
                                  'division',
                                  'department',
                                  'route',
                                  'non_flat_route',
                                  'vehicle',
                                ])
                                  if (selectedGroups.contains(key))
                                    _groupSummary(rows, key),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _sectionHeader(
                            'รายการเอกสาร · อนุมัติแล้ว',
                            'section_documents',
                          ),
                          if (!collapsed.contains('section_documents')) ...[
                            const SizedBox(height: 8),
                            if (listedRows.isEmpty)
                              const Text('ไม่พบรายการตามตัวกรอง')
                            else ...[
                              for (final r in listedRows.take(5)) ...[
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  child: Wrap(
                                    spacing: 16,
                                    runSpacing: 8,
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            r.number,
                                            style: Theme.of(
                                              context,
                                            ).textTheme.titleSmall,
                                          ),
                                          Text(
                                            'วันที่จัดทำ: ${r.claimDate == null ? '-' : CompanyDateFormatter.formatDateByYearFormat(r.claimDate!, companySetupController.current?.yearFormat ?? 'AD')} · ${r.department} / ${r.employee}',
                                          ),
                                          Text(
                                            '${r.route} · ${statusLabels[r.status] ?? r.status}',
                                          ),
                                          Text(
                                            'สถานที่: ${r.workPlace.isEmpty ? '-' : r.workPlace}',
                                          ),
                                          Text(
                                            'วัตถุประสงค์: ${r.purpose.isEmpty ? '-' : r.purpose}',
                                          ),
                                          Text(
                                            'วันที่เดินทาง: ${CompanyDateFormatter.formatDateByYearFormat(r.startDate, companySetupController.current?.yearFormat ?? 'AD')}${r.startTime.isEmpty ? '' : ' ${r.startTime.substring(0, 5)}'} – ${CompanyDateFormatter.formatDateByYearFormat(r.endDate ?? r.startDate, companySetupController.current?.yearFormat ?? 'AD')}${r.endTime.isEmpty ? '' : ' ${r.endTime.substring(0, 5)}'}',
                                          ),
                                        ],
                                      ),
                                      Wrap(
                                        spacing: 8,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 8,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                                  .withValues(alpha: .12),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              '${NumberFormat('#,##0.##').format(r.total)} บาท',
                                              style: TextStyle(
                                                color: Theme.of(
                                                  context,
                                                ).colorScheme.primary,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                          TextButton(
                                            onPressed: () => showDialog<void>(
                                              context: context,
                                              builder: (_) =>
                                                  TravelApprovalTimelineDialog(
                                                    api: api,
                                                    id: r.id,
                                                  ),
                                            ),
                                            child: const Text('ดูประวัติ'),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const Divider(height: 1, thickness: .6),
                              ],
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: () =>
                                      _details(listedRows, 'รายการเอกสาร'),
                                  child: const Text('ดูรายละเอียดทั้งหมด'),
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
