import 'dart:async';

import 'package:flutter/material.dart';

import 'choice_source.dart';
import 'paperless_feature_host.dart';

typedef PaperlessFormPolicyBuilder =
    Widget Function(
      BuildContext context, {
      required int formId,
      required String menuCode,
      required String kind,
      required bool canEdit,
    });

class SourceSettingsPage extends StatefulWidget {
  const SourceSettingsPage({
    super.key,
    required this.caption,
    this.policyBuilder,
  });
  final String caption;
  final PaperlessFormPolicyBuilder? policyBuilder;
  @override
  State<SourceSettingsPage> createState() => _SourceSettingsState();
}

class _SourceSettingsState extends State<SourceSettingsPage> {
  static const path = '/api/company/paperless/settings/sources';
  late final api = createPaperlessApiClient();
  Set<String> enabled = {};
  String query = '', columnQuery = '', message = '';
  ChoiceDataset selected = ChoiceDataset.values.first;
  final columnSearch = TextEditingController();
  final columns = <String, Set<String>>{};
  bool success = false;
  Timer? dismissTimer;
  int alertSeconds = 30;

  Future<void> loadAlertDuration() async {
    try {
      final settings = await api.get('/api/system/company-setup/runtime');
      if (settings is Map && settings['timeAlert'] is num) {
        alertSeconds = (settings['timeAlert'] as num).toInt().clamp(1, 3600);
      }
    } catch (_) {
      // Fall back to the Center default.
    }
  }

  bool edit = false, busy = true, loaded = false;

  @override
  void initState() {
    super.initState();
    load();
    loadAlertDuration();
  }

  @override
  void dispose() {
    dismissTimer?.cancel();
    columnSearch.dispose();
    disposePaperlessApiClient(api);
    super.dispose();
  }

  Future<void> load() async {
    dismissTimer?.cancel();
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final data = await api.get(path);
      if (!mounted) return;
      enabled = Set<String>.from(data['enabled']);
      for (final d in ChoiceDataset.values) {
        columns[d.name] = Set<String>.from(
          data['columns']?[d.name] ??
              (enabled.contains(d.name) ? d.columns.keys : <String>[]),
        );
      }
      selected =
          ChoiceDataset.values
              .where((d) => enabled.contains(d.name))
              .firstOrNull ??
          selected;
      edit = data['edit'] == true;
      loaded = true;
      message = '';
    } catch (_) {
      message = 'โหลดการตั้งค่าไม่สำเร็จ';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    dismissTimer?.cancel();
    setState(() {
      busy = true;
      message = '';
    });
    try {
      if (enabled.any((key) => columns[key]!.isEmpty)) {
        success = false;
        message = 'เลือกอย่างน้อยหนึ่งคอลัมน์สำหรับทุกตารางที่เปิดใช้';
        return;
      }
      await api.put(
        path,
        body: {
          'enabled': enabled.toList(),
          'columns': {for (final key in enabled) key: columns[key]!.toList()},
        },
      );
      success = true;
      message = 'บันทึกแล้ว';
    } catch (_) {
      success = false;
      message = 'บันทึกไม่สำเร็จ กรุณาลองอีกครั้ง';
    } finally {
      if (mounted) {
        setState(() => busy = false);
        dismissTimer = Timer(Duration(seconds: alertSeconds), () {
          if (mounted) setState(() => message = '');
        });
      }
    }
  }

  Widget card(Widget child) => Card(
    margin: EdgeInsets.zero,
    child: Padding(padding: const EdgeInsets.all(10), child: child),
  );

  void selectTable(ChoiceDataset value) {
    selected = value;
    columnSearch.clear();
    columnQuery = '';
  }

  Widget panel(
    String title,
    String label,
    ValueChanged<String> search,
    List<Widget> rows, {
    TextEditingController? controller,
    bool highlightTitle = false,
  }) => card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            color: highlightTitle
                ? Theme.of(context).colorScheme.primary.withValues(alpha: .12)
                : null,
            padding: highlightTitle
                ? const EdgeInsets.all(10)
                : EdgeInsets.zero,
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
        TextField(
          controller: controller,
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: const Icon(Icons.search),
          ),
          onChanged: search,
        ),
        for (var index = 0; index < rows.length; index++) ...[
          if (index > 0)
            Divider(height: 1, color: Theme.of(context).dividerColor),
          rows[index],
        ],
        if (rows.isEmpty) const Text('ไม่พบข้อมูลที่ตรงกับคำค้น'),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tables = panel(
      'ตารางข้อมูล',
      'ค้นหาตารางหรือระบบ',
      (v) => setState(() => query = v.trim().toLowerCase()),
      [
        for (final d in ChoiceDataset.values)
          if ('${d.system} ${d.caption} ${d.name}'.toLowerCase().contains(
            query,
          ))
            ListTile(
              title: Text(d.caption),
              subtitle: Text(d.system),
              onTap: () => setState(() => selectTable(d)),
            ),
      ],
    );
    final fields = panel(
      'คอลัมน์ · ${selected.caption}',
      'ค้นหาคอลัมน์',
      (v) => setState(() => columnQuery = v.trim().toLowerCase()),
      [
        for (final field in selected.columns.entries)
          if ('${field.key} ${field.value}'.toLowerCase().contains(columnQuery))
            CheckboxListTile(
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(field.value),
              subtitle: Text(field.key),
              value: columns[selected.name]?.contains(field.key) ?? false,
              onChanged: !edit || busy
                  ? null
                  : (v) => setState(() {
                      if (v == true) {
                        columns[selected.name]!.add(field.key);
                      } else {
                        columns[selected.name]!.remove(field.key);
                      }
                      if (columns[selected.name]!.isEmpty) {
                        enabled.remove(selected.name);
                      } else {
                        enabled.add(selected.name);
                      }
                    }),
            ),
      ],
      controller: columnSearch,
      highlightTitle: true,
    );
    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.all(10),
          children: [
            card(
              ListTile(
                leading: const Icon(Icons.settings),
                title: Text(widget.caption),
                trailing: edit
                    ? FilledButton.icon(
                        onPressed: busy ? null : save,
                        icon: const Icon(Icons.save),
                        label: const Text('บันทึก'),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 8),
            if (busy) const LinearProgressIndicator(),
            if (!loaded && !busy)
              TextButton(onPressed: load, child: const Text('ลองอีกครั้ง')),
            if (loaded)
              LayoutBuilder(
                builder: (_, box) => box.maxWidth >= 680
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 8,
                        children: [
                          Expanded(child: tables),
                          Expanded(child: fields),
                        ],
                      )
                    : Column(spacing: 8, children: [tables, fields]),
              ),
          ],
        ),
        if (message.isNotEmpty)
          Positioned(
            top: 8,
            right: 8,
            left: 8,
            child: Align(
              alignment: Alignment.topRight,
              child: Material(
                color: (success ? colors.primary : colors.error).withValues(
                  alpha: .5,
                ),
                elevation: 8,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        success
                            ? Icons.check_circle_outline
                            : Icons.error_outline,
                        color: success ? colors.onPrimary : colors.onError,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          message,
                          style: TextStyle(
                            color: success ? colors.onPrimary : colors.onError,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'ปิด',
                        icon: Icon(
                          Icons.close,
                          color: success ? colors.onPrimary : colors.onError,
                        ),
                        onPressed: () => setState(() => message = ''),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
