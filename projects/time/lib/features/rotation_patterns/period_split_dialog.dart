import 'package:flutter/material.dart';
import '../time/time_feature_host.dart';
import 'rotation_pattern_models.dart';
import 'rotation_pattern_repository.dart';
import '../shift_templates/shift_template_repository.dart';
import 'auto_rotation_dialog.dart';

class PeriodSplitDialog extends StatefulWidget {
  const PeriodSplitDialog({
    super.key,
    required this.repo,
    required this.id,
    required this.caption,
    required this.periods,
    required this.counts,
    required this.shifts,
    required this.editable,
  });
  final RotationPatternRepository repo;
  final int id;
  final String caption;
  final List<({DateTime start, DateTime end})> periods;
  final Map<String, int> counts;
  final List<ShiftOption> shifts;
  final bool editable;
  @override
  State<PeriodSplitDialog> createState() => _PeriodSplitDialogState();
}

class _PeriodSplitDialogState extends State<PeriodSplitDialog> {
  final Map<int, List<Map<String, dynamic>>> rows = {};
  final Map<int, Map<int, int?>> values = {};
  int active = 0;
  bool loading = false, saving = false;
  String search = '';
  String? error;
  String iso(DateTime d) => d.toIso8601String().substring(0, 10);
  String date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  String get path =>
      '${RotationPatternRepository.path}/${widget.id}/period-groups';
  List<Map<String, dynamic>> get changes => (rows[active] ?? [])
      .where((r) => values[active]![r['id']] != r['shiftId'])
      .toList();
  @override
  void initState() {
    super.initState();
    if (widget.periods.isNotEmpty) load(0);
  }

  Future<void> load(int i, {bool refresh = false}) async {
    setState(() {
      active = i;
      error = null;
    });
    if (!refresh && rows.containsKey(i)) return;
    setState(() => loading = true);
    final p = widget.periods[i];
    try {
      final data =
          await widget.repo.api.get(
                path,
                query: {'start': iso(p.start), 'end': iso(p.end)},
              )
              as List;
      final list = data
          .map((x) => Map<String, dynamic>.from(x as Map))
          .toList();
      if (mounted)
        setState(() {
          rows[i] = list;
          values[i] = {
            for (final r in list) r['id'] as int: r['shiftId'] as int?,
          };
          if (refresh) {
            widget.counts[iso(p.start)] = list
                .where((r) => r['shiftId'] != null)
                .length;
          }
        });
    } catch (e) {
      if (mounted) setState(() => error = timeErrorText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> save() async {
    final p = widget.periods[active];
    final edits = changes;
    final names = {for (final s in widget.shifts) s.id: s.name};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => TimeActionDialog(
        icon: Icons.fact_check_outlined,
        title: 'ยืนยันบันทึกกะกลุ่ม',
        maxWidth: 520,
        content: SizedBox(
          width: 450,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${date(p.start)} – ${date(p.end)}',
                style: TextStyle(color: timeUiTokens.primaryColor),
              ),
              for (final r in edits)
                Column(
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(r['name'].toString()),
                      subtitle: Text(
                        names[values[active]![r['id']]] ?? 'ยกเลิกกะที่กำหนด',
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: 0.6,
                      color: timeUiTokens.primaryColor.withAlpha(35),
                    ),
                  ],
                ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('ย้อนกลับ'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('ยืนยันบันทึก'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.repo.api.put(
        path,
        body: {
          'start': iso(p.start),
          'end': iso(p.end),
          'changes': [
            for (final r in edits)
              {
                'groupId': r['id'],
                'shiftId': values[active]![r['id']],
                'version': r['version'],
              },
          ],
        },
      );
      if (!mounted) return;
      final i = active;
      widget.counts[iso(p.start)] = values[i]!.values.whereType<int>().length;
      rows.remove(i);
      values.remove(i);
      await load(i);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => TimeActionDialog(
          icon: Icons.check_circle_outline,
          title: 'บันทึกข้อมูลสำเร็จ',
          content: Text(
            error == null
                ? 'บันทึกกะของกลุ่มในช่วงวันที่ที่เลือกแล้ว'
                : 'บันทึกกะของกลุ่มแล้ว แต่โหลดข้อมูลล่าสุดไม่สำเร็จ กรุณาลองเปิดช่วงวันที่อีกครั้ง',
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('ปิด'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        var message = timeErrorText(e);
        if (message.contains(' ช่วงที่กำลังกำหนด ') &&
            message.contains(' ซ้อนกับรอบ ')) {
          message = message
              .replaceFirst(' ช่วงที่กำลังกำหนด ', '\nช่วงที่กำลังกำหนด ')
              .replaceFirst(' ซ้อนกับรอบ ', '\n\nซ้อนกับรอบ ')
              .replaceFirst(' ช่วง ', '\nช่วงวันที่ ')
              .replaceFirst(' กะ ', '\nกะ ')
              .replaceFirst(
                ' กรุณาตรวจสอบและแก้ไขช่วงที่ซ้อนก่อนบันทึก',
                '\n\nกรุณาตรวจสอบและแก้ไขช่วงที่ซ้อนก่อนบันทึก',
              );
        }
        setState(() => error = message);
        await showDialog<void>(
          context: context,
          builder: (c) => TimeActionDialog(
            icon: Icons.error_outline,
            title: 'บันทึกข้อมูลไม่สำเร็จ',
            destructive: true,
            content: Text(
              message,
              style: TextStyle(color: Theme.of(c).colorScheme.error),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('ปิด'),
              ),
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> showGroups(int index) async {
    await load(index);
    if (!mounted || !rows.containsKey(index)) return;
    final period = widget.periods[index];
    final assigned = rows[index]!
        .where((row) => row['shiftId'] != null)
        .toList();
    final details = <int, String>{};
    final repo = ShiftTemplateRepository(widget.repo.api);
    for (final id in assigned.map((row) => row['shiftId'] as int).toSet()) {
      try {
        final shift = await repo.get(id);
        details[id] = shift.rules
            .map(
              (r) =>
                  '${r.name} ${r.inTime}${r.inDay == 1 ? ' (วันถัดไป)' : ''} – ${r.outTime}${r.outDay == 1 ? ' (วันถัดไป)' : ''}',
            )
            .join(', ');
      } catch (_) {
        details[id] = 'ไม่สามารถแสดงเวลากะได้';
      }
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('กลุ่มที่กำหนดกะ'),
            const SizedBox(height: 12),
            Divider(height: 1, thickness: .6, color: timeUiTokens.borderColor),
          ],
        ),
        content: SizedBox(
          width: 550,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${date(period.start)} – ${date(period.end)}'),
                if (assigned.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('ยังไม่มีกลุ่มที่บันทึกกะ'),
                  ),
                for (final row in assigned) ...[
                  ListTile(
                    title: Text(row['name'].toString()),
                    subtitle: Text(
                      '${row['shiftName'] ?? '-'} · ${details[row['shiftId']] ?? '-'}',
                    ),
                  ),
                  Divider(
                    height: 1,
                    thickness: .6,
                    color: timeUiTokens.borderColor,
                  ),
                ],
                const Text('เวลากะแสดงตามข้อมูลกะที่เปิดใช้งานปัจจุบัน'),
                const SizedBox(height: 12),
                Divider(
                  height: 1,
                  thickness: .6,
                  color: timeUiTokens.borderColor,
                ),
              ],
            ),
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('ปิด'),
          ),
        ],
      ),
    );
  }

  Future<void> openAutoRotation() async {
    final hasDraft = rows.entries.any(
      (entry) => entry.value.any(
        (row) => values[entry.key]![row['id']] != row['shiftId'],
      ),
    );
    if (hasDraft) {
      setState(() => error = 'กรุณาบันทึกหรือยกเลิกการแก้ไขกะที่ค้างอยู่ก่อน');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AutoRotationDialog(
        repo: widget.repo,
        id: widget.id,
        periods: widget.periods,
        shifts: widget.shifts,
        initial: active,
      ),
    );
    if (saved != true || !mounted) return;
    setState(() {
      rows.clear();
      values.clear();
      error = null;
    });
    try {
      final data =
          await widget.repo.api.get(
                '${RotationPatternRepository.path}/${widget.id}/period-counts',
              )
              as Map;
      widget.counts
        ..clear()
        ..addAll(Map<String, int>.from(data['counts'] as Map));
      await load(active);
    } catch (e) {
      if (mounted) setState(() => error = timeErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = (rows[active] ?? [])
        .where((r) => r['name'].toString().toLowerCase().contains(search))
        .toList();
    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('ช่วงวันที่', style: TextStyle(fontWeight: FontWeight.bold)),
        Expanded(
          child: ListView.separated(
            padding: EdgeInsets.zero,
            itemCount: widget.periods.length,
            separatorBuilder: (context, index) => Divider(
              height: 1,
              thickness: .6,
              color: timeUiTokens.borderColor,
            ),
            itemBuilder: (c, i) {
              final x = widget.periods[i];
              final n = widget.counts[iso(x.start)] ?? 0;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: loading || saving ? null : () => load(i),
                          style: TextButton.styleFrom(
                            backgroundColor: active == i
                                ? timeUiTokens.primaryColor.withValues(
                                    alpha: .10,
                                  )
                                : null,
                          ),
                          child: Text('${date(x.start)} – ${date(x.end)}'),
                        ),
                      ),
                    ),
                    FilledButton.tonal(
                      onPressed: loading || saving ? null : () => showGroups(i),
                      child: Text('$n กลุ่ม'),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
    final right = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'กะของกลุ่มตารางทำงาน',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            if (widget.editable)
              OutlinedButton.icon(
                onPressed: loading || saving ? null : openAutoRotation,
                icon: const Icon(Icons.autorenew),
                label: const Text('สลับกะอัตโนมัติ'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          decoration: const InputDecoration(
            labelText: 'ค้นหาชื่อกลุ่ม',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (v) => setState(() => search = v.trim().toLowerCase()),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : error != null && !rows.containsKey(active)
              ? Center(child: Text(error!))
              : ListView.separated(
                  itemCount: visible.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    thickness: .6,
                    color: timeUiTokens.borderColor,
                  ),
                  itemBuilder: (c, i) {
                    final r = visible[i];
                    final id = r['id'] as int;
                    final v = values[active]![id];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Expanded(child: Text(r['name'].toString())),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<int>(
                              key: ValueKey('${active}_$id'),
                              initialValue: v ?? 0,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'กะทำงาน',
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: 0,
                                  child: Text('ยังไม่กำหนด'),
                                ),
                                for (final s in widget.shifts)
                                  DropdownMenuItem(
                                    value: s.id,
                                    child: Text(
                                      s.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                if (v != null &&
                                    !widget.shifts.any((s) => s.id == v))
                                  DropdownMenuItem(
                                    value: v,
                                    child: Text(
                                      r['shiftName']?.toString() ?? 'กะเดิม',
                                    ),
                                  ),
                              ],
                              onChanged: !widget.editable || saving
                                  ? null
                                  : (x) => setState(
                                      () => values[active]![id] = x == 0
                                          ? null
                                          : x,
                                    ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        if (error != null && rows.containsKey(active))
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
    return PopScope(
      canPop: !saving,
      child: TimeActionDialog(
        icon: Icons.calendar_month_outlined,
        title: 'กำหนดกะตามช่วงวันที่',
        maxWidth: 1200,
        scrollable: false,
        content: SizedBox(
          width: 1100,
          height: 500,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.caption,
                style: TextStyle(color: timeUiTokens.primaryColor),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: LayoutBuilder(
                  builder: (c, b) => b.maxWidth < 650
                      ? Column(
                          children: [
                            SizedBox(height: 150, child: left),
                            const SizedBox(height: 12),
                            Expanded(child: right),
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(flex: 4, child: left),
                            const SizedBox(width: 24),
                            Expanded(flex: 6, child: right),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('ปิด'),
          ),
          if (widget.editable)
            OutlinedButton.icon(
              onPressed: loading || saving || !rows.containsKey(active)
                  ? null
                  : () => load(active, refresh: true),
              icon: const Icon(Icons.restore),
              label: const Text('คืนค่า'),
            ),
          if (widget.editable)
            FilledButton(
              onPressed:
                  loading ||
                      saving ||
                      !rows.containsKey(active) ||
                      changes.isEmpty
                  ? null
                  : save,
              child: Text(saving ? 'กำลังบันทึก' : 'ตรวจสอบก่อนบันทึก'),
            ),
        ],
      ),
    );
  }
}
