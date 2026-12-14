import 'package:flutter/material.dart';
import 'paperless_feature_host.dart';

class PaperlessDocumentRegister extends StatefulWidget {
  const PaperlessDocumentRegister({super.key});
  @override
  State<PaperlessDocumentRegister> createState() => _RegisterState();
}

class _RegisterState extends State<PaperlessDocumentRegister> {
  late final api = createPaperlessApiClient();
  late Future<dynamic> rows = api.get('/api/company/paperless/documents');

  void showHistory(int id) {
    final history = api.get('/api/company/paperless/documents/$id/history');
    showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('ประวัติอนุมัติ · เอกสาร $id'),
        content: FutureBuilder<dynamic>(
          future: history,
          builder: (_, result) {
            if (result.hasError) return const Text('โหลดประวัติไม่สำเร็จ');
            if (!result.hasData) return const LinearProgressIndicator();
            final rounds = result.data['history'] as List;
            if (rounds.isEmpty) return const Text('ยังไม่มีรอบส่งอนุมัติ');
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final round in rounds) ...[
                    Text("รอบที่ ${round['round']} · ${round['patternCode']}"),
                    for (final stage in round['stages'])
                      Text(
                        "ขั้นที่ ${stage['Number']} · ${(stage['Positions'] as List).map((p) => p['Code']).join(', ')}",
                      ),
                  ],
                ],
              ),
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('ปิด'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    disposePaperlessApiClient(api);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: rows,
    builder: (_, result) {
      if (result.hasError) {
        return Center(
          child: TextButton(
            onPressed: () => setState(() {
              rows = api.get('/api/company/paperless/documents');
            }),
            child: const Text('โหลดทะเบียนอีกครั้ง'),
          ),
        );
      }
      if (!result.hasData)
        return const Center(child: CircularProgressIndicator());
      final items = result.data as List;
      if (items.isEmpty)
        return const Center(child: Text('ยังไม่มีรายการที่แสดงได้'));
      const states = {
        'PENDING': 'รออนุมัติ',
        'SUBMITTED': 'ส่งแล้ว',
        'DRAFT': 'ร่าง',
      };
      return ListView.builder(
        itemCount: items.length,
        itemBuilder: (_, index) {
          final item = items[index];
          return Card(
            child: ListTile(
              onTap: () => showHistory(item['documentId'] as int),
              title: Text(item['title'] as String),
              subtitle: Text("เลขที่เอกสาร ${item['documentId']}"),
              trailing: Text(
                states[item['status']] ?? item['status'].toString(),
              ),
            ),
          );
        },
      );
    },
  );
}
