part of 'intranet_pages.dart';

extension _IntranetHolidays on _IntranetPageState {
  String holidayDateText(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return '-';
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year.toString().padLeft(4, '0')}';
  }

  Widget holidaysView(Map<String, dynamic> data, Map<String, dynamic> actions) {
    final rows = _IntranetPageState.rowsOf(data['items']);
    final branches = _IntranetPageState.rowsOf(data['branches']);
    final total = _IntranetPageState.intOf(data['total']);
    return LayoutBuilder(
      builder: (context, viewport) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          caption(
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (viewport.maxWidth >= 1100)
                  LaooListCardToggle(
                    tokens: intranetUiTokens,
                    cards: cards,
                    onChanged: (value) =>
                        updateHolidayView(() => cards = value),
                  ),
                if (viewport.maxWidth >= 1100 && actions['create'] == true)
                  const SizedBox(width: 8),
                if (actions['create'] == true)
                  FilledButton.icon(
                    onPressed: () => holidayDialog(null, branches),
                    icon: const Icon(Icons.add),
                    label: const Text('เพิ่ม'),
                  ),
              ],
            ),
          ),
          SizedBox(height: intranetUiTokens.captionFilterSpacing),
          LaooFilterCard(
            tokens: intranetUiTokens,
            child: FilterHeightSync(
              builder: (context, key, height) => Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 300,
                    child: TextField(
                      key: key,
                      controller: search,
                      decoration: input(
                        'ค้นหารหัสหรือชื่อวันหยุด',
                        icon: Icons.search,
                      ),
                      onSubmitted: (_) {
                        page = 1;
                        reload();
                      },
                    ),
                  ),
                  FilledButton.icon(
                    style: ButtonStyle(
                      fixedSize: WidgetStatePropertyAll(
                        Size.fromHeight(height),
                      ),
                      minimumSize: const WidgetStatePropertyAll(Size.zero),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () {
                      page = 1;
                      reload();
                    },
                    icon: const Icon(Icons.search),
                    label: const Text('ค้นหา'),
                  ),
                  OutlinedButton.icon(
                    style: ButtonStyle(
                      fixedSize: WidgetStatePropertyAll(
                        Size.fromHeight(height),
                      ),
                      minimumSize: const WidgetStatePropertyAll(Size.zero),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () {
                      search.clear();
                      holidayBranch = '';
                      page = 1;
                      reload();
                    },
                    icon: const Icon(Icons.filter_alt_off_outlined),
                    label: const Text('ล้าง Filter'),
                  ),
                  if (branches.length > 1)
                    SizedBox(
                      width: 210,
                      child: DropdownButtonFormField<String>(
                        initialValue: holidayBranch,
                        decoration: input('สาขา'),
                        isExpanded: true,
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('ทุกสาขา'),
                          ),
                          ...branches.map(
                            (b) => DropdownMenuItem(
                              value: '${b['id']}',
                              child: Text('${b['name']}'),
                            ),
                          ),
                        ],
                        onChanged: (v) =>
                            updateHolidayView(() => holidayBranch = v ?? ''),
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
              child: LayoutBuilder(
                builder: (context, box) {
                  if (rows.isEmpty) {
                    return const Center(child: Text('ไม่พบข้อมูล'));
                  }
                  if (cards || box.maxWidth < 1100) {
                    return ListView.separated(
                      padding: intranetUiTokens.cardPadding,
                      itemCount: rows.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        return Card(
                          child: ListTile(
                            title: Text('${row['holidayName']}'),
                            subtitle: Text(
                              '${holidayDateText(row['holidayDate'])}\n${row['branchName']}  •  ${row['isActive'] == true ? 'ใช้งาน' : 'ไม่ใช้งาน'}',
                            ),
                            trailing: holidayActions(row, actions, branches),
                          ),
                        );
                      },
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.all(10),
                    child: LaooWorkspaceDataTable(
                      tokens: intranetUiTokens,
                      columns: const [
                        DataColumn(label: Text('จัดการ')),
                        DataColumn(label: Text('วันที่')),
                        DataColumn(label: Text('ชื่อวันหยุด')),
                        DataColumn(label: Text('สาขา')),
                        DataColumn(label: Text('สถานะ')),
                      ],
                      rows: rows
                          .map(
                            (row) => DataRow(
                              cells: [
                                DataCell(
                                  holidayActions(row, actions, branches),
                                ),
                                DataCell(
                                  Text(holidayDateText(row['holidayDate'])),
                                ),
                                DataCell(Text('${row['holidayName']}')),
                                DataCell(Text('${row['branchName']}')),
                                DataCell(
                                  Text(
                                    row['isActive'] == true
                                        ? 'ใช้งาน'
                                        : 'ไม่ใช้งาน',
                                  ),
                                ),
                              ],
                            ),
                          )
                          .toList(),
                    ),
                  );
                },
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

  Widget holidayActions(
    Map<String, dynamic> row,
    Map<String, dynamic> actions,
    List<Map<String, dynamic>> branches,
  ) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (actions['edit'] == true)
        IconButton(
          tooltip: 'แก้ไข',
          onPressed: () => holidayDialog(row, branches),
          icon: const Icon(Icons.edit_outlined),
        ),
      if (actions['delete'] == true)
        IconButton(
          tooltip: 'ลบ',
          onPressed: () => deleteHoliday(row),
          color: Theme.of(context).colorScheme.error,
          icon: const Icon(Icons.delete_outline),
        ),
    ],
  );
  Future<void> holidayDialog(
    Map<String, dynamic>? row,
    List<Map<String, dynamic>> branches,
  ) async {
    final name = TextEditingController(
      text: row?['holidayName']?.toString() ?? '',
    );
    DateTime selected =
        DateTime.tryParse(row?['holidayDate']?.toString() ?? '') ??
        DateTime.now();
    String branch = row?['branchId']?.toString() ?? '';
    bool active = row?['isActive'] != false, busy = false;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => LaooActionDialog(
          tokens: intranetUiTokens,
          width: 560,
          icon: Icons.event,
          title: row == null
              ? 'วันหยุดประจำปี > เพิ่ม'
              : 'วันหยุดประจำปี > แก้ไข',
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('ใช้งาน'),
                    const SizedBox(width: 8),
                    Switch(
                      value: active,
                      onChanged: busy
                          ? null
                          : (value) => refresh(() => active = value),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: name,
                maxLength: 200,
                decoration: input('ชื่อวันหยุด *').copyWith(counterText: ''),
              ),
              const SizedBox(height: 14),
              InkWell(
                onTap: busy
                    ? null
                    : () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: selected,
                          firstDate: DateTime(1900),
                          lastDate: DateTime(2200),
                        );
                        if (picked != null) refresh(() => selected = picked);
                      },
                child: InputDecorator(
                  decoration: input(
                    'วันที่วันหยุด *',
                    icon: Icons.calendar_today,
                  ),
                  child: Text(
                    '${selected.day.toString().padLeft(2, '0')}/${selected.month.toString().padLeft(2, '0')}/${selected.year}',
                  ),
                ),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: branch,
                isExpanded: true,
                decoration: input('สาขา'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('ทุกสาขา')),
                  ...branches.map(
                    (b) => DropdownMenuItem(
                      value: '${b['id']}',
                      child: Text('${b['name']}'),
                    ),
                  ),
                ],
                onChanged: busy ? null : (v) => refresh(() => branch = v ?? ''),
              ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => Navigator.pop(dialogContext, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (name.text.trim().isEmpty) {
                        showIntranetMessage(
                          context,
                          message: 'กรุณาระบุชื่อวันหยุด',
                          error: true,
                        );
                        return;
                      }
                      refresh(() => busy = true);
                      try {
                        final body = {
                          'holidayName': name.text.trim(),
                          'holidayDate':
                              '${selected.year.toString().padLeft(4, '0')}-${selected.month.toString().padLeft(2, '0')}-${selected.day.toString().padLeft(2, '0')}',
                          'branchId': branch.isEmpty
                              ? null
                              : int.tryParse(branch),
                          'isActive': active,
                          'rowVersion': row?['rowVersion'],
                        };
                        if (row == null) {
                          await api.post(
                            '/api/company/intranet/annual-holidays',
                            body: body,
                          );
                        } else {
                          await api.put(
                            '/api/company/intranet/annual-holidays/${row['id']}',
                            body: body,
                          );
                        }
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, true);
                        }
                      } catch (_) {
                        if (context.mounted) {
                          refresh(() => busy = false);
                          showIntranetMessage(
                            context,
                            message:
                                'บันทึกวันหยุดไม่สำเร็จ กรุณาตรวจสอบข้อมูลและลองใหม่',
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
    Future<void>.delayed(const Duration(milliseconds: 500), name.dispose);
    if (result == true && mounted) {
      showIntranetMessage(context, message: 'บันทึกวันหยุดแล้ว');
      reload();
    }
  }

  Future<void> deleteHoliday(Map<String, dynamic> row) async {
    final color = Theme.of(context).colorScheme.error;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide(color: color),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.delete_outline, color: color),
                    const SizedBox(width: 8),
                    Text(
                      'ยืนยันการลบข้อมูล',
                      style: intranetUiTokens.sectionStyle.copyWith(
                        color: color,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  color: color.withValues(alpha: .1),
                  child: Text(
                    '${row['holidayName']}',
                    style: TextStyle(color: color),
                  ),
                ),
                const SizedBox(height: 16),
                const Text('ข้อมูลที่ลบแล้วไม่สามารถเรียกคืนได้'),
                const Divider(height: 32),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('ยกเลิก'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: color,
                        foregroundColor: Theme.of(context).colorScheme.onError,
                      ),
                      onPressed: () => Navigator.pop(context, true),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('ลบ'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (confirmed == true && mounted) {
      await run(
        () => api.delete(
          '/api/company/intranet/annual-holidays/${row['id']}',
          query: {'rowVersion': '${row['rowVersion']}'},
        ),
        'ลบวันหยุดแล้ว',
      );
    }
  }
}
