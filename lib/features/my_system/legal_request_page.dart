import 'dart:math';
import 'dart:convert';
import '../../core/widgets/list_display_preferences.dart';
import 'package:flutter/material.dart';
import '../../core/api/api_client.dart';
import '../../core/navigation/navigation_menu_repository.dart';
import '../support/presentation/widgets/support_workspace_shell.dart';

const _path = '/api/company/legal-requests';
const _menu = 'mySystemLegalDocumentRequest';
const _status = {
  'DRAFT': 'แบบร่าง',
  'PENDING': 'รออนุมัติ',
  'APPROVED': 'อนุมัติแล้ว',
  'REJECTED': 'ไม่อนุมัติ',
};
typedef _Row = Map<String, dynamic>;

String _date(DateTime d) => d.toIso8601String().split('T').first;
String _displayDate(String? d) => d?.split('-').reversed.join('/') ?? '';
String _requestKey() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return [
    hex.substring(0, 8),
    hex.substring(8, 12),
    hex.substring(12, 16),
    hex.substring(16, 20),
    hex.substring(20),
  ].join('-');
}

class LegalRequestPage extends StatelessWidget {
  const LegalRequestPage({super.key});
  @override
  Widget build(BuildContext context) => SupportWorkspaceShell(
    pageTitle: 'ขอเอกสารสำคัญ',
    activeMenu: _menu,
    menuScope: WorkspaceMenuScope.company,
    child: const LegalRequestWorkspace(),
  );
}

class LegalRequestWorkspace extends StatefulWidget {
  const LegalRequestWorkspace({super.key, this.client});
  final ApiClient? client;
  @override
  State<LegalRequestWorkspace> createState() => _LegalRequestPageState();
}

class _LegalRequestPageState extends State<LegalRequestWorkspace> {
  late final api = widget.client ?? ApiClient();
  final purpose = TextEditingController(),
      stamp = TextEditingController(),
      remark = TextEditingController();
  late Future<_Row> screen;
  String title = 'ขอเอกสารสำคัญ',
      search = '',
      keyValue = '',
      number = '',
      status = 'DRAFT';
  DateTime date = DateTime.now();
  DateTime? needed;
  bool form = false,
      busy = false,
      editable = false,
      assigned = false,
      owned = true;
  ListDisplayPreferences preferences = const ListDisplayPreferences();
  int? id, decisionStep;
  List<_Row> existing = [];
  final chosen = <int>{}, collapsed = <String>{};
  final quantities = <int, String>{}, notes = <int, String>{};
  @override
  void initState() {
    super.initState();
    screen = load();
    listDisplayPreferencesRevision.addListener(refreshPreferences);
  }

  void refreshPreferences() {
    if (!form) setState(() => screen = load());
  }

  Future<_Row> load() async {
    final menu = await NavigationMenuRepository(
      apiClient: api,
    ).findMenu(menuCode: '70002');
    title = menu?.name ?? title;
    final data = await api.get(_path) as _Row;
    preferences = ListDisplayPreferences.fromJson(
      jsonDecode(data['preferences'] ?? '{}'),
    );
    return data;
  }

  @override
  void dispose() {
    listDisplayPreferencesRevision.removeListener(refreshPreferences);
    purpose.dispose();
    stamp.dispose();
    remark.dispose();
    super.dispose();
  }

  void notice(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) notice(e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void list() {
    setState(() {
      form = false;
      screen = load();
    });
  }

  Future<void> open([_Row? row]) async {
    final detail = row == null ? null : await api.get('$_path/${row['id']}');
    if (!mounted) return;
    final h = detail?['header'] as Map? ?? {};
    setState(() {
      keyValue = _requestKey();
      id = row?['id'];
      number = h['number'] ?? '';
      status = h['status'] ?? 'DRAFT';
      editable = row == null || row['editable'] == true;
      owned = row == null || row['owned'] == true;
      decisionStep = h['decisionStep'];
      assigned = decisionStep != null;
      date = DateTime.tryParse(h['date'] ?? '') ?? DateTime.now();
      needed = DateTime.tryParse(h['neededDate'] ?? '');
      purpose.text = h['purpose'] ?? '';
      stamp.text = h['stamp'] ?? '';
      remark.text = h['remark'] ?? '';
      chosen.clear();
      quantities.clear();
      notes.clear();
      collapsed.clear();
      search = '';
      existing = List<_Row>.from(detail?['lines'] ?? []);
      for (final line in existing) {
        final int item = line['id'];
        chosen.add(item);
        quantities[item] = '${line['quantity']}';
        notes[item] = line['remark'];
      }
      form = true;
    });
  }

  Future<void> save(bool submit) async {
    if (chosen.isEmpty) {
      notice('กรุณาเลือกเอกสารอย่างน้อย 1 รายการ');
      return;
    }
    final lines = <_Row>[];
    for (final item in chosen) {
      final qty = int.tryParse(quantities[item] ?? '1');
      if (qty == null || qty < 1 || qty > 2147483647) {
        notice('จำนวนชุดต้องเป็นจำนวนเต็มตั้งแต่ 1 ขึ้นไป');
        return;
      }
      lines.add({'id': item, 'quantity': qty, 'remark': notes[item] ?? ''});
    }
    final body = <String, dynamic>{
      'key': keyValue,
      'id': id,
      'date': _date(date),
      'neededDate': needed == null ? null : _date(needed!),
      'purpose': purpose.text,
      'stamp': stamp.text,
      'remark': remark.text,
      'lines': lines,
      'submit': submit,
    };
    var result = await api.post(_path, body: body);
    if (result['approvers'] is List && mounted) {
      final options = List<_Row>.from(result['approvers']);
      final selected = <int>[];
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, change) => AlertDialog(
            title: const Text('เลือกผู้อนุมัติตามลำดับ'),
            content: SizedBox(
              width: 460,
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (options.isEmpty) const Text('ไม่พบผู้อนุมัติที่เลือกได้'),
                  for (final e in options)
                    CheckboxListTile(
                      value: selected.contains(e['id']),
                      title: Text(e['name']),
                      controlAffinity: ListTileControlAffinity.leading,
                      secondary: selected.contains(e['id'])
                          ? Text('${selected.indexOf(e['id']) + 1}')
                          : null,
                      onChanged: (v) => change(() {
                        if (v == true) {
                          selected.add(e['id']);
                        } else {
                          selected.remove(e['id']);
                        }
                      }),
                    ),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('ยกเลิก'),
              ),
              FilledButton(
                onPressed: selected.isEmpty
                    ? null
                    : () => Navigator.pop(ctx, true),
                child: const Text('ส่งขออนุมัติ'),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true || !mounted) return;
      result = await api.post(
        _path,
        body: {...body, 'manualApprovers': selected},
      );
    }
    if (mounted) {
      notice('${result['number']} · ${_status[result['status']]}');
      list();
    }
  }

  Future<void> decide(bool approve) async {
    await api.post(
      '$_path/$id/decision',
      body: {'approve': approve, 'step': decisionStep},
    );
    if (mounted) {
      notice('บันทึกผลการพิจารณาแล้ว');
      list();
    }
  }

  Future<void> remove(_Row row) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('ลบแบบร่าง ${row['number']}?'),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ลบ'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await api.delete('$_path/${row['id']}');
    if (mounted) list();
  }

  Future<void> history(_Row item) async {
    final rows = List<_Row>.from(await api.get('$_path/history/${item['id']}'));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ประวัติการขอเอกสาร'),
        content: SizedBox(
          width: 710,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(item['name']),
                const Divider(),
                if (rows.isEmpty)
                  const Text('ยังไม่มีประวัติการขอเอกสาร')
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: [
                        for (final name in [
                          'วันที่ขอ',
                          'เลขที่เอกสาร',
                          'จำนวนชุด',
                          'ผู้ขอ',
                          'สถานะ',
                        ])
                          DataColumn(label: Text(name)),
                      ],
                      rows: [
                        for (final r in rows)
                          DataRow(
                            cells: [
                              for (final v in [
                                _displayDate(r['date']),
                                r['number'],
                                r['quantity'],
                                r['requester'],
                                _status[r['status']],
                              ])
                                DataCell(Text('$v')),
                            ],
                          ),
                      ],
                    ),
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
  }

  Color get accent => Theme.of(context).colorScheme.primary;
  InputDecoration inputStyle([String? label]) => InputDecoration(
    labelText: label,
    isDense: true,
    floatingLabelBehavior: FloatingLabelBehavior.always,
    floatingLabelStyle: TextStyle(color: accent),
    counterText: '',
    contentPadding: EdgeInsets.symmetric(
      horizontal: 14,
      vertical: label == null ? 8 : 12,
    ),
    border: const OutlineInputBorder(),
    enabledBorder: const OutlineInputBorder(
      borderSide: BorderSide(color: Color(0xffd6e2e3)),
    ),
  );
  Widget badge(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: accent.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(text, style: TextStyle(color: accent, fontSize: 14)),
  );
  Widget card(Widget child, double pad) => Container(
    width: double.infinity,
    padding: EdgeInsets.all(pad),
    margin: const EdgeInsets.only(bottom: 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(4),
    ),
    child: child,
  );
  Widget heading(String text) => Text(
    text,
    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
  );
  Widget field(String label, TextEditingController ctrl, {int lines = 1}) =>
      TextField(
        controller: ctrl,
        readOnly: !editable,
        minLines: lines,
        maxLines: lines,
        maxLength: 2000,
        decoration: inputStyle(label),
      );
  Widget dateField(String label, DateTime? value, bool optional) => InkWell(
    onTap: !editable
        ? null
        : () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: value ?? DateTime.now(),
              firstDate: DateTime(1900),
              lastDate: DateTime(2200),
            );
            if (mounted && picked != null) {
              setState(() {
                if (optional) {
                  needed = picked;
                } else {
                  date = picked;
                }
              });
            }
          },
    child: InputDecorator(
      decoration: inputStyle(label).copyWith(
        suffixIcon: optional && editable && value != null
            ? IconButton(
                icon: const Icon(Icons.clear),
                onPressed: () => setState(() => needed = null),
              )
            : const Icon(Icons.calendar_today_outlined, size: 18),
      ),
      child: Text(value == null ? 'วว/ดด/ปปปป' : _displayDate(_date(value))),
    ),
  );

  Widget group(String label, String code, List<_Row> docs, double width) {
    Widget cell(Widget w, double size) => SizedBox(
      width: size,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: w,
      ),
    );
    final w = max(750.0, width - 2);
    const fixed = 265.0;
    final noteWidth = w * .30;
    final sizes = [70.0, 110.0, 85.0, w - fixed - noteWidth, noteWidth];
    Widget line(List<Widget> values, {bool header = false}) => Container(
      decoration: BoxDecoration(
        color: header ? accent.withValues(alpha: .1) : Colors.white,
        border: const Border(
          bottom: BorderSide(width: .6, color: Color(0xffd2dddd)),
        ),
      ),
      child: Row(
        children: [
          for (var i = 0; i < values.length; i++) cell(values[i], sizes[i]),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xffd6e2e3)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: accent.withValues(alpha: .07),
            child: InkWell(
              onTap: () => setState(() {
                if (!collapsed.remove(code)) collapsed.add(code);
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    Icon(
                      collapsed.contains(code)
                          ? Icons.expand_more
                          : Icons.expand_less,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!collapsed.contains(code))
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: w,
                child: Column(
                  children: [
                    line([
                      for (final t in [
                        'เลือก',
                        'จำนวนชุด',
                        'ประวัติ',
                        'เอกสาร',
                        'หมายเหตุ',
                      ])
                        Text(
                          t,
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                    ], header: true),
                    for (final doc in docs)
                      KeyedSubtree(
                        key: ValueKey(doc['id']),
                        child: line([
                          Checkbox(
                            value: chosen.contains(doc['id']),
                            onChanged: !editable
                                ? null
                                : (v) => setState(() {
                                    if (v == true) {
                                      chosen.add(doc['id']);
                                    } else {
                                      chosen.remove(doc['id']);
                                    }
                                  }),
                          ),
                          TextFormField(
                            initialValue: quantities[doc['id']] ?? '1',
                            readOnly: !editable,
                            keyboardType: TextInputType.number,
                            decoration: inputStyle(),
                            onChanged: (v) => quantities[doc['id']] = v,
                          ),
                          IconButton(
                            tooltip: 'ดูประวัติการขอ',
                            icon: Icon(Icons.history, color: accent),
                            onPressed: () => run(() => history(doc)),
                          ),
                          Text(doc['name']),
                          TextFormField(
                            readOnly: !editable,
                            initialValue: notes[doc['id']] ?? '',
                            decoration: inputStyle(),
                            onChanged: (v) => notes[doc['id']] = v,
                          ),
                        ]),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_Row>(
    future: screen,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(snapshot.error.toString()),
              OutlinedButton(onPressed: list, child: const Text('ลองใหม่')),
            ],
          ),
        );
      }
      final data = snapshot.requireData;
      final items = List<_Row>.from(data['items']);
      for (final old in existing) {
        if (!items.any((d) => d['id'] == old['id'])) {
          items.add({
            ...old,
            'groupCode': 'archived',
            'groupName': 'เอกสารเดิม',
          });
        }
      }
      final groups = <String, List<_Row>>{};
      for (final d in items) {
        if ((editable || chosen.contains(d['id'])) &&
            d['name'].toString().toLowerCase().contains(search.toLowerCase())) {
          (groups[d['groupCode']] ??= []).add(d);
        }
      }
      return LayoutBuilder(
        builder: (ctx, box) {
          final narrow = box.maxWidth <= 700, pad = narrow ? 16.0 : 20.0;
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1500),
              child: AbsorbPointer(
                absorbing: busy,
                child: ListView(
                  padding: EdgeInsets.all(narrow ? 8 : 14),
                  children: [
                    card(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              SizedBox(
                                height: 30,
                                child: WorkspacePageTitle(
                                  title: title,
                                  titleFontSize: 20,
                                  favoriteKey: _menu,
                                ),
                              ),
                              if (form)
                                badge(_status[status] ?? status)
                              else if (data['create'] == true)
                                FilledButton.icon(
                                  onPressed: () => run(() => open()),
                                  icon: const Icon(Icons.add),
                                  label: const Text('เพิ่มคำขอ'),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'สายอนุมัติ · ${data['approval'] == true ? (data['pattern'] ?? 'ยังไม่ได้กำหนดรูปแบบ') : 'ยังไม่เปิดระบบอนุมัติ'}',
                            style: const TextStyle(fontSize: 14),
                          ),
                        ],
                      ),
                      pad,
                    ),
                    if (!form)
                      card(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            heading('รายการคำขอ'),
                            if ((data['requests'] as List).isEmpty)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 16),
                                child: Text('ยังไม่มีรายการคำขอ'),
                              ),
                            for (final r in data['requests'])
                              ListTile(
                                title: Wrap(
                                  spacing: 16,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    for (final f
                                        in preferences
                                            .resolve(legalRequestDisplayFields)
                                            .where(preferences.isVisible))
                                      if (f.key == 'status')
                                        badge(_status[r['status']] ?? '')
                                      else
                                        Text(
                                          f.key == 'date'
                                              ? _displayDate(r['date'])
                                              : r['number'],
                                        ),
                                  ],
                                ),
                                trailing:
                                    r['deletable'] == true &&
                                        data['delete'] == true
                                    ? IconButton(
                                        tooltip: 'ลบแบบร่าง',
                                        onPressed: () => run(() => remove(r)),
                                        icon: const Icon(Icons.delete_outline),
                                      )
                                    : null,
                                onTap: () => run(
                                  () => open({
                                    ...r,
                                    'editable':
                                        r['editable'] == true &&
                                        data['edit'] == true,
                                  }),
                                ),
                              ),
                          ],
                        ),
                        pad,
                      ),
                    if (form) ...[
                      card(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            heading('ข้อมูลคำขอ'),
                            const SizedBox(height: 16),
                            LayoutBuilder(
                              builder: (ctx, b) {
                                final cols = narrow ? 2 : 4,
                                    width =
                                        (b.maxWidth - 18 * (cols - 1)) / cols;
                                return Wrap(
                                  spacing: 18,
                                  runSpacing: 18,
                                  children: [
                                    SizedBox(
                                      width: width,
                                      child: InputDecorator(
                                        decoration: inputStyle('เลขที่เอกสาร')
                                            .copyWith(
                                              filled: true,
                                              fillColor: const Color(
                                                0xfff4f7f7,
                                              ),
                                            ),
                                        child: Text(
                                          number.isEmpty
                                              ? 'ออกเลขที่เมื่อบันทึก'
                                              : number,
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      width: width,
                                      child: dateField('วันที่ขอ', date, false),
                                    ),
                                    SizedBox(
                                      width: width,
                                      child: dateField(
                                        'วันที่ต้องการ',
                                        needed,
                                        true,
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 18),
                            field(
                              'วัตถุประสงค์การใช้เอกสาร',
                              purpose,
                              lines: 2,
                            ),
                            const SizedBox(height: 18),
                            field('ข้อความคาดเอกสาร', stamp),
                            const SizedBox(height: 18),
                            field('หมายเหตุ', remark),
                          ],
                        ),
                        pad,
                      ),
                      card(
                        LayoutBuilder(
                          builder: (ctx, b) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: heading('เอกสารที่ต้องการขอ'),
                                  ),
                                  badge('เลือก ${chosen.length} รายการ'),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: SizedBox(
                                  width: min(400, b.maxWidth),
                                  child: TextField(
                                    decoration: inputStyle(
                                      'ค้นหาเอกสาร',
                                    ).copyWith(hintText: 'ค้นหาชื่อเอกสาร'),
                                    onChanged: (v) =>
                                        setState(() => search = v.trim()),
                                  ),
                                ),
                              ),
                              for (final e in groups.entries)
                                group(
                                  e.value.first['groupName'],
                                  e.key,
                                  e.value,
                                  b.maxWidth,
                                ),
                              if (groups.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.all(18),
                                  child: Text('ไม่พบเอกสารที่ค้นหา'),
                                ),
                            ],
                          ),
                        ),
                        pad,
                      ),
                      card(
                        Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: list,
                              child: Text(editable ? 'ยกเลิก' : 'ปิด'),
                            ),
                            if (editable) ...[
                              FilledButton(
                                onPressed: () => run(() => save(false)),
                                child: const Text('บันทึกแบบร่าง'),
                              ),
                              if (owned)
                                OutlinedButton(
                                  onPressed: () => run(() => save(true)),
                                  child: const Text('ส่งขออนุมัติ'),
                                ),
                            ],
                            if (assigned) ...[
                              OutlinedButton(
                                onPressed: () => run(() => decide(false)),
                                child: const Text('ไม่อนุมัติ'),
                              ),
                              FilledButton(
                                onPressed: () => run(() => decide(true)),
                                child: const Text('อนุมัติ'),
                              ),
                            ],
                          ],
                        ),
                        pad,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
