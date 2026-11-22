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
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: WorkspacePageTitle(title: title, favoriteKey: '10012'),
            ),
          ),
          const SizedBox(height: 8),
          Card(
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
                          width: constraints.maxWidth < 1230
                              ? 1230
                              : constraints.maxWidth,
                          child: DataTable(
                            horizontalMargin: 10,
                            columnSpacing: 12,
                            dividerThickness: .6,
                            headingRowColor: WidgetStatePropertyAll(
                              primary.withValues(alpha: .12),
                            ),
                            headingTextStyle: TextStyle(
                              color: primary,
                              fontSize: LaooTypography.tableHeader,
                              fontWeight: FontWeight.w700,
                            ),
                            dataRowMinHeight: 52,
                            dataRowMaxHeight: 60,
                            columns: const [
                              DataColumn(label: Text('เมนู')),
                              DataColumn(label: Text('แจ้งเตือนหน้าแรก')),
                              DataColumn(label: Text('เหตุการณ์')),
                              DataColumn(label: Text('เปิดใช้งาน')),
                              DataColumn(label: Text('วิธีแจ้งเตือน')),
                            ],
                            rows: [
                              for (final row in visible)
                                DataRow(
                                  cells: [
                                    DataCell(
                                      SizedBox(
                                        width: 155,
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
                                    DataCell(
                                      SizedBox(
                                        width: 170,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '${row['eventName']}',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            if (row['available'] != true)
                                              Text(
                                                'นอกแพ็กเกจ',
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.bodySmall,
                                              ),
                                            if (row['available'] == true &&
                                                row['free'] == true)
                                              Text(
                                                'สิทธิ์พื้นฐาน',
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.bodySmall,
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    DataCell(
                                      Switch(
                                        value: row['enabled'] == true,
                                        onChanged:
                                            canEdit &&
                                                row['available'] == true &&
                                                !saving.contains(eventKey(row))
                                            ? (value) => updateEvent(
                                                row,
                                                'enabled',
                                                value,
                                              )
                                            : null,
                                      ),
                                    ),
                                    DataCell(
                                      SizedBox(
                                        width: 560,
                                        child: _notificationMethods(row),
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
