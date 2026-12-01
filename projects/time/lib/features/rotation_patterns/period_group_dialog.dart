import 'package:flutter/material.dart';
import '../time/time_feature_host.dart';
import 'rotation_pattern_models.dart';
import 'rotation_pattern_repository.dart';

Future<int?> editPeriodGroups(
  BuildContext context,
  RotationPatternRepository repo,
  int pattern,
  String caption,
  String start,
  String end,
  List<ShiftOption> shifts,
) async {
  final path = '${RotationPatternRepository.path}/$pattern/period-groups';
  final groups =
      (await repo.api.get(path, query: {'start': start, 'end': end}) as List)
          .cast<Map>();
  if (!context.mounted) return null;
  final selected = {
    for (final g in groups) g['id'] as int: g['shiftId'] as int?,
  };
  final names = {
    for (final g in groups)
      if (g['shiftId'] != null) g['shiftId'] as int: g['shiftName'].toString(),
    for (final s in shifts) s.id: s.name,
  };
  var search = '';
  var review = false;
  var busy = false;
  String? error;
  return showDialog<int>(
    context: context,
    barrierDismissible: false,
    builder: (c) => StatefulBuilder(
      builder: (c, update) {
        final changes = groups
            .where((g) => selected[g['id']] != g['shiftId'])
            .toList();
        final visible = review
            ? changes
            : groups
                  .where(
                    (g) => g['name'].toString().toLowerCase().contains(search),
                  )
                  .toList();
        return PopScope(
          canPop: !busy,
          child: TimeActionDialog(
            icon: Icons.groups_outlined,
            title: review ? 'ยืนยันบันทึกกะกลุ่ม' : 'กำหนดกะแต่ละกลุ่ม',
            maxWidth: 780,
            scrollable: false,
            content: SizedBox(
              width: 720,
              height: 430,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    caption,
                    style: TextStyle(color: timeUiTokens.primaryColor),
                  ),
                  if (!review)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: TextField(
                        decoration: const InputDecoration(
                          labelText: 'ค้นหาชื่อกลุ่ม',
                          prefixIcon: Icon(Icons.search),
                        ),
                        onChanged: (v) =>
                            update(() => search = v.trim().toLowerCase()),
                      ),
                    ),
                  Expanded(
                    child: visible.isEmpty
                        ? const Center(child: Text('ไม่พบกลุ่มตารางทำงาน'))
                        : ListView.separated(
                            itemCount: visible.length,
                            separatorBuilder: (_, __) => Divider(
                              height: 1,
                              thickness: .6,
                              color: timeUiTokens.borderColor,
                            ),
                            itemBuilder: (c, i) {
                              final g = visible[i];
                              final id = g['id'] as int;
                              final name = Text(g['name'].toString());
                              final field = review
                                  ? Text(
                                      names[selected[id]] ?? 'ยกเลิกกะที่กำหนด',
                                    )
                                  : DropdownButtonFormField<int>(
                                      key: ValueKey(id),
                                      initialValue: selected[id] ?? 0,
                                      isExpanded: true,
                                      decoration: const InputDecoration(
                                        labelText: 'กะทำงาน',
                                      ),
                                      items: [
                                        const DropdownMenuItem(
                                          value: 0,
                                          child: Text('ยังไม่กำหนด'),
                                        ),
                                        for (final s in shifts)
                                          DropdownMenuItem(
                                            value: s.id,
                                            child: Text(
                                              s.name,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        if (selected[id] != null &&
                                            !shifts.any(
                                              (s) => s.id == selected[id],
                                            ))
                                          DropdownMenuItem(
                                            value: selected[id],
                                            child: Text(
                                              names[selected[id]] ?? 'กะเดิม',
                                            ),
                                          ),
                                      ],
                                      onChanged: (v) => update(
                                        () => selected[id] = v == 0 ? null : v,
                                      ),
                                    );
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: LayoutBuilder(
                                  builder: (c, size) => size.maxWidth < 420
                                      ? Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            name,
                                            const SizedBox(height: 6),
                                            field,
                                          ],
                                        )
                                      : Row(
                                          children: [
                                            Expanded(child: name),
                                            Expanded(child: field),
                                          ],
                                        ),
                                ),
                              );
                            },
                          ),
                  ),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(color: Theme.of(c).colorScheme.error),
                    ),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () {
                        if (review) {
                          update(() {
                            review = false;
                            search = '';
                            error = null;
                          });
                        } else {
                          Navigator.pop(c);
                        }
                      },
                child: Text(review ? 'ย้อนกลับ' : 'ยกเลิก'),
              ),
              FilledButton(
                onPressed: busy || changes.isEmpty
                    ? null
                    : () async {
                        if (!review) {
                          update(() => review = true);
                          return;
                        }
                        update(() {
                          busy = true;
                          error = null;
                        });
                        try {
                          await repo.api.put(
                            path,
                            body: {
                              'start': start,
                              'end': end,
                              'changes': [
                                for (final g in changes)
                                  {
                                    'groupId': g['id'],
                                    'shiftId': selected[g['id']],
                                    'version': g['version'],
                                  },
                              ],
                            },
                          );
                          if (c.mounted)
                            Navigator.pop(
                              c,
                              selected.values.whereType<int>().length,
                            );
                        } catch (e) {
                          if (c.mounted)
                            update(() {
                              busy = false;
                              error = timeErrorText(e);
                            });
                        }
                      },
                child: Text(
                  busy
                      ? 'กำลังบันทึก'
                      : review
                      ? 'ยืนยันบันทึก'
                      : 'ตรวจสอบก่อนบันทึก',
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}
