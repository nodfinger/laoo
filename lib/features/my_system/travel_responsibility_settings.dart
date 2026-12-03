import 'package:flutter/material.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/timed_snack_bar.dart';
import '../company/ocr/business_card_ocr_ui.dart';

class TravelResponsibilitySettings extends StatefulWidget {
  const TravelResponsibilitySettings({
    super.key,
    this.apiPath = '/api/company/travel-settings/responsibility',
  });
  final String apiPath;
  @override
  State<TravelResponsibilitySettings> createState() =>
      _TravelResponsibilitySettingsState();
}

class _TravelResponsibilitySettingsState
    extends State<TravelResponsibilitySettings> {
  final api = ApiClient();
  List<Map<String, dynamic>> units = [], assignments = [], departments = [];
  int? requester, division;
  Set<int> selectedDepartments = {};
  bool loading = true, saving = false, canEdit = false, failed = false;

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
      final data = await api.get(widget.apiPath) as Map;
      if (!mounted) return;
      setState(() {
        units = (data['units'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        assignments = (data['assignments'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        departments = (data['departments'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        canEdit = data['canEdit'] == true;
        loading = false;
        failed = false;
        selectRequester(requester);
      });
    } catch (_) {
      if (mounted)
        setState(() {
          loading = false;
          failed = true;
        });
    }
  }

  void selectRequester(int? id) {
    requester = id;
    final assignment = assignments
        .where((a) => a['requesterId'] == id)
        .firstOrNull;
    division = (assignment?['divisionId'] as num?)?.toInt();
    selectedDepartments = departments
        .where((d) => d['requesterId'] == id)
        .map((d) => (d['departmentId'] as num).toInt())
        .toSet();
  }

  Future<void> chooseDivision() async {
    var query = '';
    final result = await showDialog<int>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          title: const Text('เลือกฝ่ายที่รับผิดชอบ'),
          content: SizedBox(
            width: 440,
            height: 360,
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  decoration: ocrInput(
                    context,
                    'ค้นหาฝ่าย',
                    icon: Icons.search,
                  ),
                  onChanged: (value) =>
                      update(() => query = value.trim().toLowerCase()),
                ),
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final filtered = units
                          .where(
                            (u) =>
                                u['type'] == 'DIV' &&
                                '${u['name']}'.toLowerCase().contains(query),
                          )
                          .toList();
                      return ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: .6, thickness: .6),
                        itemBuilder: (context, index) {
                          final unit = filtered[index];
                          return ListTile(
                            title: Text('${unit['name']}'),
                            selected: unit['id'] == division,
                            selectedTileColor: Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: .10),
                            onTap: () => Navigator.pop(
                              dialog,
                              (unit['id'] as num).toInt(),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('ปิด'),
            ),
          ],
        ),
      ),
    );
    if (result != null && mounted && result != division)
      setState(() {
        division = result;
        selectedDepartments.clear();
      });
  }

  Future<void> save() async {
    if (division == null) {
      showTimedSnackBar(
        context,
        message: 'กรุณาเลือกฝ่ายที่รับผิดชอบ',
        error: true,
      );
      return;
    }
    final ids = requester == null
        ? units
              .where((u) => u['type'] == 'DIV')
              .map((u) => (u['id'] as num).toInt())
              .toList()
        : [requester!];
    setState(() => saving = true);
    try {
      await api.put(
        widget.apiPath,
        body: {
          'requesterDivisionIds': ids,
          'responsibleDivisionId': division,
          'departmentIds': selectedDepartments.toList(),
        },
      );
      await load();
      if (mounted)
        showTimedSnackBar(context, message: 'บันทึกความรับผิดชอบแล้ว');
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'บันทึกความรับผิดชอบไม่สำเร็จ',
          error: true,
        );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (failed)
      return Center(
        child: TextButton(
          onPressed: () {
            setState(() => loading = true);
            load();
          },
          child: const Text('โหลดข้อมูลไม่สำเร็จ · ลองใหม่'),
        ),
      );
    final divisions = units.where((u) => u['type'] == 'DIV').toList();
    final chosen = divisions.where((u) => u['id'] == division).firstOrNull;
    Widget list() => Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('ฝ่ายและแผนกผู้ขอ'),
            const Divider(thickness: .6),
            ListTile(
              title: const Text('ทุกฝ่าย'),
              trailing: const Text('กำหนดพร้อมกัน'),
              selected: requester == null,
              selectedTileColor: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: .10),
              onTap: () => setState(() => selectRequester(null)),
            ),
            for (final unit in divisions) ...[
              const Divider(height: 1, thickness: .6),
              ListTile(
                title: Text('${unit['name']}'),
                trailing: assignments.any((a) => a['requesterId'] == unit['id'])
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.primary.withValues(alpha: .10),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'กำหนดแล้ว',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      )
                    : const Text('ยังไม่กำหนด'),
                selected: requester == unit['id'],
                selectedTileColor: Theme.of(
                  context,
                ).colorScheme.primary.withValues(alpha: .10),
                onTap: () => setState(
                  () => selectRequester((unit['id'] as num).toInt()),
                ),
              ),
            ],
          ],
        ),
      ),
    );
    Widget editor() => Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('ฝ่าย / แผนกที่รับผิดชอบ'),
            const Divider(thickness: .6),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                const Text('กำหนดสำหรับ'),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    requester == null
                        ? 'ทุกฝ่าย'
                        : divisions
                                  .where((u) => u['id'] == requester)
                                  .firstOrNull?['name']
                                  ?.toString() ??
                              '',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            TextFormField(
              key: ValueKey(division),
              initialValue: chosen?['name']?.toString() ?? '',
              readOnly: true,
              enabled: canEdit && !saving,
              decoration: ocrInput(
                context,
                'ฝ่ายที่รับผิดชอบ',
              ).copyWith(suffixIcon: const Icon(Icons.search)),
              onTap: chooseDivision,
            ),
            const SizedBox(height: 16),
            const Text('แผนกที่รับผิดชอบ'),
            if (division == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('เลือกฝ่ายเพื่อแสดงแผนก'),
              ),
            for (final unit in units.where(
              (u) => u['type'] == 'DEP' && u['parentId'] == division,
            ))
              CheckboxListTile(
                value: selectedDepartments.contains(unit['id']),
                title: Text('${unit['name']}'),
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: !canEdit || saving
                    ? null
                    : (value) => setState(() {
                        final id = (unit['id'] as num).toInt();
                        if (value == true) {
                          selectedDepartments.add(id);
                        } else {
                          selectedDepartments.remove(id);
                        }
                      }),
              ),
            if (canEdit) ...[
              const Divider(thickness: .6),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: saving ? null : save,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('บันทึก'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
    return SingleChildScrollView(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 700)
            return Column(children: [list(), editor()]);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 4, child: list()),
              const SizedBox(width: 12),
              Expanded(flex: 6, child: editor()),
            ],
          );
        },
      ),
    );
  }
}
