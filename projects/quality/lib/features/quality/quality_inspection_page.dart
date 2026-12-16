import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';

import 'quality_feature_host.dart';

class QualityInspectionPage extends StatefulWidget {
  const QualityInspectionPage({super.key});

  @override
  State<QualityInspectionPage> createState() => _QualityInspectionPageState();
}

class _QualityInspectionPageState extends State<QualityInspectionPage> {
  late final JsonApiClient api = createQualityApiClient();
  final search = TextEditingController();
  List<Map<String, dynamic>> forms = [];
  Map<String, dynamic>? settings;
  bool loading = true;
  bool card = false;
  String? error;
  int page = 0;
  static const pageSize = 20;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() { loading = true; error = null; });
    try {
      final data = await Future.wait([
        api.get('/api/company/quality/forms/inspection'),
        api.get('/api/company/touch-settings/current'),
      ]);
      if (!mounted) return;
      setState(() {
        forms = (data[0] as List).map((row) => Map<String, dynamic>.from(row as Map)).toList();
        settings = Map<String, dynamic>.from(data[1] as Map);
        page = 0;
        loading = false;
      });
    } catch (_) {
      if (mounted) setState(() { error = 'โหลดแบบฟอร์มหรือการตั้งค่าไม่สำเร็จ'; loading = false; });
    }
  }

  void openForm(Map<String, dynamic> form) {
    showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: Text(form['title'] as String),
      content: const Text('การกรอกและบันทึกผลตรวจอยู่ระหว่างเชื่อมต่อระบบ Paperless'),
      actions: [OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('ปิด'))],
    ));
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
    final pages = filtered.isEmpty ? 1 : (filtered.length + pageSize - 1) ~/ pageSize;
    final currentPage = page.clamp(0, pages - 1);
    final displayed = filtered.skip(currentPage * pageSize).take(pageSize).toList();
    final dark = card && settings?['touchTheme'] == 'dark';
    final percent = (settings?['fontIncrease'] as num?)?.toDouble() ?? 20;
    final paginationStyle = FilledButton.styleFrom(
      minimumSize: const Size(36, 36),
      maximumSize: const Size(36, 36),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      disabledBackgroundColor: Colors.grey.shade300,
      disabledForegroundColor: Colors.grey.shade700,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    );
    return buildQualityWorkspaceShell(
      pageTitle: 'บันทึกผลการตรวจ', activeMenu: '88003',
      child: ColoredBox(color: Theme.of(context).scaffoldBackgroundColor,
        child: Padding(padding: const EdgeInsets.all(10), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Card(margin: EdgeInsets.zero, child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.fact_check_outlined, color: scheme.primary),
                  const SizedBox(width: 8),
                  const Text('บันทึกผลการตรวจ', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ]),
                Wrap(spacing: 8, children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(backgroundColor: card ? null : scheme.primary.withValues(alpha: .12)),
                    onPressed: () => setState(() => card = false), icon: const Icon(Icons.view_list), label: const Text('List')),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(backgroundColor: card ? scheme.primary.withValues(alpha: .12) : null),
                    onPressed: () => setState(() => card = true), icon: const Icon(Icons.grid_view), label: const Text('Card')),
                ]),
              ]),
            )),
            const SizedBox(height: 8),
            Card(margin: EdgeInsets.zero, child: Padding(padding: const EdgeInsets.all(16), child: Wrap(
              spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                SizedBox(width: 340, child: TextField(controller: search,
                  onChanged: (_) => setState(() => page = 0),
                  decoration: const InputDecoration(labelText: 'ค้นหาชื่อหรือเลขที่แบบฟอร์ม', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()))),
                FilledButton.icon(onPressed: () { FocusScope.of(context).unfocus(); setState(() => page = 0); }, icon: const Icon(Icons.search), label: const Text('ค้นหา')),
                OutlinedButton(onPressed: () => setState(() { search.clear(); page = 0; }), child: const Text('ล้างค้นหา')),
              ],
            ))),
            const SizedBox(height: 8),
            Expanded(child: Card(margin: EdgeInsets.zero, child: Padding(
              padding: const EdgeInsets.all(10),
              child: loading ? const Center(child: CircularProgressIndicator())
                  : error != null ? Center(child: TextButton(onPressed: load, child: Text('$error · ลองใหม่')))
                  : displayed.isEmpty ? const Center(child: Text('ไม่พบแบบฟอร์ม'))
                  : card ? Container(
                      color: dark ? const Color(0xff182322) : scheme.surface,
                      child: LayoutBuilder(builder: (context, constraints) {
                        final scale = 1 + percent / 100;
                        return SingleChildScrollView(padding: const EdgeInsets.all(12), child: Wrap(spacing: 12, runSpacing: 12, children: [
                          for (final form in displayed) SizedBox(
                            width: constraints.maxWidth < 174 ? constraints.maxWidth - 24 : 150,
                            height: constraints.maxWidth < 174 ? constraints.maxWidth - 24 : 150,
                            child: Material(
                              color: dark ? const Color(0xff263e3a) : scheme.primary.withValues(alpha: .10),
                              borderRadius: BorderRadius.circular(14),
                              child: InkWell(borderRadius: BorderRadius.circular(14), onTap: () => openForm(form),
                                child: Padding(padding: const EdgeInsets.all(10), child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center, children: [
                                    Icon(Icons.fact_check_outlined, size: 36, color: dark ? const Color(0xff65d9b9) : scheme.primary),
                                    const SizedBox(height: 12),
                                    Flexible(child: Text(form['title'] as String, textAlign: TextAlign.center,
                                      style: TextStyle(fontSize: 14 * scale, color: dark ? Colors.white : scheme.onSurface, fontWeight: FontWeight.w600))),
                                  ],
                                )),
                              ),
                            ),
                          ),
                        ]));
                      }),
                    )
                  : SingleChildScrollView(scrollDirection: Axis.horizontal, child: SingleChildScrollView(
                      child: DataTable(columns: const [
                        DataColumn(label: Text('ดำเนินการ')), DataColumn(label: Text('ชื่อแบบฟอร์ม')),
                        DataColumn(label: Text('เลขที่เอกสาร')), DataColumn(label: Text('Revision')), DataColumn(label: Text('รุ่น')),
                      ], rows: [
                        for (final form in displayed) DataRow(cells: [
                          DataCell(OutlinedButton(onPressed: () => openForm(form), child: const Text('บันทึกผลตรวจ'))),
                          DataCell(Text(form['title'] as String)), DataCell(Text(form['documentNo'] as String)),
                          DataCell(Text(form['revision'] as String)), DataCell(Text('${form['version']}')),
                        ]),
                      ]),
                    )),
            ))),
            const SizedBox(height: 8),
            Card(margin: EdgeInsets.zero, child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 56), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10), child: Wrap(
              spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                FilledButton(style: paginationStyle, onPressed: currentPage > 0 && !loading && error == null ? () => setState(() => page = currentPage - 1) : null, child: const Icon(Icons.chevron_left, size: 22)),
                FilledButton(style: paginationStyle, onPressed: () {}, child: Text('${currentPage + 1}')),
                FilledButton(style: paginationStyle, onPressed: currentPage + 1 < pages && !loading && error == null ? () => setState(() => page = currentPage + 1) : null, child: const Icon(Icons.chevron_right, size: 22)),
                Text(filtered.isEmpty ? '0–0 จาก 0' : '${currentPage * pageSize + 1}–${currentPage * pageSize + displayed.length} จาก ${filtered.length}', style: const TextStyle(fontSize: 12)),
              ],
            )))),
          ],
        )),
      ),
    );
  }
}
