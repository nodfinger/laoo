part of 'intranet_pages.dart';

const _birthdayFieldLabels = <String, String>{
  'code': 'รหัสพนักงาน',
  'name': 'ชื่อจริง',
  'nickname': 'ชื่อเล่น',
  'division': 'ฝ่าย',
  'department': 'แผนก',
  'position': 'ตำแหน่ง',
  'birthday': 'วันเกิด',
};
const _welcomeFieldLabels = <String, String>{
  ..._birthdayFieldLabels,
  'startDate': 'วันที่เริ่มงาน',
};

class _BirthdayLayout {
  const _BirthdayLayout({
    this.template = 1,
    this.orientation = 'LANDSCAPE',
    this.fields = const ['name', 'birthday'],
    this.background,
    this.positions = const {},
    this.photoWidthPercent = 22,
    this.photoHeightPercent = 55,
  });
  final int template;
  final String orientation;
  final List<String> fields;
  final Uint8List? background;
  final Map<String, double> positions;
  final int photoWidthPercent;
  final int photoHeightPercent;

  factory _BirthdayLayout.fromRow(
    Map<String, dynamic> row, {
    bool welcome = false,
  }) {
    final labels = welcome ? _welcomeFieldLabels : _birthdayFieldLabels;
    List<String> fields = ['name', welcome ? 'startDate' : 'birthday'];
    var positions = <String, double>{};
    try {
      final decoded = jsonDecode(row['fieldsJson']?.toString() ?? '');
      final fieldList = decoded is Map ? decoded['fields'] : decoded;
      if (decoded is Map && decoded['positions'] is Map) {
        positions = (decoded['positions'] as Map).map(
          (key, value) => MapEntry(key.toString(), (value as num).toDouble()),
        );
      }
      if (fieldList is List) {
        fields = fieldList
            .whereType<String>()
            .where(
              (key) =>
                  labels.containsKey(key) && (!welcome || key != 'birthday'),
            )
            .toList();
      }
    } catch (_) {}
    Uint8List? background;
    try {
      final raw = row['backgroundData']?.toString() ?? '';
      if (raw.isNotEmpty) background = base64Decode(raw);
    } catch (_) {}
    final number = _IntranetPageState.intOf(row['template']);
    return _BirthdayLayout(
      template: number >= 1 && number <= 3 ? number : 1,
      orientation: row['orientation'] == 'PORTRAIT' ? 'PORTRAIT' : 'LANDSCAPE',
      fields: fields,
      background: background,
      positions: positions,
      photoWidthPercent:
          (_IntranetPageState.intOf(row['photoWidthPercent']) == 0
                  ? 22
                  : _IntranetPageState.intOf(row['photoWidthPercent']))
              .clamp(1, 100),
      photoHeightPercent:
          (_IntranetPageState.intOf(row['photoHeightPercent']) == 0
                  ? 55
                  : _IntranetPageState.intOf(row['photoHeightPercent']))
              .clamp(1, 100),
    );
  }
}

class _BirthdayBanner extends StatelessWidget {
  const _BirthdayBanner({
    required this.layout,
    required this.event,
    this.welcome = false,
    this.onMove,
  });
  final _BirthdayLayout layout;
  final Map<String, dynamic> event;
  final bool welcome;
  final void Function(String, Offset, Size)? onMove;

  @override
  Widget build(BuildContext context) {
    String value(String key) {
      if (key == 'birthday' || key == 'startDate') {
        final date = DateTime.tryParse(event['eventDate']?.toString() ?? '');
        return date == null
            ? '-'
            : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}${key == 'startDate' ? '/${date.year}' : ''}';
      }
      final raw =
          event[key == 'code' ? 'employeeCode' : key]?.toString().trim() ?? '';
      return raw.isEmpty ? '-' : raw;
    }

    final details = layout.fields
        .map(
          (key) => Text(
            '${(welcome ? _welcomeFieldLabels : _birthdayFieldLabels)[key]}: ${value(key)}',
            style: intranetUiTokens.tableStyle,
          ),
        )
        .toList();
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: layout.template == 2
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        if (layout.template == 3)
          Wrap(spacing: 16, runSpacing: 6, children: details)
        else
          ...details.map(
            (item) =>
                Padding(padding: const EdgeInsets.only(bottom: 4), child: item),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final portrait = layout.orientation == 'PORTRAIT';
        final width = constraints.maxWidth.clamp(0.0, portrait ? 260.0 : 440.0);
        return Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: width,
            child: FutureBuilder<double>(
              future: greetingImageRatio(
                layout.background,
                portrait ? 55 / 85 : 85 / 55,
              ),
              builder: (context, snapshot) => AspectRatio(
                aspectRatio: snapshot.data ?? (portrait ? 55 / 85 : 85 / 55),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(
                      intranetUiTokens.radius,
                    ),
                    image: layout.background == null
                        ? null
                        : DecorationImage(
                            image: MemoryImage(layout.background!),
                            fit: BoxFit.contain,
                            alignment: Alignment.topCenter,
                          ),
                  ),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final dataLeft =
                          box.maxWidth *
                          ((layout.positions['dataLeft'] ?? 35).clamp(0, 95) /
                              100);
                      final dataTop =
                          box.maxHeight *
                          ((layout.positions['dataTop'] ?? 15).clamp(0, 95) /
                              100);
                      final photoLeft =
                          box.maxWidth *
                          ((layout.positions['photoLeft'] ?? 5).clamp(0, 95) /
                              100);
                      final photoTop =
                          box.maxHeight *
                          ((layout.positions['photoTop'] ?? 20).clamp(0, 95) /
                              100);
                      Uint8List? photo;
                      try {
                        final raw = event['photoData'];
                        if (raw is String && raw.isNotEmpty)
                          photo = base64Decode(raw);
                      } catch (_) {}
                      return Stack(
                        clipBehavior: Clip.hardEdge,
                        children: [
                          Positioned(
                            left: photoLeft,
                            top: photoTop,
                            child: SizedBox(
                              width:
                                  box.maxWidth * layout.photoWidthPercent / 100,
                              height:
                                  box.maxHeight *
                                  layout.photoHeightPercent /
                                  100,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onPanUpdate: onMove == null
                                    ? null
                                    : (details) => onMove!(
                                        'photo',
                                        details.delta,
                                        box.biggest,
                                      ),
                                child: photo == null
                                    ? (event['previewPhoto'] == true
                                          ? const ColoredBox(
                                              color: Colors.white70,
                                              child: Icon(
                                                Icons.person_outline,
                                                size: 48,
                                              ),
                                            )
                                          : const SizedBox.shrink())
                                    : Image.memory(photo, fit: BoxFit.contain),
                              ),
                            ),
                          ),
                          Positioned(
                            left: dataLeft,
                            top: dataTop,
                            right: 4,
                            bottom: 4,
                            child: FittedBox(
                              alignment: Alignment.topLeft,
                              fit: BoxFit.scaleDown,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onPanUpdate: onMove == null
                                    ? null
                                    : (details) => onMove!(
                                        'data',
                                        details.delta,
                                        box.biggest,
                                      ),
                                child: content,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BirthdayLayoutDialog extends StatefulWidget {
  const _BirthdayLayoutDialog({
    required this.api,
    required this.canEdit,
    this.welcome = false,
  });
  final JsonApiClient api;
  final bool canEdit;
  final bool welcome;
  @override
  State<_BirthdayLayoutDialog> createState() => _BirthdayLayoutDialogState();
}

class _BirthdayLayoutDialogState extends State<_BirthdayLayoutDialog> {
  int template = 1;
  String orientation = 'LANDSCAPE';
  List<String> order = _birthdayFieldLabels.keys.toList();
  Set<String> visible = {'name', 'birthday'};
  Uint8List? background;
  Map<String, double> positions = {
    'dataLeft': 35,
    'dataTop': 15,
    'photoLeft': 5,
    'photoTop': 10,
  };
  final positionControllers = <String, TextEditingController>{};
  final photoWidth = TextEditingController(text: '22');
  final photoHeight = TextEditingController(text: '55');
  int photoWidthPercent = 22, photoHeightPercent = 55;
  bool loading = true, saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    for (final entry in positions.entries) {
      positionControllers[entry.key] = TextEditingController(
        text: entry.value.toStringAsFixed(0),
      );
    }
    if (widget.welcome) {
      order = _welcomeFieldLabels.keys
          .where((key) => key != 'birthday')
          .toList();
      visible = {'name', 'startDate'};
    }
    _load();
  }

  @override
  void dispose() {
    for (final controller in positionControllers.values) {
      controller.dispose();
    }
    photoWidth.dispose();
    photoHeight.dispose();
    super.dispose();
  }

  void _movePosition(String part, Offset delta, Size size) {
    if (!widget.canEdit || saving || size.width <= 0 || size.height <= 0)
      return;
    final leftKey = '${part}Left';
    final topKey = '${part}Top';
    setState(() {
      positions[leftKey] = (positions[leftKey]! + delta.dx * 100 / size.width)
          .clamp(0.0, part == 'photo' ? (100.0 - photoWidthPercent) : 95.0);
      positions[topKey] = (positions[topKey]! + delta.dy * 100 / size.height)
          .clamp(0.0, part == 'photo' ? (100.0 - photoHeightPercent) : 95.0);
      for (final key in [leftKey, topKey]) {
        positionControllers[key]!.text = positions[key]!.toStringAsFixed(0);
      }
    });
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.get(
        '/api/company/intranet/settings/${widget.welcome ? 'welcome' : 'birthday'}-layout',
      );
      if (!mounted) return;
      final rows = _IntranetPageState.rowsOf(
        data is Map ? data['items'] : null,
      );
      if (rows.isNotEmpty) {
        final layout = _BirthdayLayout.fromRow(
          rows.first,
          welcome: widget.welcome,
        );
        template = 1;
        orientation = layout.orientation;
        background = layout.background;
        photoWidthPercent = layout.photoWidthPercent;
        photoHeightPercent = layout.photoHeightPercent;
        photoWidth.text = '$photoWidthPercent';
        photoHeight.text = '$photoHeightPercent';
        positions = {...positions, ...layout.positions};
        for (final entry in positionControllers.entries) {
          entry.value.text = positions[entry.key]!.toStringAsFixed(0);
        }
        visible = layout.fields.toSet();
        order = [
          ...layout.fields,
          ...(widget.welcome
                  ? _welcomeFieldLabels.keys.where((key) => key != 'birthday')
                  : _birthdayFieldLabels.keys)
              .where((key) => !visible.contains(key)),
        ];
      }
      setState(() => loading = false);
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'โหลดรูปแบบไม่สำเร็จ กรุณาลองใหม่';
        });
      }
    }
  }

  _BirthdayLayout get layout => _BirthdayLayout(
    template: template,
    orientation: orientation,
    fields: order.where(visible.contains).toList(),
    background: background,
    positions: positions,
    photoWidthPercent: photoWidthPercent,
    photoHeightPercent: photoHeightPercent,
  );

  Future<void> _pickImage() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png'],
      withData: true,
    );
    if (!mounted || picked == null || picked.files.isEmpty) return;
    final bytes = picked.files.single.bytes;
    if (bytes == null || bytes.isEmpty || bytes.length > 3 * 1024 * 1024) {
      showIntranetMessage(
        context,
        message: 'กรุณาเลือกรูป JPG หรือ PNG ขนาดไม่เกิน 3 MB',
        error: true,
      );
      return;
    }
    setState(() => background = bytes);
  }

  Future<void> _save() async {
    final w = int.tryParse(photoWidth.text.trim());
    final h = int.tryParse(photoHeight.text.trim());
    if (w == null || h == null || w < 1 || w > 100 || h < 1 || h > 100) {
      showIntranetMessage(
        context,
        message: 'กรุณาระบุขนาดรูปตั้งแต่ 1 ถึง 100 เปอร์เซ็นต์',
        error: true,
      );
      return;
    }
    setState(() => saving = true);
    try {
      await widget.api.put(
        '/api/company/intranet/settings/${widget.welcome ? 'welcome' : 'birthday'}-layout',
        body: {
          'template': template,
          'orientation': orientation,
          'fields': layout.fields,
          'positions': positions,
          'photoWidthPercent': w,
          'photoHeightPercent': h,
          'backgroundData': background == null
              ? null
              : base64Encode(background!),
        },
      );
      if (!mounted) return;
      Navigator.pop(context);
      showIntranetMessage(
        context,
        message: widget.welcome
            ? 'บันทึกรูปแบบต้อนรับพนักงานใหม่แล้ว'
            : 'บันทึกรูปแบบอวยพรวันเกิดแล้ว',
      );
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        showIntranetMessage(
          context,
          message: 'บันทึกรูปแบบไม่สำเร็จ กรุณาลองใหม่',
          error: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sample = <String, dynamic>{
      'previewPhoto': true,
      'employeeCode': 'E001',
      'name': 'สมชาย ใจดี',
      'nickname': 'ชาย',
      'division': 'ฝ่ายบริหาร',
      'department': 'แผนกบุคคล',
      'position': 'เจ้าหน้าที่',
      'eventDate': '2026-11-12',
    };
    return LaooActionDialog(
      tokens: intranetUiTokens,
      width: 720,
      maxWidth: 720,
      icon: Icons.cake_outlined,
      title: widget.welcome
          ? 'ต้อนรับพนักงานใหม่ > รูปแบบ'
          : 'อวยพรวันเกิด > รูปแบบ',
      content: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
          ? Column(
              children: [
                Text(error!),
                TextButton(
                  onPressed: () {
                    setState(() {
                      loading = true;
                      error = null;
                    });
                    _load();
                  },
                  child: const Text('ลองอีกครั้ง'),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('ตัวอย่างการ์ด', style: intranetUiTokens.sectionStyle),
                const SizedBox(height: 12),
                _BirthdayBanner(
                  layout: layout,
                  event: sample,
                  welcome: widget.welcome,
                  onMove: widget.canEdit ? _movePosition : null,
                ),
                if (widget.canEdit)
                  const Padding(
                    padding: EdgeInsets.only(top: 8, bottom: 8),
                    child: Text('ลากรูปหรือข้อความเพื่อจัดตำแหน่ง'),
                  ),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: 180,
                      child: TextFormField(
                        controller: photoWidth,
                        enabled: widget.canEdit,
                        style: intranetUiTokens.inputStyle,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'ขนาดรูป กว้าง (%) *',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (value) {
                          final n = int.tryParse(value);
                          if (n != null && n >= 1 && n <= 100)
                            setState(() => photoWidthPercent = n);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 180,
                      child: TextFormField(
                        controller: photoHeight,
                        enabled: widget.canEdit,
                        style: intranetUiTokens.inputStyle,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'ขนาดรูป สูง (%) *',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (value) {
                          final n = int.tryParse(value);
                          if (n != null && n >= 1 && n <= 100)
                            setState(() => photoHeightPercent = n);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final entry in const {
                      'dataLeft': 'ข้อมูล Left (%)',
                      'dataTop': 'ข้อมูล Top (%)',
                      'photoLeft': 'รูป Left (%)',
                      'photoTop': 'รูป Top (%)',
                    }.entries)
                      SizedBox(
                        width: 150,
                        child: TextFormField(
                          key: ValueKey(entry.key),
                          controller: positionControllers[entry.key],
                          enabled: widget.canEdit,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(labelText: entry.value),
                          onChanged: (value) {
                            final n = double.tryParse(value);
                            if (n != null && n >= 0 && n <= 100)
                              setState(() => positions[entry.key] = n);
                          },
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final imageButton = Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: widget.canEdit ? _pickImage : null,
                          icon: const Icon(Icons.image_outlined),
                          label: const Text('เลือกรูปพื้นหลัง (ไม่เกิน 3 MB)'),
                        ),
                        if (background != null && widget.canEdit)
                          TextButton(
                            onPressed: () => setState(() => background = null),
                            child: const Text('นำรูปออก'),
                          ),
                      ],
                    );
                    final orientationField = DropdownButtonFormField<String>(
                      initialValue: orientation,
                      decoration: const InputDecoration(labelText: 'แนวแสดงผล'),
                      items: const [
                        DropdownMenuItem(
                          value: 'LANDSCAPE',
                          child: Text('แนวนอน'),
                        ),
                        DropdownMenuItem(
                          value: 'PORTRAIT',
                          child: Text('แนวตั้ง'),
                        ),
                      ],
                      onChanged: widget.canEdit
                          ? (value) => setState(
                              () => orientation = value ?? 'LANDSCAPE',
                            )
                          : null,
                    );
                    return constraints.maxWidth < 500
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              imageButton,
                              const SizedBox(height: 16),
                              orientationField,
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(child: imageButton),
                              const SizedBox(width: 16),
                              Expanded(child: orientationField),
                            ],
                          );
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  'เลือกข้อมูลและจัดลำดับ',
                  style: intranetUiTokens.sectionStyle,
                ),
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: order.length,
                  onReorderItem: (oldIndex, newIndex) {
                    if (!widget.canEdit) return;
                    setState(() {
                      final item = order.removeAt(oldIndex);
                      order.insert(newIndex, item);
                    });
                  },
                  itemBuilder: (context, index) {
                    final key = order[index];
                    return Row(
                      key: ValueKey(key),
                      children: [
                        Checkbox(
                          value: visible.contains(key),
                          onChanged: widget.canEdit
                              ? (value) => setState(() {
                                  if (value == true) {
                                    visible.add(key);
                                  } else {
                                    visible.remove(key);
                                  }
                                })
                              : null,
                        ),
                        Expanded(
                          child: Text(
                            (widget.welcome
                                ? _welcomeFieldLabels
                                : _birthdayFieldLabels)[key]!,
                          ),
                        ),
                        if (widget.canEdit)
                          ReorderableDragStartListener(
                            index: index,
                            child: const Padding(
                              padding: EdgeInsets.all(12),
                              child: Icon(Icons.drag_handle),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
      actions: [
        OutlinedButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('ปิด'),
        ),
        if (widget.canEdit)
          FilledButton(
            onPressed: loading || saving || error != null ? null : _save,
            child: const Text('บันทึก'),
          ),
      ],
    );
  }
}
