import 'package:flutter/material.dart';
import '../time/time_feature_host.dart';
import 'rotation_pattern_models.dart';
import 'rotation_pattern_repository.dart';

class AutoRotationDialog extends StatefulWidget {
  const AutoRotationDialog({
    super.key,
    required this.repo,
    required this.id,
    required this.periods,
    required this.shifts,
    required this.initial,
  });
  final RotationPatternRepository repo;
  final int id, initial;
  final List<({DateTime start, DateTime end})> periods;
  final List<ShiftOption> shifts;
  @override
  State<AutoRotationDialog> createState() => _AutoRotationDialogState();
}

class _AutoRotationDialogState extends State<AutoRotationDialog> {
  late int start = widget.initial;
  int? group1, group2, shift1, shift2;
  List<Map<String, dynamic>> groups = [];
  List<Map<String, dynamic>> preview = [];
  bool busy = false;
  String? error;
  String iso(DateTime d) => d.toIso8601String().substring(0, 10);
  String date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  String get path =>
      '${RotationPatternRepository.path}/${widget.id}/period-groups';
  @override
  void initState() {
    super.initState();
    loadGroups();
  }

  Future<void> loadGroups() async {
    setState(() => busy = true);
    try {
      final p = widget.periods[start];
      final result =
          await widget.repo.api.get(
                path,
                query: {'start': iso(p.start), 'end': iso(p.end)},
              )
              as List;
      if (mounted)
        setState(
          () => groups = result
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList(),
        );
    } catch (e) {
      if (mounted) setState(() => error = timeErrorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> generate() async {
    if (group1 == null ||
        group2 == null ||
        shift1 == null ||
        shift2 == null ||
        group1 == group2 ||
        shift1 == shift2) {
      setState(() => error = 'กรุณาเลือกสองกลุ่มและกะเริ่มต้นที่แตกต่างกัน');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      preview = [];
    });
    try {
      final result = <Map<String, dynamic>>[];
      for (var i = start; i < widget.periods.length; i++) {
        final p = widget.periods[i];
        final data =
            await widget.repo.api.get(
                  path,
                  query: {'start': iso(p.start), 'end': iso(p.end)},
                )
                as List;
        final list = data
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        final changes = <Map<String, dynamic>>[];
        for (final entry in [
          (id: group1!, shift: (i - start).isEven ? shift1! : shift2!),
          (id: group2!, shift: (i - start).isEven ? shift2! : shift1!),
        ]) {
          final matches = list.where((r) => r['id'] == entry.id);
          if (matches.isEmpty)
            throw StateError('ไม่พบกลุ่มที่เลือก กรุณาโหลดข้อมูลใหม่');
          final row = matches.first;
          if (row['shiftId'] != entry.shift)
            changes.add({
              'groupId': entry.id,
              'shiftId': entry.shift,
              'version': row['version'],
            });
        }
        result.add({
          'start': iso(p.start),
          'end': iso(p.end),
          'changes': changes,
          'assignments': [
            {
              'groupId': group1,
              'shiftId': (i - start).isEven ? shift1 : shift2,
            },
            {
              'groupId': group2,
              'shiftId': (i - start).isEven ? shift2 : shift1,
            },
          ],
        });
      }
      if (mounted) setState(() => preview = result);
    } catch (e) {
      if (mounted) setState(() => error = timeErrorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    final pending = preview
        .where((p) => (p['changes'] as List).isNotEmpty)
        .toList();
    if (pending.isEmpty) {
      setState(() => error = 'กะที่บันทึกไว้ตรงกับผลสลับแล้ว');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('ยืนยันสลับกะอัตโนมัติ'),
            const SizedBox(height: 12),
            Divider(height: 1, thickness: .6, color: timeUiTokens.borderColor),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'บันทึกการเปลี่ยนแปลง ${pending.length} ช่วงวันที่ ข้อมูลกะเดิมของกลุ่มที่เลือกในช่วงเหล่านี้จะถูกแทนที่',
            ),
            const SizedBox(height: 16),
            Divider(height: 1, thickness: .6, color: timeUiTokens.borderColor),
          ],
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
    if (confirmed != true || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.repo.api.put('$path/batch', body: pending);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        final reason = timeErrorText(e);
        setState(() => error = reason);
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('บันทึกข้อมูลไม่สำเร็จ'),
                const SizedBox(height: 12),
                Divider(
                  height: 1,
                  thickness: .6,
                  color: timeUiTokens.borderColor,
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '$reason\nกรุณาตรวจสอบข้อมูลและวันที่มีผล แล้วลองอีกครั้ง',
                  style: TextStyle(color: Theme.of(c).colorScheme.error),
                ),
                const SizedBox(height: 16),
                Divider(
                  height: 1,
                  thickness: .6,
                  color: timeUiTokens.borderColor,
                ),
              ],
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
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget select(
      String label,
      int? value,
      List<DropdownMenuItem<int>> items,
      ValueChanged<int?> change,
    ) => DropdownButtonFormField<int>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: items,
      onChanged: busy
          ? null
          : (v) => setState(() {
              change(v);
              preview = [];
              error = null;
            }),
    );
    final groupItems = [
      for (final g in groups)
        DropdownMenuItem<int>(
          value: g['id'] as int,
          child: Text(g['name'].toString(), overflow: TextOverflow.ellipsis),
        ),
    ];
    final shiftItems = [
      for (final s in widget.shifts)
        DropdownMenuItem<int>(
          value: s.id,
          child: Text(s.name, overflow: TextOverflow.ellipsis),
        ),
    ];
    final groupNames = {for (final g in groups) g['id']: g['name'].toString()};
    final shiftNames = {for (final s in widget.shifts) s.id: s.name};
    return PopScope(
      canPop: !busy,
      child: TimeActionDialog(
        icon: Icons.autorenew,
        title: 'สลับกะอัตโนมัติ',
        maxWidth: 900,
        scrollable: false,
        content: SizedBox(
          width: 820,
          height: 480,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 12),
              select('ช่วงวันที่เริ่มต้น', start, [
                for (var i = 0; i < widget.periods.length; i++)
                  DropdownMenuItem(
                    value: i,
                    child: Text(
                      '${date(widget.periods[i].start)} – ${date(widget.periods[i].end)}',
                    ),
                  ),
              ], (v) => start = v!),
              const SizedBox(height: 12),
              for (var i = 0; i < 2; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: select(
                          'กลุ่มตารางทำงาน ${i + 1}',
                          i == 0 ? group1 : group2,
                          groupItems,
                          (v) {
                            if (i == 0) {
                              group1 = v;
                            } else {
                              group2 = v;
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: select(
                          'กะเริ่มต้น',
                          i == 0 ? shift1 : shift2,
                          shiftItems,
                          (v) {
                            if (i == 0) {
                              shift1 = v;
                            } else {
                              shift2 = v;
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              OutlinedButton.icon(
                onPressed: busy ? null : generate,
                icon: const Icon(Icons.autorenew),
                label: const Text('ช่วยสลับกะ'),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              Expanded(
                child: preview.isEmpty
                    ? const Center(
                        child: Text('เลือกกลุ่มและกะเริ่มต้น แล้วกดช่วยสลับกะ'),
                      )
                    : ListView(
                        children: [
                          for (final period in preview) ...[
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                '${date(DateTime.parse(period['start'] as String))} – ${date(DateTime.parse(period['end'] as String))}',
                                style: TextStyle(
                                  color: timeUiTokens.primaryColor,
                                ),
                              ),
                            ),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final assignments =
                                    period['assignments'] as List;
                                return Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final change in assignments)
                                      SizedBox(
                                        width: constraints.maxWidth < 420
                                            ? constraints.maxWidth
                                            : (constraints.maxWidth - 8) / 2,
                                        child: Card(
                                          child: Padding(
                                            padding: const EdgeInsets.all(12),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  groupNames[change['groupId']] ??
                                                      '',
                                                  style: Theme.of(
                                                    context,
                                                  ).textTheme.bodyLarge,
                                                ),
                                                Text(
                                                  shiftNames[change['shiftId']] ??
                                                      '',
                                                  style: Theme.of(
                                                    context,
                                                  ).textTheme.bodyLarge,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                            Divider(
                              height: 16,
                              thickness: .6,
                              color: timeUiTokens.borderColor,
                            ),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: busy ? null : () => Navigator.pop(context, false),
            child: const Text('ปิด'),
          ),
          FilledButton(
            onPressed: busy || preview.isEmpty ? null : save,
            child: Text(busy ? 'กำลังดำเนินการ' : 'ตรวจสอบก่อนบันทึก'),
          ),
        ],
      ),
    );
  }
}
