import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';

import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';
import 'time_system_settings_models.dart';
import 'time_system_settings_repository.dart';

List<DropdownMenuItem<T>> _uniqueDropdownItems<T>(
  Iterable<DropdownMenuItem<T>> items,
) {
  final seen = <T?>{};
  return items.where((item) => seen.add(item.value)).toList(growable: false);
}

class TimeSystemSettingsPage extends StatefulWidget {
  const TimeSystemSettingsPage({super.key});

  @override
  State<TimeSystemSettingsPage> createState() => _TimeSystemSettingsPageState();
}

class _TimeSystemSettingsPageState extends State<TimeSystemSettingsPage> {
  static const _approvalProcesses = <String, String>{
    'LEAVE': 'การลา',
    'TIME': 'การปรับเวลา',
    'OT': 'ล่วงเวลา (OT)',
    'ENTITLEMENT': 'สิทธิ์การลา',
    'PERIOD': 'งวดเวลา',
  };
  static const _requestProcesses = <String, String>{
    'LEAVE_REQUEST': 'คำขอลา',
    'LEAVE_CANCELLATION': 'ยกเลิกการลา',
    'TIME_CORRECTION': 'ขอปรับเวลา',
    'RECONFIRMATION': 'ยืนยันเวลาใหม่',
  };
  static const _profiles = <String, String>{
    'OWNER_OPERATED': 'เจ้าของดำเนินการเอง',
    'SEGREGATED_WORKFLOW': 'แยกผู้ทำและผู้อนุมัติ',
  };
  static const _processProfiles = <String, String>{
    'DEFAULT': 'ใช้ค่าหลักของบริษัท',
    ..._profiles,
  };
  static const _requestPolicies = <String, String>{
    'SELF_SERVICE_AND_PROXY': 'พนักงานทำเองและผู้ดูแลทำแทนได้',
    'PROXY_ONLY': 'ผู้ดูแลทำแทนเท่านั้น',
    'SELF_SERVICE_ONLY': 'พนักงานต้องทำเอง',
  };

  final _reason = TextEditingController();
  late final JsonApiClient _api;
  late final TimeSystemSettingsRepository _repository;
  TimeSystemActions? _actions;
  TimeSystemSettings? _source;
  late DateTime _effectiveFrom;
  String _defaultProfile = 'OWNER_OPERATED';
  Map<String, String> _selectedProfiles = {};
  static const _ruleLabels = {
    'LEAVE_HR': 'HR-ทำแทนได้',
    'LEAVE_ADMIN': 'Admin-ทำแทนได้',
    'TIME_HR': 'HR-ทำแทนได้',
    'TIME_REVIEW': 'HR-ปรับอัตโนมัติจากหน้าตรวจสอบ',
    'TIME_ADMIN': 'Admin-ทำแทนได้',
  };
  Map<String, int> _rules = {};
  Map<String, String> _selectedPolicies = {};
  List<Map<String, dynamic>> _periodSchemes = const [];
  int? _defaultPeriodSchemeId;
  int? _defaultHolidayCalendarId;
  bool _loading = true;
  bool _saving = false;
  bool _favoriteSaving = false;
  int _selectedTab = 0;
  bool _isFavorite = false;
  String? _message;
  String? _loadError;
  bool _messageError = false;

  bool get _canEdit => _actions?.canEdit == true;

  @override
  void initState() {
    super.initState();
    _effectiveFrom = _today();
    _api = createTimeApiClient();
    _repository = TimeSystemSettingsRepository(_api);
    _initialize();
  }

  @override
  void dispose() {
    _reason.dispose();
    disposeTimeApiClient(_api);
    super.dispose();
  }

  Future<void> _initialize() async {
    try {
      final actions = await _repository.actions();
      if (!actions.canView) throw StateError('ไม่มีสิทธิ์ดูข้อมูลหน้าจอนี้');
      if (!mounted) return;
      setState(() => _actions = actions);
      await _loadFavorite();
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = timeErrorText(error);
        _loading = false;
      });
    }
  }

  Future<void> _loadFavorite() async {
    try {
      final data = await _api.get('/api/user-favorites') as List<dynamic>;
      final isFavorite = data.any((item) {
        final map = item as Map<String, dynamic>;
        return map['menuCode']?.toString() == TimeMenuCodes.systemSettings;
      });
      if (mounted) setState(() => _isFavorite = isFavorite);
    } catch (_) {
      // Shortcut state must not prevent the page from loading.
    }
  }

  Future<void> _toggleFavorite() async {
    if (_favoriteSaving) return;
    setState(() => _favoriteSaving = true);
    try {
      if (_isFavorite) {
        await _api.delete(
          '/api/user-favorites/${TimeMenuCodes.systemSettings}',
        );
      } else {
        await _api.post(
          '/api/user-favorites',
          body: {'menuCode': TimeMenuCodes.systemSettings, 'sortOrder': 0},
        );
      }
      if (mounted) setState(() => _isFavorite = !_isFavorite);
    } catch (error) {
      if (mounted) _show(timeErrorText(error), error: true);
    } finally {
      if (mounted) setState(() => _favoriteSaving = false);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _source = null;
    });
    try {
      final data = await _repository.get(effectiveDate: _effectiveFrom);
      final schemeResponse = Map<String, dynamic>.from(
        await _api.get('/api/time/attendance-periods/schemes') as Map,
      );
      if (!mounted) return;
      setState(() {
        _source = data;
        _rules =
            data.proxyRules.isEmpty &&
                _actions?.canManageApprovalProfile == true
            ? {for (final key in _ruleLabels.keys) key: 0}
            : Map.of(data.proxyRules);
        _defaultProfile = data.defaultProfileCode;
        _selectedProfiles = {
          for (final key in _approvalProcesses.keys)
            key: data.processProfiles[key] ?? 'DEFAULT',
        };
        _selectedPolicies = {
          for (final key in _requestProcesses.keys)
            key: data.requestPolicies[key] ?? 'SELF_SERVICE_AND_PROXY',
        };
        _periodSchemes = (schemeResponse['items'] as List? ?? const [])
            .map((item) => Map<String, dynamic>.from(item as Map))
            .where((item) => item['isActive'] == true)
            .toList(growable: false);
        _defaultPeriodSchemeId = data.defaultAttendancePeriodSchemeId;
        _defaultHolidayCalendarId = data.defaultHolidayCalendarId;
        _reason.clear();
      });
    } catch (error) {
      if (mounted) setState(() => _loadError = timeErrorText(error));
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

  Future<void> _pickDate() async {
    final value = await showDatePicker(
      context: context,
      initialDate: _effectiveFrom,
      firstDate: _today(),
      lastDate: DateTime(_today().year + 5, 12, 31),
      builder: (context, child) {
        final theme = Theme.of(context);
        final primary = timeUiTokens.primaryColor;
        final colorScheme = theme.colorScheme.copyWith(
          primary: primary,
          surface: Colors.white,
        );
        return Theme(
          data: theme.copyWith(
            colorScheme: colorScheme,
            datePickerTheme: DatePickerThemeData(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
              headerBackgroundColor: Colors.white,
              headerForegroundColor: colorScheme.onSurface,
              todayForegroundColor: WidgetStatePropertyAll(primary),
              todayBorder: BorderSide(color: primary),
            ),
          ),
          child: child!,
        );
      },
    );
    if (value == null || value == _effectiveFrom) return;
    setState(() => _effectiveFrom = value);
    await _load();
  }

  Future<void> _save() async {
    final source = _source;
    if (!_canEdit || source == null || _saving) return;
    if (_reason.text.trim().isEmpty) {
      _show('กรุณาระบุเหตุผลในการแก้ไข', error: true);
      return;
    }
    final selfServiceOnly = _selectedPolicies.values.contains(
      'SELF_SERVICE_ONLY',
    );
    if (selfServiceOnly && !source.selfServiceReady) {
      _show(
        'ยังเปิดพนักงานทำเองเท่านั้นไม่ได้ เพราะมีพนักงานไม่มี Login '
        '${source.employeeWithoutLoginCount} คน',
        error: true,
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await _repository.update(
        TimeSystemSettingsUpdate(
          effectiveFrom: _effectiveFrom,
          defaultProfileCode: _defaultProfile,
          processProfiles: _selectedProfiles,
          requestPolicies: _selectedPolicies,
          proxyRules: _rules,
          defaultAttendancePeriodSchemeId: _defaultPeriodSchemeId,
          defaultHolidayCalendarId: _defaultHolidayCalendarId,
          reason: _reason.text,
          stateToken: source.stateToken,
        ),
      );
      await _load();
      if (mounted && _loadError == null) {
        _show('บันทึกการตั้งค่าสำเร็จ', error: false);
      }
    } catch (error) {
      if (mounted) _show(timeErrorText(error), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _showHistory() async {
    final history = _repository.history();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => TimeActionDialog(
        icon: Icons.history,
        title: 'ประวัติการแก้ไข',
        maxWidth: 760,
        content: FutureBuilder<List<Map<String, dynamic>>>(
          future: history,
          builder: (context, snapshot) {
            if (!snapshot.hasData && !snapshot.hasError) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Text(
                'โหลดประวัติไม่สำเร็จ: ${timeErrorText(snapshot.error!)}',
              );
            }
            final items = snapshot.data!;
            if (items.isEmpty) return const Text('ยังไม่มีประวัติการแก้ไข');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const Divider(),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      '${_historyDate(items[i]['occurredAt'])}  •  ${items[i]['actorName'] ?? '-'}  •  เหตุผล: ${items[i]['reason'] ?? '-'}',
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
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
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(thai.day)}/${two(thai.month)}/${thai.year} ${two(thai.hour)}:${two(thai.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final caption = _actions?.caption ?? 'กำหนดค่าระบบเวลา';
    return buildTimeWorkspaceShell(
      pageTitle: caption,
      activeMenu: TimeMenuCodes.systemSettings,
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
    if (_loading) return const Center(child: CircularProgressIndicator());
    final source = _source;
    if (source == null) {
      final error = _loadError;
      if (error == null) return const Center(child: Text('ไม่พบข้อมูล'));
      const separator = '\nรายละเอียดเพิ่มเติม:';
      final detailIndex = error.indexOf(separator);
      final rawMessage = detailIndex < 0
          ? error
          : error.substring(0, detailIndex);
      final message =
          rawMessage.contains('\n') || rawMessage.contains('Exception:')
          ? 'ไม่สามารถโหลดการตั้งค่าระบบเวลาได้'
          : rawMessage;
      final description = detailIndex < 0
          ? 'ตรวจสอบการเชื่อมต่อและสิทธิ์ของผู้ใช้ แล้วลองใหม่อีกครั้ง'
          : error.substring(detailIndex + separator.length).trim();
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(message, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text('รายละเอียดเพิ่มเติม: $description'),
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: _actions == null ? _initialize : _load,
                    icon: const Icon(Icons.refresh),
                    label: const Text('ลองใหม่'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final tokens = timeUiTokens;
    final colorScheme = Theme.of(context).colorScheme;
    final responsibilitySettings = _selectedTab == 1
        ? buildTimeResponsibilitySettings(context)
        : null;
    return ListView(
      padding: tokens.contentMargin,
      children: [
        Card(
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(Icons.settings_outlined, color: tokens.primaryColor),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(caption, style: tokens.captionStyle),
                      ),
                      IconButton(
                        tooltip: _isFavorite
                            ? 'นำออกจากเมนูลัดของฉัน'
                            : 'เพิ่มหน้านี้เป็นเมนูลัดของฉัน',
                        onPressed: _favoriteSaving ? null : _toggleFavorite,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 40,
                        ),
                        icon: Icon(
                          _isFavorite
                              ? Icons.star_rounded
                              : Icons.star_border_rounded,
                          color: tokens.primaryColor,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_selectedTab == 0)
                  FilledButton.icon(
                    onPressed: _canEdit && !_saving ? _save : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 60),
                      maximumSize: const Size(double.infinity, 60),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      backgroundColor: colorScheme.primary,
                      foregroundColor: colorScheme.onPrimary,
                      textStyle: tokens.buttonStyle,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    icon: _saving
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: const Text('บันทึก'),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Card(
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (index, title) in [
                  'กำหนดค่าระบบ',
                  'กำหนดความรับผิดชอบ',
                  'การเข้าถึงข้อมูล',
                  'กำหนดการอนุมัติ',
                ].indexed)
                  InkWell(
                    onTap: () => setState(() => _selectedTab = index),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 18,
                      ),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: _selectedTab == index
                                ? tokens.primaryColor
                                : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                      child: Text(
                        title,
                        style: TextStyle(
                          color: _selectedTab == index
                              ? tokens.primaryColor
                              : null,
                          fontWeight: _selectedTab == index
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        if (responsibilitySettings != null)
          responsibilitySettings
        else if (_selectedTab != 0)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                _selectedTab == 1
                    ? 'ยังไม่พร้อมใช้งาน กรุณารอการเชื่อมต่อการกำหนดความรับผิดชอบของระบบเวลา'
                    : 'ยังไม่พร้อมใช้งาน กรุณารอการเชื่อมต่อหน้าตั้งค่าส่วนกลางสำหรับระบบบริหารเวลา',
              ),
            ),
          ),
        if (_selectedTab == 0) ...[
          if (source.employeeWithoutLoginCount > 0) ...[
            _employeeLoginWarning(source.employeeWithoutLoginCount),
            const SizedBox(height: 6),
          ],
          _section(
            title: 'รูปแบบการอนุมัติ',
            children: [
              for (final entry in _approvalProcesses.entries.where(
                (e) => e.key != 'LEAVE' && e.key != 'TIME' && e.key != 'PERIOD',
              ))
                _dropdown(
                  label: entry.value,
                  value: _selectedProfiles[entry.key] ?? 'DEFAULT',
                  options: _processProfiles,
                  onChanged: (value) =>
                      setState(() => _selectedProfiles[entry.key] = value),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (final process in ['LEAVE', 'TIME']) ...[
            _section(
              title: _approvalProcesses[process]!,
              fullWidth: true,
              compact: true,
              children: [
                for (final entry in _ruleLabels.entries.where(
                  (e) => e.key.startsWith('${process}_'),
                ))
                  _proxyRule(entry.key, entry.value),
                if (process == 'TIME')
                  const Text('ระบบเก็บประวัติดำเนินการไว้เสมอ'),
              ],
            ),
            const SizedBox(height: 6),
          ],
          _section(
            title: 'งวดปิดผลเริ่มต้น',
            description:
                'ใช้สร้างการผูกงวดจริงเมื่อเปิดให้พนักงานต้องลงเวลา ค่านี้ไม่ย้ายพนักงานเดิมย้อนหลัง',
            children: [
              DropdownButtonFormField<int?>(
                initialValue: _defaultPeriodSchemeId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'รูปแบบงวดปิดผลเริ่มต้น',
                ),
                items: _uniqueDropdownItems<int?>([
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('ยังไม่กำหนด'),
                  ),
                  for (final scheme in _periodSchemes)
                    DropdownMenuItem<int?>(
                      value: (scheme['attendancePeriodSchemeId'] as num?)
                          ?.toInt(),
                      child: Text(
                        '${scheme['schemeCode']} — ${scheme['schemeName']}',
                      ),
                    ),
                ]),
                onChanged: _canEdit
                    ? (value) => setState(() => _defaultPeriodSchemeId = value)
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 6),
          _section(
            title: 'ผู้เริ่มคำขอ',
            description:
                'กำหนดว่าพนักงานทำเอง ผู้ดูแลทำแทน หรือรองรับทั้งสองแบบ',
            children: [
              for (final entry in _requestProcesses.entries)
                _dropdown(
                  label: entry.value,
                  value:
                      _selectedPolicies[entry.key] ?? 'SELF_SERVICE_AND_PROXY',
                  options: _requestPolicies,
                  onChanged: (value) =>
                      setState(() => _selectedPolicies[entry.key] = value),
                ),
            ],
          ),
          const SizedBox(height: 6),
          _section(
            title: 'การเริ่มใช้งานและ Audit',
            description:
                'ทุกการแก้ไขต้องระบุวันที่เริ่มใช้และเหตุผลเพื่อเก็บ Log',
            fullWidth: true,
            children: [
              InkWell(
                onTap: _canEdit ? _pickDate : null,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'วันที่เริ่มใช้ *',
                    suffixIcon: Icon(Icons.calendar_month_outlined),
                  ),
                  child: Text(_formatDate(_effectiveFrom)),
                ),
              ),
              TextField(
                controller: _reason,
                enabled: _canEdit,
                maxLength: 1000,
                buildCounter:
                    (
                      context, {
                      required int currentLength,
                      int? maxLength,
                      required bool isFocused,
                    }) => null,
                maxLines: 1,
                decoration: const InputDecoration(
                  labelText: 'เหตุผลในการแก้ไข *',
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _showHistory,
                  icon: const Icon(Icons.history),
                  label: const Text('ดูประวัติการแก้ไข'),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _proxyRule(String code, String label) {
    final mode = _rules[code] ?? 0;
    final editable =
        _canEdit && !_saving;
    void change(int value) => setState(() {
      for (final key in _ruleLabels.keys) {
        _rules.putIfAbsent(key, () => 0);
      }
      _rules[code] = value;
    });
    Widget choice(String text, bool checked, ValueChanged<bool?>? onChange) =>
        SizedBox(
          width: 300,
          child: CheckboxListTile(
            title: Text(text),
            value: checked,
            onChanged: onChange,
            activeColor: timeUiTokens.primaryColor,
            contentPadding: EdgeInsets.zero,
            dense: true,
            visualDensity: VisualDensity.compact,
            controlAffinity: ListTileControlAffinity.leading,
          ),
        );
    return Wrap(
      children: [
        choice(
          label,
          mode > 0,
          editable ? (on) => change(on == true ? 1 : 0) : null,
        ),
        choice(
          'ไม่ต้องส่งอนุมัติ',
          mode == 2,
          editable && mode > 0 ? (on) => change(on == true ? 2 : 1) : null,
        ),
      ],
    );
  }

  Widget _section({
    required String title,
    String? description,
    required List<Widget> children,
    bool fullWidth = false,
    bool compact = false,
  }) => Card(
    margin: EdgeInsets.zero,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          if (description != null) ...[
            const SizedBox(height: 4),
            Text(description),
          ],
          SizedBox(height: compact ? 4 : 18),
          LayoutBuilder(
            builder: (context, constraints) => Wrap(
              spacing: 12,
              runSpacing: compact ? 0 : 24,
              children: children
                  .map(
                    (child) => SizedBox(
                      width: fullWidth || constraints.maxWidth < 650
                          ? constraints.maxWidth
                          : 340,
                      child: child,
                    ),
                  )
                  .toList(growable: false),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _employeeLoginWarning(int count) => Card(
    margin: EdgeInsets.zero,
    color: const Color(0xFFFFF8E1),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(4),
      side: BorderSide(color: Colors.amber.shade700),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: Colors.amber.shade800),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'ยังมีพนักงานไม่มี Active Login $count คน',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _dropdown({
    required String label,
    required String value,
    required Map<String, String> options,
    required ValueChanged<String> onChanged,
  }) => DropdownButtonFormField<String>(
    initialValue: options.containsKey(value) ? value : null,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: _uniqueDropdownItems(
      options.entries.map(
        (entry) => DropdownMenuItem<String>(
          value: entry.key,
          child: Text(entry.value, overflow: TextOverflow.ellipsis),
        ),
      ),
    ),
    onChanged: _canEdit
        ? (value) {
            if (value != null) onChanged(value);
          }
        : null,
  );
}

DateTime _today() {
  final now = timeUiTokens.businessDate;
  return DateTime(now.year, now.month, now.day);
}

String _formatDate(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/'
    '${value.month.toString().padLeft(2, '0')}/${value.year}';
