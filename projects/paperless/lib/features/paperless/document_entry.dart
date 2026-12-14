import 'package:flutter/material.dart';
import 'paperless_feature_host.dart';
import 'layout_editor.dart';

class PaperlessEntryPage extends StatefulWidget {
  const PaperlessEntryPage({super.key});
  @override
  State<PaperlessEntryPage> createState() => _EntryState();
}

class _EntryState extends State<PaperlessEntryPage> {
  late final api = createPaperlessApiClient();
  late Future<dynamic> forms = api.get(
    '/api/company/paperless/documents/forms',
  );
  Map<String, dynamic>? selected;
  final answers = <String, dynamic>{};
  int? documentId;
  bool busy = false;
  String message = '';
  @override
  void dispose() {
    disposePaperlessApiClient(api);
    super.dispose();
  }

  Future<void> save(bool submit) async {
    setState(() => busy = true);
    try {
      if (documentId == null) {
        final result = await api.post(
          '/api/company/paperless/documents',
          body: {
            'formId': selected!['formId'],
            'versionNo': selected!['versionNo'],
            'answers': answers,
          },
        );
        documentId = result['documentId'] as int;
      } else {
        await api.put(
          '/api/company/paperless/documents/$documentId',
          body: {
            'formId': selected!['formId'],
            'versionNo': selected!['versionNo'],
            'answers': answers,
          },
        );
      }
      if (submit)
        await api.post(
          '/api/company/paperless/documents/$documentId/submit',
          body: {},
        );
      if (mounted)
        setState(() {
          message = submit
              ? 'ส่งเอกสารเลขที่ $documentId แล้ว'
              : 'บันทึกร่างเลขที่ $documentId แล้ว';
          if (submit) {
            selected = null;
            documentId = null;
            answers.clear();
          }
        });
    } catch (e) {
      if (mounted) setState(() => message = 'ทำรายการไม่สำเร็จ · $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      if (message.isNotEmpty) Text(message),
      if (selected == null)
        FutureBuilder<dynamic>(
          future: forms,
          builder: (_, snapshot) {
            if (snapshot.hasError)
              return TextButton(
                onPressed: () => setState(
                  () =>
                      forms = api.get('/api/company/paperless/documents/forms'),
                ),
                child: const Text('โหลดแบบฟอร์มอีกครั้ง'),
              );
            if (!snapshot.hasData) return const LinearProgressIndicator();
            final items = snapshot.data as List;
            if (items.isEmpty) return const Text('ยังไม่มีแบบฟอร์มที่เผยแพร่');
            return Column(
              children: [
                for (final f in items)
                  Card(
                    child: ListTile(
                      title: Text(f['title']),
                      onTap: () => setState(() {
                        selected = Map<String, dynamic>.from(f);
                        answers.clear();
                        documentId = null;
                        message = '';
                      }),
                    ),
                  ),
              ],
            );
          },
        )
      else ...[
        Text(selected!['title'], style: Theme.of(context).textTheme.titleLarge),
        AbsorbPointer(
          absorbing: busy,
          child: LayoutEditor(
            layout: selected!['layout'],
            preview: true,
            answers: answers,
            changed: () {},
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: busy ? null : () => setState(() => selected = null),
              child: const Text('กลับ'),
            ),
            OutlinedButton(
              onPressed: busy ? null : () => save(false),
              child: const Text('บันทึกร่าง'),
            ),
            FilledButton(
              onPressed: busy ? null : () => save(true),
              child: const Text('ส่งเอกสาร'),
            ),
          ],
        ),
      ],
    ],
  );
}
