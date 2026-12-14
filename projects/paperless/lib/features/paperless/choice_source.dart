import 'package:flutter/material.dart';
import 'form_layout.dart';

enum ChoiceDataset {
  items('คลังสินค้า', 'ข้อมูลสินค้า', 'สินค้า', 'itemID', {
    'itemCode': 'รหัสสินค้า',
    'itemName': 'ชื่อสินค้า',
  }),
  units('คลังสินค้า', 'ข้อมูลสินค้า', 'หน่วยนับ', 'code', {
    'code': 'รหัสหน่วย',
    'name': 'ชื่อหน่วย',
  }),
  departments('บริหารบุคคล', 'โครงสร้างองค์กร', 'แผนก', 'id', {
    'id': 'รหัสแผนก',
    'name': 'ชื่อแผนก',
  });

  const ChoiceDataset(
    this.system,
    this.screen,
    this.caption,
    this.primary,
    this.columns,
  );
  final String system, screen, caption, primary;
  final Map<String, String> columns;
  String displayLabel(FormNode row, String column, bool showCodeAndName) {
    if (!showCodeAndName) return row[column]?.toString() ?? '';
    return columns.keys
        .map((key) => row[key]?.toString() ?? '')
        .where((text) => text.isNotEmpty)
        .join(' — ');
  }

  static ChoiceDataset? from(FormNode field) =>
      values.where((s) => s.name == field['source']?['dataset']).firstOrNull;
}

typedef LoadChoices = Future<List<FormNode>> Function(ChoiceDataset dataset);

List<FormNode> fixedChoices(FormNode field) {
  final source = field['source'];
  if (source?['mode'] == 'fixed') return children(source, 'items');
  return [
    for (final label in (field['options'] as List? ?? []).toSet())
      {'id': label, 'label': label},
  ];
}

Widget choiceDropdown(
  String caption,
  Map<String, String> labels,
  String? value,
  ValueChanged<String?> changed, {
  VoidCallback? onSearch,
}) {
  return DropdownButtonFormField<String>(
    key: ValueKey((caption, value)),
    isExpanded: true,
    initialValue: labels.containsKey(value) ? value : null,
    decoration: InputDecoration(
      labelText: caption,
      suffixIcon: onSearch == null
          ? null
          : IconButton(
              tooltip: "ค้นหา",
              icon: const Icon(Icons.search),
              onPressed: onSearch,
            ),
    ),
    items: labels.entries
        .map(
          (e) => DropdownMenuItem(
            value: e.key,
            child: Text(e.value, overflow: TextOverflow.ellipsis),
          ),
        )
        .toList(),
    onChanged: changed,
  );
}

Future<String?> searchSourceChoice(
  BuildContext context,
  ChoiceDataset dataset,
  List<FormNode> rows,
  String? selected,
) {
  var query = '';
  return showDialog<String>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, refresh) {
        final found = rows
            .where(
              (row) => [dataset.primary, ...dataset.columns.keys].any(
                (key) =>
                    (row[key]?.toString() ?? '').toLowerCase().contains(query),
              ),
            )
            .toList();
        return AlertDialog(
          title: Text('ค้นหา${dataset.caption}'),
          content: SizedBox(
            width: 520,
            height: 360,
            child: Column(
              children: [
                const Divider(),
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'ค้นหาด้วยรหัสหรือชื่อ',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (value) =>
                      refresh(() => query = value.trim().toLowerCase()),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: found.isEmpty
                      ? const Center(child: Text('ไม่พบข้อมูล'))
                      : ListView.separated(
                          itemCount: found.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, index) {
                            final row = found[index],
                                id = row[dataset.primary].toString();
                            return ListTile(
                              title: Text(dataset.displayLabel(row, '', true)),
                              selected: id == selected,
                              onTap: () => Navigator.pop(dialog, id),
                            );
                          },
                        ),
                ),
                const Divider(height: 1),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('ปิด'),
            ),
          ],
        );
      },
    ),
  );
}

class ChoiceSourceDialog extends StatefulWidget {
  const ChoiceSourceDialog({
    super.key,
    required this.field,
    required this.load,
    this.allowed = ChoiceDataset.values,
    this.sourceColumns = const {},
  });
  final FormNode field;
  final LoadChoices load;
  final List<ChoiceDataset> allowed;
  final Map<String, List<String>> sourceColumns;
  @override
  State<ChoiceSourceDialog> createState() => _ChoiceSourceDialogState();
}

class _ChoiceSourceDialogState extends State<ChoiceSourceDialog> {
  late bool showCodeAndName =
      widget.field['source']?['showCodeAndName'] == true;
  late bool lookup = widget.field['source']?['mode'] == 'lookup';
  late ChoiceDataset dataset =
      ChoiceDataset.from(widget.field) ?? ChoiceDataset.items;
  late String column =
      widget.field['source']?['column'] ?? dataset.columns.keys.last;
  late final items = fixedChoices(
    widget.field,
  ).map((i) => FormNode.from(i)).toList();
  late Future<List<FormNode>> rows;
  late FormNode? filter = widget.field['source']?['filter'];
  String search = '';
  String? error;
  @override
  void initState() {
    super.initState();
    if (!widget.allowed.contains(dataset)) {
      lookup = false;
      if (widget.allowed.isNotEmpty) {
        dataset = widget.allowed.first;
        column = dataset.columns.keys.last;
        filter = null;
      }
    }
    if (available.isNotEmpty && !available.containsKey(column))
      column = available.keys.last;
    if (available.length < dataset.columns.length) showCodeAndName = false;
    if (filter != null && !available.containsKey(filter!['field']))
      filter = null;
    if (lookup) rows = widget.load(dataset);
  }

  Map<String, String> get available => {
    for (final e in dataset.columns.entries)
      if (widget.sourceColumns[dataset.name]?.contains(e.key) ?? true)
        e.key: e.value,
  };

  void pick(ChoiceDataset next) {
    if (next != dataset) filter = null;
    dataset = next;
    column = available.keys.last;
    if (available.length < dataset.columns.length) showCodeAndName = false;
    search = '';
    rows = widget.load(next);
  }

  Future<void> editFilter() async {
    final result = await showDialog<FormNode>(
      context: context,
      builder: (_) => _SourceFilterDialog(columns: available, initial: filter),
    );
    if (mounted && result != null)
      setState(() => filter = result.isEmpty ? null : result);
  }

  void apply() {
    if (!lookup &&
        (items.isEmpty ||
            items.any((i) => i['label'].toString().trim().isEmpty))) {
      setState(() => error = 'กรุณาระบุชื่อตัวเลือกให้ครบ');
      return;
    }
    Navigator.pop(
      context,
      lookup
          ? {
              'mode': 'lookup',
              'dataset': dataset.name,
              'column': column,
              'showCodeAndName': showCodeAndName,
              if (filter != null) 'filter': filter,
            }
          : {'mode': 'fixed', 'items': items},
    );
  }

  Widget selector(
    String caption,
    Iterable<String> values,
    String selected,
    void Function(String) change,
  ) {
    return choiceDropdown(caption, {for (final v in values) v: v}, selected, (
      v,
    ) {
      if (v != null) setState(() => change(v));
    });
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.allowed;
    final screens = all.where((s) => s.system == dataset.system);
    final sets = screens.where((s) => s.screen == dataset.screen);
    return AlertDialog(
      title: const Text('ตั้งค่าแหล่งตัวเลือก'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              selector(
                'แหล่งตัวเลือก',
                ['กำหนดค่าเอง', if (all.isNotEmpty) 'ข้อมูลจากระบบ'],
                lookup ? 'ข้อมูลจากระบบ' : 'กำหนดค่าเอง',
                (v) {
                  lookup = v == 'ข้อมูลจากระบบ';
                  error = null;
                  if (lookup) rows = widget.load(dataset);
                },
              ),
              if (!lookup) ...[
                for (final i in items)
                  Row(
                    key: ValueKey(i['id']),
                    children: [
                      Expanded(
                        child: TextFormField(
                          initialValue: i['label'],
                          decoration: const InputDecoration(
                            labelText: 'ตัวเลือก',
                          ),
                          onChanged: (v) => i['label'] = v.trim(),
                        ),
                      ),
                      IconButton(
                        tooltip: 'ลบตัวเลือก',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => setState(() => items.remove(i)),
                      ),
                    ],
                  ),
                OutlinedButton.icon(
                  onPressed: () => setState(
                    () => items.add({'id': newFieldId(), 'label': ''}),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('เพิ่มตัวเลือก'),
                ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ] else ...[
                selector(
                  'ระบบ',
                  all.map((s) => s.system),
                  dataset.system,
                  (v) => pick(all.firstWhere((s) => s.system == v)),
                ),
                selector(
                  'หน้าจอ',
                  screens.map((s) => s.screen),
                  dataset.screen,
                  (v) => pick(screens.firstWhere((s) => s.screen == v)),
                ),
                selector(
                  'ชุดข้อมูล',
                  sets.map((s) => s.caption),
                  dataset.caption,
                  (v) => pick(sets.firstWhere((s) => s.caption == v)),
                ),
                if (!showCodeAndName)
                  choiceDropdown(
                    'ข้อความที่แสดง',
                    available,
                    column,
                    (v) => setState(() => column = v!),
                  ),
                CheckboxListTile(
                  value: showCodeAndName,
                  title: const Text('แสดงทั้งรหัสและชื่อ'),
                  onChanged: available.length < dataset.columns.length
                      ? null
                      : (v) => setState(() => showCodeAndName = v == true),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.filter_alt_outlined),
                  label: Text(
                    filter == null
                        ? 'กำหนดตัวกรอง'
                        : 'ตัวกรอง · ${dataset.columns[filter!['field']]} ${filterOperators[filter!['op']]} ${filter!['value']}',
                  ),
                  onPressed: editFilter,
                ),
                Text('คีย์ที่บันทึก  ${dataset.primary}'),
                TextFormField(
                  key: ValueKey(dataset),
                  decoration: const InputDecoration(
                    labelText: 'ค้นหาข้อมูลตัวอย่าง',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) =>
                      setState(() => search = v.trim().toLowerCase()),
                ),
                FutureBuilder<List<FormNode>>(
                  future: rows,
                  builder: (_, snap) {
                    if (snap.connectionState != ConnectionState.done)
                      return const LinearProgressIndicator();
                    if (snap.hasError)
                      return const Text(
                        'อ่านข้อมูลไม่ได้ โปรดตรวจสิทธิ์ของหน้าจอต้นทาง',
                      );
                    final found = filterSourceRows(snap.requireData, filter)
                        .where(
                          (r) => [dataset.primary, ...dataset.columns.keys].any(
                            (k) =>
                                r[k].toString().toLowerCase().contains(search),
                          ),
                        )
                        .take(20);
                    if (found.isEmpty) return const Text('ไม่พบข้อมูล');
                    return Column(
                      children: [
                        for (final r in found)
                          ListTile(
                            dense: true,
                            title: Text(
                              dataset.displayLabel(r, column, showCodeAndName),
                            ),
                            trailing: Text(r[dataset.primary].toString()),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('ยกเลิก'),
        ),
        FilledButton(onPressed: apply, child: const Text('ใช้กับช่องนี้')),
      ],
    );
  }
}

const filterOperators = {
  'contains': 'มีคำว่า',
  'equals': 'เท่ากับ',
  'starts': 'ขึ้นต้นด้วย',
};
Iterable<FormNode> filterSourceRows(List<FormNode> rows, FormNode? filter) {
  if (filter == null) return rows;
  final term = filter['value'].toString().trim().toLowerCase();
  return rows.where((row) {
    final value = row[filter['field']]?.toString().toLowerCase();
    if (value == null) return false;
    return switch (filter['op']) {
      'equals' => value == term,
      'starts' => value.startsWith(term),
      'contains' => value.contains(term),
      _ => false,
    };
  });
}

class _SourceFilterDialog extends StatefulWidget {
  const _SourceFilterDialog({required this.columns, this.initial});
  final Map<String, String> columns;
  final FormNode? initial;
  @override
  State<_SourceFilterDialog> createState() => _SourceFilterDialogState();
}

class _SourceFilterDialogState extends State<_SourceFilterDialog> {
  late String field = widget.initial?['field'] ?? widget.columns.keys.first;
  late String operation = widget.initial?['op'] ?? 'contains';
  late String term = widget.initial?['value'] ?? '';
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      title: Row(
        children: [
          Icon(
            Icons.filter_alt_outlined,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 8),
          const Expanded(child: Text('กรองข้อมูล')),
          IconButton(
            tooltip: 'ปิด',
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              const Divider(),
              choiceDropdown(
                'กรองตาม',
                widget.columns,
                field,
                (v) => setState(() => field = v!),
              ),
              choiceDropdown(
                'เงื่อนไข',
                filterOperators,
                operation,
                (v) => setState(() => operation = v!),
              ),
              TextFormField(
                initialValue: term,
                decoration: const InputDecoration(labelText: 'ค่าที่ใช้กรอง'),
                onChanged: (v) => setState(() => term = v.trim()),
              ),
              const Divider(),
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton.icon(
          icon: const Icon(Icons.filter_alt_off_outlined),
          onPressed: () => Navigator.pop(context, <String, dynamic>{}),
          label: const Text('ล้างตัวกรอง'),
        ),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('ยกเลิก'),
        ),
        FilledButton(
          onPressed: term.isEmpty
              ? null
              : () => Navigator.pop(context, <String, dynamic>{
                  'field': field,
                  'op': operation,
                  'value': term,
                }),
          child: const Text('ใช้ตัวกรอง'),
        ),
      ],
    );
  }
}
