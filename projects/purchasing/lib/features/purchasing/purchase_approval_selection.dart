import 'package:flutter/material.dart';

class PurchaseApprovalSelection extends StatefulWidget {
  const PurchaseApprovalSelection({super.key, required this.employees});
  final List<Map> employees;
  @override
  State<PurchaseApprovalSelection> createState() =>
      _PurchaseApprovalSelectionState();
}

class _PurchaseApprovalSelectionState extends State<PurchaseApprovalSelection> {
  final selected = <int>[];
  String query = '', department = '';
  @override
  Widget build(BuildContext context) {
    final departments =
        widget.employees
            .map((e) => '${e['department'] ?? ''}')
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final filtered = widget.employees
        .where(
          (e) =>
              (department.isEmpty || e['department'] == department) &&
              '${e['name']} ${e['nickname']} ${e['department']}'
                  .toLowerCase()
                  .contains(query.toLowerCase()),
        )
        .toList();
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 650),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              const Text(
                'เลือกผู้อนุมัติตามลำดับ',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const Divider(),
              DropdownButtonFormField<String>(
                initialValue: department,
                decoration: const InputDecoration(
                  labelText: 'แผนก',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(value: '', child: Text('ทุกแผนก')),
                  for (final d in departments)
                    DropdownMenuItem(value: d, child: Text(d)),
                ],
                onChanged: (v) => setState(() => department = v ?? ''),
              ),
              const SizedBox(height: 12),
              TextField(
                decoration: const InputDecoration(
                  labelText: 'ค้นหาพนักงาน',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) => setState(() => query = v),
              ),
              if (selected.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'เลือกแล้ว ${selected.length} คน ตามลำดับที่เลือก',
                  ),
                ),
              Expanded(
                child: ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final e = filtered[i];
                    final id = (e['employeeId'] as num).toInt();
                    final n = selected.indexOf(id);
                    return CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: n >= 0,
                      title: Text(
                        '${e['name'] ?? '-'}  ${e['department'] ?? ''}',
                      ),
                      subtitle: n < 0 ? null : Text('ลำดับที่ ${n + 1}'),
                      onChanged: (value) => setState(
                        () => value == true
                            ? selected.add(id)
                            : selected.remove(id),
                      ),
                    );
                  },
                ),
              ),
              const Divider(),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('ปิด'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: selected.isEmpty
                        ? null
                        : () => Navigator.pop(context, selected),
                    child: const Text('เลือก'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
