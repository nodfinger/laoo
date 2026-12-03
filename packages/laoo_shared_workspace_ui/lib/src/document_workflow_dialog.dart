import 'delegated_action_log.dart';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// One work dialog for all document adapters. The server supplies allowed actions.
class DocumentWorkflowDialog extends StatefulWidget {
  const DocumentWorkflowDialog({
    super.key,
    required this.load,
    this.read,
    this.documentNumber,
    this.loadApproval,
    this.createdAt,
    this.creatorName,
    required this.perform,
    required this.onSuccess,
    this.onMessage,
    this.dateFormatter,
  });
  final Future<dynamic> Function() load;
  final String? documentNumber;
  final Future<dynamic> Function()? loadApproval;
  final dynamic createdAt;
  final String? creatorName;
  final Future<dynamic> Function(Map<String, String>)? read;
  final Future<dynamic> Function(Map<String, dynamic>) perform;
  final VoidCallback onSuccess;
  final void Function(String message, bool error)? onMessage;
  final String Function(DateTime)? dateFormatter;

  @override
  State<DocumentWorkflowDialog> createState() => _DocumentWorkflowDialogState();
}

class _DocumentWorkflowDialogState extends State<DocumentWorkflowDialog> {
  final remark = TextEditingController();
  Map<String, dynamic>? data;
  String? error;

  void showError(String message) {
    setState(() {
      error = message;
    });
    widget.onMessage?.call(message, true);
  }

  int? assignee;
  int? score;
  String? secondary;
  bool busy = false;
  int? taskId;
  bool approvalTab = false;
  bool historyTab = false;
  Future<dynamic>? approvalFuture;
  final uploads = <PlatformFile>[];
  final Map<String, Future<dynamic>> historyFiles = {};
  static const labels = <String, String>{
    'FINISH_WORK': 'เสร็จงาน',
    'WORK_FINISHED': 'รอผู้ขอปิดงาน',
    'REQUESTER_CLOSE': 'ผู้ขอยืนยันปิดงาน',
    'DELETE_ATTACHMENT': 'ลบไฟล์แนบ',
    'APPROVED': 'อนุมัติแล้ว',
    'APPROVE': 'อนุมัติ',
    'SUBMITTED': 'ส่งขออนุมัติ',
    'REJECTED': 'ไม่อนุมัติ',
    'RETURN': 'ตีกลับ',
    'HOLD': 'พักเอกสาร',
    'WITHDRAW': 'ย้อนกลับเป็นแบบร่าง',
    'CANCEL': 'ยกเลิก',
    'CANCELLED': 'ยกเลิก',
    'PROGRESS': 'บันทึกความคืบหน้า',
    'REQUESTER_NOTE': 'บันทึกประวัติทำงาน',
    'NEW': 'ยังไม่รับงาน',
    'RECEIVED': 'รับงานแล้ว',
    'ASSIGNED': 'กำหนดผู้รับผิดชอบแล้ว',
    'IN_PROGRESS': 'กำลังดำเนินการ',
    'PAUSED': 'หยุดชั่วคราว',
    'RETURNED': 'ตีกลับ',
    'REQUESTER_RETURN': 'ตีกลับ',
    'WAITING_EVALUATION': 'รอผู้ขอประเมิน',
    'EVALUATED': 'ประเมินแล้ว',
    'COMPLETED': 'ปิดงาน',
    'RECEIVE_WORK': 'รับงาน',
    'ASSIGN_RESPONSIBILITY': 'กำหนดผู้รับผิดชอบ',
    'START_WORK': 'เริ่มงาน',
    'SEND_EVALUATION': 'ส่งประเมิน',
    'EVALUATE': 'บันทึกผลประเมิน',
    'ACKNOWLEDGED': 'รับทราบ',
    'RESUME': 'ดำเนินงานต่อ',
    'SAVE_WORK': 'บันทึกงาน',
    'CLOSE_ON_ASSIGN_SAVE': 'บันทึกพร้อมปิดงาน',
  };

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    remark.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final response = taskId != null && widget.read != null
          ? await widget.read!({'taskId': '$taskId'})
          : await widget.load();
      if (mounted) {
        setState(() {
          data = Map<String, dynamic>.from(response as Map);
          taskId = data!['taskId'] as int?;
          if (data!['optionalReceiveAssignee'] == true) {
            assignee = (data!['defaultReceiveAssignee'] as num?)?.toInt();
          }
        });
      }
    } catch (_) {
      if (mounted) {
        showError('ไม่สามารถอ่านขั้นตอนงาน กรุณาลองใหม่');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> act(String action) async {
    if (action == 'ASSIGN_RESPONSIBILITY' && assignee == null ||
        action == 'EVALUATE' && score == null) {
      showError('กรุณาเลือกผู้รับผิดชอบหรือคะแนนให้ครบก่อนบันทึก');
      return;
    }
    if (data?['evaluationAfterClose'] != true &&
        action == 'REQUESTER_CLOSE' &&
        (data?['events'] as List? ?? []).contains('SEND_EVALUATION') &&
        (data?['state']?['evaluationCompleted'] != true)) {
      showError('กรุณาประเมินผลก่อนปิดงาน');
      return;
    }
    if ((action == 'RETURNED' ||
            action == 'REQUESTER_RETURN' ||
            action == 'PAUSED') &&
        remark.text.trim().isEmpty) {
      showError('กรุณาระบุเหตุผล');
      return;
    }
    final changingAssignee =
        action == 'ASSIGN_RESPONSIBILITY' && secondary == action;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.perform({
        'action': action,
        'taskId': taskId,
        'files': [
          for (final f in (changingAssignee ? <PlatformFile>[] : uploads))
            {'name': f.name, 'content': base64Encode(f.bytes!)},
        ],
        'revision': data!['revision'],
        'assigneeUserId': assignee,
        'score': score,
        'remark': changingAssignee ? null : remark.text.trim(),
      });
      if (!mounted) return;
      secondary = null;
      if (!changingAssignee) remark.clear();
      if (!changingAssignee) uploads.clear();
      score = null;
      assignee = null;
      widget.onSuccess();
      await refresh();
    } catch (_) {
      if (mounted) {
        showError(
          'ทำรายการไม่สำเร็จ กรุณาโหลดใหม่เพื่อตรวจสถานะและสิทธิ์ล่าสุด',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pickFiles() async {
    setState(() => busy = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: [
          'png',
          'jpg',
          'jpeg',
          'webp',
          'pdf',
          'docx',
          'xlsx',
        ],
        allowMultiple: true,
        withData: true,
      );
      if (!mounted || result == null) return;
      final combined = [...uploads, ...result.files];
      if (combined.length > 8 ||
          combined.any((f) => f.bytes == null) ||
          combined.fold<int>(0, (sum, f) => sum + f.size) > 6 * 1024 * 1024) {
        showError('แนบได้สูงสุด 8 ไฟล์ รวม 6 MB');
      } else {
        setState(() {
          uploads.addAll(result.files);
          error = null;
        });
      }
    } catch (_) {
      if (mounted) showError('เปิดไฟล์ไม่สำเร็จ');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> deleteFile(Map event, Map file) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ลบไฟล์แนบนี้หรือไม่'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ลบ'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || busy) return;
    setState(() => busy = true);
    try {
      await widget.perform({
        'action': 'DELETE_ATTACHMENT',
        'revision': data!['revision'],
        'taskId': taskId,
        'fileRevision': event['revision'],
        'fileIndex': file['index'],
      });
      historyFiles.remove("${event['revision']}/${file['index']}");
      if (mounted) widget.onSuccess();
    } catch (_) {
      if (mounted)
        widget.onMessage?.call(
          'ลบไฟล์แนบไม่ได้ กรุณาตรวจสอบสถานะงานและสิทธิ์',
          true,
        );
    } finally {
      if (mounted) await refresh();
    }
  }

  Future<void> openFile(Map event, Map file) async {
    setState(() => busy = true);
    try {
      final value = await widget.read!({
        'fileRevision': "${event['revision']}",
        'fileIndex': "${file['index']}",
        if (taskId != null) 'taskId': '$taskId',
      });
      final bytes = base64Decode(value['content'] as String);
      final name = value['name'] as String;
      if (!mounted) return;
      if (RegExp(
        r'\.(png|jpeg|jpg|webp)$',
        caseSensitive: false,
      ).hasMatch(name)) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('รูปแนบ'),
            content: InteractiveViewer(child: Image.memory(bytes)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('ปิด'),
              ),
            ],
          ),
        );
      } else {
        await FilePicker.platform.saveFile(fileName: name, bytes: bytes);
      }
    } catch (_) {
      if (mounted) showError('เปิดไฟล์แนบไม่สำเร็จ');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final actions = (data?['actions'] as List? ?? []).cast<String>();
    final events = (data?['events'] as List? ?? []).cast<String>();
    final people = (data?['employees'] as List? ?? []).cast<Map>();
    final primary = Theme.of(context).colorScheme.primary;
    final state = (data?['state'] as Map?) ?? const {};
    final done = (state['done'] as List? ?? const []).cast<String>().toSet();
    final steps = <String>[
      for (final code in [
        'RECEIVE_WORK',
        'ASSIGN_RESPONSIBILITY',
        'START_WORK',
      ])
        if (events.contains(code)) code,
      if (events.contains('CLOSE_ON_ASSIGN_SAVE')) 'SAVE_WORK',
      if (events.contains('FINISH_WORK')) 'FINISH_WORK',
      if (events.contains('REQUESTER_CLOSE') &&
          (data?['evaluationAfterClose'] == true ||
              events.contains('EVALUATE_LATER')))
        'REQUESTER_CLOSE',
      if (data?['evaluationAfterClose'] != true &&
          (events.contains('SEND_EVALUATION') ||
              events.contains('EVALUATE_LATER'))) ...[
        if (!events.contains('CLOSE_ON_ASSIGN_SAVE') &&
            !events.contains('FINISH_WORK'))
          'SEND_EVALUATION',
        'EVALUATE',
      ],
      if (events.contains('REQUESTER_CLOSE') &&
          data?['evaluationAfterClose'] != true &&
          !events.contains('EVALUATE_LATER'))
        'REQUESTER_CLOSE',
      if (events.contains('COMPLETED')) 'COMPLETED',
      if (events.contains('ACKNOWLEDGED')) 'ACKNOWLEDGED',
      if (data?['evaluationAfterClose'] == true &&
          (events.contains('SEND_EVALUATION') ||
              events.contains('EVALUATE_LATER')))
        'EVALUATE',
    ];
    final completed = steps.where(done.contains).length;
    final pending = steps.where((s) => !done.contains(s)).firstOrNull;
    final next = ['PAUSED', 'RETURNED'].contains(data?['workStatus'])
        ? 'RESUME'
        : data?['evaluationAfterClose'] != true &&
              events.contains('FINISH_WORK') &&
              done.contains('FINISH_WORK') &&
              actions.contains('EVALUATE') &&
              !done.contains('EVALUATE')
        ? 'EVALUATE'
        : pending;
    final active = secondary != null && actions.contains(secondary)
        ? secondary
        : (actions.contains(next) ? next : null);
    final changingAssignee =
        secondary == 'ASSIGN_RESPONSIBILITY' && next != 'ASSIGN_RESPONSIBILITY';
    final owner = data?['responsibleName'] as String?;
    final title = next == null
        ? 'รายละเอียดการดำเนินงาน'
        : next == 'RESUME'
        ? 'ดำเนินงานต่อ'
        : 'ขั้นตอนที่ ${steps.indexOf(next) + 1} · ${labels[next]}';
    String caption(String code) => switch (code) {
      'ASSIGN_RESPONSIBILITY' =>
        done.contains(code) ? 'เปลี่ยนผู้รับผิดชอบ' : 'มอบหมายงาน',
      'FINISH_WORK' when events.contains('REQUESTER_CLOSE') => 'เสร็จและส่งงาน',
      'FINISH_WORK' when events.contains('SEND_EVALUATION') =>
        'เสร็จและส่งประเมิน',
      'FINISH_WORK' => 'เสร็จและปิดงาน',
      'REQUESTER_NOTE' => 'บันทึกช่วยจำ',
      _ => labels[code] ?? code,
    };
    final history = (data?['history'] as List? ?? const []);
    final sortedHistory = history.whereType<Map>().toList()
      ..sort((a, b) {
        final aTime = DateTime.tryParse('${a['time']}');
        final bTime = DateTime.tryParse('${b['time']}');
        if (aTime == null) return bTime == null ? 0 : 1;
        if (bTime == null) return -1;
        final order = bTime.compareTo(aTime);
        return order != 0
            ? order
            : ((b['revision'] as num?) ?? 0).compareTo(
                (a['revision'] as num?) ?? 0,
              );
      });
    Widget panel(String title, Widget child) => Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          const Divider(height: 24),
          child,
        ],
      ),
    );
    final stepsPanel = panel(
      'ขั้นตอนที่กำหนด',
      Column(
        children: [
          if (steps.isEmpty) const Text('ไม่ได้กำหนดขั้นตอนหลัก'),
          for (var i = 0; i < steps.length; i++)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                radius: 14,
                backgroundColor: done.contains(steps[i])
                    ? primary
                    : primary.withValues(alpha: .10),
                child: done.contains(steps[i])
                    ? const Icon(Icons.check, color: Colors.white, size: 17)
                    : Text(
                        '${i + 1}',
                        style: TextStyle(color: primary, fontSize: 13),
                      ),
              ),
              title: Text(labels[steps[i]] ?? steps[i]),
              subtitle: Text(
                done.contains(steps[i])
                    ? history
                              .whereType<Map>()
                              .where((event) => event['action'] == steps[i])
                              .map((event) {
                                final time = DateTime.tryParse(
                                  '${event['time']}',
                                )?.toLocal();
                                return '${event['actor'] ?? '-'} · ${time == null ? '-' : "${widget.dateFormatter?.call(time) ?? '${time.day.toString().padLeft(2, '0')}/${time.month.toString().padLeft(2, '0')}/${time.year}'} ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}"}';
                              })
                              .firstOrNull ??
                          'ดำเนินการแล้ว · ไม่พบรายละเอียดผู้ทำรายการ'
                    : steps[i] == next
                    ? 'ขั้นตอนปัจจุบัน'
                    : 'ยังไม่ถึงขั้นตอน',
              ),
            ),
          if (events.contains('RETURNED') || events.contains('PAUSED'))
            const Text('ตีกลับและหยุดชั่วคราวใช้ระหว่างดำเนินงานตามที่กำหนด'),
        ],
      ),
    );
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(4),
      borderSide: BorderSide(
        color: Theme.of(context).colorScheme.outlineVariant,
      ),
    );
    InputDecoration decoration(String label) => InputDecoration(
      labelText: label,
      border: inputBorder,
      enabledBorder: inputBorder,
      disabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: BorderSide(
          color: Theme.of(context).colorScheme.primary,
          width: 2,
        ),
      ),
    );
    final fieldsPanel = panel(
      title,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error != null) ...[
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              TextButton(
                onPressed: () => setState(() => historyTab = false),
                child: Text(
                  'ดำเนินงาน',
                  style: TextStyle(
                    color: historyTab ? null : primary,
                    fontWeight: historyTab
                        ? FontWeight.normal
                        : FontWeight.bold,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => historyTab = true),
                child: Text(
                  'ประวัติ',
                  style: TextStyle(
                    color: historyTab ? primary : null,
                    fontWeight: historyTab
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 1, thickness: .6),
          const SizedBox(height: 12),
          if (!historyTab) ...[
            if (owner != null ||
                changingAssignee ||
                (data?['optionalReceiveAssignee'] == true &&
                    assignee != null)) ...[
              Row(
                children: [
                  if (changingAssignee ||
                      (data?['optionalReceiveAssignee'] == true &&
                          assignee != null))
                    IconButton(
                      tooltip: 'ปิดการเปลี่ยนผู้รับผิดชอบ',
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              secondary = null;
                              assignee = null;
                            }),
                      icon: const Icon(Icons.close),
                    ),
                  if (owner != null) ...[
                    Icon(Icons.person_outline, size: 20, color: primary),
                    const SizedBox(width: 8),
                    const Text('ผู้รับผิดชอบ'),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: .1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(owner, style: TextStyle(color: primary)),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (next != null && !actions.contains(next))
              Text(switch (next) {
                'ASSIGN_RESPONSIBILITY' => 'รอกำหนดผู้รับผิดชอบ',
                'EVALUATE' => 'รอผู้ขอประเมิน',
                'ACKNOWLEDGED' => 'รอผู้ขอรับทราบ',
                _ => 'รอ${owner ?? 'ผู้รับผิดชอบ'} · ${labels[next] ?? next}',
              }),
            if (active == 'ASSIGN_RESPONSIBILITY' ||
                (next == 'ASSIGN_RESPONSIBILITY' && actions.contains(next)) ||
                (data?['optionalReceiveAssignee'] == true &&
                    next == 'RECEIVE_WORK' &&
                    actions.contains(next)))
              Builder(
                builder: (context) {
                  final selected = people
                      .where((p) => p['id'] == assignee)
                      .firstOrNull;
                  return InkWell(
                    hoverColor: Colors.transparent,
                    focusColor: Colors.transparent,
                    highlightColor: Colors.transparent,
                    splashColor: Colors.transparent,
                    onTap: busy
                        ? null
                        : () async {
                            var query = '';
                            final chosen = await showDialog<int>(
                              context: context,
                              builder: (dialog) => StatefulBuilder(
                                builder: (dialog, update) {
                                  final filtered = people
                                      .where(
                                        (p) =>
                                            '${p['name']} ${p['nickname'] ?? ''}'
                                                .toLowerCase()
                                                .contains(query.toLowerCase()),
                                      )
                                      .toList();
                                  return AlertDialog(
                                    title: const Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text('เลือกผู้รับผิดชอบ'),
                                        Divider(thickness: .6),
                                      ],
                                    ),
                                    content: SizedBox(
                                      width: 460,
                                      height: 400,
                                      child: Column(
                                        children: [
                                          TextField(
                                            autofocus: true,
                                            decoration: const InputDecoration(
                                              prefixIcon: Icon(Icons.search),
                                              labelText: 'ค้นหาพนักงาน',
                                            ),
                                            onChanged: (value) => update(
                                              () => query = value.trim(),
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Expanded(
                                            child: filtered.isEmpty
                                                ? const Center(
                                                    child: Text('ไม่พบพนักงาน'),
                                                  )
                                                : ListView.separated(
                                                    itemCount: filtered.length,
                                                    separatorBuilder: (_, __) =>
                                                        const Divider(
                                                          height: 1,
                                                          thickness: .6,
                                                        ),
                                                    itemBuilder: (_, index) => ListTile(
                                                      title: Text(
                                                        '${filtered[index]['name']}',
                                                      ),
                                                      onTap: () => Navigator.pop(
                                                        dialog,
                                                        (filtered[index]['id']
                                                                as num)
                                                            .toInt(),
                                                      ),
                                                    ),
                                                  ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    actions: [
                                      OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                        ),
                                        onPressed: () => Navigator.pop(dialog),
                                        child: const Text('ปิด'),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            );
                            if (chosen != null && mounted)
                              setState(() => assignee = chosen);
                          },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InputDecorator(
                          decoration: InputDecoration(
                            border: inputBorder,
                            enabledBorder: inputBorder,
                            disabledBorder: inputBorder,
                            suffixIcon: const Icon(Icons.search),
                          ),
                          child: Text(
                            selected == null
                                ? 'เลือกผู้รับผิดชอบ'
                                : '${selected['name']}',
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            if (active == 'EVALUATE')
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'คะแนนประเมิน',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const Text('เลือกคะแนน 1–5'),
                      if (score != null)
                        Text(
                          'คะแนนที่เลือก $score / 5',
                          style: TextStyle(color: primary),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final spacing = constraints.maxWidth < 350 ? 4.0 : 8.0;
                      final itemWidth =
                          (constraints.maxWidth - spacing * 4) / 5;
                      return Wrap(
                        spacing: spacing,
                        children: [
                          for (var value = 1; value <= 5; value++)
                            SizedBox(
                              width: itemWidth,
                              child: Semantics(
                                label: 'คะแนน $value จาก 5',
                                selected: score == value,
                                button: true,
                                child: OutlinedButton(
                                  onPressed: busy
                                      ? null
                                      : () => setState(() => score = value),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    minimumSize: const Size(0, 82),
                                    maximumSize: const Size(
                                      double.infinity,
                                      double.infinity,
                                    ),
                                    backgroundColor: score == value
                                        ? primary.withValues(alpha: .10)
                                        : null,
                                    foregroundColor: score == value
                                        ? primary
                                        : Theme.of(
                                            context,
                                          ).colorScheme.onSurface,
                                    side: BorderSide(
                                      color: score == value
                                          ? primary
                                          : Theme.of(
                                              context,
                                            ).colorScheme.outlineVariant,
                                      width: score == value ? 2 : 1,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.star_rounded,
                                        size: 24,
                                        color: score == value
                                            ? primary
                                            : Theme.of(
                                                context,
                                              ).colorScheme.outline,
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '$value / 5',
                                        style: TextStyle(
                                          fontWeight: score == value
                                              ? FontWeight.w700
                                              : FontWeight.normal,
                                        ),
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
                ],
              ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 14),
              TextField(
                controller: remark,
                onChanged: (_) => setState(() {}),
                enabled: !busy,
                maxLength: 2000,
                decoration: decoration(
                  'หมายเหตุ / รายละเอียด',
                ).copyWith(counterText: ''),
              ),
              const SizedBox(height: 14),
              if (widget.read != null && !changingAssignee) ...[
                OutlinedButton.icon(
                  onPressed: busy ? null : pickFiles,
                  icon: const Icon(Icons.attach_file),
                  label: const Text('แนบไฟล์ / รูปภาพ'),
                ),
                if (uploads.isNotEmpty) const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final file in uploads)
                      SizedBox(
                        width: 150,
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              if (RegExp(
                                    r'\.(png|jpe?g|webp)$',
                                    caseSensitive: false,
                                  ).hasMatch(file.name) &&
                                  file.bytes != null)
                                InkWell(
                                  onTap: () => showDialog<void>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: Text(file.name),
                                      content: InteractiveViewer(
                                        child: Image.memory(file.bytes!),
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          child: const Text('ปิด'),
                                        ),
                                      ],
                                    ),
                                  ),
                                  child: Image.memory(
                                    file.bytes!,
                                    height: 90,
                                    width: 150,
                                    fit: BoxFit.cover,
                                  ),
                                )
                              else
                                const SizedBox(
                                  height: 90,
                                  child: Center(
                                    child: Icon(
                                      Icons.insert_drive_file_outlined,
                                      size: 36,
                                    ),
                                  ),
                                ),
                              Row(
                                children: [
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.only(left: 8),
                                      child: Text(
                                        file.name,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'ลบไฟล์',
                                    icon: const Icon(Icons.close),
                                    onPressed: busy
                                        ? null
                                        : () => setState(
                                            () => uploads.remove(file),
                                          ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
            if (actions.isEmpty) const Text('ไม่มีรายการที่สามารถดำเนินการได้'),
          ],
          if (historyTab && history.isEmpty)
            const Text('ยังไม่มีประวัติการดำเนินงาน'),
          if (historyTab && history.isNotEmpty) ...[
            for (final event in sortedHistory) ...[
              const Divider(thickness: .6),
              Builder(
                builder: (context) {
                  final time = DateTime.tryParse('${event['time']}')?.toLocal();
                  final date = time == null
                      ? '-'
                      : '${widget.dateFormatter?.call(time) ?? '${time.day.toString().padLeft(2, '0')}/${time.month.toString().padLeft(2, '0')}/${time.year}'} ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
                  final note = '${event['remark'] ?? ''}'.trim();
                  final ms = event['elapsedMs'] as num?;
                  final elapsed = Duration(milliseconds: ms?.toInt() ?? 0);
                  final overdue = event['overdue'] == true;
                  return Container(
                    width: double.infinity,
                    padding: overdue ? const EdgeInsets.all(8) : EdgeInsets.zero,
                    color: overdue ? Theme.of(context).colorScheme.error.withValues(alpha: .12) : null,
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text('${event['actor'] ?? '-'} · $date'),
                          if (ms != null)
                            Text('ใช้เวลา ${elapsed.inHours > 0 ? "${elapsed.inHours} ชม. " : ""}${elapsed.inMinutes.remainder(60)} นาที ${elapsed.inSeconds.remainder(60)} วินาที${overdue ? " · เกินมาตรฐาน" : ""}'),
                          if (event['onBehalfOf'] != null)
                            DelegatedActionLog(
                              event: event,
                              action:
                                  labels[event['action']] ??
                                  event['action'].toString(),
                              time: date,
                            ),
                          Builder(
                            builder: (context) {
                              final action = event['action']?.toString() ?? '';
                              final color =
                                  const {
                                    'RETURNED',
                                    'REQUESTER_RETURN',
                                    'REJECTED',
                                    'CANCELLED',
                                    'DELETE_ATTACHMENT',
                                  }.contains(action)
                                  ? Theme.of(context).colorScheme.error
                                  : primary;
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: color.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  labels[action] ?? action,
                                  style: TextStyle(color: color),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                      if ((event['action'] == 'ASSIGN_RESPONSIBILITY' ||
                              event['action'] == 'RECEIVE_WORK') &&
                          event['assigneeName'] != null)
                        Text('ผู้รับผิดชอบ: ${event['assigneeName']}'),
                      if (note.isNotEmpty) Text('หมายเหตุ: $note'),
                      if ((event['files'] as List? ?? []).isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final file
                                in (event['files'] as List? ?? [])
                                    .whereType<Map>())
                              SizedBox(
                                width: 150,
                                child: Card(
                                  margin: EdgeInsets.zero,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4),
                                    side: BorderSide(
                                      width: 0.6,
                                      color: Theme.of(context).dividerColor,
                                    ),
                                  ),
                                  borderOnForeground: true,
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: busy || widget.read == null
                                        ? null
                                        : () => openFile(event, file),
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        if (RegExp(
                                              r'\.(png|jpe?g|webp)$',
                                              caseSensitive: false,
                                            ).hasMatch('${file['name']}') &&
                                            widget.read != null)
                                          FutureBuilder<dynamic>(
                                            future: historyFiles.putIfAbsent(
                                              '${event['revision']}/${file['index']}',
                                              () => widget.read!({
                                                'fileRevision':
                                                    '${event['revision']}',
                                                'fileIndex': '${file['index']}',
                                                if (taskId != null)
                                                  'taskId': '$taskId',
                                              }),
                                            ),
                                            builder: (context, snapshot) {
                                              if (snapshot.hasError)
                                                return const SizedBox(
                                                  height: 90,
                                                  child: Icon(
                                                    Icons.broken_image_outlined,
                                                  ),
                                                );
                                              if (!snapshot.hasData)
                                                return const SizedBox(
                                                  height: 90,
                                                  child: Center(
                                                    child:
                                                        CircularProgressIndicator(),
                                                  ),
                                                );
                                              try {
                                                return Image.memory(
                                                  base64Decode(
                                                    snapshot.data['content']
                                                        as String,
                                                  ),
                                                  width: double.infinity,
                                                  height: 90,
                                                  fit: BoxFit.cover,
                                                  errorBuilder: (_, __, ___) =>
                                                      const SizedBox(
                                                        height: 90,
                                                        child: Icon(
                                                          Icons
                                                              .broken_image_outlined,
                                                        ),
                                                      ),
                                                );
                                              } catch (_) {
                                                return const SizedBox(
                                                  height: 90,
                                                  child: Icon(
                                                    Icons.broken_image_outlined,
                                                  ),
                                                );
                                              }
                                            },
                                          )
                                        else
                                          const SizedBox(
                                            height: 90,
                                            child: Icon(
                                              Icons.insert_drive_file_outlined,
                                              size: 36,
                                            ),
                                          ),
                                        if (file['canDelete'] == true)
                                          Positioned(
                                            right: 2,
                                            top: 2,
                                            child: IconButton.filledTonal(
                                              tooltip: 'ลบไฟล์แนบ',
                                              onPressed: busy
                                                  ? null
                                                  : () =>
                                                        deleteFile(event, file),
                                              icon: const Icon(
                                                Icons.delete_outline,
                                                size: 18,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ));
                },
              ),
            ],
          ],
        ],
      ),
    );
    final fieldsWithNotice = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        fieldsPanel,
        if (data?['evaluationAfterClose'] != true &&
            events.contains('SEND_EVALUATION') &&
            done.contains('FINISH_WORK') &&
            data?['state']?['evaluationCompleted'] != true) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.error.withValues(alpha: .08),
              border: Border.all(
                color: Theme.of(
                  context,
                ).colorScheme.error.withValues(alpha: .25),
              ),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 20,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'กรุณาประเมินผลก่อนปิดงาน',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100, maxHeight: 760),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(Icons.account_tree_outlined, color: primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      [
                        'ดำเนินงานหลังอนุมัติ',
                        ?widget.documentNumber,
                      ].join(' · '),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (busy) const LinearProgressIndicator(),
                      if (data != null) ...[
                        if (data!['phase'] != 'BEFORE_APPROVAL' &&
                            data!['workStatus'] == 'PAUSED')
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.error.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'สถานะ: หยุดชั่วคราว',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          )
                        else
                          Text(
                            data!['phase'] == 'BEFORE_APPROVAL'
                                ? 'เอกสารยังไม่ผ่านการอนุมัติ'
                                : 'สถานะ: ${labels[data!['workStatus']] ?? data!['workStatus']}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        if (events.isEmpty)
                          const Text(
                            'ไม่กำหนดงานหลังอนุมัติ เอกสารจบเมื่ออนุมัติ',
                          ),
                        if (steps.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            'ความคืบหน้า $completed จาก ${steps.length} ขั้นตอน',
                          ),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                            value: completed / steps.length,
                          ),
                        ],
                      ],
                      if (widget.loadApproval != null)
                        Row(
                          children: [
                            TextButton(
                              onPressed: () =>
                                  setState(() => approvalTab = false),
                              child: Text(
                                'ขั้นตอนการทำงาน',
                                style: TextStyle(
                                  color: approvalTab ? null : primary,
                                  fontWeight: approvalTab
                                      ? FontWeight.normal
                                      : FontWeight.bold,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => setState(() {
                                approvalTab = true;
                                approvalFuture ??= widget.loadApproval!();
                              }),
                              child: Text(
                                'ลำดับการอนุมัติ',
                                style: TextStyle(
                                  color: approvalTab ? primary : null,
                                  fontWeight: approvalTab
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                            ),
                          ],
                        ),
                      if (approvalTab)
                        FutureBuilder<dynamic>(
                          future: approvalFuture,
                          builder: (context, snapshot) {
                            if (snapshot.hasError)
                              return const Text(
                                'โหลดประวัติการอนุมัติไม่สำเร็จ กรุณาตรวจสอบสิทธิ์',
                              );
                            if (!snapshot.hasData)
                              return const Center(
                                child: CircularProgressIndicator(),
                              );
                            final result = snapshot.data as Map;
                            final approvalHistory =
                                (result['history'] as List? ?? const [])
                                    .whereType<Map>();
                            String formatDate(dynamic value) {
                              final date = DateTime.tryParse(
                                '$value',
                              )?.toLocal();
                              return date == null
                                  ? '-'
                                  : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
                            }

                            return panel(
                              'การอนุมัติ',
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (widget.createdAt != null ||
                                      result['createdAt'] != null)
                                    ListTile(
                                      leading: Icon(
                                        Icons.history,
                                        color: primary,
                                      ),
                                      title: const Text('บันทึกเอกสาร'),
                                      subtitle: Text(
                                        '${widget.creatorName ?? result['ownerName'] ?? '-'} · ${formatDate(widget.createdAt ?? result['createdAt'])}',
                                      ),
                                    ),
                                  if (approvalHistory.isEmpty)
                                    const Text('ยังไม่มีประวัติการอนุมัติ'),
                                  for (final event in approvalHistory)
                                    ListTile(
                                      trailing: event['onBehalfOf'] == null
                                          ? null
                                          : DelegatedActionLog(
                                              event: event,
                                              action:
                                                  labels[event['eventCode']] ??
                                                  event['eventCode'].toString(),
                                              time: formatDate(event['at']),
                                            ),
                                      leading: Icon(
                                        Icons.history,
                                        color: primary,
                                      ),
                                      title: Text(
                                        labels[event['eventCode'] ??
                                                event['code']] ??
                                            (event['eventCode'] ==
                                                        'SUBMITTED' ||
                                                    event['code'] == 'SUBMITTED'
                                                ? 'ส่งขออนุมัติ'
                                                : '${event['eventCode'] ?? event['code'] ?? '-'}'),
                                      ),
                                      subtitle: Text(
                                        '${event['actorName'] ?? event['actor'] ?? '-'} · ${formatDate(event['at'])}${event['reason'] == null ? '' : '\n${event['reason']}'}',
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                      if (!approvalTab && data != null) ...[
                        if (widget.read != null &&
                            (data!['tasks'] as List? ?? []).length > 1)
                          DropdownButtonFormField<int>(
                            initialValue: taskId,
                            isExpanded: true,
                            decoration: decoration('รายการงาน'),
                            items: [
                              for (final t in data!['tasks'])
                                DropdownMenuItem<int>(
                                  value: t['id'],
                                  child: Text(t['name']),
                                ),
                            ],
                            onChanged:
                                busy ||
                                    uploads.isNotEmpty ||
                                    remark.text.isNotEmpty
                                ? null
                                : (value) {
                                    setState(() {
                                      taskId = value;
                                      secondary = null;
                                      data = null;
                                      assignee = null;
                                      score = null;
                                    });
                                    refresh();
                                  },
                          ),
                        if (widget.loadApproval == null)
                          const SizedBox(height: 16),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            if (constraints.maxWidth < 650) {
                              return Column(
                                children: [
                                  stepsPanel,
                                  const SizedBox(height: 12),
                                  fieldsWithNotice,
                                ],
                              );
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 35, child: stepsPanel),
                                const SizedBox(width: 16),
                                Expanded(flex: 65, child: fieldsWithNotice),
                              ],
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (!approvalTab)
                          for (final action in [
                            'RETURNED',
                            'PAUSED',
                            ...actions.where(
                              (a) => ![
                                'RETURNED',
                                'PAUSED',
                                'PROGRESS',
                                'REQUESTER_CLOSE',
                                'ACKNOWLEDGED',
                                'REQUESTER_NOTE',
                                'ASSIGN_RESPONSIBILITY',
                              ].contains(a),
                            ),
                          ])
                            if (actions.contains(action) && action != next)
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                onPressed: busy
                                    ? null
                                    : () {
                                        if (action == 'ASSIGN_RESPONSIBILITY' &&
                                            secondary != action) {
                                          setState(() => secondary = action);
                                        } else if (action !=
                                            'ASSIGN_RESPONSIBILITY') {
                                          act(action);
                                        }
                                      },
                                child: Text(caption(action)),
                              ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!approvalTab &&
                          actions.contains('REQUESTER_CLOSE') &&
                          next != 'REQUESTER_CLOSE')
                        OutlinedButton(
                          onPressed: busy ? null : () => act('REQUESTER_CLOSE'),
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          child: Text(caption('REQUESTER_CLOSE')),
                        ),
                      if (!approvalTab &&
                          actions.contains('ACKNOWLEDGED') &&
                          next != 'ACKNOWLEDGED')
                        OutlinedButton(
                          onPressed: busy ? null : () => act('ACKNOWLEDGED'),
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          child: Text(caption('ACKNOWLEDGED')),
                        ),
                      if (!approvalTab && actions.contains('REQUESTER_NOTE'))
                        OutlinedButton(
                          onPressed: busy ? null : () => act('REQUESTER_NOTE'),
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          child: Text(caption('REQUESTER_NOTE')),
                        ),
                      if (!approvalTab &&
                          actions.contains('ASSIGN_RESPONSIBILITY') &&
                          next != 'ASSIGN_RESPONSIBILITY')
                        OutlinedButton(
                          onPressed:
                              busy || secondary == 'ASSIGN_RESPONSIBILITY'
                              ? null
                              : () => setState(
                                  () => secondary = 'ASSIGN_RESPONSIBILITY',
                                ),
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          child: Text(caption('ASSIGN_RESPONSIBILITY')),
                        ),
                      if (!approvalTab && actions.contains('PROGRESS'))
                        OutlinedButton(
                          onPressed: busy ? null : () => act('PROGRESS'),
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          child: Text(caption('PROGRESS')),
                        ),
                      if (!approvalTab &&
                          next != null &&
                          actions.contains(next))
                        FilledButton(
                          onPressed:
                              busy ||
                                  (next == 'ASSIGN_RESPONSIBILITY' &&
                                      assignee == null) ||
                                  (next == 'EVALUATE' && score == null)
                              ? null
                              : () => act(next),
                          style: FilledButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          child: Text(caption(next)),
                        ),
                      if (!approvalTab && changingAssignee)
                        FilledButton(
                          onPressed: busy || assignee == null
                              ? null
                              : () => act('ASSIGN_RESPONSIBILITY'),
                          style: FilledButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          child: const Text('บันทึก'),
                        ),
                      OutlinedButton(
                        onPressed: busy ? null : () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        child: const Text('ปิด'),
                      ),
                    ],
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
