part of 'intranet_pages.dart';

const _birthdayMonths = <String>[
  'มกราคม',
  'กุมภาพันธ์',
  'มีนาคม',
  'เมษายน',
  'พฤษภาคม',
  'มิถุนายน',
  'กรกฎาคม',
  'สิงหาคม',
  'กันยายน',
  'ตุลาคม',
  'พฤศจิกายน',
  'ธันวาคม',
];
const _birthdayColumns = <String, String>{
  'division': 'ฝ่าย',
  'department': 'แผนก',
  'position': 'ตำแหน่งงาน',
  'code': 'รหัสพนักงาน',
  'month': 'เดือนเกิด',
  'name': 'ชื่อจริง',
  'nickname': 'ชื่อเล่น',
};

extension _IntranetBirthdayCards on _IntranetPageState {
  Widget birthdayCardsView(
    Map<String, dynamic> data,
    Map<String, dynamic> actions,
  ) {
    final welcome = widget.menuCode == '43008';
    final columns = welcome
        ? <String, String>{
            for (final entry in _birthdayColumns.entries)
              if (entry.key != 'month') entry.key: entry.value,
            'startDate': 'วันที่เริ่มงาน',
          }
        : _birthdayColumns;
    final rows = _IntranetPageState.rowsOf(data['items']);
    final divisions = _IntranetPageState.rowsOf(data['divisions']);
    final departments = <String, Map<String, dynamic>>{};
    for (final department in _IntranetPageState.rowsOf(data['departments'])) {
      if (birthdayDivision.isEmpty ||
          '${department['divisionId']}' == birthdayDivision) {
        departments['${department['id']}'] = department;
      }
    }
    final total = _IntranetPageState.intOf(data['total']);
    final order = <String>[
      ...contentFieldOrder.where(columns.containsKey),
      ...columns.keys.where((k) => !contentFieldOrder.contains(k)),
    ].where((k) => !hiddenContentFields.contains(k)).toList();
    String value(Map<String, dynamic> row, String key) {
      if (key == 'startDate') {
        final date = DateTime.tryParse('${row[key] ?? ''}');
        return date == null
            ? '-'
            : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
      }
      if (key == 'month') {
        final n = _IntranetPageState.intOf(row[key]);
        return n >= 1 && n <= 12 ? _birthdayMonths[n - 1] : 'ไม่ระบุ';
      }
      final text = '${row[key] ?? ''}'.trim();
      return text.isEmpty ? '-' : text;
    }

    final comboStyle = TextStyle(
      fontSize: intranetUiTokens.tableStyle.fontSize,
      color: Theme.of(context).colorScheme.onSurface,
    );
    Widget action(Map<String, dynamic> row, {bool card = false}) => Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        if (actions['edit'] == true)
          TextButton.icon(
            onPressed: () => birthdayCardDialog(row),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('กำหนด'),
          ),
        if (row['hasPhoto'] == true)
          if (card)
            TextButton.icon(
              onPressed: () => showBirthdayPhoto(row),
              icon: const Icon(Icons.visibility_outlined),
              label: const Text('ดูรูป'),
            )
          else
            IconButton(
              tooltip: 'ดูรูป',
              onPressed: () => showBirthdayPhoto(row),
              icon: const Icon(Icons.visibility_outlined),
            ),
      ],
    );
    return LayoutBuilder(
      builder: (context, viewport) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          caption(
            trailing: viewport.maxWidth > 600
                ? LaooListCardToggle(
                    tokens: intranetUiTokens,
                    cards: cards,
                    onChanged: (v) => updateHolidayView(() => cards = v),
                  )
                : null,
          ),
          SizedBox(height: intranetUiTokens.captionFilterSpacing),
          LaooFilterCard(
            tokens: intranetUiTokens,
            child: FilterHeightSync(
              builder: (context, searchKey, height) => Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 280,
                    child: TextField(
                      key: searchKey,
                      controller: search,
                      decoration: input(
                        'ค้นหารหัส ชื่อจริง หรือชื่อเล่น',
                        icon: Icons.search,
                      ),
                      onSubmitted: (_) {
                        page = 1;
                        reload();
                      },
                    ),
                  ),
                  SizedBox(
                    height: height,
                    child: FilledButton.icon(
                      style: filterActionHeightStyle(height),
                      onPressed: () {
                        page = 1;
                        reload();
                      },
                      icon: const Icon(Icons.search),
                      label: const Text('ค้นหา'),
                    ),
                  ),
                  SizedBox(
                    height: height,
                    child: OutlinedButton.icon(
                      style: filterActionHeightStyle(height),
                      onPressed: () {
                        search.clear();
                        birthdayMonthFilter = '';
                        welcomeMonthFilter = '${DateTime.now().month}';
                        welcomeYearFilter = DateTime.now().year;
                        birthdayDivision = '';
                        birthdayDepartment = '';
                        page = 1;
                        reload();
                      },
                      icon: const Icon(Icons.filter_alt_off_outlined),
                      label: const Text('ล้าง Filter'),
                    ),
                  ),
                  SizedBox(
                    width: 160,
                    child: DropdownButtonFormField<String>(
                      initialValue: welcome ? welcomeMonthFilter : birthdayMonthFilter,
                      isExpanded: true,
                      style: comboStyle,
                      decoration: input(
                        welcome ? 'เดือนเริ่มงาน' : 'เดือนเกิด',
                      ),
                      items: [
                        if (!welcome)
                          const DropdownMenuItem(
                            value: '',
                            child: Text('ทั้งหมด'),
                          ),
                        if (!welcome)
                          const DropdownMenuItem(
                            value: 'none',
                            child: Text('ไม่ระบุ'),
                          ),
                        for (var i = 0; i < 12; i++)
                          DropdownMenuItem(
                            value: '${i + 1}',
                            child: Text(_birthdayMonths[i]),
                          ),
                      ],
                      onChanged: (v) {
                        if (welcome) {
                          welcomeMonthFilter = v ?? '${DateTime.now().month}';
                        } else {
                          birthdayMonthFilter = v ?? '';
                        }
                        page = 1;
                        reload();
                      },
                    ),
                  ),
                  if (welcome)
                    SizedBox(
                      width: 140,
                      child: DropdownButtonFormField<int>(
                        initialValue: welcomeYearFilter,
                        isExpanded: true,
                        style: comboStyle,
                        decoration: input('ปีเริ่มงาน'),
                        items: [
                          for (final year in [
                            DateTime.now().year - 1,
                            DateTime.now().year,
                            DateTime.now().year + 1,
                          ])
                            DropdownMenuItem(value: year, child: Text('$year')),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            welcomeYearFilter = value;
                            page = 1;
                            reload();
                          }
                        },
                      ),
                    ),
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<String>(
                      initialValue: birthdayDivision,
                      isExpanded: true,
                      style: comboStyle,
                      decoration: input('ฝ่าย'),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('ทั้งหมด'),
                        ),
                        ...divisions.map(
                          (d) => DropdownMenuItem(
                            value: '${d['id']}',
                            child: Text('${d['name']}'),
                          ),
                        ),
                      ],
                      onChanged: (v) {
                        birthdayDivision = v ?? '';
                        birthdayDepartment = '';
                        page = 1;
                        reload();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<String>(
                      initialValue: birthdayDepartment,
                      isExpanded: true,
                      style: comboStyle,
                      decoration: input('แผนก'),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('ทั้งหมด'),
                        ),
                        ...departments.values.map(
                          (d) => DropdownMenuItem(
                            value: '${d['id']}',
                            child: Text('${d['name']}'),
                          ),
                        ),
                      ],
                      onChanged: (v) {
                        birthdayDepartment = v ?? '';
                        page = 1;
                        reload();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: intranetUiTokens.sectionSpacing),
          Expanded(
            child: LaooTableCard(
              tokens: intranetUiTokens,
              child: rows.isEmpty
                  ? const Center(child: Text('ไม่พบข้อมูล'))
                  : (cards || viewport.maxWidth <= 600)
                  ? ListView.separated(
                      padding: intranetUiTokens.cardPadding,
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final row = rows[i];
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                action(row, card: true),
                                for (final key in order)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 3,
                                    ),
                                    child: Text(
                                      '${columns[key]}: ${value(row, key)}',
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    )
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: viewport.maxWidth < 1050
                            ? 1050
                            : viewport.maxWidth - 24,
                        child: LaooWorkspaceDataTable(
                          tokens: intranetUiTokens,
                          columns: [
                            if (!contentActionOnRight)
                              const DataColumn(label: Text('กำหนด')),
                            for (final key in order)
                              DataColumn(label: Text(columns[key]!)),
                            if (contentActionOnRight)
                              const DataColumn(label: Text('กำหนด')),
                          ],
                          rows: [
                            for (final row in rows)
                              DataRow(
                                cells: [
                                  if (!contentActionOnRight)
                                    DataCell(action(row)),
                                  for (final key in order)
                                    DataCell(Text(value(row, key))),
                                  if (contentActionOnRight)
                                    DataCell(action(row)),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),
          SizedBox(height: intranetUiTokens.sectionSpacing),
          LaooPaginationCard(
            tokens: intranetUiTokens,
            borderless: true,
            page: page,
            pageCount: total == 0
                ? 1
                : (total / _IntranetPageState.pageSize).ceil(),
            pageSize: _IntranetPageState.pageSize,
            total: total,
            onPrevious: page > 1
                ? () {
                    page--;
                    reload();
                  }
                : null,
            onNext: page * _IntranetPageState.pageSize < total
                ? () {
                    page++;
                    reload();
                  }
                : null,
          ),
        ],
      ),
    );
  }

  Future<void> showBirthdayPhoto(Map<String, dynamic> row) async {
    try {
      final detail = _IntranetPageState.mapOf(
        await api.get(
          '/api/company/intranet/${widget.menuCode == '43008' ? 'welcome-cards' : 'birthday-cards'}/${_IntranetPageState.idOf(row)}',
        ),
      );
      final encoded = detail['photo'];
      if (!mounted) return;
      if (encoded is! String || encoded.isEmpty) {
        showIntranetMessage(context, message: 'ไม่พบรูปภาพ', error: true);
        return;
      }
      final photo = base64Decode(encoded);
      await showDialog<void>(
        context: context,
        builder: (context) => LaooActionDialog(
          tokens: intranetUiTokens,
          icon: Icons.visibility_outlined,
          title: widget.menuCode == '43008'
              ? 'รูปการ์ดต้อนรับพนักงานใหม่'
              : 'รูปการ์ดอวยพรวันเกิด',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${row['code'] ?? ''}  ${row['name'] ?? ''}'),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .6,
                ),
                child: InteractiveViewer(
                  child: Image.memory(photo, fit: BoxFit.contain),
                ),
              ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('ปิด'),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        showIntranetMessage(
          context,
          message: 'โหลดรูปภาพไม่สำเร็จ',
          error: true,
        );
      }
    }
  }

  Future<void> birthdayCardDialog(Map<String, dynamic> row) async {
    final id = _IntranetPageState.idOf(row);
    final welcome = widget.menuCode == '43008';
    final endpoint = welcome ? 'welcome-cards' : 'birthday-cards';
    Map<String, dynamic> detail;
    try {
      detail = _IntranetPageState.mapOf(
        await api.get('/api/company/intranet/$endpoint/$id'),
      );
    } catch (_) {
      if (mounted) {
        showIntranetMessage(
          context,
          message: 'โหลดข้อมูลไม่สำเร็จ',
          error: true,
        );
      }
      return;
    }
    if (!mounted) return;
    int? month = detail['month'] is num
        ? (detail['month'] as num).toInt()
        : null;
    int? day = detail['day'] is num ? (detail['day'] as num).toInt() : null;
    Uint8List? photo;
    try {
      if (detail['photo'] is String) {
        photo = base64Decode(detail['photo'] as String);
      }
    } on FormatException {
      photo = null;
    }
    bool saving = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialog) => LaooActionDialog(
          tokens: intranetUiTokens,
          icon: Icons.cake_outlined,
          title: welcome
              ? 'การ์ดต้อนรับพนักงานใหม่ > กำหนด'
              : 'การ์ดอวยพรวันเกิด > กำหนด',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${row['code'] ?? ''}  ${row['name'] ?? ''}',
                style: intranetUiTokens.sectionStyle,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: saving
                    ? null
                    : () async {
                        final picked = await FilePicker.platform.pickFiles(
                          type: FileType.custom,
                          allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
                          withData: true,
                        );
                        if (picked == null || !dialogContext.mounted) return;
                        final file = picked.files.single;
                        if (file.bytes == null || file.size > 3 * 1024 * 1024) {
                          showIntranetMessage(
                            dialogContext,
                            message:
                                'เลือกรูป JPG, PNG หรือ WEBP ขนาดไม่เกิน 3 MB',
                            error: true,
                          );
                          return;
                        }
                        setDialog(() => photo = file.bytes);
                      },
                icon: const Icon(Icons.image_outlined),
                label: const Text('เลือกรูป (ไม่เกิน 3 MB)'),
              ),
              if (photo != null) ...[
                const SizedBox(height: 8),
                Image.memory(photo!, height: 120, fit: BoxFit.contain),
                TextButton.icon(
                  onPressed: saving
                      ? null
                      : () => setDialog(() => photo = null),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('นำรูปออก'),
                ),
              ],
              const SizedBox(height: 16),
              if (welcome)
                Builder(
                  builder: (context) {
                    final date = DateTime.tryParse('${row['startDate'] ?? ''}');
                    final formatted = date == null
                        ? '-'
                        : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
                    return Text('วันที่เริ่มงาน: $formatted');
                  },
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: day,
                        isExpanded: true,
                        style: TextStyle(
                          fontSize: intranetUiTokens.tableStyle.fontSize,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                        decoration: input('วันที่'),
                        items: [
                          const DropdownMenuItem<int>(
                            value: null,
                            child: Text('ไม่ระบุ'),
                          ),
                          for (var i = 1; i <= 31; i++)
                            DropdownMenuItem(value: i, child: Text('$i')),
                        ],
                        onChanged: saving
                            ? null
                            : (v) => setDialog(() => day = v),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: month,
                        isExpanded: true,
                        style: TextStyle(
                          fontSize: intranetUiTokens.tableStyle.fontSize,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                        decoration: input('เดือนเกิด'),
                        items: [
                          const DropdownMenuItem<int>(
                            value: null,
                            child: Text('ไม่ระบุ'),
                          ),
                          for (var i = 1; i <= 12; i++)
                            DropdownMenuItem(
                              value: i,
                              child: Text(_birthdayMonths[i - 1]),
                            ),
                        ],
                        onChanged: saving
                            ? null
                            : (v) => setDialog(() => month = v),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!welcome &&
                          ((day == null) != (month == null) ||
                              (day != null &&
                                  month != null &&
                                  day! > DateTime(2000, month! + 1, 0).day))) {
                        showIntranetMessage(
                          dialogContext,
                          message:
                              'กรุณาระบุวันและเดือนที่ถูกต้อง หรือไม่ระบุทั้งสองช่อง',
                          error: true,
                        );
                        return;
                      }
                      setDialog(() => saving = true);
                      try {
                        await api.put(
                          '/api/company/intranet/$endpoint/$id',
                          body: {
                            'day': day,
                            'month': month,
                            'photo': photo == null
                                ? null
                                : base64Encode(photo!),
                          },
                        );
                        if (!dialogContext.mounted) return;
                        Navigator.pop(dialogContext);
                        if (mounted) {
                          showIntranetMessage(
                            this.context,
                            message: 'บันทึกการ์ดวันเกิดแล้ว',
                          );
                          reload();
                        }
                      } catch (_) {
                        if (dialogContext.mounted) {
                          setDialog(() => saving = false);
                          showIntranetMessage(
                            dialogContext,
                            message: 'บันทึกไม่สำเร็จ กรุณาลองอีกครั้ง',
                            error: true,
                          );
                        }
                      }
                    },
              child: const Text('บันทึก'),
            ),
          ],
        ),
      ),
    );
  }
}
