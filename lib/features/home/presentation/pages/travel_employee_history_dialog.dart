import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/api/api_client.dart';
import '../../../../core/company_setup/company_date_formatter.dart';
import '../../../../core/company_setup/company_setup_controller.dart';

class TravelEmployeeHistoryDialog extends StatefulWidget {
  const TravelEmployeeHistoryDialog({
    super.key,
    required this.api,
    required this.claimId,
    required this.openDetail,
  });
  final ApiClient api;
  final int claimId;
  final void Function(BuildContext, Map<String, dynamic>) openDetail;
  @override
  State<TravelEmployeeHistoryDialog> createState() =>
      _TravelEmployeeHistoryDialogState();
}

class _TravelEmployeeHistoryDialogState
    extends State<TravelEmployeeHistoryDialog> {
  late DateTime from;
  late DateTime to;
  late Future<dynamic> data;
  String chartType = 'horizontal';
  bool showGraphs = false;
  final selectedCharts = <String>{
    'monthly',
    'count',
    'purpose',
    'place',
    'expense',
  };
  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    from = DateTime(now.year);
    to = DateTime(now.year, now.month, now.day);
    data = load();
  }

  String iso(DateTime value) => DateFormat('yyyy-MM-dd').format(value);
  String date(DateTime value) => CompanyDateFormatter.formatDateByYearFormat(
    value,
    companySetupController.current?.yearFormat ?? 'AD',
  );
  String money(num value) => NumberFormat('#,##0.##').format(value);
  Future<dynamic> load() => widget.api.get(
    '/api/company/travel-claims/${widget.claimId}/employee-history?from=${iso(from)}&to=${iso(to)}',
  );
  Future<void> pickRange() async {
    DateTime? start = from;
    DateTime? end = to;
    final selected = await showDialog<DateTimeRange>(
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
                  end == null
                      ? 'เลือกวันที่สิ้นสุด'
                      : '${date(start!)} – ${date(end!)}',
                ),
                CalendarDatePicker(
                  initialDate: start!,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(9998, 12, 31),
                  onDateChanged: (value) => update(() {
                    if (end != null) {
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
              onPressed: end == null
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
    if (selected == null || !mounted) return;
    setState(() {
      from = selected.start;
      to = selected.end;
      data = load();
    });
  }

  Widget chart(
    String title,
    List<Map<String, dynamic>> items,
    String Function(Map<String, dynamic>) group, {
    bool chronological = false,
    bool count = false,
    bool summary = false,
  }) {
    final totals = <String, double>{};
    for (final item in items) {
      final label = group(item).trim();
      final key = label.isEmpty ? 'ไม่ระบุ' : label;
      totals[key] =
          (totals[key] ?? 0) +
          (count ? 1 : ((item['total'] as num?)?.toDouble() ?? 0));
    }
    final values = totals.entries.where((entry) => entry.value != 0).toList();
    if (chronological) {
      values.sort((a, b) => a.key.compareTo(b.key));
    } else {
      values.sort((a, b) => b.value.compareTo(a.value));
    }
    final shown = values;
    final max = shown.fold<double>(0, (a, b) => b.value > a ? b.value : a);
    final total = shown.fold<double>(0, (sum, item) => sum + item.value);
    final color = Theme.of(context).colorScheme.primary;
    String percent(double value) =>
        '${NumberFormat('#,##0.#').format(total > 0 ? value * 100 / total : 0)}%';
    Widget amount(num value) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        '${money(value)} ${count ? 'ครั้ง' : 'บาท'}',
        style: TextStyle(color: color, fontSize: 13),
      ),
    );
    if (summary) {
      return Card(
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: Theme.of(context).dividerColor),
          borderRadius: BorderRadius.circular(4),
        ),
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          key: PageStorageKey('history-summary-$title'),
          initiallyExpanded: false,
          collapsedBackgroundColor: color.withValues(alpha: .08),
          backgroundColor: color.withValues(alpha: .08),
          title: Text(title, style: TextStyle(color: color, fontSize: 16)),
          children: [
            if (shown.isEmpty)
              Container(
                color: Colors.white,
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                child: const Text('ไม่มีข้อมูลในช่วงวันที่เลือก'),
              )
            else
              for (var i = 0; i < shown.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: .6,
                    thickness: .6,
                    color: Theme.of(context).dividerColor,
                  ),
                Container(
                  color: Colors.white,
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(shown[i].key),
                      amount(shown[i].value),
                      Text(
                        '(${percent(shown[i].value)})',
                        style: TextStyle(color: color, fontSize: 14),
                      ),
                    ],
                  ),
                ),
              ],
          ],
        ),
      );
    }
    return Card(
      shape: RoundedRectangleBorder(
        side: BorderSide(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontSize: 14),
            ),
            const SizedBox(height: 8),
            if (shown.isEmpty)
              const Text('ไม่มีข้อมูลในช่วงวันที่เลือก')
            else ...[
              if (summary)
                const SizedBox.shrink()
              else if (chartType == 'horizontal')
                for (final item in shown)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              item.key,
                              style: const TextStyle(fontSize: 13),
                            ),
                            amount(item.value),
                            Text(
                              '(${percent(item.value)})',
                              style: TextStyle(color: color, fontSize: 14),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(
                          value: total > 0 ? item.value / total : 0,
                          minHeight: 12,
                          color: color,
                          backgroundColor: color.withValues(alpha: .12),
                        ),
                      ],
                    ),
                  )
              else if (chartType == 'pie' && max > 0)
                SizedBox(
                  height: 150,
                  child: PieChart(
                    PieChartData(
                      sections: [
                        for (var i = 0; i < shown.length; i++)
                          PieChartSectionData(
                            value: shown[i].value > 0 ? shown[i].value : 0,
                            color: Color.lerp(
                              color,
                              Theme.of(context).colorScheme.secondary,
                              shown.length > 1 ? i / (shown.length - 1) : 0,
                            ),
                            title: '',
                            radius: 55,
                          ),
                      ],
                      centerSpaceRadius: 0,
                    ),
                  ),
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: shown.length * 32.0 < 140
                        ? 140
                        : shown.length * 32.0,
                    height: 130,
                    child: BarChart(
                      BarChartData(
                        minY: 0,
                        maxY: max > 0 ? max * 1.2 : 1,
                        titlesData: const FlTitlesData(show: false),
                        borderData: FlBorderData(show: false),
                        barGroups: [
                          for (var i = 0; i < shown.length; i++)
                            BarChartGroupData(
                              x: i,
                              barRods: [
                                BarChartRodData(
                                  toY: shown[i].value,
                                  color: color,
                                  width: 14,
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              if (summary || chartType != 'horizontal')
                for (final item in shown)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (!summary && chartType == 'pie' && max > 0) ...[
                          Container(
                            width: 10,
                            height: 10,
                            color: Color.lerp(
                              color,
                              Theme.of(context).colorScheme.secondary,
                              shown.length > 1
                                  ? shown.indexOf(item) / (shown.length - 1)
                                  : 0,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(item.key, style: const TextStyle(fontSize: 13)),
                        amount(item.value),
                        Text(
                          '(${percent(item.value)})',
                          style: TextStyle(color: color, fontSize: 14),
                        ),
                      ],
                    ),
                  ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1100, maxHeight: 850),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'ตรวจสอบประวัติการเบิก',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                  tooltip: 'ปิด',
                ),
              ],
            ),
          ),
          const Divider(height: 1, thickness: .6),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final controls = Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Text('วันที่ขอเบิก'),
                          OutlinedButton.icon(
                            onPressed: pickRange,
                            icon: const Icon(Icons.calendar_today_outlined),
                            label: Text('${date(from)} – ${date(to)}'),
                          ),
                        ],
                      );
                      final total = FutureBuilder<dynamic>(
                        future: data,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState !=
                                  ConnectionState.done ||
                              snapshot.data is! Map)
                            return const SizedBox.shrink();
                          final items =
                              ((snapshot.data as Map)['items'] as List? ??
                                      const [])
                                  .whereType<Map>();
                          final value = items.fold<num>(
                            0,
                            (sum, item) => sum + ((item['total'] as num?) ?? 0),
                          );
                          final color = Theme.of(context).colorScheme.primary;
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: .1),
                              border: Border.all(
                                color: color.withValues(alpha: .35),
                              ),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text('รวมเงินทั้งสิ้น'),
                                Text(
                                  '${money(value)} บาท',
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(color: color),
                                ),
                              ],
                            ),
                          );
                        },
                      );
                      if (constraints.maxWidth < 600)
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            controls,
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: total,
                            ),
                          ],
                        );
                      return Row(
                        children: [
                          Expanded(child: controls),
                          const SizedBox(width: 12),
                          total,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  FutureBuilder<dynamic>(
                    future: data,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: CircularProgressIndicator(),
                          ),
                        );
                      }
                      if (snapshot.hasError || snapshot.data is! Map) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'ไม่สามารถโหลดประวัติได้ กรุณาตรวจสอบสิทธิ์เข้าถึงและลองอีกครั้ง',
                            ),
                            TextButton(
                              onPressed: () => setState(() => data = load()),
                              child: const Text('ลองอีกครั้ง'),
                            ),
                          ],
                        );
                      }
                      final items =
                          ((snapshot.data as Map)['items'] as List? ?? const [])
                              .whereType<Map>()
                              .map((e) => Map<String, dynamic>.from(e))
                              .toList();
                      final expenseItems = <Map<String, dynamic>>[
                        for (final entry in const {
                          'fuel': 'ค่าน้ำมัน / ค่าเดินทาง',
                          'lodging': 'ค่าที่พัก',
                          'toll': 'ค่าทางด่วน',
                          'parking': 'ค่าจอดรถ',
                          'transport': 'ค่าพาหนะสาธารณะ',
                        }.entries)
                          {
                            'category': entry.value,
                            'total': items.fold<num>(
                              0,
                              (sum, item) =>
                                  sum + ((item[entry.key] as num?) ?? 0),
                            ),
                          },
                      ];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Card(
                            margin: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              side: BorderSide(
                                color: Theme.of(context).dividerColor,
                              ),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: ExpansionTile(
                              initiallyExpanded: true,
                              title: const Text('สรุปข้อมูลและกราฟ'),
                              childrenPadding: const EdgeInsets.all(16),
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SegmentedButton<bool>(
                                      style: SegmentedButton.styleFrom(
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                      ),
                                      segments: const [
                                        ButtonSegment(
                                          value: false,
                                          label: Text('สรุปข้อมูล'),
                                        ),
                                        ButtonSegment(
                                          value: true,
                                          label: Text('กราฟ'),
                                        ),
                                      ],
                                      selected: {showGraphs},
                                      onSelectionChanged: (value) => setState(
                                        () => showGraphs = value.first,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    if (showGraphs)
                                      Wrap(
                                        spacing: 8,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          const Text('รูปแบบกราฟ'),
                                          DropdownButton<String>(
                                            value: chartType,
                                            items: const [
                                              DropdownMenuItem(
                                                value: 'horizontal',
                                                child: Text('แนวนอน'),
                                              ),
                                              DropdownMenuItem(
                                                value: 'vertical',
                                                child: Text('แนวตั้ง'),
                                              ),
                                              DropdownMenuItem(
                                                value: 'pie',
                                                child: Text('วงกลม'),
                                              ),
                                            ],
                                            onChanged: (value) {
                                              if (value != null)
                                                setState(
                                                  () => chartType = value,
                                                );
                                            },
                                          ),
                                        ],
                                      ),
                                    Text(
                                      'สรุปยอดตามเอกสารในช่วงที่เลือก · ทุกสถานะ · ไม่รวมเอกสารปัจจุบัน',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                    const SizedBox(height: 8),
                                    LayoutBuilder(
                                      builder: (context, constraints) {
                                        final width = constraints.maxWidth < 700
                                            ? constraints.maxWidth
                                            : (constraints.maxWidth -
                                                      (showGraphs ? 248 : 12)) /
                                                  2;
                                        final charts = Wrap(
                                          spacing: 12,
                                          runSpacing: 12,
                                          children: [
                                            if (!showGraphs ||
                                                selectedCharts.contains(
                                                  'monthly',
                                                ))
                                              SizedBox(
                                                width: width,
                                                child: chart(
                                                  'ประจำเดือน',
                                                  items,
                                                  (r) => '${r['date']}'
                                                      .substring(0, 7),
                                                  chronological: true,
                                                  summary: !showGraphs,
                                                ),
                                              ),
                                            if (!showGraphs ||
                                                selectedCharts.contains(
                                                  'count',
                                                ))
                                              SizedBox(
                                                width: width,
                                                child: chart(
                                                  'ประจำเดือน · จำนวนครั้ง',
                                                  items,
                                                  (r) => '${r['date']}'
                                                      .substring(0, 7),
                                                  chronological: true,
                                                  count: true,
                                                  summary: !showGraphs,
                                                ),
                                              ),
                                            if (!showGraphs ||
                                                selectedCharts.contains(
                                                  'purpose',
                                                ))
                                              SizedBox(
                                                width: width,
                                                child: chart(
                                                  'ตามวัตถุประสงค์',
                                                  items,
                                                  (r) =>
                                                      '${r['purpose'] ?? ''}',
                                                  summary: !showGraphs,
                                                ),
                                              ),
                                            if (!showGraphs ||
                                                selectedCharts.contains(
                                                  'place',
                                                ))
                                              SizedBox(
                                                width: width,
                                                child: chart(
                                                  'สถานที่ปฏิบัติงาน',
                                                  items,
                                                  (r) =>
                                                      '${r['workPlace'] ?? ''}',
                                                  summary: !showGraphs,
                                                ),
                                              ),
                                            if (!showGraphs ||
                                                selectedCharts.contains(
                                                  'expense',
                                                ))
                                              SizedBox(
                                                width: width,
                                                child: chart(
                                                  'ประเภทค่าใช้จ่าย',
                                                  expenseItems,
                                                  (r) => '${r['category']}',
                                                  summary: !showGraphs,
                                                ),
                                              ),
                                          ],
                                        );
                                        if (!showGraphs) return charts;
                                        final options = Container(
                                          width: constraints.maxWidth < 700
                                              ? double.infinity
                                              : 220,
                                          padding: const EdgeInsets.all(12),
                                          decoration: BoxDecoration(
                                            border: Border.all(
                                              color: Theme.of(
                                                context,
                                              ).dividerColor,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'กราฟที่แสดง',
                                                style: TextStyle(
                                                  color: Theme.of(
                                                    context,
                                                  ).colorScheme.primary,
                                                ),
                                              ),
                                              for (final entry in const {
                                                'monthly': 'ประจำเดือน',
                                                'count':
                                                    'ประจำเดือน · จำนวนครั้ง',
                                                'purpose': 'ตามวัตถุประสงค์',
                                                'place': 'สถานที่ปฏิบัติงาน',
                                                'expense': 'ประเภทค่าใช้จ่าย',
                                              }.entries)
                                                Column(
                                                  children: [
                                                    CheckboxListTile(
                                                      value: selectedCharts
                                                          .contains(entry.key),
                                                      onChanged: (checked) =>
                                                          setState(() {
                                                            if (checked ==
                                                                true) {
                                                              selectedCharts
                                                                  .add(
                                                                    entry.key,
                                                                  );
                                                            } else {
                                                              selectedCharts
                                                                  .remove(
                                                                    entry.key,
                                                                  );
                                                            }
                                                          }),
                                                      title: Text(entry.value),
                                                      controlAffinity:
                                                          ListTileControlAffinity
                                                              .leading,
                                                      contentPadding:
                                                          EdgeInsets.zero,
                                                      dense: true,
                                                    ),
                                                    if (entry.key != 'expense')
                                                      Divider(
                                                        height: 1,
                                                        color: Theme.of(
                                                          context,
                                                        ).dividerColor,
                                                      ),
                                                  ],
                                                ),
                                            ],
                                          ),
                                        );
                                        if (constraints.maxWidth < 700)
                                          return Column(
                                            children: [
                                              options,
                                              const SizedBox(height: 16),
                                              charts,
                                            ],
                                          );
                                        return Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            options,
                                            const SizedBox(width: 16),
                                            Expanded(child: charts),
                                          ],
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'รายการที่ผ่านมา (${items.length} รายการ)',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const Divider(thickness: .6),
                          if (items.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: Text('ไม่พบประวัติในช่วงวันที่เลือก'),
                            ),
                          for (final item in items) ...[
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                '${item['number']} · วันที่ขอ ${date(DateTime.parse('${item['date']}'))}',
                              ),
                              subtitle: Text(
                                '${item['origin']} → ${item['destination']}\nวัตถุประสงค์: ${item['purpose']}\nสถานะ: ${_status('${item['status']}')} · รวม ${money((item['total'] as num?) ?? 0)} บาท',
                              ),
                              isThreeLine: true,
                              trailing: TextButton(
                                onPressed: () =>
                                    widget.openDetail(context, item),
                                child: const Text('ดูรายละเอียดทั้งหมด'),
                              ),
                            ),
                            const Divider(height: 1, thickness: .6),
                          ],
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1, thickness: .6),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('ปิด'),
              ),
            ),
          ),
        ],
      ),
    ),
  );
  String _status(String value) => switch (value) {
    'DRAFT' => 'ฉบับร่าง',
    'PENDING' => 'รออนุมัติ',
    'APPROVED' => 'อนุมัติแล้ว',
    'REJECTED' => 'ไม่อนุมัติ',
    'RETURNED' => 'ตีกลับ',
    'HOLD' => 'พักเอกสาร',
    'CANCELLED' => 'ยกเลิก',
    _ => value,
  };
}
