import 'package:flutter/material.dart';
import '../../core/api/api_client.dart';
import '../../core/company_setup/company_date_formatter.dart';
import '../../core/company_setup/company_setup_controller.dart';

class TravelApprovalTimelineDialog extends StatefulWidget {
  const TravelApprovalTimelineDialog({
    super.key,
    required this.api,
    required this.id,
  });
  final ApiClient api;
  final int id;
  @override
  State<TravelApprovalTimelineDialog> createState() =>
      _TravelApprovalTimelineDialogState();
}

class _TravelApprovalTimelineDialogState
    extends State<TravelApprovalTimelineDialog> {
  late Future<dynamic> data;
  @override
  void initState() {
    super.initState();
    data = _load();
  }

  Future<dynamic> _load() => widget.api.get(
    '/api/company/travel-claims/${widget.id}/approval-timeline',
  );
  String date(dynamic value) {
    final d = DateTime.tryParse('$value');
    if (d == null) return '–';
    final local = d.isUtc ? d.toLocal() : d;
    return '${CompanyDateFormatter.formatDateByYearFormat(local, companySetupController.current?.yearFormat ?? 'AD')} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  String status(dynamic value) => switch (value) {
    'DRAFT' => 'ฉบับร่าง',
    'PENDING' => 'รออนุมัติ',
    'APPROVED' => 'อนุมัติแล้ว',
    'REJECTED' => 'ไม่อนุมัติ',
    'RETURNED' => 'ตีกลับ',
    'CANCELLED' => 'ยกเลิก',
    'HOLD' => 'พักเอกสาร',
    _ => '–',
  };
  String event(dynamic value) => switch (value) {
    'SUBMITTED' => 'ส่งขออนุมัติ',
    'APPROVED' => 'อนุมัติ',
    'REJECTED' => 'ไม่อนุมัติ',
    'RETURN' => 'ตีกลับ',
    'CANCEL' => 'ยกเลิกเอกสาร',
    'HOLD' => 'พักเอกสาร',
    'RESUME' => 'ปลดพักเอกสาร',
    'WITHDRAWN' => 'ย้อนกลับเป็นฉบับร่าง',
    _ => 'ดำเนินการ',
  };

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 740, maxHeight: 850),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
              child: Row(
                children: [
                  Icon(Icons.account_tree_outlined, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'สายการอนุมัติ',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'ปิด',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: .6),
            Flexible(
              child: FutureBuilder<dynamic>(
                future: data,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.hasError || snapshot.data is! Map) {
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'โหลดสายการอนุมัติไม่สำเร็จ กรุณาตรวจสอบสิทธิ์และลองอีกครั้ง',
                          ),
                          TextButton(
                            onPressed: () => setState(() => data = _load()),
                            child: const Text('ลองอีกครั้ง'),
                          ),
                        ],
                      ),
                    );
                  }
                  final d = Map<String, dynamic>.from(snapshot.data as Map);
                  final steps = (d['steps'] as List? ?? [])
                      .whereType<Map>()
                      .toList();
                  final history = (d['history'] as List? ?? [])
                      .whereType<Map>()
                      .toList();
                  final futureSegments = (d['futureSegments'] as List? ?? [])
                      .whereType<Map>()
                      .toList();
                  final current = steps
                      .where((s) => s['decision'] == null)
                      .firstOrNull;
                  return SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          spacing: 28,
                          runSpacing: 10,
                          children: [
                            _meta('เลขที่เอกสาร', '${d['number'] ?? '–'}'),
                            _meta(
                              'รูปแบบการอนุมัติ',
                              '${d['patternName'] ?? 'ยังไม่กำหนด'}',
                            ),
                            _meta('สถานะเอกสาร', status(d['status'])),
                          ],
                        ),
                        const SizedBox(height: 20),
                        LayoutBuilder(builder: (context, constraints) {
                          final historyColumn = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(
                            'ประวัติการดำเนินการ',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          for (final h in history)
                            _step(
                              event(h['code']),
                              '${h['actor'] ?? '–'}${h['reason'] == null || '${h['reason']}'.trim().isEmpty ? '' : ' · ${h['reason']}'}',
                              date(h['at']),
                              Icons.history,
                            ),
                            ],
                          );
                          final approvalColumn = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                        Text(
                          'ลำดับผู้อนุมัติ',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${d['source'] ?? ''}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (d['notice'] != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text('${d['notice']}'),
                          ),
                        const SizedBox(height: 12),
                        _step(
                          'ผู้จัดทำ',
                          '${d['ownerName'] ?? '–'}',
                          date(d['createdAt']),
                          Icons.person_outline,
                        ),
                        for (final s in steps)
                          _step(
                            'ลำดับ ${s['step']} · ${s['name']}',
                            s['condition'] != null
                                ? '${s['condition']}'
                                : s['decision'] == 'APPROVED'
                                ? 'อนุมัติแล้ว'
                                : s['decision'] == 'REJECTED'
                                ? 'ไม่อนุมัติ'
                                : d['status'] == 'PENDING' &&
                                      identical(s, current)
                                ? 'รออนุมัติ'
                                : d['status'] == 'DRAFT' ||
                                      d['status'] == 'RETURNED'
                                ? 'ยังไม่ส่ง'
                                : 'รอดำเนินการ',
                            s['at'] == null ? '' : date(s['at']),
                            Icons.account_circle_outlined,
                          ),
                        for (final s in futureSegments)
                          _step(
                            'ลำดับ ${s['step']} · ${s['name']}',
                            '${s['condition'] ?? 'รอดำเนินการ'}',
                            '',
                            Icons.schedule_outlined,
                          ),
                        if (steps.isEmpty && futureSegments.isEmpty && d['notice'] == null)
                          const Text('ยังไม่มีลำดับผู้อนุมัติ'),
                            ],
                          );
                          if (constraints.maxWidth < 500) {
                            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              historyColumn,
                              const SizedBox(height: 20),
                              approvalColumn,
                            ]);
                          }
                          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(child: historyColumn),
                            const SizedBox(width: 24),
                            Expanded(child: approvalColumn),
                          ]);
                        }),
                      ],
                    ),
                  );
                },
              ),
            ),
            const Divider(height: 1, thickness: .6),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('ปิด'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _meta(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: Theme.of(context).textTheme.bodySmall),
      Text(value),
    ],
  );
  Widget _step(String title, String detail, String at, IconData icon) =>
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 24,
              child: Column(
                children: [
                  Icon(
                    icon,
                    color: Theme.of(context).colorScheme.primary,
                    size: 20,
                  ),
                  Expanded(
                    child: Container(
                      width: 1,
                      color: Theme.of(context).dividerColor,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(detail),
                    if (at.isNotEmpty)
                      Text(at, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
}
