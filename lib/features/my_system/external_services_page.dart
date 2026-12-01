import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/timed_snack_bar.dart';
import '../company/ocr/business_card_ocr_ui.dart';
import '../support/presentation/widgets/support_workspace_shell.dart';

class ExternalServicesPage extends StatefulWidget {
  const ExternalServicesPage({super.key});
  @override
  State<ExternalServicesPage> createState() => _ExternalServicesPageState();
}

class _ExternalServicesPageState extends State<ExternalServicesPage> {
  final api = ApiClient();
  final search = TextEditingController();
  List<Map<String, dynamic>> rows = [];
  bool loading = true,
      failed = false,
      canCreate = false,
      canEdit = false,
      canDelete = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    api.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final result = await api.get('/api/company/external-services') as Map;
      if (mounted)
        setState(() {
          rows = (result['items'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          canCreate = result['canCreate'] == true;
          canEdit = result['canEdit'] == true;
          canDelete = result['canDelete'] == true;
          loading = false;
          failed = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          loading = false;
          failed = true;
        });
    }
  }

  Future<void> edit([Map<String, dynamic>? row]) async {
    final name = TextEditingController(text: row?['name'] as String? ?? '');
    final url = TextEditingController(text: row?['url'] as String? ?? '');
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text('บริการภายนอก > ${row == null ? 'เพิ่ม' : 'แก้ไข'}'),
        content: SizedBox(
          width: 500,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Divider(thickness: .6),
              const SizedBox(height: 16),
              TextField(
                controller: name,
                style: businessCardOcrUi(dc).inputStyle,
                decoration: ocrInput(dc, 'ชื่อเมนู *'),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: url,
                style: businessCardOcrUi(dc).inputStyle,
                decoration: ocrInput(dc, 'ลิงก์ *').copyWith(hintText: 'https://example.com'),
              ),
              const SizedBox(height: 16),
              const Divider(thickness: .6),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(dc),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () {
              final rawUrl = url.text.trim();
              final hasHttpScheme = RegExp(r'^https?://', caseSensitive: false).hasMatch(rawUrl);
              final hasOtherScheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:(?![0-9]+(?:/|$))').hasMatch(rawUrl);
              final normalizedUrl = hasHttpScheme || hasOtherScheme || rawUrl.isEmpty ? rawUrl : 'http://$rawUrl';
              final uri = Uri.tryParse(normalizedUrl);
              if (name.text.trim().isEmpty ||
                  uri == null ||
                  !['http', 'https'].contains(uri.scheme) ||
                  uri.host.isEmpty ||
                  uri.userInfo.isNotEmpty) {
                showTimedSnackBar(
                  dc,
                  message: 'กรุณาระบุชื่อและลิงก์ HTTP หรือ HTTPS ให้ถูกต้อง',
                  error: true,
                );
                return;
              }
              Navigator.pop(dc, {
                'name': name.text.trim(),
                'url': normalizedUrl,
              });
            },
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );
    name.dispose();
    url.dispose();
    if (result == null || !mounted) return;
    try {
      if (row == null) {
        await api.post('/api/company/external-services', body: result);
      } else {
        await api.put(
          '/api/company/external-services/${row['id']}',
          body: result,
        );
      }
      await load();
      if (mounted)
        showTimedSnackBar(context, message: 'บันทึกบริการภายนอกแล้ว');
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'บันทึกไม่สำเร็จ กรุณาตรวจสอบสิทธิและข้อมูล',
          error: true,
        );
    }
  }

  Future<void> remove(Map<String, dynamic> row) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('ยืนยันการลบ'),
        content: Text('ลบ ${row['name']} หรือไม่?'),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(dc, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dc, true),
            child: const Text('ลบ'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await api.delete('/api/company/external-services/${row['id']}');
      await load();
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'ลบไม่สำเร็จ กรุณาตรวจสอบสิทธิ',
          error: true,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = rows
        .where(
          (e) => '${e['name']} ${e['url']}'.toLowerCase().contains(
            search.text.trim().toLowerCase(),
          ),
        )
        .toList();
    return SupportWorkspaceShell(
      menuScope: WorkspaceMenuScope.company,
      pageTitle: 'บริการภายนอก',
      activeMenu: '10013',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WorkspaceSectionCard(
              child: Row(
                children: [
                  const Expanded(
                    child: WorkspacePageTitle(
                      title: 'บริการภายนอก',
                      favoriteKey: '10013',
                    ),
                  ),
                  if (canCreate)
                    FilledButton.icon(
                      onPressed: () => edit(),
                      icon: const Icon(Icons.add),
                      label: const Text('เพิ่ม'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            WorkspaceSectionCard(
              child: TextField(
                controller: search,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  labelText: 'ค้นหาชื่อเมนูหรือลิงก์',
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: WorkspaceSectionCard(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : failed
                    ? Center(
                        child: TextButton(
                          onPressed: load,
                          child: const Text(
                            'โหลดข้อมูลไม่สำเร็จ กดเพื่อลองอีกครั้ง',
                          ),
                        ),
                      )
                    : filtered.isEmpty
                    ? const Center(child: Text('ไม่พบข้อมูล'))
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, thickness: .6),
                        itemBuilder: (context, i) {
                          final row = filtered[i];
                          return ListTile(
                            title: Text('${row['name']}'),
                            subtitle: Text('${row['url']}'),
                            trailing: Wrap(
                              children: [
                                IconButton(
                                  tooltip: 'เปิดลิงก์',
                                  onPressed: () => launchUrl(
                                    Uri.parse(row['url'] as String),
                                    mode: LaunchMode.externalApplication,
                                  ),
                                  icon: const Icon(Icons.open_in_new),
                                ),
                                if (canEdit)
                                  IconButton(
                                    tooltip: 'แก้ไข',
                                    onPressed: () => edit(row),
                                    icon: const Icon(Icons.edit_outlined),
                                  ),
                                if (canDelete)
                                  IconButton(
                                    tooltip: 'ลบ',
                                    onPressed: () => remove(row),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
