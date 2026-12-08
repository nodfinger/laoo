import 'package:file_picker/file_picker.dart';
import '../payroll_exports/choose_payroll_profile.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../rotation_patterns/annual_calendar.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';

import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';
import 'attendance_results_repository.dart';

class AttendanceResultsPage extends StatefulWidget {
  const AttendanceResultsPage({super.key});

  @override
  State<AttendanceResultsPage> createState() => _AttendanceResultsPageState();
}

class _AttendanceResultsPageState extends State<AttendanceResultsPage> {
  static const _pageSize = 30;
  final _employee = TextEditingController();
  late final JsonApiClient _api;
  late final AttendanceResultsRepository _repository;
  late DateTime _fromDate;
  late DateTime _toDate;
  List<Map<String, dynamic>> _rotationPatterns = [];
  List<Map<String, dynamic>> _weeklyPeriods = [];
  List<DateTimeRange> _rotationPeriods = [];
  List<int> _rotationPeriodPatternIds = [];
  final Set<int> _rotationPatternIds = {};
  final Set<String> _selectedPeriodKeys = {};
  bool _loadingRotations = false;
  bool _canShowPhotos = false;
  bool _showPhotos = false;
  final _photos = <int, Future<Uint8List?>>{};
  String? _statusCode;
  final Set<String> _sessionIssues = {};
  Map<String, dynamic>? _actions;
  List<Map<String, dynamic>> _items = const [];
  final Set<int> _employeeIds = {},
      _divisionIds = {},
      _departmentIds = {},
      _groupIds = {};
  List<Map<String, dynamic>> _employees = [],
      _divisions = [],
      _departments = [],
      _groups = [];
  int _total = 0;
  int _page = 1;
  bool _loading = true;
  bool _canExport = false, _exporting = false;
  Map<String, String> _loadedQuery = {};
  Future<void> _exportPayroll() async {
    final query = {..._loadedQuery};
    setState(() => _exporting = true);
    try {
      final result =
          await _api.get('${AttendanceResultsRepository.path}/payroll-profiles')
              as Map;
      if (!mounted) return;
      final id = await choosePayrollProfile(context, result['items'] as List);
      if (id == null || !mounted) return;
      final file = await _repository.fetch({
        ...query,
        'payrollProfileId': '$id',
      });
      await FilePicker.platform.saveFile(
        fileName: 'Payroll-${query['fromWorkDate']}.${file['extension']}',
        bytes: base64Decode(file['bytes']),
      );
    } catch (e) {
      if (mounted) setState(() => _loadError = timeErrorText(e));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String? _loadError;
  String? _filterNotice;

  @override
  void initState() {
    super.initState();
    _api = createTimeApiClient();
    _repository = AttendanceResultsRepository(_api);
    final today = DateUtils.dateOnly(timeUiTokens.businessDate);
    _fromDate = today;
    _toDate = today;
    _initialize();
  }

  @override
  void dispose() {
    _employee.dispose();
    disposeTimeApiClient(_api);
    super.dispose();
  }

  Future<void> _initialize() async {
    try {
      final actions = await _repository.actions();
      _canExport = actions['export'] == true;
      if (actions['view'] != true) {
        throw StateError('ไม่มีสิทธิ์ดูข้อมูลหน้าจอนี้');
      }
      try {
        final points =
            await _api.get(
                  '/api/company/sub-permissions/current',
                  query: {'menuCode': '10001'},
                )
                as List;
        _canShowPhotos =
            points.contains('*') || points.contains('SHOW_EMPLOYEE_IMAGE');
      } catch (_) {
        _canShowPhotos = false;
      }
      if (mounted) setState(() => _actions = actions);
      await _load();
      await _loadRotationOptions();
    } catch (error) {
      if (mounted) {
        setState(() {
          _loadError = timeErrorText(error);
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadRotationOptions() async {
    if (!mounted) return;
    setState(() => _loadingRotations = true);
    try {
      final value =
          await _api.get(
                '/api/time/attendance/events/rotation-period-options',
                query: {'screen': 'results'},
              )
              as Map;
      if (!mounted) return;
      setState(() {
        _rotationPatterns = (value['patterns'] as List? ?? [])
            .map((x) => Map<String, dynamic>.from(x as Map))
            .toList();
        _weeklyPeriods = (value['periods'] as List? ?? [])
            .map((x) => Map<String, dynamic>.from(x as Map))
            .toList();
      });
    } catch (error) {
      if (mounted)
        setState(
          () => _loadError =
              'โหลดรูปแบบรอบการลงเวลาไม่สำเร็จ: ${timeErrorText(error)}',
        );
    } finally {
      if (mounted) setState(() => _loadingRotations = false);
    }
  }

  void _selectRotations() {
    setState(() {
      _selectedPeriodKeys.clear();
      _rotationPeriods = [];
      _rotationPeriodPatternIds = [];
      for (final pattern in _rotationPatterns.where(
        (item) => _rotationPatternIds.contains(item['id']),
      )) {
        final id = (pattern['id'] as num).toInt();
        final firstPeriodIndex = _rotationPeriods.length;
        if (pattern['rule'] == 'WEEKLY') {
          for (final period in _weeklyPeriods.where(
            (item) => item['patternId'] == id,
          )) {
            final start = DateTime.tryParse(period['start']?.toString() ?? '');
            final end = DateTime.tryParse(period['end']?.toString() ?? '');
            if (start != null && end != null && !end.isBefore(start))
              _rotationPeriods.add(
                DateTimeRange(start: calendarDay(start), end: calendarDay(end)),
              );
          }
        } else {
          final first = DateTime.tryParse(
            pattern['firstDate']?.toString() ?? '',
          );
          final anchor = DateTime.tryParse(pattern['anchor']?.toString() ?? '');
          final days = (pattern['cycleDays'] as num?)?.toInt();
          final rule = pattern['rule'];
          final boundaries = (pattern['boundaries']?.toString() ?? '')
              .split(',')
              .map((s) => int.tryParse(s.trim()))
              .whereType<int>()
              .toList();
          final interval = (pattern['interval'] as num?)?.toInt();
          if (first != null &&
              anchor != null &&
              days != null &&
              days > 0 &&
              (rule == 'INTERVAL' && interval != null && interval > 0 ||
                  rule == 'MONTHLY' && boundaries.isNotEmpty)) {
            try {
              final start = calendarDay(first);
              final end = start.add(Duration(days: days - 1));
              final spans = rotationSpans(
                year: start.year,
                anchor: calendarDay(anchor),
                rule: rule == 'INTERVAL'
                    ? CalendarRule.interval
                    : CalendarRule.monthly,
                interval: interval ?? 7,
                monthlyStarts: rule == 'MONTHLY' ? boundaries : [1],
              );
              for (final span in spans.where(
                (span) => !span.end.isBefore(start) && !span.start.isAfter(end),
              )) {
                _rotationPeriods.add(
                  DateTimeRange(
                    start: span.start.isBefore(start) ? start : span.start,
                    end: span.end.isAfter(end) ? end : span.end,
                  ),
                );
              }
            } catch (_) {}
          }
        }
        _rotationPeriodPatternIds.addAll(
          List.filled(_rotationPeriods.length - firstPeriodIndex, id),
        );
      }
      final available = {
        for (var i = 0; i < _rotationPeriods.length; i++)
          if (!_rotationPeriods[i].start.isAfter(
            calendarDay(timeUiTokens.businessDate),
          ))
            _periodKey(i),
      };
      _selectedPeriodKeys.retainAll(available);
      if (_selectedPeriodKeys.isEmpty) {
        final today = calendarDay(timeUiTokens.businessDate);
        final current = _rotationPeriods.indexWhere(
          (period) =>
              !period.start.isAfter(today) && !period.end.isBefore(today),
        );
        if (current >= 0) _selectedPeriodKeys.add(_periodKey(current));
      }
      _updateSelectedDates();
      if (_rotationPatternIds.isNotEmpty && _selectedPeriodKeys.isEmpty) {
        _items = [];
        _total = 0;
        _filterNotice = _rotationPeriods.isEmpty
            ? 'ไม่พบช่วงวันที่ของรูปแบบที่เลือก'
            : 'ไม่พบช่วงปัจจุบัน กรุณาเลือกช่วงวันที่ย้อนหลัง';
      }
    });
  }

  String _periodKey(int index) =>
      '${_rotationPeriodPatternIds[index]}|${_rotationPeriods[index].start.toIso8601String().substring(0, 10)}|${_rotationPeriods[index].end.toIso8601String().substring(0, 10)}';

  void _updateSelectedDates() {
    final selected = [
      for (var i = 0; i < _rotationPeriods.length; i++)
        if (_selectedPeriodKeys.contains(_periodKey(i))) _rotationPeriods[i],
    ];
    if (selected.isEmpty) return;
    _fromDate = selected
        .map((period) => period.start)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    _toDate = selected
        .map((period) => period.end)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    _fromDate = DateTime(_fromDate.year, _fromDate.month, _fromDate.day);
    _toDate = DateTime(_toDate.year, _toDate.month, _toDate.day);
  }

  Future<void> _choosePeriods() async {
    final draft = Set<String>.from(_selectedPeriodKeys);
    var search = '';
    final today = calendarDay(timeUiTokens.businessDate);
    var selectedYear = today.year;
    final years = {
      today.year,
      for (final period in _rotationPeriods)
        if (period.start.year <= today.year) period.start.year,
    }.toList()..sort((a, b) => b.compareTo(a));
    List<int> visiblePeriods(Map<String, dynamic> pattern) {
      final indexes = [
        for (var i = 0; i < _rotationPeriods.length; i++)
          if (_rotationPeriodPatternIds[i] == pattern['id'] &&
              _rotationPeriods[i].start.year == selectedYear &&
              !_rotationPeriods[i].start.isAfter(today) &&
              '${pattern['name']} ${_dateText(_rotationPeriods[i].start)} ${_dateText(_rotationPeriods[i].end)}'
                  .toLowerCase()
                  .contains(search))
            i,
      ];
      indexes.sort(
        (a, b) =>
            _rotationPeriods[b].start.compareTo(_rotationPeriods[a].start),
      );
      return indexes;
    }

    final chosen = await showDialog<Set<String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, update) => TimeActionDialog(
          icon: Icons.search,
          title: 'ค้นหาช่วงวันที่รอบลงเวลา',
          maxWidth: 680,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: timeUiTokens.popupFieldSpacing),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'ค้นหาชื่อรูปแบบหรือช่วงวันที่',
                      ),
                      onChanged: (value) =>
                          update(() => search = value.trim().toLowerCase()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 120,
                    child: DropdownButtonFormField<int>(
                      value: selectedYear,
                      decoration: const InputDecoration(labelText: 'ปี'),
                      dropdownColor: Colors.white,
                      items: [
                        for (final year in years)
                          DropdownMenuItem(value: year, child: Text('$year')),
                      ],
                      onChanged: (value) {
                        if (value != null) update(() => selectedYear = value);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text('เลือกแล้ว ${draft.length} ช่วงวันที่'),
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: timeUiTokens.borderColor),
                  borderRadius: BorderRadius.circular(4),
                ),
                height: 320,
                child: ListView(
                  children: [
                    if (!_rotationPatterns
                        .where(
                          (item) => _rotationPatternIds.contains(item['id']),
                        )
                        .any((pattern) => visiblePeriods(pattern).isNotEmpty))
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('ไม่พบช่วงวันที่'),
                      ),
                    for (final pattern in _rotationPatterns.where(
                      (item) => _rotationPatternIds.contains(item['id']),
                    ))
                      if (visiblePeriods(pattern).isNotEmpty)
                        ExpansionTile(
                          key: ValueKey(pattern['id']),
                          initiallyExpanded: true,
                          title: Text(
                            pattern['name'].toString(),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          children: [
                            for (final i in visiblePeriods(pattern)) ...[
                              CheckboxListTile(
                                contentPadding: const EdgeInsets.only(
                                  left: 32,
                                  right: 12,
                                ),
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                activeColor: timeUiTokens.primaryColor,
                                title: Wrap(
                                  spacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      '${_dateText(_rotationPeriods[i].start)} – ${_dateText(_rotationPeriods[i].end)}',
                                    ),
                                    if (!_rotationPeriods[i].start.isAfter(
                                          today,
                                        ) &&
                                        !_rotationPeriods[i].end.isBefore(
                                          today,
                                        ))
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        color: timeUiTokens.primaryColor
                                            .withAlpha(25),
                                        child: Text(
                                          'ช่วงปัจจุบัน',
                                          style: TextStyle(
                                            color: timeUiTokens.primaryColor,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                value: draft.contains(_periodKey(i)),
                                onChanged: (checked) => update(() {
                                  if (checked == true) {
                                    draft.add(_periodKey(i));
                                  } else {
                                    draft.remove(_periodKey(i));
                                  }
                                }),
                              ),
                              Divider(
                                height: 1,
                                thickness: .6,
                                color: timeUiTokens.borderColor,
                              ),
                            ],
                          ],
                        ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, draft),
              child: const Text('ตกลง'),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _selectedPeriodKeys
        ..clear()
        ..addAll(chosen);
      _updateSelectedDates();
      if (_selectedPeriodKeys.isEmpty) {
        _items = [];
        _total = 0;
        _filterNotice = 'กรุณาเลือกช่วงวันที่';
      }
    });
  }

  static String _dateText(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

  Future<void> _load({int page = 1}) async {
    if (_rotationPatternIds.isNotEmpty && _selectedPeriodKeys.isEmpty) return;
    setState(() {
      _loading = true;
      _loadError = null;
      _filterNotice = null;
    });
    try {
      final query = _repository.query(
        fromWorkDate: _fromDate,
        toWorkDate: _toDate,
        employee: _employee.text,
        statusCode: _statusCode,
        sessionIssues: _sessionIssues,
        employeeIds: _employeeIds,
        divisionIds: _divisionIds,
        departmentIds: _departmentIds,
        groupIds: _groupIds,
        patternIds: _rotationPatternIds,
        periodRanges: _rotationPatternIds.isEmpty
            ? null
            : jsonEncode([
                for (var i = 0; i < _rotationPeriods.length; i++)
                  if (_selectedPeriodKeys.contains(_periodKey(i)))
                    {
                      'patternId': _rotationPeriodPatternIds[i],
                      'start': _rotationPeriods[i].start
                          .toIso8601String()
                          .substring(0, 10),
                      'end': _rotationPeriods[i].end
                          .toIso8601String()
                          .substring(0, 10),
                    },
              ]),
        page: page,
        pageSize: _pageSize,
      );
      final value = await _repository.fetch(query);
      _loadedQuery = query;
      if (!mounted) return;
      setState(() {
        _items = (value['items'] as List? ?? const [])
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList(growable: false);
        List<Map<String, dynamic>> options(String key) =>
            (value[key] as List? ?? [])
                .map((item) => Map<String, dynamic>.from(item as Map))
                .toList();
        _employees = options('employees');
        _divisions = options('divisions');
        _departments = options('departments');
        _groups = options('groups');
        _total = (value['total'] as num?)?.toInt() ?? 0;
        _page = (value['page'] as num?)?.toInt() ?? page;
      });
    } catch (error) {
      if (mounted) setState(() => _loadError = timeErrorText(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickDate({required bool from}) async {
    final selected = await showDatePicker(
      context: context,
      initialDate: from ? _fromDate : _toDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          datePickerTheme: Theme.of(context).datePickerTheme.copyWith(
            backgroundColor: Colors.white,
            headerBackgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
          ),
        ),
        child: child!,
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (from) {
        _fromDate = selected;
        if (_toDate.isBefore(selected)) _toDate = selected;
      } else {
        _toDate = selected;
        if (_fromDate.isAfter(selected)) _fromDate = selected;
      }
    });
  }

  Widget _multiFilter(
    String label,
    Set<int> selected,
    List<Map<String, dynamic>> options, {
    VoidCallback? onSelection,
  }) {
    String optionName(Map<String, dynamic> item) {
      final name = (item['name'] as String? ?? '').trim();
      final nick = (item['nickName'] as String? ?? '').trim();
      return [name, if (nick.isNotEmpty) '($nick)'].join(' ');
    }

    final names = options
        .where((option) => selected.contains(option['id']))
        .map(optionName)
        .toList();
    final summary = selected.isEmpty
        ? (label == 'ชื่อรูปแบบ' ? 'กำหนดวันที่อิสระ' : 'ทั้งหมด')
        : names.length == selected.length
        ? names.join(', ')
        : 'เลือก ${selected.length} รายการ';
    return SizedBox(
      width: label == 'ชื่อรูปแบบ' ? 250 : 260,
      child: InkWell(
        onTap: _loading || (label == 'ชื่อรูปแบบ' && _loadingRotations)
            ? null
            : () async {
                final draft = Set<int>.from(selected);
                var query = '';
                final result = await showDialog<Set<int>>(
                  context: context,
                  builder: (dialogContext) => StatefulBuilder(
                    builder: (dialogContext, update) => TimeActionDialog(
                      icon: Icons.search,
                      title: 'ค้นหา$label',
                      content: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(height: timeUiTokens.popupFieldSpacing),
                          TextField(
                            decoration: const InputDecoration(
                              labelText: 'ค้นหา',
                              prefixIcon: Icon(Icons.search),
                            ),
                            onChanged: (value) => update(
                              () => query = value.trim().toLowerCase(),
                            ),
                          ),
                          SizedBox(
                            height: 260,
                            child: ListView(
                              children: [
                                CheckboxListTile(
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  activeColor: timeUiTokens.primaryColor,
                                  value: draft.isEmpty,
                                  title: const Text('ล้างค่าและแสดงทั้งหมด'),
                                  onChanged: (_) => update(draft.clear),
                                ),
                                const Divider(height: 1, thickness: 0.6),
                                for (final item in options.where(
                                  (item) =>
                                      optionName(
                                        item,
                                      ).toLowerCase().contains(query) ||
                                      (item['code'] as String? ?? '')
                                          .toLowerCase()
                                          .contains(query),
                                )) ...[
                                  CheckboxListTile(
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                    activeColor: timeUiTokens.primaryColor,
                                    value: draft.contains(item['id']),
                                    title: Text(optionName(item)),
                                    onChanged: (checked) => update(() {
                                      final id = (item['id'] as num).toInt();
                                      if (checked == true) {
                                        draft.add(id);
                                      } else {
                                        draft.remove(id);
                                      }
                                    }),
                                  ),
                                  const Divider(height: 1, thickness: 0.6),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      actions: [
                        OutlinedButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const Text('ยกเลิก'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(dialogContext, draft),
                          child: const Text('ตกลง'),
                        ),
                      ],
                    ),
                  ),
                );
                if (result != null && mounted) {
                  final changed =
                      selected.length != result.length ||
                      !selected.containsAll(result);
                  setState(() {
                    selected
                      ..clear()
                      ..addAll(result);
                    if (label == 'พนักงาน') _employee.clear();
                  });
                  if (changed) onSelection?.call();
                  await _load();
                }
              },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: const Icon(Icons.search),
          ),
          child: Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }

  Future<void> _openPunches(Map<String, dynamic> item) async {
    final resultId = (item['attendanceResultId'] as num).toInt();
    var request = _repository.punches(resultId);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => TimeActionDialog(
          title: 'เวลาที่บันทึก',
          icon: Icons.access_time,
          maxWidth: 560,
          headerActions: IconButton(
            tooltip: 'ปิด',
            onPressed: () => Navigator.pop(dialogContext),
            icon: const Icon(Icons.close),
          ),
          content: SizedBox(
            width: 520,
            child: FutureBuilder<Map<String, dynamic>>(
              future: request,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LinearProgressIndicator(color: timeUiTokens.primaryColor),
                      const SizedBox(height: 16),
                      const Text('กำลังโหลดรายการลงเวลา'),
                    ],
                  );
                }
                if (snapshot.hasError) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'โหลดรายการลงเวลาไม่สำเร็จ: ${timeErrorText(snapshot.error!)}',
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () => update(
                          () => request = _repository.punches(resultId),
                        ),
                        child: const Text('ลองอีกครั้ง'),
                      ),
                    ],
                  );
                }
                final data = snapshot.data!;
                final workDate = DateTime.tryParse(
                  data['workDate']?.toString() ?? '',
                );
                final punches = (data['punches'] as List? ?? const []);
                final sessionNames = (item['sessions'] as List? ?? const [])
                    .map((session) => session['name']?.toString() ?? '')
                    .where((name) => name.isNotEmpty)
                    .join(' · ');
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: timeUiTokens.primaryColor.withAlpha(25),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Wrap(
                            spacing: 20,
                            runSpacing: 6,
                            children: [
                              Text(
                                'พนักงาน: ${data['displayName']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                'วันที่ทำงาน: ${_date(data['workDate'])}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'ฝ่าย ${data['divisionName'] ?? '-'}  แผนก ${data['departmentName'] ?? '-'}  ตำแหน่ง ${data['positionName'] ?? '-'}',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'ชื่อรอบ: ${sessionNames.isEmpty ? '-' : sessionNames}',
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 20,
                      children: [
                        Text('ตามกะ ${_minutes(item['scheduledWorkMinutes'])}'),
                        Text('ทำงาน ${_minutes(item['actualWorkMinutes'])}'),
                      ],
                    ),
                    if (item['unresolvedReason']
                            ?.toString()
                            .trim()
                            .isNotEmpty ==
                        true) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.red.shade50,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'เหตุผลรอตรวจสอบ: ${item['unresolvedReason']}',
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      data['hasSchedule'] == true
                          ? 'ช่วงรอบ: ${_dateTimeText(data['rangeStart'])} – ${_dateTimeText(data['rangeEnd'])}'
                          : 'ไม่พบรอบกะ แสดงเวลาที่บันทึกในวันที่ทำงาน',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: timeUiTokens.workspace.borderColor,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'รายละเอียด OT',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 8),
                          for (final session
                              in (item['otSessions'] as List? ?? const []))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '${session['name']}: ${_dateTimeText(session['actualIn'])} – ${_dateTimeText(session['actualOut'])}  ${_minutes(session['minutes'])}',
                              ),
                            ),
                          if ((item['otSessions'] as List? ?? const []).isEmpty)
                            const Text('ไม่มีช่วง OT ในผลคำนวณ'),
                          const SizedBox(height: 4),
                          Text(
                            'OT ที่คำนวณได้ ${_minutes(item['actualOvertimeMinutes'])}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'รายการลงเวลา',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: timeUiTokens.primaryColor.withAlpha(25),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '${punches.length} ครั้ง',
                            style: TextStyle(color: timeUiTokens.primaryColor),
                          ),
                        ),
                      ],
                    ),
                    if (punches.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Text('ไม่พบรายการลงเวลา'),
                      ),
                    for (var i = 0; i < punches.length; i++) ...[
                      Builder(
                        builder: (context) {
                          final at = DateTime.tryParse(punches[i].toString());
                          final nextDay =
                              at != null &&
                              workDate != null &&
                              DateUtils.dateOnly(
                                at,
                              ).isAfter(DateUtils.dateOnly(workDate));
                          final time = at == null
                              ? '-'
                              : '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 4,
                            ),
                            child: Row(
                              children: [
                                SizedBox(width: 32, child: Text('${i + 1}')),
                                Expanded(child: Text(_date(punches[i]))),
                                Text(
                                  time,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (nextDay) ...[
                                  const SizedBox(width: 12),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xfffff1dc),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Text(
                                      'วันถัดไป',
                                      style: TextStyle(
                                        color: Color(0xff8c5400),
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                      Divider(
                        height: 1,
                        thickness: .6,
                        color: timeUiTokens.borderColor,
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('ปิด'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final caption = _actions?['caption'] as String? ?? '';
    final pageCount = _total == 0 ? 1 : (_total / _pageSize).ceil();
    return buildTimeWorkspaceShell(
      pageTitle: caption,
      activeMenu: TimeMenuCodes.attendanceResults,
      child: Stack(
        children: [
          LaooListWorkspace(
            tokens: timeUiTokens.workspace,
            caption: TimeCaptionCard(
              api: _api,
              menuCode: TimeMenuCodes.attendanceResults,
              trailing: _canExport
                  ? FilledButton.icon(
                      onPressed:
                          _loading ||
                              _exporting ||
                              _items.isEmpty ||
                              _loadError != null
                          ? null
                          : _exportPayroll,
                      icon: const Icon(Icons.file_download_outlined),
                      label: const Text('ส่งออกไประบบเงินเดือน'),
                    )
                  : null,
              caption: caption,
            ),
            filter: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).width < 900
                    ? 180
                    : double.infinity,
              ),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: timeUiTokens.itemSpacing,
                        runSpacing: timeUiTokens.itemSpacing,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        children: [
                          _multiFilter(
                            'ชื่อรูปแบบ',
                            _rotationPatternIds,
                            _rotationPatterns,
                            onSelection: _selectRotations,
                          ),
                          if (_rotationPatternIds.isNotEmpty)
                            SizedBox(
                              width: 240,
                              child: InkWell(
                                onTap: _loading ? null : _choosePeriods,
                                child: InputDecorator(
                                  decoration: const InputDecoration(
                                    labelText: 'ช่วงวันที่รอบลงเวลา',
                                    suffixIcon: Icon(Icons.search),
                                  ),
                                  child: Text(
                                    _selectedPeriodKeys.isEmpty
                                        ? 'เลือกช่วงวันที่'
                                        : _selectedPeriodKeys.length == 1
                                        ? '${_dateText(_fromDate)} – ${_dateText(_toDate)}'
                                        : 'เลือกแล้ว ${_selectedPeriodKeys.length} ช่วงวันที่',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                          if (_rotationPatternIds.isEmpty) ...[
                            _dateField(
                              'ตั้งแต่วันที่',
                              _fromDate,
                              () => _pickDate(from: true),
                            ),
                            _dateField(
                              'ถึงวันที่',
                              _toDate,
                              () => _pickDate(from: false),
                            ),
                          ],
                          FilledButton.icon(
                            onPressed:
                                _loading ||
                                    (_rotationPatternIds.isNotEmpty &&
                                        _selectedPeriodKeys.isEmpty)
                                ? null
                                : _load,
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                            ),
                            icon: const Icon(Icons.search, size: 18),
                            label: const Text('ค้นหา'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: timeUiTokens.itemSpacing,
                        runSpacing: timeUiTokens.itemSpacing,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        children: [
                          _multiFilter('กลุ่มตารางทำงาน', _groupIds, _groups),
                          _multiFilter('ฝ่าย', _divisionIds, _divisions),
                          _multiFilter('แผนก', _departmentIds, _departments),
                          _multiFilter('พนักงาน', _employeeIds, _employees),
                          SizedBox(
                            width: 180,
                            child: DropdownButtonFormField<String?>(
                              initialValue: _statusCode,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'สถานะ',
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: null,
                                  child: Text('ทั้งหมด'),
                                ),
                                DropdownMenuItem(
                                  value: 'COMPLETE',
                                  child: Text('ครบถ้วน'),
                                ),
                                DropdownMenuItem(
                                  value: 'UNRESOLVED',
                                  child: Text('รอตรวจสอบ'),
                                ),
                                DropdownMenuItem(
                                  value: 'LEAVE',
                                  child: Text('ลาเต็มวัน'),
                                ),
                                DropdownMenuItem(
                                  value: 'LEAVE_PARTIAL',
                                  child: Text('ลาบางช่วง'),
                                ),
                                DropdownMenuItem(
                                  value: 'DAY_OFF',
                                  child: Text('วันหยุด'),
                                ),
                              ],
                              onChanged: (value) =>
                                  setState(() => _statusCode = value),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final option in <(String, String)>[
                            ('DAY_OFF', 'วันหยุด'),
                            ('ABSENT', 'ขาดงาน'),
                            ('NO_IN', 'ไม่มีเวลาเข้า'),
                            ('NO_OUT', 'ไม่มีเวลาออก'),
                          ]) ...[
                            Checkbox(
                              value: _sessionIssues.contains(option.$1),
                              onChanged: _loading
                                  ? null
                                  : (value) {
                                      setState(() {
                                        if (value == true) {
                                          _sessionIssues.add(option.$1);
                                        } else {
                                          _sessionIssues.remove(option.$1);
                                        }
                                      });
                                      _load();
                                    },
                            ),
                            Text(option.$2),
                          ],
                          if (_canShowPhotos) ...[
                            const SizedBox(width: 12),
                            Checkbox(
                              value: _showPhotos,
                              onChanged: (value) =>
                                  setState(() => _showPhotos = value ?? false),
                            ),
                            const Text('แสดงรูป'),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            table: Column(
              children: [
                if (_loading || _loadingRotations)
                  LinearProgressIndicator(
                    color: timeUiTokens.primaryColor,
                    backgroundColor: timeUiTokens.primaryColor.withAlpha(30),
                    semanticsLabel: 'กำลังโหลดหรือประมวลผลข้อมูล',
                  ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _filterNotice != null
                      ? Center(child: Text(_filterNotice!))
                      : _loadError != null
                      ? Center(
                          child: Padding(
                            padding: timeUiTokens.cardPadding,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.error_outline,
                                  color: Theme.of(context).colorScheme.error,
                                ),
                                SizedBox(height: timeUiTokens.itemSpacing),
                                const Text('โหลดผลการลงเวลาไม่สำเร็จ'),
                                SizedBox(height: timeUiTokens.itemSpacing),
                                Text(
                                  'รายละเอียดเพิ่มเติม: $_loadError กรุณาลองอีกครั้ง',
                                  textAlign: TextAlign.center,
                                ),
                                SizedBox(height: timeUiTokens.itemSpacing),
                                OutlinedButton(
                                  onPressed: _actions == null
                                      ? _initialize
                                      : _load,
                                  child: const Text('ลองอีกครั้ง'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : _items.isEmpty
                      ? const Center(child: Text('ไม่พบข้อมูล'))
                      : LayoutBuilder(
                          builder: (context, constraints) =>
                              constraints.maxWidth < 900
                              ? _cards()
                              : Padding(
                                  padding: timeUiTokens.cardPadding,
                                  child: _table(),
                                ),
                        ),
                ),
              ],
            ),
            pagination: TimePaginationCard(
              tokens: timeUiTokens.workspace,
              page: _page,
              pageCount: pageCount,
              pageSize: _pageSize,
              total: _total,
              onPrevious: _page > 1 ? () => _load(page: _page - 1) : null,
              onNext: _page < pageCount ? () => _load(page: _page + 1) : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _dateField(String label, DateTime value, VoidCallback onTap) =>
      SizedBox(
        width: 170,
        child: TextFormField(
          key: ValueKey('${label}_${value.toIso8601String()}'),
          initialValue: _date(value),
          readOnly: true,
          onTap: onTap,
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: const Icon(Icons.calendar_month_outlined),
          ),
        ),
      );

  Future<Uint8List?> _loadPhoto(int employeeId) async {
    try {
      final response =
          await _api.get('/api/company/employees/$employeeId/image') as Map?;
      final data = response?['imageDataBase64'];
      return data is String ? base64Decode(data) : null;
    } catch (_) {
      return null;
    }
  }

  Widget _photo(Map<String, dynamic> item) {
    final employeeId = item['employeeId'] as int;
    return FutureBuilder<Uint8List?>(
      future: _photos.putIfAbsent(employeeId, () => _loadPhoto(employeeId)),
      builder: (context, snapshot) => CircleAvatar(
        radius: 16,
        backgroundImage: snapshot.data == null
            ? null
            : MemoryImage(snapshot.data!),
        child: snapshot.data == null
            ? const Icon(Icons.person, size: 18)
            : null,
      ),
    );
  }

  Widget _cards() => ListView.separated(
    padding: timeUiTokens.cardPadding,
    itemCount: _items.length,
    separatorBuilder: (_, _) => SizedBox(height: timeUiTokens.itemSpacing),
    itemBuilder: (context, index) {
      final item = _items[index];
      return Card(
        child: ListTile(
          leading: _showPhotos ? _photo(item) : null,
          title: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _workDate(item),
              Text('${item['employeeCode']} - ${item['fullName']}'),
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sessions(item),
              TextButton(
                onPressed: () => _openPunches(item),
                child: Text('OT ${_minutes(item['actualOvertimeMinutes'])}'),
              ),
              Text(
                '${_status(item['statusCode'])}\n'
                'สาย ${item['lateMinutes']} นาที | ออกก่อน ${item['earlyMinutes']} นาที${item['leaveTypeNames'] == null ? '' : '\nลา: ${item['leaveTypeNames']} ${item['leaveMinutes']} นาที'}',
              ),
            ],
          ),
          trailing: IconButton(
            tooltip: 'เวลา',
            onPressed: () => _openPunches(item),
            icon: const Icon(Icons.access_time),
          ),
        ),
      );
    },
  );

  Widget _table() => LaooWorkspaceDataTable(
    tokens: timeUiTokens.workspace,
    headingRowColor: WidgetStatePropertyAll(
      timeUiTokens.primaryColor.withValues(alpha: .10),
    ),
    columns: const [
      LaooWorkspaceTableColumns.id,
      DataColumn(label: Text('เวลา')),
      DataColumn(label: Text('สถานะ')),
      DataColumn(label: Text('วันที่')),
      DataColumn(label: Text('รหัสพนักงาน')),
      DataColumn(label: Text('ชื่อพนักงาน')),
      DataColumn(label: Text('เวลาตามช่วง')),
      DataColumn(label: Text('OT')),
      DataColumn(label: Text('สาย')),
      DataColumn(label: Text('ออกก่อน')),
    ],
    rows: [
      for (var index = 0; index < _items.length; index++)
        DataRow(
          cells: [
            DataCell(Text('${(_page - 1) * _pageSize + index + 1}')),
            DataCell(
              IconButton(
                tooltip: 'เวลา',
                onPressed: () => _openPunches(_items[index]),
                icon: const Icon(Icons.access_time),
              ),
            ),
            DataCell(Text(_status(_items[index]['statusCode']))),
            DataCell(_workDate(_items[index])),
            DataCell(Text('${_items[index]['employeeCode']}')),
            DataCell(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_showPhotos) ...[
                    _photo(_items[index]),
                    const SizedBox(width: 8),
                  ],
                  Flexible(child: Text('${_items[index]['fullName']}')),
                ],
              ),
            ),
            DataCell(_sessions(_items[index])),
            DataCell(
              TextButton(
                onPressed: () => _openPunches(_items[index]),
                child: Text(_minutes(_items[index]['actualOvertimeMinutes'])),
              ),
            ),
            DataCell(Text('${_items[index]['lateMinutes']} นาที')),
            DataCell(Text('${_items[index]['earlyMinutes']} นาที')),
          ],
        ),
    ],
  );

  static String _date(Object? value) {
    final date = value is DateTime
        ? value
        : DateTime.tryParse(value?.toString() ?? '');
    return date == null
        ? '-'
        : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  static String _minutes(Object? value) =>
      '${(value as num?)?.toInt() ?? 0} นาที';

  static String _dateTimeText(Object? value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    return date == null
        ? '-'
        : '${_date(date)} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  Widget _sessions(Map<String, dynamic> item) {
    final sessions = item['sessions'] as List? ?? const [];
    if (sessions.isEmpty) return const Text('-');
    String time(Object? value) {
      final date = DateTime.tryParse(value?.toString() ?? '');
      if (date == null) return '–';
      return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final session in sessions.cast<Map<String, dynamic>>())
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (sessions.length > 1) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: timeUiTokens.primaryColor.withAlpha(25),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text('${session['sequence']}'),
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  '${time(session['actualIn'])}–${time(session['actualOut'])}',
                ),
                if (item['statusCode'] != 'LEAVE' &&
                    !(item['statusCode'] == 'LEAVE_PARTIAL' &&
                        session['actualIn'] == null &&
                        session['actualOut'] == null) &&
                    (session['actualIn'] == null ||
                        session['actualOut'] == null)) ...[
                  const SizedBox(width: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      session['actualIn'] == null &&
                              session['actualOut'] == null
                          ? 'ขาดงาน'
                          : session['actualIn'] == null
                          ? 'ไม่มีเวลาเข้า'
                          : 'ไม่มีเวลาออก',
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _workDate(Map<String, dynamic> item) => Wrap(
    spacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(_date(item['workDate'])),
      if (_incomplete(item) && (item['sessions'] as List? ?? const []).isEmpty)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.red.shade50,
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text('ไม่ครบ', style: TextStyle(color: Colors.red)),
        ),
    ],
  );

  static bool _incomplete(Map<String, dynamic> item) =>
      item['statusCode'] == 'UNRESOLVED' ||
      (item['unresolvedReason']?.toString().trim().isNotEmpty ?? false);

  static String _status(Object? value) => switch (value) {
    'LEAVE' => 'ลาเต็มวัน',
    'LEAVE_PARTIAL' => 'ลาบางช่วง',
    'COMPLETE' => '',
    'UNRESOLVED' => 'รอตรวจสอบ',
    'DAY_OFF' => 'วันหยุด',
    _ => '-',
  };
}
