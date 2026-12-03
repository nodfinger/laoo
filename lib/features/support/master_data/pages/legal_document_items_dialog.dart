import 'package:flutter/material.dart';
import '../../../../core/api/api_client.dart';

class LegalDocumentItemsDialog extends StatefulWidget {
  const LegalDocumentItemsDialog({
    super.key,
    required this.groupCode,
    required this.groupName,
    required this.canCreate,
    required this.canEdit,
    required this.canDelete,
  });

  final String groupCode;
  final String groupName;
  final bool canCreate;
  final bool canEdit;
  final bool canDelete;

  @override
  State<LegalDocumentItemsDialog> createState() =>
      _LegalDocumentItemsDialogState();
}

class _LegalDocumentItemsDialogState extends State<LegalDocumentItemsDialog> {
  final api = ApiClient();
  List<dynamic> items = [];
  String search = '';
  String? error;
  bool loading = true;
  String get path =>
      '/api/legal-document-items/${Uri.encodeComponent(widget.groupCode)}';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final result = await api.get(path);
      if (mounted) {
        setState(() {
          items = result as List;
          error = null;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          loading = false;
        });
      }
    }
  }

  Future<void> edit([Map? item]) async {
    final name = TextEditingController(text: item?['name']?.toString() ?? '');
    final seq = TextEditingController(
      text: item?['seq']?.toString() ?? '${items.length + 1}',
    );
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        bool saving = false;
        String? message;
        return StatefulBuilder(
          builder: (context, update) => AlertDialog(
            title: Text(item == null ? 'เพิ่มเอกสาร' : 'แก้ไขเอกสาร'),
            content: SizedBox(
              width: 470,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InputDecorator(
                    decoration: const InputDecoration(labelText: 'กลุ่มเอกสาร'),
                    child: Text(widget.groupName),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: name,
                    maxLength: 250,
                    decoration: const InputDecoration(labelText: 'ชื่อเอกสาร'),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: seq,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'ลำดับแสดง'),
                  ),
                  if (message != null)
                    Text(message!, style: const TextStyle(color: Colors.red)),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('ยกเลิก'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final order = int.tryParse(seq.text);
                        if (name.text.trim().isEmpty ||
                            order == null ||
                            order < 1) {
                          update(
                            () => message = 'กรุณาระบุชื่อและลำดับให้ถูกต้อง',
                          );
                          return;
                        }
                        update(() {
                          saving = true;
                          message = null;
                        });
                        try {
                          final body = {'name': name.text.trim(), 'seq': order};
                          if (item == null) {
                            await api.post(path, body: body);
                          } else {
                            await api.put('$path/${item['id']}', body: body);
                          }
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          await load();
                        } catch (e) {
                          if (dialogContext.mounted) {
                            update(() {
                              message = e.toString();
                              saving = false;
                            });
                          }
                        }
                      },
                child: const Text('บันทึก'),
              ),
            ],
          ),
        );
      },
    );
    name.dispose();
    seq.dispose();
  }

  Future<void> remove(Map item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('ยืนยันการลบ'),
        content: Text('ลบเอกสาร ${item['name']} หรือไม่'),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('ลบ'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await api.delete('$path/${item['id']}');
      await load();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  @override
  void dispose() {
    api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 12, 16, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
      title: Row(
        children: [
          Icon(Icons.grid_on, color: color),
          const SizedBox(width: 12),
          const Expanded(child: Text('รายการเอกสาร')),
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      content: SizedBox(
        width: 700,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Divider(),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    const Text('กลุ่มเอกสาร'),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        widget.groupName,
                        style: TextStyle(color: color),
                      ),
                    ),
                  ],
                ),
                if (widget.canCreate)
                  FilledButton.icon(
                    onPressed: () => edit(),
                    icon: const Icon(Icons.add),
                    label: const Text('เพิ่มเอกสาร'),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              decoration: const InputDecoration(
                labelText: 'ค้นหาชื่อเอกสาร',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) =>
                  setState(() => search = value.trim().toLowerCase()),
            ),
            const SizedBox(height: 12),
            if (loading)
              const CircularProgressIndicator()
            else if (error != null)
              Text(error!, style: const TextStyle(color: Colors.red))
            else
              Flexible(
                child: LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: constraints.maxWidth < 500
                            ? 500
                            : constraints.maxWidth,
                        child: DataTable(
                          dividerThickness: 0.6,
                          horizontalMargin: 12,
                          columnSpacing: 12,
                          headingRowHeight: 40,
                          headingRowColor: WidgetStatePropertyAll(
                            color.withValues(alpha: .12),
                          ),
                          columns: const [
                            DataColumn(
                              label: Text('ลำดับแสดง'),
                              columnWidth: IntrinsicColumnWidth(),
                            ),
                            DataColumn(
                              label: Text('Action'),
                              columnWidth: IntrinsicColumnWidth(),
                            ),
                            DataColumn(
                              label: Text('ชื่อเอกสาร'),
                              columnWidth: FlexColumnWidth(),
                            ),
                          ],
                          rows: items
                              .where(
                                (value) => (value as Map)['name']
                                    .toString()
                                    .toLowerCase()
                                    .contains(search),
                              )
                              .map((value) {
                                final item = value as Map;
                                return DataRow(
                                  cells: [
                                    DataCell(Text('${item['seq']}')),
                                    DataCell(
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (widget.canEdit)
                                            IconButton(
                                              onPressed: () => edit(item),
                                              icon: Icon(
                                                Icons.edit_outlined,
                                                color: color,
                                              ),
                                            ),
                                          if (widget.canDelete)
                                            IconButton(
                                              onPressed: () => remove(item),
                                              icon: const Icon(
                                                Icons.delete_outline,
                                                color: Colors.red,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    DataCell(Text('${item['name']}')),
                                  ],
                                );
                              })
                              .toList(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('ปิด'),
        ),
      ],
    );
  }
}
