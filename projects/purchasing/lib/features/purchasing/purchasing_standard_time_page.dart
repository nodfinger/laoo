import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'purchasing_feature_host.dart';

class PurchasingStandardTimePage extends StatefulWidget {
  const PurchasingStandardTimePage({
    super.key,
    required this.api,
    required this.employees,
    required this.departmentIds,
    required this.canEdit,
    required this.ready,
  });
  final JsonApiClient api;
  final List<Map<String, dynamic>> employees;
  final Set<int> departmentIds;
  final bool canEdit, ready;
  @override
  State<PurchasingStandardTimePage> createState() =>
      _PurchasingStandardTimePageState();
}

class _PurchasingStandardTimePageState
    extends State<PurchasingStandardTimePage> {
  static const stages = {
    'receive': 'รับงาน',
    'assign': 'กำหนดผู้รับผิดชอบ',
    'start': 'เริ่มงาน',
    'close': 'ปิดงาน',
  };
  final total = TextEditingController();
  final stageValues = <String, TextEditingController>{
    for (final key in stages.keys) key: TextEditingController(),
  };
  final stageUnits = <String, String>{
    for (final key in stages.keys) key: 'hour',
  };
  final employeeValues = <int, TextEditingController>{};
  final employeeUnits = <int, String>{};
  String totalUnit = 'hour';
  bool loading = true, saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final response =
          await widget.api.get('/api/purchasing/standard-time') as Map;
      final data = response['settings'] as Map?;
      if (data != null) {
        final t = data['total'] as Map;
        total.text = t['value']?.toString() ?? '';
        totalUnit = t['unit'] as String;
        final allStages = data['stages'] as Map;
        for (final key in stages.keys) {
          final d = allStages[key] as Map;
          stageValues[key]!.text = d['value']?.toString() ?? '';
          stageUnits[key] = d['unit'] as String;
        }
        for (final entry in data['employees'] as List) {
          final item = entry as Map;
          final id = (item['employeeId'] as num).toInt();
          final d = item['duration'] as Map;
          employeeValues[id] = TextEditingController(
            text: d['value']?.toString() ?? '',
          );
          employeeUnits[id] = d['unit'] as String;
        }
      }
      if (mounted)
        setState(() {
          loading = false;
          error = null;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          loading = false;
          error = 'โหลดเวลามาตรฐานไม่สำเร็จ กรุณาลองใหม่';
        });
    }
  }

  @override
  void dispose() {
    total.dispose();
    for (final c in stageValues.values) {
      c.dispose();
    }
    for (final c in employeeValues.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool valid(TextEditingController c) {
    if (c.text.trim().isEmpty) return true;
    final value = num.tryParse(c.text.trim());
    return value != null && value.isFinite && value >= 0 && value <= 1000000;
  }

  Map<String, dynamic> duration(TextEditingController c, String unit) => {
    'value': num.tryParse(c.text.trim()),
    'unit': unit,
  };
  List<Map<String, dynamic>> get staff => widget.employees
      .where(
        (e) =>
            widget.departmentIds.contains((e['departmentId'] as num?)?.toInt()),
      )
      .toList();

  Future<void> save() async {
    if (![
      total,
      ...stageValues.values,
      ...staff.map((e) => employeeValues[(e['id'] as num).toInt()]!),
    ].every(valid)) {
      showPurchasingMessage(
        context,
        message: 'ระบุเวลาเป็นตัวเลขตั้งแต่ 0 ถึง 1,000,000',
        error: true,
      );
      return;
    }
    setState(() => saving = true);
    try {
      await widget.api.put(
        '/api/purchasing/standard-time',
        body: {
          'total': duration(total, totalUnit),
          'stages': {
            for (final key in stages.keys)
              key: duration(stageValues[key]!, stageUnits[key]!),
          },
          'employees': [
            for (final e in staff)
              if (employeeValues[(e['id'] as num).toInt()]!.text
                  .trim()
                  .isNotEmpty)
                {
                  'employeeId': e['id'],
                  'duration': duration(
                    employeeValues[(e['id'] as num).toInt()]!,
                    employeeUnits[(e['id'] as num).toInt()] ?? totalUnit,
                  ),
                },
          ],
        },
      );
      if (mounted) {
        showPurchasingMessage(context, message: 'บันทึกเวลามาตรฐานแล้ว');
      }
    } catch (_) {
      if (mounted) {
        showPurchasingMessage(
          context,
          message: 'บันทึกไม่สำเร็จ กรุณาตรวจสอบข้อมูลและลองใหม่',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget durationRow(
    String label,
    TextEditingController controller,
    String unit,
    ValueChanged<String> changed, {
    bool minutes = false,
    String? hint,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final controls = Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  enabled: widget.canEdit && !saving,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(hintText: hint ?? 'ระบุเวลา'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 120,
                child: DropdownButtonFormField<String>(
                  value: unit,
                  isExpanded: true,
                  items: [
                    if (minutes)
                      const DropdownMenuItem(
                        value: 'minute',
                        child: Text('นาที'),
                      ),
                    const DropdownMenuItem(
                      value: 'hour',
                      child: Text('ชั่วโมง'),
                    ),
                    const DropdownMenuItem(value: 'day', child: Text('วัน')),
                  ],
                  onChanged: !widget.canEdit || saving
                      ? null
                      : (v) {
                          if (v != null) setState(() => changed(v));
                        },
                ),
              ),
            ],
          );
          if (constraints.maxWidth < 520)
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(label), const SizedBox(height: 6), controls],
            );
          return Row(
            children: [
              Expanded(child: Text(label)),
              SizedBox(width: 300, child: controls),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.ready || loading)
      return const Center(child: CircularProgressIndicator());
    if (error != null)
      return Card(
        child: ListTile(
          title: Text(error!),
          trailing: TextButton(
            onPressed: () {
              setState(() => loading = true);
              load();
            },
            child: const Text('ลองใหม่'),
          ),
        ),
      );
    for (final e in staff) {
      final id = (e['id'] as num).toInt();
      employeeValues.putIfAbsent(id, TextEditingController.new);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('เวลามาตรฐานรวมทั้งงาน'),
                const Divider(),
                durationRow(
                  'เวลามาตรฐานรวม',
                  total,
                  totalUnit,
                  (v) => totalUnit = v,
                ),
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('เวลามาตรฐานแต่ละสถานะ'),
                const Divider(),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 1000
                        ? 4
                        : constraints.maxWidth >= 540
                        ? 2
                        : 1;
                    final width =
                        (constraints.maxWidth - 12 * (columns - 1)) / columns;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        for (final entry in stages.entries)
                          SizedBox(
                            width: width,
                            child: durationRow(
                              entry.value,
                              stageValues[entry.key]!,
                              stageUnits[entry.key]!,
                              (v) => stageUnits[entry.key] = v,
                              minutes: true,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        Card(
          child: ExpansionTile(
            title: const Text('กำหนดเวลารายพนักงาน'),
            initiallyExpanded: true,
            childrenPadding: const EdgeInsets.all(16),
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('ใช้ค่าส่วนกลางเมื่อไม่ได้กำหนดรายบุคคล'),
              ),
              if (staff.isEmpty)
                const ListTile(
                  title: Text('ไม่พบพนักงานในแผนกที่รับผิดชอบหลัก'),
                ),
              for (final (index, e) in staff.indexed) ...[
                if (index > 0) const Divider(height: 1),
                durationRow(
                  '${e['name']} · ${e['department']}',
                  employeeValues[(e['id'] as num).toInt()]!,
                  employeeUnits[(e['id'] as num).toInt()] ?? totalUnit,
                  (v) => employeeUnits[(e['id'] as num).toInt()] = v,
                  hint: total.text.isEmpty
                      ? 'ใช้ค่าส่วนกลาง'
                      : 'ส่วนกลาง ${total.text} ${totalUnit == 'hour' ? 'ชั่วโมง' : 'วัน'}',
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: widget.canEdit && !saving ? save : null,
            icon: const Icon(Icons.save_outlined),
            label: const Text('บันทึก'),
          ),
        ),
      ],
    );
  }
}
