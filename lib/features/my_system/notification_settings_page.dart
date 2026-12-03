import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme/laoo_typography.dart';
import '../../app/theme/workspace_theme_presets.dart';
import '../../core/api/api_client.dart';
import '../../core/navigation/navigation_menu_repository.dart';
import '../../core/notifications/notification_revision.dart';
import '../../core/widgets/timed_snack_bar.dart';
import '../support/presentation/widgets/support_workspace_shell.dart';

class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  State<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState extends State<NotificationSettingsPage> {
  final api = ApiClient();
  final search = TextEditingController();
  List<Map<String, dynamic>> events = [];
  String title = 'กำหนดแจ้งเตือน';
  bool loading = true;
  bool failed = false;
  bool canEdit = false;
  String timeZone = 'SE Asia Standard Time';
  List<String> timeZones = [];
  final Set<String> saving = {};
  final Map<String, Timer> reminderTimers = {};

  String eventKey(Map<String, dynamic> row) =>
      '${row['menuCode']}:${row['eventCode']}';

  void updateEvent(Map<String, dynamic> row, String field, dynamic value) {
    final key = eventKey(row);
    reminderTimers.remove(key)?.cancel();
    if (row['reminderDays'] is! int ||
        (row['reminderDays'] as int) < 0 ||
        (row['reminderDays'] as int) > 365) {
      showTimedSnackBar(
        context,
        message: 'กรุณาระบุจำนวนวันระหว่าง 0 ถึง 365',
        error: true,
      );
      return;
    }
    if ((field == 'realtime' || field == 'scheduled') &&
        value == false &&
        row['enabled'] == true &&
        row[field == 'realtime' ? 'scheduled' : 'realtime'] != true) {
      showTimedSnackBar(
        context,
        message: 'กรุณาเลือกวิธีแจ้งเตือนอย่างน้อยหนึ่งวิธี',
        error: true,
      );
      return;
    }
    setState(() {
      row[field] = value;
      if (field == 'enabled' &&
          value == true &&
          row['realtime'] != true &&
          row['scheduled'] != true) {
        row[row['supportsRealtime'] == true ? 'realtime' : 'scheduled'] = true;
      }
    });
    save(row);
  }

  @override
  void initState() {
    super.initState();
    workspaceThemeController.addListener(_refreshTheme);
    load();
  }

  void _refreshTheme() {
    if (mounted) setState(() {});
  }

  Future<void> load() async {
    try {
      final response = await api.get('/api/company/notification-events');
      final zoneResponse = await api.get(
        '/api/company/notification-events/timezone',
      );
      final menu = await NavigationMenuRepository(
        apiClient: api,
      ).findMenu(menuCode: '10012');
      if (!mounted) return;
      setState(() {
        events = (response['items'] as List)
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
        canEdit = response['canEdit'] == true;
        timeZone = '${zoneResponse['timeZoneId']}';
        timeZones = (zoneResponse['zones'] as List)
            .whereType<String>()
            .toList();
        if (menu != null && menu.name.trim().isNotEmpty) title = menu.name;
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

  Future<void> saveTimeZone(String value) async {
    setState(() => saving.add('timezone'));
    try {
      await api.put(
        '/api/company/notification-events/timezone',
        body: {'timeZoneId': value},
      );
      if (mounted) {
        setState(() => timeZone = value);
        showTimedSnackBar(context, message: 'บันทึกเขตเวลาแล้ว');
      }
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'บันทึกเขตเวลาไม่สำเร็จ',
          error: true,
        );
    } finally {
      if (mounted) setState(() => saving.remove('timezone'));
    }
  }

  Future<void> save(Map<String, dynamic> row) async {
    final key = '${row['menuCode']}:${row['eventCode']}';
    setState(() => saving.add(key));
    try {
      await api.put(
        '/api/company/notification-events/${Uri.encodeComponent(row['menuCode'])}/${Uri.encodeComponent(row['eventCode'])}',
        body: {
          'enabled': row['enabled'],
          'realtime': row['realtime'],
          'scheduled': row['scheduled'],
          'reminderDays': row['reminderDays'],
          'reminderTime': '${row['reminderTime']}:00',
        },
      );
      notificationRevision.value++;
      if (mounted)
        showTimedSnackBar(context, message: 'บันทึกการแจ้งเตือนแล้ว');
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'บันทึกไม่สำเร็จ กรุณาตรวจสิทธิ์และข้อมูล',
          error: true,
        );
      await load();
    } finally {
      if (mounted) setState(() => saving.remove(key));
    }
  }

  Future<void> saveMenu(String menuCode, bool enabled) async {
    final key = 'menu:$menuCode';
    setState(() => saving.add(key));
    try {
      await api.put(
        '/api/company/notification-events/${Uri.encodeComponent(menuCode)}/menu',
        body: {'enabled': enabled},
      );
      if (!mounted) return;
      setState(() {
        for (final event in events.where(
          (item) => item['menuCode'] == menuCode,
        )) {
          event['menuEnabled'] = enabled;
        }
      });
      notificationRevision.value++;
      showTimedSnackBar(context, message: 'บันทึกการแจ้งเตือนของเมนูแล้ว');
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'บันทึกไม่สำเร็จ กรุณาตรวจสิทธิ์',
          error: true,
        );
    } finally {
      if (mounted) setState(() => saving.remove(key));
    }
  }

  Future<void> saveMenuSettings(
    Map<String, dynamic> row, {
    bool? homepageEnabled,
    bool? enabled,
    bool? realtime,
    bool? scheduled,
    int? reminderDays,
    String? reminderTime,
  }) async {
    final code = '${row['menuCode']}';
    final key = 'menu-settings:$code';
    setState(() => saving.add(key));
    try {
      await api.put(
        '/api/company/notification-events/${Uri.encodeComponent(code)}/menu',
        body: {
          'enabled': enabled ?? row['enabled'] == true,
          'homepageEnabled': homepageEnabled ?? row['menuEnabled'] == true,
          'realtime': realtime ?? row['realtime'] == true,
          'scheduled': scheduled ?? row['scheduled'] == true,
          'reminderDays': reminderDays ?? row['reminderDays'] ?? 1,
          'reminderTime':
              '${reminderTime ?? row['reminderTime'] ?? '09:00'}:00',
        },
      );
      if (!mounted) return;
      setState(() {
        if (homepageEnabled != null) row['menuEnabled'] = homepageEnabled;
        if (enabled != null) row['enabled'] = enabled;
        if (realtime != null) row['realtime'] = realtime;
        if (scheduled != null) row['scheduled'] = scheduled;
        if (reminderDays != null) row['reminderDays'] = reminderDays;
        if (reminderTime != null) row['reminderTime'] = reminderTime;
      });
      notificationRevision.value++;
      showTimedSnackBar(context, message: 'บันทึกการแจ้งเตือนของเมนูแล้ว');
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'บันทึกไม่สำเร็จ กรุณาตรวจสิทธิ์และข้อมูล',
          error: true,
        );
    } finally {
      if (mounted) setState(() => saving.remove(key));
    }
  }

  Future<void> editRecipients(Map<String, dynamic> row) async {
    final menuCode = '${row['menuCode']}';
    final eventCode = '${row['eventCode']}';
    try {
      final data = Map<String, dynamic>.from(
        await api.get(
              '/api/company/notification-events/${Uri.encodeComponent(menuCode)}/${Uri.encodeComponent(eventCode)}/recipients',
            )
            as Map,
      );
      if (!mounted) return;
      final selected = <String>{
        for (final item in (data['targets'] as List? ?? const []))
          '${(item as Map)['type']}:${item['id']}',
      };
      final units = List<Map<String, dynamic>>.from(
        (data['units'] as List? ?? const []).whereType<Map>().map(
          Map<String, dynamic>.from,
        ),
      );
      final employees = List<Map<String, dynamic>>.from(
        (data['employees'] as List? ?? const []).whereType<Map>().map(
          Map<String, dynamic>.from,
        ),
      );
      final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => _NotificationRecipientsDialog(
          title: '${row['eventName']}',
          initial: selected,
          units: units,
          employees: employees,
          canEdit: canEdit && data['canEdit'] == true,
          onSave: (targets) async {
            await api.put(
              '/api/company/notification-events/${Uri.encodeComponent(menuCode)}/${Uri.encodeComponent(eventCode)}/recipients',
              body: [
                for (final target in targets)
                  {
                    'type': target.split(':').first,
                    'id': int.parse(target.split(':').last),
                  },
              ],
            );
          },
        ),
      );
      if (saved == true && mounted) {
        showTimedSnackBar(context, message: 'บันทึกผู้รับแจ้งเตือนแล้ว');
      }
    } catch (_) {
      if (mounted) {
        showTimedSnackBar(
          context,
          message: 'ไม่สามารถเปิดการกำหนดผู้รับแจ้งเตือนได้',
          error: true,
        );
      }
    }
  }

  @override
  void dispose() {
    for (final timer in reminderTimers.values) {
      timer.cancel();
    }
    workspaceThemeController.removeListener(_refreshTheme);
    search.dispose();
    api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final term = search.text.trim().toLowerCase();
    final visible = events
        .where(
          (row) => '${row['menuName']} ${row['eventName']}'
              .toLowerCase()
              .contains(term),
        )
        .toList();
    final primary = workspaceThemeController.value.primary;
    return SupportWorkspaceShell(
      pageTitle: title,
      activeMenu: '10012',
      menuScope: WorkspaceMenuScope.company,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
        children: [
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: WorkspacePageTitle(title: title, favoriteKey: '10012'),
            ),
          ),
          const SizedBox(height: 4),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 650;
                      final searchField = TextField(
                        controller: search,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'ค้นหาเมนูหรือเหตุการณ์',
                          prefixIcon: Icon(Icons.search),
                        ),
                      );
                      final zoneField =
                          !loading && !failed && timeZones.contains(timeZone)
                          ? DropdownButtonFormField<String>(
                              initialValue: timeZone,
                              decoration: const InputDecoration(
                                labelText: 'เขตเวลาสำหรับการแจ้งเตือนตามกำหนด',
                              ),
                              isExpanded: true,
                              items: timeZones
                                  .map(
                                    (zone) => DropdownMenuItem(
                                      value: zone,
                                      child: Text(
                                        zone,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: !canEdit || saving.contains('timezone')
                                  ? null
                                  : (value) {
                                      if (value != null) saveTimeZone(value);
                                    },
                            )
                          : null;
                      if (zoneField == null) return searchField;
                      if (!wide)
                        return Column(
                          children: [
                            searchField,
                            const SizedBox(height: 8),
                            zoneField,
                          ],
                        );
                      return Row(
                        children: [
                          Expanded(child: searchField),
                          const SizedBox(width: 8),
                          Expanded(child: zoneField),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  if (loading)
                    const Center(child: CircularProgressIndicator())
                  else if (failed)
                    Center(
                      child: TextButton(
                        onPressed: load,
                        child: const Text('โหลดข้อมูลอีกครั้ง'),
                      ),
                    )
                  else if (visible.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('ยังไม่มีเหตุการณ์ที่รองรับการแจ้งเตือน'),
                    )
                  else
                    LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: constraints.maxWidth < 750
                              ? 750
                              : constraints.maxWidth,
                          child: DataTable(
                            horizontalMargin: 10,
                            columnSpacing: 8,
                            dividerThickness: .6,
                            headingRowColor: WidgetStatePropertyAll(
                              primary.withValues(alpha: .12),
                            ),
                            headingTextStyle: TextStyle(
                              color: primary,
                              fontSize: LaooTypography.tableHeader,
                              fontWeight: FontWeight.w700,
                            ),
                            dataRowMinHeight: 60,
                            dataRowMaxHeight: 60,
                            columns: const [
                              DataColumn(
                                columnWidth: FixedColumnWidth(110),
                                label: Text('เปิดใช้งาน'),
                              ),
                              DataColumn(
                                columnWidth: FixedColumnWidth(225),
                                label: Text('วิธีแจ้งเตือน'),
                              ),
                              DataColumn(
                                columnWidth: FixedColumnWidth(160),
                                label: Text('เมนู'),
                              ),
                              DataColumn(
                                columnWidth: FlexColumnWidth(),
                                label: Text('แจ้งเตือนหน้าแรก'),
                              ),
                            ],
                            rows: [
                              for (final row in visible)
                                DataRow(
                                  cells: [
                                    DataCell(
                                      Switch(
                                        value: row['enabled'] == true,
                                        onChanged:
                                            canEdit &&
                                                row['available'] == true &&
                                                !saving.contains(
                                                  'menu-settings:${row['menuCode']}',
                                                )
                                            ? (value) => saveMenuSettings(
                                                row,
                                                enabled: value,
                                              )
                                            : null,
                                      ),
                                    ),
                                    DataCell(
                                      SizedBox(
                                        width: 225,
                                        child: _menuNotificationMethods(row),
                                      ),
                                    ),
                                    DataCell(
                                      SizedBox(
                                        width: 160,
                                        child: Text(
                                          '${row['menuName']}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                    DataCell(
                                      Switch(
                                        value: row['menuEnabled'] == true,
                                        onChanged:
                                            !canEdit ||
                                                row['available'] != true ||
                                                saving.contains(
                                                  "menu:${row['menuCode']}",
                                                )
                                            ? null
                                            : (value) => saveMenu(
                                                row['menuCode'] as String,
                                                value,
                                              ),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _menuNotificationMethods(Map<String, dynamic> row) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    runSpacing: 4,
    children: [
      if (row['supportsRealtime'] == true)
        FilterChip(
          label: const Text('Realtime'),
          selected: row['realtime'] == true,
          onSelected: canEdit && row['available'] == true
              ? (value) => saveMenuSettings(row, realtime: value)
              : null,
        ),
      if (row['supportsScheduled'] == true)
        FilterChip(
          label: const Text('ตามวันที่ครบกำหนด'),
          selected: row['scheduled'] == true,
          onSelected: canEdit && row['available'] == true
              ? (value) => saveMenuSettings(row, scheduled: value)
              : null,
        ),
      if (row['scheduled'] == true) ...[
        SizedBox(
          width: 120,
          child: TextFormField(
            key: ValueKey('menu-reminder-${row['menuCode']}'),
            initialValue: '${row['reminderDays']}',
            keyboardType: TextInputType.number,
            enabled: canEdit && row['available'] == true,
            decoration: const InputDecoration(labelText: 'แจ้งล่วงหน้า (วัน)'),
            onChanged: (value) {
              final days = int.tryParse(value);
              if (days == null || days < 0 || days > 365) return;
              reminderTimers['menu:${row['menuCode']}']?.cancel();
              reminderTimers['menu:${row['menuCode']}'] = Timer(
                const Duration(milliseconds: 700),
                () => saveMenuSettings(row, reminderDays: days),
              );
            },
          ),
        ),
        TextButton.icon(
          icon: const Icon(Icons.schedule),
          label: Text('เวลา ${row['reminderTime']}'),
          onPressed: !canEdit || row['available'] != true
              ? null
              : () async {
                  final parts = '${row['reminderTime']}'.split(':');
                  final selected = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(
                      hour: int.tryParse(parts[0]) ?? 9,
                      minute: int.tryParse(parts[1]) ?? 0,
                    ),
                  );
                  if (selected != null && mounted) {
                    final value =
                        '${selected.hour.toString().padLeft(2, '0')}:${selected.minute.toString().padLeft(2, '0')}';
                    saveMenuSettings(row, reminderTime: value);
                  }
                },
        ),
      ],
    ],
  );

  Widget _notificationMethods(Map<String, dynamic> row) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    runSpacing: 4,
    children: [
      if (row['supportsRealtime'] == true)
        FilterChip(
          label: const Text('Realtime'),
          selected: row['realtime'] == true,
          onSelected:
              canEdit &&
                  row['available'] == true &&
                  !saving.contains(eventKey(row))
              ? (value) => updateEvent(row, 'realtime', value)
              : null,
        ),
      if (row['supportsScheduled'] == true)
        FilterChip(
          label: const Text('ตามวันที่ครบกำหนด'),
          selected: row['scheduled'] == true,
          onSelected:
              canEdit &&
                  row['available'] == true &&
                  !saving.contains(eventKey(row))
              ? (value) => updateEvent(row, 'scheduled', value)
              : null,
        ),
      if (row['scheduled'] == true) ...[
        SizedBox(
          width: 120,
          child: TextFormField(
            key: ValueKey('reminder-${row['menuCode']}-${row['eventCode']}'),
            initialValue: '${row['reminderDays']}',
            keyboardType: TextInputType.number,
            enabled:
                canEdit &&
                row['available'] == true &&
                !saving.contains(eventKey(row)),
            decoration: const InputDecoration(labelText: 'แจ้งล่วงหน้า (วัน)'),
            onChanged: (value) {
              final key = eventKey(row);
              reminderTimers.remove(key)?.cancel();
              final days = int.tryParse(value);
              if (days == null || days < 0 || days > 365) {
                row['reminderDays'] = -1;
                return;
              }
              row['reminderDays'] = days;
              reminderTimers[key] = Timer(
                const Duration(milliseconds: 700),
                () {
                  reminderTimers.remove(key);
                  if (mounted) save(row);
                },
              );
            },
          ),
        ),
        TextButton.icon(
          icon: const Icon(Icons.schedule),
          label: Text('เวลา ${row['reminderTime']}'),
          onPressed:
              !canEdit ||
                  row['available'] != true ||
                  saving.contains(eventKey(row))
              ? null
              : () async {
                  final parts = '${row['reminderTime']}'.split(':');
                  final selected = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(
                      hour: int.parse(parts[0]),
                      minute: int.parse(parts[1]),
                    ),
                  );
                  if (selected != null && mounted) {
                    updateEvent(
                      row,
                      'reminderTime',
                      '${selected.hour.toString().padLeft(2, '0')}:${selected.minute.toString().padLeft(2, '0')}',
                    );
                  }
                },
        ),
      ],
    ],
  );
}

class _NotificationRecipientsDialog extends StatefulWidget {
  const _NotificationRecipientsDialog({
    required this.title,
    required this.initial,
    required this.units,
    required this.employees,
    required this.canEdit,
    required this.onSave,
  });

  final String title;
  final Set<String> initial;
  final List<Map<String, dynamic>> units;
  final List<Map<String, dynamic>> employees;
  final bool canEdit;
  final Future<void> Function(Set<String> targets) onSave;

  @override
  State<_NotificationRecipientsDialog> createState() =>
      _NotificationRecipientsDialogState();
}

class _NotificationRecipientsDialogState
    extends State<_NotificationRecipientsDialog> {
  late final Set<String> selected = {...widget.initial};
  final search = TextEditingController();
  bool saving = false;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  String _unitType(Map<String, dynamic> unit) =>
      unit['type'] == 'DIV' ? 'DIVISION' : 'DEPARTMENT';

  @override
  Widget build(BuildContext context) {
    final term = search.text.trim().toLowerCase();
    final rows = <({String type, int id, String name, String detail})>[
      for (final unit in widget.units)
        if ('${unit['name']}'.toLowerCase().contains(term))
          (
            type: _unitType(unit),
            id: (unit['id'] as num).toInt(),
            name: '${unit['name']}',
            detail: unit['type'] == 'DIV' ? 'ฝ่าย' : 'แผนก',
          ),
      for (final employee in widget.employees)
        if ('${employee['name']} ${employee['nickname']} ${employee['department']}'
            .toLowerCase()
            .contains(term))
          (
            type: 'EMPLOYEE',
            id: (employee['id'] as num).toInt(),
            name: '${employee['name']}',
            detail: '${employee['department']}'.trim().isEmpty
                ? 'พนักงาน'
                : 'พนักงาน · ${employee['department']}',
          ),
    ];
    final primary = workspaceThemeController.value.primary;
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(Icons.groups_outlined, color: primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'ผู้รับแจ้งเตือน',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                widget.title,
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.left,
              ),
              const Divider(height: 20, thickness: .6),
              TextField(
                controller: search,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'ค้นหาฝ่าย แผนก หรือพนักงาน',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: rows.isEmpty
                    ? const Center(child: Text('ไม่พบรายการ'))
                    : ListView.separated(
                        itemCount: rows.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: .6, thickness: .6),
                        itemBuilder: (context, index) {
                          final row = rows[index];
                          final key = '${row.type}:${row.id}';
                          return CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: selected.contains(key),
                            activeColor: primary,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(row.name),
                            subtitle: Text(row.detail),
                            onChanged: !widget.canEdit || saving
                                ? null
                                : (value) => setState(
                                    () => value == true
                                        ? selected.add(key)
                                        : selected.remove(key),
                                  ),
                          );
                        },
                      ),
              ),
              const Divider(height: 25, thickness: .6),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: saving
                        ? null
                        : () => Navigator.pop(context, false),
                    icon: const Icon(Icons.close),
                    label: const Text('ปิด'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: !widget.canEdit || saving
                        ? null
                        : () async {
                            setState(() => saving = true);
                            try {
                              await widget.onSave(selected);
                              if (!context.mounted) return;
                              Navigator.pop(context, true);
                            } catch (_) {
                              if (!context.mounted) return;
                              setState(() => saving = false);
                              showTimedSnackBar(
                                context,
                                message: 'บันทึกผู้รับแจ้งเตือนไม่สำเร็จ',
                                error: true,
                              );
                            }
                          },
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('บันทึก'),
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
