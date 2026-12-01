import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'assistant_attachment_picker.dart';
import '../../app/router/app_router.dart';
import '../../app/theme/workspace_theme_presets.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/app_auth_controller.dart';
import '../../core/company_setup/company_date_formatter.dart';
import '../../core/company_setup/company_setup_controller.dart';
import '../../core/notifications/notification_revision.dart';
import '../../core/widgets/timed_snack_bar.dart';
import '../home/presentation/pages/travel_approval_detail_dialog.dart';
import '../home/presentation/pages/purchase_approval_detail_dialog.dart';
import '../profile/pages/user_profile_dialog.dart';
import 'ai_chat_settings_card.dart';
import 'assistant_greeting.dart';
import 'assistant_list_options.dart';
import 'assistant_report.dart';

/// Local, session-only assistant. All data operations still use authorized APIs.
class AssistantLauncher extends StatefulWidget {
  const AssistantLauncher({super.key, required this.child, this.navigatorKey});
  final Widget child;
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  State<AssistantLauncher> createState() => _AssistantLauncherState();
}

class _AssistantLauncherState extends State<AssistantLauncher> {
  late final OverlayEntry _entry = OverlayEntry(
    builder: (context) => AnimatedBuilder(
      animation: Listenable.merge([
        appAuthController,
        workspaceThemeController,
        userProfileAvatarNotifier,
      ]),
      builder: (context, _) => _AssistantDialogScope(
        navigatorKey:
            widget.navigatorKey ?? appRouter.routerDelegate.navigatorKey,
        child: Stack(
          children: [
            widget.child,
            if (appAuthController.isAuthenticated &&
                appAuthController.isCompanyUser)
              _AssistantOverlay(
                key: ValueKey(
                  '${appAuthController.session?.companyId}:${appAuthController.session?.userId}',
                ),
              ),
          ],
        ),
      ),
    ),
  );

  @override
  void didUpdateWidget(covariant AssistantLauncher oldWidget) {
    super.didUpdateWidget(oldWidget);
    _entry.markNeedsBuild();
  }

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entry]);
}

class _AssistantDialogScope extends InheritedWidget {
  const _AssistantDialogScope({
    required this.navigatorKey,
    required super.child,
  });
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  bool updateShouldNotify(_AssistantDialogScope oldWidget) =>
      navigatorKey != oldWidget.navigatorKey;
}

/// Opens dialogs on the app navigator, even when the assistant is in an overlay.
Future<T?> showAssistantDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final scope = context
      .dependOnInheritedWidgetOfExactType<_AssistantDialogScope>();
  final navigatorContext = scope?.navigatorKey.currentContext;
  if (navigatorContext == null) {
    return Future.error(StateError('Assistant navigator is not available'));
  }
  return showDialog<T>(context: navigatorContext, builder: builder);
}

class _AssistantOverlay extends StatefulWidget {
  const _AssistantOverlay({super.key});
  @override
  State<_AssistantOverlay> createState() => _AssistantOverlayState();
}

class _AssistantOverlayState extends State<_AssistantOverlay> {
  final _api = ApiClient();
  StreamSubscription<String>? _notificationSubscription;
  Timer? _notificationReconnect;
  int _notificationRetry = 0;
  List<Map<String, dynamic>> _notificationItems = [];
  final _text = TextEditingController();
  final _messages = <String>[];
  final _menuGuideResults = <int, List<Map<String, dynamic>>>{};
  String? _guideStage;
  List<Map<String, dynamic>> _guideChoices = [];
  String _pronoun = 'ผู้ช่วย';

  void _chooseParsedOption(int messageIndex, int optionIndex, String option) {
    if (_busy) return;
    final historical = messageIndex != _messages.length - 1;
    final originalHelp = _messages[messageIndex].startsWith(
      'เลือกเรื่องที่ต้องการ หรือพิมพ์สั้น ๆ ได้เลย',
    );
    final otherFlow =
        _draftKey != null ||
        _waitingForSerial ||
        _pendingCapabilityQuestion != null ||
        _travelSummaryStage != null;
    if (historical && (otherFlow || (_guideStage != null && !originalHelp))) {
      setState(
        () => _messages.add(
          'กรุณาจบหรือยกเลิกขั้นตอนปัจจุบันก่อนเลือกจากรายการก่อนหน้า',
        ),
      );
      return;
    }
    if (historical && originalHelp) {
      _showSmartHelp();
      _text.text = '${optionIndex + 1}';
    } else {
      _text.text = option;
    }
    _send();
  }

  void _showSmartHelp() {
    const options = [
      'หาเมนู',
      'เริ่มใช้งาน',
      'เช็คสิทธิ์เมนู',
      'จำวิธีใช้ไม่ได้',
      'ทำงานต่อ',
      'แจ้งปัญหา',
    ];
    setState(() {
      _guideStage = 'help';
      _guideChoices = options
          .map((label) => <String, dynamic>{'label': label})
          .toList();
      _choiceOptions = List.of(options);
      _messages.add(
        'เลือกเรื่องที่ต้องการ หรือพิมพ์สั้น ๆ ได้เลย\n${_numbered(_choiceOptions)}',
      );
      _choiceMessageIndex = _messages.length - 1;
    });
  }

  Future<void> _searchGuide(String text) async {
    final result = await _api.get(
      '/api/assistant/menu-guide',
      query: {'query': text},
    );
    if (!mounted) return;
    final menus = result is Map && result['items'] is List
        ? (result['items'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList()
        : <Map<String, dynamic>>[];
    if (menus.isEmpty) {
      await _askGuideSystems(notFound: true);
      return;
    }
    setState(() {
      final index = _messages.length;
      _messages.add(
        menus.length > 3
            ? '$_pronoun พบหลายเมนู แสดง 3 เมนูแรกที่คุณเข้าใช้งานได้ กดชื่อเมนูหรือระบุงานให้ชัดขึ้น'
            : '$_pronoun พบเมนูที่คุณสามารถเข้าใช้งาน กดชื่อเมนูเพื่อเปิดหน้าจอได้เลย',
      );
      _menuGuideResults[index] = menus.take(3).toList();
    });
  }

  Future<void> _askGuideSystems({bool notFound = false}) async {
    final response = await _api.get('/api/assistant/menu-guide/systems');
    if (!mounted) return;
    final systems = response is Map && response['items'] is List
        ? (response['items'] as List)
              .whereType<Map>()
              .map((x) => Map<String, dynamic>.from(x))
              .toList()
        : <Map<String, dynamic>>[];
    setState(() {
      _guideChoices = systems;
      _guideStage = systems.isEmpty ? null : 'systems';
      _choiceOptions = systems.map((x) => '${x['projectName']}').toList();
      _messages.add(
        systems.isEmpty
            ? 'ยังไม่พบระบบที่คุณมีสิทธิ์เข้าใช้ กรุณาให้ผู้ดูแลตรวจสิทธิ์เมนู'
            : '${notFound ? '$_pronoun ไม่พบเมนูนี้ในรายการที่คุณมีสิทธิ์เข้าใช้ ถ้าควรเห็นเมนูนี้ ให้ผู้ดูแลตรวจสิทธิ์ให้\n' : ''}เลือกระบบที่ต้องการ หรือพิมพ์ ยกเลิก\n${_numbered(_choiceOptions)}',
      );
      _choiceMessageIndex = systems.isEmpty ? null : _messages.length - 1;
    });
  }

  Future<void> _showGuideMenus(String projectCode) async {
    final response = await _api.get(
      '/api/assistant/menu-guide/systems/${Uri.encodeComponent(projectCode)}',
    );
    if (!mounted) return;
    final menus = response is Map && response['items'] is List
        ? (response['items'] as List)
              .whereType<Map>()
              .map((x) => Map<String, dynamic>.from(x))
              .toList()
        : <Map<String, dynamic>>[];
    setState(() {
      _guideChoices = menus;
      _guideStage = menus.isEmpty ? null : 'menus';
      _choiceOptions = menus
          .map((x) => '${x['groupName']} → ${x['menuName']}')
          .toList();
      _messages.add(
        menus.isEmpty
            ? '$_pronoun ไม่พบเมนูที่คุณมีสิทธิ์ใช้งานในระบบนี้'
            : 'กรุณาเลือกเมนูที่ต้องการให้ $_pronoun เปิด หรือพิมพ์ ยกเลิก\n${_numbered(_choiceOptions)}',
      );
      _choiceMessageIndex = menus.isEmpty ? null : _messages.length - 1;
    });
  }

  Future<void> _openGuidedMenu(Map<String, dynamic> menu) async {
    final project = Uri.encodeComponent('${menu['projectCode'] ?? ''}');
    final code = Uri.encodeComponent('${menu['menuCode'] ?? ''}');
    try {
      final result = await _api.get('/api/assistant/menu-guide/$project/$code');
      if (!mounted) return;
      final path = result is Map ? result['routePath'] : null;
      if (path is! String || !path.startsWith('/') || path.startsWith('//')) {
        throw StateError('invalid route');
      }
      appRouter.go(path);
    } catch (_) {
      if (mounted) {
        setState(
          () => _messages.add(
            'ไม่สามารถเปิดเมนูนี้ได้ สิทธิ์หรือสถานะการใช้งานอาจเปลี่ยน กรุณาตรวจสอบแล้วลองใหม่',
          ),
        );
      }
    }
  }

  String? _activeAgentId;
  final _userMessageIndices = <int>{};
  final _messageAgentImages = <int, Uint8List>{};
  Uint8List? _activeAgentImage;
  bool _open = false;
  bool _busy = false;
  bool _waitingForSerial = false;
  bool _serialForHistory = false;
  bool _serialCombined = false;
  bool _showCreateLink = false;
  String? _feedbackText, _feedbackSkill;
  bool _sendingFeedback = false;
  Future<void> _reportIntent() async {
    if (_feedbackText == null || _feedbackSkill == null || _sendingFeedback)
      return;
    setState(() => _sendingFeedback = true);
    try {
      await _api.post(
        '/api/assistant/intent-feedback',
        body: {'text': _feedbackText, 'selectedCapability': _feedbackSkill},
      );
      if (mounted)
        setState(() {
          _feedbackText = null;
          _messages.add('ส่งคำถามให้ผู้ดูแลตรวจสอบแล้ว');
        });
    } catch (_) {
      if (mounted)
        setState(() => _messages.add('ส่งข้อเสนอแนะไม่ได้ กรุณาลองใหม่'));
    } finally {
      if (mounted) setState(() => _sendingFeedback = false);
    }
  }

  String? _meetingIntent;
  String? _waitingField;
  List<String> _requiredMeetingFields = [];
  final _meetingValues = <String, String>{};
  final _intentContext = <String>[];
  static const _meetingFields = {
    'meeting.availability': ['date', 'startTime', 'endTime'],
    'meeting.book': ['room', 'date', 'startTime', 'endTime', 'subject'],
    'meeting.reschedule': ['booking', 'date', 'startTime', 'endTime'],
    'meeting.cancel': ['booking'],
  };
  static const _slotNames = {
    'date': 'วันที่ (YYYY-MM-DD หรือ DD/MM/YYYY)',
    'startTime': 'เวลาเริ่ม (HH:mm)',
    'endTime': 'เวลาสิ้นสุด (HH:mm)',
    'room': 'ชื่อหรือรหัสห้อง',
    'subject': 'หัวข้อประชุม',
    'booking': 'เลขที่จองหรือหัวข้อของการจองเดิม',
  };

  void _resetMeeting() {
    _meetingIntent = null;
    _waitingField = null;
    _meetingValues.clear();
  }

  Future<void> _advanceMeeting(String? answer) async {
    final intent = _meetingIntent!;
    if (_waitingField != null && answer != null) {
      final range = RegExp(
        r'^(\d{2}/\d{2}/\d{4})\s+(\d{2}:\d{2})\s*[-–]\s*(\d{2}:\d{2})$',
      ).firstMatch(answer.trim());
      if (range != null &&
          ['date', 'startTime', 'endTime'].contains(_waitingField)) {
        _meetingValues.addAll({
          'date': range[1]!,
          'startTime': range[2]!,
          'endTime': range[3]!,
        });
      } else if (['date', 'startTime', 'endTime'].contains(_waitingField) &&
          !RegExp(r'^[0-9/:\-]+$').hasMatch(answer.trim())) {
        final result = await _api.post(
          '/api/assistant/message',
          body: {
            'text': answer,
            'followUpCapability': intent,
            'context': [
              ..._intentContext,
              'กำลังถาม ${_slotNames[_waitingField]} · ค่าที่ทราบ $_meetingValues',
            ],
          },
          timeout: const Duration(seconds: 120),
        );
        if (!mounted) return;
        final slots = result['parameters'];
        if (slots is Map) {
          for (final e in slots.entries) {
            if (_meetingFields[intent]!.contains(e.key) && e.value is String)
              _meetingValues[e.key as String] = e.value as String;
          }
        }
      } else {
        _meetingValues[_waitingField!] = answer.trim();
      }
    }
    for (final field in _requiredMeetingFields) {
      var value = _meetingValues[field]?.trim() ?? '';
      if (field == 'date' && value.isNotEmpty) {
        final parts = value.split('/');
        if (parts.length == 3) {
          value =
              '${parts[2]}-${parts[1].padLeft(2, '0')}-${parts[0].padLeft(2, '0')}';
        }
        final date = DateTime.tryParse(value);
        if (date == null || date.toIso8601String().split('T').first != value) {
          value = '';
        }
      }
      if ((field == 'startTime' || field == 'endTime') &&
          !RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(value)) {
        value = '';
      }
      if (field == 'endTime' &&
          value.compareTo(_meetingValues['startTime'] ?? '') <= 0) {
        value = '';
      }
      if (value.isEmpty) {
        _meetingValues.remove(field);
        _waitingField = field;
        setState(
          () => _messages.add('กรุณาระบุ${_slotNames[field]} หรือพิมพ์ ยกเลิก'),
        );
        return;
      }
      _meetingValues[field] = value;
    }
    final values = Map<String, String>.from(_meetingValues);
    if (_intentContext.length == 3) _intentContext.removeAt(0);
    _intentContext.add(
      '$intent ${values.entries.map((e) => "${e.key}=${e.value}").join(" ")}',
    );
    _waitingField = null;
    if (intent == 'meeting.availability') {
      final result = await _api.post(
        '/api/assistant/meeting/availability',
        body: {
          'start': "${values['date']}T${values['startTime']}:00",
          'end': "${values['date']}T${values['endTime']}:00",
        },
      );
      if (!mounted) return;
      final rooms = (result['items'] as List? ?? [])
          .whereType<Map>()
          .map((r) => r['roomName'])
          .join(', ');
      _resetMeeting();
      setState(
        () => _messages.add(
          rooms.isEmpty
              ? 'ไม่พบห้องว่างในช่วงเวลาที่เลือก'
              : 'ห้องที่ว่าง: $rooms',
        ),
      );
      return;
    }
    _resetMeeting();
    setState(() => _open = false);
    appRouter.go(
      '/company/meeting-room-bookings',
      extra: <String, String>{'meetingIntent': intent, ...values},
    );
  }

  String? _travelSummaryStage;
  List<Map<String, dynamic>> _travelSummaryChoices = [];
  Map<String, dynamic> _travelSummaryOptions = {};
  DateTime? _travelSummaryFrom, _travelSummaryTo;
  String _travelSummaryScope = 'self';
  int? _travelSummaryOrgUnitId;
  String? _travelSummaryOrgUnitName;
  String? _draftSubject, _draftDetail, _draftKey;
  List<String> _subjectOptions = [];
  List<String> _choiceOptions = [];
  int? _choiceMessageIndex;
  String? _pendingCapabilityQuestion;
  List<String> _pendingCapabilityCodes = [];
  final Map<String, int> _equipmentOptions = {};
  bool _requireEquipment = false;
  int? _draftEquipment;
  String? _draftEquipmentSerial;
  bool _serialAnswered = false;
  bool _equipmentAnswered = false,
      _photoAnswered = false,
      _requirePhoto = false;
  String _nickname = '';
  final List<PlatformFile> _draftImages = [];
  Map<String, String>? _reportQuery;
  Map<String, dynamic> _reportOptions = {};
  bool _reportReady = false;
  String _reportCode = 'repair.parts_cost';
  int? _reportRequestId;
  bool _enabled = false, _showUserImage = false, _showAiImage = false;
  String _name = 'ผู้ช่วย AI';
  Uint8List? _aiImage;
  Timer? _settingsTimer;
  int _settingsRequest = 0;
  List<Map<String, dynamic>> _favoriteCommands = [];
  List<Map<String, dynamic>> _recentCommands = [];
  int _favoriteLimit = 0;
  int _recentLimit = 0;
  bool? _commandListFavorites;
  String? _deleteFavoriteId;
  final Map<int, Map<String, String>> _favoritePrompts = {};

  Future<void> _loadCommands() async {
    try {
      final result = await _api.get('/api/assistant/user-commands');
      if (!mounted || result is! Map) return;
      setState(() {
        _favoriteCommands = (result['favorite'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _recentCommands = (result['recent'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _favoriteLimit = (result['favoriteLimit'] as num?)?.toInt() ?? 0;
        _recentLimit = (result['recentLimit'] as num?)?.toInt() ?? 0;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _favoriteCommands = [];
          _recentCommands = [];
        });
      }
    }
  }

  Future<void> _recordCommand(String text, String capability) async {
    try {
      await _api.post(
        '/api/assistant/user-commands/recent',
        body: {'text': text, 'capability': capability},
      );
      await _loadCommands();
      if (!mounted) return;
      final normalized = text.toLowerCase().replaceAll(RegExp(r'\s+'), '');
      if (_favoriteLimit <= 0 ||
          _favoriteCommands.length >= _favoriteLimit ||
          _favoriteCommands.any(
            (item) =>
                '${item['text']}'.toLowerCase().replaceAll(
                  RegExp(r'\s+'),
                  '',
                ) ==
                normalized,
          )) {
        return;
      }
      if (_favoritePrompts.values.any(
        (item) =>
            item['text']!.toLowerCase().replaceAll(RegExp(r'\s+'), '') ==
            normalized,
      )) {
        return;
      }
      setState(() {
        final index = _messages.length;
        _messages.add(
          'ต้องการเก็บคำสั่ง “$text” ไว้ใช้บ่อยหรือไม่? (${_favoriteCommands.length}/$_favoriteLimit)',
        );
        _favoritePrompts[index] = {'text': text, 'capability': capability};
      });
    } catch (_) {
      if (mounted) {
        setState(() => _messages.add('ไม่สามารถบันทึกคำสั่งได้ กรุณาลองใหม่'));
      }
    }
  }

  void _showCommands(bool favorites) {
    setState(() {
      _commandListFavorites = _commandListFavorites == favorites
          ? null
          : favorites;
      _deleteFavoriteId = null;
    });
  }

  Future<void> _answerFavoritePrompt(int index, bool save) async {
    final item = _favoritePrompts.remove(index);
    if (item == null) return;
    setState(() {});
    if (!save) {
      setState(() => _messages.add('ไม่เก็บคำสั่งนี้เป็นคำสั่งใช้บ่อย'));
      return;
    }
    try {
      await _api.post('/api/assistant/user-commands/favorite', body: item);
      await _loadCommands();
      if (mounted) setState(() => _messages.add('บันทึกคำสั่งใช้บ่อยแล้ว'));
    } catch (_) {
      if (mounted) {
        setState(
          () => _messages.add(
            'บันทึกคำสั่งใช้บ่อยไม่สำเร็จ กรุณาตรวจสอบจำนวนที่เก็บและลองใหม่',
          ),
        );
      }
    }
  }

  Future<void> _deleteFavorite(String id) async {
    setState(() => _deleteFavoriteId = null);
    try {
      await _api.delete('/api/assistant/user-commands/favorite/$id');
      await _loadCommands();
      if (mounted) setState(() => _messages.add('ลบคำสั่งใช้บ่อยแล้ว'));
    } catch (_) {
      if (mounted) {
        setState(() => _messages.add('ลบคำสั่งไม่สำเร็จ กรุณาลองใหม่'));
      }
    }
  }

  List<String> _matchingSubjects(String text) {
    final query = text.toLowerCase().trim();
    final matches = _subjectOptions
        .where(
          (s) =>
              query.contains(s.toLowerCase()) ||
              s.toLowerCase().contains(query),
        )
        .toList();
    if (matches.isNotEmpty) return matches;
    const terms = {
      'ไฟฟ้า': ['ไฟ', 'ไฟฟ้า', 'ปลั๊ก', 'หลอด'],
      'ประปา': ['น้ำ', 'ท่อ', 'ก๊อก', 'ประปา'],
      'ปรับอากาศ': ['แอร์', 'เครื่องปรับอากาศ'],
      'สะอาด': ['สกปรก', 'ทำความสะอาด'],
      'ชำรุด': [
        'คอม',
        'โน้ตบุ๊ก',
        'notebook',
        'เสีย',
        'ชำรุด',
        'เปิดไม่ติด',
        'จอ',
      ],
    };
    return _subjectOptions
        .where(
          (subject) => terms.entries.any(
            (entry) =>
                subject.contains(entry.key) && entry.value.any(query.contains),
          ),
        )
        .toList();
  }

  String _choiceLabel(String option) {
    if (!_equipmentOptions.containsKey(option)) return option;
    final separator = option.indexOf(' | ');
    return separator < 0 ? option : option.substring(separator + 3);
  }

  String _numbered(List<String> options) => [
    for (var i = 0; i < options.length; i++)
      '${i + 1}. ${_choiceLabel(options[i])}',
  ].join('\n');

  String? _selectedChoice(String text) {
    final number = int.tryParse(text.trim());
    if (number != null && number > 0 && number <= _choiceOptions.length) {
      return _choiceOptions[number - 1];
    }
    if (_choiceOptions.contains(text)) return text;
    final matches = _choiceOptions
        .where((option) => _choiceLabel(option) == text)
        .toList();
    return matches.length == 1 ? matches.single : null;
  }

  String _travelMonthLabel(DateTime date) {
    const months = [
      'ม.ค.',
      'ก.พ.',
      'มี.ค.',
      'เม.ย.',
      'พ.ค.',
      'มิ.ย.',
      'ก.ค.',
      'ส.ค.',
      'ก.ย.',
      'ต.ค.',
      'พ.ย.',
      'ธ.ค.',
    ];
    return '${months[date.month - 1]} ${date.year + 543}';
  }

  List<Map<String, dynamic>> _travelMonths() {
    final now = DateTime.now();
    return List.generate(12, (index) {
      final date = DateTime(now.year, now.month - index, 1);
      return <String, dynamic>{
        'label': _travelMonthLabel(date),
        'value': 'month:${date.year}-${date.month.toString().padLeft(2, '0')}',
      };
    });
  }

  void _showTravelChoices(
    String stage,
    String prompt,
    List<Map<String, dynamic>> choices,
  ) {
    setState(() {
      _travelSummaryStage = stage;
      _travelSummaryChoices = choices;
      _choiceOptions = choices.map((choice) => '${choice['label']}').toList();
      _messages.add(
        '$prompt\n${_numbered(_choiceOptions)}\nพิมพ์ ยกเลิก เพื่อออก',
      );
      _choiceMessageIndex = _messages.length - 1;
    });
  }

  Future<void> _startTravelSummary() async {
    dynamic options;
    try {
      options = await _api.get('/api/company/travel-claims/assistant/options');
    } catch (_) {
      if (mounted) {
        setState(
          () => _messages.add(
            'ไม่สามารถตรวจสิทธิ์หรือโหลดขอบเขตข้อมูลเบิกเดินทางได้ กรุณาลองใหม่หรือติดต่อผู้ดูแลระบบ',
          ),
        );
      }
      return;
    }
    if (!mounted || options is! Map) return;
    _travelSummaryOptions = Map<String, dynamic>.from(options);
    _travelSummaryFrom = null;
    _travelSummaryTo = null;
    _travelSummaryScope = 'self';
    _travelSummaryOrgUnitId = null;
    _travelSummaryOrgUnitName = null;
    _showTravelChoices('period', 'เลือกช่วงเวลาที่ต้องการสรุปค่าเบิกเดินทาง', [
      {'label': 'เดือนนี้', 'value': 'current_month'},
      {'label': 'เดือนก่อน', 'value': 'previous_month'},
      {'label': '3 เดือนล่าสุด', 'value': 'last_3_months'},
      {'label': 'ปีนี้', 'value': 'current_year'},
      {'label': 'เลือกเดือนอื่น', 'value': 'choose_month'},
    ]);
  }

  Future<void> _handleTravelSummaryChoice(String userText) async {
    if (userText == 'ยกเลิก') {
      setState(() {
        _travelSummaryStage = null;
        _travelSummaryChoices = [];
        _choiceOptions = [];
        _choiceMessageIndex = null;
        _messages.add('ยกเลิกการสรุปค่าเบิกเดินทางแล้ว');
      });
      return;
    }
    final selected = _selectedChoice(userText);
    final index = selected == null ? -1 : _choiceOptions.indexOf(selected);
    if (index < 0 || index >= _travelSummaryChoices.length) {
      _showTravelChoices(
        _travelSummaryStage!,
        'ไม่พบตัวเลือกที่ระบุ กรุณากดรายการหรือพิมพ์หมายเลขอีกครั้ง',
        _travelSummaryChoices,
      );
      return;
    }
    final choice = _travelSummaryChoices[index];
    final value = '${choice['value']}';
    switch (_travelSummaryStage) {
      case 'period':
        if (value == 'choose_month') {
          _showTravelChoices(
            'month',
            'เลือกเดือนที่ต้องการสรุป',
            _travelMonths(),
          );
          return;
        }
        final now = DateTime.now();
        if (value.startsWith('month:')) {
          final parts = value.substring(6).split('-');
          final month = DateTime(int.parse(parts[0]), int.parse(parts[1]), 1);
          _travelSummaryFrom = month;
          _travelSummaryTo = DateTime(month.year, month.month + 1, 0);
        } else if (value == 'previous_month') {
          final month = DateTime(now.year, now.month - 1, 1);
          _travelSummaryFrom = month;
          _travelSummaryTo = DateTime(month.year, month.month + 1, 0);
        } else if (value == 'last_3_months') {
          _travelSummaryFrom = DateTime(now.year, now.month - 2, 1);
          _travelSummaryTo = DateTime(now.year, now.month + 1, 0);
        } else if (value == 'current_year') {
          _travelSummaryFrom = DateTime(now.year, 1, 1);
          _travelSummaryTo = DateTime(now.year, 12, 31);
        } else {
          _travelSummaryFrom = DateTime(now.year, now.month, 1);
          _travelSummaryTo = DateTime(now.year, now.month + 1, 0);
        }
        _askTravelScope();
        return;
      case 'month':
        final parts = value.substring(6).split('-');
        final month = DateTime(int.parse(parts[0]), int.parse(parts[1]), 1);
        _travelSummaryFrom = month;
        _travelSummaryTo = DateTime(month.year, month.month + 1, 0);
        _askTravelScope();
        return;
      case 'scope':
        _travelSummaryScope = value;
        if (value == 'self') {
          _travelSummaryOrgUnitId = null;
          _travelSummaryOrgUnitName = null;
          _askTravelBreakdown();
          return;
        }
        final units =
            (value == 'department'
                    ? _travelSummaryOptions['departments']
                    : _travelSummaryOptions['divisions'])
                as List? ??
            [];
        final rows = units.whereType<Map>().toList();
        if (rows.isEmpty) {
          setState(() => _messages.add('ไม่พบแผนกหรือฝ่ายที่คุณมีสิทธิ์ดู'));
          return;
        }
        _showTravelChoices(
          'unit',
          value == 'department'
              ? 'เลือกแผนกที่ต้องการสรุป'
              : 'เลือกฝ่ายที่ต้องการสรุป',
          [
            {
              'label': value == 'department'
                  ? 'รวมทุกแผนกที่ฉันมีสิทธิ์ดู'
                  : 'รวมทุกฝ่ายที่ฉันมีสิทธิ์ดู',
              'value': 'all',
            },
            ...rows.map(
              (unit) => <String, dynamic>{
                'label': '${unit['name']}',
                'value': '${unit['id']}',
              },
            ),
          ],
        );
        return;
      case 'unit':
        _travelSummaryOrgUnitId = value == 'all' ? null : int.tryParse(value);
        _travelSummaryOrgUnitName = value == 'all'
            ? null
            : '${choice['label']}';
        _askTravelBreakdown();
        return;
      case 'breakdown':
        await _loadTravelSummary(
          category: value.startsWith('category:') ? value.substring(9) : null,
          byCategory: value == 'breakdown' || value == 'all',
        );
        return;
    }
  }

  void _askTravelScope() {
    final choices = <Map<String, dynamic>>[
      {'label': 'ของฉัน', 'value': 'self'},
      if ((_travelSummaryOptions['departments'] as List? ?? []).isNotEmpty)
        {'label': 'แผนก', 'value': 'department'},
      if ((_travelSummaryOptions['divisions'] as List? ?? []).isNotEmpty)
        {'label': 'ฝ่าย', 'value': 'division'},
    ];
    _showTravelChoices('scope', 'ต้องการดูยอดของใครหรือหน่วยงานใด?', choices);
  }

  void _askTravelBreakdown() {
    _showTravelChoices('breakdown', 'เลือกวิธีแสดงยอดเบิก', [
      {'label': 'ยอดรวมทั้งหมด', 'value': 'total'},
      {'label': 'แยกตามประเภทค่าใช้จ่าย', 'value': 'breakdown'},
      {'label': 'ค่าน้ำมัน/ค่าเดินทาง', 'value': 'category:fuel'},
      {'label': 'ค่าห้องพัก', 'value': 'category:lodging'},
      {'label': 'ค่าทางด่วน', 'value': 'category:toll'},
      {'label': 'ค่าจอดรถ', 'value': 'category:parking'},
      {'label': 'ค่าขนส่งสาธารณะ', 'value': 'category:transport'},
    ]);
  }

  Future<void> _loadTravelSummary({
    required String? category,
    required bool byCategory,
  }) async {
    final from = _travelSummaryFrom!;
    final to = _travelSummaryTo!;
    dynamic result;
    try {
      result = await _api.post(
        '/api/company/travel-claims/assistant/summary',
        body: {
          'from':
              '${from.year.toString().padLeft(4, '0')}-${from.month.toString().padLeft(2, '0')}-${from.day.toString().padLeft(2, '0')}',
          'to':
              '${to.year.toString().padLeft(4, '0')}-${to.month.toString().padLeft(2, '0')}-${to.day.toString().padLeft(2, '0')}',
          'scope': _travelSummaryScope,
          'orgUnitId': _travelSummaryOrgUnitId,
          'category': category,
          'breakdownByCategory': byCategory,
        },
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _messages.add(
            'สรุปยอดเบิกเดินทางไม่ได้ กรุณาลองเลือกวิธีสรุปอีกครั้ง',
          ),
        );
      }
      return;
    }
    if (!mounted || result is! Map) return;
    final categories = (result['categories'] as List? ?? []).whereType<Map>();
    final groups = (result['groups'] as List? ?? []).whereType<Map>().toList();
    final monthText =
        '${from.day.toString().padLeft(2, '0')}/${from.month.toString().padLeft(2, '0')}/${from.year + 543}–${to.day.toString().padLeft(2, '0')}/${to.month.toString().padLeft(2, '0')}/${to.year + 543}';
    final scopeText = switch (_travelSummaryScope) {
      'department' =>
        _travelSummaryOrgUnitName == null
            ? 'ทุกแผนกที่คุณมีสิทธิ์ดู'
            : 'แผนก $_travelSummaryOrgUnitName',
      'division' =>
        _travelSummaryOrgUnitName == null
            ? 'ทุกฝ่ายที่คุณมีสิทธิ์ดู'
            : 'ฝ่าย $_travelSummaryOrgUnitName',
      _ => 'ของฉัน',
    };
    String money(Object? amount) =>
        (amount is num ? amount : num.tryParse('$amount') ?? 0).toStringAsFixed(
          2,
        );
    final lines = <String>[
      'สรุปเบิกค่าเดินทาง $scopeText ($monthText)',
      'ยอดรวม ${money(result['total'])} บาท จาก ${result['claimCount'] ?? 0} รายการ',
      for (final item in categories)
        '• ${item['name']}: ${money(item['amount'])} บาท',
      if (_travelSummaryScope != 'self')
        for (final group in groups)
          '• ${group['name']}: ${money(group['total'])} บาท (${group['claimCount']} รายการ)',
      if ((result['claimCount'] as num? ?? 0) == 0)
        'ไม่พบรายการเบิกในช่วงเวลานี้',
    ];
    setState(() {
      _travelSummaryStage = null;
      _travelSummaryChoices = [];
      _choiceOptions = [];
      _choiceMessageIndex = null;
      _messages.add(lines.join('\n'));
    });
  }

  @override
  void initState() {
    super.initState();
    _connectNotifications();
    aiChatSettingsRevision.addListener(_loadSettings);
    _loadSettings();
    _settingsTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _loadSettings(),
    );
  }

  void _connectNotifications() {
    if (!mounted) return;
    _notificationSubscription = _api.notificationStream().listen(
      (event) {
        try {
          final payload = jsonDecode(event);
          if (payload is! Map || payload['items'] is! List || !mounted) return;
          setState(() {
            _notificationItems = (payload['items'] as List)
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList();
            _notificationRetry = 0;
          });
          notificationRevision.value++;
        } catch (_) {
          /* Ignore malformed events and retain the last valid state. */
        }
      },
      onError: (_) => _reconnectNotifications(),
      onDone: _reconnectNotifications,
      cancelOnError: true,
    );
  }

  void _reconnectNotifications() {
    if (!mounted || _notificationReconnect?.isActive == true) return;
    final delay = _notificationRetry == 0
        ? 1
        : min(30, 1 << min(_notificationRetry, 5));
    _notificationRetry++;
    _notificationReconnect = Timer(
      Duration(seconds: delay),
      _connectNotifications,
    );
  }

  Future<void> _showNotifications() async {
    final items = List<Map<String, dynamic>>.from(_notificationItems);
    final approvalDetails =
        items.any((item) => item['sourceType'] == 'TRAVEL_APPROVAL_REQUESTED')
        ? _api.get('/api/company/travel-claims/approval-inbox')
        : Future.value(<dynamic>[]);
    final purchaseDetails =
        items.any(
          (item) => item['sourceType'] == 'PURCHASE_APPROVAL_STEP_REQUESTED',
        )
        ? _api.get('/api/company/purchase-approval/inbox')
        : Future.value(<String, dynamic>{'items': []});
    await showAssistantDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('แจ้งเตือนของฉัน'),
            SizedBox(height: 16),
            Divider(height: 1, thickness: .6),
          ],
        ),
        content: SizedBox(
          width: 500,
          height: items.isEmpty ? null : 350,
          child: items.isEmpty
              ? const Text('ไม่มีแจ้งเตือนที่ยังไม่ได้อ่าน')
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const Divider(thickness: .6),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return ListTile(
                      title: Text('${item['title'] ?? ''}'),
                      subtitle:
                          item['sourceType'] ==
                              'PURCHASE_APPROVAL_STEP_REQUESTED'
                          ? FutureBuilder<dynamic>(
                              future: purchaseDetails,
                              builder: (context, snapshot) {
                                final data = snapshot.data;
                                final rows =
                                    data is Map && data['items'] is List
                                    ? (data['items'] as List)
                                          .whereType<Map>()
                                          .where(
                                            (row) =>
                                                row['id'] == item['sourceId'],
                                          )
                                    : <Map>[];
                                if (rows.isEmpty)
                                  return Text('${item['message'] ?? ''}');
                                final purchase = rows.first;
                                final rawDate = DateTime.tryParse(
                                  '${purchase['submittedAt'] ?? ''}',
                                );
                                final date = rawDate?.toLocal();
                                final formatted = date == null
                                    ? '-'
                                    : '${CompanyDateFormatter.formatDateByYearFormat(date, companySetupController.current?.yearFormat ?? 'AD')} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
                                final nickname =
                                    '${purchase['ownerNickname'] ?? ''}'.trim();
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('${item['message'] ?? ''}'),
                                    Text(
                                      '${purchase['department'] ?? '-'} / ${purchase['ownerName'] ?? '-'}${nickname.isEmpty ? '' : ' ($nickname)'}',
                                    ),
                                    Text('วันที่-เวลาขออนุมัติ: $formatted'),
                                  ],
                                );
                              },
                            )
                          : item['sourceType'] == 'TRAVEL_APPROVAL_REQUESTED'
                          ? FutureBuilder<dynamic>(
                              future: approvalDetails,
                              builder: (context, snapshot) {
                                final candidates = snapshot.data is List
                                    ? (snapshot.data as List)
                                          .whereType<Map>()
                                          .where(
                                            (row) =>
                                                row['id'] == item['sourceId'],
                                          )
                                    : <Map>[];
                                if (candidates.isEmpty)
                                  return Text('${item['message'] ?? ''}');
                                final claim = candidates.first;
                                final rawDate = DateTime.tryParse(
                                  '${claim['submittedAt'] ?? ''}',
                                );
                                final localDate = rawDate?.isUtc == true
                                    ? rawDate!.toLocal()
                                    : rawDate;
                                final date = localDate == null
                                    ? '–'
                                    : '${CompanyDateFormatter.formatDateByYearFormat(localDate, companySetupController.current?.yearFormat ?? 'AD')} ${localDate.hour.toString().padLeft(2, '0')}:${localDate.minute.toString().padLeft(2, '0')}';
                                final amount = ((claim['total'] as num?) ?? 0)
                                    .toStringAsFixed(2)
                                    .replaceAllMapped(
                                      RegExp(r'\B(?=(\d{3})+(?!\d))'),
                                      (_) => ',',
                                    );
                                final primary =
                                    workspaceThemeController.value.primary;
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('${item['message'] ?? ''}'),
                                    Text(
                                      '${claim['department'] ?? '–'} / ${claim['ownerName'] ?? '–'}',
                                    ),
                                    Text('วันที่–เวลาขออนุมัติ: $date'),
                                    const SizedBox(height: 4),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: primary.withValues(alpha: .12),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        'รวมเงิน $amount บาท',
                                        style: TextStyle(
                                          color: primary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            )
                          : Text('${item['message'] ?? ''}'),
                      trailing: Wrap(
                        spacing: 4,
                        children: [
                          if (item['sourceType'] == 'TRAVEL_APPROVAL_REQUESTED')
                            TextButton(
                              onPressed: () {
                                Navigator.pop(dialog);
                                _openApprovalNotification(item);
                              },
                              child: const Text('ดูเอกสาร'),
                            ),
                          if (item['sourceType'] ==
                                  'TRAVEL_APPROVAL_RETURNED' &&
                              item['sourceId'] is num &&
                              item['notificationId'] is num)
                            TextButton(
                              onPressed: () {
                                Navigator.pop(dialog);
                                appRouter.go(
                                  '/company/my-system/travel?claimId=${item['sourceId']}&notificationId=${item['notificationId']}',
                                );
                              },
                              child: const Text('ดำเนินการ'),
                            ),
                          if (item['sourceType'] ==
                                  'PURCHASE_REQUEST_APPROVAL_REQUESTED' ||
                              item['sourceType'] == 'PURCHASE_REQUEST_APPROVED')
                            TextButton(
                              onPressed: () {
                                Navigator.pop(dialog);
                                appRouter.go(
                                  '/company/my-system/purchase-sc-request',
                                );
                              },
                              child: const Text('ดูเอกสาร'),
                            ),
                          if (item['sourceType'] ==
                              'PURCHASE_APPROVAL_STEP_REQUESTED')
                            TextButton(
                              onPressed: () async {
                                try {
                                  final data = await purchaseDetails;
                                  if (!dialog.mounted) return;
                                  final rows =
                                      data is Map && data['items'] is List
                                      ? (data['items'] as List)
                                            .whereType<Map>()
                                            .where(
                                              (row) =>
                                                  row['id'] == item['sourceId'],
                                            )
                                      : <Map>[];
                                  if (rows.isEmpty) {
                                    ScaffoldMessenger.of(dialog).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'ไม่พบเอกสารที่รออนุมัติ',
                                        ),
                                      ),
                                    );
                                    return;
                                  }
                                  final summary = Map<String, dynamic>.from(
                                    rows.first,
                                  );
                                  Navigator.pop(dialog);
                                  if (!mounted) return;
                                  await showDialog<void>(
                                    context: context,
                                    builder: (_) =>
                                        PurchaseApprovalDetailDialog(
                                          api: _api,
                                          summary: summary,
                                        ),
                                  );
                                } catch (_) {
                                  if (dialog.mounted)
                                    ScaffoldMessenger.of(dialog).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'ไม่สามารถเปิดเอกสารได้ กรุณาลองใหม่',
                                        ),
                                      ),
                                    );
                                }
                              },
                              child: const Text('ดูเอกสาร'),
                            ),
                          if (item['sourceType'] !=
                                  'TRAVEL_APPROVAL_REQUESTED' &&
                              item['sourceType'] !=
                                  'PURCHASE_APPROVAL_STEP_REQUESTED')
                            TextButton(
                              onPressed: () async {
                                try {
                                  await _api.post(
                                    '/api/notifications/${item['notificationId']}/read',
                                  );
                                  if (mounted)
                                    setState(
                                      () => _notificationItems.removeWhere(
                                        (x) =>
                                            x['notificationId'] ==
                                            item['notificationId'],
                                      ),
                                    );
                                  if (dialog.mounted) Navigator.pop(dialog);
                                } catch (_) {
                                  if (dialog.mounted)
                                    ScaffoldMessenger.of(dialog).showSnackBar(
                                      const SnackBar(
                                        content: Text('บันทึกการอ่านไม่สำเร็จ'),
                                      ),
                                    );
                                }
                              },
                              child: const Text('รับทราบ'),
                            ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('ปิด'),
          ),
        ],
      ),
    );
  }

  Future<void> _openApprovalNotification(
    Map<String, dynamic> notification,
  ) async {
    try {
      final response = await _api.get(
        '/api/company/travel-claims/approval-inbox',
      );
      if (!mounted) return;
      final sourceId = notification['sourceId'];
      final matches = (response as List).whereType<Map>().where(
        (item) => item['id'] == sourceId,
      );
      if (matches.isEmpty) {
        showTimedSnackBar(
          context,
          message: 'ไม่พบเอกสารที่รอคุณอนุมัติ กรุณาโหลดแจ้งเตือนใหม่',
          error: true,
        );
        return;
      }
      final result = await showAssistantDialog<String>(
        context: context,
        builder: (_) => TravelApprovalDetailDialog(
          api: _api,
          summary: Map<String, dynamic>.from(matches.first),
        ),
      );
      if (result != null && mounted) {
        notificationRevision.value++;
        showTimedSnackBar(
          context,
          message: travelApprovalResultMessage(result),
        );
      }
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'เปิดเอกสารไม่สำเร็จ กรุณาลองอีกครั้ง',
          error: true,
        );
    }
  }

  Future<void> _loadSettings() async {
    final request = ++_settingsRequest;
    try {
      final result = await _api.get('/api/assistant/settings');
      if (result is! Map || result['settings'] is! Map) {
        throw StateError('Invalid settings');
      }
      final s = result['settings'] as Map;
      Uint8List? image;
      if (s['enabled'] == true && result['hasImage'] == true) {
        try {
          image = Uint8List.fromList(
            await _api.getBytes('/api/assistant/image'),
          );
        } catch (_) {}
      }
      if (!mounted || request != _settingsRequest) return;
      final periods = <AssistantGreetingPeriod>[];
      for (final key in [
        'morning',
        'lateMorning',
        'afternoon',
        'evening',
        'night',
      ]) {
        final start = AssistantGreetingPeriod.parseTime(
          '${s['${key}Start'] ?? ''}',
        );
        final end = AssistantGreetingPeriod.parseTime(
          '${s['${key}End'] ?? ''}',
        );
        if (start != null && end != null) {
          periods.add(
            AssistantGreetingPeriod(
              startMinute: start,
              endMinute: end,
              text: '${s['${key}Text'] ?? ''}',
            ),
          );
        }
      }
      final greeting = assistantGreeting(
        mode: s['greetingMode'] == 2 ? 2 : 1,
        now: DateTime.now(),
        nickname: '${s['nickname'] ?? ''}',
        pronoun: '${s['pronoun'] ?? ''}',
        periods: periods,
      );
      setState(() {
        _enabled = s['enabled'] == true;
        _pronoun = '${s['pronoun'] ?? ''}'.trim().isEmpty
            ? 'ผู้ช่วย'
            : '${s['pronoun']}'.trim();
        _nickname = '${s['nickname'] ?? ''}'.trim();
        _name = '${s['name'] ?? 'ผู้ช่วย AI'}';
        _showUserImage = s['showUserImage'] == true;
        _showAiImage = s['showAiImage'] == true;
        _aiImage = image;
        if (_messages.isEmpty) {
          _messages.add(greeting);
        } else {
          _messages[0] = greeting;
        }
        if (!_enabled) {
          _open = false;
        }
      });
    } catch (_) {
      if (mounted && request == _settingsRequest) {
        setState(() {
          _enabled = false;
          _open = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _notificationReconnect?.cancel();
    _notificationSubscription?.cancel();
    _settingsTimer?.cancel();
    aiChatSettingsRevision.removeListener(_loadSettings);
    _api.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _lookupSerial(String serial) async {
    final result = await _api.get(
      '/api/assistant/stock/serial',
      query: {'serial': serial.trim()},
    );
    if (!mounted) return;
    final items = result is Map && result['items'] is List
        ? result['items'] as List
        : const [];
    if (items.isEmpty) {
      setState(() {
        _waitingForSerial = true;
        _messages.add(
          'ไม่พบ Serial ที่ระบุในข้อมูลที่คุณมีสิทธิ์ กรุณาตรวจสอบและพิมพ์ใหม่ หรือพิมพ์ ยกเลิก',
        );
      });
      return;
    }
    String date(dynamic value) {
      final d = DateTime.tryParse('$value');
      return d == null
          ? '-'
          : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    }

    String serialStatus(dynamic value) => switch ('$value') {
      'IN_STOCK' => 'อยู่ในสต๊อก',
      'RESERVED' => 'จองแล้ว',
      'ISSUED' => 'เบิกจ่ายแล้ว',
      'SOLD' => 'ขายแล้ว',
      'INSTALLED' => 'ติดตั้งแล้ว',
      'REPAIR' => 'อยู่ระหว่างซ่อม',
      'RETIRED' => 'เลิกใช้งาน',
      _ => '$value',
    };

    final messages = items
        .whereType<Map>()
        .map((item) {
          final warranties = item['warranties'] is List
              ? item['warranties'] as List
              : const [];
          final details = warranties
              .whereType<Map>()
              .map((w) {
                final type = w['coverage'] == 'CUSTOMER'
                    ? 'ประกันลูกค้า'
                    : w['coverage'] == 'SUPPLIER'
                    ? 'ประกันผู้ขาย'
                    : 'ประกัน ${w['coverage']}';
                final mode = '${w['mode']}';
                if (mode == 'NONE') return '$type: ไม่มีประกัน';
                if (mode == 'LIFETIME') return '$type: ตลอดอายุ';
                if (w['expires'] == null) return '$type: ไม่พบวันหมดประกัน';
                final expiry = DateTime.tryParse('${w['expires']}');
                final today = DateTime.now();
                final expired =
                    expiry != null &&
                    DateTime(
                      expiry.year,
                      expiry.month,
                      expiry.day,
                    ).isBefore(DateTime(today.year, today.month, today.day));
                return '$type: ${expired ? 'หมดประกัน' : 'ถึงวันที่'} ${date(w['expires'])}';
              })
              .join('\n');
          final history = item['history'] is List
              ? item['history'] as List
              : const [];
          final events = history
              .whereType<Map>()
              .map(
                (event) =>
                    '${date(event['date'])} • ${serialStatus(event['status'] ?? '-')}',
              )
              .join('\n');
          return 'อุปกรณ์: ${item['name']}\nSerial: ${item['serial']}\nสถานะ: ${serialStatus(item['status'] ?? '-')}\n${details.isEmpty ? 'ไม่พบข้อมูลประกันที่ใช้งาน' : details}\nประวัติ Serial (ล่าสุดไม่เกิน 20 รายการ):\n${events.isEmpty ? 'ไม่พบประวัติ' : events}';
        })
        .join('\n\n');
    setState(() {
      _waitingForSerial = false;
      _messages.add(messages);
    });
  }

  Future<void> _lookupSerialHistory(String serial) async {
    final result = await _api.get(
      '/api/service/requests/assistant/serial-history',
      query: {'serial': serial.trim()},
    );
    if (!mounted) return;
    final items = result is Map && result['items'] is List
        ? result['items'] as List
        : const [];
    final rows = items
        .whereType<Map>()
        .map(
          (r) =>
              '${r['requestNo']} • ${r['subject']} • ${_status(r['statusCode']?.toString())}',
        )
        .join('\n');
    setState(() {
      _waitingForSerial = false;
      _messages.add(
        rows.isEmpty
            ? 'ไม่พบงานซ่อมสำหรับ Serial นี้ในขอบเขตที่คุณมีสิทธิ์ ใบงานเก่าที่ไม่ได้ระบุ Serial จะไม่ปรากฏ'
            : 'งานซ่อมตามสิทธิ์ของคุณ (ไม่เกิน 20 รายการ):\n$rows',
      );
    });
  }

  Future<void> _send() async {
    final userText = _text.text.trim();
    if (userText.isEmpty || _busy) return;
    var text = userText;
    setState(() {
      _busy = true;
      _userMessageIndices.add(_messages.length);
      _messages.add('คุณ: $userText');
      _text.clear();
      _showCreateLink = false;
      _reportReady = false;
    });
    final firstReplyIndex = _messages.length;
    try {
      if (_guideStage != null) {
        if (userText == 'ยกเลิก') {
          setState(() {
            _guideStage = null;
            _guideChoices = [];
            _choiceOptions = [];
            _choiceMessageIndex = null;
            _messages.add('ยกเลิกการแนะนำเมนูแล้ว');
          });
          return;
        }
        if (_guideStage == 'help_query') {
          setState(() {
            _guideStage = null;
            _choiceOptions = [];
            _choiceMessageIndex = null;
          });
          await _searchGuide(userText);
          return;
        }
        final number = int.tryParse(userText);
        var chosen =
            number != null && number > 0 && number <= _choiceOptions.length
            ? number - 1
            : _choiceOptions.indexOf(userText);
        if (chosen < 0) {
          final matching = <int>[
            for (var i = 0; i < _choiceOptions.length; i++)
              if (_choiceOptions[i].toLowerCase().contains(
                userText.toLowerCase(),
              ))
                i,
          ];
          if (matching.length == 1) chosen = matching.first;
        }
        if (chosen < 0 && _guideStage == 'help') {
          setState(() {
            _guideStage = null;
            _choiceOptions = [];
            _choiceMessageIndex = null;
          });
          await _searchGuide(userText);
          return;
        }
        if (chosen < 0 || chosen >= _guideChoices.length) {
          setState(() {
            _messages.add(
              '$_pronoun ไม่พบหรือไม่เข้าใจรายการที่พิมพ์\nกรุณาเลือกหรือพิมพ์หมายเลขอีกครั้ง หรือพิมพ์ ยกเลิก\n${_numbered(_choiceOptions)}',
            );
            _choiceMessageIndex = _messages.length - 1;
          });
          return;
        }
        final choice = _guideChoices[chosen];
        if (_guideStage == 'help') {
          if (chosen == 1) {
            await _askGuideSystems();
            return;
          }
          setState(() {
            _guideStage = 'help_query';
            _guideChoices = [];
            _choiceOptions = [];
            _choiceMessageIndex = null;
            _messages.add(switch (chosen) {
              2 => 'พิมพ์ชื่อเมนูที่ต้องการเข้า เช่น เบิกค่าเดินทาง',
              3 => 'พิมพ์ชื่อเมนูหรืองานที่ต้องการทำได้เลย',
              4 => 'บอกสั้น ๆ ว่าต้องการทำงานเรื่องอะไร',
              5 => 'บอกชื่อเมนูหรือปัญหาที่พบ แล้วผู้ช่วยจะช่วยหาให้',
              _ => 'พิมพ์ชื่อเมนูหรืองานที่ต้องการทำได้เลย',
            });
          });
        } else if (_guideStage == 'systems') {
          await _showGuideMenus('${choice['projectCode']}');
        } else {
          setState(() {
            _guideStage = null;
            _guideChoices = [];
            _choiceOptions = [];
            _choiceMessageIndex = null;
          });
          await _openGuidedMenu(choice);
        }
        return;
      }
      if (_travelSummaryStage != null) {
        await _handleTravelSummaryChoice(userText);
        return;
      }
      if (_meetingIntent != null) {
        if (userText.trim() == 'ยกเลิก') {
          _resetMeeting();
          setState(() => _messages.add('ยกเลิกการทำรายการในแชตแล้ว'));
        } else {
          await _advanceMeeting(userText);
        }
        return;
      }
      if (_waitingForSerial) {
        if (userText == 'ยกเลิก') {
          setState(() {
            _waitingForSerial = false;
            _messages.add('ยกเลิกการค้นหา Serial แล้ว');
          });
          return;
        }
        if (_serialCombined) {
          await _lookupSerial(userText);
          if (!_waitingForSerial) {
            await _lookupSerialHistory(userText);
          }
        } else if (_serialForHistory) {
          await _lookupSerialHistory(userText);
        } else {
          await _lookupSerial(userText);
        }
        return;
      }
      String? selectedCapability;
      if (_pendingCapabilityQuestion != null) {
        if (userText == 'ยกเลิก') {
          setState(() {
            _pendingCapabilityQuestion = null;
            _pendingCapabilityCodes = [];
            _choiceOptions = [];
            _choiceMessageIndex = null;
            _messages.add('ยกเลิกการเลือกความสามารถแล้ว');
          });
          return;
        }
        final choice = _selectedChoice(userText);
        final number = int.tryParse(userText);
        final index =
            number != null && number > 0 && number <= _choiceOptions.length
            ? number - 1
            : choice == null ||
                  _choiceOptions.where((option) => option == choice).length != 1
            ? -1
            : _choiceOptions.indexOf(choice);
        if (index < 0 || index >= _pendingCapabilityCodes.length) {
          setState(() {
            _messages.add(
              'ไม่พบหรือไม่เข้าใจรายการที่พิมพ์\nกรุณาเลือกรายการด้านล่าง หรือพิมพ์หมายเลขอีกครั้ง (พิมพ์ ยกเลิก เพื่อออก)\n${_numbered(_choiceOptions)}',
            );
            _choiceMessageIndex = _messages.length - 1;
          });
          return;
        }
        selectedCapability = _pendingCapabilityCodes[index];
        text = _pendingCapabilityQuestion!;
        setState(() {
          _pendingCapabilityQuestion = null;
          _pendingCapabilityCodes = [];
          _choiceOptions = [];
          _choiceMessageIndex = null;
        });
      }
      if (_draftKey != null && _draftSubject == null) {
        final selected = _selectedChoice(text);
        if (selected == null) {
          final matching = _matchingSubjects(text);
          if (matching.isEmpty) {
            try {
              await _api.post(
                '/api/assistant/repair/unmatched-subject',
                body: {'text': text},
                timeout: const Duration(seconds: 3),
              );
            } catch (_) {
              // Recording is best-effort and must not interrupt the repair flow.
            }
            if (!mounted) return;
          }
          setState(() {
            if (matching.isNotEmpty) _choiceOptions = matching;
            _messages.add(
              matching.isEmpty
                  ? 'ไม่พบหรือไม่เข้าใจหัวข้อที่พิมพ์\nกรุณาเลือกรายการด้านล่าง หรือพิมพ์อาการอีกครั้ง:\n${_numbered(_choiceOptions)}'
                  : 'เลือกหัวข้อที่ใกล้เคียง โดยกดรายการหรือพิมพ์หมายเลข:\n${_numbered(matching)}',
            );
            _choiceMessageIndex = _choiceOptions.isEmpty
                ? null
                : _messages.length - 1;
          });
          return;
        }
        setState(() {
          _draftSubject = selected;
          _choiceOptions = _equipmentOptions.keys.toList();
          _messages.add(
            'ต้องการอ้างอิงอุปกรณ์หรือไม่? ${_requireEquipment ? 'กรุณาเลือกอุปกรณ์' : 'เลือกอุปกรณ์ หรือกดปุ่ม ไม่ระบุอุปกรณ์'}\n${_numbered(_choiceOptions)}',
          );
          _choiceMessageIndex = _choiceOptions.isEmpty
              ? null
              : _messages.length - 1;
        });
        return;
      }
      if (_draftKey != null && _draftSubject != null && !_equipmentAnswered) {
        final item = _equipmentOptions[_selectedChoice(text) ?? text];
        if (item == null &&
            !(!_requireEquipment && (text == 'ไม่ระบุ' || text == 'ไม่มี'))) {
          final matching = _equipmentOptions.keys
              .where((name) => name.toLowerCase().contains(text.toLowerCase()))
              .toList();
          setState(() {
            if (matching.isNotEmpty) _choiceOptions = matching;
            _messages.add(
              matching.isEmpty
                  ? 'ไม่พบหรือไม่เข้าใจอุปกรณ์ที่พิมพ์\nกรุณาเลือกรายการด้านล่าง หรือพิมพ์ชื่ออีกครั้ง:\n${_numbered(_choiceOptions)}'
                  : 'เลือกอุปกรณ์โดยกดรายการหรือพิมพ์หมายเลข:\n${_numbered(matching)}',
            );
            _choiceMessageIndex = _choiceOptions.isEmpty
                ? null
                : _messages.length - 1;
          });
          return;
        }
        setState(() {
          _draftEquipment = item;
          _equipmentAnswered = true;
          _serialAnswered = item == null;
          _choiceOptions = [];
          _choiceMessageIndex = null;
          _messages.add(
            item == null
                ? 'กรุณาระบุรายละเอียดงานซ่อม'
                : 'ระบุ Serial ของอุปกรณ์ หรือกดปุ่ม ไม่ระบุ Serial',
          );
        });
        return;
      }
      if (_draftKey != null && _equipmentAnswered && !_serialAnswered) {
        setState(() {
          _draftEquipmentSerial = text == 'ไม่ระบุ' || text == 'ไม่มี'
              ? null
              : text.trim();
          _serialAnswered = true;
          _messages.add('กรุณาระบุรายละเอียดงานซ่อม');
        });
        return;
      }
      if (_draftKey != null && _draftDetail == null) {
        setState(() {
          _draftDetail = text;
          _messages.add(
            _requirePhoto
                ? 'บริษัทกำหนดให้แนบรูป กรุณากดแนบรูป'
                : 'มีรูปถ่ายที่ต้องการแนบหรือไม่?',
          );
        });
        return;
      }
      if (_draftKey != null && !_photoAnswered) {
        setState(
          () => _messages.add('กรุณาเลือกแนบรูป หรือเลือกไม่มีรูปด้านล่าง'),
        );
        return;
      }
      if (_draftKey != null) {
        setState(
          () => _messages.add(
            'กรุณาตรวจสอบข้อมูล แล้วกดยืนยันหรือยกเลิกการแจ้งซ่อม',
          ),
        );
        return;
      }
      final response = await _api.post(
        '/api/assistant/message',
        body: {
          'text': text,
          'selectedCapability': selectedCapability,
          'context': _intentContext,
        },
        timeout: const Duration(seconds: 120),
      );
      if (!mounted) return;
      final intent = response is Map ? response['intent'] : null;
      if (selectedCapability == null && intent != 'ambiguous') {
        if (_intentContext.length == 3) _intentContext.removeAt(0);
        _intentContext.add(text);
      }
      if (intent == 'greeting') {
        setState(() {
          _activeAgentId = null;
          _activeAgentImage = null;
          _messages.add('สวัสดี มีอะไรให้ $_pronoun ช่วยไหม');
        });
        return;
      }
      if (intent == 'ambiguous' &&
          response is Map &&
          response['choices'] is List) {
        final choices = (response['choices'] as List)
            .whereType<Map>()
            .where(
              (entry) => entry['code'] is String && entry['name'] is String,
            )
            .toList();
        if (choices.length >= 2) {
          setState(() {
            _pendingCapabilityQuestion = text;
            _pendingCapabilityCodes = choices
                .map((entry) => entry['code'] as String)
                .toList();
            _choiceOptions = choices
                .map((entry) => entry['name'] as String)
                .toList();
            _messages.add(
              'คำถามนี้ตรงกับหลายความสามารถ กรุณาเลือกโดยกดรายการหรือพิมพ์หมายเลข:\n${_numbered(_choiceOptions)}',
            );
            _choiceMessageIndex = _messages.length - 1;
          });
          return;
        }
      }
      if (intent is String &&
          !{
            'unknown',
            'none',
            'denied',
            'ambiguous',
            'unavailable',
          }.contains(intent)) {
        _feedbackText = text;
        _feedbackSkill = intent;
        await _recordCommand(text, intent);
        if (!mounted) return;
      }
      final agent = response is Map ? response['agent'] : null;
      if (agent is Map &&
          agent['id'] is String &&
          agent['greeting'] is String &&
          _activeAgentId != agent['id']) {
        Uint8List? image;
        try {
          image = Uint8List.fromList(
            await _api.getBytes('/api/assistant/agents/${agent['id']}/image'),
          );
        } catch (_) {}
        if (!mounted) return;
        setState(() {
          _activeAgentId = agent['id'] as String;
          _activeAgentImage = image;
          if (image != null) _messageAgentImages[_messages.length] = image;
          _messages.add(agent['greeting'] as String);
        });
      }
      if (intent == 'core.menu_guide') {
        if (response is Map && response['smartHelp'] == true) {
          _showSmartHelp();
          return;
        }
        if (RegExp(
          r'^(จะใช้งาน|ใช้งาน|คีย์ข้อมูล|ทำงาน)$',
        ).hasMatch(text.replaceAll(RegExp(r'\s+'), ''))) {
          await _askGuideSystems();
          return;
        }
        await _searchGuide(text);
        return;
      }
      if (_meetingFields.containsKey(intent)) {
        _meetingIntent = intent as String;
        final required = response['requiredParameters'];
        _requiredMeetingFields = required is List
            ? required
                  .whereType<String>()
                  .where(_slotNames.containsKey)
                  .toList()
            : _meetingFields[intent]!;
        final values = response['parameters'];
        _meetingValues.clear();
        if (values is Map) {
          for (final entry in values.entries) {
            if (entry.key is String && entry.value is String) {
              _meetingValues[entry.key as String] = entry.value as String;
            }
          }
        }
        await _advanceMeeting(null);
        return;
      }
      if (intent == 'unknown') {
        setState(
          () => _messages.add(
            'ยังระบุงานไม่ได้ ช่วยบอกเพิ่มว่าต้องการให้ทำอะไร เช่น ตรวจห้องว่าง จอง เปลี่ยนเวลา หรือยกเลิกการจอง',
          ),
        );
        return;
      }
      if (intent == 'travel.claim_summary') {
        await _startTravelSummary();
        return;
      }
      if (intent == 'meeting.own_bookings' || intent == 'meeting.invitations') {
        final result = await _api.get(
          intent == 'meeting.own_bookings'
              ? '/api/assistant/meeting/bookings'
              : '/api/assistant/meeting/invitations',
        );
        if (!mounted) return;
        final items = result is Map && result['items'] is List
            ? result['items'] as List
            : const [];
        final now = DateTime.now();
        final filtered = items.whereType<Map>().where((x) {
          if (!text.contains('วันนี้')) return true;
          final date = DateTime.tryParse('${x['startDateTime'] ?? ''}');
          return date != null &&
              date.year == now.year &&
              date.month == now.month &&
              date.day == now.day;
        });
        String displayDate(Object? value) {
          final d = DateTime.tryParse('$value');
          if (d == null) return '-';
          return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
        }

        final rows = filtered
            .map(
              (x) =>
                  '${x['subject'] ?? '-'} • ${x['roomName'] ?? x['roomNameTh'] ?? '-'} • ${displayDate(x['startDateTime'])} • ${x['status'] ?? x['invitationStatus'] ?? '-'}',
            )
            .join('\n');
        setState(
          () => _messages.add(
            rows.isEmpty
                ? 'ไม่พบรายการของคุณ'
                : 'รายการที่จะมาถึงของคุณ (ไม่เกิน 20 รายการ):\n$rows',
          ),
        );
        return;
      }
      if (intent == 'stock.serial_lookup' ||
          intent == 'repair.serial_history' ||
          intent == 'repair.serial_combined') {
        _serialCombined = intent == 'repair.serial_combined';
        _serialForHistory = intent == 'repair.serial_history';
        final match = RegExp(
          r'(?:serial|s/n|ซีเรียล)\s*[:#-]?\s*([a-zA-Z0-9][a-zA-Z0-9._/-]*)',
          caseSensitive: false,
        ).firstMatch(text);
        if (match != null) {
          if (_serialCombined) {
            await _lookupSerial(match.group(1)!);
            if (!_waitingForSerial) {
              await _lookupSerialHistory(match.group(1)!);
            }
          } else if (_serialForHistory) {
            await _lookupSerialHistory(match.group(1)!);
          } else {
            await _lookupSerial(match.group(1)!);
          }
        } else {
          setState(() {
            _waitingForSerial = true;
            _messages.add(
              'กรุณาระบุหมายเลข Serial ของอุปกรณ์ หรือพิมพ์ ยกเลิก',
            );
          });
        }
        return;
      }
      if (intent == 'repair.parts_cost') {
        final dates = RegExp(
          r'\b(\d{2})/(\d{2})/(\d{4})\b',
        ).allMatches(text).toList();
        if ((RegExp(r'\d').hasMatch(text) && dates.length != 2) ||
            dates.length > 2) {
          setState(
            () => _messages.add(
              'กรุณาระบุวันที่เริ่มและสิ้นสุดรูปแบบ dd/MM/yyyy หรือระบุ “เดือนนี้” / “ยอดสะสม”',
            ),
          );
          return;
        }
        final now = DateTime.now();
        final month = text.contains('เดือนนี้');
        var query = month
            ? {
                'from':
                    '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-01',
                'to':
                    '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
              }
            : <String, String>{};
        if (dates.length == 2) {
          String? parse(RegExpMatch m) {
            final day = int.parse(m[1]!),
                mon = int.parse(m[2]!),
                year = int.parse(m[3]!);
            if (year < 1 || year > 9998) return null;
            final date = DateTime(year, mon, day);
            if (date.year != year || date.month != mon || date.day != day) {
              return null;
            }
            return '${m[3]}-${m[2]}-${m[1]}';
          }

          final from = parse(dates[0]), to = parse(dates[1]);
          if (from == null || to == null || from.compareTo(to) > 0) {
            setState(() => _messages.add('ช่วงวันที่ไม่ถูกต้อง กรุณาระบุใหม่'));
            return;
          }
          query = {'from': from, 'to': to};
        }
        final result = await _api.get(
          '/api/service/requests/assistant/parts-cost',
          query: query,
        );
        final options = await _api.get(
          '/api/assistant/registry/repair.parts_cost/options',
        );
        if (mounted && result is Map && options is Map) {
          setState(() {
            _reportCode = 'repair.parts_cost';
            _reportQuery = query;
            _reportOptions = Map<String, dynamic>.from(options);
            _reportReady = true;
            _messages.add(
              'ต้นทุนอะไหล่${dates.length == 2
                  ? 'ตามช่วงวันที่'
                  : month
                  ? 'เดือนนี้'
                  : 'สะสม'} ${result['partsTotal']} บาท (${result['count']} งาน)\nไม่รวมค่าแรงและค่าบริการอื่น',
            );
          });
        }
        return;
      }
      if (intent == 'repair.pending') {
        final result = await _api.get(
          '/api/service/requests/assistant/pending',
        );
        if (!mounted) return;
        final items = result is Map && result['items'] is List
            ? result['items'] as List
            : const [];
        final rows = items
            .whereType<Map>()
            .map(
              (r) =>
                  '${r['requestNo']} • ${r['subject']} • ${_status(r['statusCode']?.toString())}',
            )
            .join('\n');
        setState(
          () => _messages.add(
            rows.isEmpty
                ? 'ไม่พบงานซ่อมรอรับ'
                : 'งานซ่อมรอรับ (ล่าสุดไม่เกิน 20 รายการ):\n$rows',
          ),
        );
        return;
      }
      if (intent == 'repair.track_own') {
        final result = await _api.get('/api/service/requests/assistant/self');
        final options = await _api.get(
          '/api/assistant/registry/repair.track_own/options',
        );
        if (!mounted) return;
        final items = result is Map && result['items'] is List
            ? result['items'] as List
            : const [];
        final rows = items
            .whereType<Map>()
            .map(
              (r) =>
                  '${r['requestNo']} • ${r['subject']} • ${_status(r['statusCode']?.toString())}',
            )
            .join('\n');
        setState(() {
          _reportCode = 'repair.track_own';
          _reportOptions = options is Map
              ? Map<String, dynamic>.from(options)
              : {};
          _reportReady = true;
          _messages.add(
            rows.isEmpty
                ? 'ไม่พบงานซ่อมที่คุณสร้าง'
                : 'งานซ่อมของคุณ (ล่าสุดไม่เกิน 20 รายการ):\n$rows',
          );
        });
      } else {
        if (intent == 'repair.create_own') {
          final lookup = await _api.get(
            '/api/service/requests/lookup',
            query: {'self': 'true'},
          );
          if (!mounted) return;
          if (lookup is! Map || lookup['subjects'] is! List) {
            throw StateError('ไม่พบหัวข้องานซ่อม');
          }
          _requirePhoto = lookup['attachmentRequired'] == true;
          _subjectOptions = (lookup['subjects'] as List)
              .whereType<Map>()
              .map((s) => '${s['name']}')
              .toList();
          _requireEquipment = lookup['requireEquipment'] == true;
          _equipmentOptions.clear();
          if (lookup['equipment'] is List) {
            for (final item in (lookup['equipment'] as List).whereType<Map>()) {
              final id = item['itemID'];
              if (id is int) {
                _equipmentOptions['${item['itemCode']} | ${item['itemName']}'] =
                    id;
              }
            }
          }
          if (_requireEquipment && _equipmentOptions.isEmpty) {
            setState(() {
              _messages.add('ไม่พบอุปกรณ์ กรุณาใช้หน้าแจ้งซ่อมปกติ');
              _showCreateLink = true;
            });
            return;
          }
          if (_subjectOptions.isEmpty) {
            setState(() {
              _messages.add('ไม่พบหัวข้องานซ่อม กรุณาใช้หน้าแจ้งซ่อมปกติ');
              _showCreateLink = true;
            });
            return;
          }
        }
        setState(() {
          if (intent == 'repair.create_own') {
            _draftKey = _newKey();
            _draftSubject = null;
            _choiceOptions = _matchingSubjects(text);
            _draftDetail = null;
            _draftEquipment = null;
            _draftEquipmentSerial = null;
            _serialAnswered = false;
            _equipmentAnswered = false;
            _photoAnswered = false;
            _draftImages.clear();
          }
          _messages.add(switch (intent) {
            'repair.create_own' =>
              _choiceOptions.isEmpty
                  ? 'กรุณาอธิบายอาการ เพื่อค้นหาหัวข้องานซ่อมที่ใกล้เคียง'
                  : 'เลือกหัวข้อที่ใกล้เคียง โดยกดรายการหรือพิมพ์หมายเลข:\n${_numbered(_choiceOptions)}',
            'denied' || 'none' =>
              'บัญชีหรือแพ็กเกจของคุณไม่มีสิทธิ์ใช้งานส่วนนี้ กรุณาติดต่อผู้ดูแลระบบ',
            'guide_unavailable' =>
              'ผู้ช่วยค้นหาเมนูยังไม่เปิดให้บัญชีนี้ กรุณาให้ผู้ดูแลเปิด “แนะนำเมนู” ในตั้งค่า AI',
            'ambiguous' =>
              'คำถามนี้ตรงกับหลายความสามารถ กรุณาระบุว่าต้องการแจ้งซ่อม ติดตามงาน หรือสอบถามต้นทุนอะไหล่',
            _ =>
              'ขออภัย ยังไม่เข้าใจ ลองพิมพ์ว่า “ติดตามงานซ่อมของฉัน” หรือ “แจ้งซ่อม”',
          });
          _choiceMessageIndex =
              intent == 'repair.create_own' && _choiceOptions.isNotEmpty
              ? _messages.length - 1
              : null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _messages.add(
            'ไม่สามารถใช้บริการ AI หรือโหลดงานซ่อมได้ กรุณาลองใหม่หรือใช้หน้าจอปกติ',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          if (_activeAgentImage != null) {
            for (var i = firstReplyIndex; i < _messages.length; i++) {
              if (!_userMessageIndices.contains(i)) {
                _messageAgentImages.putIfAbsent(i, () => _activeAgentImage!);
              }
            }
          }
          _busy = false;
        });
      }
    }
  }

  Future<void> _exportReport(String format) async {
    try {
      final options = await _api.get(
        '/api/assistant/registry/$_reportCode/options',
      );
      final key = {
        'pdf': 'allowPdf',
        'png': 'allowPng',
        'html': 'allowHtml',
      }[format];
      if (options is! Map || options[key] != true) {
        throw StateError('ไม่ได้รับสิทธิ์');
      }
      final path = switch (_reportCode) {
        'repair.track_own' => '/api/service/requests/assistant/self',
        'repair.create_own' =>
          '/api/service/requests/assistant/created/$_reportRequestId',
        _ => '/api/service/requests/assistant/parts-cost',
      };
      final result = await _api.get(
        path,
        query: _reportCode == 'repair.parts_cost' ? _reportQuery : null,
      );
      if (result is! Map) throw StateError('ไม่พบข้อมูล');
      if (_reportCode == 'repair.track_own') {
        final items = result['items'] is List
            ? result['items'] as List
            : const [];
        final rows = items
            .whereType<Map>()
            .map(
              (r) =>
                  '${r['requestNo']} • ${r['subject']} • ${_status(r['statusCode']?.toString())}',
            )
            .join('\n');
        await exportAssistantReport(
          format,
          'งานซ่อมของคุณ (ล่าสุดไม่เกิน 20 รายการ)\n${rows.isEmpty ? 'ไม่พบข้อมูล' : rows}',
        );
        return;
      }
      if (_reportCode == 'repair.create_own') {
        await exportAssistantReport(
          format,
          'แจ้งซ่อมสำเร็จ\nเลขที่: ${result['requestNo']}\nหัวข้อ: ${result['subject']}\nรายละเอียด: ${result['detail']}\nสถานะ: ${_status(result['statusCode']?.toString())}',
        );
        return;
      }
      String displayDate(String? value) {
        final date = DateTime.tryParse(value ?? '');
        if (date == null) return '-';
        return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year.toString().padLeft(4, '0')}';
      }

      final period = _reportQuery == null || _reportQuery!.isEmpty
          ? 'ยอดสะสม'
          : '${displayDate(_reportQuery!['from'])} - ${displayDate(_reportQuery!['to'])}';
      await exportAssistantReport(
        format,
        'สรุปต้นทุนอะไหล่งานซ่อม\nช่วงเวลา: $period\nขอบเขต: ${result['scope'] == 'company' ? 'ทั้งบริษัท' : 'ตามขอบเขตบริการตนเอง'}\nจำนวนงาน: ${result['count']}\nต้นทุนอะไหล่: ${result['partsTotal']} บาท\nไม่รวมค่าแรงและค่าบริการอื่น',
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _messages.add(
            'ไม่สามารถส่งออกรายงานได้ กรุณาตรวจสอบสิทธิ์แล้วลองใหม่',
          ),
        );
      }
    }
  }

  Future<void> _emailReport() async {
    final input = TextEditingController();
    final address = await showAssistantDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ส่งรายงานทางอีเมล'),
        content: TextField(
          controller: input,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'อีเมลผู้รับ'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, input.text.trim()),
            child: const Text('ตรวจสอบ'),
          ),
        ],
      ),
    );
    input.dispose();
    if (!mounted || address == null || address.isEmpty) return;
    final confirmed = await showAssistantDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ยืนยันส่งอีเมล'),
        content: Text('ส่งข้อมูลรายการนี้ไปที่ $address หรือไม่'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ยืนยันส่ง'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _api.post(
        '/api/service/requests/assistant/report/email',
        body: {
          'email': address,
          'confirmed': true,
          'from': _reportQuery?['from'],
          'to': _reportQuery?['to'],
          'capabilityCode': _reportCode,
          'requestId': _reportRequestId,
        },
      );
      if (mounted) setState(() => _messages.add('ส่งรายงานทางอีเมลแล้ว'));
    } catch (_) {
      if (mounted) {
        setState(
          () => _messages.add(
            'ส่งอีเมลไม่สำเร็จ กรุณาตรวจสอบอีเมล สิทธิ์ และการตั้งค่าอีเมลของบริษัท',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _newKey() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> _confirmDraft() async {
    if (_draftKey == null ||
        _draftSubject == null ||
        _draftDetail == null ||
        !_photoAnswered ||
        (_requirePhoto && _draftImages.isEmpty) ||
        _busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await _api.post(
        '/api/service/requests/assistant/self',
        body: {
          'subject': _draftSubject,
          'detail': _draftDetail,
          'requestKey': _draftKey,
          'equipmentItemId': _draftEquipment,
          'equipmentSerial': _draftEquipmentSerial,
          'images': _draftImages
              .map(
                (f) => {
                  'fileName': f.name,
                  'dataBase64': base64Encode(f.bytes!),
                },
              )
              .toList(),
        },
      );
      if (!mounted) return;
      setState(() {
        final date = DateTime.tryParse(
          '${result['requestDate'] ?? ''}',
        )?.toLocal();
        final formatted = date == null
            ? 'ไม่พบวันเวลาแจ้ง'
            : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
        _messages.add(
          'แจ้งซ่อมสำเร็จ\nเลขที่ ${result['requestNo']}\nวันที่-เวลาแจ้ง: $formatted\nทางเราจะเร่งดำเนินการตามที่คุณ${_nickname.isEmpty ? '' : ' $_nickname'} แจ้งงานเข้ามา',
        );
        _draftKey = null;
        _draftSubject = null;
        _draftDetail = null;
        _draftImages.clear();
      });
      try {
        final options = await _api.get(
          '/api/assistant/registry/repair.create_own/options',
        );
        if (mounted && options is Map && result['requestId'] is int) {
          setState(() {
            _reportCode = 'repair.create_own';
            _reportRequestId = result['requestId'] as int;
            _reportOptions = Map<String, dynamic>.from(options);
            _reportReady = true;
          });
        }
      } catch (_) {
        /* The saved request remains successful even when report options cannot be loaded. */
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _messages.add(
            'ไม่สามารถบันทึกได้ หากบริษัทบังคับแนบรูปหรือเลือกอุปกรณ์ กรุณาใช้หน้าแจ้งซ่อมปกติ',
          );
          _showCreateLink = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDraftImages() async {
    try {
      final result = await pickAssistantImages();
      if (!mounted || result == null) return;
      final files = result.files;
      final size = [
        ..._draftImages,
        ...files,
      ].fold<int>(0, (sum, f) => sum + f.size);
      if (files.any((f) => f.bytes == null || f.bytes!.isEmpty) ||
          _draftImages.length + files.length > 10 ||
          size > 25000000) {
        setState(
          () => _messages.add(
            'เลือกรูป JPG, PNG หรือ WEBP ได้ไม่เกิน 10 รูป และขนาดรวมไม่เกิน 25 MB',
          ),
        );
        return;
      }
      setState(() {
        _draftImages.addAll(files);
        _photoAnswered = true;
        _messages.add(
          'แนบรูปแล้ว ${_draftImages.length} รูป: ${_draftImages.map((f) => f.name).join(', ')}\n${_draftSummary()}',
        );
      });
    } catch (_) {
      if (mounted) {
        setState(() => _messages.add('เลือกรูปไม่สำเร็จ กรุณาลองอีกครั้ง'));
      }
    }
  }

  String _draftSummary() {
    final equipment = _draftEquipment == null
        ? 'ไม่ระบุ'
        : _equipmentOptions.entries
              .firstWhere((e) => e.value == _draftEquipment)
              .key;
    return 'กรุณาตรวจสอบก่อนยืนยัน\nหัวข้อ: $_draftSubject\nอุปกรณ์: ${_choiceLabel(equipment)}\nSerial: ${_draftEquipmentSerial ?? 'ไม่ระบุ'}\nรายละเอียด: $_draftDetail\nรูปภาพ: ${_draftImages.length} รูป';
  }

  String _status(String? value) => switch (value) {
    'NEW' => 'สร้างใหม่',
    'RECEIVED' => 'รับงานแล้ว',
    'IN_PROGRESS' => 'กำลังดำเนินการ',
    'COMPLETED' => 'เสร็จแล้ว',
    'CANCELLED' => 'ยกเลิก',
    _ => value ?? '-',
  };

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return const SizedBox.shrink();
    final primary = workspaceThemeController.value.primary;
    return Positioned(
      right: 16,
      bottom: 16 + MediaQuery.viewInsetsOf(context).bottom,
      child: Theme(
        data: workspaceThemeController.value.toThemeData(),
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (_open)
                Container(
                  width: MediaQuery.sizeOf(context).width < 420
                      ? MediaQuery.sizeOf(context).width - 32
                      : 390,
                  height:
                      ((MediaQuery.sizeOf(context).height -
                                  MediaQuery.viewInsetsOf(context).bottom) *
                              .65)
                          .clamp(160.0, 520.0),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: const [
                      BoxShadow(blurRadius: 8, color: Colors.black26),
                    ],
                  ),
                  child: Column(
                    children: [
                      ListTile(
                        leading: Icon(Icons.smart_toy_outlined, color: primary),
                        title: Text(
                          _name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.black,
                          ),
                        ),
                        trailing: IconButton(
                          tooltip: 'ปิด',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _open = false),
                        ),
                      ),
                      const Divider(height: 1),
                      TextButton.icon(
                        onPressed: _showNotifications,
                        icon: Badge(
                          isLabelVisible: _notificationItems.isNotEmpty,
                          label: Text(
                            _notificationItems.length >= 100
                                ? '99+'
                                : '${_notificationItems.length}',
                          ),
                          child: const Icon(Icons.notifications_outlined),
                        ),
                        label: const Text('แจ้งเตือนของฉัน'),
                      ),
                      if (_favoriteCommands.isNotEmpty ||
                          _recentCommands.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          child: Wrap(
                            children: [
                              if (_favoriteCommands.isNotEmpty)
                                TextButton.icon(
                                  onPressed:
                                      _busy ||
                                          _draftKey != null ||
                                          _waitingForSerial ||
                                          _meetingIntent != null ||
                                          _travelSummaryStage != null ||
                                          _pendingCapabilityQuestion != null
                                      ? null
                                      : () => _showCommands(true),
                                  icon: const Icon(Icons.star_outline),
                                  label: Text(
                                    'ใช้บ่อย ${_favoriteCommands.length}/$_favoriteLimit',
                                  ),
                                ),
                              if (_recentCommands.isNotEmpty)
                                TextButton.icon(
                                  onPressed:
                                      _busy ||
                                          _draftKey != null ||
                                          _waitingForSerial ||
                                          _meetingIntent != null ||
                                          _travelSummaryStage != null ||
                                          _pendingCapabilityQuestion != null
                                      ? null
                                      : () => _showCommands(false),
                                  icon: const Icon(Icons.history),
                                  label: Text(
                                    'ล่าสุด ${_recentCommands.length}/$_recentLimit',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (_feedbackText != null)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: _busy || _sendingFeedback
                                ? null
                                : _reportIntent,
                            icon: const Icon(Icons.feedback_outlined, size: 16),
                            label: const Text('AI เลือกงานล่าสุดผิด'),
                          ),
                        ),
                      if (_commandListFavorites != null)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 180),
                          child: ListView(
                            shrinkWrap: true,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            children: [
                              for (final item
                                  in (_commandListFavorites!
                                      ? _favoriteCommands
                                      : _recentCommands))
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: TextButton(
                                            onPressed: _busy
                                                ? null
                                                : () {
                                                    setState(
                                                      () =>
                                                          _commandListFavorites =
                                                              null,
                                                    );
                                                    _text.text =
                                                        '${item['text']}';
                                                    _send();
                                                  },
                                            style: TextButton.styleFrom(
                                              alignment: Alignment.centerLeft,
                                            ),
                                            child: Text('${item['text']}'),
                                          ),
                                        ),
                                        if (_commandListFavorites!)
                                          IconButton(
                                            tooltip: 'ลบคำสั่งใช้บ่อย',
                                            icon: const Icon(
                                              Icons.delete_outline,
                                            ),
                                            onPressed: () => setState(
                                              () => _deleteFavoriteId =
                                                  '${item['id']}',
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (_deleteFavoriteId == '${item['id']}' &&
                                        _commandListFavorites!)
                                      Wrap(
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          const Text('ลบคำสั่งนี้หรือไม่?'),
                                          TextButton(
                                            onPressed: () => setState(
                                              () => _deleteFavoriteId = null,
                                            ),
                                            child: const Text('ยกเลิก'),
                                          ),
                                          TextButton(
                                            onPressed: () => _deleteFavorite(
                                              '${item['id']}',
                                            ),
                                            child: const Text('ยืนยันลบ'),
                                          ),
                                        ],
                                      ),
                                    const Divider(height: 1),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      Expanded(
                        child: ListView.builder(
                          reverse: true,
                          padding: const EdgeInsets.all(12),
                          itemCount: _messages.length,
                          itemBuilder: (context, i) {
                            final index = _messages.length - 1 - i;
                            final isUser = _userMessageIndices.contains(index);
                            final agentImage = _messageAgentImages[index];
                            final isChoiceMessage =
                                (_guideStage != null ||
                                    _draftKey != null ||
                                    _pendingCapabilityQuestion != null ||
                                    _travelSummaryStage != null) &&
                                index == _choiceMessageIndex;
                            final parsedList = !isUser && !isChoiceMessage
                                ? assistantListOptions(_messages[index])
                                : (text: _messages[index], options: <String>[]);
                            final messageText = isChoiceMessage
                                ? _messages[index]
                                      .split('\n')
                                      .takeWhile(
                                        (line) =>
                                            !RegExp(r'^\d+\. ').hasMatch(line),
                                      )
                                      .join('\n')
                                : parsedList.text;
                            const cancelPrompt = 'พิมพ์ ยกเลิก';
                            final cancelPosition = messageText.indexOf(
                              cancelPrompt,
                            );
                            final canCancel =
                                !isUser &&
                                index == _messages.length - 1 &&
                                (_guideStage != null ||
                                    _waitingForSerial ||
                                    _pendingCapabilityQuestion != null ||
                                    _travelSummaryStage != null) &&
                                cancelPosition >= 0;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Column(
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (isUser
                                          ? _showUserImage
                                          : _showAiImage) ...[
                                        CircleAvatar(
                                          radius: 16,
                                          backgroundImage: isUser
                                              ? (userProfileAvatarNotifier
                                                            .value ==
                                                        null
                                                    ? null
                                                    : MemoryImage(
                                                        userProfileAvatarNotifier
                                                            .value!,
                                                      ))
                                              : ((agentImage ?? _aiImage) ==
                                                        null
                                                    ? null
                                                    : MemoryImage(
                                                        (agentImage ??
                                                            _aiImage)!,
                                                      )),
                                          child:
                                              (isUser
                                                      ? userProfileAvatarNotifier
                                                            .value
                                                      : (agentImage ??
                                                            _aiImage)) ==
                                                  null
                                              ? Icon(
                                                  isUser
                                                      ? Icons.person_outline
                                                      : Icons
                                                            .smart_toy_outlined,
                                                  size: 18,
                                                )
                                              : null,
                                        ),
                                        const SizedBox(width: 8),
                                      ],
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (canCancel)
                                              Text.rich(
                                                TextSpan(
                                                  children: [
                                                    TextSpan(
                                                      text: messageText
                                                          .substring(
                                                            0,
                                                            cancelPosition,
                                                          ),
                                                    ),
                                                    WidgetSpan(
                                                      alignment:
                                                          PlaceholderAlignment
                                                              .middle,
                                                      child: InkWell(
                                                        onTap: _busy
                                                            ? null
                                                            : () {
                                                                _text.text =
                                                                    'ยกเลิก';
                                                                _send();
                                                              },
                                                        child: Text(
                                                          'ยกเลิก',
                                                          style: TextStyle(
                                                            color: primary,
                                                            decoration:
                                                                TextDecoration
                                                                    .underline,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                    TextSpan(
                                                      text: messageText
                                                          .substring(
                                                            cancelPosition +
                                                                cancelPrompt
                                                                    .length,
                                                          ),
                                                    ),
                                                  ],
                                                ),
                                              )
                                            else
                                              SelectableText(
                                                messageText,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodyLarge
                                                    ?.copyWith(
                                                      color: isUser
                                                          ? primary
                                                          : workspaceThemeController
                                                                .value
                                                                .textPrimary,
                                                      fontWeight: isUser
                                                          ? FontWeight.w600
                                                          : FontWeight.normal,
                                                    ),
                                              ),
                                            if (_menuGuideResults.containsKey(
                                              index,
                                            ))
                                              for (final entry
                                                  in _menuGuideResults[index]!
                                                      .asMap()
                                                      .entries)
                                                Align(
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  child: TextButton.icon(
                                                    onPressed: () =>
                                                        _openGuidedMenu(
                                                          entry.value,
                                                        ),
                                                    icon: const Icon(
                                                      Icons.open_in_new,
                                                      size: 18,
                                                    ),
                                                    label: Text(
                                                      '${entry.key + 1}. ${entry.value['projectName']} → ${entry.value['groupName']} → ${entry.value['menuName']} (เข้าได้ · ${entry.value['canCreate'] == true ? 'เพิ่มข้อมูลได้' : 'เพิ่มข้อมูลไม่ได้'})',
                                                    ),
                                                  ),
                                                ),
                                            if (!isUser &&
                                                index == 0 &&
                                                _messages.length == 1)
                                              Wrap(
                                                spacing: 4,
                                                children: [
                                                  for (final prompt in const [
                                                    'เริ่มใช้',
                                                    'หาเมนู',
                                                    'เช็คสิทธิ์',
                                                    'ช่วยด้วย',
                                                  ])
                                                    ActionChip(
                                                      label: Text(prompt),
                                                      onPressed: _busy
                                                          ? null
                                                          : () {
                                                              _text.text =
                                                                  prompt;
                                                              _send();
                                                            },
                                                    ),
                                                ],
                                              ),
                                            if (_favoritePrompts.containsKey(
                                              index,
                                            ))
                                              Wrap(
                                                children: [
                                                  TextButton(
                                                    onPressed: () =>
                                                        _answerFavoritePrompt(
                                                          index,
                                                          true,
                                                        ),
                                                    child: const Text(
                                                      'เก็บคำสั่ง',
                                                    ),
                                                  ),
                                                  TextButton(
                                                    onPressed: () =>
                                                        _answerFavoritePrompt(
                                                          index,
                                                          false,
                                                        ),
                                                    child: const Text(
                                                      'ไม่เก็บ',
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            if (parsedList.options.isNotEmpty)
                                              Wrap(
                                                spacing: 4,
                                                runSpacing: 0,
                                                children: [
                                                  for (final entry
                                                      in parsedList.options
                                                          .asMap()
                                                          .entries)
                                                    TextButton(
                                                      style: TextButton.styleFrom(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 8,
                                                              vertical: 2,
                                                            ),
                                                      ),
                                                      onPressed: _busy
                                                          ? null
                                                          : () {
                                                              _chooseParsedOption(
                                                                index,
                                                                entry.key,
                                                                entry.value,
                                                              );
                                                            },
                                                      child: Text(entry.value),
                                                    ),
                                                ],
                                              ),
                                            if (isChoiceMessage)
                                              Wrap(
                                                spacing: 4,
                                                runSpacing: 0,
                                                children: [
                                                  for (
                                                    var option = 0;
                                                    option <
                                                        _choiceOptions.length;
                                                    option++
                                                  )
                                                    TextButton(
                                                      style: TextButton.styleFrom(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 8,
                                                              vertical: 2,
                                                            ),
                                                      ),
                                                      onPressed: _busy
                                                          ? null
                                                          : () {
                                                              _text.text =
                                                                  '${option + 1}';
                                                              _send();
                                                            },
                                                      child: Text(
                                                        '${option + 1}. ${_choiceLabel(_choiceOptions[option])}',
                                                      ),
                                                    ),
                                                ],
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (!isUser &&
                                      (index == _messages.length - 1 ||
                                          _userMessageIndices.contains(
                                            index + 1,
                                          )))
                                    Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Divider(
                                        height: 1,
                                        thickness: 0.6,
                                        color: Theme.of(
                                          context,
                                        ).dividerColor.withValues(alpha: 0.5),
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      if (_showCreateLink)
                        TextButton.icon(
                          onPressed: () {
                            setState(() => _open = false);
                            appRouter.go('/portal/request');
                          },
                          icon: const Icon(Icons.open_in_new),
                          label: const Text('ไปหน้าแจ้งซ่อม'),
                        ),
                      if (_reportReady)
                        Wrap(
                          spacing: 8,
                          children: [
                            if (_reportOptions['allowPdf'] == true)
                              TextButton(
                                onPressed: () => _exportReport('pdf'),
                                child: const Text('PDF'),
                              ),
                            if (_reportOptions['allowPng'] == true)
                              TextButton(
                                onPressed: () => _exportReport('png'),
                                child: const Text('รูปภาพ'),
                              ),
                            if (_reportOptions['allowHtml'] == true)
                              TextButton(
                                onPressed: () => _exportReport('html'),
                                child: const Text('HTML'),
                              ),
                            if (_reportOptions['allowEmail'] == true)
                              TextButton(
                                onPressed: _busy ? null : _emailReport,
                                child: const Text('ส่งอีเมล'),
                              ),
                          ],
                        ),
                      if (_draftKey != null &&
                          _draftSubject != null &&
                          !_equipmentAnswered &&
                          !_requireEquipment)
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () {
                                  _text.text = 'ไม่ระบุ';
                                  _send();
                                },
                          child: const Text('ไม่ระบุอุปกรณ์'),
                        ),
                      if (_draftKey != null &&
                          _equipmentAnswered &&
                          !_serialAnswered)
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () {
                                  _text.text = 'ไม่ระบุ';
                                  _send();
                                },
                          child: const Text('ไม่ระบุ Serial'),
                        ),
                      if (_draftKey != null && _draftDetail == null)
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() {
                                  _draftKey = null;
                                  _draftSubject = null;
                                  _messages.add('ยกเลิกการแจ้งซ่อมแล้ว');
                                }),
                          child: const Text('ยกเลิกการแจ้งซ่อม'),
                        ),
                      if (_draftDetail != null && _draftImages.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final file in _draftImages)
                                Stack(
                                  children: [
                                    InkWell(
                                      onTap: () => showAssistantDialog<void>(
                                        context: context,
                                        builder: (context) => Dialog(
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Expanded(
                                                child: InteractiveViewer(
                                                  child: Image.memory(
                                                    file.bytes!,
                                                    fit: BoxFit.contain,
                                                  ),
                                                ),
                                              ),
                                              TextButton(
                                                onPressed: () =>
                                                    Navigator.pop(context),
                                                child: const Text('ปิด'),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      child: Image.memory(
                                        file.bytes!,
                                        width: 76,
                                        height: 76,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                    Positioned(
                                      right: 0,
                                      top: 0,
                                      child: Material(
                                        color: Colors.white,
                                        shape: const CircleBorder(),
                                        child: IconButton(
                                          tooltip: 'ลบรูปที่แนบ',
                                          constraints: const BoxConstraints(
                                            minWidth: 32,
                                            minHeight: 32,
                                          ),
                                          padding: EdgeInsets.zero,
                                          icon: const Icon(
                                            Icons.close,
                                            size: 18,
                                          ),
                                          onPressed: _busy
                                              ? null
                                              : () => setState(() {
                                                  _draftImages.remove(file);
                                                  if (_requirePhoto &&
                                                      _draftImages.isEmpty) {
                                                    _photoAnswered = false;
                                                  }
                                                }),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      if (_draftDetail != null)
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton.icon(
                              onPressed: _busy ? null : _pickDraftImages,
                              icon: const Icon(Icons.attach_file),
                              label: const Text('แนบรูป'),
                            ),
                            if (!_requirePhoto && !_photoAnswered)
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => setState(() {
                                        _photoAnswered = true;
                                        _messages.add(_draftSummary());
                                      }),
                                child: const Text('ไม่มีรูป'),
                              ),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => setState(() {
                                      _draftKey = null;
                                      _draftSubject = null;
                                      _draftDetail = null;
                                      _draftImages.clear();
                                      _messages.add('ยกเลิกการแจ้งซ่อมแล้ว');
                                    }),
                              child: const Text('ยกเลิก'),
                            ),
                            FilledButton(
                              onPressed: _busy || !_photoAnswered
                                  ? null
                                  : _confirmDraft,
                              child: const Text('ยืนยันแจ้งซ่อม'),
                            ),
                          ],
                        ),
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _text,
                                enabled: !_busy,
                                maxLength: 1000,
                                decoration: const InputDecoration(
                                  labelText: 'ข้อความ',
                                  counterText: '',
                                  border: OutlineInputBorder(),
                                ),
                                onSubmitted: (_) => _send(),
                              ),
                            ),
                            IconButton(
                              tooltip: 'ส่งข้อความ',
                              onPressed: _busy ? null : _send,
                              icon: _busy
                                  ? const CircularProgressIndicator()
                                  : Icon(Icons.send, color: primary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              FloatingActionButton(
                backgroundColor: Colors.white,
                foregroundColor: primary,
                tooltip: 'ผู้ช่วย AI',
                onPressed: () {
                  setState(() => _open = !_open);
                  if (_open) _loadCommands();
                },
                child: Badge(
                  isLabelVisible: !_open && _notificationItems.isNotEmpty,
                  label: Text(
                    _notificationItems.length >= 100
                        ? '99+'
                        : '${_notificationItems.length}',
                  ),
                  child: _open
                      ? const Icon(Icons.close)
                      : _aiImage == null
                      ? const Icon(Icons.smart_toy_outlined)
                      : ClipOval(
                          child: Image.memory(
                            _aiImage!,
                            width: 40,
                            height: 40,
                            fit: BoxFit.cover,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
