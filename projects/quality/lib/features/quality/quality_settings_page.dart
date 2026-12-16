import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';

import 'quality_feature_host.dart';

class QualitySettingsPage extends StatefulWidget {
  const QualitySettingsPage({super.key});

  @override
  State<QualitySettingsPage> createState() => _QualitySettingsPageState();
}

class _QualitySettingsPageState extends State<QualitySettingsPage> {
  late final JsonApiClient api = createQualityApiClient();
  bool loading = true;
  bool saving = false;
  bool canEdit = false;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() { loading = true; error = null; });
    try {
      final result = await api.get('/api/company/quality/settings/quality-permissions') as Map;
      if (mounted) setState(() { canEdit = result['canEdit'] == true; loading = false; });
    } catch (_) {
      if (mounted) setState(() { error = 'โหลดสิทธิ์ไม่สำเร็จ กรุณาลองใหม่'; loading = false; });
    }
  }

  Future<void> save() async {
    setState(() => saving = true);
    try {
      await api.post('/api/company/quality/settings/quality-save');
      if (mounted) showQualityMessage(context, 'บันทึกเรียบร้อย');
    } catch (_) {
      if (mounted) showQualityMessage(context, 'บันทึกไม่สำเร็จ กรุณาลองใหม่', error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  void dispose() {
    disposeQualityApiClient(api);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => buildQualityWorkspaceShell(
    pageTitle: 'กำหนดค่าระบบ',
    activeMenu: '88001',
    child: ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Card(margin: EdgeInsets.zero, child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(children: [
              Icon(Icons.settings_outlined, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              const Expanded(child: Text('กำหนดค่าระบบ', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
              if (canEdit) FilledButton.icon(
                onPressed: saving ? null : save,
                icon: const Icon(Icons.save_outlined), label: const Text('บันทึก'),
              ),
            ]),
          )),
          if (loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          if (error != null) TextButton(onPressed: load, child: Text(error!)),
        ]),
      ),
    ),
  );
}
