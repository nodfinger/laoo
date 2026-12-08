import 'dart:convert';
import 'package:flutter/material.dart';
import '../time/time_feature_host.dart';

class PayrollProfileDialog extends StatefulWidget {
  const PayrollProfileDialog({
    super.key,
    required this.item,
    required this.save,
    required this.title,
  });
  final Map<String, dynamic>? item;
  final Future<void> Function(Map<String, dynamic>) save;
  final String title;
  @override
  State<PayrollProfileDialog> createState() => _ProfileState();
}

class _ProfileState extends State<PayrollProfileDialog> {
  int periodCount = 2;
  Map<String, String> get labels => {
    'employee': 'รหัสพนักงาน',
    'device': 'รหัสเครื่อง',
    'name': 'ชื่อพนักงาน',
    'date': 'วันที่ทำงาน',
    'punch': 'เวลาลงเวลา',
    'status': 'สถานะ',
    'absent': 'ขาดงาน',
    'missingIn': 'ไม่มีเวลาเข้า',
    'missingOut': 'ไม่มีเวลาออก',
    'scheduled': 'ตามกะ (นาที)',
    'worked': 'ทำงาน (นาที)',
    'late': 'สาย (นาที)',
    'early': 'ออกก่อน (นาที)',
    'overtime': 'OT (นาที)',
    'in': 'เวลาเข้า',
    'out': 'เวลาออก',
    for (var n = 1; n <= periodCount; n++) ...{
      'in$n': 'เวลาเข้า ช่วงที่ $n',
      'out$n': 'เวลาออก ช่วงที่ $n',
    },
  };
  static const dates = {
    'dd/MM/yyyy': '02/12/2026',
    'ddMMyy': '021226',
    'ddMMyyyy': '02122026',
    'yyyyMMdd': '20261202',
    'yyyy-MM-dd': '2026-12-02',
    'dd-MM-yyyy': '02-12-2026',
    'MM/dd/yyyy': '12/02/2026',
  };
  late final TextEditingController name;
  String source = 'events',
      mode = 'delimiter',
      time = 'HH:mm',
      format = 'TEXT',
      encoding = 'UTF8',
      date = 'dd/MM/yyyy',
      delimiter = '|',
      error = '';
  bool header = false, busy = false;
  late List<Map<String, dynamic>> columns;
  List<Map<String, dynamic>> defaults() => [
    for (final k in labels.keys.where((k) {
      if ([
        'status',
        'absent',
        'missingIn',
        'missingOut',
        'scheduled',
        'worked',
        'late',
        'early',
        'overtime',
      ].contains(k))
        return source == 'daily';
      return !k.startsWith('in') && !k.startsWith('out')
          ? k != 'punch' || source == 'events'
          : source == 'daily' && k != 'in' && k != 'out';
    }))
      {
        'key': k,
        'selected': ![
          'name',
          'status',
          'absent',
        'missingIn',
        'missingOut',
          'scheduled',
          'worked',
          'late',
          'early',
          'overtime',
        ].contains(k),
        'width': k == 'date' ? 10 : 8,
        'spaces': 0,
        'padChar': ' ',
      },
  ];
  @override
  void initState() {
    super.initState();
    final p = widget.item;
    name = TextEditingController(text: p?['profileName']);
    format = p?['formatCode'] ?? format;
    encoding = p?['encoding'] ?? encoding;
    date = p?['dateFormat'] ?? date;
    delimiter = p?['delimiter'] ?? delimiter;
    header = p?['includeHeader'] ?? false;
    final config = jsonDecode(p?['columnMapJson'] ?? '[]');
    if (config is Map) {
      source = config['source'];
      periodCount = config['periodCount'] ?? 2;
      mode = config['mode'];
      time = config['time'];
      columns = List<Map<String, dynamic>>.from(config['columns']);
      if (source == 'daily') {
        final newKeys = {
          'status',
          'absent',
        'missingIn',
        'missingOut',
          'scheduled',
          'worked',
          'late',
          'early',
          'overtime',
        };
        columns.addAll(
          defaults().where(
            (c) =>
                newKeys.contains(c['key']) &&
                !columns.any((old) => old['key'] == c['key']),
          ),
        );
      }
    } else {
      columns = defaults();
    }
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  double get fieldWidth {
    final available = (MediaQuery.sizeOf(context).width - 104)
        .clamp(120.0, 824.0)
        .toDouble();
    return available < 560 ? available : (available - 12) / 2;
  }

  Widget choice(
    String label,
    String value,
    Map<String, String> choices,
    void Function(String) change,
  ) => SizedBox(
    width: fieldWidth,
    child: DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final k in {...choices, value: choices[value] ?? value}.entries)
          DropdownMenuItem(value: k.key, child: Text(k.value)),
      ],
      onChanged: (v) => setState(() => change(v!)),
    ),
  );
  Map<String, String> same(Iterable<String> keys) => {
    for (final k in keys) k: k,
  };
  String preview() {
    final sample = {
      'employee': '00123',
      'device': '8',
      'name': 'สมชาย',
      'date': dates[date] ?? date,
      'punch': '07:55',
      'in': '07:55',
      'out': '17:01',
      'status': '',
      'absent': '',
      'missingIn': '',
      'missingOut': '',
      'scheduled': '540',
      'worked': '510',
      'late': '30',
      'early': '0',
      'overtime': '60',
    };
    for (var n = 1; n <= periodCount; n++) {
      sample['in$n'] = n == 1 ? '07:00' : '12:00';
      sample['out$n'] = n == 1 ? '11:00' : '16:00';
    }
    for (final k in sample.keys.where(
      (k) => k == 'punch' || k.startsWith('in') || k.startsWith('out'),
    )) {
      if (time == 'HHmm') sample[k] = sample[k]!.replaceAll(':', '');
      if (time == 'HH:mm:ss') sample[k] = '${sample[k]}:00';
    }
    final sep = format == 'EXCEL'
        ? ' │ '
        : mode == 'fixed'
        ? ''
        : ({'TAB': '⇥', 'SPACE': '·'}[delimiter] ?? delimiter);
    String line(Map<String, String> values) => columns
        .where((c) => c['selected'] == true)
        .map((c) {
          var v = values[c['key']] ?? '';
          if (format == 'TEXT' &&
              ['employee', 'device', 'name'].contains(c['key'])) {
            if (mode == 'fixed' || c['useWidth'] == true)
              v = c['padChar'] == null
                  ? v.padRight(c['width'], '·')
                  : v.padLeft(
                      c['width'],
                      c['padChar'] == ' ' ? '·' : c['padChar'],
                    );
            v += '·' * (c['spaces'] as int);
          }
          return v;
        })
        .join(sep);
    return [if (header) line(labels), line(sample)].join('\n');
  }

  Future<void> submit() async {
    if (name.text.trim().isEmpty ||
        !columns.any((c) => c['selected'] == true)) {
      setState(() => error = 'กรุณาระบุชื่อรูปแบบและเลือกข้อมูล');
      return;
    }
    setState(() => busy = true);
    try {
      await widget.save({
        'profileId': widget.item?['profileId'],
        'profileCode': widget.item?['profileCode'],
        'rowVersion': widget.item?['rowVersion'],
        'profileName': name.text.trim(),
        'formatCode': format,
        'encodingCode': encoding,
        'dateFormat': date,
        'delimiterCode': delimiter,
        'includeHeader': header,
        'columnMapJson': source == 'summary'
            ? widget.item!['columnMapJson']
            : jsonEncode({
                'source': source,
                if (source == 'daily' &&
                    columns.any((c) => RegExp(r'\d$').hasMatch(c['key'])))
                  'periodCount': periodCount,
                'screen': source == 'events' ? '25001' : '25002',
                'mode': mode,
                'time': time,
                'columns': columns,
              }),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          busy = false;
          error = timeErrorText(e);
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: TimeActionDialog(
      icon: Icons.description_outlined,
      title: widget.title,
      maxWidth: 900,
      content: AbsorbPointer(
        absorbing: busy,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 14,
              children: [
                SizedBox(
                  width: fieldWidth,
                  child: TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'ชื่อรูปแบบ'),
                  ),
                ),
                choice(
                  'ใช้ที่หน้าจอ',
                  source,
                  {
                    'events': 'ตรวจสอบข้อมูลลงเวลา',
                    'daily': 'ผลการลงเวลารายวัน',
                  },
                  (v) {
                    source = v;
                    columns = defaults();
                  },
                ),
                choice('รูปแบบไฟล์', format, {
                  'TEXT': 'Text file',
                  'EXCEL': 'Excel',
                }, (v) => format = v),
                if (source != 'summary')
                  choice(
                    'รูปแบบวันที่',
                    date,
                    same(dates.keys),
                    (v) => date = v,
                  ),
                if (source != 'summary')
                  choice(
                    'รูปแบบเวลา',
                    time,
                    same(['HH:mm', 'HHmm', 'HH:mm:ss']),
                    (v) => time = v,
                  ),
                if (format == 'TEXT' && source != 'summary')
                  choice('รูปแบบข้อความ', mode, {
                    'fixed': 'กำหนดความกว้าง',
                    'delimiter': 'ใช้ตัวคั่น',
                  }, (v) => mode = v),
                if (format == 'TEXT' && mode == 'delimiter')
                  choice('ตัวคั่น', delimiter, {
                    '|': 'ขีดตั้ง |',
                    ',': 'จุลภาค ,',
                    ';': 'อัฒภาค ;',
                    'TAB': 'แท็บ',
                    'SPACE': 'ช่องว่าง',
                  }, (v) => delimiter = v),
                if (format == 'TEXT')
                  choice('การเข้ารหัส', encoding, {
                    'UTF8': 'UTF-8',
                    'UTF8_BOM': 'UTF-8 BOM',
                    'WINDOWS_874': 'ภาษาไทย (Windows-874)',
                  }, (v) => encoding = v),
                if (source == 'daily')
                  choice(
                    'จำนวนช่วง',
                    columns.any((c) => c['key'] == 'in' || c['key'] == 'out')
                        ? 'legacy'
                        : '$periodCount',
                    {
                      if (columns.any(
                        (c) => c['key'] == 'in' || c['key'] == 'out',
                      ))
                        'legacy': 'เวลาแรก-สุดท้าย',
                      for (var n = 1; n <= 4; n++) '$n': '$n',
                    },
                    (v) {
                      if (v == 'legacy') return;
                      periodCount = int.parse(v);
                      final allowed = defaults();
                      columns.removeWhere(
                        (c) => !allowed.any((a) => a['key'] == c['key']),
                      );
                      columns.addAll(
                        allowed
                            .where(
                              (a) => !columns.any((c) => a['key'] == c['key']),
                            )
                            .toList(),
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            if (source != 'summary') ...[
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, bounds) {
                  final border = timeUiTokens.borderColor.withValues(
                    alpha: .45,
                  );
                  Widget panel(Widget child) => Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      border: Border.all(color: border, width: .6),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: child,
                  );
                  final textFile = format == 'TEXT';
                  final fields = panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('ข้อมูลที่ส่งออก · ลากเพื่อจัดลำดับ'),
                        if (textFile)
                          Row(
                            children: [
                              const Spacer(flex: 3),
                              for (final title in ['จำนวนหลัก', 'เติมด้านหน้า'])
                                Expanded(
                                  flex: 2,
                                  child: Center(
                                    child: Text(
                                      title,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ReorderableListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          buildDefaultDragHandles: false,
                          itemCount: columns.length,
                          onReorder: (a, b) => setState(
                            () => columns.insert(
                              b > a ? b - 1 : b,
                              columns.removeAt(a),
                            ),
                          ),
                          itemBuilder: (_, i) {
                            final c = columns[i];
                            final isDateTime =
                                c['key'] == 'date' ||
                                c['key'] == 'punch' ||
                                c['key'].toString().startsWith('in') ||
                                c['key'].toString().startsWith('out');
                            final hasWidth =
                                mode == 'fixed' ||
                                c['key'] == 'employee' ||
                                c['key'] == 'device';
                            return Container(
                              key: ValueKey(c['key']),
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(width: .6, color: border),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Row(
                                      children: [
                                        ReorderableDragStartListener(
                                          index: i,
                                          child: const Icon(
                                            Icons.drag_handle,
                                            size: 16,
                                          ),
                                        ),
                                        Checkbox(
                                          visualDensity: VisualDensity.compact,
                                          materialTapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                          value: c['selected'],
                                          onChanged: (v) =>
                                              setState(() => c['selected'] = v),
                                        ),
                                        Expanded(
                                          child: Text(
                                            labels[c['key']]!,
                                            style: const TextStyle(
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (textFile)
                                    for (final k in ['width', 'padChar'])
                                      Expanded(
                                        flex: 2,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                          ),
                                          child:
                                              isDateTime ||
                                                  (k == 'width' && !hasWidth)
                                              ? const SizedBox.shrink()
                                              : Semantics(
                                                  label:
                                                      '${labels[c['key']]} ${k == 'width' ? 'จำนวนหลัก' : 'เติมด้านหน้า'}',
                                                  child: TextFormField(
                                                    key: ValueKey(
                                                      '${c['key']}-$k',
                                                    ),
                                                    initialValue:
                                                        k == 'padChar' &&
                                                            (c[k] == null ||
                                                                c[k] == ' ')
                                                        ? ''
                                                        : c[k].toString(),
                                                    textAlign: TextAlign.center,
                                                    keyboardType: k == 'width'
                                                        ? TextInputType.number
                                                        : TextInputType.text,
                                                    maxLength: k == 'padChar'
                                                        ? 1
                                                        : null,
                                                    style: const TextStyle(
                                                      fontSize: 13,
                                                    ),
                                                    decoration:
                                                        const InputDecoration(
                                                          isDense: true,
                                                          counterText: '',
                                                          contentPadding:
                                                              EdgeInsets.symmetric(
                                                                horizontal: 4,
                                                                vertical: 8,
                                                              ),
                                                        ),
                                                    onChanged: (s) => setState(
                                                      () {
                                                        c[k] = k == 'width'
                                                            ? int.tryParse(s) ??
                                                                  -1
                                                            : s;
                                                        if (k == 'padChar' &&
                                                            mode == 'delimiter')
                                                          c['useWidth'] = true;
                                                        if (k == 'width' &&
                                                            mode == 'delimiter')
                                                          c['useWidth'] = true;
                                                      },
                                                    ),
                                                  ),
                                                ),
                                        ),
                                      ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  );
                  final example = panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: const Text('แสดงหัวคอลัมน์'),
                          value: header,
                          onChanged: (v) => setState(() => header = v!),
                        ),
                        Divider(height: 16, thickness: .6, color: border),
                        const Text('ตัวอย่างผลลัพธ์'),
                        const SizedBox(height: 6),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SelectableText(
                            columns.any(
                                  (c) =>
                                      c['width'] < 1 ||
                                      c['width'] > 100 ||
                                      c['spaces'] < 0 ||
                                      c['spaces'] > 30 ||
                                      (c['padChar'] != null &&
                                          (c['padChar'] as String).length != 1),
                                )
                                ? 'ความกว้าง 1–100 และช่องว่าง 0–30'
                                : preview(),
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 13,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'จุดแทนช่องว่าง',
                          style: TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [fields, const SizedBox(height: 16), example],
                  );
                },
              ),
            ],
            if (error.isNotEmpty)
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('ยกเลิก'),
        ),
        FilledButton(
          onPressed: busy ? null : submit,
          child: const Text('บันทึก'),
        ),
      ],
    ),
  );
}
