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
  Future<void> pick(bool start) async {
    final selected = await showDatePicker(
      context: context,
      initialDate: start ? from : to,
      firstDate: DateTime(2000),
      lastDate: DateTime(9998, 12, 31),
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (start) {
        from = selected;
        if (from.isAfter(to)) to = from;
      } else {
        to = selected;
        if (to.isBefore(from)) from = to;
      }
      data = load();
    });
  }

  Widget chart(
    String title,
    List<Map<String, dynamic>> items,
    String Function(Map<String, dynamic>) group, {
    bool chronological = false,
  }) {
    final totals = <String, double>{};
    for (final item in items) {
      final label = group(item).trim();
      final key = label.isEmpty ? 'ไม่ระบุ' : label;
      totals[key] =
          (totals[key] ?? 0) + ((item['total'] as num?)?.toDouble() ?? 0);
    }
    final values = totals.entries.toList();
    if (chronological) {
      values.sort((a, b) => a.key.compareTo(b.key));
    } else {
      values.sort((a, b) => b.value.compareTo(a.value));
    }
    final shown = values;
    final max = shown.fold<double>(0, (a, b) => b.value > a ? b.value : a);
    final color = Theme.of(context).colorScheme.primary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            if (shown.isEmpty)
              const Text('ไม่มีข้อมูลในช่วงวันที่เลือก')
            else ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: shown.length * 38.0 < 240 ? 240 : shown.length * 38.0,
                  height: 130,
                  child: BarChart(
                    BarChartData(
                      minY: 0,
                      maxY: max > 0 ? max * 1.2 : 1,
                      titlesData: const FlTitlesData(show: false),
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
              for (final item in shown)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(child: Text(item.key)),
                      Text('${money(item.value)} บาท'),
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
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('วันที่ขอเบิก'),
                      OutlinedButton.icon(
                        onPressed: () => pick(true),
                        icon: const Icon(Icons.calendar_today_outlined),
                        label: Text('เริ่ม ${date(from)}'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => pick(false),
                        icon: const Icon(Icons.calendar_today_outlined),
                        label: Text('สิ้นสุด ${date(to)}'),
                      ),
                    ],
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
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'สรุปยอดตามเอกสารในช่วงที่เลือก · ทุกสถานะ · ไม่รวมเอกสารปัจจุบัน',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final width = constraints.maxWidth < 700
                                  ? constraints.maxWidth
                                  : (constraints.maxWidth - 24) / 3;
                              return Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                children: [
                                  SizedBox(
                                    width: width,
                                    child: chart(
                                      'ประจำเดือน',
                                      items,
                                      (r) => '${r['date']}'.substring(0, 7),
                                      chronological: true,
                                    ),
                                  ),
                                  SizedBox(
                                    width: width,
                                    child: chart(
                                      'ตามวัตถุประสงค์',
                                      items,
                                      (r) => '${r['purpose'] ?? ''}',
                                    ),
                                  ),
                                  SizedBox(
                                    width: width,
                                    child: chart(
                                      'สถานที่ปฏิบัติงาน',
                                      items,
                                      (r) => '${r['workPlace'] ?? ''}',
                                    ),
                                  ),
                                ],
                              );
                            },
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
