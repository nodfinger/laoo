import 'dart:typed_data';
import 'package:flutter/material.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/company_setup/company_date_formatter.dart';
import '../../../../core/company_setup/company_setup_controller.dart';
import '../../../../core/widgets/timed_snack_bar.dart';
import '../../../my_system/travel_attachment_open.dart';
import '../../../company/ocr/business_card_ocr_ui.dart';
import 'travel_employee_history_dialog.dart';

String travelApprovalResultMessage(String action) => switch (action) {
  'APPROVED' => 'อนุมัติเอกสารแล้ว',
  'REJECTED' => 'ไม่อนุมัติเอกสารแล้ว',
  'RETURN' => 'ตีกลับเอกสารแล้ว',
  'HOLD' => 'พักเอกสารแล้ว',
  'RESUME' => 'ปลด Hold แล้ว',
  'CANCEL' => 'ยกเลิกเอกสารแล้ว',
  _ => 'บันทึกผลการพิจารณาแล้ว',
};

class TravelApprovalDetailDialog extends StatefulWidget {
  const TravelApprovalDetailDialog({
    super.key,
    required this.api,
    required this.summary,
    this.readOnly = false,
  });
  final ApiClient api;
  final Map<String, dynamic> summary;
  final bool readOnly;
  @override
  State<TravelApprovalDetailDialog> createState() =>
      _TravelApprovalDetailDialogState();
}

class _TravelApprovalDetailDialogState
    extends State<TravelApprovalDetailDialog> {
  late Future<dynamic> detail;
  final Map<int, Future<Uint8List>> images = {};
  final reason = TextEditingController();
  bool saving = false;
  @override
  void initState() {
    super.initState();
    detail = widget.api.get(
      '/api/company/travel-claims/${widget.summary['id']}/approval-detail',
    );
  }

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<Uint8List> bytes(int id) => images.putIfAbsent(
    id,
    () async => Uint8List.fromList(
      await widget.api.getBytes(
        '/api/company/travel-claims/${widget.summary['id']}/approval-attachments/$id',
      ),
    ),
  );
  String date(dynamic value, {bool time = false}) {
    final d = DateTime.tryParse('$value');
    if (d == null) return '–';
    final local = d.isUtc ? d.toLocal() : d;
    final day = CompanyDateFormatter.formatDateByYearFormat(
      local,
      companySetupController.current?.yearFormat ?? 'AD',
    );
    return time
        ? '$day ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}'
        : day;
  }

  String money(dynamic value) => ((value as num?) ?? 0)
      .toStringAsFixed(2)
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');
  Future<void> openFile(Map file) async {
    final id = file['id'];
    if (id is! int) return;
    try {
      final name = '${file['name'] ?? 'ไฟล์แนบ'}';
      if ('${file['contentType']}'.startsWith('image/')) {
        final data = await bytes(id);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (dialog) => _ImagePreview(name: name, data: data),
        );
      } else {
        await openTravelPdf(name, () => bytes(id));
      }
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'เปิดไฟล์ไม่สำเร็จ กรุณาลองอีกครั้ง',
          error: true,
        );
    }
  }

  Future<void> decide(bool approve) async {
    if (!approve && reason.text.trim().isEmpty) {
      showTimedSnackBar(
        context,
        message: 'กรุณาระบุเหตุผลที่ไม่อนุมัติ',
        error: true,
      );
      return;
    }
    final decisionReason = reason.text.trim();
    final data = await detail;
    if (!mounted) return;
    final positions = (data['positions'] as List? ?? []).cast<String>();
    String? position;
    if (positions.length == 1) position = positions.single;
    if (positions.length > 1) {
      position = await showDialog<String>(
        context: context,
        builder: (dialog) => SimpleDialog(
          title: const Text('เลือกตำแหน่งที่ใช้พิจารณา'),
          children: [
            for (final code in positions)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog, code),
                child: Text(code),
              ),
          ],
        ),
      );
      if (position == null || !mounted) return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
                child: Row(
                  children: [
                    Icon(
                      approve
                          ? Icons.check_circle_outline
                          : Icons.cancel_outlined,
                      color: Theme.of(dialog).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        approve ? 'ยืนยันอนุมัติ' : 'ยืนยันไม่อนุมัติ',
                        style: Theme.of(dialog).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, thickness: .6),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${approve ? 'ต้องการอนุมัติ' : 'ต้องการไม่อนุมัติ'}เอกสาร ${widget.summary['number']} หรือไม่?',
                    ),
                    if (!approve) ...[
                      const SizedBox(height: 10),
                      Text('เหตุผล: $decisionReason'),
                    ],
                  ],
                ),
              ),
              const Divider(height: 1, thickness: .6),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () => Navigator.pop(dialog, false),
                      child: const Text('ยกเลิก'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: const Text('ยืนยัน'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || confirmed != true || saving) return;
    setState(() => saving = true);
    try {
      await widget.api.post(
        '/api/company/travel-claims/${widget.summary['id']}/approval-decision',
        body: {
          'step': widget.summary['step'],
          'approve': approve,
          'reason': decisionReason,
          'positionCode': position,
        },
      );
      if (mounted) Navigator.pop(context, approve ? 'APPROVED' : 'REJECTED');
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        showTimedSnackBar(
          context,
          message: 'บันทึกไม่สำเร็จ กรุณาโหลดรายการใหม่',
          error: true,
        );
      }
    }
  }

  Future<void> documentAction(String action) async {
    final label = action == 'RETURN'
        ? 'ตีกลับ'
        : action == 'HOLD'
        ? 'พักเอกสาร'
        : action == 'RESUME'
        ? 'ปลด Hold'
        : 'ยกเลิกเอกสาร';
    final note = reason.text.trim();
    if (action == 'RETURN' && note.isEmpty) {
      showTimedSnackBar(
        context,
        message: 'กรุณาระบุเหตุผลที่ตีกลับ',
        error: true,
      );
      return;
    }
    String? returnMode;
    final chooseReturnMode =
        action == 'RETURN' &&
        widget.summary['returnRestartMode'] == 'CHOOSE' &&
        (widget.summary['step'] as num? ?? 1) > 1;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, updateDialog) => AlertDialog(
          title: Text('ยืนยัน$label'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Divider(thickness: .6),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'ต้องการ$label ${widget.summary['number']} หรือไม่?${note.isNotEmpty ? '\nเหตุผล: $note' : ''}',
                ),
              ),
              if (chooseReturnMode)
                DropdownButtonFormField<String>(
                  initialValue: returnMode,
                  decoration: const InputDecoration(
                    labelText: 'เมื่อส่งขออนุมัติใหม่',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'RESTART',
                      child: Text('ย้อนลำดับที่ 1'),
                    ),
                    DropdownMenuItem(
                      value: 'CONTINUE',
                      child: Text('ไม่ต้องย้อน'),
                    ),
                  ],
                  onChanged: (value) => updateDialog(() => returnMode = value),
                ),
              const Divider(thickness: .6),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('ปิด'),
            ),
            FilledButton(
              onPressed: chooseReturnMode && returnMode == null
                  ? null
                  : () => Navigator.pop(dialog, true),
              child: const Text('ยืนยัน'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || confirmed != true || saving) return;
    setState(() => saving = true);
    try {
      await widget.api.post(
        '/api/company/travel-claims/${widget.summary['id']}/document-action',
        body: {
          'action': action,
          'reason': note,
          if (returnMode != null) 'returnRestartMode': returnMode,
        },
      );
      if (mounted) Navigator.pop(context, action);
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        showTimedSnackBar(
          context,
          message: 'ดำเนินการไม่สำเร็จ กรุณาโหลดรายการใหม่',
          error: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1100, maxHeight: 850),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'รายละเอียดเอกสาร ${widget.summary['number']}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                  tooltip: 'ปิด',
                ),
              ],
            ),
          ),
          const Divider(height: 1, thickness: .6),
          Flexible(
            child: FutureBuilder<dynamic>(
              future: detail,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done)
                  return const SizedBox(
                    height: 220,
                    child: Center(child: CircularProgressIndicator()),
                  );
                if (snapshot.hasError || snapshot.data is! Map)
                  return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'ไม่สามารถโหลดรายละเอียดได้ รายการอาจไม่รออนุมัติแล้ว',
                        ),
                        TextButton(
                          onPressed: () => setState(
                            () => detail = widget.api.get(
                              '/api/company/travel-claims/${widget.summary['id']}/approval-detail',
                            ),
                          ),
                          child: const Text('ลองอีกครั้ง'),
                        ),
                      ],
                    ),
                  );
                final data = Map<String, dynamic>.from(snapshot.data as Map);
                final item = Map<String, dynamic>.from(data['item'] as Map);
                final files = (data['files'] as List).whereType<Map>().toList();
                final history = (data['history'] as List)
                    .whereType<Map>()
                    .toList();
                final steps = (data['steps'] as List).whereType<Map>().toList();
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: LayoutBuilder(
                    builder: (context, c) {
                      final timeline = _timeline(history, steps, item);
                      final content = _content(item, files);
                      return c.maxWidth < 700
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                timeline,
                                const Divider(thickness: .6),
                                content,
                              ],
                            )
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(width: 270, child: timeline),
                                const SizedBox(width: 20),
                                Expanded(child: content),
                              ],
                            );
                    },
                  ),
                );
              },
            ),
          ),
          const Divider(height: 1, thickness: .6),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FutureBuilder<dynamic>(
              future: detail,
              builder: (context, snapshot) {
                final canDecide =
                    !saving &&
                    snapshot.connectionState == ConnectionState.done &&
                    !snapshot.hasError &&
                    snapshot.data is Map;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => showDialog<void>(
                              context: context,
                              builder: (_) => TravelEmployeeHistoryDialog(
                                api: widget.api,
                                claimId: (widget.summary['id'] as num).toInt(),
                                openDetail: (context, item) => showDialog<void>(
                                  context: context,
                                  builder: (_) => TravelApprovalDetailDialog(
                                    api: widget.api,
                                    summary: {
                                      'ownerName': widget.summary['ownerName'],
                                      'department':
                                          widget.summary['department'],
                                      ...item,
                                    },
                                    readOnly: true,
                                  ),
                                ),
                              ),
                            ),
                            icon: const Icon(Icons.history),
                            label: const Text('ตรวจสอบประวัติ'),
                          ),
                          if (widget.readOnly &&
                              widget.summary['canResume'] == true)
                            OutlinedButton(
                              onPressed: canDecide
                                  ? () => documentAction('RESUME')
                                  : null,
                              child: const Text('ปลด Hold'),
                            ),
                          if (!widget.readOnly &&
                              widget.summary['allowReturn'] == true)
                            OutlinedButton(
                              onPressed: canDecide
                                  ? () => documentAction('RETURN')
                                  : null,
                              child: const Text('ตีกลับ'),
                            ),
                          if (!widget.readOnly &&
                              widget.summary['allowHold'] == true)
                            OutlinedButton(
                              onPressed: canDecide
                                  ? () => documentAction('HOLD')
                                  : null,
                              child: const Text('พักเอกสาร'),
                            ),
                          if (!widget.readOnly)
                            OutlinedButton(
                              onPressed: canDecide ? () => decide(false) : null,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.red.shade700,
                                side: BorderSide(color: Colors.red.shade700),
                              ),
                              child: const Text('ไม่อนุมัติ'),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.end,
                      children: [
                        if (!widget.readOnly)
                          FilledButton(
                            onPressed: canDecide ? () => decide(true) : null,
                            child: const Text('อนุมัติ'),
                          ),
                        OutlinedButton(
                          onPressed: saving
                              ? null
                              : () => Navigator.pop(context),
                          child: const Text('ปิด'),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
  Widget _timeline(List<Map> history, List<Map> steps, Map item) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'ลำดับและประวัติการอนุมัติ',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 12),
      _event(
        'ผู้บันทึก',
        '${widget.summary['ownerName'] ?? '–'}',
        date(item['createdAt'], time: true),
        Icons.person_outline,
      ),
      if (history.isEmpty)
        const Padding(
          padding: EdgeInsets.only(left: 30, bottom: 12),
          child: Text('ไม่มีประวัติเดิมที่บันทึกไว้'),
        ),
      for (final h in history)
        _event(
          switch (h['code']) {
            'SUBMITTED' => 'ส่งขออนุมัติ',
            'WITHDRAWN' => 'ย้อนกลับเป็นฉบับร่าง',
            'APPROVED' => 'อนุมัติ',
            'REJECTED' => 'ไม่อนุมัติ',
            'RETURN' => 'ตีกลับ',
            'CANCEL' => 'ยกเลิกเอกสาร',
            'HOLD' => 'พักเอกสาร',
            'RESUME' => 'ปลด Hold',
            _ => 'ดำเนินการ',
          },
          '${h['actor'] ?? '–'}${h['reason'] != null ? ' · ${h['reason']}' : ''}',
          date(h['at'], time: true),
          h['code'] == 'REJECTED' ? Icons.reply : Icons.check_circle_outline,
        ),
      if (steps.any(
        (x) =>
            (x['decision'] != null &&
                !history.any(
                  (h) => h['step'] == x['step'] && h['code'] == x['decision'],
                )) ||
            (x['decision'] == null &&
                (widget.summary['status'] == null ||
                    widget.summary['status'] == 'PENDING')),
      ))
        const Divider(height: 20, thickness: .6),
      for (final s in steps.where(
        (x) =>
            x['decision'] != null &&
            !history.any(
              (h) => h['step'] == x['step'] && h['code'] == x['decision'],
            ),
      ))
        _event(
          'ลำดับที่ ${s['step']} · ${s['decision'] == 'APPROVED' ? 'อนุมัติ' : 'ไม่อนุมัติ'}',
          '${s['name'] ?? '–'}${s['reason'] != null ? ' · ${s['reason']}' : ''}',
          date(s['at'], time: true),
          Icons.check_circle_outline,
        ),
      for (final s in steps.where(
        (x) =>
            x['decision'] == null &&
            (widget.summary['status'] == null ||
                widget.summary['status'] == 'PENDING'),
      )) ...[
        _event(
          'ลำดับที่ ${s['step']} · ${s['step'] == widget.summary['step'] ? 'รอพิจารณา' : 'ลำดับถัดไป'}',
          '${s['name'] ?? '–'}',
          '',
          Icons.schedule,
        ),
        if (s['condition'] == 'ANY' &&
            (s['positionCount'] as num? ?? 0) > 1 &&
            steps
                    .where(
                      (x) => x['step'] == s['step'] && x['decision'] == null,
                    )
                    .last ==
                s)
          Padding(
            padding: const EdgeInsets.only(left: 30, bottom: 14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: businessCardOcrUi(
                  context,
                ).primaryColor.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'อนุมัติจากตำแหน่งใดตำแหน่งหนึ่ง',
                style: TextStyle(
                  color: businessCardOcrUi(context).primaryColor,
                ),
              ),
            ),
          ),
      ],
    ],
  );
  Widget _event(String title, String actor, String at, IconData icon) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(actor),
                  if (at.isNotEmpty)
                    Text(at, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      );
  Widget _content(Map item, List<Map> files) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('ข้อมูลเอกสาร', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 10),
      Wrap(
        spacing: 28,
        runSpacing: 10,
        children: [
          _field(
            'แผนก / ผู้ขอ',
            '${widget.summary['department'] ?? '–'} / ${widget.summary['ownerName'] ?? '–'}',
          ),
          _field(
            'วันที่–เวลาที่ขอ',
            widget.summary['submittedAt'] == null
                ? 'ไม่มีข้อมูลเดิม'
                : date(widget.summary['submittedAt'], time: true),
          ),
          _field('วันที่บันทึก', date(item['date'])),
          _field(
            'ต้นทาง – ปลายทาง',
            '${item['origin']} – ${item['destination']}',
          ),
          _field(
            'วันที่–เวลาเริ่ม',
            '${date(item['start'])} ${item['startTime'] ?? ''}',
          ),
          _field(
            'วันที่–เวลาสิ้นสุด',
            '${date(item['end'])} ${item['endTime'] ?? ''}',
          ),
          _field('วัตถุประสงค์', '${item['purpose']}'),
          _field('สถานที่ปฏิบัติงาน', '${item['workPlace']}'),
          _field(
            'ประเภทรถ / ทะเบียน',
            '${item['vehicle']} / ${item['registration']}',
          ),
          _field('ระยะทาง', '${item['distance']} กม.'),
          _field(
            'การเดินทาง',
            item['isInterbranch'] == true ? 'ระหว่างสาขา' : 'ปกติ',
          ),
          if (item['rate'] != null)
            _field('อัตราต่อกิโลเมตร', '${money(item['rate'])} บาท'),
          if (item['flat'] != null)
            _field('อัตราเหมาจ่าย', '${money(item['flat'])} บาท'),
          _field('ค่าที่พักต่อคืน', '${money(item['lodgingRate'])} บาท'),
          _field('จำนวนคืนที่พัก', '${item['nights']}'),
          _field('ค่าน้ำมัน', money(item['fuel'])),
          _field('ค่าทางด่วน', money(item['toll'])),
          _field('ค่าที่จอดรถ', money(item['parking'])),
          _field('ค่ายานพาหนะสาธารณะ', money(item['transport'])),
          _field('ค่าที่พัก', money(item['lodging'])),
          if (item['mapUrl'] != null)
            _field('ลิงก์แผนที่', '${item['mapUrl']}'),
        ],
      ),
      const SizedBox(height: 18),
      _totalCard(item['total']),
      const SizedBox(height: 22),
      Text('รูปและเอกสารแนบ', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 12),
      if (files.isEmpty)
        const Text('ไม่มีไฟล์แนบ')
      else
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [for (final f in files) _fileCard(f)],
        ),
      const SizedBox(height: 8),
      Text(
        'กดการ์ดเพื่อดูไฟล์ · รูปภาพสามารถขยายและย่อได้',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 20),
      if (!widget.readOnly) ...[
        Text('หมายเหตุ', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        if (widget.summary['allowReturn'] == true)
          const Text('ตีกลับ : ส่งให้ผู้จัดการแก้ไข'),
        if (widget.summary['allowHold'] == true)
          const Text('พักเอกสาร : หยุดเอกสารชั่วคราว'),
        const Text('ไม่อนุมัติ : เอกสารไม่ผ่านต้องทำเอกสารใหม่ทั้งหมด'),
        const SizedBox(height: 16),
        TextField(
          controller: reason,
          maxLength: 500,
          decoration: const InputDecoration(labelText: 'เหตุผลการดำเนินการ'),
          maxLines: 2,
        ),
      ],
    ],
  );
  Widget _totalCard(dynamic value) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(maxWidth: 330),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colors.primaryContainer.withValues(alpha: .45),
        border: Border.all(
          color: colors.primary.withValues(alpha: .28),
          width: .6,
        ),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 21,
            backgroundColor: colors.primary.withValues(alpha: .12),
            child: Icon(
              Icons.payments_outlined,
              color: colors.primary,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('รวมเงิน', style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 2),
                Text(
                  '${money(value)} บาท',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(String label, String value) => SizedBox(
    width: 220,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        Text(value),
      ],
    ),
  );
  Widget _fileCard(Map f) {
    final id = f['id'];
    final image = '${f['contentType']}'.startsWith('image/');
    return SizedBox(
      key: ValueKey('approval-attachment-$id'),
      width: 180,
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: InkWell(
          onTap: () => openFile(f),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 105,
                child: ColoredBox(
                  color: Colors.white,
                  child: image && id is int
                      ? FutureBuilder<Uint8List>(
                          future: bytes(id),
                          builder: (context, s) => s.hasData
                              ? Image.memory(s.data!, fit: BoxFit.contain)
                              : Center(
                                  child: Icon(
                                    s.hasError
                                        ? Icons.broken_image_outlined
                                        : Icons.image_outlined,
                                  ),
                                ),
                        )
                      : const Center(
                          child: Text(
                            'PDF',
                            style: TextStyle(
                              color: Colors.red,
                              fontSize: 32,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!image)
                      Text(
                        '${f['name']}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    Text(
                      'กดเพื่อดูตัวอย่าง',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImagePreview extends StatefulWidget {
  const _ImagePreview({required this.name, required this.data});
  final String name;
  final Uint8List data;
  @override
  State<_ImagePreview> createState() => _ImagePreviewState();
}

class _ImagePreviewState extends State<_ImagePreview> {
  final transform = TransformationController();
  double scale = 1;
  @override
  void dispose() {
    transform.dispose();
    super.dispose();
  }

  void zoom(double delta) {
    setState(() {
      scale = (scale + delta).clamp(.5, 3);
      transform.value = Matrix4.identity()
        ..scaleByDouble(scale, scale, scale, 1);
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.name),
    content: SizedBox(
      width: 700,
      height: 500,
      child: InteractiveViewer(
        transformationController: transform,
        minScale: .5,
        maxScale: 3,
        child: Center(child: Image.memory(widget.data, fit: BoxFit.contain)),
      ),
    ),
    actions: [
      TextButton(onPressed: () => zoom(-.25), child: const Text('−')),
      Text('${(scale * 100).round()}%'),
      TextButton(onPressed: () => zoom(.25), child: const Text('+')),
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('ปิด'),
      ),
    ],
  );
}
