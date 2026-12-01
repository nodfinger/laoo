import 'package:flutter/material.dart';
import '../company/ocr/business_card_ocr_ui.dart';

class TravelApprovalConfirmationDialog extends StatelessWidget {
  const TravelApprovalConfirmationDialog({super.key, required this.number, required this.recipients, this.futureSegments = const []});

  final String number;
  final List<Map> recipients;
  final List<Map> futureSegments;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('ส่งอนุมัติ'),
    content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(thickness: .6),
        Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('ต้องการส่งใบเบิก $number เพื่ออนุมัติหรือไม่')),
        const Text('ลำดับผู้อนุมัติ', style: TextStyle(fontWeight: FontWeight.bold)),
        for (var i = 0; i < recipients.length; i++) ...[
          ListTile(dense: true, contentPadding: EdgeInsets.zero,
            leading: Text('${recipients[i]['step'] ?? i + 1}'), title: Text('${recipients[i]['name']}'),
            subtitle: (recipients[i]['positionName']?.toString().trim().isNotEmpty ?? false)
                ? Text('ตำแหน่ง ${recipients[i]['positionName']}')
                : null),
          if (i == recipients.length - 1 ||
              (recipients[i]['step'] ?? i + 1) != (recipients[i + 1]['step'] ?? i + 2)) ...[
            if (recipients[i]['condition'] == 'ANY' &&
                recipients.where((recipient) => recipient['step'] == recipients[i]['step'])
                    .map((recipient) => recipient['position'])
                    .where((position) => position != null)
                    .toSet().length > 1)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: businessCardOcrUi(context).primaryColor.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'อนุมัติจากตำแหน่งใดตำแหน่งหนึ่ง',
                  style: TextStyle(color: businessCardOcrUi(context).primaryColor),
                ),
              ),
            const SizedBox(height: 8),
            const Divider(thickness: .6),
          ],
        ],
        for (final segment in futureSegments) ...[
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Text('${segment['segment']}'),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final label in (segment['labels'] as List? ?? const [])) Text('$label'),
                if (segment['type'] == 'Position')
                  const Text('รายชื่อผู้อนุมัติจะตรวจสอบเมื่อถึงขั้นนี้'),
                if (segment['type'] != 'Level')
                  Text(segment['condition'] == 'ALL' ? 'อนุมัติครบทุกคนหรือทุกตำแหน่ง' : 'อนุมัติคนใดคนหนึ่ง'),
              ],
            ),
          ),
          const SizedBox(height: 8),
          const Divider(thickness: .6),
        ],
      ],
    ))),
    actions: [
      OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('ยกเลิก')),
      FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('ยืนยันส่งอนุมัติ')),
    ],
  );
}
