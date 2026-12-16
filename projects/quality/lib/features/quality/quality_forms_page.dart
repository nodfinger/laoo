import 'package:flutter/material.dart';

import 'quality_feature_host.dart';

class QualityFormsPage extends StatefulWidget {
  const QualityFormsPage({super.key});

  @override
  State<QualityFormsPage> createState() => _QualityFormsPageState();
}

class _QualityFormsPageState extends State<QualityFormsPage> {
  late final api = createQualityApiClient();
  final search = TextEditingController();
  List<Map<String, dynamic>> forms = [];
  bool loading = true;
  bool card = false;
  int page = 0;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() { loading = true; error = null; });
    try {
      final data = await api.get('/api/company/quality/forms') as List;
      if (!mounted) return;
      setState(() {
        forms = data.map((row) => Map<String, dynamic>.from(row as Map)).toList();
        page = 0;
        loading = false;
      });
    } catch (_) {
      if (mounted) setState(() { error = 'โหลดแบบฟอร์มไม่สำเร็จ'; loading = false; });
    }
  }

  String displayDate(dynamic value) {
    final date = value is String ? DateTime.tryParse(value)?.toLocal() : null;
    if (date == null) return '–';
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '${formatQualityDate(date)} $hour:$minute';
  }

  void configure(Map<String, dynamic> form) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (context) => Scaffold(
      appBar: AppBar(title: Text('กำหนด · ${form['title']}')),
      body: const Center(child: Text('รอออกแบบรายละเอียดการกำหนดแบบฟอร์ม')),
    )));
  }

  @override
  void dispose() {
    search.dispose();
    disposeQualityApiClient(api);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final query = search.text.trim().toLowerCase();
    final filtered = forms.where((form) =>
        '${form['title']} ${form['documentNo']}'.toLowerCase().contains(query)).toList();
    final smallScreen = MediaQuery.sizeOf(context).width < 700;
    final showCards = card || smallScreen;
    final pageSize = qualityPageSize(showCards).clamp(1, 10000);
    final pageCount = filtered.isEmpty ? 1 : (filtered.length + pageSize - 1) ~/ pageSize;
    final currentPage = page.clamp(0, pageCount - 1);
    final items = filtered.skip(currentPage * pageSize).take(pageSize).toList();
    final pageStyle = FilledButton.styleFrom(
      minimumSize: const Size(36, 36), maximumSize: const Size(36, 36),
      padding: EdgeInsets.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      backgroundColor: scheme.primary, foregroundColor: scheme.onPrimary,
      disabledBackgroundColor: Colors.grey.shade300,
      disabledForegroundColor: Colors.grey.shade700,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    );
    return buildQualityWorkspaceShell(
      pageTitle: 'การใช้แบบฟอร์ม',
      activeMenu: '88002',
      child: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: LayoutBuilder(builder: (context, constraints) {
          final margin = constraints.maxWidth < 700 ? 10.0 : 24.0;
          return Padding(
            padding: EdgeInsets.all(margin),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Card(margin: EdgeInsets.zero, child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(children: [
                  Icon(Icons.description_outlined, color: scheme.primary),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('การใช้แบบฟอร์ม', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
                  SizedBox.square(dimension: 48, child: IconButton(
                    tooltip: card ? 'แสดงรายการ' : 'แสดงการ์ด',
                    onPressed: () => setState(() { card = !card; page = 0; }),
                    icon: Icon(card ? Icons.view_list : Icons.grid_view),
                    style: IconButton.styleFrom(backgroundColor: scheme.primary.withValues(alpha: .10), foregroundColor: scheme.primary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))),
                  )),
                ]),
              )),
              const SizedBox(height: 8),
              Card(margin: EdgeInsets.zero, child: Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  SizedBox(width: (constraints.maxWidth - margin * 2 - 32).clamp(0.0, 340.0), child: TextField(
                    controller: search,
                    onChanged: (_) => setState(() => page = 0),
                    decoration: const InputDecoration(labelText: 'ค้นหาชื่อหรือเลขที่เอกสาร', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()),
                  )),
                  FilledButton.icon(onPressed: () { FocusScope.of(context).unfocus(); setState(() => page = 0); }, icon: const Icon(Icons.search), label: const Text('ค้นหา')),
                  OutlinedButton(onPressed: () => setState(() { search.clear(); page = 0; }), child: const Text('ล้าง Filter')),
                ]),
              )),
              const SizedBox(height: 8),
              Expanded(child: Card(margin: EdgeInsets.zero, child: Padding(
                padding: const EdgeInsets.all(10),
                child: loading ? const Center(child: CircularProgressIndicator())
                    : error != null ? Center(child: TextButton(onPressed: load, child: Text('$error · ลองใหม่')))
                    : items.isEmpty ? const Center(child: Text('ไม่พบแบบฟอร์ม'))
                    : showCards ? LayoutBuilder(builder: (context, available) {
                        final columns = available.maxWidth < 520 ? 1 : available.maxWidth < 900 ? 2 : 3;
                        final width = (available.maxWidth - (columns - 1) * 8) / columns;
                        return SingleChildScrollView(child: Wrap(spacing: 8, runSpacing: 8, children: [
                          for (final (index, form) in items.indexed) SizedBox(width: width, child: Card.outlined(
                            margin: EdgeInsets.zero,
                            child: Padding(padding: const EdgeInsets.all(14), child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Expanded(child: Text('${currentPage * pageSize + index + 1}. ${form['title']}', style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700))),
                                  IconButton(tooltip: 'กำหนด', onPressed: () => configure(form), icon: Icon(Icons.tune, color: scheme.primary)),
                                ]),
                                const SizedBox(height: 8),
                                Text('เลขที่เอกสาร  ${form['documentNo']}'),
                                Text('Revision  ${form['revision']}'),
                                Text('รุ่น  ${form['version']}'),
                                Text('ผู้แก้ไข  ${form['updatedByName'] ?? '–'}'),
                                Text('วันที่เวลาแก้ไข  ${displayDate(form['updatedAt'])}'),
                              ],
                            )),
                          )),
                        ]));
                      }) : SingleChildScrollView(child: Table(
                        columnWidths: const {0: FixedColumnWidth(54), 1: FixedColumnWidth(85), 2: FlexColumnWidth(2), 3: FlexColumnWidth(1.5), 4: FlexColumnWidth(), 5: FixedColumnWidth(55), 6: FlexColumnWidth(1.5), 7: FlexColumnWidth(1.5)},
                        children: [
                          TableRow(decoration: BoxDecoration(color: scheme.primary.withValues(alpha: .12)), children: [
                            for (final title in ['ID', 'Action', 'ชื่อแบบฟอร์ม', 'เลขที่เอกสาร', 'Revision', 'รุ่น', 'ชื่อผู้แก้ไข', 'วันที่เวลาแก้ไข'])
                              Padding(padding: const EdgeInsets.all(12), child: Text(title, style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700))),
                          ]),
                          for (final (index, form) in items.indexed) TableRow(
                            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: scheme.outlineVariant))),
                            children: [
                              Padding(padding: const EdgeInsets.all(12), child: Text('${currentPage * pageSize + index + 1}', style: const TextStyle(fontSize: 14))),
                              Align(alignment: Alignment.centerLeft, child: IconButton(tooltip: 'กำหนด', onPressed: () => configure(form), icon: Icon(Icons.tune, color: scheme.primary))),
                              for (final value in [form['title'], form['documentNo'], form['revision'], form['version'], form['updatedByName'] ?? '–', displayDate(form['updatedAt'])])
                                Padding(padding: const EdgeInsets.all(12), child: Text('$value', style: const TextStyle(fontSize: 14))),
                            ],
                          ),
                        ],
                      )),
              ))),
              const SizedBox(height: 8),
              Card(margin: EdgeInsets.zero, child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10), child: Wrap(
                  spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    FilledButton(style: pageStyle, onPressed: currentPage > 0 && !loading && error == null ? () => setState(() => page = currentPage - 1) : null, child: const Icon(Icons.chevron_left, size: 22)),
                    IgnorePointer(child: FilledButton(style: pageStyle, onPressed: () {}, child: Text('${currentPage + 1}'))),
                    FilledButton(style: pageStyle, onPressed: currentPage + 1 < pageCount && !loading && error == null ? () => setState(() => page = currentPage + 1) : null, child: const Icon(Icons.chevron_right, size: 22)),
                    Text(filtered.isEmpty ? '0–0 จาก 0' : '${currentPage * pageSize + 1}–${currentPage * pageSize + items.length} จาก ${filtered.length}', style: const TextStyle(fontSize: 12)),
                  ],
                )),
              )),
            ]),
          );
        }),
      ),
    );
  }
}
