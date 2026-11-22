import 'package:flutter/material.dart';

class TravelApprovalConfirmationDialog extends StatelessWidget {
  const TravelApprovalConfirmationDialog({super.key, required this.number, required this.recipients});

  final String number;
  final List<Map> recipients;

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
        for (var i = 0; i < recipients.length; i++)
          ListTile(dense: true, contentPadding: EdgeInsets.zero,
            leading: Text('${recipients[i]['step'] ?? i + 1}'), title: Text('${recipients[i]['name']}')),
        const Divider(thickness: .6),
      ],
    ))),
    actions: [
      OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('ยกเลิก')),
      FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('ยืนยันส่งอนุมัติ')),
    ],
  );
}
