import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:laoo_purchasing/features/purchasing/purchase_approval_timeline_dialog.dart';
import 'package:laoo_purchasing/features/purchasing/purchasing_responsible_badge.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/api/api_client.dart';
import '../../../../core/api/api_exception.dart';
import '../../../../core/widgets/timed_snack_bar.dart';
import '../../../assistant/assistant_download.dart';

class PurchaseApprovalDetailDialog extends StatefulWidget {
  const PurchaseApprovalDetailDialog({
    super.key,
    required this.api,
    required this.summary,
    this.fromList = false,
  });
  final bool fromList;
  final ApiClient api;
  final Map<String, dynamic> summary;
  @override
  State<PurchaseApprovalDetailDialog> createState() =>
      _PurchaseApprovalDetailDialogState();
}

class _PurchaseApprovalDetailDialogState
    extends State<PurchaseApprovalDetailDialog> {
  late Future<dynamic> detail;
  late final Future<dynamic> responsible;
  final reason = TextEditingController();
  bool saving = false;
  String? error;
  final Map<Object, Future<Map>> attachmentCache = {};
  final Map<Object, Future<Uint8List>> previewCache = {};

  @override
  void initState() {
    super.initState();
    detail = loadDocument();
    timeline = loadTimeline();
    responsible = widget.api.get(
      '/api/purchasing/responsibility/for-request',
      query: {'requestId': '${widget.summary['id']}'},
    );
  }

  Future<dynamic> loadTimeline() => widget.api
      .get('/api/company/purchase-approval/${widget.summary['id']}/timeline')
      .timeout(const Duration(seconds: 15));

  void retryTimeline() {
    setState(() {
      timeline = loadTimeline();
    });
  }

  bool canDecide = false;
  Map approval = {};
  Future<dynamic>? timeline;

  Future<Map> loadDocument() async {
    if (widget.fromList && widget.summary['statusCode'] != 'SUBMITTED')
      return widget.summary;
    try {
      approval =
          await widget.api.get(
                '/api/company/purchase-approval/${widget.summary['id']}/detail',
              )
              as Map;
      canDecide = true;
      return {...widget.summary, ...approval};
    } on ApiException catch (e) {
      if (widget.fromList && (e.isNotFound || e.isForbidden))
        return widget.summary;
      rethrow;
    }
  }

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<bool> confirmAction(String label) async {
    final number =
        widget.summary['number'] ??
        widget.summary['requestNo'] ??
        approval['requestNo'] ??
        '-';
    return await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
            title: Text('ยืนยัน$label'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Divider(),
                Text('ต้องการ$labelหรือไม่?\nเอกสารเลขที่ $number'),
                const Divider(),
              ],
            ),
            actions: [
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
        ) ??
        false;
  }

  Future<void> decide(bool approve) async {
    if (!approve && reason.text.trim().isEmpty) {
      setState(() => error = 'กรุณาระบุเหตุผลที่ไม่อนุมัติ');
      showTimedSnackBar(context, message: error!, error: true);
      return;
    }
    if (!await confirmAction(approve ? 'อนุมัติ' : 'ไม่อนุมัติ') || !mounted)
      return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.api.post(
        '/api/company/purchase-approval/${widget.summary['id']}/decision',
        body: {
          'step': widget.fromList ? approval['step'] : widget.summary['step'],
          'positionCode': widget.fromList
              ? approval['positionCode']
              : widget.summary['positionCode'],
          'approve': approve,
          'reason': approve ? null : reason.text.trim(),
        },
      );
      if (mounted) {
        showTimedSnackBar(
          context,
          message: approve ? 'อนุมัติเอกสารแล้ว' : 'ไม่อนุมัติเอกสารแล้ว',
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted)
        setState(
          () => error = e is ApiException
              ? e.message
              : 'บันทึกผลไม่สำเร็จ กรุณาตรวจสถานะและสิทธิ์ แล้วลองใหม่',
        );
      if (mounted) showTimedSnackBar(context, message: error!, error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<Map> loadAttachment(Map file) => attachmentCache.putIfAbsent(
    file['attachmentId'],
    () async =>
        await widget.api.get(
              '${canDecide ? '/api/company/purchase-approval' : '/api/purchasing/requests'}/${widget.summary['id']}/attachments/${file['attachmentId']}',
            )
            as Map,
  );

  Future<void> openAttachment(Map file) async {
    try {
      final data = await loadAttachment(file);
      await saveAssistantFile(
        '${data['name'] ?? file['name'] ?? 'attachment'}',
        '${data['contentType'] ?? 'application/octet-stream'}',
        base64Decode('${data['base64']}'),
      );
    } catch (_) {
      if (mounted) setState(() => error = 'เปิดไฟล์แนบไม่สำเร็จ กรุณาลองใหม่');
    }
  }

  Future<Uint8List> attachmentPreview(Map file) async {
    final data = await loadAttachment(file);
    final bytes = base64Decode('${data['base64']}');
    final type = '${data['contentType'] ?? ''}'.toLowerCase();
    final name = '${data['name'] ?? file['name'] ?? ''}'.toLowerCase();
    if (type == 'application/pdf' || name.endsWith('.pdf')) {
      final page = await Printing.raster(bytes, pages: [0], dpi: 96).first;
      return page.toPng();
    }
    return bytes;
  }

  Widget attachmentCard(Map file) {
    final name = '${file['name'] ?? ''}'.toLowerCase();
    final supported = RegExp(r'\.(png|jpe?g|webp|gif|pdf)$').hasMatch(name);
    return SizedBox(
      width: 140,
      child: Card(
        elevation: 0,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: supported
            ? FutureBuilder<Uint8List>(
                future: previewCache.putIfAbsent(
                  file['attachmentId'],
                  () => attachmentPreview(file),
                ),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return attachmentFallback(file);
                  }
                  if (!snapshot.hasData) {
                    return const SizedBox(
                      height: 120,
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final bytes = snapshot.data!;
                  return InkWell(
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (dialog) => Dialog(
                        shape: shape,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const ListTile(title: Text('ภาพตัวอย่างไฟล์แนบ')),
                            const Divider(height: 1),
                            Flexible(
                              child: InteractiveViewer(
                                minScale: 0.5,
                                maxScale: 5,
                                child: Image.memory(bytes),
                              ),
                            ),
                            const Divider(height: 1),
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (name.endsWith('.pdf')) ...[
                                    OutlinedButton(
                                      onPressed: () => openAttachment(file),
                                      child: const Text('เปิดเอกสาร'),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  OutlinedButton(
                                    onPressed: () => Navigator.pop(dialog),
                                    child: const Text('ปิด'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    child: SizedBox(
                      height: 120,
                      child: Image.memory(
                        bytes,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => attachmentFallback(file),
                      ),
                    ),
                  );
                },
              )
            : attachmentFallback(file),
      ),
    );
  }

  Widget attachmentFallback(Map file) => InkWell(
    onTap: () => openAttachment(file),
    child: const SizedBox(
      height: 120,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.description_outlined, size: 36),
          SizedBox(height: 8),
          Text('เปิดไฟล์แนบ'),
        ],
      ),
    ),
  );

  Future<void> documentAction(
    String action, {
    String? returnRestartMode,
  }) async {
    if (reason.text.trim().isEmpty) {
      setState(() => error = 'กรุณาระบุเหตุผล');
      showTimedSnackBar(context, message: error!, error: true);
      return;
    }
    final label = action == 'RETURN' ? 'ตีกลับ' : 'พักเอกสาร';
    if (!await confirmAction(label) || !mounted) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.api.post(
        '/api/company/purchase-approval/${widget.summary['id']}/action',
        body: {
          'action': action,
          'reason': reason.text.trim(),
          'returnRestartMode': returnRestartMode,
        },
      );
      if (mounted) {
        showTimedSnackBar(
          context,
          message: action == 'RETURN' ? 'ตีกลับเอกสารแล้ว' : 'พักเอกสารแล้ว',
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted)
        setState(
          () => error = e is ApiException
              ? e.message
              : 'ไม่สามารถดำเนินการได้ กรุณาลองใหม่',
        );
      if (mounted) showTimedSnackBar(context, message: error!, error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> returnDocument(Map data) async {
    String? mode;
    if (data['returnRestartMode'] == 'CHOOSE' &&
        (data['step'] as num? ?? widget.summary['step'] as num? ?? 1) > 1) {
      mode = await showDialog<String>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('เลือกวิธีส่งอนุมัติใหม่'),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Divider(),
              Text('เลือกว่าจะย้อนลำดับอนุมัติอย่างไร'),
              Divider(),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('ปิด'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(dialog, 'CONTINUE'),
              child: const Text('ไม่ย้อนลำดับ'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, 'RESTART'),
              child: const Text('ย้อนลำดับที่ 1'),
            ),
          ],
        ),
      );
      if (mode == null || !mounted) return;
    }
    await documentAction('RETURN', returnRestartMode: mode);
  }

  Widget fields(Map data, Map<String, String> labels) => LayoutBuilder(
    builder: (context, bounds) {
      final columns = bounds.maxWidth >= 760
          ? 4
          : bounds.maxWidth >= 350
          ? 2
          : 1;
      return Wrap(
        spacing: 16,
        runSpacing: 12,
        children: [
          for (final entry in labels.entries)
            SizedBox(
              width: (bounds.maxWidth - (columns - 1) * 16) / columns,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.value,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  SelectableText(
                    '${data[entry.key] ?? '—'}'.trim().isEmpty
                        ? '—'
                        : '${data[entry.key] ?? '—'}',
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );

  Widget itemCard(Map item, List<Map> files, int index) {
    final urgency = switch (item['urgencyLevel']) {
      1 => 'ด่วน',
      2 => 'ด่วนมาก',
      _ => 'ปกติ',
    };
    return Card(
      elevation: 0,
      shape: shape,
      child: ExpansionTile(
        key: ValueKey(item['detailId'] ?? index),
        leading: CircleAvatar(child: Text('${index + 1}')),
        title: Text('${item['itemText'] ?? '—'}'),
        subtitle: Text(urgency),
        childrenPadding: const EdgeInsets.all(16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          fields(item, const {
            'quantity': 'จำนวน',
            'estimatedMin': 'ราคาต่ำสุด',
            'estimatedMax': 'ราคาสูงสุด',
            'neededDate': 'วันที่ต้องการ',
            'previousPoNo': 'เลขที่ PO เดิม',
            'previousPrNo': 'เลขที่ PR เดิม',
            'remark': 'หมายเหตุรายการ',
          }),
          for (var i = 1; i <= 2; i++) ...[
            const Divider(height: 24),
            Text('ผู้ขาย $i', style: Theme.of(context).textTheme.titleMedium),
            fields(item, {
              'vendor${i}Name': 'ชื่อผู้ขาย',
              'vendor${i}Phone': 'โทรศัพท์',
              'vendor${i}CreditDays': 'เครดิต (วัน)',
              'vendor${i}Remark': 'หมายเหตุ',
            }),
          ],
          const Divider(height: 24),
          const Text('ลิงก์อ้างอิง'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 1; i <= 3; i++)
                if ('${item['referenceUrl$i'] ?? ''}'.trim().isNotEmpty)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.open_in_new),
                    label: Text(
                      '\u0e40\u0e1b\u0e34\u0e14\u0e25\u0e34\u0e07\u0e01\u0e4c $i',
                    ),
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    onPressed: () async {
                      final uri = Uri.tryParse(
                        '${item['referenceUrl$i']}'.trim(),
                      );
                      if (uri != null &&
                          ['https', 'http'].contains(uri.scheme) &&
                          uri.host.isNotEmpty &&
                          await launchUrl(uri, webOnlyWindowName: '_blank'))
                        return;
                      if (mounted)
                        setState(() => error = 'เปิดลิงก์อ้างอิงไม่ได้');
                    },
                  ),
            ],
          ),
          const Divider(height: 24),
          Text('ไฟล์แนบ (${files.length})'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final file in files) attachmentCard(file)],
          ),
        ],
      ),
    );
  }

  RoundedRectangleBorder get shape => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(4),
    side: BorderSide(color: Theme.of(context).dividerColor),
  );

  Widget documentBody(Map data) {
    final items = (data['details'] as List? ?? []).whereType<Map>().toList();
    final attachments = (data['attachments'] as List? ?? []).whereType<Map>();
    final color = Theme.of(context).colorScheme.primary;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: color.withAlpha(16),
            borderRadius: BorderRadius.circular(4),
          ),
          child: fields(
            {...data, 'statusLabel': data['statusLabel'] ?? 'รออนุมัติ'},
            const {
              'requestNo': 'เลขที่เอกสาร',
              'requestDate': 'วันที่ขอ',
              'statusLabel': 'สถานะเอกสาร',
              'requesterName': 'ผู้ขอ',
              'divisionName': 'ฝ่าย',
              'departmentName': 'แผนก',
              'previousPoNo': 'เลขที่ PO เดิม',
              'previousPrNo': 'เลขที่ PR เดิม',
              'remark': 'หมายเหตุ',
            },
          ),
        ),
        const SizedBox(height: 12),
        Card(
          shape: shape,
          elevation: 0,
          child: ExpansionTile(
            leading: Icon(Icons.account_tree_outlined, color: color),
            title: const Text('สายการอนุมัติ'),
            childrenPadding: const EdgeInsets.all(16),
            children: [
              FutureBuilder<dynamic>(
                future: timeline,
                builder: (_, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const LinearProgressIndicator();
                  }
                  if (snapshot.hasError || snapshot.data is! Map) {
                    return TextButton(
                      onPressed: retryTimeline,
                      child: const Text(
                        'โหลดประวัติการอนุมัติไม่สำเร็จ · ลองใหม่',
                      ),
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${snapshot.data['patternName'] ?? 'ยังไม่กำหนดรูปแบบการอนุมัติ'}',
                      ),
                      const Divider(),
                      PurchaseApprovalTimelineDialog(
                        embedded: true,
                        row: Map<String, dynamic>.from(data),
                        data: Map<String, dynamic>.from(snapshot.data as Map),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'รายการสินค้า (${items.length})',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: itemCard(items[i], [
              ...(items[i]['attachments'] as List? ?? []).whereType<Map>(),
              ...attachments.where(
                (f) => f['detailId'] == items[i]['detailId'],
              ),
            ], i),
          ),
        if (canDecide)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: reason,
                  maxLines: 2,
                  maxLength: 500,
                  enabled: !saving,
                  onChanged: (_) {
                    if (error?.startsWith('กรุณาระบุเหตุผล') == true) {
                      setState(() => error = null);
                    }
                  },
                  decoration: const InputDecoration(
                    labelText: 'เหตุผลกรณีตีกลับ ไม่อนุมัติ หรือพักเอกสาร',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (error?.startsWith('กรุณาระบุเหตุผล') == true)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    insetPadding: const EdgeInsets.all(12),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1060, maxHeight: 850),
      child: FutureBuilder<dynamic>(
        future: detail,
        builder: (_, snapshot) {
          final data = snapshot.data;
          final actions = canDecide && data is Map;
          final enabled =
              actions && !saving && (data['details'] as List? ?? []).isNotEmpty;
          final close = saving ? null : () => Navigator.pop(context);
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                child: Row(
                  children: [
                    Icon(
                      Icons.inventory_2_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'รายละเอียดใบแจ้งความต้องการสินค้า',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    Expanded(
                      child: PurchasingResponsibleBadge(
                        future: responsible,
                        topPadding: 0,
                        alignment: WrapAlignment.end,
                      ),
                    ),
                    IconButton(
                      onPressed: close,
                      tooltip: 'ปิด',
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: data is Map
                    ? documentBody(data)
                    : Center(
                        child: snapshot.hasError
                            ? const Text(
                                'โหลดรายละเอียดไม่ได้ กรุณาตรวจสอบสิทธิ์และสถานะเอกสาร',
                              )
                            : const CircularProgressIndicator(),
                      ),
              ),
              if (error != null && error?.startsWith('กรุณาระบุเหตุผล') != true)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (actions) ...[
                            if (data['canReturn'] == true)
                              OutlinedButton(
                                onPressed: saving
                                    ? null
                                    : () => returnDocument(data),
                                child: const Text('ตีกลับ'),
                              ),
                            if (data['canHold'] == true)
                              OutlinedButton(
                                onPressed: saving
                                    ? null
                                    : () => documentAction('HOLD'),
                                child: const Text('พักเอกสาร'),
                              ),
                            OutlinedButton(
                              onPressed: enabled ? () => decide(false) : null,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.red.shade700,
                                side: BorderSide(color: Colors.red.shade700),
                              ),
                              child: const Text('ไม่อนุมัติ'),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.end,
                      children: [
                        if (actions)
                          FilledButton(
                            onPressed: enabled ? () => decide(true) : null,
                            child: const Text('อนุมัติ'),
                          ),
                        OutlinedButton(
                          onPressed: close,
                          child: const Text('ปิด'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
