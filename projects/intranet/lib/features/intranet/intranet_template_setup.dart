import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'intranet_feature_host.dart';
import 'intranet_template_preview_stub.dart'
    if (dart.library.html) 'intranet_template_preview_web.dart';

class IntranetTemplateSetup extends StatefulWidget {
  const IntranetTemplateSetup({super.key, required this.canEdit, required this.api, this.onTemplatesChanged});
  final bool canEdit;
  final JsonApiClient api;
  final VoidCallback? onTemplatesChanged;

  @override
  State<IntranetTemplateSetup> createState() => _IntranetTemplateSetupState();
}

class _IntranetTemplateSetupState extends State<IntranetTemplateSetup>
    with AutomaticKeepAliveClientMixin {
  final Map<int, (String, String)> _files = {};
  final Map<int, String> _saved = {};
  final Set<int> _savedOriginal = {};
  final Set<int> _importing = {};
  final Set<int> _previewing = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await widget.api.get('/api/intranet-public/templates');
      if (!mounted || result is! List) return;
      setState(() {
        _saved.clear();
        _savedOriginal.clear();
        for (final item in result.whereType<Map>()) {
          if (item['slot'] is int && item['fileName'] is String) {
            _saved[item['slot'] as int] = item['fileName'] as String;
            if (item['hasOriginal'] == true) _savedOriginal.add(item['slot'] as int);
          }
        }
      });
    } catch (_) {
      if (mounted) showIntranetMessage(context, message: 'โหลดรายการต้นแบบไม่สำเร็จ', error: true);
    }
  }

  Future<void> _import(int slot) async {
    final file = _files[slot];
    if (file == null || _importing.contains(slot)) return;
    setState(() {
      _importing.add(slot);
    });
    try {
      await widget.api.post('/api/intranet-public/templates/$slot/import',
          body: {'fileName': file.$1, 'html': file.$2});
      if (!mounted) return;
      setState(() {
        _saved[slot] = file.$1;
        _savedOriginal.add(slot);
        if (_files[slot] == file) _files.remove(slot);
      });
      widget.onTemplatesChanged?.call();
      showIntranetMessage(context, message: 'นำเข้าต้นแบบที่ $slot สำเร็จ');
    } catch (e) {
      if (mounted) showIntranetMessage(context, message: 'นำเข้าไม่สำเร็จ: $e', error: true);
    } finally {
      if (mounted) setState(() => _importing.remove(slot));
    }
  }

  Future<void> _preview(int slot) async {
    if (_previewing.contains(slot)) return;
    setState(() => _previewing.add(slot));
    try {
      final result = await widget.api.post(
        '/api/intranet-public/templates/$slot/latest',
      );
      if (!mounted) return;
      if (result is! Map || result['html'] is! String) {
        throw const FormatException('ข้อมูลตัวอย่างไม่ถูกต้อง');
      }
      await _showHtml(slot, result['html'] as String);
    } catch (_) {
      if (mounted) showIntranetMessage(context,
          message: 'เปิดตัวอย่างต้นแบบไม่สำเร็จ กรุณาลองอีกครั้ง', error: true);
    } finally {
      if (mounted) setState(() => _previewing.remove(slot));
    }
  }

  Future<void> _showHtml(int slot, String source, {bool original = false}) =>
      showDialog<void>(context: context, builder: (dialog) => Dialog.fullscreen(
        child: Column(children: [
          Row(children: [
            Expanded(child: Padding(padding: const EdgeInsets.all(16), child: Text(original ? 'ไฟล์ต้นแบบเดิม $slot' : 'ตัวอย่างต้นแบบ $slot (ยังไม่เชื่อมข้อมูลจริง)'))),
            OutlinedButton(onPressed: () => Navigator.pop(dialog), child: const Text('ปิด')),
            const SizedBox(width: 12),
          ]),
          Expanded(child: IntranetTemplatePreview(html: source, original: original)),
        ]),
      ));

  Future<void> _previewOriginal(int slot) async {
    final pending = _files[slot];
    if (pending != null) {
      await _showHtml(slot, pending.$2, original: true);
      return;
    }
    if (!_savedOriginal.contains(slot) || _previewing.contains(slot)) return;
    setState(() => _previewing.add(slot));
    try {
      final result = await widget.api.get('/api/intranet-public/templates/$slot/original');
      if (!mounted) return;
      if (result is! Map || result['html'] is! String) throw const FormatException();
      await _showHtml(slot, result['html'] as String, original: true);
    } catch (_) {
      if (mounted) showIntranetMessage(context, message: 'เปิดไฟล์ต้นฉบับไม่สำเร็จ กรุณาลองอีกครั้ง', error: true);
    } finally {
      if (mounted) setState(() => _previewing.remove(slot));
    }
  }

  Future<void> _remove(int slot) async {
    final name = _saved[slot];
    if (name == null) return;
    final color = Theme.of(context).colorScheme.error;
    final confirmed = await showDialog<bool>(context: context, builder: (dialog) => Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4), side: BorderSide(color: color)),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: Padding(
        padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [Icon(Icons.delete_outline, color: color), const SizedBox(width: 8), Text('ยืนยันยกเลิกต้นแบบ', style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.bold))]),
          const SizedBox(height: 16),
          Container(padding: const EdgeInsets.all(12), color: color.withValues(alpha: .1), child: Text('แบบที่ $slot: $name', style: TextStyle(color: color))),
          const SizedBox(height: 16),
          const Text('ลบต้นแบบและไฟล์ที่นำเข้าของรายการนี้ทั้งหมด โดยไม่สามารถเรียกคืนได้'),
          const Divider(height: 32),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('ยกเลิก')), const SizedBox(width: 8), FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Theme.of(context).colorScheme.onError), onPressed: () => Navigator.pop(dialog, true), icon: const Icon(Icons.delete_outline), label: const Text('ยกเลิกต้นแบบ'))]),
        ]),
      )),
    ));
    if (confirmed != true || !mounted) return;
    setState(() => _importing.add(slot));
    try {
      await widget.api.delete('/api/intranet-public/templates/$slot');
      if (!mounted) return;
      setState(() { _saved.remove(slot); _savedOriginal.remove(slot); _files.remove(slot); });
      widget.onTemplatesChanged?.call();
      showIntranetMessage(context, message: 'ยกเลิกต้นแบบแบบที่ $slot แล้ว');
    } catch (error) {
      final inUse = error.toString().contains('ต้นแบบนี้ยังใช้ในฉบับร่างหรือฉบับเผยแพร่');
      if (mounted) showIntranetMessage(context, message: inUse
          ? 'ต้นแบบนี้ยังใช้ในฉบับร่างหรือฉบับเผยแพร่ กรุณาเปลี่ยนรูปแบบและบันทึกก่อน'
          : 'ยกเลิกต้นแบบไม่สำเร็จ กรุณาตรวจสอบระบบหรือโหลดรายการใหม่แล้วลองอีกครั้ง', error: true);
    } finally {
      if (mounted) setState(() => _importing.remove(slot));
    }
  }

  @override
  bool get wantKeepAlive => true;

  Future<void> _pick(int slot) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['html', 'htm'],
      withData: true,
    );
    if (!mounted || result == null || result.files.isEmpty) return;
    final file = result.files.single;
    if (file.bytes == null || file.bytes!.length > 2 * 1024 * 1024) {
      showIntranetMessage(context, message: 'กรุณาเลือกไฟล์ HTML ขนาดไม่เกิน 2 MB', error: true);
      return;
    }
    try {
      final source = utf8.decode(file.bytes!);
      setState(() {
        _files[slot] = (file.name, source);
      });
    } on FormatException {
      if (!mounted) return;
      showIntranetMessage(context, message: 'กรุณาใช้ไฟล์ HTML ที่บันทึกแบบ UTF-8', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text('กำหนดต้นแบบ', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('เลือกไฟล์ HTML แล้วกดยืนยันนำเข้าเพื่อเก็บต้นแบบบน Server ตัวอย่างยังไม่เชื่อมข้อมูลจริง'),
        const SizedBox(height: 12),
        for (var slot = 1; slot <= 10; slot++) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(width: 80, child: Text('แบบที่ $slot')),
                  SizedBox(width: 240, child: Text(_files[slot]?.$1 ?? _saved[slot] ?? 'ยังไม่ได้เลือกไฟล์')),
                  OutlinedButton.icon(
                    onPressed: widget.canEdit && !_importing.contains(slot) && !_previewing.contains(slot) ? () => _pick(slot) : null,
                    icon: const Icon(Icons.upload_file),
                    label: const Text('เลือกไฟล์ HTML'),
                  ),
                  OutlinedButton(
                    onPressed: (_files.containsKey(slot) || _savedOriginal.contains(slot)) && !_importing.contains(slot) && !_previewing.contains(slot) ? () => _previewOriginal(slot) : null,
                    child: const Text('ดูไฟล์ต้นฉบับ'),
                  ),
                  OutlinedButton(
                    onPressed: widget.canEdit && _files[slot] != null && !_importing.contains(slot) && !_previewing.contains(slot) ? () => _import(slot) : null,
                    child: Text(_importing.contains(slot) ? 'กำลังนำเข้า...' : 'ยืนยันนำเข้า'),
                  ),
                  if (_importing.contains(slot) && _files.containsKey(slot))
                    const SizedBox(
                      width: 160,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('กำลังนำเข้าต้นแบบ'),
                          SizedBox(height: 6),
                          LinearProgressIndicator(),
                        ],
                      ),
                    ),
                  OutlinedButton(
                    onPressed: _saved.containsKey(slot) && !_importing.contains(slot) && !_previewing.contains(slot) ? () => _preview(slot) : null,
                    child: Text(_previewing.contains(slot) ? 'กำลังโหลด...' : 'ดูตัวอย่าง'),
                  ),
                  if (_saved.containsKey(slot))
                    OutlinedButton.icon(
                      onPressed: widget.canEdit && !_importing.contains(slot) && !_previewing.contains(slot) ? () => _remove(slot) : null,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('ยกเลิกต้นแบบ'),
                    ),
                  if (_saved.containsKey(slot) && !_savedOriginal.contains(slot) && !_files.containsKey(slot))
                    const Text('ต้นแบบเดิมไม่มีไฟล์ต้นฉบับ กรุณาเลือกไฟล์และนำเข้าอีกครั้ง'),
                ],
              ),
            ),
          ),
          if (slot < 10)
            Divider(
              height: 1,
              thickness: 0.6,
              color: Theme.of(context).dividerColor,
            ),
        ],
      ],
    );
  }
}
