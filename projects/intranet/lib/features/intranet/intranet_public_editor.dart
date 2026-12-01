import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart';
import 'public_intranet_view.dart';
import 'intranet_public_grid.dart';
import 'intranet_feature_host.dart';
import 'intranet_template_slots.dart';
import 'intranet_template_preview_stub.dart'
    if (dart.library.html) 'intranet_template_preview_web.dart';
import 'intranet_template_mapper_stub.dart'
    if (dart.library.html) 'intranet_template_mapper_web.dart';

class IntranetPublicEditor extends StatefulWidget {
  const IntranetPublicEditor({
    super.key,
    required this.api,
    required this.canEdit,
    this.actionState,
  });
  final JsonApiClient api;
  final bool canEdit;
  final ValueNotifier<(bool, bool, bool)>? actionState;
  @override
  State<IntranetPublicEditor> createState() => IntranetPublicEditorState();
}

class IntranetPublicEditorState extends State<IntranetPublicEditor> {
  int template = 1;
  bool useReferenceTemplate = false;
  bool useHtmlTemplate = false;
  int referenceSlot = 1;
  final Map<int, int> availableReferences = {};
  Map<String, String> referenceBindings = {};
  final Map<int, Map<String, dynamic>> templateSelections = {};
  int? referenceRevision;
  int? latestReferenceRevision;
  final Map<int, Future<dynamic>> _templateHtml = {};
  bool _confirmingPublish = false;
  final Set<String> referenceSections = {
    'NEWS',
    'ANNOUNCEMENT',
    'DOCUMENT',
    'ACTIVITY',
    'HOLIDAYS',
    'SERVICES',
    'VIDEO',
    'BIRTHDAY',
    'WELCOME',
    'LOGIN',
  };
  static const Map<String, String> referenceSectionLabels = {
    'NEWS': 'ข่าวสาร',
    'ANNOUNCEMENT': 'ประกาศ',
    'DOCUMENT': 'เอกสาร',
    'ACTIVITY': 'กิจกรรม',
    'HOLIDAYS': 'วันหยุด',
    'SERVICES': 'บริการอื่น',
    'VIDEO': 'วิดีโอ',
    'BIRTHDAY': 'วันเกิด',
    'WELCOME': 'พนักงานใหม่',
    'LOGIN': 'เข้าสู่ระบบ',
  };
  List<Map<String, dynamic>> blocks = [];
  Map<String, dynamic> pageSettings = defaultPageSettings();
  static Map<String, dynamic> defaultPageSettings() => {
    'showTopBar': true,
    'showMessage': false,
    'messageLines': [
      {'text': 'ROYAL PLUS INTRANET', 'size': 15},
      {'text': 'ยินดีต้อนรับ', 'size': 24},
      {
        'text': 'ติดตามข่าวสารและข้อมูลที่เป็นประโยชน์สำหรับพนักงาน',
        'size': 15,
      },
    ],
    'backgroundColor': '#F5F8F6',
    'textColor': '#20312B',
    'buttonColor': '#147955',
    'buttonTextColor': '#FFFFFF',
    'topText': '',
    'topTextSize': 14,
    'topBarHeight': 64,
    'topBackgroundColor': '#FFFFFF',
    'topTextColor': '#20312B',
  };
  final Set<String> expandedBlocks = {};
  bool loading = true, saving = false, dirty = false, hasDraft = false;
  String? error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _chooseLogo() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
      withData: true,
    );
    if (!mounted || result == null) return;
    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.length > 1024 * 1024) {
      showIntranetMessage(
        context,
        message: 'เลือกรูปโลโก้ขนาดไม่เกิน 1 MB',
        error: true,
      );
      return;
    }
    setState(() {
      pageSettings['logoBase64'] = base64Encode(bytes);
      dirty = true;
    });
  }

  Widget _brandSettings() => Wrap(
    spacing: 12,
    runSpacing: 12,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      OutlinedButton.icon(
        onPressed: widget.canEdit && !saving ? _chooseLogo : null,
        icon: const Icon(Icons.image_outlined),
        label: const Text('เลือกโลโก้ (ไม่เกิน 1 MB)'),
      ),
      if ((pageSettings['logoBase64'] as String?)?.isNotEmpty == true) ...[
        Image.memory(
          base64Decode(pageSettings['logoBase64'] as String),
          height: 48,
          width: 96,
          fit: BoxFit.contain,
        ),
        TextButton.icon(
          onPressed: widget.canEdit && !saving
              ? () => setState(() {
                  pageSettings['logoBase64'] = null;
                  dirty = true;
                })
              : null,
          icon: const Icon(Icons.delete_outline),
          label: const Text('นำรูปออก'),
        ),
      ],
      for (final field in const [
        ('logoWidth', 'โลโก้ด้านบน กว้าง (px)'),
        ('logoHeight', 'โลโก้ด้านบน สูง (px)'),
        ('footerLogoWidth', 'โลโก้ด้านล่าง กว้าง (px)'),
        ('footerLogoHeight', 'โลโก้ด้านล่าง สูง (px)'),
      ])
        SizedBox(
          width: 180,
          child: TextFormField(
            initialValue: pageSettings[field.$1]?.toString() ?? '',
            enabled: widget.canEdit && !saving,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: field.$2,
              helperText: '1–1000 · ว่าง = อัตโนมัติ',
            ),
            onChanged: (value) {
              pageSettings[field.$1] = value.trim().isEmpty
                  ? null
                  : int.tryParse(value) ?? 0;
              setState(() => dirty = true);
            },
          ),
        ),
      SizedBox(
        width: 280,
        child: TextFormField(
          initialValue: pageSettings['brandText'] as String? ?? '',
          maxLength: 200,
          enabled: widget.canEdit && !saving,
          decoration: const InputDecoration(
            labelText: 'ข้อความชื่อระบบ',
            counterText: '',
          ),
          onChanged: (value) {
            pageSettings['brandText'] = value;
            setState(() => dirty = true);
          },
        ),
      ),
    ],
  );

  Map<String, dynamic> map(dynamic x) =>
      x is Map ? Map<String, dynamic>.from(x) : {};
  List<Map<String, dynamic>> rows(dynamic x) => x is List
      ? x.whereType<Map>().map((x) => Map<String, dynamic>.from(x)).toList()
      : [];
  Future<void> _refreshReference() async {
    try {
      final result = await widget.api.get('/api/intranet-public/templates');
      if (!mounted || result is! List) return;
      setState(() {
        availableReferences.clear();
        for (final item in result.whereType<Map>()) {
          if (item['slot'] is num && item['revisionId'] is num)
            availableReferences[(item['slot'] as num).toInt()] =
                (item['revisionId'] as num).toInt();
        }
        latestReferenceRevision = availableReferences[referenceSlot];
        if (useHtmlTemplate && latestReferenceRevision == null) {
          referenceRevision = null;
          referenceBindings = {};
        }
        referenceRevision ??= latestReferenceRevision;
      });
    } catch (_) {
      if (mounted)
        showIntranetMessage(
          context,
          message: 'โหลดต้นแบบไม่สำเร็จ',
          error: true,
        );
    }
  }

  Future<void> refreshTemplates() => _refreshReference();
  Map<String, dynamic> get _currentHtmlSelection => {
    'revisionId': referenceRevision,
    'slot': referenceSlot,
    'visibleSections': referenceSections.toList(),
    'bindings': Map<String, String>.from(referenceBindings),
  };

  void _rememberHtmlSelection() {
    if (useHtmlTemplate && referenceRevision != null) {
      templateSelections[referenceSlot] = _currentHtmlSelection;
    }
  }

  void _restoreHtmlSlot(int slot) {
    final saved = templateSelections[slot];
    referenceSlot = slot;
    latestReferenceRevision = availableReferences[slot];
    referenceRevision =
        (saved?['revisionId'] as num?)?.toInt() ?? latestReferenceRevision;
    referenceBindings = Map<String, String>.from(map(saved?['bindings']));
    final visible = saved?['visibleSections'];
    referenceSections
      ..clear()
      ..addAll(
        visible is List ? visible.whereType<String>() : referenceBindings.keys,
      );
  }

  Future<void> _load() async {
    try {
      final value = map(await widget.api.get('/api/intranet-public/admin'));
      if (!mounted) return;
      final draft = map(value['draft']);
      final published = map(value['published']);
      final current = draft.isNotEmpty ? draft : published;
      dynamic available;
      try {
        available = await widget.api.get('/api/intranet-public/templates');
      } catch (_) {
        available = null;
      }
      if (!mounted) return;
      setState(() {
        template = 1;
        if (available is List) {
          for (final item in available.whereType<Map>()) {
            if (item['slot'] is num && item['revisionId'] is num)
              availableReferences[(item['slot'] as num).toInt()] =
                  (item['revisionId'] as num).toInt();
          }
        }
        templateSelections.clear();
        for (final source in [published, draft]) {
          for (final entry in map(source['templateSelections']).entries) {
            final slot = int.tryParse(entry.key);
            if (slot != null && slot >= 1 && slot <= 10)
              templateSelections[slot] = map(entry.value);
          }
          final prior = map(source['templateSelection']);
          if (source['templateMode'] == 'HTML' && prior['revisionId'] is num) {
            final slot = (prior['slot'] as num?)?.toInt() ?? 1;
            final existing = templateSelections[slot] ?? const {};
            final sameRevision = existing['revisionId'] == prior['revisionId'];
            final savedTypes = rows(
              source['blocks'],
            ).map((block) => block['type']).whereType<String>().toList();
            final bindings =
                prior['bindings'] ??
                (sameRevision ? existing['bindings'] : null);
            templateSelections[slot] = {
              ...prior,
              'slot': slot,
              'bindings': bindings,
              'visibleSections':
                  prior['visibleSections'] ??
                  (sameRevision ? existing['visibleSections'] : null) ??
                  (source['blocks'] is List
                      ? savedTypes
                      : map(bindings).keys.toList()),
            };
          }
        }
        final selection = map(current['templateSelection']);
        useReferenceTemplate =
            (current['templateMode'] == 'TEMPLATE' ||
                current['templateMode'] == 'HTML') &&
            selection['revisionId'] is num;
        useHtmlTemplate = current['templateMode'] == 'HTML';
        referenceSlot = (selection['slot'] as num?)?.toInt() ?? 1;
        latestReferenceRevision = availableReferences[referenceSlot];
        referenceRevision = (selection['revisionId'] as num?)?.toInt();
        referenceBindings = {
          for (final entry in map(selection['bindings']).entries)
            if (entry.value is String) entry.key: entry.value as String,
        };
        if (selection['visibleSections'] is List) {
          referenceSections
            ..clear()
            ..addAll(
              (selection['visibleSections'] as List).whereType<String>(),
            );
          if (useHtmlTemplate &&
              selection['bindings'] == null &&
              referenceSections.isEmpty) {
            referenceSections.addAll(
              rows(current['blocks']).map((b) => b['type']).whereType<String>(),
            );
          }
        }
        if (useHtmlTemplate) _restoreHtmlSlot(referenceSlot);
        final defaults = defaultPageSettings();
        final savedSettings = map(current['settings']);
        pageSettings = {...defaults, ...savedSettings};
        for (final key in defaults.keys) {
          if (pageSettings[key] == null) pageSettings[key] = defaults[key];
        }
        final savedLines = rows(savedSettings['messageLines']);
        if (savedLines.length != 3) {
          pageSettings['messageLines'] = defaults['messageLines'];
        }
        blocks = current.isEmpty
            ? [
                {
                  'type': 'NEWS',
                  'zone': 'MAIN',
                  'mode': 'CARD',
                  'width': 3,
                  'column': 1,
                },
                {
                  'type': 'HOLIDAYS',
                  'zone': 'MAIN',
                  'mode': null,
                  'width': 1,
                  'column': 4,
                },
              ]
            : rows(current['customBlocks'] ?? current['blocks']);
        hasDraft = draft.isNotEmpty;
        loading = false;
        error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'โหลดตัวออกแบบไม่สำเร็จ กรุณาลองอีกครั้ง';
        });
      }
    }
  }

  Map<String, dynamic> get layout => {
    'template': template,
    'blocks': useReferenceTemplate
        ? [
            for (final type in referenceSections)
              {
                'type': type,
                'zone': 'MAIN',
                'mode': type == 'NEWS'
                    ? 'SLIDER'
                    : type == 'ACTIVITY'
                    ? 'ALBUM'
                    : null,
              },
          ]
        : blocks,
    'settings': pageSettings,
    'templateMode': useReferenceTemplate
        ? (useHtmlTemplate ? 'HTML' : 'TEMPLATE')
        : 'CUSTOM',
    if (useReferenceTemplate) 'customBlocks': blocks,
    if (useReferenceTemplate && referenceRevision != null)
      'templateSelection': {
        'revisionId': referenceRevision,
        'visibleSections': referenceSections.toList(),
        'slot': referenceSlot,
        if (useHtmlTemplate || referenceBindings.isNotEmpty)
          'bindings': referenceBindings,
      },
    'templateSelections': {
      for (final entry in templateSelections.entries)
        '${entry.key}': entry.value,
      if (useHtmlTemplate && referenceRevision != null)
        '$referenceSlot': _currentHtmlSelection,
    },
  };
  bool _canUseHtmlTemplate() {
    if (!useReferenceTemplate || !useHtmlTemplate) return true;
    if (referenceSections.isEmpty) {
      showIntranetMessage(
        context,
        message:
            'ยังไม่ได้เลือกข้อมูลที่จะแสดง กรุณากดกำหนดตำแหน่งข้อมูลและเลือกประเภทที่ต้องการ',
        error: true,
      );
      return false;
    }
    if (referenceSlot == 1) return true;
    final missing = referenceSections
        .where(
          (type) => type != 'LOGIN' && !referenceBindings.containsKey(type),
        )
        .map((type) => referenceSectionLabels[type] ?? type)
        .toList();
    if (missing.isEmpty) return true;
    showIntranetMessage(
      context,
      message: 'กรุณากำหนดตำแหน่ง: ${missing.join(', ')}',
      error: true,
    );
    return false;
  }

  Color pageColor(String key, Color fallback) {
    final value = pageSettings[key];
    if (value is! String || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) {
      return fallback;
    }
    return Color(0xFF000000 | int.parse(value.substring(1), radix: 16));
  }

  Widget pageColorSample(String key) => Container(
    width: 18,
    height: 18,
    decoration: BoxDecoration(
      color: pageColor(key, Colors.grey),
      border: Border.all(color: Colors.black38),
      borderRadius: BorderRadius.circular(3),
    ),
  );

  Future<void> chooseHeaderColor(Map<String, dynamic> block, String key) async {
    final controller = TextEditingController(
      text:
          (block[key] as String?) ??
          (key == 'headerBackground' ? '#16805F' : '#FFFFFF'),
    );
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(switch (key) {
          'headerBackground' => 'เลือกสีพื้นหัว Card',
          'headerForeground' => 'เลือกสีตัวอักษรหัว Card',
          'backgroundColor' => 'เลือกสีพื้นหลังหน้าแรก',
          'textColor' => 'เลือกสีตัวอักษรหน้าแรก',
          'buttonColor' => 'เลือกสีพื้นปุ่ม',
          'topBackgroundColor' => 'เลือกสีพื้นแถบบน',
          'topTextColor' => 'เลือกสีอักษรแถบบน',
          _ => 'เลือกสีอักษรปุ่ม',
        }),
        content: StatefulBuilder(
          builder: (context, refresh) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final hex in [
                      '#FFFFFF',
                      '#F5F5F5',
                      '#E0E0E0',
                      '#BDBDBD',
                      '#9E9E9E',
                      '#757575',
                      '#424242',
                      '#222222',
                      '#E8F5E9',
                      '#A5D6A7',
                      '#66BB6A',
                      '#2E7D32',
                      '#16805F',
                      '#18644E',
                      '#B2DFDB',
                      '#00897B',
                      '#E1F5FE',
                      '#B3E5FC',
                      '#81D4FA',
                      '#29B6F6',
                      '#039BE5',
                      '#2764AF',
                      '#1565C0',
                      '#0D47A1',
                      '#E8EAF6',
                      '#9FA8DA',
                      '#5C6BC0',
                      '#6138AE',
                      '#F3E5F5',
                      '#CE93D8',
                      '#AB47BC',
                      '#7B1FA2',
                      '#FFEBEE',
                      '#EF9A9A',
                      '#E42D44',
                      '#C62828',
                      '#FFF3E0',
                      '#FFCC80',
                      '#FB8C00',
                      '#F1B21D',
                      '#FFF9C4',
                      '#FFF176',
                      '#D7CCC8',
                      '#795548',
                      for (final swatch in [
                        Colors.red,
                        Colors.pink,
                        Colors.purple,
                        Colors.deepPurple,
                        Colors.indigo,
                        Colors.blue,
                        Colors.lightBlue,
                        Colors.cyan,
                        Colors.teal,
                        Colors.green,
                        Colors.lightGreen,
                        Colors.lime,
                        Colors.yellow,
                        Colors.amber,
                        Colors.orange,
                        Colors.deepOrange,
                        Colors.brown,
                        Colors.grey,
                        Colors.blueGrey,
                      ])
                        for (final shade in [
                          50,
                          100,
                          200,
                          300,
                          400,
                          500,
                          600,
                          700,
                          800,
                          900,
                        ])
                          '#${(swatch[shade]!.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
                    ])
                      InkWell(
                        onTap: () => refresh(() => controller.text = hex),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: Color(
                              0xFF000000 |
                                  int.parse(hex.substring(1), radix: 16),
                            ),
                            border: Border.all(
                              color: Theme.of(context).colorScheme.outline,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: controller.text.toUpperCase() == hex
                              ? Icon(
                                  Icons.check,
                                  color:
                                      Color(
                                            0xFF000000 |
                                                int.parse(
                                                  hex.substring(1),
                                                  radix: 16,
                                                ),
                                          ).computeLuminance() >
                                          0.45
                                      ? Colors.black
                                      : Colors.white,
                                )
                              : null,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: controller,
                  maxLength: 7,
                  decoration: const InputDecoration(
                    labelText: 'รหัสสี #RRGGBB',
                    counterText: '',
                  ),
                  onChanged: (_) => refresh(() {}),
                ),
              ],
            ),
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () {
              if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(controller.text)) {
                Navigator.pop(context, controller.text.toUpperCase());
              } else {
                showIntranetMessage(
                  context,
                  message: 'กรุณาระบุสีในรูปแบบ #RRGGBB',
                  error: true,
                );
              }
            },
            child: const Text('เลือก'),
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    if (result != null && mounted) {
      setState(() {
        block[key] = result;
        dirty = true;
      });
    }
  }

  void move(int from, String zone, int target) {
    setState(() {
      final item = blocks.removeAt(from);
      if (from < target) target--;
      item['zone'] = zone;
      blocks.insert(target.clamp(0, blocks.length), item);
      dirty = true;
    });
  }

  Future<void> save() async {
    if (useReferenceTemplate && referenceRevision == null) {
      showIntranetMessage(
        context,
        message: 'กรุณานำเข้าต้นแบบแบบที่ 1 ก่อน',
        error: true,
      );
      return;
    }
    if (!_canUseHtmlTemplate()) return;
    for (final key in [
      'logoWidth',
      'logoHeight',
      'footerLogoWidth',
      'footerLogoHeight',
    ]) {
      final value = pageSettings[key];
      if (value != null && (value is! int || value < 1 || value > 1000)) {
        showIntranetMessage(
          context,
          message: 'ขนาดโลโก้ต้องอยู่ระหว่าง 1–1000 px',
          error: true,
        );
        return;
      }
    }
    final topBarHeight = pageSettings['topBarHeight'];
    if (topBarHeight is! int || topBarHeight < 56 || topBarHeight > 240) {
      showIntranetMessage(
        context,
        message: 'ความสูงแถบบนต้องอยู่ระหว่าง 56–240 px',
        error: true,
      );
      return;
    }
    final topTextSize = pageSettings['topTextSize'];
    if (topTextSize is! int || topTextSize < 10 || topTextSize > 72) {
      showIntranetMessage(
        context,
        message: 'ขนาดอักษรแถบบนต้องอยู่ระหว่าง 10–72 px',
        error: true,
      );
      return;
    }
    if (rows(pageSettings['messageLines']).length != 3 ||
        rows(pageSettings['messageLines']).any(
          (line) =>
              line['size'] is! int ||
              (line['size'] as int) < 10 ||
              (line['size'] as int) > 72,
        )) {
      showIntranetMessage(
        context,
        message: 'ขนาดอักษรต้องอยู่ระหว่าง 10–72 px',
        error: true,
      );
      return;
    }
    if (blocks.any(
      (b) =>
          b['type'] == 'NEWS' &&
          b['mode'] == 'SLIDER' &&
          b.containsKey('height') &&
          (b['height'] is! int ||
              (b['height'] as int) < 100 ||
              (b['height'] as int) > 800),
    )) {
      showIntranetMessage(
        context,
        message: 'กรุณากำหนดความสูง Slider ระหว่าง 100–800 px',
        error: true,
      );
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.api.put('/api/intranet-public/draft', body: layout);
      if (mounted) {
        setState(() {
          dirty = false;
          hasDraft = true;
        });
      }
      if (mounted) {
        showIntranetMessage(context, message: 'บันทึกฉบับร่างแล้ว');
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'บันทึกฉบับร่างไม่สำเร็จ');
        showIntranetMessage(
          context,
          message: 'บันทึกฉบับร่างไม่สำเร็จ กรุณาตรวจสอบข้อมูลและลองอีกครั้ง',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> publish() async {
    setState(() => _confirmingPublish = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => LaooActionDialog(
        tokens: intranetUiTokens,
        icon: Icons.publish,
        title: 'ยืนยันเผยแพร่',
        content: const Text('เผยแพร่รูปแบบหน้า Intranet นี้หรือไม่?'),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(c, true),
            icon: const Icon(Icons.publish),
            label: const Text('เผยแพร่'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    setState(() => _confirmingPublish = false);
    if (confirmed != true) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.api.post('/api/intranet-public/publish');
      if (mounted) {
        showIntranetMessage(context, message: 'เผยแพร่หน้า Intranet แล้ว');
      }
    } catch (_) {
      if (mounted) setState(() => error = 'เผยแพร่ไม่สำเร็จ');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> preview() async {
    if (useReferenceTemplate && referenceRevision == null) {
      showIntranetMessage(
        context,
        message: 'กรุณานำเข้าต้นแบบแบบที่ 1 ก่อน',
        error: true,
      );
      return;
    }
    if (!_canUseHtmlTemplate()) return;
    try {
      final data = map(
        await widget.api.post('/api/intranet-public/preview', body: layout),
      );
      data['layout'] = layout;
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => Dialog.fullscreen(
          child: Column(
            children: [
              Material(
                color: Theme.of(c).colorScheme.surface,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('ปิดตัวอย่าง'),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: PublicIntranetView(
                  data: data,
                  api: widget.api,
                  preview: true,
                ),
              ),
            ],
          ),
        ),
      );
    } catch (_) {
      if (mounted) setState(() => error = 'เปิดตัวอย่างไม่สำเร็จ');
    }
  }

  Widget designGrid() => IntranetPublicGrid(
    blocks: blocks,
    builder: (index, value) {
      final entry = MapEntry(index, value);
      return DragTarget<int>(
        onWillAcceptWithDetails: (d) =>
            widget.canEdit && !saving && d.data != entry.key,
        onAcceptWithDetails: (d) => move(d.data, 'MAIN', entry.key),
        builder: (context, candidates, _) => Draggable<int>(
          data: entry.key,
          maxSimultaneousDrags: widget.canEdit && !saving ? 1 : 0,
          feedback: Material(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text('${entry.value['type']}'),
            ),
          ),
          childWhenDragging: const SizedBox(height: 80),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    onTap: () => setState(() {
                      final type = entry.value['type'] as String;
                      if (!expandedBlocks.add(type)) {
                        expandedBlocks.remove(type);
                      }
                    }),
                    child: Row(
                      children: [
                        const Icon(Icons.drag_handle),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            switch (entry.value['type']) {
                              'NEWS' => 'ข่าวสาร',
                              'ANNOUNCEMENT' => 'ประกาศ',
                              'DOCUMENT' => 'เอกสาร',
                              'ACTIVITY' => 'กิจกรรม',
                              'SERVICES' => 'บริการอื่น',
                              'BIRTHDAY' => 'วันเกิด',
                              'WELCOME' => 'พนักงานใหม่',
                              'VIDEO' => 'วิดีโอ',
                              'CENTRAL' => 'เมนูส่วนกลาง',
                              'LOGIN' => 'Login',
                              _ => 'วันหยุดประจำปี',
                            },
                            style: TextStyle(
                              color: intranetUiTokens.primaryColor,
                            ),
                          ),
                        ),
                        Icon(
                          expandedBlocks.contains(entry.value['type'])
                              ? Icons.expand_less
                              : Icons.expand_more,
                        ),
                        if (widget.canEdit)
                          IconButton(
                            tooltip: 'นำบล็อกออก',
                            onPressed: saving
                                ? null
                                : () => setState(() {
                                    blocks.removeAt(entry.key);
                                    dirty = true;
                                  }),
                            icon: const Icon(Icons.close),
                          ),
                      ],
                    ),
                  ),
                  if (expandedBlocks.contains(entry.value['type'])) ...[
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text('แสดงหัว Card'),
                      value: entry.value['headerEnabled'] == true,
                      onChanged: widget.canEdit && !saving
                          ? (value) => setState(() {
                              entry.value['headerEnabled'] = value == true;
                              dirty = true;
                            })
                          : null,
                    ),
                    if (entry.value['headerEnabled'] == true) ...[
                      TextFormField(
                        style: const TextStyle(fontSize: 14),
                        key: ValueKey('header-text-${entry.value['type']}'),
                        initialValue:
                            entry.value['headerText'] as String? ?? '',
                        enabled: widget.canEdit && !saving,
                        maxLength: 80,
                        decoration: const InputDecoration(
                          labelText: 'ข้อความหัว Card',
                          counterText: '',
                        ),
                        onChanged: (value) {
                          entry.value['headerText'] = value;
                          setState(() => dirty = true);
                        },
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: widget.canEdit && !saving
                                ? () => chooseHeaderColor(
                                    entry.value,
                                    'headerBackground',
                                  )
                                : null,
                            icon: const Icon(Icons.palette_outlined),
                            label: Text(
                              'สีพื้น ${entry.value['headerBackground'] ?? ''}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: widget.canEdit && !saving
                                ? () => chooseHeaderColor(
                                    entry.value,
                                    'headerForeground',
                                  )
                                : null,
                            icon: const Icon(Icons.format_color_text),
                            label: Text(
                              'สีอักษร ${entry.value['headerForeground'] ?? ''}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'ตัวอย่างหัว Card',
                        style: TextStyle(fontSize: 12),
                      ),
                      const SizedBox(height: 6),
                      IntranetCardHeader(block: entry.value),
                    ],
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (entry.value['type'] == 'LOGIN') ...[
                          const Text(
                            'ตำแหน่งที่แสดง',
                            style: TextStyle(fontSize: 12),
                          ),
                          DropdownButton<String>(
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            value: entry.value['position'] == 'TOP'
                                ? 'TOP'
                                : 'COLUMN',
                            items: const [
                              DropdownMenuItem(
                                value: 'TOP',
                                child: Text('ด้านบน'),
                              ),
                              DropdownMenuItem(
                                value: 'COLUMN',
                                child: Text('คอลัมน์ที่กำหนด'),
                              ),
                            ],
                            onChanged: widget.canEdit && !saving
                                ? (value) => setState(() {
                                    entry.value['position'] = value;
                                    dirty = true;
                                  })
                                : null,
                          ),
                        ],
                        const Text('กว้าง', style: TextStyle(fontSize: 12)),
                        DropdownButton<int>(
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                          value:
                              (entry.value['width'] as num?)?.toInt().clamp(
                                1,
                                4,
                              ) ??
                              (entry.value['zone'] == 'SIDE' ? 1 : 3),
                          items: [
                            for (var n = 1; n <= 4; n++)
                              DropdownMenuItem(
                                value: n,
                                child: Text('$n คอลัมน์'),
                              ),
                          ],
                          onChanged: widget.canEdit && !saving
                              ? (v) => setState(() {
                                  entry.value['width'] = v;
                                  entry.value['column'] = null;
                                  dirty = true;
                                })
                              : null,
                        ),
                        const Text(
                          'เริ่มคอลัมน์',
                          style: TextStyle(fontSize: 12),
                        ),
                        DropdownButton<int>(
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                          value: (entry.value['column'] as num?)?.toInt() ?? 0,
                          items: [
                            const DropdownMenuItem(
                              value: 0,
                              child: Text('อัตโนมัติ'),
                            ),
                            for (
                              var n = 1;
                              n <=
                                  5 -
                                      ((entry.value['width'] as num?)
                                              ?.toInt() ??
                                          (entry.value['zone'] == 'SIDE'
                                              ? 1
                                              : 3));
                              n++
                            )
                              DropdownMenuItem(value: n, child: Text('$n')),
                          ],
                          onChanged: widget.canEdit && !saving
                              ? (v) => setState(() {
                                  entry.value['column'] = v == 0 ? null : v;
                                  dirty = true;
                                })
                              : null,
                        ),
                        if (const {
                          'DOCUMENT',
                          'HOLIDAYS',
                          'ANNOUNCEMENT',
                          'SERVICES',
                        }.contains(entry.value['type']))
                          DropdownButton<String>(
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            value: entry.value['mode'] == 'CARD'
                                ? 'CARD'
                                : 'LIST',
                            items: const [
                              DropdownMenuItem(
                                value: 'LIST',
                                child: Text(
                                  '\u0e23\u0e32\u0e22\u0e01\u0e32\u0e23',
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'CARD',
                                child: Text('\u0e01\u0e32\u0e23\u0e4c\u0e14'),
                              ),
                            ],
                            onChanged: widget.canEdit && !saving
                                ? (value) => setState(() {
                                    entry.value['mode'] = value;
                                    dirty = true;
                                  })
                                : null,
                          ),
                        if (entry.value['type'] == 'VIDEO')
                          DropdownButton<String>(
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            value: entry.value['mode'] == 'SLIDER'
                                ? 'SLIDER'
                                : 'LATEST',
                            items: const [
                              DropdownMenuItem(
                                value: 'SLIDER',
                                child: Text('Slider'),
                              ),
                              DropdownMenuItem(
                                value: 'LATEST',
                                child: Text(
                                  '\u0e27\u0e34\u0e14\u0e35\u0e42\u0e2d\u0e25\u0e48\u0e32\u0e2a\u0e38\u0e14',
                                ),
                              ),
                            ],
                            onChanged: widget.canEdit && !saving
                                ? (value) => setState(() {
                                    entry.value['mode'] = value;
                                    dirty = true;
                                  })
                                : null,
                          ),
                        if (entry.value['type'] == 'NEWS')
                          DropdownButton<String>(
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            value: entry.value['mode'] == 'SLIDER'
                                ? 'SLIDER'
                                : 'CARD',
                            items: const [
                              DropdownMenuItem(
                                value: 'CARD',
                                child: Text('ภาพปก'),
                              ),
                              DropdownMenuItem(
                                value: 'SLIDER',
                                child: Text('Slider'),
                              ),
                            ],
                            onChanged: widget.canEdit && !saving
                                ? (v) => setState(() {
                                    entry.value['mode'] = v;
                                    dirty = true;
                                  })
                                : null,
                          ),
                        if (entry.value['type'] == 'NEWS' &&
                            entry.value['mode'] == 'SLIDER')
                          SizedBox(
                            width: 125,
                            child: TextFormField(
                              style: const TextStyle(fontSize: 14),
                              key: ValueKey('news-height-${entry.key}'),
                              initialValue: '${entry.value['height'] ?? 280}',
                              enabled: widget.canEdit && !saving,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'ความสูง (px)',
                                helperText: '100–800',
                              ),
                              validator: (value) {
                                final n = int.tryParse(value ?? '');
                                return n == null || n < 100 || n > 800
                                    ? '100–800'
                                    : null;
                              },
                              onChanged: (value) {
                                final n = int.tryParse(value);
                                setState(() {
                                  entry.value['height'] = n;
                                  dirty = true;
                                });
                              },
                            ),
                          ),
                        if (entry.value['type'] == 'NEWS' &&
                            entry.value['mode'] == 'SLIDER')
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                value: entry.value['showTextOverlay'] == true,
                                onChanged: widget.canEdit && !saving
                                    ? (value) => setState(() {
                                        entry.value['showTextOverlay'] =
                                            value == true;
                                        dirty = true;
                                      })
                                    : null,
                              ),
                              const Text('แสดงข้อความบนรูป'),
                            ],
                          ),
                        IconButton(
                          tooltip: 'เลื่อนขึ้น',
                          onPressed: widget.canEdit && entry.key > 0 && !saving
                              ? () => move(entry.key, 'MAIN', entry.key - 1)
                              : null,
                          icon: const Icon(Icons.arrow_upward, size: 18),
                        ),
                        IconButton(
                          tooltip: 'เลื่อนลง',
                          onPressed:
                              widget.canEdit &&
                                  entry.key < blocks.length - 1 &&
                                  !saving
                              ? () => move(entry.key, 'MAIN', entry.key + 2)
                              : null,
                          icon: const Icon(Icons.arrow_downward, size: 18),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final actions = (
      !loading && !saving,
      widget.canEdit && !loading && !saving,
      widget.canEdit && !loading && !saving && hasDraft && !dirty,
    );
    if (widget.actionState?.value != actions) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.actionState?.value != actions) {
          widget.actionState?.value = actions;
        }
      });
    }
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null && !hasDraft && blocks.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error!),
            TextButton(
              onPressed: () {
                setState(() => loading = true);
                _load();
              },
              child: const Text('ลองอีกครั้ง'),
            ),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'ออกแบบหน้า Intranet ก่อนเข้าสู่ระบบ',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (!useReferenceTemplate)
                    PopupMenuButton<String>(
                      enabled:
                          widget.canEdit && !saving && !useReferenceTemplate,
                      tooltip: 'เพิ่มประเภทข้อมูล',
                      onSelected: (type) => setState(() {
                        blocks.add({
                          'type': type,
                          'zone': 'MAIN',
                          'mode': type == 'NEWS'
                              ? 'CARD'
                              : type == 'ACTIVITY'
                              ? 'ALBUM'
                              : null,
                          'width': 2,
                        });
                        dirty = true;
                      }),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'ANNOUNCEMENT',
                          enabled: !blocks.any(
                            (b) => b['type'] == 'ANNOUNCEMENT',
                          ),
                          child: const Text('ประกาศ'),
                        ),
                        PopupMenuItem(
                          value: 'DOCUMENT',
                          enabled: !blocks.any((b) => b['type'] == 'DOCUMENT'),
                          child: const Text('เอกสาร'),
                        ),
                        PopupMenuItem(
                          value: 'NEWS',
                          enabled: !blocks.any((b) => b['type'] == 'NEWS'),
                          child: const Text('ข่าวสาร'),
                        ),
                        PopupMenuItem(
                          value: 'ACTIVITY',
                          enabled: !blocks.any((b) => b['type'] == 'ACTIVITY'),
                          child: const Text('อัลบัมกิจกรรม'),
                        ),
                        PopupMenuItem(
                          value: 'HOLIDAYS',
                          enabled: !blocks.any((b) => b['type'] == 'HOLIDAYS'),
                          child: const Text('วันหยุดประจำปี'),
                        ),
                        PopupMenuItem(
                          value: 'SERVICES',
                          enabled: !blocks.any((b) => b['type'] == 'SERVICES'),
                          child: const Text('บริการอื่น'),
                        ),
                        PopupMenuItem(
                          value: 'BIRTHDAY',
                          enabled: !blocks.any((b) => b['type'] == 'BIRTHDAY'),
                          child: const Text('วันเกิด'),
                        ),
                        PopupMenuItem(
                          value: 'WELCOME',
                          enabled: !blocks.any((b) => b['type'] == 'WELCOME'),
                          child: const Text('พนักงานใหม่'),
                        ),
                        PopupMenuItem(
                          value: 'VIDEO',
                          enabled: !blocks.any((b) => b['type'] == 'VIDEO'),
                          child: const Text('วิดีโอ'),
                        ),
                        PopupMenuItem(
                          value: 'CENTRAL',
                          enabled: !blocks.any((b) => b['type'] == 'CENTRAL'),
                          child: const Text('เมนูส่วนกลาง'),
                        ),
                        PopupMenuItem(
                          value: 'LOGIN',
                          enabled: !blocks.any((b) => b['type'] == 'LOGIN'),
                          child: const Text('Login'),
                        ),
                      ],
                      child: IgnorePointer(
                        child: FilledButton.icon(
                          onPressed: widget.canEdit && !saving ? () {} : null,
                          icon: const Icon(Icons.add),
                          label: const Text('เพิ่ม'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) => Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: constraints.maxWidth < 260
                              ? constraints.maxWidth
                              : 260,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: !useReferenceTemplate
                                ? 'CUSTOM'
                                : useHtmlTemplate
                                ? 'HTML'
                                : 'TEMPLATE',
                            decoration: const InputDecoration(
                              labelText: 'รูปแบบหน้าแรก',
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: 'CUSTOM',
                                child: Text('กำหนดเอง'),
                              ),
                              const DropdownMenuItem(
                                value: 'HTML',
                                child: Text('เลือกจากต้นแบบ HTML'),
                              ),
                              if (useReferenceTemplate && !useHtmlTemplate)
                                const DropdownMenuItem(
                                  value: 'TEMPLATE',
                                  enabled: false,
                                  child: Text('ต้นแบบ Flutter (รูปแบบเดิม)'),
                                ),
                            ],
                            onChanged: widget.canEdit && !saving
                                ? (value) => setState(() {
                                    _rememberHtmlSelection();
                                    if (value == 'HTML')
                                      _restoreHtmlSlot(referenceSlot);
                                    useReferenceTemplate = value != 'CUSTOM';
                                    useHtmlTemplate = value == 'HTML';
                                    if (useReferenceTemplate)
                                      referenceRevision ??=
                                          latestReferenceRevision;
                                    dirty = true;
                                    if (useReferenceTemplate &&
                                        referenceRevision == null)
                                      _refreshReference();
                                  })
                                : null,
                          ),
                        ),
                        if (useReferenceTemplate) ...[
                          if (useHtmlTemplate) ...[
                            SizedBox(
                              width: constraints.maxWidth < 190
                                  ? constraints.maxWidth
                                  : 190,
                              child: DropdownButtonFormField<int>(
                                isExpanded: true,
                                initialValue: referenceSlot,
                                decoration: const InputDecoration(
                                  labelText: 'ต้นแบบ',
                                ),
                                items: [
                                  for (var slot = 1; slot <= 10; slot++)
                                    DropdownMenuItem(
                                      value: slot,
                                      enabled: availableReferences.containsKey(
                                        slot,
                                      ),
                                      child: Text(
                                        'แบบที่ $slot${availableReferences.containsKey(slot) ? '' : ' (ยังไม่นำเข้า)'}',
                                      ),
                                    ),
                                ],
                                onChanged: widget.canEdit && !saving
                                    ? (slot) {
                                        if (slot == null) return;
                                        setState(() {
                                          _rememberHtmlSelection();
                                          _restoreHtmlSlot(slot);
                                          dirty = true;
                                        });
                                      }
                                    : null,
                              ),
                            ),
                          ],
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              Text(
                                latestReferenceRevision == null
                                    ? 'ยังไม่พบต้นแบบ กรุณานำเข้าใน Tab กำหนดต้นแบบ'
                                    : 'ต้นแบบแบบที่ $referenceSlot',
                              ),
                              TextButton.icon(
                                onPressed: widget.canEdit && !saving
                                    ? () async {
                                        await _refreshReference();
                                        if (!mounted) return;
                                        if (latestReferenceRevision != null &&
                                            referenceRevision !=
                                                latestReferenceRevision) {
                                          setState(() {
                                            referenceRevision =
                                                latestReferenceRevision;
                                            referenceBindings = {};
                                            dirty = true;
                                          });
                                        }
                                      }
                                    : null,
                                icon: const Icon(Icons.refresh),
                                label: const Text('ใช้รุ่นล่าสุด'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (useReferenceTemplate) ...[
                    if (useHtmlTemplate) ...[
                      const SizedBox(height: 8),
                      Text(
                        referenceSlot == 1
                            ? 'ข่าวสารแสดงใน Slider และกิจกรรมแสดงในภาพกิจกรรม ส่วนที่ยังไม่ได้จับคู่แสดงตามต้นแบบ'
                            : 'กำหนดพื้นที่ทุกประเภทที่เลือกแสดง และพื้นที่ที่ต้องการซ่อน เพื่อไม่ให้ข้อมูลตัวอย่างของต้นแบบปรากฏ',
                      ),
                      const SizedBox(height: 8),
                      Text(
                        referenceSections.isEmpty
                            ? 'ยังไม่ได้เลือกข้อมูลที่จะแสดง'
                            : 'ข้อมูลที่เลือกแสดง: ${referenceSections.map((type) => referenceSectionLabels[type] ?? type).join(', ')}',
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (!useHtmlTemplate) const Text('เลือกข้อมูลที่แสดง'),
                    if (!useHtmlTemplate)
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final entry in referenceSectionLabels.entries)
                            FilterChip(
                              label: Text(entry.value),
                              selected: referenceSections.contains(entry.key),
                              onSelected: widget.canEdit && !saving
                                  ? (value) => setState(() {
                                      if (value) {
                                        referenceSections.add(entry.key);
                                      } else {
                                        referenceSections.remove(entry.key);
                                      }
                                      dirty = true;
                                    })
                                  : null,
                            ),
                        ],
                      ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (useReferenceTemplate && useHtmlTemplate) ...[
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _brandSettings(),
                    const SizedBox(height: 12),
                    const Text('เลือกข้อมูลที่แสดง'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final entry in referenceSectionLabels.entries)
                          FilterChip(
                            label: Text(entry.value),
                            selected: referenceSections.contains(entry.key),
                            onSelected: widget.canEdit && !saving
                                ? (value) => setState(() {
                                    if (value) {
                                      referenceSections.add(entry.key);
                                    } else {
                                      referenceSections.remove(entry.key);
                                    }
                                    dirty = true;
                                  })
                                : null,
                          ),
                      ],
                    ),
                    if (referenceSlot != 1 &&
                        referenceSections.any(
                          (key) =>
                              key != 'LOGIN' &&
                              !referenceBindings.containsKey(key),
                        ))
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'ยังต้องกำหนดตำแหน่งบนต้นแบบ: ${referenceSections.where((key) => key != 'LOGIN' && !referenceBindings.containsKey(key)).map((key) => referenceSectionLabels[key] ?? key).join(', ')}',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (useHtmlTemplate &&
              useReferenceTemplate &&
              referenceRevision != null &&
              !_confirmingPublish)
            SizedBox(
              height: 720,
              child: FutureBuilder<dynamic>(
                key: ValueKey(referenceRevision),
                future: _templateHtml.putIfAbsent(
                  referenceRevision!,
                  () => widget.api.post(
                    '/api/intranet-public/templates/revisions/$referenceRevision',
                  ),
                ),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('โหลดต้นแบบไม่สำเร็จ กรุณาลองอีกครั้ง'),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: () => setState(
                              () => _templateHtml.remove(referenceRevision),
                            ),
                            child: const Text('ลองอีกครั้ง'),
                          ),
                          if (latestReferenceRevision != null &&
                              latestReferenceRevision != referenceRevision)
                            TextButton(
                              onPressed: () => setState(() {
                                referenceRevision = latestReferenceRevision;
                                referenceBindings = {};
                                dirty = true;
                              }),
                              child: const Text('ใช้ต้นแบบรุ่นล่าสุด'),
                            ),
                        ],
                      ),
                    );
                  }
                  if (!snapshot.hasData)
                    return const Center(child: CircularProgressIndicator());
                  final result = snapshot.data;
                  if (result is! Map || result['html'] is! String) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('ข้อมูลต้นแบบไม่ถูกต้อง กรุณาลองอีกครั้ง'),
                          OutlinedButton(
                            onPressed: () => setState(
                              () => _templateHtml.remove(referenceRevision),
                            ),
                            child: const Text('ลองอีกครั้ง'),
                          ),
                        ],
                      ),
                    );
                  }
                  if (referenceSlot == 1) {
                    final style = templateOneStyle(referenceSections);
                    return IntranetTemplatePreview(
                      key: ValueKey((referenceRevision, style)),
                      html: '${result['html']}$style',
                    );
                  }
                  return IntranetTemplateMapper(
                    key: ValueKey(referenceRevision),
                    html: result['html'] as String,
                    sections: referenceSectionLabels,
                    bindings: referenceBindings,
                    visibleSections: referenceSections,
                    onChanged: (value) => setState(() {
                      referenceBindings = value;
                      dirty = true;
                    }),
                    onVisibilityChanged: (value) => setState(() {
                      referenceSections
                        ..clear()
                        ..addAll(value);
                      dirty = true;
                    }),
                  );
                },
              ),
            ),
          if (!useReferenceTemplate) ...[
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'ตั้งค่าหน้าแรก',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    _brandSettings(),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Checkbox(
                              value: pageSettings['showTopBar'] != false,
                              onChanged: widget.canEdit && !saving
                                  ? (value) => setState(() {
                                      pageSettings['showTopBar'] =
                                          value == true;
                                      dirty = true;
                                    })
                                  : null,
                            ),
                            const Text('แสดงแถบด้านบน พร้อมโลโก้และปุ่ม Login'),
                          ],
                        ),
                        for (final entry in const [
                          ('buttonColor', 'สีพื้นปุ่ม Login'),
                          ('buttonTextColor', 'สีอักษรปุ่ม Login'),
                          ('topBackgroundColor', 'สีพื้นแถบบน'),
                          ('topTextColor', 'สีอักษรแถบบน'),
                        ])
                          OutlinedButton.icon(
                            onPressed: widget.canEdit && !saving
                                ? () =>
                                      chooseHeaderColor(pageSettings, entry.$1)
                                : null,
                            icon: pageColorSample(entry.$1),
                            label: Text(
                              '${entry.$2} ${pageSettings[entry.$1]}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                    if (pageSettings['showTopBar'] != false) ...[
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final text = TextFormField(
                            style: const TextStyle(fontSize: 14),
                            initialValue:
                                pageSettings['topText'] as String? ?? '',
                            maxLength: 200,
                            enabled: widget.canEdit && !saving,
                            decoration: const InputDecoration(
                              labelText: 'ข้อความแถบด้านบน',
                              counterText: '',
                            ),
                            onChanged: (value) {
                              pageSettings['topText'] = value;
                              setState(() => dirty = true);
                            },
                          );
                          final size = TextFormField(
                            style: const TextStyle(fontSize: 14),
                            initialValue:
                                '${pageSettings['topTextSize'] ?? 14}',
                            enabled: widget.canEdit && !saving,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'ขนาดอักษร (px)',
                              helperText: '10–72',
                            ),
                            onChanged: (value) {
                              pageSettings['topTextSize'] = int.tryParse(value);
                              setState(() => dirty = true);
                            },
                          );
                          final height = TextFormField(
                            style: const TextStyle(fontSize: 14),
                            initialValue:
                                '${pageSettings['topBarHeight'] ?? 64}',
                            enabled: widget.canEdit && !saving,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'ความสูงแถบบน (px)',
                              helperText: '56–240',
                            ),
                            onChanged: (value) {
                              pageSettings['topBarHeight'] = int.tryParse(
                                value,
                              );
                              setState(() => dirty = true);
                            },
                          );
                          return constraints.maxWidth < 500
                              ? Column(
                                  children: [
                                    text,
                                    const SizedBox(height: 12),
                                    height,
                                    const SizedBox(height: 12),
                                    size,
                                  ],
                                )
                              : Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: text),
                                    const SizedBox(width: 12),
                                    SizedBox(width: 170, child: height),
                                    const SizedBox(width: 12),
                                    SizedBox(width: 150, child: size),
                                  ],
                                );
                        },
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Checkbox(
                              value: pageSettings['showMessage'] == true,
                              onChanged: widget.canEdit && !saving
                                  ? (value) => setState(() {
                                      pageSettings['showMessage'] =
                                          value == true;
                                      dirty = true;
                                    })
                                  : null,
                            ),
                            const Text('แสดงแถบข้อความ'),
                          ],
                        ),
                        for (final entry in const [
                          ('backgroundColor', 'สีพื้นหลัง'),
                          ('textColor', 'สีอักษรหน้าแรก'),
                        ])
                          OutlinedButton.icon(
                            onPressed: widget.canEdit && !saving
                                ? () =>
                                      chooseHeaderColor(pageSettings, entry.$1)
                                : null,
                            icon: pageColorSample(entry.$1),
                            label: Text(
                              '${entry.$2} ${pageSettings[entry.$1]}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                    if (pageSettings['showMessage'] == true)
                      const SizedBox(height: 16),
                    if (pageSettings['showMessage'] == true)
                      for (var i = 0; i < 3; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final line =
                                  (pageSettings['messageLines'] as List)[i]
                                      as Map;
                              final text = TextFormField(
                                style: const TextStyle(fontSize: 14),
                                key: ValueKey('message-text-$i'),
                                initialValue: line['text'] as String? ?? '',
                                enabled: widget.canEdit && !saving,
                                maxLength: 200,
                                decoration: InputDecoration(
                                  labelText: 'ข้อความบรรทัดที่ ${i + 1}',
                                  counterText: '',
                                ),
                                onChanged: (value) {
                                  line['text'] = value;
                                  setState(() => dirty = true);
                                },
                              );
                              final size = TextFormField(
                                style: const TextStyle(fontSize: 14),
                                key: ValueKey('message-size-$i'),
                                initialValue: '${line['size'] ?? 15}',
                                enabled: widget.canEdit && !saving,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'ขนาดอักษร (px)',
                                  helperText: '10–72',
                                ),
                                onChanged: (value) {
                                  line['size'] = int.tryParse(value);
                                  setState(() => dirty = true);
                                },
                              );
                              return constraints.maxWidth < 400
                                  ? Column(
                                      children: [
                                        text,
                                        const SizedBox(height: 12),
                                        size,
                                      ],
                                    )
                                  : Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(child: text),
                                        const SizedBox(width: 12),
                                        SizedBox(width: 150, child: size),
                                      ],
                                    );
                            },
                          ),
                        ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth <= 600) return const SizedBox.shrink();
                return Row(
                  children: [
                    for (var column = 1; column <= 4; column++)
                      Expanded(
                        child: DragTarget<int>(
                          onWillAcceptWithDetails: (_) =>
                              widget.canEdit && !saving,
                          onAcceptWithDetails: (details) => setState(() {
                            final item = blocks[details.data];
                            final width =
                                (item['width'] as num?)?.toInt() ??
                                (item['zone'] == 'SIDE' ? 1 : 3);
                            item['column'] = column.clamp(1, 5 - width);
                            dirty = true;
                          }),
                          builder: (context, candidates, _) => Container(
                            margin: const EdgeInsets.only(right: 8, bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: candidates.isNotEmpty
                                  ? Theme.of(
                                      context,
                                    ).colorScheme.primaryContainer
                                  : Theme.of(
                                      context,
                                    ).colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'คอลัมน์ $column',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            designGrid(),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}
