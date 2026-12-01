import 'package:flutter/material.dart';
import '../../../../core/api/api_client.dart';
import '../../../../core/api/api_exception.dart';
import '../../../company/ocr/business_card_ocr_ui.dart';

class SeniorSupervisorDialog extends StatefulWidget {
  const SeniorSupervisorDialog({super.key});

  @override
  State<SeniorSupervisorDialog> createState() => _SeniorSupervisorDialogState();
}

class _SeniorSupervisorDialogState extends State<SeniorSupervisorDialog> {
  final api = ApiClient();
  List<Map<String, dynamic>> employees = [];
  bool loading = true;
  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    api.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final result = await api.get('/api/company/organization-supervisors/senior-tree');
      if (!mounted) return;
      setState(() {
        employees = (result as List).map((item) => Map<String, dynamic>.from(item as Map)).toList();
        loading = false;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() { loading = false; error = e is ApiException ? e.message : 'โหลดข้อมูลไม่สำเร็จ'; });
    }
  }

  String label(Map<String, dynamic> employee) {
    final nickname = '${employee['nickname'] ?? ''}'.trim();
    return '${employee['name']}${nickname.isEmpty ? '' : ' ($nickname)'}';
  }

  Future<void> assign(Map<String, dynamic> parent) async {
    final level = '${parent['level']}'.toUpperCase() == 'R1' ? 'R2' : 'R3';
    final candidates = employees.where((employee) =>
        '${employee['level']}'.toUpperCase() == level && employee['parentId'] == null).toList();
    final selected = await showDialog<int>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('เลือกพนักงานระดับ $level'),
        content: SizedBox(
          width: 500,
          height: 360,
          child: Column(children: [
            const Divider(height: 1, thickness: .6),
            const SizedBox(height: 12),
            Expanded(
              child: candidates.isEmpty
                  ? const Center(child: Text('ไม่มีพนักงานที่ยังไม่ได้กำหนดสาย'))
                  : ListView.builder(
                      itemCount: candidates.length,
                      itemBuilder: (_, index) => Column(children: [
                        ListTile(
                          title: Text(label(candidates[index])),
                          onTap: () => Navigator.pop(dialog, (candidates[index]['id'] as num).toInt()),
                        ),
                        const Divider(height: 1, thickness: .6),
                      ]),
                    ),
            ),
            const SizedBox(height: 12),
            const Divider(height: 1, thickness: .6),
          ]),
        ),
        actions: [OutlinedButton(onPressed: () => Navigator.pop(dialog), child: const Text('ปิด'))],
      ),
    );
    if (selected != null && mounted) await save(selected, (parent['id'] as num).toInt());
  }

  Future<void> save(int employeeId, int? parentId) async {
    setState(() => saving = true);
    try {
      await api.put('/api/company/organization-supervisors/senior-tree/$employeeId',
          body: {'supervisorEmployeeId': parentId});
      await load();
    } catch (e) {
      if (mounted) setState(() => error = e is ApiException ? e.message : 'บันทึกไม่สำเร็จ');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget node(Map<String, dynamic> employee) {
    final id = (employee['id'] as num).toInt();
    final level = '${employee['level']}'.toUpperCase();
    final children = employees.where((candidate) => candidate['parentId'] == id).toList();
    return ExpansionTile(
      title: Text('${label(employee)} · $level'),
      trailing: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (level == 'R1' || level == 'R2')
          TextButton(onPressed: saving ? null : () => assign(employee), child: const Text('เพิ่มผู้ใต้บังคับบัญชา')),
        if (employee['parentId'] != null)
          IconButton(tooltip: 'นำออกจากสาย', onPressed: saving ? null : () => save(id, null), icon: const Icon(Icons.close)),
        const Icon(Icons.expand_more),
      ]),
      children: [for (final child in children) Padding(padding: const EdgeInsets.only(left: 24), child: node(child))],
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('ผู้บังคับบัญชาระดับสูง'),
    content: SizedBox(
      width: 720,
      height: 480,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Divider(thickness: .6),
        const SizedBox(height: 12),
        Text('เลือก R1 เพื่อเพิ่ม R2 และเลือก R2 เพื่อเพิ่ม R3', style: TextStyle(color: businessCardOcrUi(context).primaryColor)),
        if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        Expanded(child: loading
            ? const Center(child: CircularProgressIndicator())
            : employees.every((item) => '${item['level']}'.toUpperCase() != 'R1')
                ? const Center(child: Text('ไม่พบพนักงานระดับ R1'))
                : ListView(children: [
                for (final employee in employees.where((item) => '${item['level']}'.toUpperCase() == 'R1')) ...[
                  node(employee),
                  const Divider(height: 1, thickness: .6),
                ],
              ])),
        const Divider(thickness: .6),
      ]),
    ),
    actions: [OutlinedButton(onPressed: saving ? null : () => Navigator.pop(context), child: const Text('ปิด'))],
  );
}
