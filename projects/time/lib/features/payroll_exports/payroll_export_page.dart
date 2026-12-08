import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';

import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';
import 'payroll_export_repository.dart';
import 'payroll_profile_dialog.dart';

enum PayrollExportMode { profiles, generate, history }

String _profileScreen(Map item) {
  final layout = jsonDecode(item['columnMapJson'] ?? '[]');
  if (layout is! Map) return 'สร้าง Export Payroll';
  return layout['source'] == 'daily'
      ? 'ผลการลงเวลารายวัน'
      : 'ตรวจสอบข้อมูลลงเวลา';
}

String _profileSource(Map item) {
  try {
    final layout = jsonDecode(item['columnMapJson'] ?? '[]');
    if (layout is Map) {
      switch (layout['source']) {
        case 'events':
          return 'เวลาที่ลงจริงแต่ละครั้ง';
        case 'daily':
          return 'เวลาเข้า–ออกที่คำนวณแล้ว';
      }
    }
    return 'สรุปต่อพนักงาน';
  } on FormatException {
    return '-';
  }
}

class PayrollExportPage extends StatefulWidget {
  const PayrollExportPage({super.key, required this.mode});
  final PayrollExportMode mode;
  @override
  State<PayrollExportPage> createState() => _PayrollExportPageState();
}

class _PayrollExportPageState extends State<PayrollExportPage> {
  late final JsonApiClient api;
  late final PayrollExportRepository repo;
  Map<String, dynamic>? actions;
  List<Map<String, dynamic>> items = const [];
  List<Map<String, dynamic>> profiles = const [], periods = const [];
  int? selectedProfile, selectedPeriod;
  bool loading = true;
  bool cards = false;
  String? message;
  bool messageIsError = false;

  String get menuCode => switch (widget.mode) {
    PayrollExportMode.profiles => TimeMenuCodes.payrollExportProfiles,
    PayrollExportMode.generate => TimeMenuCodes.payrollExport,
    PayrollExportMode.history => TimeMenuCodes.payrollExportHistory,
  };

  @override
  void initState() {
    super.initState();
    api = createTimeApiClient();
    repo = PayrollExportRepository(api);
    _load();
  }

  @override
  void dispose() {
    disposeTimeApiClient(api);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final a = await repo.actions(menuCode);
      if (widget.mode == PayrollExportMode.profiles) {
        items = await repo.profiles();
      }
      if (widget.mode == PayrollExportMode.generate) {
        profiles = await repo.activeProfileLookup();
        periods = await repo.periods();
      }
      if (widget.mode == PayrollExportMode.history) {
        items = await repo.history();
      }
      if (mounted) {
        setState(() {
          actions = a;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          message = timeErrorText(e);
          messageIsError = true;
          loading = false;
        });
      }
    }
  }

  void _notice(String text, {bool error = false}) => setState(() {
    message = text;
    messageIsError = error;
  });
  @override
  Widget build(BuildContext context) {
    final caption = actions?['caption']?.toString() ?? '';
    return buildTimeWorkspaceShell(
      pageTitle: caption,
      activeMenu: menuCode,
      child: Stack(
        children: [
          widget.mode == PayrollExportMode.profiles
              ? _profilesWorkspace(caption)
              : LaooListWorkspace(
                  tokens: timeUiTokens.workspace,
                  caption: TimeCaptionCard(
                    api: api,
                    menuCode: menuCode,
                    caption: caption,
                    trailing: _trailing(),
                  ),
                  filter: _filter(),
                  table: loading
                      ? const Center(child: CircularProgressIndicator())
                      : _content(),
                  pagination: TimePaginationCard(
                    tokens: timeUiTokens.workspace,
                    page: 1,
                    pageCount: 1,
                    pageSize: items.length,
                    total: items.length,
                    onPrevious: null,
                    onNext: null,
                  ),
                ),
          if (message != null)
            Positioned(
              top: 16,
              right: 16,
              child: buildTimeMessage(
                message: message!,
                error: messageIsError,
                onClose: () => setState(() => message = null),
              ),
            ),
        ],
      ),
    );
  }

  Widget _profilesWorkspace(String caption) {
    final tokens = timeUiTokens.workspace;
    return Padding(
      padding: tokens.contentMargin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TimeCaptionCard(
            api: api,
            menuCode: menuCode,
            caption: caption,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                LaooListCardToggle(
                  tokens: tokens,
                  cards: cards,
                  onChanged: (value) => setState(() => cards = value),
                ),
                if (actions?['screenType'] == 1 &&
                    actions?['create'] == true) ...[
                  SizedBox(width: timeUiTokens.itemSpacing),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      fixedSize: const Size.fromHeight(48),
                    ),
                    onPressed: () => _edit(),
                    icon: const Icon(Icons.add),
                    label: const Text('เพิ่ม'),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(height: tokens.sectionSpacing),
          Expanded(
            child: LaooTableCard(
              tokens: tokens,
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : items.isEmpty
                  ? const Center(child: Text('ไม่พบข้อมูล'))
                  : LayoutBuilder(
                      builder: (context, constraints) =>
                          cards || constraints.maxWidth <= 600
                          ? _content()
                          : Padding(
                              padding: timeUiTokens.cardPadding,
                              child: _profileTable(),
                            ),
                    ),
            ),
          ),
          SizedBox(height: tokens.sectionSpacing),
          TimePaginationCard(
            tokens: tokens,
            page: 1,
            pageCount: 1,
            pageSize: items.length,
            total: items.length,
            onPrevious: null,
            onNext: null,
          ),
        ],
      ),
    );
  }

  Widget _profileTable() => LaooWorkspaceDataTable(
    tokens: timeUiTokens.workspace,
    columns: const [
      LaooWorkspaceTableColumns.id,
      DataColumn(label: Text('จัดการ')),
      DataColumn(label: Text('ชื่อรูปแบบ')),
      DataColumn(label: Text('แหล่งข้อมูล')),
      DataColumn(label: Text('ใช้ที่หน้าจอ')),
      DataColumn(label: Text('รูปแบบไฟล์')),
      DataColumn(label: Text('การเข้ารหัส')),
      DataColumn(label: Text('สถานะ')),
    ],
    rows: [
      for (var i = 0; i < items.length; i++)
        DataRow(
          cells: [
            DataCell(Text('${i + 1}')),
            DataCell(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (actions?['screenType'] == 1 && actions?['edit'] == true)
                    IconButton(
                      tooltip: 'แก้ไขรูปแบบ Export',
                      onPressed: () => _edit(items[i]),
                      icon: Icon(
                        Icons.edit_outlined,
                        color: timeUiTokens.primaryColor,
                      ),
                    ),
                  if (actions?['screenType'] == 1 && actions?['delete'] == true)
                    IconButton(
                      tooltip: 'ลบรูปแบบ Export',
                      onPressed: () => _deleteProfile(items[i]),
                      icon: Icon(
                        Icons.delete_outline,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
            DataCell(Text('${items[i]['profileName'] ?? '-'}')),
            DataCell(Text(_profileSource(items[i]))),
            DataCell(Text(_profileScreen(items[i]))),
            DataCell(Text('${items[i]['formatCode'] ?? '-'}')),
            DataCell(Text('${items[i]['encoding'] ?? '-'}')),
            DataCell(
              Text(items[i]['isActive'] == true ? 'ใช้งาน' : 'ปิดใช้งาน'),
            ),
          ],
        ),
    ],
  );

  Widget? _trailing() =>
      widget.mode == PayrollExportMode.profiles &&
          actions?['screenType'] == 1 &&
          actions?['create'] == true
      ? FilledButton.icon(
          onPressed: () => _edit(),
          icon: const Icon(Icons.add),
          label: const Text('เพิ่ม'),
        )
      : null;
  Widget _filter() {
    if (widget.mode != PayrollExportMode.generate) {
      return const SizedBox.shrink();
    }
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        SizedBox(
          width: 280,
          child: DropdownButtonFormField<int>(
            initialValue: selectedPeriod,
            decoration: const InputDecoration(labelText: 'งวดที่ปิดแล้ว'),
            items: [
              for (final x in periods)
                DropdownMenuItem(
                  value: (x['periodId'] as num).toInt(),
                  child: Text('${x['startDate']} - ${x['endDate']}'),
                ),
            ],
            onChanged: (v) => setState(() => selectedPeriod = v),
          ),
        ),
        SizedBox(
          width: 240,
          child: DropdownButtonFormField<int>(
            initialValue: selectedProfile,
            decoration: const InputDecoration(labelText: 'รูปแบบ Export'),
            items: [
              for (final x in profiles)
                DropdownMenuItem(
                  value: (x['profileId'] as num).toInt(),
                  child: Text('${x['profileCode']} - ${x['profileName']}'),
                ),
            ],
            onChanged: (v) => setState(() => selectedProfile = v),
          ),
        ),
        FilledButton.icon(
          onPressed:
              selectedPeriod == null ||
                  selectedProfile == null ||
                  actions?['create'] != true
              ? null
              : _generate,
          icon: const Icon(Icons.file_download_outlined),
          label: const Text('สร้างไฟล์'),
        ),
      ],
    );
  }

  Widget _content() {
    if (widget.mode == PayrollExportMode.generate) {
      return const Center(
        child: Text('เลือกงวดและรูปแบบ Export แล้วกดสร้างไฟล์'),
      );
    }
    if (items.isEmpty) return const Center(child: Text('ไม่พบข้อมูล'));
    return ListView.separated(
      padding: timeUiTokens.cardPadding,
      itemCount: items.length,
      separatorBuilder: (_, _) => SizedBox(height: timeUiTokens.itemSpacing),
      itemBuilder: (_, i) {
        final x = items[i];
        final title = widget.mode == PayrollExportMode.profiles
            ? '${x['profileName']}'
            : '${x['fileName'] ?? '-'} — ${x['statusCode']}';
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            title: Text(title),
            subtitle: Text(
              widget.mode == PayrollExportMode.profiles
                  ? '${_profileSource(x)} | ${_profileScreen(x)} | ${x['formatCode']} | ${x['encoding']}${x['isActive'] == true ? '' : ' | ปิดใช้งาน'}'
                  : 'จำนวน ${x['totalRows']} รายการ',
            ),
            trailing:
                widget.mode == PayrollExportMode.profiles &&
                    actions?['screenType'] == 1 &&
                    (actions?['edit'] == true || actions?['delete'] == true)
                ? Wrap(
                    spacing: 4,
                    children: [
                      if (actions?['edit'] == true)
                        IconButton(
                          tooltip: x['isActive'] == true
                              ? 'แก้ไขรูปแบบ Export'
                              : 'แก้ไขและเปิดใช้งานรูปแบบ Export',
                          onPressed: () => _edit(x),
                          icon: Icon(
                            Icons.edit_outlined,
                            color: timeUiTokens.primaryColor,
                          ),
                        ),
                      if (actions?['delete'] == true)
                        IconButton(
                          tooltip: 'ลบรูปแบบ Export',
                          onPressed: () => _deleteProfile(x),
                          icon: Icon(
                            Icons.delete_outline,
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                    ],
                  )
                : null,
          ),
        );
      },
    );
  }

  Future<void> _generate() async {
    if (actions?['create'] != true) return;
    try {
      final result = await repo.generate(selectedPeriod!, selectedProfile!);
      _notice('สร้างไฟล์ ${result['fileName']} สำเร็จ');
    } catch (e) {
      _notice(timeErrorText(e), error: true);
    }
  }

  Future<void> _deleteProfile(Map<String, dynamic> item) async {
    if (widget.mode != PayrollExportMode.profiles ||
        actions?['screenType'] != 1 ||
        actions?['delete'] != true) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => TimeDeleteDialog(itemLabel: '${item['profileName']}'),
    );
    if (confirmed != true || !mounted) return;
    try {
      await repo.deleteProfile(item);
      await _load();
      if (mounted) _notice('ลบรูปแบบ Export สำเร็จ');
    } catch (error) {
      if (mounted) _notice(timeErrorText(error), error: true);
    }
  }

  Future<void> _edit([Map<String, dynamic>? item]) async {
    if (widget.mode != PayrollExportMode.profiles ||
        actions?['screenType'] != 1 ||
        actions?[item == null ? 'create' : 'edit'] != true) {
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PayrollProfileDialog(
        item: item,
        title:
            "${actions?['caption'] ?? 'รูปแบบส่งออกข้อมูล'} > ${item == null ? 'เพิ่ม' : 'แก้ไข'}",
        save: repo.saveProfile,
      ),
    );
    if (mounted && saved == true) await _load();
  }
}
