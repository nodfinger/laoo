import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';
import 'shift_template_models.dart';
import 'shift_template_repository.dart';

class ShiftTemplatePage extends StatefulWidget {
  const ShiftTemplatePage({super.key});
  @override
  State<ShiftTemplatePage> createState() => _ShiftTemplatePageState();
}

class _ShiftTemplatePageState extends State<ShiftTemplatePage> {
  final search = TextEditingController();
  late final JsonApiClient api;
  late final ShiftTemplateRepository repo;
  ShiftActions? actions;
  ShiftPageResult data = const ShiftPageResult(
    total: 0,
    page: 1,
    pageSize: 30,
    items: [],
  );
  bool loading = true;
  bool? active = true;
  bool cards = false;
  final Map<int, Future<ShiftDetail>> shiftDetails = {};
  String? message;
  bool messageError = false;
  bool get canCreate => actions?.screenType == 1 && actions?.canCreate == true;
  bool get canEdit => actions?.screenType == 1 && actions?.canEdit == true;
  bool get canDelete => actions?.screenType == 1 && actions?.canDelete == true;
  @override
  void initState() {
    super.initState();
    api = createTimeApiClient();
    repo = ShiftTemplateRepository(api);
    _init();
  }

  @override
  void dispose() {
    search.dispose();
    disposeTimeApiClient(api);
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final a = await repo.actions();
      if (!a.canView) throw StateError('ไม่มีสิทธิ์ดูข้อมูลหน้าจอนี้');
      if (mounted) setState(() => actions = a);
      await load();
    } catch (e) {
      show(timeErrorText(e), true);
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> load({int page = 1}) async {
    setState(() => loading = true);
    try {
      final x = await repo.list(
        search: search.text,
        active: active,
        page: page,
        pageSize: timePageSize,
      );
      if (mounted) {
        setState(() {
          data = x;
          shiftDetails.clear();
        });
      }
    } catch (e) {
      show(timeErrorText(e), true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void show(String text, bool error) {
    if (mounted) {
      setState(() {
        message = text;
        messageError = error;
      });
    }
  }

  Future<void> edit([ShiftSummary? row]) async {
    if (row == null ? !canCreate : !canEdit) return;
    ShiftDetail value = ShiftDetail.empty();
    try {
      if (row != null) value = await repo.get(row.id);
    } catch (e) {
      show(timeErrorText(e), true);
      return;
    }
    if (!mounted) return;
    final saved = await showDialog<ShiftDetail>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ShiftDialog(
        value: value,
        onSave: repo.save,
        onReload: repo.get,
        onUpdated: () => load(page: data.page),
      ),
    );
    if (saved == null) return;
    try {
      await load(page: data.page);
      show('บันทึกข้อมูลสำเร็จ', false);
    } catch (e) {
      show(timeErrorText(e), true);
    }
  }

  Future<void> overview(ShiftSummary row) async {
    try {
      final detail = await repo.get(row.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => _ShiftOverviewDialog(detail: detail),
      );
    } catch (e) {
      show(timeErrorText(e), true);
    }
  }

  Future<void> remove(ShiftSummary row) async {
    if (!canDelete) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => TimeDeleteDialog(itemLabel: row.name),
    );
    if (ok != true || !mounted) return;
    try {
      await repo.delete(row);
      await load(
        page: data.items.length == 1 && data.page > 1
            ? data.page - 1
            : data.page,
      );
      show('ลบข้อมูลสำเร็จ', false);
    } catch (e) {
      show(timeErrorText(e), true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final caption = actions?.caption ?? 'Master กะทำงาน';
    return buildTimeWorkspaceShell(
      pageTitle: caption,
      activeMenu: TimeMenuCodes.shiftTemplates,
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: timeUiTokens.contentMargin,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TimeCaptionCard(
                    api: api,
                    menuCode: TimeMenuCodes.shiftTemplates,
                    caption: caption,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        LaooListCardToggle(
                          tokens: timeUiTokens.workspace,
                          cards: cards,
                          onChanged: (value) => setState(() => cards = value),
                        ),
                        if (canCreate) ...[
                          SizedBox(width: timeUiTokens.itemSpacing),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              fixedSize: const Size.fromHeight(48),
                            ),
                            onPressed: () => edit(),
                            icon: const Icon(Icons.add),
                            label: const Text('เพิ่ม'),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: timeUiTokens.cardPadding,
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        children: [
                          SizedBox(
                            width: 300,
                            child: TextField(
                              controller: search,
                              onSubmitted: (_) => load(),
                              decoration: const InputDecoration(
                                labelText: 'ค้นหา',
                                prefixIcon: Icon(Icons.search),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 180,
                            child: DropdownButtonFormField<bool?>(
                              initialValue: active,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'สถานะ',
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: true,
                                  child: Text('ใช้งาน'),
                                ),
                                DropdownMenuItem(
                                  value: false,
                                  child: Text('ไม่ใช้งาน'),
                                ),
                                DropdownMenuItem(
                                  value: null,
                                  child: Text('ทั้งหมด'),
                                ),
                              ],
                              onChanged: (v) {
                                setState(() => active = v);
                                load();
                              },
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: loading ? null : () => load(),
                            icon: const Icon(Icons.search),
                            label: const Text('ค้นหา'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: timeUiTokens.itemSpacing),
                  Expanded(
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: loading
                          ? const Center(child: CircularProgressIndicator())
                          : data.items.isEmpty
                          ? const Center(child: Text('ไม่พบข้อมูล'))
                          : cards
                          ? ListView.separated(
                              itemCount: data.items.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (c, i) {
                                final r = data.items[i];
                                return ListTile(
                                  leading: CircleAvatar(
                                    child: Text(
                                      '${(data.page - 1) * data.pageSize + i + 1}',
                                    ),
                                  ),
                                  title: Text(r.name),
                                  subtitle: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _standardTimes(r, card: true),
                                      Text(
                                        '${r.sessionCount} รอบลงเวลา · ${r.active ? 'ใช้งาน' : 'ไม่ใช้งาน'}',
                                      ),
                                    ],
                                  ),
                                  trailing: Wrap(
                                    children: [
                                      IconButton(
                                        tooltip: 'ดูภาพรวม',
                                        onPressed: () => overview(r),
                                        icon: const Icon(
                                          Icons.visibility_outlined,
                                        ),
                                      ),
                                      if (canEdit)
                                        IconButton(
                                          tooltip: 'แก้ไข',
                                          onPressed: () => edit(r),
                                          icon: const Icon(Icons.edit_outlined),
                                        ),
                                      if (canDelete)
                                        IconButton(
                                          tooltip: 'ลบ',
                                          onPressed: () => remove(r),
                                          icon: Icon(
                                            Icons.delete_outline,
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.error,
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            )
                          : _table(),
                    ),
                  ),
                  SizedBox(height: timeUiTokens.itemSpacing),
                  TimePaginationCard(
                    tokens: timeUiTokens.workspace,
                    page: data.page,
                    pageCount: data.total == 0
                        ? 1
                        : (data.total / data.pageSize).ceil(),
                    pageSize: data.pageSize,
                    total: data.total,
                    onPrevious: data.page > 1
                        ? () => load(page: data.page - 1)
                        : null,
                    onNext: data.page * data.pageSize < data.total
                        ? () => load(page: data.page + 1)
                        : null,
                  ),
                ],
              ),
            ),
          ),
          if (message != null)
            Positioned(
              top: 12,
              right: 12,
              child: buildTimeMessage(
                message: message!,
                error: messageError,
                onClose: () => setState(() => message = null),
              ),
            ),
        ],
      ),
    );
  }

  Widget _standardTimes(
    ShiftSummary row, {
    bool card = false,
  }) => FutureBuilder<ShiftDetail>(
    future: shiftDetails.putIfAbsent(row.id, () => repo.get(row.id)),
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Text('โหลดเวลาไม่สำเร็จ');
      if (!snapshot.hasData) return const Text('กำลังโหลด');
      final rules = snapshot.data!.rules;
      if (rules.isEmpty) return const Text('-');
      final times = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final rule in rules)
            Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: timeUiTokens.primaryColor.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '${rule.inTime}${rule.inDay == 1 ? ' วันถัดไป' : ''} - ${rule.outTime}${rule.outDay == 1 ? ' วันถัดไป' : ''}',
              ),
            ),
        ],
      );
      return card
          ? SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: times,
            )
          : times;
    },
  );

  Widget _table() => LaooWorkspaceDataTable(
    tokens: timeUiTokens.workspace,
    headingRowColor: WidgetStatePropertyAll(
      timeUiTokens.primaryColor.withValues(alpha: .10),
    ),
    columns: const [
      LaooWorkspaceTableColumns.id,
      DataColumn(label: Text('จัดการ'), columnWidth: FixedColumnWidth(160)),
      DataColumn(label: Text('ชื่อกะ'), columnWidth: FixedColumnWidth(220)),
      DataColumn(
        label: Text('เวลามาตรฐาน'),
        columnWidth: IntrinsicColumnWidth(),
      ),
      DataColumn(label: Text('รอบลงเวลา')),
      DataColumn(label: Text('สถานะ')),
    ],
    rows: [
      for (var index = 0; index < data.items.length; index++)
        DataRow(
          cells: [
            DataCell(Text('${(data.page - 1) * data.pageSize + index + 1}')),
            DataCell(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'ดูภาพรวม',
                    onPressed: () => overview(data.items[index]),
                    icon: const Icon(Icons.visibility_outlined),
                  ),
                  if (canEdit)
                    IconButton(
                      tooltip: 'แก้ไข',
                      onPressed: () => edit(data.items[index]),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  if (canDelete)
                    IconButton(
                      tooltip: 'ลบ',
                      onPressed: () => remove(data.items[index]),
                      icon: Icon(
                        Icons.delete_outline,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
            DataCell(Text(data.items[index].name)),
            DataCell(_standardTimes(data.items[index])),
            DataCell(Text('${data.items[index].sessionCount}')),
            DataCell(Text(data.items[index].active ? 'ใช้งาน' : 'ไม่ใช้งาน')),
          ],
        ),
    ],
  );
}

class _ShiftOverviewDialog extends StatelessWidget {
  const _ShiftOverviewDialog({required this.detail});
  final ShiftDetail detail;

  String at(int day, String time) =>
      '${day == 0 ? 'วันเริ่มกะ' : 'วันถัดไป'} $time';

  Widget timeCell(
    BuildContext context,
    int day,
    String time, {
    bool standard = false,
  }) {
    final color = day == 1
        ? Theme.of(context).colorScheme.errorContainer
        : standard
        ? timeUiTokens.primaryColor.withValues(alpha: .12)
        : Colors.transparent;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text('$time${day == 1 ? ' วันถัดไป' : ''}'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('ภาพรวมกะ ${detail.name}'),
    content: SizedBox(
      width: 720,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'สายได้ ${detail.late} นาที  ·  ออกก่อนได้ ${detail.early} นาที',
            ),
            if (detail.description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('รายละเอียด: ${detail.description}'),
            ],
            if (detail.segments.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'ช่วงเวลาของกะ',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              for (final segment in detail.segments)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${segment.type == 'BREAK'
                        ? 'พัก'
                        : segment.type == 'OT'
                        ? 'OT'
                        : 'ทำงาน'}  ${at(segment.startDay, segment.startTime)} – ${at(segment.endDay, segment.endTime)}',
                  ),
                ),
            ],
            const SizedBox(height: 16),
            for (final rule in detail.rules) ...[
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${rule.type == 'BREAK'
                          ? 'พัก'
                          : rule.type == 'OT'
                          ? 'OT'
                          : 'ทำงาน'} - ${rule.name}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Table(
                      columnWidths: const {0: FixedColumnWidth(65)},
                      defaultVerticalAlignment:
                          TableCellVerticalAlignment.middle,
                      children: [
                        const TableRow(
                          children: [
                            Text('ประเภท'),
                            Text('เริ่ม'),
                            Text('มาตรฐาน'),
                            Text('สิ้นสุด'),
                          ],
                        ),
                        TableRow(
                          children: [
                            Text('เข้า'),
                            timeCell(context, rule.inStartDay, rule.inStart),
                            timeCell(
                              context,
                              rule.inDay,
                              rule.inTime,
                              standard: true,
                            ),
                            timeCell(context, rule.inEndDay, rule.inEnd),
                          ],
                        ),
                        TableRow(
                          children: [
                            Text('ออก'),
                            timeCell(context, rule.outStartDay, rule.outStart),
                            timeCell(
                              context,
                              rule.outDay,
                              rule.outTime,
                              standard: true,
                            ),
                            timeCell(context, rule.outEndDay, rule.outEnd),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (detail.rules.isEmpty) const Text('ไม่มีรอบลงเวลา'),
          ],
        ),
      ),
    ),
    actions: [
      Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          const Divider(),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('ปิด'),
          ),
        ],
      ),
    ],
  );
}

class _ShiftDialog extends StatefulWidget {
  const _ShiftDialog({
    required this.value,
    required this.onSave,
    required this.onReload,
    required this.onUpdated,
  });
  final ShiftDetail value;
  final Future<void> Function(ShiftDetail) onSave;
  final Future<ShiftDetail> Function(int) onReload;
  final Future<void> Function() onUpdated;
  @override
  State<_ShiftDialog> createState() => _ShiftDialogState();
}

class _ShiftDialogState extends State<_ShiftDialog> {
  late ShiftDetail v;
  int selectedRule = 0;
  int helperRevision = 0;
  bool saving = false;
  bool reloadRequired = false;
  String? helperMessage;
  bool helperMessageError = false;
  OverlayEntry? helperAlert;
  final Map<ShiftSessionRule, TextEditingController> windowHours = {};
  final Map<ShiftSessionRule, TextEditingController> helperEntryTimes = {};
  final Map<ShiftSessionRule, TextEditingController> helperExitTimes = {};
  var form = GlobalKey<FormState>();
  @override
  void initState() {
    super.initState();
    v = widget.value;
  }

  @override
  void dispose() {
    helperAlert?.remove();
    for (final controller in windowHours.values) {
      controller.dispose();
    }
    for (final controller in helperEntryTimes.values) {
      controller.dispose();
    }
    for (final controller in helperExitTimes.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void showHelperAlert(String message, {required bool error}) {
    final overlay = Overlay.of(context, rootOverlay: true);
    helperAlert?.remove();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => Positioned(
        top: 16,
        right: 16,
        child: SafeArea(
          child: buildTimeMessage(
            message: message,
            error: error,
            onClose: () {
              if (!identical(helperAlert, entry)) return;
              helperAlert = null;
              if (entry.mounted) entry.remove();
            },
          ),
        ),
      ),
    );
    helperAlert = entry;
    overlay.insert(entry);
  }

  Widget windowHelper(ShiftSessionRule rule) {
    final hours = windowHours.putIfAbsent(
      rule,
      () => TextEditingController(text: '1'),
    );
    final entry = helperEntryTimes.putIfAbsent(
      rule,
      () => TextEditingController(text: rule.inTime),
    );
    final exit = helperExitTimes.putIfAbsent(
      rule,
      () => TextEditingController(text: rule.outTime),
    );

    int? minuteOf(String value) {
      final parts = value.split(':');
      if (parts.length != 2) return null;
      final hour = int.tryParse(parts[0]);
      final minute = int.tryParse(parts[1]);
      if (hour == null || hour > 23 || minute == null || minute > 59) {
        return null;
      }
      return hour * 60 + minute;
    }

    String clock(int value) =>
        '${(value ~/ 60).toString().padLeft(2, '0')}:${(value % 60).toString().padLeft(2, '0')}';

    void apply() {
      final marginHours = int.tryParse(hours.text);
      final entryMinute = minuteOf(entry.text);
      final exitMinute = minuteOf(exit.text);
      if (marginHours == null ||
          marginHours < 0 ||
          marginHours > 12 ||
          entryMinute == null ||
          exitMinute == null) {
        const message =
            'กรุณาระบุเวลาเข้า/ออกรูปแบบ HH:mm และชั่วโมงก่อนเข้า/หลังออก 0–12';
        setState(() {
          helperMessage = message;
          helperMessageError = true;
        });
        showHelperAlert(message, error: true);
        return;
      }
      final entryAbsolute = entryMinute == 0 ? 1440 : entryMinute;
      var exitAbsolute = (entryAbsolute ~/ 1440) * 1440 + exitMinute;
      if (exitAbsolute <= entryAbsolute) exitAbsolute += 1440;
      final start = entryAbsolute - marginHours * 60;
      final entryEnd = entryAbsolute + marginHours * 60;
      final exitStart = exitAbsolute - marginHours * 60;
      final end = exitAbsolute + marginHours * 60;
      if (start < 0 || exitStart < 0 || entryEnd >= 2880 || end >= 2880) {
        const message =
            'ช่วงเวลาที่คำนวณเกินวันเริ่มกะหรือวันถัดไป กรุณาปรับเวลา ชั่วโมง หรือวันอ้างอิง';
        setState(() {
          helperMessage = message;
          helperMessageError = true;
        });
        showHelperAlert(message, error: true);
        return;
      }
      final startText =
          '${start ~/ 1440 == 0 ? 'วันเริ่มกะ' : 'วันถัดไป'} ${clock(start % 1440)}';
      final endText =
          '${end ~/ 1440 == 0 ? 'วันเริ่มกะ' : 'วันถัดไป'} ${clock(end % 1440)}';
      final successMessage =
          'กำหนดช่วงรับแล้ว: เริ่มรับเข้า $startText และสิ้นสุดรับออก $endText';
      setState(() {
        rule.inStartDay = start ~/ 1440;
        rule.inStart = clock(start % 1440);
        rule.inDay = entryAbsolute ~/ 1440;
        rule.inTime = clock(entryAbsolute % 1440);
        rule.inEndDay = entryEnd ~/ 1440;
        rule.inEnd = clock(entryEnd % 1440);
        rule.outStartDay = exitStart ~/ 1440;
        rule.outStart = clock(exitStart % 1440);
        rule.outDay = exitAbsolute ~/ 1440;
        rule.outTime = clock(exitAbsolute % 1440);
        rule.outEndDay = end ~/ 1440;
        rule.outEnd = clock(end % 1440);
        helperRevision++;
        helperMessage = successMessage;
        helperMessageError = false;
      });
      showHelperAlert(successMessage, error: false);
    }

    Widget helperTime(String label, TextEditingController controller) =>
        SizedBox(
          width: 104,
          child: TextFormField(
            controller: controller,
            keyboardType: TextInputType.number,
            inputFormatters: [_TimeFormatter()],
            decoration: InputDecoration(labelText: label, hintText: 'HH:mm'),
          ),
        );

    final emphasis = timeUiTokens.primaryColor;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: emphasis.withValues(alpha: .05),
        border: Border.all(color: emphasis, width: 1.2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ตัวช่วยกำหนดช่วงรับเวลา',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: emphasis,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              helperTime('เวลาเข้า', entry),
              helperTime('เวลาออก', exit),
              SizedBox(
                width: 118,
                child: TextFormField(
                  controller: hours,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'ก่อนเข้า/หลังออก (ชม.)',
                    isDense: true,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: saving ? null : apply,
                icon: const Icon(Icons.auto_fix_high),
                label: const Text('ช่วยกำหนด'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'กดแล้วกำหนดเวลาเข้าและออก: เริ่มรับ = เวลามาตรฐาน − ชั่วโมง และสิ้นสุดรับ = เวลามาตรฐาน + ชั่วโมง',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Text(
            'กรณีเที่ยงคืน ใส่เวลา 00:00 และเลือกวันอ้างอิงเป็นวันถัดไป เมื่อเที่ยงคืนตรงกับวันถัดจากวันเริ่มกะ',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TimeWorkspaceTheme(
    child: Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1250, maxHeight: 760),
        child: Form(
          key: form,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                child: Row(
                  children: [
                    Icon(
                      Icons.schedule_outlined,
                      color: timeUiTokens.primaryColor,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        v.id == null ? 'เพิ่มกะทำงาน' : 'แก้ไขกะทำงาน',
                        style: timeUiTokens.captionStyle,
                      ),
                    ),
                    IconButton(
                      onPressed: saving ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Row(
                      children: [
                        const Text('สถานะ'),
                        const SizedBox(width: 8),
                        Switch(
                          value: v.active,
                          activeTrackColor: timeUiTokens.primaryColor,
                          activeThumbColor: Colors.white,
                          onChanged: (x) => setState(() => v.active = x),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        field(
                          'ชื่อกะ *',
                          v.name,
                          (x) => v.name = x,
                          width: 360,
                        ),
                        SizedBox(width: 200, child: effectiveDate()),
                        number('สายได้ (นาที)', v.late, (x) => v.late = x),
                        number(
                          'ออกก่อนได้ (นาที)',
                          v.early,
                          (x) => v.early = x,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final description = field(
                          'รายละเอียด',
                          v.description,
                          (x) => v.description = x,
                          width: constraints.maxWidth.clamp(0, 360).toDouble(),
                          required: false,
                        );
                        final helper = v.rules.isEmpty
                            ? const SizedBox.shrink()
                            : windowHelper(
                                v.rules[selectedRule.clamp(
                                  0,
                                  v.rules.length - 1,
                                )],
                              );
                        if (constraints.maxWidth < 860) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              description,
                              const SizedBox(height: 12),
                              helper,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            description,
                            const SizedBox(width: 12),
                            Expanded(child: helper),
                          ],
                        );
                      },
                    ),
                    if (helperMessage != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        helperMessage!,
                        style: TextStyle(
                          color: helperMessageError
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final narrow = constraints.maxWidth < 650;
                        final tabs = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'รอบลงเวลาของกะ',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 12),
                            for (final entry in v.rules.asMap().entries)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    alignment: Alignment.centerLeft,
                                    backgroundColor: selectedRule == entry.key
                                        ? timeUiTokens.primaryColor.withValues(
                                            alpha: .12,
                                          )
                                        : null,
                                  ),
                                  onPressed: () =>
                                      setState(() => selectedRule = entry.key),
                                  child: Text(
                                    entry.value.name.trim().isEmpty
                                        ? 'รอบใหม่'
                                        : entry.value.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            Row(
                              children: [
                                IconButton(
                                  tooltip: 'เลื่อนรอบขึ้น',
                                  onPressed: selectedRule > 0
                                      ? () => moveRule(-1)
                                      : null,
                                  icon: const Icon(Icons.arrow_upward),
                                ),
                                IconButton(
                                  tooltip: 'เลื่อนรอบลง',
                                  onPressed: selectedRule < v.rules.length - 1
                                      ? () => moveRule(1)
                                      : null,
                                  icon: const Icon(Icons.arrow_downward),
                                ),
                              ],
                            ),
                            OutlinedButton.icon(
                              onPressed: () => setState(() {
                                v.rules.add(
                                  ShiftSessionRule(
                                    sequenceNo: v.rules.length + 1,
                                  ),
                                );
                                selectedRule = v.rules.length - 1;
                              }),
                              icon: const Icon(Icons.add),
                              label: const Text('เพิ่มรายการ'),
                            ),
                          ],
                        );
                        final content = IndexedStack(
                          index: selectedRule,
                          children: [
                            for (final entry in v.rules.asMap().entries)
                              rule(entry.key, entry.value),
                          ],
                        );
                        if (narrow) {
                          return Column(
                            children: [
                              tabs,
                              const SizedBox(height: 16),
                              content,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(width: 190, child: tabs),
                            const SizedBox(width: 16),
                            Expanded(child: content),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton(
                      onPressed: saving ? null : () => Navigator.pop(context),
                      child: const Text('ยกเลิก'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: saving || reloadRequired ? null : save,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('บันทึก'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  Widget effectiveDate() => InkWell(
    onTap: () async {
      final picked = await showDatePicker(
        context: context,
        initialDate: v.effectiveFrom,
        firstDate: DateTime(
          DateTime.now().year,
          DateTime.now().month,
          DateTime.now().day,
        ),
        lastDate: DateTime(DateTime.now().year + 5, 12, 31),
      );
      if (picked != null) {
        setState(() => v.effectiveFrom = picked);
      }
    },
    child: InputDecorator(
      decoration: const InputDecoration(
        labelText: 'วันที่เริ่มใช้ *',
        suffixIcon: Icon(Icons.calendar_month_outlined),
      ),
      child: Text(
        '${v.effectiveFrom.day.toString().padLeft(2, '0')}/'
        '${v.effectiveFrom.month.toString().padLeft(2, '0')}/'
        '${v.effectiveFrom.year}',
      ),
    ),
  );
  void moveRule(int direction) {
    setState(() {
      final selected = v.rules.removeAt(selectedRule);
      selectedRule += direction;
      v.rules.insert(selectedRule, selected);
    });
  }

  Widget rule(int index, ShiftSessionRule x) {
    final entry = punchGroup(
      switch (x.type) {
        'BREAK' => 'เข้าพัก',
        'OT' => 'เริ่ม OT',
        _ => 'เข้า',
      },
      [
        timeSlot(
          'เริ่มรับเข้า',
          x.inStart,
          (z) => x.inStart = z,
          x.inStartDay,
          (z) => x.inStartDay = z,
        ),
        timeSlot(
          'เวลามาตรฐาน',
          x.inTime,
          (z) => x.inTime = z,
          x.inDay,
          (z) => x.inDay = z,
        ),
        timeSlot(
          'สิ้นสุดรับเข้า',
          x.inEnd,
          (z) => x.inEnd = z,
          x.inEndDay,
          (z) => x.inEndDay = z,
        ),
      ],
    );
    final exit = punchGroup(
      switch (x.type) {
        'BREAK' => 'กลับจากพัก',
        'OT' => 'สิ้นสุด OT',
        _ => 'ออก',
      },
      [
        timeSlot(
          'เริ่มรับออก',
          x.outStart,
          (z) => x.outStart = z,
          x.outStartDay,
          (z) => x.outStartDay = z,
        ),
        timeSlot(
          'เวลามาตรฐาน',
          x.outTime,
          (z) => x.outTime = z,
          x.outDay,
          (z) => x.outDay = z,
        ),
        timeSlot(
          'สิ้นสุดรับออก',
          x.outEnd,
          (z) => x.outEnd = z,
          x.outEndDay,
          (z) => x.outEndDay = z,
        ),
      ],
    );
    return Card(
      key: ValueKey((x, helperRevision)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: x.type,
                    decoration: const InputDecoration(labelText: 'ประเภท'),
                    items: const [
                      DropdownMenuItem(value: 'WORK', child: Text('ทำงาน')),
                      DropdownMenuItem(value: 'BREAK', child: Text('พัก')),
                      DropdownMenuItem(value: 'OT', child: Text('OT')),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => x.type = value);
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: field(
                    'ชื่อรอบ *',
                    x.name,
                    (z) => setState(() => x.name = z),
                    width: double.infinity,
                  ),
                ),
                IconButton(
                  tooltip: 'ลบรอบ',
                  onPressed: v.rules.length > 1
                      ? () => setState(() {
                          v.rules.removeAt(index);
                          selectedRule = selectedRule.clamp(
                            0,
                            v.rules.length - 1,
                          );
                        })
                      : null,
                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                entry,
                const SizedBox(height: 24),
                exit,
                const SizedBox(height: 16),
                Text(
                  'วันอ้างอิง กำหนดว่าเวลาของช่องนั้นเป็นวันเริ่มกะหรือวันถัดไป เช่น กะข้ามคืนให้ออกเวลา 01:00 เลือกวันถัดไป\n'
                  'เริ่มรับเข้า–สิ้นสุดรับเข้า คือช่วงเวลาที่ระบบรับรายการเข้า เช่น 06:00–12:00\n'
                  'เริ่มรับออก–สิ้นสุดรับออก คือช่วงเวลาที่ระบบรับรายการออก เช่น 16:30–23:00\n'
                  'เวลามาตรฐาน คือเวลาเข้าและออกที่กำหนดของรอบ เช่น เข้า 08:00 ออก 17:00 ใช้เทียบเวลามาสายและออกก่อนตามค่าที่กำหนด',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget timeSlot(
    String label,
    String value,
    ValueChanged<String> change,
    int offset,
    ValueChanged<int> changeDay,
  ) => Row(
    children: [
      Expanded(child: day('วันอ้างอิง', offset, changeDay)),
      const SizedBox(width: 8),
      Expanded(child: time(label, value, change)),
    ],
  );
  Widget punchGroup(String title, List<Widget> slots) => Container(
    padding: const EdgeInsets.only(left: 16),
    decoration: BoxDecoration(
      border: Border(
        left: BorderSide(color: timeUiTokens.primaryColor, width: 2),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: timeUiTokens.primaryColor,
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 660
                ? 3
                : constraints.maxWidth >= 440
                ? 2
                : 1;
            final width = (constraints.maxWidth - 10 * (columns - 1)) / columns;
            return Wrap(
              spacing: 10,
              runSpacing: 16,
              children: [
                for (final slot in slots) SizedBox(width: width, child: slot),
              ],
            );
          },
        ),
      ],
    ),
  );
  Widget field(
    String label,
    String value,
    ValueChanged<String> change, {
    double width = 180,
    bool required = true,
  }) => SizedBox(
    width: width,
    child: TextFormField(
      initialValue: value,
      decoration: InputDecoration(labelText: label),
      validator: (x) =>
          required && x!.trim().isEmpty ? 'กรุณาระบุข้อมูล' : null,
      onChanged: change,
    ),
  );
  Widget number(String label, int value, ValueChanged<int> change) => SizedBox(
    width: 170,
    child: TextFormField(
      initialValue: '$value',
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: label),
      validator: (x) =>
          int.tryParse(x ?? '') == null ? 'กรุณาระบุตัวเลข' : null,
      onChanged: (x) => change(int.tryParse(x) ?? 0),
    ),
  );
  Widget day(String label, int value, ValueChanged<int> change) => SizedBox(
    width: 145,
    child: DropdownButtonFormField<int>(
      isExpanded: true,
      initialValue: value,
      decoration: InputDecoration(labelText: label),
      items: const [
        DropdownMenuItem(value: 0, child: Text('วันเริ่มกะ')),
        DropdownMenuItem(value: 1, child: Text('วันถัดไป')),
      ],
      onChanged: (x) => change(x!),
    ),
  );
  Widget time(String label, String value, ValueChanged<String> change) =>
      SizedBox(
        width: 125,
        child: TextFormField(
          initialValue: value,
          keyboardType: TextInputType.number,
          inputFormatters: [_TimeFormatter()],
          decoration: InputDecoration(labelText: label, hintText: 'HH:mm'),
          validator: (x) =>
              RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(x ?? '')
              ? null
              : 'HH:mm',
          onChanged: change,
        ),
      );
  Future<void> save() async {
    for (var i = 0; i < v.rules.length; i++) {
      v.rules[i].sequenceNo = i + 1;
    }
    if (form.currentState!.validate()) {
      int minute(int day, String time) {
        final parts = time.split(':');
        return day * 1440 + int.parse(parts[0]) * 60 + int.parse(parts[1]);
      }

      for (var i = 0; i < v.rules.length; i++) {
        final r = v.rules[i];
        final inStart = minute(r.inStartDay, r.inStart);
        final inTime = minute(r.inDay, r.inTime);
        final inEnd = minute(r.inEndDay, r.inEnd);
        final outStart = minute(r.outStartDay, r.outStart);
        final outTime = minute(r.outDay, r.outTime);
        final outEnd = minute(r.outEndDay, r.outEnd);
        String point(int day, String time) =>
            '${day == 0 ? 'วันเริ่มกะ' : 'วันถัดไป'} $time';
        String? problem;
        if (inStart >= inEnd) {
          problem =
              'เริ่มรับเข้า ${point(r.inStartDay, r.inStart)} ต้องก่อนสิ้นสุดรับเข้า ${point(r.inEndDay, r.inEnd)}';
        } else if (outStart >= outEnd) {
          problem =
              'เริ่มรับออก ${point(r.outStartDay, r.outStart)} ต้องก่อนสิ้นสุดรับออก ${point(r.outEndDay, r.outEnd)}';
        } else if (inTime < inStart || inTime > inEnd) {
          problem =
              'เวลาเข้ามาตรฐาน ${point(r.inDay, r.inTime)} อยู่นอกช่วงรับเข้า ${point(r.inStartDay, r.inStart)} ถึง ${point(r.inEndDay, r.inEnd)}';
        } else if (outTime < outStart || outTime > outEnd) {
          problem =
              'เวลาออกมาตรฐาน ${point(r.outDay, r.outTime)} อยู่นอกช่วงรับออก ${point(r.outStartDay, r.outStart)} ถึง ${point(r.outEndDay, r.outEnd)}';
        } else if (inTime >= outTime) {
          problem =
              'เวลาออกมาตรฐาน ${point(r.outDay, r.outTime)} ต้องหลังเวลาเข้ามาตรฐาน ${point(r.inDay, r.inTime)}';
        }
        if (problem != null) {
          setState(() => selectedRule = i);
          await showSaveError(
            'รอบ ${r.name}\n\n$problem\n\nกรุณาปรับวันอ้างอิงหรือเวลาในช่องที่ระบุ แล้วบันทึกอีกครั้ง',
          );
          return;
        }
      }
      setState(() => saving = true);
      try {
        await widget.onSave(v);
        if (!mounted) return;
        if (v.id == null) {
          Navigator.pop(context, v);
          return;
        }
        try {
          final updated = await widget.onReload(v.id!);
          if (!mounted) return;
          for (final controller in windowHours.values) {
            controller.dispose();
          }
          for (final controller in helperEntryTimes.values) {
            controller.dispose();
          }
          for (final controller in helperExitTimes.values) {
            controller.dispose();
          }
          windowHours.clear();
          helperEntryTimes.clear();
          helperExitTimes.clear();
          setState(() {
            v = updated;
            selectedRule = 0;
            form = GlobalKey<FormState>();
          });
          showHelperAlert('บันทึกข้อมูลสำเร็จ', error: false);
        } catch (e) {
          if (!mounted) return;
          setState(() => reloadRequired = true);
          await showSaveError(
            'บันทึกข้อมูลสำเร็จ แต่โหลดข้อมูลล่าสุดไม่สำเร็จ กรุณาปิดหน้าต่างและเปิดกะนี้อีกครั้งก่อนแก้ไขต่อ\n\n${timeErrorText(e)}',
            title: 'โหลดข้อมูลล่าสุดไม่สำเร็จ',
          );
        }
        await widget.onUpdated();
      } catch (e) {
        if (mounted) await showSaveError(timeErrorText(e));
      } finally {
        if (mounted) setState(() => saving = false);
      }
      return;
    }
    final invalid = v.rules.indexWhere((rule) {
      final times = [
        rule.inStart,
        rule.inTime,
        rule.inEnd,
        rule.outStart,
        rule.outTime,
        rule.outEnd,
      ];
      return rule.name.trim().isEmpty ||
          times.any(
            (time) => !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(time),
          );
    });
    if (invalid >= 0) setState(() => selectedRule = invalid);
    await showSaveError('กรุณาตรวจสอบข้อมูลที่ระบุให้ถูกต้อง');
  }

  Future<void> showSaveError(
    String message, {
    String title = 'บันทึกข้อมูลไม่สำเร็จ',
  }) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        title,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
      content: Text(message),
      actions: [
        const Divider(),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: () => Navigator.pop(context),
          child: const Text('ปิด'),
        ),
      ],
    ),
  );
}

class _TimeFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > 4) digits = digits.substring(0, 4);
    if (oldValue.text.length > newValue.text.length &&
        oldValue.text.endsWith(':') &&
        newValue.text.length == 2) {
      digits = digits.substring(0, 1);
    }
    final formatted = digits.length >= 2
        ? '${digits.substring(0, 2)}:${digits.substring(2)}'
        : digits;
    final beforeCursor = newValue.text
        .substring(
          0,
          newValue.selection.extentOffset.clamp(0, newValue.text.length),
        )
        .replaceAll(RegExp(r'[^0-9]'), '')
        .length;
    final cursor = (beforeCursor + (beforeCursor >= 2 ? 1 : 0)).clamp(
      0,
      formatted.length,
    );
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: cursor),
    );
  }
}
