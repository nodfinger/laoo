import 'dart:async';

import 'package:flutter/material.dart';
import '../widgets/meeting_pagination_card.dart';

import '../widgets/meeting_popup.dart';
import '../widgets/meeting_participant_dialog.dart';

import '../../../app/theme/laoo_design_tokens.dart';
import '../../../app/theme/laoo_typography.dart';
import '../../../app/theme/workspace_theme_presets.dart';
import '../../../core/api/api_exception.dart';
import '../../../core/config/api_config.dart';
import '../../../core/company_setup/company_setup_controller.dart';
import '../../../core/navigation/navigation_menu_repository.dart';
import '../../../core/widgets/auto_dismiss_message.dart';
import '../../support/presentation/widgets/support_workspace_shell.dart';
import '../data/meeting_room_booking_repository.dart';
import '../data/meeting_equipment_request_repository.dart';
import '../widgets/meeting_room_calendar_view.dart';
import '../meeting_feature_host.dart';
import 'meeting_food_plan_page.dart';

class MeetingRoomBookingPage extends StatefulWidget {
  const MeetingRoomBookingPage({
    super.key,
    this.initialCalendar = false,
    this.menuCode = '21001',
    this.assistantDraft,
  });

  final Map<String, String>? assistantDraft;
  final bool initialCalendar;
  final String menuCode;

  @override
  State<MeetingRoomBookingPage> createState() => _MeetingRoomBookingPageState();
}

class _MeetingRoomBookingPageState extends State<MeetingRoomBookingPage> {
  final _repository = MeetingRoomBookingRepository();
  final _equipmentRequests = MeetingEquipmentRequestRepository();
  final _subject = TextEditingController();
  final _description = TextEditingController();
  final _attendeeCount = TextEditingController(text: '1');
  final _remark = TextEditingController();

  String _caption = '';
  String _activityTypeCode = 'MEETING';
  int? _trainingTypeId;
  int? _trainingInstructorId;
  bool _trainingOptionsLoading = false;
  bool _trainingTypesAvailable = false;
  bool _trainingInstructorsAvailable = false;
  late String _workspaceMode;
  String _searchMode = 'DATE';
  bool _multipleDays = false;
  bool _awaitingRangeEnd = false;
  bool _loading = true;
  bool _searching = false;
  bool _saving = false;
  bool _roomScheduleLoading = false;
  bool _roomBookingCalendarVisible = false;
  bool _myBookingsOnly = false;
  bool _draftOpened = false;
  bool _assistantConfirmation = false;
  OverlayEntry? _notificationOverlay;
  Timer? _notificationTimer;
  String? _subjectError;
  String? _attendeeError;
  String? _timeError;

  Map<String, bool> _actions = {};
  List<Map<String, dynamic>> _branches = [];
  List<Map<String, dynamic>> _buildings = [];
  List<Map<String, dynamic>> _floors = [];
  List<Map<String, dynamic>> _rooms = [];
  List<Map<String, dynamic>> _availableRooms = [];
  List<Map<String, dynamic>> _bookings = [];
  List<Map<String, dynamic>> _roomScheduleBookings = [];
  List<Map<String, dynamic>> _trainingTypes = [];
  List<Map<String, dynamic>> _trainingInstructors = [];
  final Set<int> _expandedConflictRooms = <int>{};

  int? _branchId;
  int? _buildingId;
  int? _floorId;
  int? _selectedRoomId;
  int? _editingId;
  int? _foodPlanBookingId;
  DateTime _startDate = DateTime.now();
  DateTime _endDate = DateTime.now();
  TimeOfDay _startTime = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 10, minute: 0);
  int _page = 1;
  int _total = 0;
  static const _pageSize = 30;

  @override
  void initState() {
    super.initState();
    _workspaceMode = widget.initialCalendar ? 'CALENDAR' : 'BOOKING';
    _setInitialDateTime();
    _load();
    _loadCaption();
  }

  @override
  void reassemble() {
    super.reassemble();
    if (!_loading && !widget.initialCalendar) unawaited(_load());
  }

  @override
  void dispose() {
    _notificationTimer?.cancel();
    _notificationOverlay?.remove();
    _repository.dispose();
    _subject.dispose();
    _description.dispose();
    _attendeeCount.dispose();
    _remark.dispose();
    super.dispose();
  }

  void _setInitialDateTime() {
    final now = DateTime.now();
    var minuteOfDay = now.hour * 60 + now.minute;
    minuteOfDay = ((minuteOfDay + 19) ~/ 5) * 5;
    if (minuteOfDay + 60 >= 24 * 60) {
      _startDate = DateTime(now.year, now.month, now.day + 1);
      _endDate = _startDate;
      _startTime = const TimeOfDay(hour: 9, minute: 0);
      _endTime = const TimeOfDay(hour: 10, minute: 0);
      return;
    }
    _startDate = DateTime(now.year, now.month, now.day);
    _endDate = _startDate;
    _startTime = TimeOfDay(hour: minuteOfDay ~/ 60, minute: minuteOfDay % 60);
    final end = minuteOfDay + 60;
    _endTime = TimeOfDay(hour: end ~/ 60, minute: end % 60);
  }

  Future<void> _loadCaption() async {
    final caption = await NavigationMenuRepository().resolveMenuName(
      menuCode: widget.menuCode,
      routeName: widget.initialCalendar
          ? 'meetingRoomCalendar'
          : 'meetingRoomBookings',
      fallback: widget.initialCalendar ? 'ปฏิทินห้องประชุม' : 'จองห้องประชุม',
    );
    if (mounted) setState(() => _caption = caption);
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final results = await Future.wait([
        _repository.actions(),
        _repository.options(),
      ]);
      final options = Map<String, dynamic>.from(results[1] as Map);
      if (!mounted) return;
      setState(() {
        _actions = Map<String, bool>.from(results[0] as Map);
        _branches = _maps(options['branches']);
        _buildings = _maps(options['buildings']);
        _floors = _maps(options['floors']);
        _rooms = _maps(options['rooms']);
      });
      if (!widget.initialCalendar) {
        await Future.wait([_loadBookings(), _searchAvailableRooms()]);
        if (mounted && !_draftOpened && widget.assistantDraft != null) {
          _draftOpened = true;
          _assistantConfirmation = true;
          try {
            await _reviewAssistantDraft(widget.assistantDraft!);
          } finally {
            _assistantConfirmation = false;
          }
        }
      }
    } catch (error) {
      _showError(error, 'โหลดข้อมูลหน้าจองห้องประชุมไม่สำเร็จ');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reviewAssistantDraft(Map<String, String> draft) async {
    final intent = draft['meetingIntent'];
    if (intent == 'meeting.book') {
      if (_actions['create'] != true) return;
      final matches = _rooms
          .where(
            (r) => [r['roomCode'], r['code'], r['roomNameTh'], r['nameTh']]
                .whereType<String>()
                .any((v) => v.toLowerCase() == draft['room']?.toLowerCase()),
          )
          .toList();
      if (matches.length != 1) {
        _showMessage('กรุณาเลือกห้องประชุมที่ต้องการจากรายการ');
        return;
      }
      if (!_applyAssistantTimes(draft)) return;
      _subject.text = draft['subject'] ?? '';
      await _openBookingDialog(matches.single);
      return;
    }
    if (intent != 'meeting.cancel' && intent != 'meeting.reschedule') return;
    _myBookingsOnly = true;
    await _loadBookings();
    if (!mounted) return;
    final matches = _bookings
        .where(
          (r) =>
              (r['bookingNo'] == draft['booking'] ||
                  r['subject'] == draft['booking']) &&
              r[intent == 'meeting.cancel'
                      ? 'canCancelBooking'
                      : 'canEditBooking'] ==
                  true,
        )
        .toList();
    if (matches.length != 1) {
      _showMessage('กรุณาเลือกรายการจองที่ต้องการจากรายการของฉัน');
      return;
    }
    if (intent == 'meeting.cancel') {
      await _confirmCancel(matches.single);
    } else {
      await _editBooking(matches.single, assistantDraft: draft);
    }
  }

  bool _applyAssistantTimes(Map<String, String> draft) {
    final start = DateTime.tryParse(
      "${draft['date']}T${draft['startTime']}:00",
    );
    final end = DateTime.tryParse("${draft['date']}T${draft['endTime']}:00");
    if (start == null || end == null || !end.isAfter(start)) return false;
    _startDate = _date(start);
    _endDate = _date(end);
    _startTime = TimeOfDay.fromDateTime(start);
    _endTime = TimeOfDay.fromDateTime(end);
    return true;
  }

  Future<void> _loadBookings() async {
    final result = await _repository.list(
      dateFrom: DateTime.now(),
      dateTo: DateTime.now().add(const Duration(days: 90)),
      page: _page,
      pageSize: _pageSize,
      mine: _myBookingsOnly,
    );
    if (!mounted) return;
    setState(() {
      _bookings = _sortBookings(_maps(result['items']));
      _total = _int(result['total']) ?? 0;
    });
  }

  Future<void> _toggleMyBookings() async {
    setState(() {
      _myBookingsOnly = !_myBookingsOnly;
      _page = 1;
      _loading = true;
    });
    try {
      await _loadBookings();
    } catch (error) {
      _showError(error, 'โหลดการจองของฉันไม่สำเร็จ');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadRoomScheduleBookings() async {
    if (_roomScheduleLoading) return;
    setState(() => _roomScheduleLoading = true);
    try {
      final items = <Map<String, dynamic>>[];
      var page = 1;
      var total = 0;
      do {
        final result = await _repository.list(
          dateFrom: DateTime.now(),
          dateTo: DateTime.now().add(const Duration(days: 365)),
          page: page,
          pageSize: 100,
        );
        final pageItems = _maps(result['items']);
        if (pageItems.isEmpty) break;
        items.addAll(pageItems);
        total = _int(result['total']) ?? items.length;
        page++;
      } while (items.length < total);
      if (!mounted) return;
      setState(() => _roomScheduleBookings = _sortBookings(items));
    } catch (error) {
      _showError(error, 'โหลดตารางการจองตามห้องประชุมไม่สำเร็จ');
    } finally {
      if (mounted) setState(() => _roomScheduleLoading = false);
    }
  }

  Future<void> _refreshAfterLocationFilterChanged() async {
    if (_searchMode == 'ROOM') {
      await _loadRoomScheduleBookings();
    } else {
      await _searchAvailableRooms();
    }
  }

  List<Map<String, dynamic>> get _filteredRooms => _rooms.where((room) {
    if (_branchId != null && _int(room['branchId']) != _branchId) return false;
    if (_buildingId != null && _int(room['buildingId']) != _buildingId) {
      return false;
    }
    if (_floorId != null && _int(room['floorId']) != _floorId) return false;
    return true;
  }).toList();

  List<Map<String, dynamic>> get _filteredBuildings => _buildings
      .where(
        (building) =>
            _branchId == null || _int(building['branchId']) == _branchId,
      )
      .toList();

  List<Map<String, dynamic>> get _filteredFloors => _floors
      .where(
        (floor) =>
            _buildingId == null || _int(floor['buildingId']) == _buildingId,
      )
      .toList();

  String get _selectedDateLabel => _multipleDays
      ? '${_formatDate(_startDate)} - ${_formatDate(_endDate)}'
      : _formatDate(_startDate);

  List<Map<String, String>> _slotPayload() {
    final result = <Map<String, String>>[];
    final lastDate = _multipleDays ? _endDate : _startDate;
    for (
      var date = _date(_startDate);
      !date.isAfter(_date(lastDate));
      date = date.add(const Duration(days: 1))
    ) {
      result.add({
        'startDateTime': _combine(date, _startTime).toIso8601String(),
        'endDateTime': _combine(date, _endTime).toIso8601String(),
      });
    }
    return result;
  }

  String? _timeValidation({bool validateStartTime = true}) {
    final startError = validateStartTime ? _startTimeValidation() : null;
    if (startError != null) return startError;
    final start = _startTime.hour * 60 + _startTime.minute;
    final end = _endTime.hour * 60 + _endTime.minute;
    if (end <= start) return 'เวลาสิ้นสุดต้องมากกว่าเวลาเริ่ม';
    if (_multipleDays && _endDate.isBefore(_startDate)) {
      return 'วันที่สิ้นสุดต้องไม่น้อยกว่าวันที่เริ่ม';
    }
    return null;
  }

  String? _startTimeValidation() {
    final now = DateTime.now();
    if (_date(_startDate) == _date(now) &&
        _combine(_startDate, _startTime).isBefore(now)) {
      return 'เวลาเริ่มต้องไม่น้อยกว่าเวลาปัจจุบัน';
    }
    return null;
  }

  Future<void> _searchAvailableRooms({int? roomId}) async {
    final timeError = _timeValidation(validateStartTime: false);
    if (timeError != null) {
      _showMessage(timeError, error: true);
      return;
    }
    setState(() => _searching = true);
    try {
      final result = await _repository.availability(
        slots: _slotPayload(),
        roomId: roomId,
        branchId: _branchId,
        buildingId: _buildingId,
        floorId: _floorId,
        attendeeCount: int.tryParse(_attendeeCount.text.trim()),
        excludeBookingId: _editingId,
      );
      if (!mounted) return;
      setState(() => _availableRooms = result);
    } catch (error) {
      _showError(error, 'ตรวจสอบห้องว่างไม่สำเร็จ');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _selectCalendarDate(DateTime value) async {
    final selected = _date(value);
    var rangeComplete = false;
    setState(() {
      if (!_multipleDays) {
        _startDate = selected;
        _endDate = selected;
      } else if (!_awaitingRangeEnd) {
        _startDate = selected;
        _endDate = selected;
        _awaitingRangeEnd = true;
      } else {
        if (selected.isBefore(_startDate)) {
          _startDate = selected;
          _endDate = selected;
        } else {
          _endDate = selected;
        }
        _awaitingRangeEnd = false;
      }
      rangeComplete = !_multipleDays || !_awaitingRangeEnd;
      _availableRooms = [];
    });
    if (!rangeComplete || _timeValidation(validateStartTime: false) != null) {
      return;
    }
    if (_searchMode == 'ROOM' && _selectedRoomId == null) return;
    await _searchAvailableRooms(
      roomId: _searchMode == 'ROOM' ? _selectedRoomId : null,
    );
  }

  Future<void> _pickTime({required bool start}) async {
    final current = start ? _startTime : _endTime;
    final preset = workspaceThemeController.value;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    final value = await showTimePicker(
      context: context,
      initialTime: current,
      helpText: start
          ? 'เลือกเวลาเริ่ม\nประเภทเวลาที่จอง: เวลาเริ่ม'
          : 'เริ่ม ${_formatTime(_startTime)}  |  สิ้นสุด\nประเภทเวลาที่จอง: เวลาสิ้นสุด',
      initialEntryMode: TimePickerEntryMode.dial,
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(
            primary: preset.primary,
            surface: LaooColors.white,
          ),
          timePickerTheme: TimePickerThemeData(
            backgroundColor: LaooColors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(LaooRadius.xs),
              side: BorderSide.none,
            ),
            padding: const EdgeInsets.all(LaooLayout.cardPadding),
            entryModeIconColor: preset.primary,
            helpTextStyle: LaooTypography.popupTitleStyle,
            hourMinuteShape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(LaooRadius.xs),
              side: const BorderSide(color: LaooColors.border),
            ),
            dayPeriodBorderSide: const BorderSide(color: LaooColors.border),
            dayPeriodShape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(LaooRadius.xs),
              side: const BorderSide(color: LaooColors.border),
            ),
            cancelButtonStyle: TextButton.styleFrom(
              foregroundColor: preset.primary,
              minimumSize: const Size(64, LaooTypography.buttonHeight),
              side: BorderSide(color: preset.primary),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LaooRadius.xs),
              ),
            ),
            confirmButtonStyle: TextButton.styleFrom(
              foregroundColor: onPrimary,
              backgroundColor: preset.primary,
              minimumSize: const Size(64, LaooTypography.buttonHeight),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LaooRadius.xs),
              ),
            ),
          ),
          textButtonTheme: TextButtonThemeData(
            style: TextButton.styleFrom(
              foregroundColor: preset.primary,
              minimumSize: const Size(64, LaooTypography.buttonHeight),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LaooRadius.xs),
              ),
            ),
          ),
        ),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: Stack(children: [child!]),
        ),
      ),
    );
    if (value == null || !mounted) return;
    setState(() {
      if (start) {
        _startTime = value;
      } else {
        _endTime = value;
      }
      _availableRooms = [];
      _timeError = _timeValidation();
    });
    if (start) {
      final startError = _startTimeValidation();
      if (startError != null) {
        _showMessage(startError, error: true);
        return;
      }
    }
    _showMessage(
      start
          ? 'เลือกเวลาเริ่มแล้ว กรุณาเลือกเวลาสิ้นสุด'
          : 'กำหนดช่วงเวลาเรียบร้อยแล้ว',
    );
    if (start && mounted) {
      await _pickTime(start: false);
    } else if (!start && _timeError == null && mounted) {
      await _searchAvailableRooms(
        roomId: _searchMode == 'ROOM' ? _selectedRoomId : null,
      );
    } else if (!start && _timeError != null) {
      _showMessage(_timeError!, error: true);
    }
  }

  // ignore: unused_element
  Future<void> _pickTimeRange() async {
    var start = _startTime;
    var end = _endTime;
    final result = await showDialog<List<TimeOfDay>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => MeetingPopup(
          scrollable: true,
          title: const MeetingPopupTitle(
            icon: Icons.schedule,
            text: 'กำหนดเวลา',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _timeField(
                label: 'เวลาเริ่ม *',
                value: start,
                onTap: () async {
                  final value = await showTimePicker(
                    context: context,
                    initialTime: start,
                    initialEntryMode: TimePickerEntryMode.dial,
                    builder: meetingPickerBuilder,
                  );
                  if (value != null) refresh(() => start = value);
                },
              ),
              const SizedBox(height: 8),
              _timeField(
                label: 'เวลาสิ้นสุด *',
                value: end,
                onTap: () async {
                  final value = await showTimePicker(
                    context: context,
                    initialTime: end,
                    initialEntryMode: TimePickerEntryMode.dial,
                    builder: meetingPickerBuilder,
                  );
                  if (value != null) refresh(() => end = value);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, [start, end]),
              child: const Text('ตกลง'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _startTime = result[0];
      _endTime = result[1];
      _availableRooms = [];
    });
  }

  void _selectRoom(Map<String, dynamic> room) {
    setState(() {
      _selectedRoomId = _int(room['roomId']);
      _branchId = _int(room['branchId']);
      _buildingId = _int(room['buildingId']);
      _floorId = _int(room['floorId']);
    });
  }

  Future<void> _openBookingDialog(Map<String, dynamic> room) async {
    _selectRoom(room);
    await _showBookingDialog();
  }

  Future<void> _startBookingFromCalendar(DateTime date, int? roomId) async {
    final selectedDate = _date(date);
    Map<String, dynamic>? room;
    if (roomId != null) {
      for (final item in _rooms) {
        if (_int(item['roomId']) == roomId) {
          room = item;
          break;
        }
      }
    }
    setState(() {
      _workspaceMode = 'BOOKING';
      _startDate = selectedDate;
      _endDate = selectedDate;
      _multipleDays = false;
      _awaitingRangeEnd = false;
      _availableRooms = [];
      if (room != null) {
        _selectedRoomId = roomId;
        _branchId = _int(room['branchId']);
        _buildingId = _int(room['buildingId']);
        _floorId = _int(room['floorId']);
      }
    });
    await _searchAvailableRooms(roomId: roomId);
    if (!mounted || room == null) return;
    await _showBookingDialog();
  }

  Future<void> _showBookingDialog({VoidCallback? onCancelled}) async {
    if (_selectedRoom == null) return;
    final preset = workspaceThemeController.value;
    var saved = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => Dialog(
          backgroundColor: LaooColors.white,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(LaooLayout.dialogInsetPadding),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LaooRadius.xs),
            side: BorderSide.none,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900, maxHeight: 820),
            child: Padding(
              padding: const EdgeInsets.all(LaooLayout.cardPadding),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        _editingId == null
                            ? Icons.add_task
                            : Icons.edit_calendar_outlined,
                        color: preset.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _editingId == null
                              ? 'จองห้องประชุม'
                              : 'แก้ไขการจองห้องประชุม',
                          style: LaooTypography.popupTitleStyle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Divider(height: 1, color: LaooColors.border),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Theme(
                        data: Theme.of(context).copyWith(
                          inputDecorationTheme: InputDecorationTheme(
                            filled: true,
                            fillColor: LaooColors.white,
                            labelStyle: TextStyle(color: preset.primary),
                            floatingLabelStyle: TextStyle(
                              color: preset.primary,
                              fontSize:
                                  LaooTypography.materialFloatingLabelSource,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                LaooRadius.xs,
                              ),
                              borderSide: const BorderSide(
                                color: LaooColors.border,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                LaooRadius.xs,
                              ),
                              borderSide: const BorderSide(
                                color: LaooColors.border,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                LaooRadius.xs,
                              ),
                              borderSide: BorderSide(
                                color: preset.primary,
                                width: 1.25,
                              ),
                            ),
                            errorBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                LaooRadius.xs,
                              ),
                              borderSide: BorderSide(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                            focusedErrorBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                LaooRadius.xs,
                              ),
                              borderSide: BorderSide(
                                color: Theme.of(context).colorScheme.error,
                                width: 1.25,
                              ),
                            ),
                          ),
                        ),
                        child: _bookingForm(preset, refresh),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1, color: LaooColors.border),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: preset.primary,
                          minimumSize: const Size(96, 48),
                          side: BorderSide(color: preset.primary),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(LaooRadius.xs),
                          ),
                        ),
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop(dialogContext),
                        child: const Text('ยกเลิก'),
                      ),
                      const SizedBox(width: 8),
                      if ((_editingId == null && _actions['create'] == true) ||
                          _editingId != null ||
                          _repository.adminRoomIds.contains(_selectedRoomId))
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: preset.primary,
                            foregroundColor: Theme.of(
                              context,
                            ).colorScheme.onPrimary,
                            minimumSize: const Size(110, 48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                LaooRadius.xs,
                              ),
                            ),
                          ),
                          onPressed: _saving
                              ? null
                              : () async {
                                  refresh(() => _saving = true);
                                  final success = await _save();
                                  if (!dialogContext.mounted) return;
                                  refresh(() => _saving = false);
                                  if (success) {
                                    saved = true;
                                    Navigator.pop(dialogContext);
                                  }
                                },
                          icon: const Icon(Icons.save_outlined),
                          label: Text(_saving ? 'กำลังบันทึก...' : 'บันทึก'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!saved && mounted) {
      if (onCancelled != null) {
        onCancelled();
      } else {
        _resetForm();
      }
    }
  }

  Map<String, dynamic>? get _selectedRoom {
    for (final room in _rooms) {
      if (_int(room['roomId']) == _selectedRoomId) return room;
    }
    return null;
  }

  Map<String, dynamic>? get _selectedAvailability {
    for (final room in _availableRooms) {
      if (_int(room['roomId']) == _selectedRoomId) return room;
    }
    return null;
  }

  Future<void> _loadTrainingOptions() async {
    if (_trainingOptionsLoading ||
        (_trainingTypesAvailable && _trainingInstructorsAvailable)) {
      return;
    }
    _trainingOptionsLoading = true;
    try {
      await Future.wait([
        _repository
            .trainingTypes()
            .then((items) {
              _trainingTypes = items;
              _trainingTypesAvailable = true;
            })
            .catchError((Object error) {
              if (error is! ApiException || !error.isForbidden) {
                _showError(error, 'ไม่สามารถโหลดประเภทการอบรมได้');
              }
            }),
        _repository
            .trainingInstructors()
            .then((items) {
              _trainingInstructors = items;
              _trainingInstructorsAvailable = true;
            })
            .catchError((Object error) {
              if (error is! ApiException || !error.isForbidden) {
                _showError(error, 'ไม่สามารถโหลดวิทยากรได้');
              }
            }),
      ]);
    } finally {
      _trainingOptionsLoading = false;
    }
  }

  Future<bool> _save() async {
    final subject = _subject.text.trim();
    final attendee = int.tryParse(_attendeeCount.text.trim());
    setState(() {
      _subjectError = subject.isEmpty ? 'กรุณาระบุหัวข้อประชุม' : null;
      _attendeeError = attendee == null || attendee <= 0
          ? 'กรุณาระบุจำนวนผู้เข้าร่วมมากกว่า 0'
          : null;
    });
    if (_subjectError != null || _attendeeError != null) return false;
    if (_selectedRoomId == null) {
      _showMessage('กรุณาเลือกห้องประชุม', error: true);
      return false;
    }
    final timeError = _timeValidation();
    if (timeError != null) {
      _showMessage(timeError, error: true);
      return false;
    }
    await _searchAvailableRooms(roomId: _selectedRoomId);
    final availability = _selectedAvailability;
    if (availability == null || availability['isAvailable'] != true) {
      _showMessage(
        availability?['unavailableReason']?.toString() ??
            'ห้องไม่ว่างในช่วงเวลาที่เลือก',
        error: true,
      );
      return false;
    }
    setState(() => _saving = true);
    try {
      final savedRoomId = _selectedRoomId;
      final result = await _repository.save(
        {
          'roomId': _selectedRoomId,
          'activityTypeCode': _activityTypeCode,
          'trainingTypeId': _activityTypeCode == 'TRAINING'
              ? _trainingTypeId
              : null,
          'trainingInstructorId': _activityTypeCode == 'TRAINING'
              ? _trainingInstructorId
              : null,
          'subject': subject,
          'description': _description.text.trim(),
          'attendeeCount': attendee,
          'slots': _slotPayload(),
          'remark': _remark.text.trim(),
        },
        id: _editingId,
        assistant: _assistantConfirmation,
      );
      final status = result['status'] == 'APPROVED'
          ? 'อนุมัติอัตโนมัติแล้ว'
          : 'ส่งคำขออนุมัติแล้ว';
      _showMessage('บันทึกการจองสำเร็จ ($status)');
      _resetForm(keepSchedule: true);
      if (_searchMode == 'ROOM') {
        setState(() {
          _selectedRoomId = savedRoomId;
          _roomBookingCalendarVisible = false;
        });
        await Future.wait([_loadBookings(), _loadRoomScheduleBookings()]);
      } else {
        await Future.wait([_loadBookings(), _searchAvailableRooms()]);
      }
      return true;
    } catch (error) {
      _showError(error, 'บันทึกการจองไม่สำเร็จ');
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editBooking(
    Map<String, dynamic> item, {
    Map<String, String>? assistantDraft,
  }) async {
    final id = _int(item['bookingId']);
    if (id == null) return;
    final previousRoomId = _selectedRoomId;
    final previousStartDate = _startDate;
    final previousEndDate = _endDate;
    final previousMultipleDays = _multipleDays;
    final previousAwaitingRangeEnd = _awaitingRangeEnd;
    final previousStartTime = _startTime;
    final previousEndTime = _endTime;
    final previousAttendeeCount = _attendeeCount.text;
    try {
      final data = await _repository.get(id);
      final booking = Map<String, dynamic>.from(data['booking'] as Map);
      final slots = _maps(data['slots']);
      if (slots.isEmpty || !mounted) return;
      final first = DateTime.parse('${slots.first['startDateTime']}');
      final last = DateTime.parse('${slots.last['endDateTime']}');
      _editingId = id;
      _selectedRoomId = _int(booking['roomId']);
      _activityTypeCode = booking['activityTypeCode']?.toString() == 'TRAINING'
          ? 'TRAINING'
          : 'MEETING';
      _trainingTypeId = _int(booking['trainingTypeId']);
      _trainingInstructorId = _int(booking['trainingInstructorId']);
      _subject.text = booking['subject']?.toString() ?? '';
      _description.text = booking['description']?.toString() ?? '';
      _attendeeCount.text = '${booking['attendeeCount'] ?? 1}';
      _remark.text = booking['remark']?.toString() ?? '';
      _startDate = _date(first);
      _endDate = _date(last);
      _multipleDays = slots.length > 1;
      _awaitingRangeEnd = false;
      _startTime = TimeOfDay(hour: first.hour, minute: first.minute);
      _endTime = TimeOfDay(hour: last.hour, minute: last.minute);
      if (assistantDraft != null && slots.length == 1) {
        _applyAssistantTimes(assistantDraft);
      }
      if (_activityTypeCode == 'TRAINING') await _loadTrainingOptions();
      await _showBookingDialog(
        onCancelled: () => setState(() {
          _editingId = null;
          _selectedRoomId = previousRoomId;
          _startDate = previousStartDate;
          _endDate = previousEndDate;
          _multipleDays = previousMultipleDays;
          _awaitingRangeEnd = previousAwaitingRangeEnd;
          _startTime = previousStartTime;
          _endTime = previousEndTime;
          _attendeeCount.text = previousAttendeeCount;
          _subject.clear();
          _description.clear();
          _remark.clear();
          _subjectError = null;
          _attendeeError = null;
        }),
      );
    } catch (error) {
      _showError(error, 'โหลดรายการจองไม่สำเร็จ');
    }
  }

  Future<void> _confirmCancel(Map<String, dynamic> item) async {
    final preset = workspaceThemeController.value;
    final id = _int(item['bookingId']);
    if (id == null) return;
    var remarkText = '';
    final remark = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: LaooColors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(LaooLayout.dialogInsetPadding),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LaooRadius.xs),
          side: BorderSide.none,
        ),
        titlePadding: const EdgeInsets.all(LaooLayout.cardPadding),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: LaooLayout.cardPadding,
        ),
        actionsPadding: const EdgeInsets.all(LaooLayout.cardPadding),
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.delete_outline, color: LaooColors.error),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'ยืนยันการยกเลิกการจอง',
                    style: LaooTypography.popupTitleStyle,
                  ),
                ),
              ],
            ),
            const Divider(color: LaooColors.border),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(LaooLayout.cardPadding),
                  color: LaooColors.error.withValues(alpha: .08),
                  child: Text(
                    '${item['bookingNo'] ?? ''} - ${item['subject'] ?? ''}',
                    style: const TextStyle(color: LaooColors.textPrimary),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'ต้องการยกเลิกการจองนี้หรือไม่?\nข้อมูลที่ยกเลิกแล้วจะไม่ใช้ตรวจเวลาชน',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: remarkText,
                  maxLines: 3,
                  maxLength: 1000,
                  style: const TextStyle(
                    color: LaooColors.textPrimary,
                    fontSize: LaooTypography.inputText,
                  ),
                  decoration: InputDecoration(
                    labelText: 'หมายเหตุ',
                    floatingLabelStyle: TextStyle(color: preset.primary),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(LaooRadius.xs),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(LaooRadius.xs),
                      borderSide: const BorderSide(color: LaooColors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(LaooRadius.xs),
                      borderSide: BorderSide(color: preset.primary),
                    ),
                  ),
                  onChanged: (value) => remarkText = value,
                ),
                const Divider(color: LaooColors.border),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: preset.primary,
              minimumSize: const Size(80, LaooTypography.buttonHeight),
              visualDensity: VisualDensity.standard,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LaooRadius.xs),
              ),
            ),
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('ยกเลิก', style: TextStyle(color: preset.primary)),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: LaooColors.error,
              foregroundColor: LaooColors.white,
              minimumSize: const Size(80, LaooTypography.buttonHeight),
              visualDensity: VisualDensity.standard,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LaooRadius.xs),
              ),
            ),
            onPressed: () => Navigator.pop(dialogContext, remarkText.trim()),
            icon: const Icon(Icons.delete_outline),
            label: const Text('ยืนยัน'),
          ),
        ],
      ),
    );
    if (remark == null || !mounted) return;
    try {
      await _repository.cancel(
        id,
        remark: remark,
        assistant: _assistantConfirmation,
      );
      _showMessage('ยกเลิกรายการจองสำเร็จ');
      await Future.wait([
        _loadBookings(),
        _searchAvailableRooms(),
        if (_searchMode == 'ROOM') _loadRoomScheduleBookings(),
      ]);
    } catch (error) {
      _showError(error, 'ยกเลิกรายการจองไม่สำเร็จ');
    }
  }

  Future<void> _decideApproval(
    Map<String, dynamic> item,
    String decision,
  ) async {
    final approvalId = _int(item['approvalId']);
    if (approvalId == null) return;
    final controller = TextEditingController();
    final preset = workspaceThemeController.value;
    final approved = decision == 'APPROVED';
    final remark = await showDialog<String>(
      context: context,
      builder: (dialogContext) => MeetingPopup(
        scrollable: true,
        title: Row(
          children: [
            Icon(
              approved ? Icons.check_circle_outline : Icons.cancel_outlined,
              color: approved ? preset.primary : LaooColors.error,
            ),
            const SizedBox(width: 8),
            Text(approved ? 'ยืนยันอนุมัติ' : 'ยืนยันไม่อนุมัติ'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('เลขที่จอง: ${item['bookingNo'] ?? '-'}'),
            Text(
              'ห้องประชุม: ${item['roomCode'] ?? '-'} | ${item['roomNameTh'] ?? '-'}',
            ),
            Text('ชื่อเรื่อง: ${item['subject'] ?? '-'}'),
            Text('วันที่และเวลาประชุม: ${_bookingDateTime(item)}'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'หมายเหตุ'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('ยกเลิก', style: TextStyle(color: preset.primary)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: approved ? preset.primary : LaooColors.error,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LaooRadius.xs),
              ),
            ),
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(approved ? 'อนุมัติ' : 'ไม่อนุมัติ'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (remark == null || !mounted) return;
    try {
      await _repository.decideApproval(approvalId, decision, remark: remark);
      _showMessage(approved ? 'อนุมัติการจองสำเร็จ' : 'ไม่อนุมัติการจองสำเร็จ');
      await Future.wait([_loadBookings(), _searchAvailableRooms()]);
    } catch (error) {
      _showError(error, 'ดำเนินการอนุมัติไม่สำเร็จ');
    }
  }

  Future<void> _confirmRollback(Map<String, dynamic> item) async {
    final id = _int(item['bookingId']);
    if (id == null) return;
    final remarkController = TextEditingController();
    final preset = workspaceThemeController.value;
    final remark = await showDialog<String>(
      context: context,
      builder: (dialogContext) => MeetingPopup(
        scrollable: true,
        title: const MeetingPopupTitle(
          icon: Icons.undo,
          text: 'ยืนยันการถอยสถานะ',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'ระบบจะเปลี่ยนรายการกลับเป็นรออนุมัติ และให้ผู้อนุมัติพิจารณาใหม่',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: remarkController,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'หมายเหตุ'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              'ยกเลิก',
              style: TextStyle(color: workspaceThemeController.value.primary),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: preset.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
            ),
            onPressed: () =>
                Navigator.pop(dialogContext, remarkController.text.trim()),
            child: const Text('ถอยสถานะ'),
          ),
        ],
      ),
    );
    remarkController.dispose();
    if (remark == null) return;
    try {
      await _repository.rollback(id, remark: remark);
      _showMessage('ถอยสถานะการจองสำเร็จ');
      await Future.wait([
        _loadBookings(),
        _searchAvailableRooms(),
        if (_searchMode == 'ROOM') _loadRoomScheduleBookings(),
      ]);
    } catch (error) {
      _showError(error, 'ถอยสถานะการจองไม่สำเร็จ');
    }
  }

  // ignore: unused_element
  Future<void> _showEquipmentRequestPlan(Map<String, dynamic> item) async {
    final bookingId = _int(item['bookingId']);
    if (bookingId == null) return;
    try {
      final detail = await _equipmentRequests.booking(bookingId);
      if (!mounted) return;
      final start = DateTime.tryParse('${detail['start'] ?? ''}')?.toLocal();
      if (start == null) {
        _showMessage('ไม่พบเวลาเริ่มประชุม', error: true);
        return;
      }
      final now = DateTime.now();
      var active = detail['active'] == true;
      var cutoff =
          DateTime.tryParse('${detail['cutoff'] ?? ''}')?.toLocal() ??
          start.subtract(const Duration(hours: 1));
      if (!cutoff.isAfter(now)) {
        cutoff = now.add(const Duration(minutes: 15));
      }
      String? cutoffError;
      final primary = workspaceThemeController.value.primary;
      final screen = MediaQuery.sizeOf(context);
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, refresh) {
            final fieldBorder = OutlineInputBorder(
              borderRadius: BorderRadius.circular(LaooRadius.xs),
              borderSide: const BorderSide(color: LaooColors.border),
            );
            final focusedBorder = fieldBorder.copyWith(
              borderSide: BorderSide(color: primary),
            );

            Future<void> pickCutoff() async {
              final today = DateTime(now.year, now.month, now.day);
              final meetingDate = DateTime(start.year, start.month, start.day);
              var initialDate = DateTime(cutoff.year, cutoff.month, cutoff.day);
              if (initialDate.isBefore(today)) initialDate = today;
              if (initialDate.isAfter(meetingDate)) {
                initialDate = meetingDate;
              }
              final date = await showDatePicker(
                context: dialogContext,
                initialDate: initialDate,
                firstDate: today,
                lastDate: meetingDate,
                builder: meetingPickerBuilder,
              );
              if (date == null || !dialogContext.mounted) return;
              final time = await showTimePicker(
                context: dialogContext,
                initialTime: TimeOfDay.fromDateTime(cutoff),
                initialEntryMode: TimePickerEntryMode.dial,
                builder: meetingPickerBuilder,
              );
              if (time == null) return;
              refresh(() {
                cutoff = DateTime(
                  date.year,
                  date.month,
                  date.day,
                  time.hour,
                  time.minute,
                );
                cutoffError = null;
              });
            }

            return MeetingPopup(
              scrollable: true,
              title: const MeetingPopupTitle(
                icon: Icons.timer_outlined,
                text: 'กำหนดเวลารับคำขออุปกรณ์',
              ),
              content: SizedBox(
                width: screen.width < 540 ? screen.width - 64 : 460,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(LaooLayout.cardPadding),
                      color: primary.withValues(alpha: .08),
                      child: Text(
                        '${detail['bookingNo'] ?? '-'} | ${detail['subject'] ?? '-'}\n'
                        '${detail['roomCode'] ?? '-'} | ${detail['roomName'] ?? '-'}\n'
                        '${_equipmentRequestDateRange(detail)}',
                        style: TextStyle(
                          color: primary,
                          fontSize: LaooTypography.inputText,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Text(
                          'เปิดรับคำขอ',
                          style: TextStyle(
                            color: LaooColors.pageCaption,
                            fontSize: LaooTypography.inputLabel,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Switch(
                          value: active,
                          activeTrackColor: primary,
                          onChanged: (value) => refresh(() => active = value),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: pickCutoff,
                      borderRadius: BorderRadius.circular(LaooRadius.xs),
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: 'เวลาปิดรับคำขอ *',
                          suffixIcon: Icon(
                            Icons.calendar_today_outlined,
                            color: primary,
                          ),
                          errorText: cutoffError,
                          border: fieldBorder,
                          enabledBorder: fieldBorder,
                          focusedBorder: focusedBorder,
                          errorBorder: fieldBorder.copyWith(
                            borderSide: const BorderSide(
                              color: LaooColors.error,
                            ),
                          ),
                          focusedErrorBorder: fieldBorder.copyWith(
                            borderSide: const BorderSide(
                              color: LaooColors.error,
                            ),
                          ),
                        ),
                        child: Text(
                          _equipmentRequestCutoffText(cutoff),
                          style: const TextStyle(
                            fontSize: LaooTypography.inputText,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'เวลาปิดรับต้องมากกว่าเวลาปัจจุบันและก่อนเวลาเริ่มประชุม',
                      style: TextStyle(
                        color: LaooColors.textSecondary,
                        fontSize: LaooTypography.inputHint,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: primary,
                    minimumSize: const Size(80, LaooTypography.buttonHeight),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(LaooRadius.xs),
                    ),
                  ),
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('ยกเลิก'),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    minimumSize: const Size(100, LaooTypography.buttonHeight),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(LaooRadius.xs),
                    ),
                  ),
                  onPressed: () async {
                    if (!cutoff.isAfter(DateTime.now()) ||
                        !cutoff.isBefore(start)) {
                      refresh(
                        () => cutoffError = 'กรุณากำหนดเวลาปิดรับให้ถูกต้อง',
                      );
                      return;
                    }
                    try {
                      await _equipmentRequests.savePlan(
                        bookingId,
                        cutoff,
                        active,
                      );
                      if (dialogContext.mounted) {
                        Navigator.pop(dialogContext, true);
                      }
                    } catch (error) {
                      _showError(error, 'บันทึกเวลารับคำขออุปกรณ์ไม่สำเร็จ');
                    }
                  },
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('บันทึก'),
                ),
              ],
            );
          },
        ),
      );
      if (saved == true && mounted) {
        _showMessage('บันทึกเวลารับคำขออุปกรณ์สำเร็จ');
      }
    } catch (error) {
      _showError(error, 'ไม่สามารถเปิดการกำหนดเวลารับคำขออุปกรณ์ได้');
    }
  }

  Future<void> _showEquipmentRequestStyled(Map<String, dynamic> item) async {
    final bookingId = _int(item['bookingId']);
    if (bookingId == null) return;
    try {
      final detail = await _equipmentRequests.booking(bookingId);
      if (!mounted) return;
      final equipmentItems = List<Map<String, dynamic>>.from(
        detail['items'] as List? ?? const [],
      );
      final requests = List<Map<String, dynamic>>.from(
        detail['requests'] as List? ?? const [],
      );
      final activeRequests = requests
          .where((request) => '${request['statusCode']}' != 'CANCELLED')
          .toList();
      final selected = <int, Map<String, dynamic>>{};
      // A saved submission is immutable; selecting here always creates a new request.
      final screen = MediaQuery.sizeOf(context);
      final primary = workspaceThemeController.value.primary;
      final canConfigurePlan = detail['canConfigurePlan'] == true;
      final start = DateTime.tryParse('${detail['start'] ?? ''}')?.toLocal();
      var planActive = detail['active'] == true;
      var cutoff =
          DateTime.tryParse('${detail['cutoff'] ?? ''}')?.toLocal() ??
          (start?.subtract(const Duration(hours: 1)) ??
              DateTime.now().add(const Duration(hours: 1)));
      if (!cutoff.isAfter(DateTime.now())) {
        cutoff = DateTime.now().add(const Duration(minutes: 15));
      }
      String? cutoffError;
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, refresh) {
            final fieldBorder = OutlineInputBorder(
              borderRadius: BorderRadius.circular(LaooRadius.xs),
              borderSide: const BorderSide(color: LaooColors.border),
            );
            final focusedBorder = fieldBorder.copyWith(
              borderSide: BorderSide(color: primary),
            );
            Future<void> pickCutoff() async {
              if (start == null) return;
              final now = DateTime.now();
              final today = DateTime(now.year, now.month, now.day);
              final meetingDate = DateTime(start.year, start.month, start.day);
              var initial = DateTime(cutoff.year, cutoff.month, cutoff.day);
              if (initial.isBefore(today)) initial = today;
              if (initial.isAfter(meetingDate)) initial = meetingDate;
              final date = await showDatePicker(
                context: dialogContext,
                initialDate: initial,
                firstDate: today,
                lastDate: meetingDate,
                builder: meetingPickerBuilder,
              );
              if (date == null || !dialogContext.mounted) return;
              final time = await showTimePicker(
                context: dialogContext,
                initialTime: TimeOfDay.fromDateTime(cutoff),
                initialEntryMode: TimePickerEntryMode.dial,
                builder: meetingPickerBuilder,
              );
              if (time == null) return;
              refresh(() {
                cutoff = DateTime(
                  date.year,
                  date.month,
                  date.day,
                  time.hour,
                  time.minute,
                );
                cutoffError = null;
              });
            }

            return MeetingPopup(
              title: Row(
                children: [
                  Icon(Icons.handyman_outlined, color: primary),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'ขออุปกรณ์เพิ่มเติม',
                      style: LaooTypography.popupTitleStyle,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: screen.width < 720 ? screen.width - 64 : 650,
                height: screen.height < 680 ? screen.height - 190 : 480,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(LaooLayout.cardPadding),
                      color: primary.withValues(alpha: .08),
                      child: Text(
                        '${detail['bookingNo'] ?? '-'} | ${detail['subject'] ?? '-'}\n${detail['roomCode'] ?? '-'} | ${detail['roomName'] ?? '-'}\n${_equipmentRequestDateRange(detail)}',
                        style: TextStyle(
                          color: primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (canConfigurePlan) ...[
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'เปิดรับคำขอ',
                              style: TextStyle(
                                color: LaooColors.pageCaption,
                                fontSize: LaooTypography.inputLabel,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Switch(
                            value: planActive,
                            activeTrackColor: primary,
                            onChanged: (value) =>
                                refresh(() => planActive = value),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      InkWell(
                        onTap: pickCutoff,
                        borderRadius: BorderRadius.circular(LaooRadius.xs),
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: 'เวลาปิดรับคำขอ *',
                            suffixIcon: Icon(
                              Icons.calendar_today_outlined,
                              color: primary,
                            ),
                            errorText: cutoffError,
                            border: fieldBorder,
                            enabledBorder: fieldBorder,
                            focusedBorder: focusedBorder,
                            errorBorder: fieldBorder.copyWith(
                              borderSide: const BorderSide(
                                color: LaooColors.error,
                              ),
                            ),
                            focusedErrorBorder: fieldBorder.copyWith(
                              borderSide: const BorderSide(
                                color: LaooColors.error,
                              ),
                            ),
                          ),
                          child: Text(
                            _equipmentRequestCutoffText(cutoff),
                            style: const TextStyle(
                              fontSize: LaooTypography.inputText,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'เวลาปิดรับต้องมากกว่าเวลาปัจจุบันและก่อนเวลาเริ่มประชุม',
                        style: TextStyle(
                          color: LaooColors.textSecondary,
                          fontSize: LaooTypography.inputHint,
                        ),
                      ),
                    ] else
                      Text(
                        'ปิดรับ: ${detail['cutoff'] == null ? '-' : _equipmentRequestCutoffText(DateTime.parse('${detail['cutoff']}').toLocal())}',
                      ),
                    if (detail['canRequest'] != true && !canConfigurePlan)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _equipmentRequestStateMessage(detail['requestState']),
                          style: TextStyle(color: Colors.red.shade700),
                        ),
                      ),
                    const SizedBox(height: 10),
                    const Divider(height: 1, color: LaooColors.border),
                    const SizedBox(height: 8),
                    Text(
                      'เลือกอุปกรณ์และระบุจำนวน',
                      style: TextStyle(
                        color: LaooColors.pageCaption,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: ListView(
                        children: [
                          ...List.generate(equipmentItems.length, (index) {
                            final equipment = equipmentItems[index];
                            final id = _int(equipment['itemId']);
                            if (id == null) return const SizedBox.shrink();
                            final line = selected[id];
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        children: [
                                          Checkbox(
                                            value: line != null,
                                            activeColor: primary,
                                            onChanged:
                                                detail['canRequest'] != true &&
                                                    !(canConfigurePlan &&
                                                        planActive)
                                                ? null
                                                : (checked) => refresh(() {
                                                    if (checked == true) {
                                                      selected[id] = {
                                                        'itemId': id,
                                                        'quantityController':
                                                            TextEditingController(
                                                              text: '1',
                                                            ),
                                                        'remarkController':
                                                            TextEditingController(),
                                                      };
                                                    } else {
                                                      selected.remove(id);
                                                    }
                                                  }),
                                          ),
                                          Expanded(
                                            child: Text(
                                              '${equipment['name'] ?? '-'} | แผนก: ${equipment['departmentName'] ?? '-'}',
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (line != null)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            left: 48,
                                            top: 4,
                                          ),
                                          child: Row(
                                            children: [
                                              SizedBox(
                                                width: 100,
                                                child: TextField(
                                                  controller:
                                                      line['quantityController']
                                                          as TextEditingController,
                                                  keyboardType:
                                                      TextInputType.number,
                                                  decoration: InputDecoration(
                                                    labelText: 'จำนวน',
                                                    isDense: true,
                                                    border: fieldBorder,
                                                    enabledBorder: fieldBorder,
                                                    focusedBorder:
                                                        focusedBorder,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: TextField(
                                                  controller:
                                                      line['remarkController']
                                                          as TextEditingController,
                                                  decoration: InputDecoration(
                                                    labelText: 'หมายเหตุ',
                                                    isDense: true,
                                                    border: fieldBorder,
                                                    enabledBorder: fieldBorder,
                                                    focusedBorder:
                                                        focusedBorder,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (index < equipmentItems.length - 1)
                                  const Divider(
                                    height: 1,
                                    color: LaooColors.border,
                                  ),
                              ],
                            );
                          }),
                          if (activeRequests.isNotEmpty) ...[
                            const Divider(height: 16, color: LaooColors.border),
                            Text(
                              'อุปกรณ์ที่แจ้งเพิ่ม',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: LaooColors.pageCaption,
                              ),
                            ),
                            ...activeRequests.map((request) {
                              final remark = '${request['remark'] ?? ''}'
                                  .trim();
                              final resultRemark =
                                  '${request['resultRemark'] ?? ''}'.trim();
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                decoration: const BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(
                                      color: LaooColors.border,
                                    ),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${request['itemName']} × ${request['quantity']} — ${request['statusCode']}'
                                      '\nผู้ขอ: ${request['requesterName'] ?? '-'}'
                                      '${remark.isEmpty ? '' : '\nหมายเหตุ: $remark'}'
                                      '${resultRemark.isEmpty ? '' : '\nผลดำเนินการ: $resultRemark'}',
                                    ),
                                    if (request['canCancel'] == true)
                                      TextButton(
                                        onPressed: () async {
                                          try {
                                            await _equipmentRequests.cancel(
                                              (request['detailId'] as num)
                                                  .toInt(),
                                            );
                                            if (dialogContext.mounted) {
                                              refresh(() {
                                                request['statusCode'] =
                                                    'CANCELLED';
                                                request['canCancel'] = false;
                                              });
                                            }
                                            _showMessage(
                                              'ยกเลิกคำขอแล้ว สามารถส่งคำขอใหม่ได้',
                                            );
                                          } catch (error) {
                                            _showError(
                                              error,
                                              'ยกเลิกคำขอไม่สำเร็จ',
                                            );
                                          }
                                        },
                                        child: const Text('ยกเลิกคำขอนี้'),
                                      ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: primary,
                    minimumSize: const Size(0, LaooTypography.buttonHeight),
                  ),
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('ยกเลิก'),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    minimumSize: const Size(0, LaooTypography.buttonHeight),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(LaooRadius.xs),
                    ),
                  ),
                  onPressed:
                      (!canConfigurePlan &&
                              (detail['canRequest'] != true ||
                                  selected.isEmpty)) ||
                          (canConfigurePlan &&
                              !planActive &&
                              selected.isNotEmpty)
                      ? null
                      : () async {
                          if (canConfigurePlan) {
                            if (start == null ||
                                !cutoff.isAfter(DateTime.now()) ||
                                !cutoff.isBefore(start)) {
                              refresh(
                                () => cutoffError =
                                    'กรุณากำหนดเวลาปิดรับให้ถูกต้อง',
                              );
                              return;
                            }
                            try {
                              await _equipmentRequests.savePlan(
                                bookingId,
                                cutoff,
                                planActive,
                              );
                            } catch (error) {
                              _showError(
                                error,
                                'บันทึกเวลารับคำขออุปกรณ์ไม่สำเร็จ',
                              );
                              return;
                            }
                            if (!planActive || selected.isEmpty) {
                              if (dialogContext.mounted) {
                                Navigator.pop(dialogContext, true);
                              }
                              _showMessage('บันทึกเวลารับคำขออุปกรณ์สำเร็จ');
                              return;
                            }
                          }
                          final lines = selected.values
                              .map(
                                (line) => {
                                  'itemId': line['itemId'],
                                  'quantity':
                                      num.tryParse(
                                        (line['quantityController']
                                                as TextEditingController)
                                            .text,
                                      ) ??
                                      0,
                                  'remark':
                                      (line['remarkController']
                                              as TextEditingController)
                                          .text,
                                },
                              )
                              .toList();
                          try {
                            await _equipmentRequests.save(bookingId, lines);
                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext, true);
                            }
                            _showMessage('ส่งคำขออุปกรณ์เพิ่มเติมแล้ว');
                          } catch (error) {
                            _showError(error, 'ส่งคำขออุปกรณ์ไม่สำเร็จ');
                          }
                        },
                  icon: const Icon(Icons.send_outlined),
                  label: Text(
                    canConfigurePlan && selected.isEmpty
                        ? 'บันทึก'
                        : canConfigurePlan
                        ? 'บันทึกและส่งคำขอ'
                        : 'ส่งคำขอ',
                  ),
                ),
              ],
            );
          },
        ),
      );
      return;
    } catch (error) {
      _showError(error, 'ไม่สามารถเปิดคำขออุปกรณ์ได้');
    }
  }

  String _equipmentRequestDateRange(Map<String, dynamic> detail) {
    final start = DateTime.tryParse('${detail['start'] ?? ''}')?.toLocal();
    final end = DateTime.tryParse('${detail['end'] ?? ''}')?.toLocal();
    if (start == null || end == null) return '-';
    String date(DateTime value) =>
        '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';
    String time(DateTime value) =>
        '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
    return '${date(start)} ${time(start)} - ${date(end)} ${time(end)}';
  }

  String _equipmentRequestCutoffText(DateTime value) =>
      '${_formatDate(value)} ${_two(value.hour)}:${_two(value.minute)}';

  String _equipmentRequestStateMessage(Object? state) => switch ('$state') {
    'CUTOFF_NOT_CONFIGURED' => 'ยังไม่ได้กำหนดเวลาปิดรับคำขออุปกรณ์เพิ่มเติม',
    'CUTOFF_DISABLED' => 'ปิดรับคำขออุปกรณ์เพิ่มเติมแล้ว',
    'CUTOFF_EXPIRED' => 'เกินเวลาปิดรับคำขออุปกรณ์เพิ่มเติม',
    'MEETING_STARTED' => 'เริ่มประชุมแล้ว จึงไม่สามารถขออุปกรณ์เพิ่มเติมได้',
    'BOOKING_NOT_APPROVED' => 'รายการจองยังไม่ได้รับการอนุมัติ',
    'NO_PERMISSION' => 'ผู้ใช้ไม่มีสิทธิ์ขออุปกรณ์เพิ่มเติมสำหรับรายการนี้',
    _ => 'ไม่สามารถส่งคำขออุปกรณ์เพิ่มเติมได้',
  };

  // Legacy implementation kept temporarily for reference while the new popup
  // is validated in the booking flow.
  // ignore: unused_element
  Future<void> _showEquipmentRequest(Map<String, dynamic> item) async {
    final bookingId = _int(item['bookingId']);
    if (bookingId == null) return;
    try {
      final detail = await _equipmentRequests.booking(bookingId);
      if (!mounted) return;
      final items = List<Map<String, dynamic>>.from(
        detail['items'] as List? ?? const [],
      );
      final requests = List<Map<String, dynamic>>.from(
        detail['requests'] as List? ?? const [],
      );
      final activeRequests = requests
          .where((request) => '${request['statusCode']}' != 'CANCELLED')
          .toList();
      final selected = <int, Map<String, dynamic>>{};
      for (final request in activeRequests) {
        if (request['isOwnRequest'] != true ||
            '${request['statusCode']}' != 'PENDING') {
          continue;
        }
        final itemId = _int(request['itemId']);
        if (itemId == null || selected.containsKey(itemId)) continue;
        final quantity = request['quantity'];
        final quantityText = quantity is num && quantity % 1 == 0
            ? quantity.toInt().toString()
            : '${quantity ?? 1}';
        selected[itemId] = {
          'itemId': itemId,
          'detailId': _int(request['detailId']),
          'quantityController': TextEditingController(text: quantityText),
          'remarkController': TextEditingController(
            text: '${request['remark'] ?? ''}',
          ),
        };
      }
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            backgroundColor: LaooColors.white,
            surfaceTintColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 24,
            ),
            titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
            contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(LaooRadius.xs),
            ),
            icon: Icon(
              Icons.handyman_outlined,
              color: workspaceThemeController.value.primary,
              size: 26,
            ),
            iconPadding: const EdgeInsets.only(top: 18, bottom: 0),
            scrollable: true,
            title: const Text('ขออุปกรณ์เพิ่มเติม'),
            content: SizedBox(
              width: 680,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${detail['bookingNo'] ?? ''} | ${detail['subject'] ?? ''}',
                    ),
                    const SizedBox(height: 8),
                    Text('ปิดรับ: ${detail['cutoff'] ?? '-'}'),
                    if (detail['canRequest'] != true)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'ไม่สามารถส่งคำขอได้ เนื่องจากเกินเวลาปิดรับหรือยังไม่ได้เปิดรับ',
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    const Divider(height: 24),
                    ...items.map((equipment) {
                      final id = _int(equipment['itemId'])!;
                      final line = selected[id];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          children: [
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              value: line != null,
                              title: Text('${equipment['name'] ?? ''}'),
                              subtitle: Text(
                                '${equipment['departmentName'] ?? ''}',
                              ),
                              onChanged: detail['canRequest'] != true
                                  ? null
                                  : (checked) => setDialogState(() {
                                      if (checked == true) {
                                        selected[id] = {
                                          'itemId': id,
                                          'quantity': 1,
                                          'remark': '',
                                          'quantityController':
                                              TextEditingController(text: '1'),
                                          'remarkController':
                                              TextEditingController(),
                                        };
                                      } else {
                                        selected.remove(id);
                                      }
                                    }),
                            ),
                            if (line != null)
                              Row(
                                children: [
                                  SizedBox(
                                    width: 120,
                                    child: TextField(
                                      controller:
                                          line['quantityController']
                                              as TextEditingController,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'จำนวน',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextField(
                                      controller:
                                          line['remarkController']
                                              as TextEditingController,
                                      decoration: const InputDecoration(
                                        labelText: 'หมายเหตุ',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      );
                    }),
                    if ((detail['requests'] as List? ?? const [])
                        .isNotEmpty) ...[
                      const Divider(height: 24),
                      const Text('สถานะล่าสุด'),
                      ...List<Map<String, dynamic>>.from(
                        detail['requests'] as List,
                      ).map(
                        (request) => Text(
                          '${request['itemName']} × ${request['quantity']} — ${request['statusCode']}${request['resultRemark'] == null ? '' : ' (${request['resultRemark']})'}',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('ยกเลิก'),
              ),
              FilledButton(
                onPressed: detail['canRequest'] != true || selected.isEmpty
                    ? null
                    : () async {
                        final lines = selected.values
                            .map(
                              (line) => {
                                'itemId': line['itemId'],
                                'quantity':
                                    num.tryParse(
                                      (line['quantityController']
                                              as TextEditingController)
                                          .text,
                                    ) ??
                                    0,
                                'remark':
                                    (line['remarkController']
                                            as TextEditingController)
                                        .text,
                              },
                            )
                            .toList();
                        try {
                          await _equipmentRequests.save(bookingId, lines);
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          _notify('ส่งคำขออุปกรณ์เพิ่มเติมแล้ว', false);
                        } catch (error) {
                          _notify(
                            _error(error, 'ส่งคำขออุปกรณ์ไม่สำเร็จ'),
                            true,
                          );
                        }
                      },
                child: const Text('ส่งคำขอ'),
              ),
            ],
          ),
        ),
      );
    } catch (error) {
      _notify(_error(error, 'ไม่สามารถเปิดคำขออุปกรณ์ได้'), true);
    }
  }

  Future<void> _showParticipantDialog(Map<String, dynamic> item) async {
    final bookingId = _int(item['bookingId']);
    if (bookingId == null) return;
    try {
      final saved = await showMeetingParticipantDialog(
        context,
        repository: _repository,
        bookingId: bookingId,
      );
      if (saved) _showMessage('บันทึกผู้เข้าร่วมประชุมสำเร็จ');
    } catch (error) {
      _showError(error, 'จัดการผู้เข้าร่วมประชุมไม่สำเร็จ');
    }
  }

  void _resetForm({bool keepSchedule = false}) {
    final roomId = _searchMode == 'ROOM' ? _selectedRoomId : null;
    setState(() {
      _editingId = null;
      _selectedRoomId = roomId;
      _activityTypeCode = 'MEETING';
      _trainingTypeId = null;
      _trainingInstructorId = null;
      _subject.clear();
      _description.clear();
      _remark.clear();
      _attendeeCount.text = '1';
      _subjectError = null;
      _attendeeError = null;
      _timeError = null;
      _multipleDays = false;
      _awaitingRangeEnd = false;
      if (!keepSchedule) _setInitialDateTime();
    });
  }

  void _showMessage(String value, {bool error = false}) {
    if (!mounted) return;
    _notificationTimer?.cancel();
    _notificationOverlay?.remove();
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        top: 12,
        right: 12,
        child: AutoDismissMessage(
          message: value,
          error: error,
          onClose: _dismissNotification,
        ),
      ),
    );
    _notificationOverlay = entry;
    Overlay.of(context, rootOverlay: true).insert(entry);
    _notificationTimer = Timer(companySetupController.alertDuration, () {
      if (_notificationOverlay == entry) _dismissNotification();
    });
  }

  void _dismissNotification() {
    _notificationTimer?.cancel();
    _notificationTimer = null;
    _notificationOverlay?.remove();
    _notificationOverlay = null;
  }

  void _showError(Object error, String fallback) {
    final text = error is ApiException
        ? error.description == null
              ? error.message
              : '${error.message}\n${error.description}'
        : '$fallback\n$error';
    _showMessage(text, error: true);
  }

  void _notify(String message, bool error) =>
      _showMessage(message, error: error);

  String _error(Object error, String fallback) =>
      error is ApiException && error.message.isNotEmpty
      ? error.message
      : fallback;

  @override
  Widget build(BuildContext context) {
    final preset = workspaceThemeController.value;
    return buildMeetingWorkspaceShell(
      pageTitle: _caption,
      activeMenu: widget.menuCode,
      child: Stack(
        children: [
          if (_foodPlanBookingId != null)
            Positioned.fill(
              child: MeetingFoodPlanPage(
                key: ValueKey(_foodPlanBookingId),
                bookingId: _foodPlanBookingId,
                parentCaption: _caption,
                parentMenuCode: widget.menuCode,
                onClose: () {
                  setState(() => _foodPlanBookingId = null);
                  _loadBookings().catchError((Object error) {
                    if (mounted) _showError(error, 'โหลดรายการจองไม่สำเร็จ');
                  });
                },
              ),
            )
          else
            Positioned.fill(
              child: ColoredBox(
                color: LaooColors.background,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(LaooLayout.cardMargin),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _captionCard(preset),
                      const SizedBox(height: LaooLayout.listSectionSpacing),
                      if (_loading)
                        const LinearProgressIndicator()
                      else if (_workspaceMode == 'CALENDAR')
                        MeetingRoomCalendarView(
                          repository: _repository,
                          preset: preset,
                          branches: _branches,
                          buildings: _buildings,
                          floors: _floors,
                          rooms: _rooms,
                          canCreate: _actions['create'] == true,
                          canEdit: _actions['edit'] == true,
                          onCreateBooking: _startBookingFromCalendar,
                          onEditBooking: _editBooking,
                        )
                      else if (_myBookingsOnly)
                        _bookingList(preset)
                      else ...[
                        _filterCard(preset),
                        const SizedBox(height: LaooLayout.listSectionSpacing),
                        _bookingSelector(preset),
                        const SizedBox(height: LaooLayout.listSectionSpacing),
                        _bookingList(preset),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _captionCard(WorkspaceThemePreset preset) => WorkspaceSectionCard(
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: WorkspacePageTitle(
                title: _caption,
                favoriteKey: widget.menuCode,
              ),
            ),
            if (_editingId != null)
              OutlinedButton.icon(
                onPressed: _resetForm,
                icon: const Icon(Icons.add),
                label: const Text('จองรายการใหม่'),
              ),
            if (_workspaceMode != 'CALENDAR') ...[
              if (_editingId != null) const SizedBox(width: 4),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: preset.primary,
                  backgroundColor: _myBookingsOnly
                      ? preset.primary.withValues(alpha: .1)
                      : null,
                  side: BorderSide(color: preset.primary),
                  minimumSize: const Size(0, LaooTypography.buttonHeight),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(LaooRadius.xs),
                  ),
                ),
                onPressed: _toggleMyBookings,
                icon: const Icon(Icons.person_outline),
                label: Text(_myBookingsOnly ? 'กลับหน้าจอง' : 'การจองของฉัน'),
              ),
            ],
            if (_workspaceMode == 'CALENDAR' && _actions['create'] == true)
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: preset.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  minimumSize: const Size(0, LaooTypography.buttonHeight),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(LaooRadius.xs),
                  ),
                ),
                onPressed: () {
                  setState(() => _workspaceMode = 'BOOKING');
                  if (widget.initialCalendar) {
                    _loadBookings();
                    _searchAvailableRooms();
                  }
                },
                icon: const Icon(Icons.add_task),
                label: const Text('จองห้องประชุม'),
              ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    ),
  );

  Widget _filterCard(WorkspaceThemePreset preset) => WorkspaceSectionCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Builder(
              builder: (context) {
                final selector = SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'DATE',
                      icon: const Icon(Icons.calendar_month_outlined),
                      label: const Text('ตามวันที่'),
                    ),
                    ButtonSegment(
                      value: 'ROOM',
                      icon: const Icon(Icons.meeting_room_outlined),
                      label: const Text('ตามห้องประชุม'),
                    ),
                    if (_actions['calendarView'] == true ||
                        widget.initialCalendar)
                      const ButtonSegment(
                        value: 'CALENDAR',
                        icon: Icon(Icons.calendar_month_outlined),
                        label: Text('ปฏิทินการจอง'),
                      ),
                  ],
                  selected: {
                    _workspaceMode == 'CALENDAR' ? 'CALENDAR' : _searchMode,
                  },
                  style: ButtonStyle(
                    foregroundColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.selected)
                          ? Theme.of(context).colorScheme.onPrimary
                          : preset.primary,
                    ),
                    iconColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.selected)
                          ? Theme.of(context).colorScheme.onPrimary
                          : preset.primary,
                    ),
                    backgroundColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.selected)
                          ? preset.primary
                          : LaooColors.white,
                    ),
                    side: WidgetStatePropertyAll(
                      BorderSide(color: preset.primary),
                    ),
                    shape: WidgetStatePropertyAll(
                      RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(LaooRadius.xs),
                      ),
                    ),
                  ),
                  onSelectionChanged: (value) {
                    final mode = value.first;
                    if (mode == 'CALENDAR') {
                      setState(() => _workspaceMode = 'CALENDAR');
                      return;
                    }
                    setState(() {
                      _workspaceMode = 'BOOKING';
                      _searchMode = mode;
                      _availableRooms = [];
                      _selectedRoomId = null;
                      _roomBookingCalendarVisible = false;
                    });
                    if (mode == 'ROOM') _loadRoomScheduleBookings();
                    if (mode == 'DATE') _searchAvailableRooms();
                  },
                );
                if (MediaQuery.sizeOf(context).width < 600) {
                  return SizedBox(
                    width: MediaQuery.sizeOf(context).width - 40,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: selector,
                    ),
                  );
                }
                return selector;
              },
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('หลายวัน'),
                const SizedBox(width: 4),
                Switch(
                  value: _multipleDays,
                  activeTrackColor: preset.primary,
                  onChanged: (value) => setState(() {
                    _multipleDays = value;
                    _awaitingRangeEnd = false;
                    if (!value) _endDate = _startDate;
                    _availableRooms = [];
                  }),
                ),
              ],
            ),
            _dropdown(
              width: 140,
              label: 'สาขา',
              value: _branchId,
              items: _branches,
              idKey: 'branchId',
              nameKey: 'nameTh',
              onChanged: (value) {
                setState(() {
                  _branchId = value;
                  _buildingId = null;
                  _floorId = null;
                  _selectedRoomId = null;
                  _availableRooms = [];
                  _roomBookingCalendarVisible = false;
                });
                _refreshAfterLocationFilterChanged();
              },
            ),
            _dropdown(
              width: 140,
              label: 'อาคาร',
              value: _buildingId,
              items: _filteredBuildings,
              idKey: 'buildingId',
              nameKey: 'nameTh',
              onChanged: (value) {
                setState(() {
                  _buildingId = value;
                  _floorId = null;
                  _selectedRoomId = null;
                  _availableRooms = [];
                  _roomBookingCalendarVisible = false;
                });
                _refreshAfterLocationFilterChanged();
              },
            ),
            _dropdown(
              width: 110,
              label: 'ชั้น',
              value: _floorId,
              items: _filteredFloors,
              idKey: 'floorId',
              nameKey: 'nameTh',
              onChanged: (value) {
                setState(() {
                  _floorId = value;
                  _selectedRoomId = null;
                  _availableRooms = [];
                  _roomBookingCalendarVisible = false;
                });
                _refreshAfterLocationFilterChanged();
              },
            ),
            SizedBox(
              width: MediaQuery.sizeOf(context).width < 600
                  ? MediaQuery.sizeOf(context).width - 40
                  : 100,
              child: TextField(
                controller: _attendeeCount,
                keyboardType: TextInputType.number,
                style: const TextStyle(fontSize: LaooTypography.inputText),
                decoration: InputDecoration(
                  labelText: 'จำนวนผู้ใช้ *',
                  errorText: _attendeeError,
                ),
                onChanged: (_) => setState(() => _availableRooms = []),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _bookingSelector(WorkspaceThemePreset preset) {
    if (_searchMode == 'ROOM') return _roomScheduleSelector(preset);
    return WorkspaceSectionCard(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 900;
          final calendarSearch = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sectionTitle(
                Icons.calendar_month_outlined,
                'เลือกวันที่',
                preset,
              ),
              const Divider(color: LaooColors.border),
              _dateTimeSearchPanel(preset),
              const SizedBox(height: 8),
              _styledCalendar(preset),
            ],
          );
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                calendarSearch,
                const SizedBox(height: 8),
                _roomResultPanel(preset),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 380, child: calendarSearch),
              const SizedBox(width: 8),
              Expanded(child: _roomResultPanel(preset)),
            ],
          );
        },
      ),
    );
  }

  Widget _roomScheduleSelector(
    WorkspaceThemePreset preset,
  ) => WorkspaceSectionCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(
          Icons.meeting_room_outlined,
          'รายการห้องประชุมและการจอง',
          preset,
        ),
        const Divider(color: LaooColors.border),
        if (_roomBookingCalendarVisible) ...[
          LayoutBuilder(
            builder: (context, constraints) {
              final calendarSearch = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _sectionTitle(
                          Icons.calendar_month_outlined,
                          'เลือกวันที่และเวลา',
                          preset,
                        ),
                      ),
                      IconButton(
                        tooltip: 'ซ่อนปฏิทิน',
                        color: preset.primary,
                        onPressed: () =>
                            setState(() => _roomBookingCalendarVisible = false),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const Divider(color: LaooColors.border),
                  _dateTimeSearchPanel(preset),
                  const SizedBox(height: 8),
                  _styledCalendar(preset),
                ],
              );
              if (constraints.maxWidth < 900) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    calendarSearch,
                    const SizedBox(height: 8),
                    _roomResultPanel(preset),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 380, child: calendarSearch),
                  const SizedBox(width: 8),
                  Expanded(child: _roomResultPanel(preset)),
                ],
              );
            },
          ),
          const Divider(color: LaooColors.border),
        ],
        if (_roomScheduleLoading)
          const LinearProgressIndicator()
        else if (_filteredRooms.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('ไม่พบห้องประชุมตามตัวกรอง')),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _filteredRooms.length,
            separatorBuilder: (_, _) => const Padding(
              padding: EdgeInsets.symmetric(vertical: 3),
              child: Divider(color: LaooColors.border, height: 1, thickness: 1),
            ),
            itemBuilder: (context, index) =>
                _roomScheduleCard(_filteredRooms[index], preset),
          ),
      ],
    ),
  );

  Widget _roomScheduleCard(
    Map<String, dynamic> room,
    WorkspaceThemePreset preset,
  ) {
    final roomId = _int(room['roomId']);
    final schedules = _roomBookingsForSchedule(roomId);
    return Card(
      margin: EdgeInsets.zero,
      color: LaooColors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LaooRadius.xs),
        side: BorderSide.none,
      ),
      child: Padding(
        padding: const EdgeInsets.all(LaooLayout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _roomImage(room['roomImageUrl']?.toString()),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${room['roomCode'] ?? room['code'] ?? ''} | ${room['roomNameTh'] ?? room['nameTh'] ?? ''}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${room['branchName'] ?? '-'} | ${room['buildingName'] ?? '-'} | ${room['floorName'] ?? '-'} | ความจุ ${room['capacity'] ?? '-'} คน',
                        style: TextStyle(
                          color: preset.primary,
                          fontSize: LaooTypography.inputText,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (_actions['create'] == true ||
                    _repository.adminRoomIds.contains(roomId))
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: preset.primary,
                      foregroundColor: Theme.of(context).colorScheme.onPrimary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(LaooRadius.xs),
                      ),
                    ),
                    onPressed: () => _openBookingDialog(room),
                    icon: const Icon(Icons.add),
                    label: const Text('จอง'),
                  ),
              ],
            ),
            if (schedules.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text('ยังไม่มีรายการจองที่ยังไม่ผ่าน'),
              )
            else
              ...schedules.map(
                (booking) => _roomScheduleBookingRow(booking, preset),
              ),
          ],
        ),
      ),
    );
  }

  Widget _roomScheduleBookingRow(
    Map<String, dynamic> booking,
    WorkspaceThemePreset preset,
  ) => Container(
    padding: const EdgeInsets.symmetric(vertical: 8),
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: LaooColors.border, width: .5)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.schedule_outlined, size: 18, color: preset.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: preset.primary.withValues(alpha: .10),
                          borderRadius: BorderRadius.circular(LaooRadius.xs),
                        ),
                        child: Text(
                          booking['activityTypeCode'] == 'TRAINING'
                              ? 'อบรม'
                              : 'ประชุม',
                          style: TextStyle(
                            color: preset.primary,
                            fontSize: LaooTypography.inputHint,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${_bookingDateTime(booking)} | ${booking['subject'] ?? '-'}',
                          style: const TextStyle(
                            fontSize: LaooTypography.inputText,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          'ผู้จอง: ${booking['requesterName'] ?? '-'} | เลขที่ ${booking['bookingNo'] ?? '-'}',
                          style: const TextStyle(
                            color: LaooColors.textSecondary,
                            fontSize: LaooTypography.inputHint,
                          ),
                        ),
                      ),
                      _bookingActions(booking, preset),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _status(booking['status']?.toString(), preset),
          ],
        ),
      ],
    ),
  );

  List<Map<String, dynamic>> _roomBookingsForSchedule(int? roomId) =>
      _sortBookings(
        _roomScheduleBookings
            .where((booking) => _int(booking['roomId']) == roomId)
            .toList(),
      );

  List<Map<String, dynamic>> _sortBookings(List<Map<String, dynamic>> source) {
    final result = List<Map<String, dynamic>>.of(source);
    final now = DateTime.now();
    int rank(Map<String, dynamic> item) {
      if (item['status']?.toString() == 'CANCELLED') return 2;
      final start = DateTime.tryParse('${item['startDateTime'] ?? ''}');
      if (start != null && !start.isAfter(now)) return 1;
      return 0;
    }

    result.sort((left, right) {
      final rankCompare = rank(left).compareTo(rank(right));
      if (rankCompare != 0) return rankCompare;
      final leftStart = DateTime.tryParse('${left['startDateTime'] ?? ''}');
      final rightStart = DateTime.tryParse('${right['startDateTime'] ?? ''}');
      if (leftStart == null && rightStart == null) return 0;
      if (leftStart == null) return 1;
      if (rightStart == null) return -1;
      return leftStart.compareTo(rightStart);
    });
    return result;
  }

  Widget _styledCalendar(
    WorkspaceThemePreset preset, {
    ValueChanged<DateTime>? onDateChanged,
  }) {
    final baseTheme = Theme.of(context);
    final onPrimary = baseTheme.colorScheme.onPrimary;
    final today = _date(DateTime.now());
    final firstDate = today.subtract(const Duration(days: 1));
    final lastDate = today.add(const Duration(days: 730));
    final initialDate = _startDate.isBefore(firstDate)
        ? firstDate
        : (_startDate.isAfter(lastDate) ? lastDate : _date(_startDate));
    final roundedDay = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(LaooRadius.xs),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      decoration: BoxDecoration(
        color: LaooColors.white,
        borderRadius: BorderRadius.circular(LaooRadius.xs),
      ),
      child: Theme(
        data: baseTheme.copyWith(
          colorScheme: baseTheme.colorScheme.copyWith(
            primary: preset.primary,
            surface: LaooColors.white,
            onSurface: LaooColors.textPrimary,
          ),
          datePickerTheme: DatePickerThemeData(
            backgroundColor: LaooColors.white,
            surfaceTintColor: Colors.transparent,
            weekdayStyle: TextStyle(
              color: preset.primary,
              fontSize: LaooTypography.inputText,
              fontWeight: FontWeight.w700,
            ),
            dayStyle: const TextStyle(
              fontSize: LaooTypography.inputText,
              fontWeight: FontWeight.w500,
            ),
            dayForegroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) {
                return LaooColors.textSecondary.withValues(alpha: .45);
              }
              if (states.contains(WidgetState.selected)) return preset.primary;
              return LaooColors.textPrimary;
            }),
            dayBackgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? preset.primary.withValues(alpha: .14)
                  : Colors.transparent,
            ),
            dayOverlayColor: WidgetStatePropertyAll(
              preset.primary.withValues(alpha: .10),
            ),
            dayShape: WidgetStateProperty.resolveWith(
              (states) => RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LaooRadius.xs),
                side: states.contains(WidgetState.selected)
                    ? BorderSide(color: preset.primary, width: 1.25)
                    : BorderSide.none,
              ),
            ),
            todayForegroundColor: WidgetStatePropertyAll(preset.primary),
            todayBackgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? preset.primary.withValues(alpha: .14)
                  : Colors.transparent,
            ),
            todayBorder: BorderSide(color: preset.primary, width: 1.25),
            yearForegroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? onPrimary
                  : LaooColors.textPrimary,
            ),
            yearBackgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? preset.primary
                  : Colors.transparent,
            ),
            yearOverlayColor: WidgetStatePropertyAll(
              preset.primary.withValues(alpha: .10),
            ),
            yearShape: WidgetStatePropertyAll(roundedDay),
          ),
          iconButtonTheme: IconButtonThemeData(
            style: IconButton.styleFrom(foregroundColor: preset.primary),
          ),
        ),
        child: CalendarDatePicker(
          key: ValueKey(
            '${initialDate.toIso8601String()}-${_multipleDays ? 1 : 0}',
          ),
          initialDate: initialDate,
          firstDate: firstDate,
          lastDate: lastDate,
          onDateChanged: onDateChanged ?? _selectCalendarDate,
        ),
      ),
    );
  }

  Widget _dateTimeSearchPanel(WorkspaceThemePreset preset) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        padding: const EdgeInsets.all(10),
        color: preset.primary.withValues(alpha: .08),
        child: Text(
          _multipleDays
              ? 'ช่วงวันที่ ${_formatDate(_startDate)} - ${_formatDate(_endDate)}\nคลิกวันแรก แล้วคลิกวันสุดท้าย'
              : 'วันที่ ${_formatDate(_startDate)}',
          style: TextStyle(
            color: preset.primary,
            fontSize: LaooTypography.sectionTitle,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: _timeField(
              label: 'เวลาเริ่ม *',
              value: _startTime,
              onTap: () => _pickTime(start: true),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _timeField(
              label: 'เวลาสิ้นสุด *',
              value: _endTime,
              onTap: () => _pickTime(start: false),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _roomResultPanel(WorkspaceThemePreset preset) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: _sectionTitle(
              Icons.event_available_outlined,
              'ผลการค้นหาห้องว่าง',
              preset,
            ),
          ),
          Flexible(
            child: Text(
              'วันที่เลือก: $_selectedDateLabel',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: LaooColors.textPrimary,
                fontSize: LaooTypography.sectionTitle,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      const Divider(color: LaooColors.border),
      if (_searching)
        const LinearProgressIndicator()
      else if (_availableRooms.isEmpty)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: Text('เลือกวันที่และเวลาเพื่อแสดงห้องว่าง')),
        )
      else
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _availableRooms.length,
          separatorBuilder: (_, _) => const SizedBox(height: 6),
          itemBuilder: (context, index) =>
              _roomCard(_availableRooms[index], preset, availability: true),
        ),
    ],
  );

  Widget _roomCard(
    Map<String, dynamic> room,
    WorkspaceThemePreset preset, {
    required bool availability,
  }) {
    final id = _int(room['roomId']);
    final available = !availability || room['isAvailable'] == true;
    final imageUrl = room['roomImageUrl']?.toString();
    final bookingsForSelectedDate = _sortBookings(
      _maps(room['bookingsForSelectedDate']),
    );
    return Card(
      margin: EdgeInsets.zero,
      color: LaooColors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LaooRadius.xs),
        side: BorderSide.none,
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _roomImage(imageUrl),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${room['roomCode'] ?? room['code'] ?? ''} | ${room['roomNameTh'] ?? room['nameTh'] ?? ''}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${room['branchName'] ?? '-'} | ${room['buildingName'] ?? '-'} | ${room['floorName'] ?? '-'} | ความจุ ${room['capacity'] ?? '-'} คน',
                        style: TextStyle(
                          color: preset.primary,
                          fontSize: LaooTypography.inputText,
                        ),
                      ),
                      if ('${room['facilities'] ?? ''}'.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'อุปกรณ์: ${room['facilities']}',
                          style: const TextStyle(
                            fontSize: LaooTypography.inputText,
                          ),
                        ),
                      ],
                      if (!available) ...[
                        const SizedBox(height: 4),
                        Text(
                          '${room['unavailableReason'] ?? 'ไม่ว่าง'}',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                            fontSize: LaooTypography.inputHint,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (_actions['create'] == true ||
                    _repository.adminRoomIds.contains(id))
                  OutlinedButton(
                    onPressed: () => _openBookingDialog(room),
                    child: const Text('จอง'),
                  ),
              ],
            ),
            if (availability) ...[
              const SizedBox(height: 6),
              _conflictPanel(
                id: id,
                preset: preset,
                conflicts: bookingsForSelectedDate,
                visibleConflicts: bookingsForSelectedDate,
                expanded: true,
                title: 'รายการจองวันที่เลือก',
              ),
            ],
            if (_searchMode == 'ROOM') ...[
              ..._roomBookingsForSchedule(
                id,
              ).map((booking) => _roomScheduleBookingRow(booking, preset)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _conflictPanel({
    required int? id,
    required WorkspaceThemePreset preset,
    required List<Map<String, dynamic>> conflicts,
    required List<Map<String, dynamic>> visibleConflicts,
    required bool expanded,
    String? title,
  }) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(vertical: 8),
    color: preset.primary.withValues(alpha: .05),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) ...[
          Text(
            title,
            style: const TextStyle(
              color: LaooColors.textPrimary,
              fontSize: LaooTypography.inputText,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
        ],
        if (conflicts.isEmpty) const Text('ไม่มีรายการจองในวันที่เลือก'),
        ...visibleConflicts.asMap().entries.map((entry) {
          final conflict = entry.value;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.schedule_outlined,
                      size: 16,
                      color: preset.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: preset.primary.withValues(alpha: .10),
                                  borderRadius: BorderRadius.circular(
                                    LaooRadius.xs,
                                  ),
                                ),
                                child: Text(
                                  conflict['activityTypeCode'] == 'TRAINING'
                                      ? 'อบรม'
                                      : 'ประชุม',
                                  style: TextStyle(
                                    color: preset.primary,
                                    fontSize: LaooTypography.inputHint,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Text(
                                '${_conflictDateTime(conflict)} | ${conflict['subject'] ?? '-'}',
                                style: const TextStyle(
                                  color: LaooColors.textPrimary,
                                  fontSize: LaooTypography.inputText,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Text(
                                  'ผู้จอง: ${conflict['requesterName'] ?? '-'}',
                                  style: const TextStyle(
                                    color: LaooColors.textSecondary,
                                    fontSize: LaooTypography.inputHint,
                                  ),
                                ),
                              ),
                              _bookingActions(
                                conflict,
                                preset,
                                includeApproval: true,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (entry.key < visibleConflicts.length - 1)
                const Divider(color: LaooColors.border, height: 1),
            ],
          );
        }),
        if (conflicts.length > visibleConflicts.length)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: id == null
                  ? null
                  : () => setState(() {
                      if (expanded) {
                        _expandedConflictRooms.remove(id);
                      } else {
                        _expandedConflictRooms.add(id);
                      }
                    }),
              icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
              label: Text(
                expanded ? 'ซ่อนรายการ' : 'ดูทั้งหมด (${conflicts.length})',
              ),
            ),
          ),
      ],
    ),
  );

  Widget _bookingForm(WorkspaceThemePreset preset, StateSetter refresh) {
    final room = _selectedRoom!;
    final calendar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(Icons.calendar_month_outlined, 'เลือกวันที่', preset),
        const Divider(color: LaooColors.border),
        _styledCalendar(
          preset,
          onDateChanged: (value) {
            _selectCalendarDate(value);
            refresh(() {});
          },
        ),
      ],
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              flex: 2,
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'วันที่เลือก'),
                child: Text(
                  _formatDate(_startDate),
                  style: const TextStyle(
                    color: LaooColors.textPrimary,
                    fontSize: LaooTypography.inputText,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _timeField(
                label: 'เวลาเริ่ม *',
                value: _startTime,
                errorText: _timeError,
                onTap: () async {
                  await _pickTime(start: true);
                  refresh(() {});
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _timeField(
                label: 'เวลาสิ้นสุด *',
                value: _endTime,
                errorText: _timeError,
                onTap: () async {
                  await _pickTime(start: false);
                  refresh(() {});
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _activityTypeCode,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'ประเภทกิจกรรม *'),
          items: const [
            DropdownMenuItem(value: 'MEETING', child: Text('ประชุม')),
            DropdownMenuItem(value: 'TRAINING', child: Text('อบรม')),
          ],
          onChanged: (value) async {
            if (value == null) return;
            refresh(() {
              _activityTypeCode = value;
              if (value != 'TRAINING') {
                _trainingTypeId = null;
                _trainingInstructorId = null;
              }
            });
            if (value == 'TRAINING') {
              await _loadTrainingOptions();
              if (mounted) refresh(() {});
            }
          },
        ),
        if (_activityTypeCode == 'TRAINING') ...[
          const SizedBox(height: 12),
          if (_trainingOptionsLoading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(8),
                child: CircularProgressIndicator(),
              ),
            )
          else ...[
            if (_trainingTypesAvailable) ...[
              DropdownButtonFormField<int>(
                initialValue:
                    _trainingTypes.any(
                      (item) => _int(item['trainingTypeId']) == _trainingTypeId,
                    )
                    ? _trainingTypeId
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'ประเภทการอบรม'),
                hint: Text(
                  _trainingTypes.isEmpty
                      ? 'ไม่มีประเภทการอบรมที่ใช้งาน'
                      : 'เลือกประเภทการอบรม',
                ),
                items: [
                  for (final item in _trainingTypes)
                    if (_int(item['trainingTypeId']) case final id?)
                      DropdownMenuItem(
                        value: id,
                        child: Text(item['trainingTypeName']?.toString() ?? ''),
                      ),
                ],
                onChanged: _trainingTypes.isEmpty
                    ? null
                    : (value) => refresh(() => _trainingTypeId = value),
              ),
              const SizedBox(height: 12),
            ],
            if (_trainingInstructorsAvailable)
              DropdownButtonFormField<int>(
                initialValue:
                    _trainingInstructors.any(
                      (item) =>
                          _int(item['trainingInstructorId']) ==
                          _trainingInstructorId,
                    )
                    ? _trainingInstructorId
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'วิทยากร'),
                hint: Text(
                  _trainingInstructors.isEmpty
                      ? 'ไม่มีวิทยากรที่ใช้งาน'
                      : 'เลือกวิทยากร',
                ),
                items: [
                  for (final item in _trainingInstructors)
                    if (_int(item['trainingInstructorId']) case final id?)
                      DropdownMenuItem(
                        value: id,
                        child: Text(
                          [
                            item['trainingInstructorName']?.toString() ?? '',
                            if ((item['instituteName']?.toString() ?? '')
                                .isNotEmpty)
                              item['instituteName'].toString(),
                          ].where((text) => text.isNotEmpty).join(' | '),
                        ),
                      ),
                ],
                onChanged: _trainingInstructors.isEmpty
                    ? null
                    : (value) => refresh(() => _trainingInstructorId = value),
              ),
          ],
        ],
        const SizedBox(height: 18),
        TextField(
          controller: _subject,
          style: const TextStyle(
            color: LaooColors.textPrimary,
            fontSize: LaooTypography.inputText,
          ),
          decoration: InputDecoration(
            labelText: _activityTypeCode == 'TRAINING'
                ? 'หัวข้ออบรม *'
                : 'หัวข้อประชุม *',
            errorText: _subjectError,
          ),
          onChanged: (_) {
            if (_subjectError != null) {
              refresh(() => _subjectError = null);
            }
          },
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _attendeeCount,
          keyboardType: TextInputType.number,
          style: const TextStyle(
            color: LaooColors.textPrimary,
            fontSize: LaooTypography.inputText,
          ),
          decoration: InputDecoration(
            labelText: 'จำนวนผู้เข้าร่วม *',
            errorText: _attendeeError,
          ),
          onChanged: (_) {
            if (_attendeeError != null) {
              refresh(() => _attendeeError = null);
            }
          },
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _description,
          maxLines: 2,
          style: const TextStyle(
            color: LaooColors.textPrimary,
            fontSize: LaooTypography.inputText,
          ),
          decoration: const InputDecoration(labelText: 'รายละเอียด'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _remark,
          maxLines: 2,
          style: const TextStyle(
            color: LaooColors.textPrimary,
            fontSize: LaooTypography.inputText,
          ),
          decoration: const InputDecoration(labelText: 'หมายเหตุ'),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          color: preset.primary.withValues(alpha: .08),
          child: Text(
            '${room['code'] ?? ''} | ${room['nameTh'] ?? ''}\n'
            'รองรับสูงสุด ${room['capacity'] ?? '-'} คน\n'
            '${_formatDate(_startDate)}${_multipleDays ? ' - ${_formatDate(_endDate)}' : ''} | ${_formatTime(_startTime)} - ${_formatTime(_endTime)}',
            style: TextStyle(
              color: preset.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 700) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [calendar, const SizedBox(height: 12), details],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 320, child: calendar),
                const SizedBox(width: 16),
                Expanded(child: details),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _bookingList(WorkspaceThemePreset preset) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      WorkspaceSectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionTitle(
              Icons.list_alt_outlined,
              _myBookingsOnly ? 'รายการจองของฉัน' : 'รายการจอง',
              preset,
            ),
            const Divider(color: LaooColors.border),
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 900) {
                  return ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _bookings.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, index) =>
                        _bookingCard(_bookings[index], preset),
                  );
                }
                return _bookingTable(preset); /*
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth),
                child: DataTable(
                  headingRowColor: WidgetStatePropertyAll(
                    preset.primary.withValues(alpha: .10),
                  ),
                  headingTextStyle: TextStyle(
                    color: preset.primary,
                    fontSize: LaooTypography.tableHeader,
                    fontWeight: FontWeight.w700,
                  ),
                  dataTextStyle: const TextStyle(
                    fontSize: LaooTypography.tableBody,
                  ),
                  border: const TableBorder(
                    horizontalInside: BorderSide(
                      color: LaooColors.border,
                      width: .5,
                    ),
                  ),
                  columns: const [
                    DataColumn(
                      columnWidth: LaooDataTable.idColumnWidth,
                      headingRowAlignment: MainAxisAlignment.center,
                      label: Text('ID'),
                    ),
                    DataColumn(label: Text('Action')),
                    DataColumn(label: Text('สถานะ')),
                    DataColumn(label: Text('เลขที่จอง')),
                    DataColumn(label: Text('ห้องประชุม')),
                    DataColumn(label: Text('วันและเวลา')),
                    DataColumn(label: Text('หัวข้อ')),
                    DataColumn(label: Text('ผู้จอง')),
                    DataColumn(label: Text('จำนวน')),
                  ],
                  rows: _bookings.asMap().entries.map((entry) {
                    final item = entry.value;
                    return DataRow(
                      cells: [
                        DataCell(
                          Text('${(_page - 1) * _pageSize + entry.key + 1}'),
                        ),
                        DataCell(_bookingActions(item, preset)),
                        DataCell(_status(item['status']?.toString(), preset)),
                        DataCell(Text('${item['bookingNo'] ?? '-'}')),
                        DataCell(
                          Text('${item['roomCode']} | ${item['roomNameTh']}'),
                        ),
                        DataCell(Text(_bookingDateTime(item))),
                        DataCell(Text('${item['subject'] ?? ''}')),
                        DataCell(
                          Text(
                            '${item['requesterCode'] ?? ''}${item['requesterCode'] == null ? '' : ' | '}${item['requesterName'] ?? '-'}',
                          ),
                        ),
                        DataCell(Text('${item['attendeeCount'] ?? '-'}')),
                      ],
                    );
                  }).toList(),
                ),
              ),
            );*/
              },
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      _pagination(preset),
    ],
  );

  Widget _bookingTable(WorkspaceThemePreset preset) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        color: preset.primary.withValues(alpha: .10),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        child: Row(
          children: [
            _bookingTableHeader('สถานะ', 94),
            Expanded(flex: 2, child: _bookingTableHeader('เลขที่จอง', 0)),
            Expanded(flex: 2, child: _bookingTableHeader('ห้องประชุม', 0)),
            Expanded(flex: 2, child: _bookingTableHeader('วันและเวลา', 0)),
            SizedBox(width: 340, child: _bookingTableHeader('การดำเนินการ', 0)),
          ],
        ),
      ),
      ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: _bookings.length,
        separatorBuilder: (_, _) =>
            const Divider(height: 1, thickness: .5, color: LaooColors.border),
        itemBuilder: (context, index) =>
            _bookingTableRow(_bookings[index], preset, index),
      ),
    ],
  );

  Widget _bookingTableHeader(String text, double width) => SizedBox(
    width: width == 0 ? null : width,
    child: Text(
      text,
      style: TextStyle(
        color: workspaceThemeController.value.primary,
        fontSize: LaooTypography.tableHeader,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  Widget _bookingTableRow(
    Map<String, dynamic> item,
    WorkspaceThemePreset preset,
    int index,
  ) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 94,
              child: Row(
                children: [
                  SizedBox(
                    width: 20,
                    child: Text(
                      '${(_page - 1) * _pageSize + index + 1}',
                      style: TextStyle(color: preset.textSecondary),
                    ),
                  ),
                  Expanded(child: _status(item['status']?.toString(), preset)),
                ],
              ),
            ),
            Expanded(flex: 2, child: Text('${item['bookingNo'] ?? '-'}')),
            Expanded(
              flex: 2,
              child: Text(
                '${item['roomCode'] ?? '-'} | ${item['roomNameTh'] ?? '-'}',
              ),
            ),
            Expanded(flex: 2, child: Text(_bookingDateTime(item))),
            SizedBox(
              width: 340,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _bookingActions(item, preset),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(left: 94),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: preset.primary.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(LaooRadius.xs),
                ),
                child: Text(
                  item['activityTypeCode'] == 'TRAINING' ? 'อบรม' : 'ประชุม',
                  style: TextStyle(
                    color: preset.primary,
                    fontSize: LaooTypography.inputHint,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'หัวข้อ: ${item['subject'] ?? '-'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 16),
              SizedBox(
                width: 220,
                child: Text(
                  'ผู้จอง: ${item['requesterCode'] ?? ''}${item['requesterCode'] == null ? '' : ' | '}${item['requesterName'] ?? '-'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: preset.textSecondary),
                ),
              ),
              const SizedBox(width: 16),
              SizedBox(
                width: 100,
                child: Text(
                  'ผู้เข้าร่วม: ${item['attendeeCount'] ?? '-'} คน',
                  style: TextStyle(color: preset.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _bookingCard(
    Map<String, dynamic> item,
    WorkspaceThemePreset preset,
  ) => Card(
    margin: EdgeInsets.zero,
    color: LaooColors.white,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(LaooRadius.xs),
      side: const BorderSide(color: LaooColors.border, width: .8),
    ),
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _status(item['status']?.toString(), preset),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${item['bookingNo'] ?? '-'} | ${item['roomCode']} ${item['roomNameTh']}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              _bookingActions(item, preset),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${item['activityTypeCode'] == 'TRAINING' ? 'อบรม' : 'ประชุม'} | ${item['subject'] ?? ''}',
          ),
          const SizedBox(height: 4),
          Text(
            'ผู้จอง: ${item['requesterCode'] ?? '-'} | ${item['requesterName'] ?? '-'}',
            style: TextStyle(color: preset.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(
            '${_bookingDateTime(item)} | ${item['attendeeCount'] ?? '-'} คน',
            style: TextStyle(color: preset.primary),
          ),
        ],
      ),
    ),
  );

  Widget _bookingActions(
    Map<String, dynamic> item,
    WorkspaceThemePreset preset, {
    bool includeApproval = true,
  }) {
    final status = item['status']?.toString();
    final isTraining = item['activityTypeCode'] == 'TRAINING';
    final startDateTime = DateTime.tryParse('${item['startDateTime'] ?? ''}');
    final hasStarted =
        startDateTime != null && !startDateTime.isAfter(DateTime.now());
    final trainingTestActions = isTraining && status == 'APPROVED'
        ? <Widget>[
            IconButton(
              tooltip: 'แบบทดสอบก่อนและหลังอบรม',
              onPressed: () => _openTrainingTests(item),
              icon: Icon(Icons.quiz_outlined, color: preset.primary),
            ),
          ]
        : const <Widget>[];
    final canConfigureEvaluations =
        _actions['evaluationEnabled'] == true &&
        !hasStarted &&
        (status == 'PENDING' || status == 'APPROVED');
    final evaluationActions = canConfigureEvaluations
        ? <Widget>[
            IconButton(
              tooltip: 'กำหนดแบบประเมิน',
              onPressed: () => _openBookingEvaluations(item),
              icon: Icon(Icons.rate_review_outlined, color: preset.primary),
            ),
          ]
        : const <Widget>[];
    if (hasStarted) {
      return Wrap(
        children: [
          ...trainingTestActions,
          Tooltip(
            message: 'ถึงเวลาเริ่มประชุมแล้ว ไม่สามารถทำรายการอื่นได้',
            child: Icon(
              Icons.lock_outline,
              color: Theme.of(context).disabledColor,
            ),
          ),
        ],
      );
    }
    final editable = status != 'CANCELLED' && status != 'REJECTED';
    final canEditBooking = item['canEditBooking'] == true && editable;
    final canCancelBooking = item['canCancelBooking'] == true && editable;
    return Wrap(
      children: [
        ...trainingTestActions,
        ...evaluationActions,
        if (includeApproval &&
            status == 'PENDING' &&
            item['canApprove'] == true &&
            item['approvalId'] != null) ...[
          IconButton(
            tooltip: 'ไม่อนุมัติการจอง',
            onPressed: () => _decideApproval(item, 'REJECTED'),
            icon: const Icon(Icons.cancel_outlined, color: Colors.red),
          ),
          IconButton(
            tooltip: 'อนุมัติการจอง',
            onPressed: () => _decideApproval(item, 'APPROVED'),
            icon: Icon(Icons.check_circle_outline, color: preset.primary),
          ),
        ],
        if (item['canManageFoodPlan'] == true)
          IconButton(
            tooltip: 'กำหนดเมนูอาหาร',
            onPressed: () =>
                setState(() => _foodPlanBookingId = _int(item['bookingId'])),
            icon: Icon(Icons.restaurant_menu_outlined, color: preset.primary),
          ),
        if (item['canManageEquipmentPlan'] == true)
          IconButton(
            tooltip: 'ขออุปกรณ์เพิ่มเติม',
            onPressed: () => _showEquipmentRequestStyled(item),
            icon: Icon(Icons.handyman_outlined, color: preset.primary),
          ),
        if (item['canManageParticipants'] == true)
          IconButton(
            tooltip: 'เชิญผู้เข้าร่วมประชุม',
            onPressed: () => _showParticipantDialog(item),
            icon: Icon(Icons.group_add_outlined, color: preset.primary),
          ),
        if (canEditBooking)
          IconButton(
            tooltip: 'แก้ไข',
            onPressed: () => _editBooking(item),
            icon: Icon(Icons.edit_outlined, color: preset.primary),
          ),
        if (canCancelBooking)
          IconButton(
            tooltip: 'ยกเลิกการจอง',
            onPressed: () => _confirmCancel(item),
            icon: const Icon(Icons.delete_outline, color: Colors.red),
          ),
        if (includeApproval &&
            (status == 'APPROVED' || status == 'REJECTED') &&
            item['canRollback'] == true)
          IconButton(
            tooltip: 'ถอยสถานะ',
            onPressed: () => _confirmRollback(item),
            icon: Icon(Icons.undo, color: preset.primary),
          )
        else if (includeApproval &&
            (status == 'APPROVED' || status == 'REJECTED'))
          IconButton(
            tooltip: 'เฉพาะ Admin เท่านั้น',
            onPressed: null,
            icon: Icon(
              Icons.lock_outline,
              color: Theme.of(context).disabledColor,
            ),
          ),
      ],
    );
  }

  Future<void> _openTrainingTests(Map<String, dynamic> item) async {
    final bookingId = _int(item['bookingId']);
    if (bookingId == null || bookingId <= 0) {
      _showMessage(
        'ไม่สามารถเปิดแบบทดสอบได้\nรายละเอียดเพิ่มเติม: ไม่พบรหัสรายการจองอบรม',
        error: true,
      );
      return;
    }
    try {
      final templateData = await _repository.trainingTestTemplates(bookingId);
      final templates = List<Map<String, dynamic>>.from(
        templateData['items'] as List? ?? const [],
      );
      if (!mounted) return;
      final preIds =
          (templateData['preTemplateIds'] as List? ??
                  [templateData['preTemplateId']])
              .whereType<num>()
              .map((id) => id.toInt())
              .toList();
      final postIds =
          (templateData['postTemplateIds'] as List? ??
                  [templateData['postTemplateId']])
              .whereType<num>()
              .map((id) => id.toInt())
              .toList();
      int? pre = preIds.isEmpty ? null : preIds.first;
      int? post = postIds.isEmpty ? null : postIds.first;
      final extraPre = <int?>[...preIds.skip(1)];
      final extraPost = <int?>[...postIds.skip(1)];
      final selected = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => MeetingPopup(
            title: const MeetingPopupTitle(
              icon: Icons.quiz_outlined,
              text: 'เลือกชุดแบบทดสอบอบรม',
            ),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<int?>(
                    initialValue: pre,
                    decoration: const InputDecoration(
                      labelText: 'ก่อนอบรม (PRE)',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: null,
                        child: Text('ไม่กำหนด'),
                      ),
                      ...templates
                          .where((x) => x['section'] == 'PRE')
                          .map(
                            (x) => DropdownMenuItem(
                              value: (x['id'] as num).toInt(),
                              child: Text('${x['code']} | ${x['name']}'),
                            ),
                          ),
                    ],
                    onChanged: (v) => setDialogState(() => pre = v),
                  ),
                  ...extraPre.asMap().entries.map(
                    (entry) => Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: DropdownButtonFormField<int?>(
                        initialValue: entry.value,
                        decoration: InputDecoration(
                          labelText: 'ก่อนอบรม ชุด ${entry.key + 2}',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: null,
                            child: Text('ไม่กำหนด'),
                          ),
                          ...templates
                              .where((x) => x['section'] == 'PRE')
                              .map(
                                (x) => DropdownMenuItem(
                                  value: (x['id'] as num).toInt(),
                                  child: Text('${x['code']} | ${x['name']}'),
                                ),
                              ),
                        ],
                        onChanged: (v) =>
                            setDialogState(() => extraPre[entry.key] = v),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setDialogState(() => extraPre.add(null)),
                      icon: const Icon(Icons.add),
                      label: const Text('เพิ่มชุด PRE'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int?>(
                    initialValue: post,
                    decoration: const InputDecoration(
                      labelText: 'หลังอบรม (POST)',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: null,
                        child: Text('ไม่กำหนด'),
                      ),
                      ...templates
                          .where((x) => x['section'] == 'POST')
                          .map(
                            (x) => DropdownMenuItem(
                              value: (x['id'] as num).toInt(),
                              child: Text('${x['code']} | ${x['name']}'),
                            ),
                          ),
                    ],
                    onChanged: (v) => setDialogState(() => post = v),
                  ),
                  ...extraPost.asMap().entries.map(
                    (entry) => Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: DropdownButtonFormField<int?>(
                        initialValue: entry.value,
                        decoration: InputDecoration(
                          labelText: 'หลังอบรม ชุด ${entry.key + 2}',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: null,
                            child: Text('ไม่กำหนด'),
                          ),
                          ...templates
                              .where((x) => x['section'] == 'POST')
                              .map(
                                (x) => DropdownMenuItem(
                                  value: (x['id'] as num).toInt(),
                                  child: Text('${x['code']} | ${x['name']}'),
                                ),
                              ),
                        ],
                        onChanged: (v) =>
                            setDialogState(() => extraPost[entry.key] = v),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () =>
                          setDialogState(() => extraPost.add(null)),
                      icon: const Icon(Icons.add),
                      label: const Text('เพิ่มชุด POST'),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('ยกเลิก'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.pop(context, {
                  'preTemplateIds': [
                    if (pre != null) pre!,
                    ...extraPre.whereType<int>(),
                  ],
                  'postTemplateIds': [
                    if (post != null) post!,
                    ...extraPost.whereType<int>(),
                  ],
                }),
                icon: const Icon(Icons.save_outlined),
                label: const Text('บันทึก'),
              ),
            ],
          ),
        ),
      );
      if (selected == null) return;
      await _repository.assignTrainingTestTemplates(
        bookingId,
        preTemplateIds: List<int>.from(
          selected['preTemplateIds'] as List? ?? const [],
        ),
        postTemplateIds: List<int>.from(
          selected['postTemplateIds'] as List? ?? const [],
        ),
      );
      _showMessage('บันทึกชุดแบบทดสอบแล้ว');
    } catch (error) {
      _showMessage(
        'ไม่สามารถบันทึกชุดแบบทดสอบได้\nรายละเอียดเพิ่มเติม: $error',
        error: true,
      );
    }
  }

  Future<void> _openBookingEvaluations(Map<String, dynamic> item) async {
    final bookingId = _int(item['bookingId']);
    if (bookingId == null || bookingId <= 0) {
      _showMessage(
        'ไม่สามารถเปิดการกำหนดแบบประเมินได้\nรายละเอียดเพิ่มเติม: ไม่พบรหัสรายการจอง',
        error: true,
      );
      return;
    }
    try {
      final response = await _repository.evaluationTemplates(bookingId);
      final templates = List<Map<String, dynamic>>.from(
        response['items'] as List? ?? const [],
      );
      final isTraining = response['activityTypeCode'] == 'TRAINING';
      final sources = <String>[
        'MEETING_ROOM',
        if (isTraining) 'TRAINING_COURSE',
        if (isTraining) 'TRAINING_INSTRUCTOR',
      ];
      final selected = <String, int?>{
        for (final source in sources) source: null,
      };
      for (final value in response['selections'] as List? ?? const []) {
        final row = Map<String, dynamic>.from(value as Map);
        final source = row['sourceType']?.toString();
        if (source != null && selected.containsKey(source)) {
          selected[source] = _int(row['templateId']);
        }
      }
      if (!mounted) return;
      String sourceLabel(String source) => switch (source) {
        'TRAINING_COURSE' => 'ประเมินหลักสูตร',
        'TRAINING_INSTRUCTOR' => 'ประเมินวิทยากร',
        _ => 'ประเมินห้องประชุม',
      };
      final saved = await showDialog<List<Map<String, dynamic>>>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => MeetingPopup(
            title: const MeetingPopupTitle(
              icon: Icons.rate_review_outlined,
              text: 'กำหนดแบบประเมินสำหรับรอบนี้',
            ),
            content: SizedBox(
              width: 500,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'เลือกเฉพาะประเภทที่ต้องการประเมิน หากไม่เลือก ระบบจะไม่สร้างรอบประเมิน',
                    ),
                    const SizedBox(height: 16),
                    for (final source in sources)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: DropdownButtonFormField<int?>(
                          initialValue: selected[source],
                          decoration: InputDecoration(
                            labelText: sourceLabel(source),
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: null,
                              child: Text('ไม่ประเมิน'),
                            ),
                            ...templates
                                .where(
                                  (template) =>
                                      template['sourceType'] == source,
                                )
                                .map(
                                  (template) => DropdownMenuItem(
                                    value: _int(template['id']),
                                    child: Text(
                                      '${template['code']} | ${template['name']}',
                                    ),
                                  ),
                                ),
                          ],
                          onChanged: (value) =>
                              setDialogState(() => selected[source] = value),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('ยกเลิก'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.pop(
                  context,
                  sources
                      .where((source) => selected[source] != null)
                      .map(
                        (source) => <String, dynamic>{
                          'sourceType': source,
                          'templateId': selected[source],
                        },
                      )
                      .toList(),
                ),
                icon: const Icon(Icons.save_outlined),
                label: const Text('บันทึก'),
              ),
            ],
          ),
        ),
      );
      if (saved == null) return;
      await _repository.assignEvaluationTemplates(bookingId, saved);
      _showMessage('บันทึกการกำหนดแบบประเมินแล้ว');
    } catch (error) {
      _showMessage(
        'ไม่สามารถบันทึกการกำหนดแบบประเมินได้\nรายละเอียดเพิ่มเติม: $error',
        error: true,
      );
    }
  }

  Widget _pagination(WorkspaceThemePreset preset) {
    final pages = (_total / _pageSize).ceil().clamp(1, 999999);
    return MeetingPaginationCard(
      total: _total,
      pageIndex: _page - 1,
      pageSize: _pageSize,
      primary: preset.primary,
      onPrevious: _page > 1
          ? () async {
              setState(() => _page--);
              await _loadBookings();
            }
          : null,
      onNext: _page < pages
          ? () async {
              setState(() => _page++);
              await _loadBookings();
            }
          : null,
    );
  }

  Widget _status(String? value, WorkspaceThemePreset preset) {
    final pending = value == 'PENDING';
    final negative = value == 'CANCELLED' || value == 'REJECTED';
    final label = switch (value) {
      'APPROVED' => 'อนุมัติ',
      'PENDING' => 'รออนุมัติ',
      'REJECTED' => 'ไม่อนุมัติ',
      'CANCELLED' => 'ยกเลิก',
      _ => value ?? '-',
    };
    final color = negative
        ? Colors.red
        : pending
        ? LaooColors.pageCaption
        : preset.primary;
    final background = pending
        ? LaooColors.gold.withValues(alpha: .18)
        : color.withValues(alpha: .12);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(LaooRadius.xs),
      ),
      child: Text(label, style: TextStyle(color: color)),
    );
  }

  Widget _sectionTitle(
    IconData icon,
    String title,
    WorkspaceThemePreset preset,
  ) => Row(
    children: [
      Icon(icon, color: preset.primary),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          title,
          style: const TextStyle(
            color: LaooColors.pageCaption,
            fontSize: LaooTypography.inputLabel,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ],
  );

  Widget _timeField({
    required String label,
    required TimeOfDay value,
    required VoidCallback onTap,
    String? errorText,
  }) => InkWell(
    onTap: onTap,
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: const Icon(Icons.schedule),
        errorText: errorText,
      ),
      child: Text(
        _formatTime(value),
        style: const TextStyle(fontSize: LaooTypography.sectionTitle),
      ),
    ),
  );

  Widget _dropdown({
    required double width,
    required String label,
    required int? value,
    required List<Map<String, dynamic>> items,
    required String idKey,
    required String nameKey,
    required ValueChanged<int?> onChanged,
  }) => SizedBox(
    width: MediaQuery.sizeOf(context).width < 600
        ? MediaQuery.sizeOf(context).width - 40
        : width,
    child: DropdownButtonFormField<int>(
      initialValue: items.any((item) => _int(item[idKey]) == value)
          ? value
          : null,
      isExpanded: true,
      style: const TextStyle(
        color: LaooColors.pageCaption,
        fontSize: LaooTypography.comboBox,
      ),
      decoration: InputDecoration(labelText: label),
      items: [
        const DropdownMenuItem<int>(value: null, child: Text('ทั้งหมด')),
        ...items.map(
          (item) => DropdownMenuItem<int>(
            value: _int(item[idKey]),
            child: Text('${item[nameKey] ?? '-'}'),
          ),
        ),
      ],
      onChanged: onChanged,
    ),
  );

  Widget _roomImage(String? value) {
    if (value == null || value.trim().isEmpty) {
      return Container(
        width: 72,
        height: 56,
        color: LaooColors.background,
        child: const Icon(Icons.meeting_room_outlined),
      );
    }
    final uri = Uri.tryParse(value.trim());
    final url = uri != null && uri.hasScheme
        ? uri.toString()
        : Uri.parse(ApiConfig.baseUrl).resolve(value.trim()).toString();
    return ClipRRect(
      borderRadius: BorderRadius.circular(LaooRadius.xs),
      child: Image.network(
        url,
        width: 72,
        height: 56,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          width: 72,
          height: 56,
          color: LaooColors.background,
          child: const Icon(Icons.broken_image_outlined),
        ),
      ),
    );
  }

  String _bookingDateTime(Map<String, dynamic> item) {
    final start = DateTime.tryParse('${item['startDateTime'] ?? ''}');
    final end = DateTime.tryParse('${item['endDateTime'] ?? ''}');
    if (start == null || end == null) return '-';
    final count = _int(item['slotCount']) ?? 1;
    if (count > 1) {
      return '${_formatDate(start)} - ${_formatDate(end)} | ${_two(start.hour)}:${_two(start.minute)}-${_two(end.hour)}:${_two(end.minute)}';
    }
    return '${_formatDate(start)} | ${_two(start.hour)}:${_two(start.minute)}-${_two(end.hour)}:${_two(end.minute)}';
  }

  String _conflictDateTime(Map<String, dynamic> item) {
    final start = DateTime.tryParse('${item['startDateTime'] ?? ''}');
    final end = DateTime.tryParse('${item['endDateTime'] ?? ''}');
    if (start == null || end == null) return '-';
    return '${_formatDate(start)} ${_two(start.hour)}:${_two(start.minute)}-${_two(end.hour)}:${_two(end.minute)}';
  }

  static DateTime _date(DateTime value) =>
      DateTime(value.year, value.month, value.day);
  static DateTime _combine(DateTime date, TimeOfDay time) =>
      DateTime(date.year, date.month, date.day, time.hour, time.minute);
  static String _formatDate(DateTime value) =>
      '${_two(value.day)}/${_two(value.month)}/${value.year}';
  static String _formatTime(TimeOfDay value) =>
      '${_two(value.hour)}:${_two(value.minute)}';
  static String _two(int value) => value.toString().padLeft(2, '0');
  static int? _int(Object? value) =>
      value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');
  static List<Map<String, dynamic>> _maps(Object? value) =>
      List<Map<String, dynamic>>.from(value as List? ?? const []);
}
