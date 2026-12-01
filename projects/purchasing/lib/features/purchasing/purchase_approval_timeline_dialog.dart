import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart'
    show DelegatedActionLog;
import 'package:flutter/material.dart';

class PurchaseApprovalTimelineDialog extends StatelessWidget {
  const PurchaseApprovalTimelineDialog({
    super.key,
    required this.row,
    required this.data,
    this.confirmSubmission = false,
    this.embedded = false,
  });
  final Map<String, dynamic> row;
  final Map<String, dynamic> data;
  final bool confirmSubmission;
  final bool embedded;

  String label(dynamic value) => switch (value) {
    'EDIT' => 'แก้ไขเอกสาร',
    'DELETE' => 'ลบเอกสาร',
    'ADD_FILE' => 'เพิ่มไฟล์แนบ',
    'REMOVE_FILE' => 'ลบไฟล์แนบ',
    'DRAFT' => 'แบบร่าง',
    'SUBMITTED' => 'รออนุมัติ',
    'APPROVED' => 'อนุมัติแล้ว',
    'REJECTED' => 'ไม่อนุมัติ',
    'RETURN' || 'RETURNED' => 'ตีกลับ',
    'HOLD' => 'พักเอกสาร',
    'RESUME' => 'ปลดพักเอกสาร',
    'REOPEN' => 'เปิดแก้ไข',
    'WITHDRAW' => 'ย้อนกลับเป็นแบบร่าง',
    'CANCEL' || 'CANCELLED' => 'ยกเลิก',
    'SKIPPED' => 'ข้าม',
    _ => 'รอดำเนินการ',
  };

  String date(dynamic value) {
    final d = DateTime.tryParse('${value ?? ''}');
    if (d == null) return '';
    final local = d.isUtc ? d.toLocal() : d;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} ${two(local.hour)}:${two(local.minute)}';
  }

  Widget step(
    BuildContext context,
    String title,
    String detail,
    String when,
    IconData icon, {
    bool last = false,
    Widget? log,
    String? note,
  }) {
    final color = Theme.of(context).colorScheme.primary;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 30,
            child: Column(
              children: [
                Icon(icon, size: 20, color: color),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 1,
                      color: Theme.of(context).dividerColor,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      if (log != null) log,
                    ],
                  ),
                  if (detail.isNotEmpty) Text(detail),
                  if (when.isNotEmpty) Text(when),
                  if (note != null && note.trim().isNotEmpty)
                    Text('หมายเหตุ: $note'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final steps = (data['steps'] as List? ?? []).whereType<Map>().toList();
    final future = (data['futureSegments'] as List? ?? [])
        .whereType<Map>()
        .toList();
    final history = (data['history'] as List? ?? []).whereType<Map>().toList();
    final previous = (data['previousRoutes'] as List? ?? [])
        .whereType<Map>()
        .toList();
    final primary = Theme.of(context).colorScheme.primary;
    final firstPending = steps.indexWhere((s) => s['decision'] == null);
    Widget meta(String name, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(name, style: Theme.of(context).textTheme.bodySmall),
        Text(value),
      ],
    );
    final historyColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'ประวัติการดำเนินการ',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (history.isEmpty) const Text('ยังไม่มีประวัติการดำเนินการ'),
        if (data['statusCode'] == 'SUBMITTED' && firstPending >= 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'รอ ${steps.where((s) => s['step'] == steps[firstPending]['step'] && s['decision'] == null).map((s) => s['name'] ?? '-').join(', ')} อนุมัติ',
            ),
          ),
        for (var i = 0; i < history.length; i++)
          step(
            context,
            history[i]['eventCode'] == 'SUBMITTED'
                ? 'ส่งขออนุมัติ'
                : label(history[i]['eventCode']),
            '${history[i]['actorName'] ?? ''}',
            date(history[i]['at']),
            Icons.history,
            last: i == history.length - 1,
            note: history[i]['reason']?.toString(),
            log: history[i]['onBehalfOf'] == null
                ? null
                : DelegatedActionLog(
                    event: history[i],
                    action: label(history[i]['eventCode']),
                    time: date(history[i]['at']),
                  ),
          ),
      ],
    );
    final approvalColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('ลำดับผู้อนุมัติ', style: Theme.of(context).textTheme.titleMedium),
        Text(
          data['isPreview'] == true
              ? 'ตัวอย่างตามการตั้งค่าปัจจุบัน'
              : 'บันทึกเมื่อส่งอนุมัติ',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (data['previewNotice'] != null) Text('${data['previewNotice']}'),
        const SizedBox(height: 12),
        step(
          context,
          'ผู้จัดทำ',
          '${row['requesterName'] ?? '-'}',
          '',
          Icons.person_outline,
          last: steps.isEmpty && future.isEmpty,
        ),
        for (var i = 0; i < steps.length; i++)
          step(
            context,
            'ลำดับ ${steps[i]['step'] ?? '-'} · ${steps[i]['name'] ?? '-'}',
            steps[i]['decision'] == null
                ? (data['statusCode'] == 'SUBMITTED' && i == firstPending
                      ? 'รออนุมัติ'
                      : 'รอดำเนินการ')
                : label(steps[i]['decision']),
            date(steps[i]['at']),
            Icons.account_circle_outlined,
            last: i == steps.length - 1 && future.isEmpty,
          ),
        for (var i = 0; i < future.length; i++)
          step(
            context,
            'ขั้นถัดไป ${future[i]['segment'] ?? '-'}',
            (future[i]['labels'] as List? ?? []).join(', '),
            '',
            Icons.account_circle_outlined,
            last: i == future.length - 1,
          ),
        if (steps.isEmpty && future.isEmpty && data['previewNotice'] == null)
          const Text('ไม่มีข้อมูลสายอนุมัติ'),
        if (previous.isNotEmpty) ...[
          const Text(
            'สายอนุมัติรอบก่อน',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          for (var i = 0; i < previous.length; i++)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('รอบที่ ${i + 1}'),
              subtitle: Text(date(previous[i]['archivedAt'])),
              children: [
                for (final s
                    in (previous[i]['steps'] as List? ?? []).whereType<Map>())
                  ListTile(
                    title: Text(
                      'ลำดับ ${s['step'] ?? '-'} · ${s['name'] ?? '-'}',
                    ),
                    subtitle: Text(label(s['decision'])),
                  ),
                for (final f
                    in (previous[i]['futureSegments'] as List? ?? [])
                        .whereType<Map>())
                  ListTile(
                    title: Text('ขั้นถัดไป ${f['segment'] ?? '-'}'),
                    subtitle: Text((f['labels'] as List? ?? []).join(', ')),
                  ),
              ],
            ),
        ],
      ],
    );
    final columns = LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 500
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                historyColumn,
                const SizedBox(height: 20),
                approvalColumn,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: historyColumn),
                const SizedBox(width: 24),
                Expanded(child: approvalColumn),
              ],
            ),
    );
    if (embedded) return columns;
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
                  Icon(Icons.account_tree_outlined, color: primary),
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
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 28,
                      runSpacing: 10,
                      children: [
                        meta('เลขที่เอกสาร', '${row['requestNo'] ?? '-'}'),
                        meta(
                          'รูปแบบการอนุมัติ',
                          '${data['patternName'] ?? 'ยังไม่กำหนด'}',
                        ),
                        meta('สถานะเอกสาร', label(data['statusCode'])),
                      ],
                    ),
                    const SizedBox(height: 20),
                    columns,
                  ],
                ),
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
                    child: Text(confirmSubmission ? 'ยกเลิก' : 'ปิด'),
                  ),
                  if (confirmSubmission) ...[
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: () => Navigator.pop(context, true),
                      icon: const Icon(Icons.send_outlined),
                      label: const Text('ส่งอนุมัติ'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
