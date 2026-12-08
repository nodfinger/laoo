import '../payroll_exports/choose_payroll_profile.dart';
import 'dart:typed_data';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'attendance_export_file.dart';
import 'attendance_export_open_stub.dart'
    if (dart.library.html) 'attendance_export_open_web.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';

import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';
import '../rotation_patterns/annual_calendar.dart';
import 'attendance_events_repository.dart';
import '../time_corrections/time_correction_page.dart';

class AttendanceEventsPage extends StatefulWidget {
  const AttendanceEventsPage({super.key});

  @override
  State<AttendanceEventsPage> createState() => _AttendanceEventsPageState();
}

class _AttendanceEventsPageState extends State<AttendanceEventsPage> {
  Future<void> _correct([Map<String, dynamic>? row]) async {
    try {
      await openAttendanceCorrection(
        context,
        _api,
        onSaved: () {
          if (mounted) _load();
        },
        employeeCode: row?['employeeCode'] as String?,
        workDate: row == null
            ? null
            : DateTime.tryParse('${row['eventDateTime']}'),
      );
    } catch (error) {
      if (mounted) {
        _show(
          '${timeErrorText(error)}\nกรุณาตรวจสอบสิทธิ์เมนู ขอบเขตผู้รับผิดชอบ และค่าการปรับเวลาในกำหนดค่าระบบ หรือติดต่อผู้ดูแลระบบ',
          true,
        );
      }
    }
  }

  static const _pageSize = 30;
  final _employee = TextEditingController();
  late final JsonApiClient _api;
  late final AttendanceEventsRepository _repository;
  late DateTime _fromDate;
  late DateTime _toDate;
  List<Map<String, dynamic>> _rotationPatterns = [];
  List<Map<String, dynamic>> _weeklyPeriods = [];
  List<DateTimeRange> _rotationPeriods = [];
  final Set<int> _rotationPatternIds = {};
  List<int> _rotationPeriodPatternIds = [];
  final Set<String> _selectedPeriodKeys = {};
  bool _loadingRotations = false;
  Map<String, dynamic>? _actions;
  List<Map<String, dynamic>> _items = const [];
  List<Map<String, dynamic>> _employees = [],
      _divisions = [],
      _departments = [],
      _groups = [];
  final Set<int> _employeeIds = {},
      _divisionIds = {},
      _departmentIds = {},
      _groupIds = {};
  Map<String, String> _loadedQuery = {};
  bool _exporting = false;
  int _total = 0;
  static const _tabs = {
    'detail': 'รายละเอียด',
    'daily': 'ตามวันที่ทำงาน',
    'firstLast': 'เวลาแรก-สุดท้าย',
  };
  String _view = 'detail';
  final _pages = <String, int>{};
  final _sorts = <String, Map<String, bool>>{};
  Map<String, bool> get _currentSort => _sorts.putIfAbsent(_view, () => {});
  void _sortBy(String key) {
    setState(() {
      final sort = _currentSort;
      sort[key] = !(sort[key] ?? false);
    });
    _load(page: 1);
  }

  Widget _sortLabel(String label, String key) {
    final index = _currentSort.keys.toList().indexOf(key);
    final suffix = index < 0
        ? ''
        : '  ${index + 1}${_currentSort[key]! ? ' ↑' : ' ↓'}';
    return TextButton(
      onPressed: _loading ? null : () => _sortBy(key),
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: timeUiTokens.primaryColor,
      ),
      child: Text(
        '$label$suffix',
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    );
  }

  int get _page => _pages[_view] ?? 1;
  int _requestId = 0;
  bool _loading = true;
  String? _message;
  bool _messageError = false;
  bool _routeFilterInitialized = false;
  bool _initialized = false;
  String _employeeNameDisplay = 'FULL';
  bool _canShowPhotos = false;
  bool _showPhotos = false;
  final _employeeImages = <int, Future<Uint8List?>>{};

  @override
  void initState() {
    super.initState();
    _api = createTimeApiClient();
    _repository = AttendanceEventsRepository(_api);
    final today = DateUtils.dateOnly(timeUiTokens.businessDate);
    _fromDate = today;
    _toDate = today;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_routeFilterInitialized) return;
    _routeFilterInitialized = true;
    final parameters = GoRouterState.of(context).uri.queryParameters;
    _fromDate = _parseDate(parameters['fromDate']) ?? _fromDate;
    _toDate = _parseDate(parameters['toDate']) ?? _fromDate;
    _employee.text = parameters['employee'] ?? '';
    if (!_initialized) {
      _initialized = true;
      _initialize();
    }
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
      final setup = await _api.get('/api/system/company-setup/runtime') as Map;
      _employeeNameDisplay = setup['employeeNameDisplay']?.toString() ?? 'FULL';
      if (mounted) setState(() => _actions = actions);
      await _load();
      await _loadRotationOptions();
    } catch (error) {
      _show(timeErrorText(error), true);
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadRotationOptions() async {
    if (!mounted) return;
    setState(() => _loadingRotations = true);
    try {
      final value =
          await _api.get('/api/time/attendance/events/rotation-period-options')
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
      _show('โหลดรูปแบบรอบการลงเวลาไม่สำเร็จ: ${timeErrorText(error)}', true);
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
        _loadedQuery = {};
        _message = _rotationPeriods.isEmpty
            ? 'ไม่พบช่วงวันที่ของรูปแบบที่เลือก'
            : 'ไม่พบช่วงปัจจุบัน กรุณาเลือกช่วงวันที่ย้อนหลัง';
        _messageError = false;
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
        _loadedQuery = {};
        _message = 'กรุณาเลือกช่วงวันที่';
        _messageError = false;
      }
    });
  }

  bool _pendingOnly = false;
  bool _correctionOnly = false;

  Future<void> _load({int? page}) async {
    if (!mounted) return;
    if (_rotationPatternIds.isNotEmpty && _selectedPeriodKeys.isEmpty) return;
    final request = ++_requestId;
    final requestedPage = page ?? 1;
    setState(() {
      if (page == null) _pages.clear();
      _loading = true;
      _total = 0;
      _items = [];
      _message = null;
    });
    try {
      final query = _repository.query(
        fromDateTime: _fromDate,
        toDateTime: _toDate
            .add(const Duration(days: 1))
            .subtract(const Duration(microseconds: 1)),
        employee: _employee.text,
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
        view: _view,
        sort: _currentSort.entries
            .map((item) => '${item.key}:${item.value ? 'asc' : 'desc'}')
            .join(','),
        page: requestedPage,
        pageSize: _pageSize,
      );
      if (_view == 'detail' && _pendingOnly) query['pendingOnly'] = 'true';
      if (_view == 'detail' && _correctionOnly)
        query['correctionOnly'] = 'true';
      final value = await _repository.fetch(query);
      if (!mounted || request != _requestId) return;
      setState(() {
        _loadedQuery = query;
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
        _pages[_view] = (value['page'] as num?)?.toInt() ?? requestedPage;
      });
    } catch (error) {
      if (request == _requestId) _show(timeErrorText(error), true);
    } finally {
      if (mounted && request == _requestId) setState(() => _loading = false);
    }
  }

  void _show(String message, bool error) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _messageError = error;
    });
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

  @override
  Widget build(BuildContext context) {
    final caption = _actions?['caption'] as String? ?? '';
    const pageSize = _pageSize;
    final pageCount = _total == 0 ? 1 : (_total / pageSize).ceil();
    return buildTimeWorkspaceShell(
      pageTitle: caption,
      activeMenu: TimeMenuCodes.attendanceEvents,
      child: Stack(
        children: [
          LaooListWorkspace(
            tokens: timeUiTokens.workspace,
            caption: TimeCaptionCard(
              api: _api,
              menuCode: TimeMenuCodes.attendanceEvents,
              caption: caption,
            ),
            filter: Padding(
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
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        icon: const Icon(Icons.search, size: 18),
                        label: const Text('ค้นหา'),
                      ),
                      if (_view == 'detail')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Checkbox(
                              value: _pendingOnly,
                              onChanged: (value) {
                                setState(() => _pendingOnly = value ?? false);
                                _load(page: 1);
                              },
                            ),
                            const Text('แสดงที่รออนุมัติ'),
                            const SizedBox(width: 12),
                            Checkbox(
                              value: _correctionOnly,
                              onChanged: (value) {
                                setState(
                                  () => _correctionOnly = value ?? false,
                                );
                                _load(page: 1);
                              },
                            ),
                            const Text('แสดงรายการขอปรับ'),
                          ],
                        ),
                      if (_canShowPhotos)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Checkbox(
                              value: _showPhotos,
                              onChanged: (value) =>
                                  setState(() => _showPhotos = value ?? false),
                            ),
                            const Text('แสดงรูป'),
                          ],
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
                    ],
                  ),
                ],
              ),
            ),
            table: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: timeUiTokens.cardPadding.copyWith(bottom: 0),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: timeUiTokens.workspace.borderColor,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                for (final tab in _tabs.entries)
                                  Padding(
                                    padding: EdgeInsets.zero,
                                    child: Semantics(
                                      selected: _view == tab.key,
                                      button: true,
                                      child: InkWell(
                                        onTap: _actions == null
                                            ? null
                                            : () {
                                                if (_view == tab.key) return;
                                                setState(() => _view = tab.key);
                                                _load(page: _page);
                                              },
                                        child: Container(
                                          height: 60,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 18,
                                          ),
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: _view == tab.key
                                                ? timeUiTokens.primaryColor
                                                      .withAlpha(25)
                                                : Colors.transparent,
                                            borderRadius:
                                                const BorderRadius.vertical(
                                                  top: Radius.circular(4),
                                                ),
                                            border: Border(
                                              bottom: BorderSide(
                                                color: _view == tab.key
                                                    ? timeUiTokens.primaryColor
                                                    : Colors.transparent,
                                                width: 3,
                                              ),
                                            ),
                                          ),
                                          child: Text(
                                            tab.value,
                                            style: TextStyle(
                                              color: _view == tab.key
                                                  ? timeUiTokens.primaryColor
                                                  : null,
                                              fontWeight: _view == tab.key
                                                  ? FontWeight.w700
                                                  : FontWeight.normal,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: _view == 'detail' && !_loading
                              ? () => _correct()
                              : null,
                          icon: const Icon(Icons.add),
                          label: const Text('เพิ่มเวลา'),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: _loading || _currentSort.isEmpty
                              ? null
                              : () {
                                  setState(() => _currentSort.clear());
                                  _load(page: 1);
                                },
                          child: const Text('ล้างการเรียง'),
                        ),
                        if (_actions?['export'] == true) ...[
                          const SizedBox(width: 8),
                          FilledButton.icon(
                            onPressed: _exporting || _loading || _items.isEmpty
                                ? null
                                : _export,
                            icon: const Icon(Icons.file_download_outlined),
                            label: const Text('ส่งออก'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed:
                                _view == 'detail' &&
                                    !_loading &&
                                    !_exporting &&
                                    _items.isNotEmpty
                                ? _payrollExport
                                : null,
                            icon: const Icon(Icons.file_download_outlined),
                            label: const Text('ส่งออกไประบบเงินเดือน'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_loading || _loadingRotations || _exporting)
                  LinearProgressIndicator(
                    color: timeUiTokens.primaryColor,
                    backgroundColor: timeUiTokens.primaryColor.withAlpha(30),
                    semanticsLabel: 'กำลังโหลดหรือประมวลผลข้อมูล',
                  ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _items.isEmpty
                      ? const Center(child: Text('ไม่พบข้อมูล'))
                      : LayoutBuilder(
                          builder: (context, constraints) =>
                              constraints.maxWidth < 900
                              ? _cards()
                              : Padding(
                                  padding: timeUiTokens.cardPadding.copyWith(
                                    top: 8,
                                  ),
                                  child: _view == 'daily'
                                      ? _dailyTable()
                                      : _table(),
                                ),
                        ),
                ),
              ],
            ),
            pagination: TimePaginationCard(
              tokens: timeUiTokens.workspace,
              page: _page,
              pageCount: pageCount,
              pageSize: pageSize,
              total: _total,
              onPrevious: !_loading && _page > 1
                  ? () => _load(page: _page - 1)
                  : null,
              onNext: _page < pageCount ? () => _load(page: _page + 1) : null,
            ),
          ),
          if (_message != null)
            Positioned(
              right: 16,
              top: 16,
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

  Widget _dateField(String label, DateTime value, VoidCallback onTap) =>
      SizedBox(
        width: 170,
        child: TextFormField(
          key: ValueKey('${label}_${value.toIso8601String()}'),
          readOnly: true,
          initialValue: _dateText(value),
          onTap: onTap,
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: const Icon(Icons.calendar_month_outlined),
          ),
        ),
      );

  Future<void> _deletePending(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: Colors.red),
          borderRadius: BorderRadius.circular(4),
        ),
        title: const Text('ยืนยันการลบ', style: TextStyle(color: Colors.red)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('ต้องการลบรายการเวลาที่รออนุมัติหรือไม่'),
            const SizedBox(height: 12),
            Text(
              'วันที่ทำงาน ${_dateText(DateTime.parse(item['correctionWorkDate'] ?? item['eventDateTime']))}',
            ),
            Text('เวลาลง ${_dateTimeText(item['eventDateTime'])}'),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('พนักงาน '),
                Flexible(child: _employeeName(item)),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('ลบ'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _api.post(
        '/api/time/corrections/${item['correctionRequestId']}/review-delete',
        body: {'rowVersion': item['correctionRowVersion']},
      );
      if (!mounted) return;
      Navigator.pop(context);
      _show('ลบรายการเวลาสำเร็จ', false);
      await _load();
    } catch (error) {
      if (mounted) _show(timeErrorText(error), true);
    }
  }

  Widget _detailStamp(Map<String, dynamic> item) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Text(_dateTimeText(item['eventDateTime'])),
      const SizedBox(width: 8),
      if (item['correctionStatus'] == 'PENDING')
        ActionChip(
          backgroundColor: Colors.red.shade50,
          label: const Text('รอ', style: TextStyle(color: Colors.red)),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('รายละเอียดการปรับเวลา'),
                  SizedBox(height: 12),
                  Divider(height: 1),
                ],
              ),
              content: Text(
                'ผู้บันทึก  ${item['recordedBy'] ?? '-'}\n'
                'วันที่และเวลาบันทึก  ${_dateTimeText(item['importedDateTime'])}\n'
                'เหตุผลปรับ  ${item['correctionReason'] ?? '-'}\n'
                'หมายเหตุ  ${item['correctionRemark'] ?? '-'}',
              ),
              actions: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (item['canDeleteCorrection'] == true) ...[
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.red,
                              side: const BorderSide(color: Colors.red),
                            ),
                            onPressed: () => _deletePending(item),
                            child: const Text('ลบ'),
                          ),
                          const SizedBox(width: 8),
                        ],
                        OutlinedButton(
                          onPressed: () => Navigator.pop(context),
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
    ],
  );

  Widget _cards() => ListView.separated(
    padding: timeUiTokens.cardPadding,
    itemCount: _items.length,
    separatorBuilder: (_, _) => SizedBox(height: timeUiTokens.itemSpacing),
    itemBuilder: (context, index) {
      final item = _items[index];
      return Card(
        child: ListTile(
          title: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [Text('${item['employeeCode']} - '), _employeeName(item)],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_view == 'detail') _detailStamp(item),
              Text(
                'ฝ่าย: ${item['divisionName'] ?? '-'}  แผนก: ${item['departmentName'] ?? '-'}\n'
                '${_view == 'detail' ? _dateTimeText(item['eventDateTime']) : _dateText(DateTime.parse(item['workDate']))}\n'
                'ชื่อรูปแบบ: ${item['patternName'] ?? '-'}\n'
                'กลุ่มตารางทำงาน: ${item['groupName'] ?? '-'}\n'
                '${_cardTimes(item)}',
              ),
            ],
          ),
        ),
      );
    },
  );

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
                      maxWidth: label == 'ชื่อรูปแบบ' ? 680 : 520,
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

  Future<Uint8List?> _employeeImage(int id) async {
    try {
      final result = await _api.get('/api/company/employees/$id/image') as Map?;
      final data = result?['imageDataBase64'];
      return data is String ? base64Decode(data) : null;
    } catch (_) {
      return null;
    }
  }

  Widget _employeeName(Map<String, dynamic> item) {
    final full = (item['fullName'] as String? ?? '').trim();
    final nick = (item['nickName'] as String? ?? '').trim();
    final showFull = _employeeNameDisplay != 'NICK' || nick.isEmpty;
    final showNick =
        nick.isNotEmpty && (_employeeNameDisplay != 'FULL' || full.isEmpty);
    return Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_showPhotos && _canShowPhotos && item['employeeId'] is int)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FutureBuilder<Uint8List?>(
              future: _employeeImages.putIfAbsent(
                item['employeeId'] as int,
                () => _employeeImage(item['employeeId'] as int),
              ),
              builder: (context, snapshot) => CircleAvatar(
                radius: 16,
                backgroundImage: snapshot.data == null
                    ? null
                    : MemoryImage(snapshot.data!),
                child: snapshot.data == null
                    ? const Icon(Icons.person, size: 18)
                    : null,
              ),
            ),
          ),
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

  String _punchTime(Map<String, dynamic> item, Object? value) {
    final at = DateTime.tryParse(value?.toString() ?? '');
    if (at == null) return '-';
    final clock = TimeOfDay.fromDateTime(at);
    return '${clock.hour.toString().padLeft(2, '0')}:${clock.minute.toString().padLeft(2, '0')}';
  }

  String _allTimes(Map<String, dynamic> item) =>
      (item['punchTimes'] as List? ?? [])
          .map((time) => _punchTime(item, time))
          .join('   ');

  String _cardTimes(Map<String, dynamic> item) {
    if (_view == 'detail') {
      return 'แหล่งข้อมูล: ${item['sourceCode']}\nรหัส Event: ${item['sourceEventId']}  |  นำเข้า: ${_dateTimeText(item['importedDateTime'])}';
    }
    final times = _view == 'daily'
        ? _allTimes(item)
        : 'เวลาแรก ${_punchTime(item, item['firstTime'])}  เวลาสุดท้าย ${_punchTime(item, item['lastTime'])}';
    return '$times\nจำนวน ${item['punchCount']} ครั้ง';
  }

  Future<void> _payrollExport() async {
    final query = {..._loadedQuery, 'forExport': 'true'};
    setState(() => _exporting = true);
    try {
      final response =
          await _api.get('${AttendanceEventsRepository.path}/payroll-profiles')
              as Map;
      final profiles = response['items'] as List;
      if (!mounted || _view != 'detail') return;
      final id = await choosePayrollProfile(context, profiles);
      if (id == null || !mounted) return;
      final file = await _repository.fetch({
        ...query,
        'payrollProfileId': '$id',
      });
      final bytes = base64Decode(file['bytes']);
      await FilePicker.platform.saveFile(
        fileName:
            'Payroll-${query['fromDateTime']!.substring(0, 10)}.${file['extension']}',
        bytes: bytes,
      );
      if (!mounted || !supportsAttendanceExportPreview) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => TimeActionDialog(
          title: 'ส่งออกข้อมูลสำเร็จ',
          icon: Icons.file_download_outlined,
          content: const Text('ต้องการเปิดข้อมูลที่ส่งออกหรือไม่'),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('ไม่'),
            ),
            FilledButton(
              onPressed: () {
                if (supportsAttendanceExportPreview) {
                  openAttendanceExportPreview(
                    bytes,
                    file['charset']?.toString() ?? 'utf-8',
                  );
                }
                Navigator.pop(dialogContext);
              },
              child: const Text('เปิดข้อมูล'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) _show(timeErrorText(e), true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _export() async {
    final view = _view;
    final query = {..._loadedQuery, 'forExport': 'true'};
    final fields = {
      'id': 'ID',
      if (view == 'detail')
        'eventDateTime': 'วันเวลา'
      else
        'workDate': 'วันที่ทำงาน',
      'groupName': 'กลุ่มตารางทำงาน',
      'patternName': 'ชื่อรูปแบบ',
      'divisionName': 'ฝ่าย',
      'departmentName': 'แผนก',
      'employeeCode': 'รหัสพนักงาน',
      'fullName': 'ชื่อพนักงาน',
      if (view == 'detail')
        'importedDateTime': 'เวลานำเข้า'
      else ...{
        if (view == 'daily')
          'punchTimes': 'เวลาลงเวลาทั้งหมด'
        else ...{
          'firstTime': 'เวลาแรก',
          'lastTime': 'เวลาสุดท้าย',
        },
        'punchCount': 'จำนวนครั้ง',
      },
    };
    setState(() => _exporting = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final key =
          'time.25001.export.${_actions!['companyId']}.${_actions!['userId']}.$view';
      final previous = jsonDecode(prefs.getString(key) ?? '{}') as Map;
      final order = {
        ...(previous['order'] as List? ?? []).whereType<String>().where(
          fields.containsKey,
        ),
        ...fields.keys,
      }.toList();
      final hidden = (previous['hidden'] as List? ?? [])
          .whereType<String>()
          .toSet();
      var format = previous['format'] as String? ?? 'xlsx';
      if (!mounted) return;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => TimeActionDialog(
            title: 'ส่งออก · ${_tabs[view]}',
            icon: Icons.file_download_outlined,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(height: timeUiTokens.popupFieldSpacing),
                DropdownButtonFormField<String>(
                  initialValue: format,
                  decoration: const InputDecoration(labelText: 'รูปแบบไฟล์'),
                  items: const [
                    DropdownMenuItem(value: 'xlsx', child: Text('Excel')),
                    DropdownMenuItem(value: 'txt', child: Text('Text file')),
                    DropdownMenuItem(value: 'pdf', child: Text('PDF')),
                  ],
                  onChanged: (v) => update(() => format = v!),
                ),
                CheckboxListTile(
                  contentPadding: const EdgeInsets.only(left: 8, right: 50),
                  activeColor: timeUiTokens.primaryColor,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('เลือกทั้งหมด'),
                  value: order.every((k) => !hidden.contains(k)),
                  onChanged: (all) => update(() {
                    hidden.clear();
                    if (all != true) hidden.addAll(order);
                  }),
                ),
                const Text('ลากเพื่อจัดลำดับคอลัมน์'),
                SizedBox(
                  height: 240,
                  child: ReorderableListView.builder(
                    itemCount: order.length,
                    onReorder: (old, next) => update(() {
                      final field = order.removeAt(old);
                      order.insert(next > old ? next - 1 : next, field);
                    }),
                    itemBuilder: (ctx, i) {
                      final field = order[i];
                      return Column(
                        key: ValueKey(field),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CheckboxListTile(
                            activeColor: timeUiTokens.primaryColor,
                            contentPadding: const EdgeInsets.only(
                              left: 8,
                              right: 50,
                            ),
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(fields[field]!),
                            value: !hidden.contains(field),
                            onChanged: (checked) => update(() {
                              if (checked == true) {
                                hidden.remove(field);
                              } else {
                                hidden.add(field);
                              }
                            }),
                          ),
                          Divider(
                            height: 1,
                            thickness: 0.6,
                            color: timeUiTokens.workspace.borderColor,
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('ปิด'),
              ),
              FilledButton(
                onPressed: order.every(hidden.contains)
                    ? null
                    : () => Navigator.pop(ctx, true),
                child: const Text('ส่งออก'),
              ),
            ],
          ),
        ),
      );
      if (accepted != true || !mounted) return;
      if (!await prefs.setString(
        key,
        jsonEncode({
          'order': order,
          'hidden': hidden.toList(),
          'format': format,
        }),
      ))
        throw StateError('บันทึกค่าคอลัมน์ไม่สำเร็จ');
      final result = await _repository.fetch(query);
      final selected = order.where((k) => !hidden.contains(k)).toList();
      final rows = <List<String>>[
        [for (final k in selected) fields[k]!],
      ];
      for (final raw in result['items'] as List) {
        final item = Map<String, dynamic>.from(raw as Map);
        rows.add([
          for (final k in selected)
            switch (k) {
              'id' => rows.length.toString(),
              'eventDateTime' || 'importedDateTime' => _dateTimeText(item[k]),
              'workDate' => _dateText(DateTime.parse(item[k])),
              'firstTime' || 'lastTime' => _punchTime(item, item[k]),
              'punchTimes' => _allTimes(item),
              'fullName' => switch (_employeeNameDisplay) {
                'NICK' when (item['nickName'] ?? '') != '' =>
                  item['nickName'].toString(),
                'BOTH' when (item['nickName'] ?? '') != '' =>
                  '${item[k]} (${item['nickName']})',
                _ => item[k]?.toString() ?? '-',
              },
              _ => item[k]?.toString() ?? '-',
            },
        ]);
      }
      final from = DateTime.parse(query['fromDateTime']!);
      final to = DateTime.parse(query['toDateTime']!);
      final periodRanges = query['periodRanges'];
      final rangeText = periodRanges == null
          ? '${_dateText(from)} – ${_dateText(to)}'
          : (jsonDecode(periodRanges) as List)
                .map((item) {
                  final pattern = _rotationPatterns
                      .where((value) => value['id'] == item['patternId'])
                      .firstOrNull;
                  return '${pattern?['name'] ?? '-'} ${_dateText(DateTime.parse(item['start']))} – ${_dateText(DateTime.parse(item['end']))}';
                })
                .join(' · ');
      await saveAttendanceExport(
        format,
        'ลงเวลา-${_tabs[view]}',
        rows,
        dateRange: rangeText,
      );
    } catch (e) {
      if (mounted) _show(timeErrorText(e), true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _dailyTable() {
    final headings = <(String, String)>[
      ('ID', ''),
      ('วันที่ทำงาน', 'date'),
      ('รหัสพนักงาน', 'code'),
      ('เวลาลงเวลาทั้งหมด', 'times'),
      ('จำนวนครั้ง', 'count'),
      ('ชื่อพนักงาน', 'name'),
      ('ชื่อรูปแบบ', 'pattern'),
      ('กลุ่มตารางทำงาน', 'group'),
      ('ฝ่าย', 'division'),
      ('แผนก', 'department'),
    ];
    Widget cell(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
      child: child,
    );
    return SingleChildScrollView(
      child: Table(
        columnWidths: const {
          0: FlexColumnWidth(.4),
          1: FlexColumnWidth(1),
          2: FlexColumnWidth(.9),
          3: FlexColumnWidth(2),
          4: FlexColumnWidth(.65),
          5: FlexColumnWidth(1.7),
          6: FlexColumnWidth(1.4),
          7: FlexColumnWidth(1.1),
          8: FlexColumnWidth(.85),
          9: FlexColumnWidth(.7),
        },
        border: TableBorder(
          horizontalInside: BorderSide(
            color: timeUiTokens.workspace.borderColor,
            width: .6,
          ),
        ),
        children: [
          TableRow(
            decoration: BoxDecoration(
              color: timeUiTokens.primaryColor.withValues(alpha: .10),
            ),
            children: [
              for (final heading in headings)
                cell(
                  heading.$2.isEmpty
                      ? Text(
                          heading.$1,
                          style: TextStyle(
                            color: timeUiTokens.primaryColor,
                            fontWeight: FontWeight.bold,
                          ),
                        )
                      : _sortLabel(heading.$1, heading.$2),
                ),
            ],
          ),
          for (var index = 0; index < _items.length; index++)
            TableRow(
              children: [
                cell(Text('${(_page - 1) * _pageSize + index + 1}')),
                cell(
                  Text(_dateText(DateTime.parse(_items[index]['workDate']))),
                ),
                cell(Text('${_items[index]['employeeCode']}')),
                cell(
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final stamp in _items[index]['punchTimes'] as List)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: timeUiTokens.primaryColor.withAlpha(24),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(_punchTime(_items[index], stamp)),
                        ),
                    ],
                  ),
                ),
                cell(Text('${_items[index]['punchCount']}')),
                cell(_employeeName(_items[index])),
                cell(Text('${_items[index]['patternName'] ?? '-'}')),
                cell(Text('${_items[index]['groupName'] ?? '-'}')),
                cell(Text('${_items[index]['divisionName'] ?? '-'}')),
                cell(Text('${_items[index]['departmentName'] ?? '-'}')),
              ],
            ),
        ],
      ),
    );
  }

  Widget _table() => LaooWorkspaceDataTable(
    tokens: timeUiTokens.workspace,
    headingRowColor: WidgetStatePropertyAll(
      timeUiTokens.primaryColor.withValues(alpha: .10),
    ),
    columns: [
      LaooWorkspaceTableColumns.id,
      DataColumn(
        label: _sortLabel(
          _view == 'detail' ? 'วันเวลา' : 'วันที่ทำงาน',
          _view == 'detail' ? 'event' : 'date',
        ),
      ),
      for (final column in <(String, String)>[
        ('รหัสพนักงาน', 'code'),
        if (_view != 'detail') ...[
          if (_view == 'daily')
            ('เวลาลงเวลาทั้งหมด', 'times')
          else ...[
            ('เวลาแรก', 'first'),
            ('เวลาสุดท้าย', 'last'),
          ],
          ('จำนวนครั้ง', 'count'),
        ],
        ('ชื่อพนักงาน', 'name'),
        ('ชื่อรูปแบบ', 'pattern'),
        ('กลุ่มตารางทำงาน', 'group'),
        ('ฝ่าย', 'division'),
        ('แผนก', 'department'),
        if (_view == 'detail') ('เวลานำเข้า', 'imported'),
      ])
        DataColumn(label: _sortLabel(column.$1, column.$2)),
    ],
    rows: [
      for (var index = 0; index < _items.length; index++)
        DataRow(
          cells: [
            DataCell(Text('${(_page - 1) * _pageSize + index + 1}')),
            DataCell(
              _view == 'detail'
                  ? _detailStamp(_items[index])
                  : Text(_dateText(DateTime.parse(_items[index]['workDate']))),
            ),
            DataCell(Text('${_items[index]['employeeCode']}')),
            if (_view != 'detail') ...[
              if (_view == 'daily')
                DataCell(
                  Row(
                    children: [
                      for (final stamp in _items[index]['punchTimes'] as List)
                        Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: timeUiTokens.primaryColor.withAlpha(24),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(_punchTime(_items[index], stamp)),
                        ),
                    ],
                  ),
                )
              else ...[
                DataCell(
                  Text(_punchTime(_items[index], _items[index]['firstTime'])),
                ),
                DataCell(
                  Text(_punchTime(_items[index], _items[index]['lastTime'])),
                ),
              ],
              DataCell(Text('${_items[index]['punchCount']}')),
            ],
            DataCell(
              _view == 'detail'
                  ? InkWell(
                      onTap: () => _correct(_items[index]),
                      child: _employeeName(_items[index]),
                    )
                  : _employeeName(_items[index]),
            ),
            DataCell(Text('${_items[index]['patternName'] ?? '-'}')),
            DataCell(Text('${_items[index]['groupName'] ?? '-'}')),
            DataCell(Text(_items[index]['divisionName'] ?? '-')),
            DataCell(Text(_items[index]['departmentName'] ?? '-')),
            if (_view == 'detail')
              DataCell(Text(_dateTimeText(_items[index]['importedDateTime']))),
          ],
        ),
    ],
  );

  static String _dateText(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

  static DateTime? _parseDate(String? value) {
    final parsed = DateTime.tryParse(value ?? '');
    return parsed == null ? null : DateUtils.dateOnly(parsed);
  }

  static String _dateTimeText(Object? value) {
    final dateTime = value is DateTime
        ? value
        : DateTime.tryParse(value?.toString() ?? '');
    return dateTime == null
        ? '-'
        : '${_dateText(dateTime)} ${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }
}
