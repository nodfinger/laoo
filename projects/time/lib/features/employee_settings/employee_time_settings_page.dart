import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';

import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';
import 'employee_time_settings_models.dart';
import 'employee_time_settings_repository.dart';

class EmployeeTimeSettingsPage extends StatefulWidget {
  const EmployeeTimeSettingsPage({super.key});

  @override
  State<EmployeeTimeSettingsPage> createState() =>
      _EmployeeTimeSettingsPageState();
}

class _EmployeeTimeSettingsPageState extends State<EmployeeTimeSettingsPage> {
  final _search = TextEditingController();
  late final JsonApiClient _api;
  late final EmployeeTimeSettingsRepository _repository;
  EmployeeTimeActions? _actions;
  EmployeeTimeSettingsResult _data = const EmployeeTimeSettingsResult(
    total: 0,
    page: 1,
    pageSize: 30,
    items: [],
  );
  EmployeeOrganizationFilterOptions _organizationFilters =
      const EmployeeOrganizationFilterOptions(divisions: [], departments: []);
  bool _loading = true;
  bool _cards = false;
  String _employeeNameDisplay = 'FULL';
  final Set<String> _activeValues = {'1'};
  final Set<String> _requirementValues = {'REQUIRED'};
  final Set<String> _divisionValues = {};
  final Set<String> _departmentValues = {};
  int _page = 1;
  String? _message;
  bool _messageError = false;

  @override
  void initState() {
    super.initState();
    _api = createTimeApiClient();
    _repository = EmployeeTimeSettingsRepository(_api);
    _initialize();
  }

  @override
  void dispose() {
    _search.dispose();
    disposeTimeApiClient(_api);
    super.dispose();
  }

  Future<void> _initialize() async {
    try {
      final actions = await _repository.actions();
      if (!actions.canView) throw StateError('ไม่มีสิทธิ์ดูข้อมูลหน้าจอนี้');
      final setup = await _api.get('/api/system/company-setup/runtime') as Map;
      _employeeNameDisplay = setup['employeeNameDisplay']?.toString() ?? 'FULL';
      if (!mounted) return;
      setState(() => _actions = actions);
      final organizationFilters = await _repository.organizationFilters();
      if (!mounted) return;
      setState(() => _organizationFilters = organizationFilters);
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _show(timeErrorText(error), error: true);
    }
  }

  Future<void> _load({int? page}) async {
    if (mounted) setState(() => _loading = true);
    try {
      final data = await _repository.list(
        search: _search.text.trim(),
        activeValues: _activeValues.isEmpty ? null : _activeValues.join(','),
        requirementValues: _requirementValues.isEmpty ? null : _requirementValues.join(','),
        divisionValues: _divisionValues.isEmpty ? null : _divisionValues.join(','),
        departmentValues: _departmentValues.isEmpty ? null : _departmentValues.join(','),
        page: page ?? _page,
        pageSize: timePageSize,
      );
      if (!mounted) return;
      setState(() {
        _data = data;
        _page = data.page;
      });
    } catch (error) {
      if (mounted) _show(timeErrorText(error), error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _show(String message, {required bool error}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _messageError = error;
    });
  }

  void _select(EmployeeTimeSettingRecord employee) {
    if (_actions?.canEdit != true) return;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: SizedBox(
          width: 520,
          height: 490,
          child: _editorCard(employee, () => Navigator.pop(dialogContext)),
        ),
      ),
    );
  }

  Future<bool> _save(EmployeeTimeSettingRecord employee, EmployeeTimeSettingsUpdate request) async {
    try {
      await _repository.update(employee.employeeId, request);
      await _load();
      if (mounted) _show('บันทึกข้อมูลสำเร็จ', error: false);
      return true;
    } catch (error) {
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('บันทึกไม่สำเร็จ'),
            content: Text(timeErrorText(error)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('ปิด')),
            ],
          ),
        );
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final caption = _actions?.caption ?? 'พนักงาน–ลงเวลาทำงาน';
    return buildTimeWorkspaceShell(
      pageTitle: caption,
      activeMenu: TimeMenuCodes.employeeSettings,
      child: Stack(
        children: [
          Positioned.fill(child: _content(caption)),
          if (_message != null)
            Positioned(
              top: 12,
              right: 12,
              child: buildTimeMessage(
                message: _message!,
                error: _messageError,
                onClose: () => setState(() => _message = null),
              ),
            ),
        ],
      ),
    );
  }

  Widget _content(String caption) {
    final tokens = timeUiTokens;
    final pages = _data.total == 0 ? 1 : (_data.total / _data.pageSize).ceil();
    return Container(
      color: tokens.backgroundColor,
      padding: tokens.contentMargin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _card(
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(Icons.badge_outlined, color: tokens.primaryColor),
                      SizedBox(width: tokens.itemSpacing),
                      Flexible(child: Text(caption, style: tokens.captionStyle)),
                      const LaooPageFavoriteButton(),
                    ],
                  ),
                ),
                LaooListCardToggle(
                  tokens: tokens.workspace,
                  cards: _cards,
                  onChanged: (value) => setState(() => _cards = value),
                ),
              ],
            ),
          ),
          SizedBox(height: tokens.workspace.captionFilterSpacing),
          _filterCard(),
          SizedBox(height: tokens.cardSpacing),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final list = _listCard(
                  constraints.maxWidth < tokens.compactBreakpoint || _cards,
                );
                return list;
              },
            ),
          ),
          SizedBox(height: tokens.cardSpacing),
          _pagination(pages),
        ],
      ),
    );
  }

  Widget _filterCard() {
    final tokens = timeUiTokens;
    return _card(
      Wrap(
        spacing: tokens.itemSpacing,
        runSpacing: tokens.itemSpacing,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          SizedBox(
            width: 190,
            child: TextField(
              controller: _search,
              style: tokens.inputStyle,
              decoration: _inputDecoration(
                label: 'ค้นหา',
                hint: 'รหัส ชื่อ หรือรหัสที่เครื่อง',
                prefix: const Icon(Icons.search),
              ),
              onSubmitted: (_) => _load(page: 1),
            ),
          ),
          SizedBox(
            height: 40,
            child: FilledButton.icon(
              onPressed: _loading ? null : () => _load(page: 1),
              style: _buttonStyle(),
              icon: const Icon(Icons.search),
              label: const Text('ค้นหา'),
            ),
          ),
          SizedBox(
            height: 40,
            child: OutlinedButton(
              onPressed: _loading
                  ? null
                  : () {
                      _search.clear();
                      setState(() {
                        _activeValues.clear();
                        _requirementValues
                          ..clear()
                          ..add('REQUIRED');
                        _divisionValues.clear();
                        _departmentValues.clear();
                      });
                      _load(page: 1);
                    },
              style: _buttonStyle(outlined: true),
              child: const Text('ล้าง Filter'),
            ),
          ),
          _multiFilter('สถานะพนักงาน', _activeValues, {'1': 'ใช้งาน', '0': 'ไม่ใช้งาน'}),
          _multiFilter('การลงเวลา', _requirementValues, {'REQUIRED': 'ต้องลงเวลา', 'EXEMPT': 'ยกเว้นลงเวลา'}),
          _multiFilter('ฝ่าย', _divisionValues, {for (final e in _organizationFilters.divisions) '${e.id}': e.name}, width: 240),
          _multiFilter('แผนก', _departmentValues, {for (final e in _organizationFilters.departments) '${e.id}': e.name}, width: 240),
        ],
      ),
    );
  }

  Widget _listCard(bool compact) {
    final tokens = timeUiTokens;
    if (_loading) {
      return _card(const Center(child: CircularProgressIndicator()));
    }
    if (_data.items.isEmpty) {
      return _card(const Center(child: Text('ไม่พบข้อมูล')));
    }
    return _card(
      compact
          ? _mobileList()
          : LaooWorkspaceDataTable(
              tokens: tokens.workspace,
              headingRowColor: WidgetStatePropertyAll(
                tokens.primaryColor.withValues(alpha: 0.10),
              ),
              headingTextStyle: tokens.tableStyle.copyWith(
                color: tokens.primaryColor,
                fontWeight: FontWeight.w700,
              ),
              dataTextStyle: tokens.tableStyle,
              columns: const [
                LaooWorkspaceTableColumns.id,
                DataColumn(
                  label: Text('จัดการ'),
                  columnWidth: FixedColumnWidth(110),
                ),
                DataColumn(label: Text('แผนก')),
                DataColumn(label: Text('รหัสพนักงาน')),
                DataColumn(label: Text('ชื่อพนักงาน')),
                DataColumn(label: Text('ลงเวลา')),
                DataColumn(label: Text('รหัสที่เครื่อง')),
                DataColumn(label: Text('เลขที่บัตร')),
                DataColumn(label: Text('นิ้วมือ')),
                DataColumn(label: Text('ใบหน้า')),
                DataColumn(label: Text('รหัสผ่าน')),
              ],
              rows: _data.items
                  .asMap()
                  .entries
                  .map((entry) {
                    final employee = entry.value;
                    final number =
                        ((_page - 1) * _data.pageSize) + entry.key + 1;
                    return DataRow(
                      cells: [
                        DataCell(Text('$number')),
                        DataCell(
                          IconButton(
                            constraints: const BoxConstraints.tightFor(
                              width: 40,
                              height: 40,
                            ),
                            padding: EdgeInsets.zero,
                            tooltip: 'แก้ไข',
                            onPressed: _actions?.canEdit == true
                                ? () => _select(employee)
                                : null,
                            color: tokens.primaryColor,
                            icon: const Icon(Icons.edit_outlined),
                          ),
                        ),
                        DataCell(Text(employee.departmentName ?? '-')),
                        DataCell(Text(employee.employeeCode)),
                        DataCell(_employeeName(employee)),
                        DataCell(
                          employee.requiresAttendance
                              ? Icon(
                                  Icons.check,
                                  color: tokens.primaryColor,
                                  semanticLabel: 'ต้องลงเวลา',
                                )
                              : const SizedBox.shrink(),
                        ),
                        DataCell(Text(employee.deviceCode ?? '-')),
                        DataCell(Text(employee.cardNumber ?? '-')),
                        const DataCell(Text('-')),
                        const DataCell(Text('-')),
                        const DataCell(Text('-')),
                      ],
                    );
                  })
                  .toList(growable: false),
            ),
    );
  }

  Widget _mobileList() {
    final tokens = timeUiTokens;
    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: _data.items.length,
      separatorBuilder: (context, index) =>
          SizedBox(height: tokens.itemSpacing),
      itemBuilder: (context, index) {
        final employee = _data.items[index];
        return Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.radius),
          ),
          child: ListTile(
            title: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('${employee.employeeCode} - ', style: tokens.tableStyle),
              _employeeName(employee),
            ]),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${employee.departmentName ?? '-'} • รหัสที่เครื่อง: ${employee.deviceCode ?? '-'}',
                  style: tokens.tableStyle,
                ),
                Text('เลขที่บัตร: ${employee.cardNumber ?? '-'}', style: tokens.tableStyle),
                if (employee.requiresAttendance)
                  Icon(
                    Icons.check,
                    color: tokens.primaryColor,
                    semanticLabel: 'ต้องลงเวลา',
                  ),
              ],
            ),
            trailing: IconButton(
              tooltip: 'แก้ไข',
              onPressed: _actions?.canEdit == true
                  ? () => _select(employee)
                  : null,
              color: tokens.primaryColor,
              icon: const Icon(Icons.edit_outlined),
            ),
          ),
        );
      },
    );
  }

  Widget _editorCard(EmployeeTimeSettingRecord employee, VoidCallback close) {
    return _card(
      _EmployeeTimeSettingsEditor(
        key: ValueKey(
          '${employee.employeeId}-${employee.requirementRowVersion}-'
          '${employee.deviceCodeRowVersion}',
        ),
        employee: employee,
        onHistory: () => _showHistory(employee),
        onCancel: close,
        onSave: (request) async {
          if (await _save(employee, request) && mounted) close();
        },
      ),
    );
  }

  Future<void> _showHistory(EmployeeTimeSettingRecord employee) async {
    final history = _repository.history(employee.employeeId);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => TimeActionDialog(
        icon: Icons.history,
        title: 'ประวัติการแก้ไข',
        maxWidth: 760,
        content: FutureBuilder<List<Map<String, dynamic>>>(
          future: history,
          builder: (context, snapshot) {
            if (snapshot.hasError) return Text(timeErrorText(snapshot.error!));
            if (!snapshot.hasData)
              return const Center(child: CircularProgressIndicator());
            final items = snapshot.data!;
            if (items.isEmpty) return const Text('ไม่พบประวัติการแก้ไข');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(employee.fullName, style: timeUiTokens.sectionStyle),
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) Divider(color: timeUiTokens.borderColor),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      '${_historyDate(items[i]['occurredAt'])}  •  ${items[i]['actorName'] ?? '-'}  •  ${items[i]['reason'] ?? '-'}',
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('ปิด'),
          ),
        ],
      ),
    );
  }

  String _historyDate(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return '-';
    final thai = parsed.toUtc().add(const Duration(hours: 7));
    return '${_formatDate(thai)} ${thai.hour.toString().padLeft(2, '0')}:${thai.minute.toString().padLeft(2, '0')}';
  }

  Widget _pagination(int pages) {
    final tokens = timeUiTokens;
    return TimePaginationCard(
      tokens: tokens.workspace,
      page: _page,
      pageCount: pages,
      pageSize: _data.pageSize,
      total: _data.total,
      onPrevious: _page > 1 && !_loading ? () => _load(page: _page - 1) : null,
      onNext: _page < pages && !_loading ? () => _load(page: _page + 1) : null,
    );
  }

  Widget _card(Widget child) {
    final tokens = timeUiTokens;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radius),
      ),
      child: Padding(padding: tokens.cardPadding, child: child),
    );
  }

  InputDecoration _inputDecoration({
    required String label,
    String? hint,
    Widget? prefix,
    Widget? suffix,
  }) {
    final tokens = timeUiTokens;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(tokens.radius),
      borderSide: BorderSide(color: color),
    );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: prefix,
      suffixIcon: suffix,
      isDense: true,
      border: border(tokens.borderColor),
      enabledBorder: border(tokens.borderColor),
      focusedBorder: border(tokens.primaryColor),
      errorBorder: border(Colors.red),
      focusedErrorBorder: border(Colors.red),
    );
  }

  ButtonStyle _buttonStyle({bool outlined = false}) {
    final tokens = timeUiTokens;
    return OutlinedButton.styleFrom(
      textStyle: tokens.buttonStyle,
      minimumSize: const Size(0, 40),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      foregroundColor: outlined ? tokens.primaryColor : Colors.white,
      backgroundColor: outlined ? Colors.white : tokens.primaryColor,
      side: BorderSide(color: tokens.primaryColor),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radius),
      ),
    );
  }

  Widget _employeeName(EmployeeTimeSettingRecord employee) {
    final full = employee.fullName.trim();
    final nick = (employee.nickName ?? '').trim();
    final showFull = _employeeNameDisplay != 'NICK' || nick.isEmpty;
    final showNick = nick.isNotEmpty && (_employeeNameDisplay != 'FULL' || full.isEmpty);
    return Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (showFull && full.isNotEmpty) Text(full),
        if (showNick)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: timeUiTokens.primaryColor.withAlpha(25),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(nick),
          ),
        if (full.isEmpty && nick.isEmpty) const Text('-'),
      ],
    );
  }

  Widget _multiFilter(String label, Set<String> selected, Map<String, String> entries, {double width = 180}) {
    final summary = selected.isEmpty ? 'ทั้งหมด' :
        selected.map((value) => entries[value] ?? value).join(', ');
    return SizedBox(
      width: width,
      child: InkWell(
        onTap: () async {
          final draft = Set<String>.from(selected);
          var query = '';
          final result = await showDialog<Set<String>>(
            context: context,
            builder: (dialogContext) => StatefulBuilder(
              builder: (dialogContext, update) => TimeActionDialog(
                icon: Icons.search,
                title: 'ค้นหา$label',
                maxWidth: 450,
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      decoration: const InputDecoration(labelText: 'ค้นหา', prefixIcon: Icon(Icons.search)),
                      onChanged: (value) => update(() => query = value.trim().toLowerCase()),
                    ),
                    SizedBox(
                      height: 260,
                      child: ListView(
                        children: [
                          CheckboxListTile(
                            controlAffinity: ListTileControlAffinity.leading,
                            activeColor: timeUiTokens.primaryColor,
                            value: draft.isEmpty,
                            title: const Text('ล้างค่าและแสดงทั้งหมด'),
                            onChanged: (_) => update(draft.clear),
                          ),
                          for (final entry in entries.entries.where((entry) => entry.value.toLowerCase().contains(query)))
                            CheckboxListTile(
                              controlAffinity: ListTileControlAffinity.leading,
                              activeColor: timeUiTokens.primaryColor,
                              value: draft.contains(entry.key),
                              title: Text(entry.value),
                              onChanged: (checked) => update(() {
                                if (checked == true) {
                                  draft.add(entry.key);
                                } else {
                                  draft.remove(entry.key);
                                }
                              }),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                actions: [
                  OutlinedButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('ยกเลิก')),
                  FilledButton(onPressed: () => Navigator.pop(dialogContext, draft), child: const Text('ตกลง')),
                ],
              ),
            ),
          );
          if (result != null && mounted) {
            setState(() { selected..clear()..addAll(result); });
            await _load(page: 1);
          }
        },
        child: InputDecorator(
          decoration: _inputDecoration(label: label, suffix: const Icon(Icons.search)),
          child: Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }

}

class _EmployeeTimeSettingsEditor extends StatefulWidget {
  const _EmployeeTimeSettingsEditor({
    required this.employee,
    required this.onCancel,
    required this.onSave,
    required this.onHistory,
    super.key,
  });

  final EmployeeTimeSettingRecord employee;
  final VoidCallback onCancel;
  final ValueChanged<EmployeeTimeSettingsUpdate> onSave;
  final VoidCallback onHistory;

  @override
  State<_EmployeeTimeSettingsEditor> createState() =>
      _EmployeeTimeSettingsEditorState();
}

class _EmployeeTimeSettingsEditorState
    extends State<_EmployeeTimeSettingsEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _deviceCode;
  late final TextEditingController _cardNumber;
  late final TextEditingController _reason;
  late final TextEditingController _effectiveFromText;
  late bool _requiresAttendance;
  late DateTime _effectiveFrom;

  @override
  void initState() {
    super.initState();
    _requiresAttendance = widget.employee.requiresAttendance;
    _deviceCode = TextEditingController(text: widget.employee.deviceCode);
    _cardNumber = TextEditingController(text: widget.employee.cardNumber);
    _reason = TextEditingController();
    _effectiveFrom = DateUtils.dateOnly(timeUiTokens.businessDate);
    _effectiveFromText = TextEditingController(
      text: _formatDate(_effectiveFrom),
    );
  }

  @override
  void dispose() {
    _deviceCode.dispose();
    _cardNumber.dispose();
    _reason.dispose();
    _effectiveFromText.dispose();
    super.dispose();
  }

  Future<void> _pickEffectiveFrom() async {
    final businessDate = DateUtils.dateOnly(timeUiTokens.businessDate);
    final picked = await showDatePicker(
      context: context,
      initialDate: _effectiveFrom,
      firstDate: businessDate,
      lastDate: DateTime(businessDate.year + 5, 12, 31),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          datePickerTheme: Theme.of(context).datePickerTheme.copyWith(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
          ),
        ),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _effectiveFrom = DateUtils.dateOnly(picked);
      _effectiveFromText.text = _formatDate(_effectiveFrom);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = timeUiTokens;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.edit_outlined, color: tokens.primaryColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text('แก้ไขการลงเวลาทำงาน', style: tokens.sectionStyle),
              ),
              IconButton(
                tooltip: 'ปิดแผงแก้ไข',
                onPressed: widget.onCancel,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Divider(color: tokens.borderColor),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: tokens.cardSpacing),
                  Text(
                    '${widget.employee.employeeCode} - ${widget.employee.fullName}',
                    style: tokens.inputStyle.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: tokens.itemSpacing / 2),
                  Text(
                    'ฝ่าย: ${widget.employee.divisionName ?? '-'}  '
                    'แผนก: ${widget.employee.departmentName ?? '-'}',
                    style: tokens.tableStyle.copyWith(
                      color: tokens.primaryColor,
                    ),
                  ),
                  SizedBox(height: tokens.cardSpacing),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Switch.adaptive(
                        value: _requiresAttendance,
                        activeColor: tokens.primaryColor,
                        onChanged: (value) =>
                            setState(() => _requiresAttendance = value),
                      ),
                      SizedBox(width: tokens.itemSpacing),
                      Text('ต้องลงเวลาทำงาน', style: tokens.inputStyle),
                    ],
                  ),
                  SizedBox(height: tokens.cardSpacing),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: TextFormField(
                    controller: _deviceCode,
                    style: tokens.inputStyle,
                    maxLength: 100,
                    buildCounter:
                        (
                          context, {
                          required int currentLength,
                          int? maxLength,
                          required bool isFocused,
                        }) => null,
                    decoration: _decoration(
                      label: 'รหัสที่เครื่อง',
                      hint: 'รหัสในเครื่อง',
                    ),
                  )),
                  SizedBox(width: tokens.itemSpacing),
                  Expanded(child: TextFormField(
                    controller: _cardNumber,
                    style: tokens.inputStyle,
                    maxLength: 100,
                    buildCounter: (context, {required currentLength, maxLength, required isFocused}) => null,
                    decoration: _decoration(label: 'เลขที่บัตร'),
                  )),
                  ]),
                  SizedBox(height: tokens.cardSpacing + 8),
                  TextFormField(
                    controller: _effectiveFromText,
                    readOnly: true,
                    style: tokens.inputStyle,
                    decoration: _decoration(
                      label: 'วันที่เริ่มใช้',
                      suffixIcon: const Icon(Icons.calendar_month_outlined),
                    ),
                    onTap: _pickEffectiveFrom,
                  ),
                  SizedBox(height: tokens.cardSpacing),
                  TextFormField(
                    controller: _reason,
                    style: tokens.inputStyle,
                    maxLength: 1000,
                    buildCounter:
                        (
                          context, {
                          required int currentLength,
                          int? maxLength,
                          required bool isFocused,
                        }) => null,
                    maxLines: 1,
                    decoration: _decoration(label: 'เหตุผลในการแก้ไข'),
                  ),
                  SizedBox(height: tokens.itemSpacing),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: widget.onHistory,
                      icon: const Icon(Icons.history),
                      label: const Text('ดูประวัติการแก้ไข'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: widget.onCancel,
                  style: _editorButtonStyle(outlined: true),
                  child: const Text('ยกเลิก'),
                ),
                SizedBox(width: tokens.itemSpacing),
                FilledButton.icon(
                  onPressed: _save,
                  style: _editorButtonStyle(),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('บันทึก'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _decoration({
    required String label,
    String? hint,
    Widget? suffixIcon,
  }) {
    final tokens = timeUiTokens;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(tokens.radius),
      borderSide: BorderSide(color: color),
    );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      suffixIcon: suffixIcon,
      isDense: true,
      border: border(tokens.borderColor),
      enabledBorder: border(tokens.borderColor),
      focusedBorder: border(tokens.primaryColor),
      errorBorder: border(Colors.red),
      focusedErrorBorder: border(Colors.red),
    );
  }

  ButtonStyle _editorButtonStyle({bool outlined = false}) {
    final tokens = timeUiTokens;
    final style = outlined
        ? OutlinedButton.styleFrom(
            foregroundColor: tokens.primaryColor,
            backgroundColor: Colors.white,
            side: BorderSide(color: tokens.primaryColor),
          )
        : FilledButton.styleFrom(
            foregroundColor: Colors.white,
            backgroundColor: tokens.primaryColor,
          );
    return style.copyWith(
      textStyle: WidgetStatePropertyAll(tokens.buttonStyle),
      minimumSize: WidgetStatePropertyAll(Size(0, tokens.buttonHeight)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radius),
        ),
      ),
    );
  }

  void _save() {
    if (_formKey.currentState?.validate() != true) return;
    _formKey.currentState?.save();
    widget.onSave(
      EmployeeTimeSettingsUpdate(
        requiresAttendance: _requiresAttendance,
        deviceCode: _deviceCode.text,
        cardNumber: _cardNumber.text,
        cardRowVersion: widget.employee.cardRowVersion,
        effectiveFrom: _effectiveFrom,
        reason: _reason.text,
        requirementRowVersion: widget.employee.requirementRowVersion,
        deviceCodeRowVersion: widget.employee.deviceCodeRowVersion,
      ),
    );
  }
}

String _formatDate(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/'
    '${value.month.toString().padLeft(2, '0')}/${value.year}';
