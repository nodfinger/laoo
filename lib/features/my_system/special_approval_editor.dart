import 'dart:collection';

import 'package:flutter/material.dart';
import '../../app/theme/laoo_typography.dart';
import '../company/ocr/business_card_ocr_ui.dart';

/// Edits one reusable mixed route; persistence remains the parent dialog's responsibility.
class SpecialApprovalEditor extends StatefulWidget {
  const SpecialApprovalEditor({
    super.key,
    required this.segments,
    required this.positions,
    required this.employees,
    required this.enabled,
  });
  final List<Map<String, dynamic>> segments;
  final Map<String, String> positions;
  final List<Map<String, dynamic>> employees;
  final bool enabled;

  @override
  State<SpecialApprovalEditor> createState() => _SpecialApprovalEditorState();
}

class _SpecialApprovalEditorState extends State<SpecialApprovalEditor> {
  final Set<Map<String, dynamic>> collapsed = HashSet.identity();

  Map<String, dynamic> newSegment() => {
    'type': 'LEVEL',
    'levelsUp': 1,
    'condition': 'ANY',
    'positions': <String>[],
    'employees': <int>[],
  };

  String segmentSummary(Map<String, dynamic> segment) {
    if (segment['type'] == 'LEVEL') {
      return 'ตามระดับตำแหน่งงาน · ${segment['levelsUp'] ?? 1} ระดับ';
    }
    final isPosition = segment['type'] == 'POSITION';
    final selection = (segment[isPosition ? 'positions' : 'employees'] as List);
    final names = <String>[];
    for (final value in selection) {
      if (isPosition) {
        names.add(widget.positions[value.toString()] ?? 'ไม่พบตำแหน่ง');
      } else {
        final matches = widget.employees.where(
          (employee) => employee['id'] == value,
        );
        if (matches.isEmpty) {
          names.add('ไม่พบพนักงาน');
        } else {
          final employee = matches.first;
          final nickname = '${employee['nickname'] ?? ''}'.trim();
          names.add(
            '${employee['name'] ?? ''}${nickname.isEmpty ? '' : ' ($nickname)'}',
          );
        }
      }
    }
    final type = isPosition ? 'ตามตำแหน่งงานแบบเจาะจง' : 'ตามพนักงานแบบเจาะจง';
    final condition = segment['condition'] == 'ALL'
        ? 'อนุมัติครบทุกคนหรือทุกตำแหน่ง'
        : 'อนุมัติคนใดคนหนึ่ง';
    return '$type · $condition · ${names.isEmpty ? 'ยังไม่ได้เลือกข้อมูล' : names.join(', ')}';
  }

  String selectedName(bool isPosition, dynamic id) {
    if (isPosition) return widget.positions[id.toString()] ?? 'ไม่พบตำแหน่ง';
    final matches = widget.employees.where((employee) => employee['id'] == id);
    if (matches.isEmpty) return 'ไม่พบพนักงาน';
    final employee = matches.first;
    final nickname = '${employee['nickname'] ?? ''}'.trim();
    return '${employee['name'] ?? ''}${nickname.isEmpty ? '' : ' ($nickname)'}';
  }

  Future<void> chooseItems(Map<String, dynamic> segment) async {
    final isPosition = segment['type'] == 'POSITION';
    final key = isPosition ? 'positions' : 'employees';
    final selected = List<dynamic>.from(segment[key] as List);
    final departments =
        widget.employees
            .map((e) => '${e['department'] ?? ''}'.trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    String? department = departments.isEmpty ? null : departments.first;
    var query = '';
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final choices = isPosition
              ? widget.positions.entries
                    .where(
                      (p) =>
                          '${p.key} ${p.value}'.toLowerCase().contains(query),
                    )
                    .map(
                      (p) => (id: p.key as dynamic, name: p.value, detail: ''),
                    )
                    .toList()
              : widget.employees
                    .where(
                      (e) =>
                          (department == null ||
                              e['department'] == department) &&
                          '${e['name']} ${e['nickname']} ${e['department']}'
                              .toLowerCase()
                              .contains(query),
                    )
                    .map(
                      (e) => (
                        id: e['id'] as dynamic,
                        name: selectedName(false, e['id']),
                        detail: '${e['department'] ?? ''}',
                      ),
                    )
                    .toList();
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
            title: Text(isPosition ? 'เลือกตำแหน่งงาน' : 'เลือกพนักงาน'),
            content: SizedBox(
              width: 600,
              height: MediaQuery.sizeOf(context).height * .55,
              child: Column(
                children: [
                  const Divider(thickness: .6),
                  const SizedBox(height: 12),
                  if (!isPosition) ...[
                    DropdownButtonFormField<String>(
                      initialValue: department,
                      isExpanded: true,
                      decoration: ocrInput(context, 'แผนก'),
                      items: [
                        const DropdownMenuItem<String>(
                          value: null,
                          child: Text('ทุกแผนก'),
                        ),
                        ...departments.map(
                          (d) => DropdownMenuItem(value: d, child: Text(d)),
                        ),
                      ],
                      onChanged: (value) => update(() => department = value),
                    ),
                    const SizedBox(height: 18),
                  ],
                  TextField(
                    decoration: ocrInput(
                      context,
                      isPosition ? 'ค้นหาตำแหน่ง' : 'ค้นหาพนักงาน',
                      icon: Icons.search,
                    ),
                    onChanged: (value) =>
                        update(() => query = value.trim().toLowerCase()),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: choices.isEmpty
                        ? const Center(child: Text('ไม่พบข้อมูล'))
                        : ListView.separated(
                            itemCount: choices.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1, thickness: .6),
                            itemBuilder: (context, index) {
                              final item = choices[index];
                              return CheckboxListTile(
                                dense: true,
                                title: Text(item.name),
                                subtitle: item.detail.isEmpty
                                    ? null
                                    : Text(item.detail),
                                value: selected.contains(item.id),
                                onChanged: (value) => update(() {
                                  if (value == true) {
                                    if (!selected.contains(item.id))
                                      selected.add(item.id);
                                  } else {
                                    selected.remove(item.id);
                                  }
                                }),
                              );
                            },
                          ),
                  ),
                  const Divider(thickness: .6),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('ยกเลิก'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('เลือก'),
              ),
            ],
          );
        },
      ),
    );
    if (result == true &&
        mounted &&
        widget.segments.any((item) => identical(item, segment))) {
      setState(
        () => segment[key] = isPosition
            ? selected.cast<String>().toList()
            : selected.cast<int>().toList(),
      );
    }
  }

  Widget selectedTable(Map<String, dynamic> segment) {
    final isPosition = segment['type'] == 'POSITION';
    final list = segment[isPosition ? 'positions' : 'employees'] as List;
    if (list.isEmpty)
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('ยังไม่ได้เลือกข้อมูล'),
      );
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          color: Theme.of(context).colorScheme.primary.withValues(alpha: .1),
          child: Row(
            children: [
              const SizedBox(width: 48, child: Text('ลำดับ')),
              Expanded(child: Text(isPosition ? 'ตำแหน่งงาน' : 'พนักงาน')),
              const SizedBox(
                width: 144,
                child: Text('จัดการ', textAlign: TextAlign.center),
              ),
            ],
          ),
        ),
        for (var index = 0; index < list.length; index++) ...[
          Row(
            children: [
              SizedBox(width: 48, child: Text('${index + 1}')),
              Expanded(child: Text(selectedName(isPosition, list[index]))),
              IconButton(
                tooltip: 'เลื่อนขึ้น',
                onPressed: widget.enabled && index > 0
                    ? () => setState(() {
                        final item = list.removeAt(index);
                        list.insert(index - 1, item);
                      })
                    : null,
                icon: const Icon(Icons.arrow_upward),
              ),
              IconButton(
                tooltip: 'เลื่อนลง',
                onPressed: widget.enabled && index + 1 < list.length
                    ? () => setState(() {
                        final item = list.removeAt(index);
                        list.insert(index + 1, item);
                      })
                    : null,
                icon: const Icon(Icons.arrow_downward),
              ),
              IconButton(
                tooltip: 'ลบ',
                onPressed: widget.enabled
                    ? () => setState(() => list.removeAt(index))
                    : null,
                icon: Icon(
                  Icons.delete_outline,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ),
          const Divider(height: 1, thickness: .6),
        ],
      ],
    );
  }

  Widget buildTimeline(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final items = <Widget>[
      timelineItem(context, '●', 'ผู้จัดทำเอกสาร', 'เริ่มต้นสายอนุมัติ', true),
      for (var i = 0; i < widget.segments.length; i++)
        timelineItem(
          context,
          '${i + 1}',
          'ขั้นที่ ${i + 1}',
          '${segmentSummary(widget.segments[i])}${widget.segments[i]['type'] == 'LEVEL' ? (i == 0 ? '\nเริ่มนับจากผู้จัดทำ' : '\nเริ่มนับจากผู้อนุมัติคนสุดท้ายของขั้นก่อนหน้า') : ''}',
          false,
        ),
    ];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: .05),
        border: Border.all(color: theme.dividerColor, width: .6),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('ตัวอย่างลำดับการอนุมัติ', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            'รายชื่อตามระดับจริงจะคำนวณเมื่อถึงขั้นนั้น',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < items.length; i++) ...[
            Stack(
              clipBehavior: Clip.none,
              children: [
                if (i < items.length - 1)
                  Positioned(
                    left: 13,
                    top: 14,
                    bottom: -30,
                    child: Container(
                      width: 2,
                      color: primary.withValues(alpha: .48),
                    ),
                  ),
                items[i],
              ],
            ),
            if (i < items.length - 1) const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }

  Widget timelineItem(
    BuildContext context,
    String marker,
    String title,
    String detail,
    bool owner,
  ) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: owner ? theme.colorScheme.surface : primary,
            shape: BoxShape.circle,
            border: Border.all(color: primary, width: owner ? 2 : 1),
          ),
          child: Text(
            marker,
            style: theme.textTheme.bodySmall?.copyWith(
              color: owner ? primary : theme.colorScheme.onPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              border: Border.all(color: theme.dividerColor, width: .6),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(detail, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textStyle = businessCardOcrUi(context).inputStyle.copyWith(
      fontSize: LaooTypography.comboBox,
      color: theme.colorScheme.onSurface,
    );
    final editor = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'เพิ่มขั้นตามลำดับ โดยขั้นตามระดับหลังขั้นอื่นอ้างอิงผู้อนุมัติคนสุดท้ายของขั้นก่อนหน้า',
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < widget.segments.length; i++) ...[
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: theme.dividerColor, width: .6),
              borderRadius: BorderRadius.circular(4),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => setState(() {
                      final segment = widget.segments[i];
                      if (!collapsed.add(segment)) collapsed.remove(segment);
                    }),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ขั้นที่ ${i + 1}',
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            segmentSummary(widget.segments[i]),
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'เลื่อนขึ้น',
                  onPressed: widget.enabled && i > 0
                      ? () => setState(() {
                          final item = widget.segments.removeAt(i);
                          widget.segments.insert(i - 1, item);
                        })
                      : null,
                  icon: const Icon(Icons.arrow_upward),
                ),
                IconButton(
                  tooltip: 'เลื่อนลง',
                  onPressed: widget.enabled && i + 1 < widget.segments.length
                      ? () => setState(() {
                          final item = widget.segments.removeAt(i);
                          widget.segments.insert(i + 1, item);
                        })
                      : null,
                  icon: const Icon(Icons.arrow_downward),
                ),
                IconButton(
                  tooltip: 'ลบขั้น',
                  onPressed: widget.enabled
                      ? () => setState(() {
                          collapsed.remove(widget.segments[i]);
                          widget.segments.removeAt(i);
                        })
                      : null,
                  icon: Icon(
                    Icons.delete_outline,
                    color: theme.colorScheme.error,
                  ),
                ),
                IconButton(
                  tooltip: collapsed.contains(widget.segments[i])
                      ? 'ขยายขั้น'
                      : 'ย่อขั้น',
                  onPressed: () => setState(() {
                    final segment = widget.segments[i];
                    if (!collapsed.add(segment)) collapsed.remove(segment);
                  }),
                  icon: Icon(
                    collapsed.contains(widget.segments[i])
                        ? Icons.expand_more
                        : Icons.expand_less,
                  ),
                ),
              ],
            ),
          ),
          if (!collapsed.contains(widget.segments[i]))
            KeyedSubtree(
              key: ObjectKey(widget.segments[i]),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: widget.segments[i]['type'] as String,
                      decoration: ocrInput(context, 'รูปแบบของขั้น'),
                      isExpanded: true,
                      style: textStyle,
                      items: const [
                        DropdownMenuItem(
                          value: 'LEVEL',
                          child: Text('ตามระดับตำแหน่งงาน'),
                        ),
                        DropdownMenuItem(
                          value: 'POSITION',
                          child: Text('ตามตำแหน่งงานแบบเจาะจง'),
                        ),
                        DropdownMenuItem(
                          value: 'EMPLOYEE',
                          child: Text('ตามพนักงานแบบเจาะจง'),
                        ),
                      ],
                      onChanged: !widget.enabled
                          ? null
                          : (value) => setState(() {
                              final segment = widget.segments[i];
                              segment['type'] = value;
                              segment['levelsUp'] = value == 'LEVEL' ? 1 : null;
                              segment['condition'] = 'ANY';
                              segment['positions'] = <String>[];
                              segment['employees'] = <int>[];
                            }),
                    ),
                    const SizedBox(height: 18),
                    if (widget.segments[i]['type'] == 'LEVEL')
                      DropdownButtonFormField<int>(
                        initialValue: widget.segments[i]['levelsUp'] as int,
                        isExpanded: true,
                        style: textStyle,
                        decoration: ocrInput(context, 'จำนวนระดับขึ้นไป'),
                        items: [
                          for (var n = 1; n <= 50; n++)
                            DropdownMenuItem(value: n, child: Text('$n ระดับ')),
                        ],
                        onChanged: !widget.enabled
                            ? null
                            : (value) => setState(
                                () => widget.segments[i]['levelsUp'] = value,
                              ),
                      )
                    else ...[
                      DropdownButtonFormField<String>(
                        initialValue: widget.segments[i]['condition'] as String,
                        isExpanded: true,
                        style: textStyle,
                        decoration: ocrInput(context, 'เงื่อนไขในขั้น'),
                        items: const [
                          DropdownMenuItem(
                            value: 'ANY',
                            child: Text('อนุมัติคนใดคนหนึ่ง'),
                          ),
                          DropdownMenuItem(
                            value: 'ALL',
                            child: Text('อนุมัติครบทุกคนหรือทุกตำแหน่ง'),
                          ),
                        ],
                        onChanged: !widget.enabled
                            ? null
                            : (value) => setState(
                                () => widget.segments[i]['condition'] = value,
                              ),
                      ),
                      const SizedBox(height: 18),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: widget.enabled
                              ? () => chooseItems(widget.segments[i])
                              : null,
                          icon: const Icon(Icons.search),
                          label: Text(
                            widget.segments[i]['type'] == 'POSITION'
                                ? 'เลือกตำแหน่งงาน'
                                : 'เลือกพนักงาน',
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      selectedTable(widget.segments[i]),
                    ],
                  ],
                ),
              ),
            ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: !widget.enabled
                ? null
                : () => setState(() => widget.segments.add(newSegment())),
            icon: const Icon(Icons.add),
            label: const Text('เพิ่มขั้น'),
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final timeline = buildTimeline(context);
        if (constraints.maxWidth < 680) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [editor, const SizedBox(height: 16), timeline],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: editor),
            const SizedBox(width: 16),
            Expanded(child: timeline),
          ],
        );
      },
    );
  }
}
