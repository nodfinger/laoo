import 'package:flutter/material.dart';
import '../../app/theme/workspace_theme_presets.dart';
import '../../core/notifications/notification_event_constants.dart';

class PostApprovalEventsDialog extends StatefulWidget {
  const PostApprovalEventsDialog({
    super.key,
    this.purchase = false,
    required this.initial,
    required this.canEdit,
  });

  final Set<String> initial;
  final bool canEdit;
  final bool purchase;

  @override
  State<PostApprovalEventsDialog> createState() =>
      PostApprovalEventsDialogState();
}

class PostApprovalEventsDialogState extends State<PostApprovalEventsDialog> {
  late final Set<String> selected = {...widget.initial}
    ..removeAll(
      widget.initial.contains(NotificationWorkflowEvents.closeOnAssigneeSave)
          ? [
              NotificationWorkflowEvents.receiveWork,
              NotificationWorkflowEvents.assignResponsibility,
              NotificationWorkflowEvents.startWork,
              NotificationWorkflowEvents.completed,
            ]
          : [],
    );

  late final Set<String> purchaseSteps = widget.initial.isEmpty
      ? {'RECEIVE_WORK', 'START_WORK'}
      : widget.initial.intersection({
          'RECEIVE_WORK',
          'ASSIGN_RESPONSIBILITY',
          'START_WORK',
          'RETURNED',
          'PAUSED',
          'ACKNOWLEDGED',
        });
  late String closer = widget.initial.contains('REQUESTER_CLOSE')
      ? 'REQUESTER_CLOSE'
      : 'COMPLETED';
  late String evaluation = widget.initial.contains('EVALUATE_LATER')
      ? 'EVALUATE_LATER'
      : widget.initial.contains('SEND_EVALUATION')
      ? 'SEND_EVALUATION'
      : 'NONE';
  Widget purchaseSettings() {
    final labels = NotificationWorkflowEvents.labels;
    final flow = [
      for (final step in [
        'RECEIVE_WORK',
        'ASSIGN_RESPONSIBILITY',
        'START_WORK',
      ])
        if (purchaseSteps.contains(step)) labels[step]!,
      if (closer == 'COMPLETED' && evaluation != 'SEND_EVALUATION')
        'เสร็จและปิดงาน'
      else
        'เสร็จงาน',
      if (evaluation == 'SEND_EVALUATION') 'ผู้ขอประเมิน',
      if (closer == 'REQUESTER_CLOSE')
        'ผู้ขอยืนยันปิดงาน'
      else if (evaluation == 'SEND_EVALUATION')
        'ผู้รับผิดชอบปิดงาน',
      if (closer != 'REQUESTER_CLOSE' && purchaseSteps.contains('ACKNOWLEDGED'))
        'รับทราบ (ผู้ขอ)',
    ];
    Widget choice(
      String title,
      String value,
      Map<String, String> choices,
      ValueChanged<String> change,
    ) => DropdownButtonFormField<String>(
      initialValue: value,
      decoration: InputDecoration(
        labelText: title,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(4)),
      ),
      isExpanded: true,
      style: Theme.of(context).textTheme.bodyMedium,
      items: [
        for (final e in choices.entries)
          DropdownMenuItem(value: e.key, child: Text(e.value)),
      ],
      onChanged: widget.canEdit ? (v) => setState(() => change(v!)) : null,
    );
    Widget group(List<String> codes, bool highlight) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final vertical = constraints.maxWidth < 600;
          return Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              for (final code in codes)
                SizedBox(
                  width: vertical
                      ? constraints.maxWidth
                      : (constraints.maxWidth - 24) / 3,
                  child: Container(
                    decoration: BoxDecoration(
                      color: highlight
                          ? workspaceThemeController.value.primary.withValues(
                              alpha: .08,
                            )
                          : null,
                      border: Border.all(
                        color: Theme.of(context).dividerColor,
                        width: .6,
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: CheckboxListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      value:
                          !(code == 'ACKNOWLEDGED' &&
                              closer == 'REQUESTER_CLOSE') &&
                          purchaseSteps.contains(code),
                      title: Text(
                        code == 'ACKNOWLEDGED'
                            ? 'รับทราบ (ผู้ขอ)'
                            : labels[code]!,
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                      activeColor: workspaceThemeController.value.primary,
                      onChanged:
                          widget.canEdit &&
                              !(code == 'ACKNOWLEDGED' &&
                                  closer == 'REQUESTER_CLOSE')
                          ? (value) => setState(() {
                              if (value == true) {
                                purchaseSteps.add(code);
                              } else {
                                purchaseSteps.remove(code);
                              }
                            })
                          : null,
                    ),
                  ),
                ),
            ],
          );
        },
      );
    }

    return ListView(
      children: [
        const Text(
          'ขั้นตอนการทำงาน',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        group(['RECEIVE_WORK', 'ASSIGN_RESPONSIBILITY', 'START_WORK'], true),
        const SizedBox(height: 20),
        const Text(
          'ตัวเลือกเพิ่มเติม',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        group(['RETURNED', 'PAUSED', 'ACKNOWLEDGED'], false),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final available = constraints.maxWidth;
            final closerWidth = available < 210 ? available : 210.0;
            final evaluationWidth = available < 350 ? available : 350.0;
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                SizedBox(
                  width: closerWidth,
                  child: choice(
                    'ผู้ปิดงาน',
                    closer,
                    {'COMPLETED': 'ผู้รับผิดชอบ', 'REQUESTER_CLOSE': 'ผู้ขอ'},
                    (v) {
                      closer = v;
                      if (v == 'REQUESTER_CLOSE')
                        purchaseSteps.remove('ACKNOWLEDGED');
                    },
                  ),
                ),
                SizedBox(
                  width: evaluationWidth,
                  child: choice(
                    'การประเมิน',
                    evaluation == 'NONE' ? 'NONE' : 'SEND',
                    {'NONE': 'ไม่ส่งประเมิน', 'SEND': 'ส่งเมื่อเสร็จงาน'},
                    (v) => evaluation = v == 'NONE' ? 'NONE' : 'EVALUATE_LATER',
                  ),
                ),
                if (evaluation != 'NONE')
                  SizedBox(
                    width: closerWidth,
                    child: CheckboxListTile(
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text('ต้องประเมินเสมอ'),
                      value: evaluation == 'SEND_EVALUATION',
                      onChanged: widget.canEdit
                          ? (v) => setState(
                              () => evaluation = v == true
                                  ? 'SEND_EVALUATION'
                                  : 'EVALUATE_LATER',
                            )
                          : null,
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: workspaceThemeController.value.primary.withValues(
              alpha: .08,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'ตัวอย่างลำดับงาน',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(flow.join(' · ')),
            ],
          ),
        ),
      ],
    );
  }

  bool get closeOnSave =>
      selected.contains(NotificationWorkflowEvents.closeOnAssigneeSave);

  @override
  Widget build(BuildContext context) {
    final primary = workspaceThemeController.value.primary;
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: widget.purchase ? 960 : 520,
          maxHeight: 620,
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'กำหนดเหตุการณ์หลังอนุมัติ',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Divider(thickness: .8),
              if (widget.purchase)
                Expanded(child: purchaseSettings())
              else ...[
                const Text('เลือกขั้นตอนดำเนินงานหลังอนุมัติ'),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.separated(
                    itemCount: NotificationWorkflowEvents.ordered.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: .6, thickness: .6),
                    itemBuilder: (context, index) {
                      final code = NotificationWorkflowEvents.ordered[index];
                      final locked =
                          closeOnSave &&
                          (index < 3 ||
                              code == NotificationWorkflowEvents.completed);
                      return CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: !locked && selected.contains(code),
                        activeColor: primary,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(
                          NotificationWorkflowEvents.labels[code] ?? code,
                        ),
                        subtitle:
                            code == NotificationWorkflowEvents.sendEvaluation
                            ? const Text('ผู้ขอประเมินก่อนปิดงาน')
                            : null,
                        onChanged: !widget.canEdit || locked
                            ? null
                            : (value) => setState(
                                () => value == true
                                    ? selected.add(code)
                                    : selected.remove(code),
                              ),
                      );
                    },
                  ),
                ),
                const Divider(height: 20, thickness: .8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: closeOnSave,
                  activeColor: primary,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    NotificationWorkflowEvents.labels[NotificationWorkflowEvents
                        .closeOnAssigneeSave]!,
                  ),
                  subtitle: Text(
                    selected.contains(NotificationWorkflowEvents.sendEvaluation)
                        ? 'เมื่อผู้รับผิดชอบกดบันทึก ระบบจะรอผู้ขอประเมินก่อนปิดงาน'
                        : 'เมื่อผู้รับผิดชอบกดบันทึก ระบบจะปิดงานทันที',
                  ),
                  onChanged: !widget.canEdit
                      ? null
                      : (value) => setState(() {
                          if (value == true) {
                            selected.add(
                              NotificationWorkflowEvents.closeOnAssigneeSave,
                            );
                            selected.removeAll([
                              NotificationWorkflowEvents.receiveWork,
                              NotificationWorkflowEvents.assignResponsibility,
                              NotificationWorkflowEvents.startWork,
                              NotificationWorkflowEvents.completed,
                            ]);
                          } else {
                            selected.remove(
                              NotificationWorkflowEvents.closeOnAssigneeSave,
                            );
                          }
                        }),
                ),
                if (closeOnSave)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 4),
                    child: Text(
                      'รับงาน, กำหนดผู้รับผิดชอบ, เริ่มงาน และปิดงานถูกปิดการเลือกอัตโนมัติ',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ),
                const Divider(thickness: .8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value:
                      !closeOnSave &&
                      NotificationWorkflowEvents.ordered.every(
                        selected.contains,
                      ),
                  activeColor: primary,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('เลือกทั้งหมด'),
                  onChanged: !widget.canEdit
                      ? null
                      : (value) => setState(() {
                          selected.clear();
                          if (value == true) {
                            selected.addAll(NotificationWorkflowEvents.ordered);
                          }
                        }),
                ),
                const Divider(thickness: .8),
              ],
              if (widget.purchase) const Divider(thickness: .8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('ปิด'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: !widget.canEdit
                        ? null
                        : () => Navigator.pop(
                            context,
                            widget.purchase
                                ? {
                                    ...purchaseSteps.where(
                                      (step) =>
                                          closer != 'REQUESTER_CLOSE' ||
                                          step != 'ACKNOWLEDGED',
                                    ),
                                    'FINISH_WORK',
                                    closer,
                                    if (evaluation != 'NONE') evaluation,
                                  }
                                : selected,
                          ),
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
