import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';

class FormPolicyEditor extends StatefulWidget {
  const FormPolicyEditor({super.key, required this.formId, required this.kind});
  final int formId;
  final String kind;
  @override
  State<FormPolicyEditor> createState() => _EditorState();
}

class _EditorState extends State<FormPolicyEditor> {
  final api = ApiClient();
  String get path =>
      '/api/company/form-settings/82002/${widget.formId}/${widget.kind}';
  late Future<dynamic> loading;
  bool inherit = true, busy = false;
  String? pattern;
  Map<String, dynamic> access = {};
  String status = '';
  @override
  void initState() {
    super.initState();
    loading = load();
  }

  Future<dynamic> load() async {
    final data = await api.get(path);
    final setting = data['setting'];
    inherit = setting['useMenu'] == true;
    pattern = setting['patternCode'];
    access = Map<String, dynamic>.from(setting['access'] ?? {});
    return data;
  }

  @override
  void dispose() {
    api.dispose();
    super.dispose();
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      status = '';
    });
    try {
      await api.put(
        path,
        body: {
          'useMenu': inherit,
          if (!inherit && widget.kind == 'approval') 'patternCode': pattern,
          if (!inherit && widget.kind == 'access') 'access': access,
        },
      );
      if (mounted)
        setState(() {
          status = 'บันทึกแล้ว';
          loading = load();
        });
    } catch (_) {
      if (mounted)
        setState(
          () => status = 'บันทึกไม่สำเร็จ กรุณาตรวจสิทธิ์และลองอีกครั้ง',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: loading,
    builder: (_, result) {
      if (result.connectionState != ConnectionState.done)
        return const LinearProgressIndicator();
      if (result.hasError)
        return TextButton(
          onPressed: () => setState(() => loading = load()),
          child: const Text('โหลดอีกครั้ง'),
        );
      final data = result.data;
      final editable = data['canEdit'] == true && !busy;
      final choices = (data['patterns'] as List?) ?? [];
      const actions = {'view': 'ดู', 'edit': 'แก้ไข', 'delete': 'ลบ'};
      const scopes = {
        'SELF': 'ตนเอง',
        'DEPARTMENT': 'แผนก',
        'DIVISION': 'ฝ่าย',
        'ALL': 'ทั้งหมด',
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(data['title'] as String),
          SwitchListTile(
            title: const Text('ใช้ค่าตามเมนู'),
            value: inherit,
            onChanged: editable ? (v) => setState(() => inherit = v) : null,
          ),
          if (!inherit && widget.kind == 'approval')
            DropdownButtonFormField<String>(
              initialValue: choices.any((p) => p['code'] == pattern)
                  ? pattern
                  : null,
              decoration: const InputDecoration(labelText: 'สายอนุมัติ'),
              items: [
                for (final p in choices)
                  DropdownMenuItem(
                    value: p['code'] as String,
                    child: Text(p['name'] as String),
                  ),
              ],
              onChanged: editable ? (v) => setState(() => pattern = v) : null,
            ),
          if (!inherit && widget.kind == 'access')
            for (final a in actions.entries) ...[
              DropdownButtonFormField<String>(
                initialValue: access['${a.key}Scope'] ?? 'SELF',
                decoration: InputDecoration(labelText: 'ขอบเขตการ${a.value}'),
                items: [
                  for (final s in scopes.entries)
                    DropdownMenuItem(value: s.key, child: Text(s.value)),
                ],
                onChanged: editable
                    ? (v) => setState(() => access['${a.key}Scope'] = v)
                    : null,
              ),
              if ((access['${a.key}Scope'] ?? 'SELF') != 'SELF')
                for (final role in const {
                  'Head': 'หัวหน้าแผนก',
                  'Manager': 'ผู้จัดการฝ่าย',
                  'Staff': 'พนักงาน',
                  'ExcludeSupervisorOwned': 'ยกเว้นรายการของผู้บังคับบัญชา',
                }.entries)
                  CheckboxListTile(
                    title: Text(role.value),
                    value:
                        access['${a.key}${role.key}'] ?? (role.key == 'Staff'),
                    onChanged: editable
                        ? (v) =>
                              setState(() => access['${a.key}${role.key}'] = v)
                        : null,
                  ),
            ],
          if (data['canEdit'] == true)
            FilledButton(
              onPressed:
                  !editable ||
                      (!inherit &&
                          widget.kind == 'approval' &&
                          !choices.any((p) => p['code'] == pattern))
                  ? null
                  : () {
                      for (final key in actions.keys) {
                        access.putIfAbsent('${key}Scope', () => 'SELF');
                      }
                      save();
                    },
              child: const Text('บันทึก'),
            ),
          if (status.isNotEmpty) Text(status),
        ],
      );
    },
  );
}
