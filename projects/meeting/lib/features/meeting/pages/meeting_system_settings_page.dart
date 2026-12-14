import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/laoo_design_tokens.dart';
import '../../../app/theme/laoo_typography.dart';
import '../../../core/api/api_exception.dart';
import '../../../core/navigation/navigation_menu_repository.dart';
import '../../../core/widgets/auto_dismiss_message.dart';
import '../../support/presentation/widgets/support_workspace_shell.dart';
import '../data/meeting_equipment_request_repository.dart';
import '../meeting_feature_host.dart';
import '../meeting_route_contract.dart';

class MeetingSystemSettingsPage extends StatefulWidget {
  const MeetingSystemSettingsPage({super.key});

  @override
  State<MeetingSystemSettingsPage> createState() =>
      _MeetingSystemSettingsPageState();
}

class _MeetingSystemSettingsPageState extends State<MeetingSystemSettingsPage> {
  final _repository = MeetingEquipmentRequestRepository();
  String _caption = 'กำหนดค่าระบบ Meeting';
  String? _message;
  bool _loading = true;
  bool _saving = false;
  bool _requireReview = false;
  bool _showSubject = false;
  bool _showRequester = false;
  bool _canEdit = false;
  bool _messageIsError = false;
  String _displayLayout = 'light';
  final _images = <String, Uint8List>{};
  final _changedImages = <String>{};

  @override
  void initState() {
    super.initState();
    _loadCaption();
    _load();
  }

  Future<void> _loadCaption() async {
    final value = await NavigationMenuRepository().resolveMenuName(
      menuCode: MeetingMenuCodes.systemSettings,
      routeName: MeetingRouteNames.systemSettings,
      fallback: _caption,
    );
    if (mounted) setState(() => _caption = value);
  }

  Future<void> _load() async {
    try {
      final settings = await _repository.settings();
      if (!mounted) return;
      setState(() {
        _requireReview = settings['requireEquipmentRequestReview'] == true;
        _showSubject = settings['showSubject'] == true;
        _showRequester = settings['showRequester'] == true;
        _displayLayout = settings['displayLayout'] == 'navy' ? 'navy' : 'light';
        for (final layout in ['light', 'navy']) {
          final encoded = settings['${layout}Image'];
          if (encoded is String) _images[layout] = base64Decode(encoded);
        }
        _canEdit = settings['canEdit'] == true;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _messageIsError = true;
        _message = _error(error, 'ไม่สามารถโหลดการตั้งค่า Meeting ได้');
      });
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      String? changed(String key) => _changedImages.contains(key) ? base64Encode(_images[key]!) : null;
      await _repository.saveSettings(_requireReview, showSubject: _showSubject, showRequester: _showRequester, displayLayout: _displayLayout,
        lightImage: changed('light'), navyImage: changed('navy'));
      _changedImages.clear();
      if (!mounted) return;
      setState(() { _messageIsError = false; _message = 'บันทึกการตั้งค่า Meeting แล้ว'; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _messageIsError = true; _message = _error(error, 'บันทึกการตั้งค่าไม่สำเร็จ'); });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _error(Object error, String fallback) => error is ApiException
      ? '${error.message}${error.description == null ? '' : '\n${error.description}'}'
      : '$fallback\n$error';

  Future<void> _pickImage(String layout) async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.custom,
        allowedExtensions: ['jpg','jpeg','png'], withData: true);
      if (result == null || !mounted || _saving) return;
      final bytes = result.files.single.bytes;
      if (bytes == null || bytes.length > 20 * 1024 * 1024 ||
          !(bytes.length >= 8 && (bytes[0] == 137 && bytes[1] == 80 ||
            bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255))) {
        throw const FormatException();
      }
      setState(() { _images[layout] = bytes; _changedImages.add(layout); });
    } catch (_) {
      if (mounted) setState(() { _messageIsError = true; _message = 'เลือกรูป PNG หรือ JPG ขนาดไม่เกิน 20 MB'; });
    }
  }

  Widget _picture(String layout) {
    final bytes = _images[layout];
    return bytes == null
        ? Image.asset('assets/images/meeting-display-$layout.png', package: 'laoo_meeting', fit: BoxFit.contain)
        : Image.memory(bytes, fit: BoxFit.contain);
  }

  void _showPreview(String layout, String title) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [
              const SizedBox(width: 16),
              Expanded(child: Text(title)),
              IconButton(
                tooltip: 'ปิด',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ]),
            Flexible(
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 5,
                child: _picture(layout),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return buildMeetingWorkspaceShell(
      pageTitle: _caption,
      activeMenu: MeetingRouteNames.systemSettings,
      child: Padding(
        padding: const EdgeInsets.all(LaooLayout.cardMargin),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                WorkspaceSectionCard(
                  child: Row(children: [
                    Expanded(child: WorkspacePageTitle(
                      title: _caption,
                      favoriteKey: MeetingMenuCodes.systemSettings,
                    )),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: LaooTypography.buttonHeight,
                      child: FilledButton.icon(
                        onPressed: _loading || _saving || !_canEdit ? null : _save,
                        icon: _saving
                            ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.save_outlined),
                        label: const Text('บันทึก'),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: LaooLayout.cardSpacing),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              WorkspaceSectionCard(child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(children: [
                                    Icon(Icons.inventory_2_outlined, color: primary),
                                    const SizedBox(width: LaooLayout.cardSpacing),
                                    Expanded(child: Text('คำขออุปกรณ์เพิ่มเติม', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                                  ]),
                                  const SizedBox(height: LaooLayout.cardSpacing),
                                  SwitchListTile.adaptive(
                                    contentPadding: EdgeInsets.zero,
                                    controlAffinity: ListTileControlAffinity.leading,
                                    title: const Text('ต้องตรวจสอบก่อนส่งแผนก'),
                                    subtitle: Text(_requireReview
                                        ? 'คำขอใหม่จะรอเจ้าของประชุม, Admin ห้อง หรือ Company Admin ตรวจสอบก่อน'
                                        : 'คำขอใหม่จะส่งถึงแผนกรับผิดชอบทันที'),
                                    value: _requireReview,
                                    onChanged: _saving || !_canEdit ? null : (value) => setState(() => _requireReview = value),
                                  ),
                                  const Divider(color: LaooColors.border),
                                  Text('การเปลี่ยนค่านี้มีผลเฉพาะคำขอที่สร้างใหม่ คำขอเดิมจะใช้ Flow เดิมที่บันทึกไว้', style: Theme.of(context).textTheme.bodySmall),
                                ],
                              )),
                              const SizedBox(height: LaooLayout.cardSpacing),
                              WorkspaceSectionCard(child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(children: [
                                    Icon(Icons.meeting_room_outlined, color: primary),
                                    const SizedBox(width: LaooLayout.cardSpacing),
                                    Expanded(child: Text('จอแสดงสถานะห้องประชุม', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                                  ]),
                                  SwitchListTile.adaptive(
                                    contentPadding: EdgeInsets.zero,
                                    controlAffinity: ListTileControlAffinity.leading,
                                    title: const Text('แสดงชื่อผู้จอง'),
                                    value: _showRequester,
                                    onChanged: _saving || !_canEdit ? null : (value) => setState(() => _showRequester = value),
                                  ),
                                  SwitchListTile.adaptive(
                                    contentPadding: EdgeInsets.zero,
                                    controlAffinity: ListTileControlAffinity.leading,
                                    title: const Text('แสดงหัวข้อประชุม'),
                                    value: _showSubject,
                                    onChanged: _saving || !_canEdit ? null : (value) => setState(() => _showSubject = value),
                                  ),
                                  const SizedBox(height: 12),
                                  const Text('รูปแบบการแสดง'),
                                  const SizedBox(height: 8),
                                  LayoutBuilder(builder: (context, bounds) {
                                    final width = bounds.maxWidth < 580 ? bounds.maxWidth : 280.0;
                                    return Wrap(spacing: 12, runSpacing: 12, children: [
                                      for (final option in [('light', 'แบบที่ 1 · พื้นสว่าง'), ('navy', 'แบบที่ 2 · พื้นน้ำเงิน')])
                                        SizedBox(width: width, child: Card.outlined(
                                          margin: EdgeInsets.zero,
                                          child: InkWell(
                                            onTap: _saving || !_canEdit ? null : () => setState(() => _displayLayout = option.$1),
                                            child: Padding(padding: const EdgeInsets.all(12), child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.stretch,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                InkWell(
                                                  onTap: () => _showPreview(option.$1, option.$2),
                                                  child: _picture(option.$1),
                                                ),
                                                Row(children: [
                                                  Radio<String>(value: option.$1, groupValue: _displayLayout, onChanged: _saving || !_canEdit ? null : (value) => setState(() => _displayLayout = value!)),
                                                  Expanded(child: Text(option.$2)),
                                                ]),
                                                OutlinedButton.icon(
                                                  onPressed: _canEdit && !_saving ? () => _pickImage(option.$1) : null,
                                                  icon: const Icon(Icons.add_photo_alternate_outlined),
                                                  label: const Text('เปลี่ยนรูปพื้นหลัง'),
                                                ),
                                              ],
                                            )),
                                          ),
                                        )),
                                    ]);
                                  }),
                                ],
                              )),
                            ],
                          ),
                        ),
                ),
              ],
            ),
            if (_message != null)
              AutoDismissMessage(
                message: _message!,
                error: _messageIsError,
                onClose: () => setState(() => _message = null),
              ),
          ],
        ),
      ),
    );
  }
}
