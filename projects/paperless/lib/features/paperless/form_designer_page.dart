import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'form_layout.dart';
import 'layout_editor.dart';
import 'choice_source.dart';

class FormDesignerPage extends StatefulWidget {
  const FormDesignerPage({
    super.key,
    required this.api,
    required this.disposeApi,
    required this.caption,
  });
  final JsonApiClient Function()? api;
  final void Function(JsonApiClient)? disposeApi;
  final String caption;
  @override
  State<FormDesignerPage> createState() => _FormDesignerPageState();
}

class _FormDesignerPageState extends State<FormDesignerPage> {
  static const path = '/api/company/paperless/forms';
  late final api = widget.api?.call();
  final title = TextEditingController();
  List<dynamic> forms = [];
  bool busy = false,
      create = false,
      edit = false,
      delete = false,
      preview = false,
      mobile = false,
      dirty = false;
  OverlayEntry? alert;
  Timer? alertTimer;
  int alertSeconds = 30;
  int? id, ownerDepartmentId;
  List<dynamic> departments = [];
  bool cardView = false;
  int changeNo = 0, versionNo = 0;
  FormNode? layout, doc;
  @override
  void initState() {
    super.initState();
    if (api != null) {
      loadAlertDuration();
      loadList();
    }
  }

  @override
  void dispose() {
    closeAlert();
    title.dispose();
    if (api != null) widget.disposeApi?.call(api!);
    super.dispose();
  }

  Future<void> run(Future<void> Function() job) async {
    if (busy) return;
    setState(() {
      busy = true;
    });
    try {
      await job();
    } catch (e) {
      if (mounted) notice(e.toString(), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Map<String, List<String>> sourceColumns = {};
  List<ChoiceDataset> allowed = [];
  static const msUnit = '002';
  Future<List<FormNode>> loadChoices(ChoiceDataset dataset) async {
    if (!allowed.contains(dataset))
      throw StateError('ชุดข้อมูลนี้ถูกปิดใช้งาน');
    final List rows = switch (dataset) {
      ChoiceDataset.items => await api!.get('/api/company/items'),
      ChoiceDataset.units => await api!.get(
        '/api/company/items/master-options',
        query: {'groupCode': msUnit},
      ),
      ChoiceDataset.departments => departments,
    };
    final keys = {dataset.primary, ...?sourceColumns[dataset.name]};
    return [
      for (final row in rows.cast<FormNode>())
        {for (final key in keys) key: row[key]},
    ];
  }

  Future<void> loadList() => run(() async {
    final data = await api!.get(path);
    if (!mounted) return;
    allowed = ChoiceDataset.values
        .where((d) => (data['enabledSources'] as List? ?? []).contains(d.name))
        .toList();
    sourceColumns = {
      for (final d in allowed)
        d.name: List<String>.from(
          data['sourceColumns']?[d.name] ?? d.columns.keys,
        ),
    };
    forms = data['forms'];
    departments = data['departments'] ?? [];
    create = data['create'] == true;
    edit = data['edit'] == true;
    delete = data['delete'] == true;
    layout = null;
  });
  void openForm(FormNode? data) {
    id = data?['id'];
    ownerDepartmentId = data?['ownerDepartmentId'];
    changeNo = data?['changeNo'] ?? 0;
    versionNo = data?['versionNo'] ?? 0;
    title.text = data?['title'] ?? 'ฟอร์มใหม่';
    layout = data == null ? emptyLayout() : jsonDecode(data['layoutJson']);
    doc = data?['documentId'] == null
        ? null
        : {
            'id': data!['documentId'],
            'documentNo': data['documentNo'],
            'revisionNo': data['revisionNo'],
          };
    preview = data != null && !edit;
    mobile = false;
    dirty = data == null;
  }

  Future<bool> confirm(String message, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(message),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> loadAlertDuration() async {
    try {
      final settings = await api!.get('/api/system/company-setup/runtime');
      if (settings is Map && settings['timeAlert'] is num) {
        alertSeconds = (settings['timeAlert'] as num).toInt().clamp(1, 3600);
      }
    } catch (_) {
      // Use the Center default when runtime settings are unavailable.
    }
  }

  void closeAlert() {
    alertTimer?.cancel();
    alert?.remove();
    alert = null;
  }

  void notice(String message, {bool error = false}) {
    if (!mounted) return;
    closeAlert();
    final colors = Theme.of(context).colorScheme;
    alert = OverlayEntry(
      builder: (_) => Positioned(
        top: 16,
        right: 16,
        child: SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: (MediaQuery.sizeOf(context).width - 32)
                  .clamp(1, 620)
                  .toDouble(),
            ),
            child: Semantics(
              liveRegion: true,
              child: Card(
                elevation: 8,
                color: error
                    ? colors.errorContainer
                    : colors.primary.withValues(alpha: .5),
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        error
                            ? Icons.error_outline
                            : Icons.check_circle_outline,
                      ),
                      const SizedBox(width: 8),
                      Flexible(child: Text(message)),
                      IconButton(
                        tooltip: 'ปิด',
                        icon: const Icon(Icons.close),
                        onPressed: closeAlert,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(alert!);
    alertTimer = Timer(Duration(seconds: alertSeconds), closeAlert);
  }

  Future<void> saveDraft() async {
    final body = {
      'title': title.text.trim(),
      'layout': layout,
      'changeNo': changeNo,
      'ownerDepartmentId': ownerDepartmentId,
      'documentId': doc?['id'],
      'documentNo': doc?['documentNo'],
      'revisionNo': doc?['revisionNo'],
    };
    final data = id == null
        ? await api!.post(path, body: body)
        : await api!.put('$path/$id', body: body);
    if (!mounted) return;
    id = data['id'];
    changeNo = data['changeNo'];
    versionNo = data['versionNo'];
    dirty = false;
  }

  String? missingSumSource(FormNode model) {
    for (final row in layoutRows(model)) {
      for (final field in children(row, 'fields')) {
        if (field['type'] == 'sum' &&
            (field['sources'] as List? ?? []).isEmpty) {
          return field['name']?.toString() ?? 'ยอดรวม';
        }
        if (field['type'] == 'tabs') {
          for (final tab in children(field, 'tabs')) {
            final missing = missingSumSource(tab);
            if (missing != null) return missing;
          }
        }
      }
    }
    return null;
  }

  Future<void> selectDocument() async {
    final picked = await showDialog<FormNode>(
      context: context,
      builder: (ctx) => _LibraryDialog(
        api: api!,
        warn: (message) => notice(message, error: true),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        doc = picked.isEmpty ? null : picked;
        dirty = true;
      });
    }
  }

  Future<void> showVersion() async {
    final number = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('รุ่นที่ประกาศ'),
        children: [
          for (var n = versionNo; n >= 1; n--)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, n),
              child: Text('รุ่น $n'),
            ),
        ],
      ),
    );
    if (number == null || !mounted) return;
    await run(() async {
      final snapshot = await api!.get('$path/$id/versions/$number');
      if (!mounted) return;
      final published = DateTime.tryParse(
        snapshot['publishedAt']?.toString() ?? '',
      )?.toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      final publishedText = published == null
          ? '—'
          : '${two(published.day)}/${two(published.month)}/${published.year} ${two(published.hour)}:${two(published.minute)}';
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${snapshot['title']} · รุ่น $number'),
          content: SizedBox(
            width: 780,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ผู้ประกาศ ${snapshot['publishedByName'] ?? snapshot['publishedBy'] ?? '—'}',
                  ),
                  Text('วันที่และเวลาประกาศ $publishedText'),
                  const SizedBox(height: 12),
                  if (snapshot['documentId'] != null)
                    Text(
                      "${snapshot['documentNo']} · ${snapshot['revisionNo']} · ${snapshot['documentTitle']}",
                    ),
                  LayoutEditor(
                    allowed: allowed,
                    sourceColumns: sourceColumns,
                    loadChoices: loadChoices,
                    layout: jsonDecode(snapshot['layoutJson']),
                    changed: () {},
                    preview: true,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ปิด'),
            ),
          ],
        ),
      );
    });
  }

  Future<void> openRow(dynamic row, {bool showPreview = false}) =>
      run(() async {
        final data = await api!.get('$path/${row['id']}');
        if (mounted) {
          openForm(data);
          if (showPreview) preview = true;
        }
      });

  Widget deleteButton(dynamic row) => delete
      ? IconButton(
          tooltip: 'ลบแม่แบบ',
          icon: const Icon(Icons.delete_outline),
          onPressed: busy
              ? null
              : () async {
                  if (await confirm('ลบแม่แบบ “${row['title']}”?', 'ลบ') &&
                      mounted) {
                    await run(() async {
                      await api!.delete(
                        '$path/${row['id']}',
                        query: {'changeNo': '${row['changeNo']}'},
                      );
                      forms = forms.where((f) => f['id'] != row['id']).toList();
                      notice('ลบแม่แบบแล้ว');
                    });
                  }
                },
        )
      : const SizedBox.shrink();

  Widget rowActions(dynamic row) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'ดูตัวอย่าง',
        icon: const Icon(Icons.visibility_outlined),
        onPressed: busy ? null : () => openRow(row, showPreview: true),
      ),
      if (edit)
        IconButton(
          tooltip: edit ? 'แก้ไข' : 'ดูแบบฟอร์ม',
          icon: Icon(edit ? Icons.edit_outlined : Icons.visibility_outlined),
          onPressed: busy ? null : () => openRow(row),
        ),
      if (delete) deleteButton(row),
    ],
  );

  Widget formList() {
    const labels = [
      'ชื่อแบบฟอร์ม',
      'วันที่เวลาแก้ไขล่าสุด',
      'ชื่อผู้แก้ไข',
      'แผนกเจ้าของเอกสาร',
    ];
    List<String> values(dynamic row) {
      final date = DateTime.tryParse(
        row['updatedAt']?.toString() ?? '',
      )?.toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      return [
        row['title'],
        date == null
            ? '—'
            : '${two(date.day)}/${two(date.month)}/${date.year} ${two(date.hour)}:${two(date.minute)}',
        row['updatedByName'] ?? '—',
        row['departmentName'] ?? '—',
      ];
    }

    if (forms.isEmpty)
      return Card(
        child: ListTile(title: Text(busy ? 'กำลังโหลด' : 'ยังไม่มีแม่แบบ')),
      );
    if (cardView)
      return Column(
        children: [
          for (final row in forms)
            Card(
              child: ListTile(
                title: Text(row['title']),
                subtitle: Text(
                  [
                    for (final e in values(row).asMap().entries.skip(1))
                      '${labels[e.key]}  ${e.value}',
                  ].join('\n'),
                ),
                onTap: () => openRow(row),
                trailing: rowActions(row),
              ),
            ),
        ],
      );
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: LayoutBuilder(
          builder: (context, bounds) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: bounds.maxWidth),
              child: DataTable(
                headingRowColor: WidgetStatePropertyAll(
                  Theme.of(context).colorScheme.primary.withValues(alpha: .1),
                ),
                showCheckboxColumn: false,
                columns: [
                  const DataColumn(label: Text('ID')),
                  const DataColumn(label: Text('จัดการ')),
                  for (final label in labels) DataColumn(label: Text(label)),
                ],
                rows: [
                  for (final entry in forms.asMap().entries)
                    DataRow(
                      onSelectChanged: (_) => openRow(entry.value),
                      cells: [
                        DataCell(Text('${entry.key + 1}')),
                        DataCell(rowActions(entry.value)),
                        for (final value in values(entry.value))
                          DataCell(Text(value)),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget templateSettings() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextField(
        controller: title,
        readOnly: preview,
        onChanged: (_) => dirty = true,
        decoration: const InputDecoration(labelText: 'ชื่อแบบฟอร์ม'),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<int>(
        key: ValueKey('department-$id-$ownerDepartmentId'),
        initialValue: ownerDepartmentId,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'แผนกเจ้าของเอกสาร'),
        items: [
          const DropdownMenuItem<int>(value: null, child: Text('ไม่ระบุ')),
          for (final d in departments)
            if (d['active'] == true || d['id'] == ownerDepartmentId)
              DropdownMenuItem<int>(value: d['id'], child: Text(d['name'])),
        ],
        onChanged: preview
            ? null
            : (v) => setState(() {
                ownerDepartmentId = v;
                dirty = true;
              }),
      ),
      const SizedBox(height: 12),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(
            doc == null
                ? 'เอกสารควบคุม: —'
                : '${doc!['documentNo']} · รุ่น ${doc!['revisionNo']}',
          ),
          if (!preview) act('เลือกเอกสารควบคุม', selectDocument),
          if (preview)
            FilterChip(
              label: const Text('มุมมองมือถือ'),
              selected: mobile,
              onSelected: (v) => setState(() => mobile = v),
            ),
        ],
      ),
    ],
  );

  Widget act(String label, VoidCallback fn) =>
      OutlinedButton(onPressed: busy ? null : fn, child: Text(label));
  @override
  Widget build(BuildContext context) {
    if (api == null) {
      return const Center(
        child: Text('รอการเชื่อมต่อ API ของผู้ใช้จาก Center'),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: LayoutBuilder(
              builder: (context, constraints) => Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Icon(Icons.dynamic_form_outlined),
                      Text(
                        widget.caption,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      if (layout == null)
                        IconButton(
                          tooltip: cardView ? 'แสดงตาราง' : 'แสดงการ์ด',
                          icon: Icon(
                            cardView
                                ? Icons.table_rows_outlined
                                : Icons.grid_view,
                          ),
                          onPressed: () => setState(() => cardView = !cardView),
                        ),
                      if (layout == null && create)
                        act(
                          '+ ฟอร์มใหม่',
                          () => setState(() => openForm(null)),
                        ),
                      if (layout != null && versionNo > 0)
                        act('รุ่นที่ประกาศ ($versionNo)', showVersion),
                      if (layout != null && (id == null ? create : edit)) ...[
                        act(
                          preview ? 'ออกแบบฟอร์ม' : 'ดูตัวอย่าง',
                          () => setState(() => preview = !preview),
                        ),
                        act(
                          'บันทึกร่าง',
                          () => run(() async {
                            await saveDraft();
                            notice('บันทึกร่างแล้ว');
                          }),
                        ),
                        if (edit)
                          act('ประกาศรุ่นใหม่', () async {
                            final missing = missingSumSource(layout!);
                            if (missing != null) {
                              if (dirty || id == null) {
                                await run(() async {
                                  await saveDraft();
                                });
                                if (dirty || id == null || !mounted) return;
                              }
                              setState(() => preview = false);
                              notice(
                                'บันทึกร่างแล้ว กรุณาเลือกช่องตัวเลขสำหรับ ' +
                                    missing +
                                    ' ก่อนประกาศ',
                                error: true,
                              );
                              return;
                            }
                            if (!await confirm(
                                  'ประกาศแม่แบบรุ่น ${versionNo + 1}?',
                                  'ประกาศ',
                                ) ||
                                !mounted) {
                              return;
                            }
                            await run(() async {
                              if (dirty || id == null) await saveDraft();
                              if (!mounted) return;
                              final data = await api!.post(
                                '$path/$id/versions?changeNo=$changeNo',
                              );
                              versionNo = data['versionNo'];
                              changeNo = data['changeNo'];
                              notice('ประกาศรุ่น $versionNo แล้ว');
                            });
                          }),
                      ],
                      if (layout != null)
                        act('กลับรายการ', () async {
                          if (!dirty ||
                              await confirm(
                                'ออกจากร่างที่ยังไม่ได้บันทึก?',
                                'กลับรายการ',
                              )) {
                            if (mounted) await loadList();
                          }
                        }),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (busy) const LinearProgressIndicator(),
        if (layout == null)
          formList()
        else
          AbsorbPointer(
            absorbing: busy,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (preview) ...[
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: templateSettings(),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: preview && mobile ? 390 : double.infinity,
                    ),
                    child: LayoutEditor(
                      allowed: allowed,
                      sourceColumns: sourceColumns,
                      loadChoices: loadChoices,
                      key: ValueKey('$id-$preview'),
                      layout: layout!,
                      preview: preview,
                      settings: preview ? null : templateSettings(),
                      changed: () => dirty = true,
                      warn: (message) => notice(message, error: true),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _LibraryDialog extends StatefulWidget {
  const _LibraryDialog({required this.api, required this.warn});
  final JsonApiClient api;
  final ValueChanged<String> warn;
  @override
  State<_LibraryDialog> createState() => _LibraryDialogState();
}

class _LibraryDialogState extends State<_LibraryDialog> {
  final search = TextEditingController();
  List<dynamic> rows = [];

  bool busy = false;
  @override
  void initState() {
    super.initState();
    fetch();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> fetch() async {
    if (busy) return;
    setState(() {
      busy = true;
    });
    try {
      final data = await widget.api.get(
        '/api/company/document-control/library',
        query: {'search': search.text.trim()},
      );
      if (mounted) setState(() => rows = data as List);
    } catch (e) {
      if (mounted) widget.warn(e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('เลือกเอกสารควบคุม'),
    content: SizedBox(
      width: 520,
      height: 350,
      child: Column(
        children: [
          TextField(
            controller: search,
            onSubmitted: (_) => fetch(),
            decoration: InputDecoration(
              labelText: 'ค้นหาเอกสาร',
              suffixIcon: IconButton(
                onPressed: fetch,
                icon: const Icon(Icons.search),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (busy) const LinearProgressIndicator(),

          Expanded(
            child: ListView(
              children: [
                for (final d in rows)
                  ListTile(
                    title: Text(d['title']),
                    subtitle: Text("${d['documentNo']} · ${d['revisionNo']}"),
                    onTap: () => Navigator.pop(context, d),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, <String, dynamic>{}),
        child: const Text('ล้างค่า'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('ปิด'),
      ),
    ],
  );
}
