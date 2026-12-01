import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/widgets/timed_snack_bar.dart';
import '../company/ocr/business_card_ocr_ui.dart';

/// Document-neutral selection UI; its caller supplies employees and history.
class ApprovalManualSelectionDialog extends StatefulWidget {
  const ApprovalManualSelectionDialog({
    super.key,
    required this.documentNumber,
    required this.employees,
    required this.history,
    this.historySummary,
    this.onConfirmedHistory,
  });
  final String documentNumber;
  final List<Map> employees;
  final List<Map> history;

  /// Formats document-specific information without coupling the dialog to a
  /// particular document or API payload.
  final String Function(Map)? historySummary;
  final VoidCallback? onConfirmedHistory;

  @override
  State<ApprovalManualSelectionDialog> createState() =>
      _ApprovalManualSelectionDialogState();
}

class _ApprovalManualSelectionDialogState
    extends State<ApprovalManualSelectionDialog> {
  final selected = <int>[];
  String department = '', search = '';

  @override
  void initState() {
    super.initState();
    final departments = widget.employees
        .map((item) => '${item['department'] ?? ''}')
        .where((name) => name.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (departments.isNotEmpty) department = departments.first;
  }

  Map? employee(int id) {
    for (final item in widget.employees) {
      if (item['employeeId'] == id) return item;
    }
    return null;
  }

  String name(Map item) {
    final nick = '${item['nickname'] ?? ''}'.trim();
    return '${item['name'] ?? ''}${nick.isEmpty ? '' : ' ($nick)'}';
  }

  String date(Map item) {
    final parsed = DateTime.tryParse('${item['date'] ?? ''}');
    return parsed == null ? '-' : DateFormat('dd/MM/yyyy').format(parsed);
  }

  Future<void> useHistory(Map record) async {
    final rows = (record['recipients'] as List? ?? []).cast<Map>();
    final ids = rows.map((x) => (x['employeeId'] as num).toInt()).toList();
    if (ids.isEmpty ||
        ids.toSet().length != ids.length ||
        ids.any((id) => employee(id) == null)) {
      if (mounted) {
        showTimedSnackBar(
          context,
          message: 'ผู้อนุมัติในประวัติบางคนไม่พร้อมใช้งาน กรุณาเลือกใหม่',
          error: true,
        );
      }
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('ยืนยันใช้ลำดับเดิม'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(thickness: .6),
            const SizedBox(height: 12),
            Text(widget.onConfirmedHistory == null
                ? 'ต้องการใช้ลำดับจากเอกสาร ${record['number']} หรือไม่'
                : 'ต้องการใช้ลำดับจากเอกสาร ${record['number']} และส่งขออนุมัติเอกสาร ${widget.documentNumber} หรือไม่'),
            const SizedBox(height: 12),
            const Divider(thickness: .6),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('ยืนยัน'),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      if (widget.onConfirmedHistory != null) {
        widget.onConfirmedHistory!();
        Navigator.pop(context, ids);
        return;
      }
      setState(() {
        selected
          ..clear()
          ..addAll(ids);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final departments =
        widget.employees
            .map((x) => '${x['department'] ?? ''}')
            .where((x) => x.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final filtered = widget.employees
        .where(
          (e) =>
              (department.isEmpty || e['department'] == department) &&
              name(e).toLowerCase().contains(search.toLowerCase()),
        )
        .toList();
    return AlertDialog(
      title: Text('เลือกผู้อนุมัติ · ${widget.documentNumber}'),
      content: SizedBox(
        width: 1100,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Divider(thickness: .6),
            Flexible(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 700;
                  final chooser = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'เลือกผู้อนุมัติสำหรับเอกสารนี้',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: department,
                        decoration: ocrInput(context, 'แผนก'),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('ทุกแผนก'),
                          ),
                          for (final d in departments)
                            DropdownMenuItem(value: d, child: Text(d)),
                        ],
                        onChanged: (v) => setState(() => department = v ?? ''),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        decoration: ocrInput(context, 'ค้นหาพนักงาน', icon: Icons.search),
                        onChanged: (v) => setState(() => search = v),
                      ),
                      const SizedBox(height: 10),
                      for (final e in filtered)
                        ...[
                        ListTile(
                          dense: true,
                          title: Text(name(e)),
                          subtitle: Text('${e['department'] ?? ''}'),
                          trailing: TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: businessCardOcrUi(context).primaryColor,
                            ),
                            onPressed: selected.contains(e['employeeId'])
                                ? null
                                : () => setState(
                                    () => selected.add(
                                      (e['employeeId'] as num).toInt(),
                                    ),
                                  ),
                            child: Text(
                              selected.contains(e['employeeId'])
                                  ? 'เลือกแล้ว'
                                  : 'เลือก',
                            ),
                          ),
                        ),
                        const Divider(thickness: .6, height: 1),
                        ],
                      const SizedBox(height: 16),
                      const Divider(thickness: .6),
                      const SizedBox(height: 8),
                      Text('ลำดับที่เลือก · ${selected.length} คน'),
                      for (var i = 0; i < selected.length; i++)
                        ...[
                        ListTile(
                          dense: true,
                          leading: Text('${i + 1}'),
                          title: Text(name(employee(selected[i])!)),
                          trailing: Wrap(
                            children: [
                              IconButton(
                                tooltip: 'เลื่อนขึ้น',
                                onPressed: i == 0
                                    ? null
                                    : () => setState(() {
                                        final x = selected.removeAt(i);
                                        selected.insert(i - 1, x);
                                      }),
                                icon: const Icon(Icons.arrow_upward),
                              ),
                              IconButton(
                                tooltip: 'เลื่อนลง',
                                onPressed: i == selected.length - 1
                                    ? null
                                    : () => setState(() {
                                        final x = selected.removeAt(i);
                                        selected.insert(i + 1, x);
                                      }),
                                icon: const Icon(Icons.arrow_downward),
                              ),
                              IconButton(
                                tooltip: 'นำออก',
                                onPressed: () =>
                                    setState(() => selected.removeAt(i)),
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                        ),
                        const Divider(thickness: .6, height: 1),
                        ],
                    ],
                  );
                  final recent = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'ลำดับที่เคยใช้ 10 ครั้งล่าสุด',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      if (widget.history.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text('ยังไม่มีประวัติที่บันทึกไว้'),
                        ),
                      for (final h in widget.history) ...[
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(child: Text(
                                      '${h['number']} · ${date(h)}',
                                      style: const TextStyle(fontWeight: FontWeight.bold),
                                    )),
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        foregroundColor: businessCardOcrUi(context).primaryColor,
                                      ),
                                      onPressed: h['reusable'] == false ? null : () => useHistory(h),
                                      child: const Text('ใช้ลำดับนี้'),
                                    ),
                                  ],
                                ),
                                if (widget.historySummary != null)
                                  Text(widget.historySummary!(h)),
                                for (final item
                                    in (h['recipients'] as List? ?? [])
                                        .cast<Map>())
                                  Text('${item['step']}. ${name(item)}'),
                                if (h['reusable'] == false)
                                  const Text('ลำดับนี้มีเงื่อนไขตามตำแหน่ง กรุณาเลือกผู้อนุมัติสำหรับรายการใหม่'),
                              ],
                            ),
                          ),
                        ),
                        const Divider(thickness: .6, height: 1),
                      ],
                    ],
                  );
                  return SingleChildScrollView(
                    child: compact
                        ? Column(
                            children: [
                              chooser,
                              const SizedBox(height: 18),
                              recent,
                            ],
                          )
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: chooser),
                              const SizedBox(width: 24),
                              Expanded(child: recent),
                            ],
                          ),
                  );
                },
              ),
            ),
            const Divider(thickness: .6),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('ยกเลิก'),
        ),
        FilledButton(
          onPressed: selected.isEmpty
              ? null
              : () => Navigator.pop(context, List<int>.of(selected)),
          child: const Text('เลือกลำดับ'),
        ),
      ],
    );
  }
}
