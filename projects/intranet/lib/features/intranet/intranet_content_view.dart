// ignore_for_file: invalid_use_of_protected_member, deprecated_member_use, prefer_interpolation_to_compose_strings

part of 'intranet_pages.dart';

extension _IntranetContentView on _IntranetPageState {
  Widget _defaultApproverField(
    String key,
    Map<String, dynamic> options,
    bool canEdit,
  ) {
    final employees = _IntranetPageState.rowsOf(
      options['employees'],
    ).where((e) => e['isApprover'] == true).toList();
    final selected = contentDefaultApprovers[key];
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 12),
      child: DropdownButtonFormField<int?>(
        value: employees.any((e) => _IntranetPageState.idOf(e) == selected)
            ? selected
            : null,
        isExpanded: true,
        style: Theme.of(context).textTheme.titleMedium,
        decoration: input('ผู้อนุมัติเริ่มต้น').copyWith(
          suffixIcon: IconButton(
            icon: const Icon(Icons.search),
            tooltip: 'ค้นหาผู้อนุมัติ',
            onPressed: canEdit
                ? () => _findDefaultApprover(key, employees, options)
                : null,
          ),
        ),
        items: [
          const DropdownMenuItem<int?>(value: null, child: SizedBox.shrink()),
          ...employees.map(
            (e) => DropdownMenuItem<int?>(
              value: _IntranetPageState.idOf(e),
              child: Text(
                _IntranetPageState.textOf(e, 'name'),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
        onChanged: canEdit
            ? (value) => setState(() => contentDefaultApprovers[key] = value)
            : null,
      ),
    );
  }

  Future<void> _findDefaultApprover(
    String key,
    List<Map<String, dynamic>> employees,
    Map<String, dynamic> options,
  ) async {
    final departments = _IntranetPageState.rowsOf(options['departments']);
    int? department = departments.isEmpty
        ? null
        : _IntranetPageState.idOf(departments.first);
    final search = TextEditingController();
    final result = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) {
          final query = search.text.trim().toLowerCase();
          final rows = employees
              .where(
                (e) =>
                    (department == null ||
                        _IntranetPageState.intOf(e['departmentId']) ==
                            department) &&
                    '${e['name']} ${e['code']}'.toLowerCase().contains(query),
              )
              .toList();
          return AlertDialog(
            title: const Text('ค้นหาผู้อนุมัติ'),
            content: SizedBox(
              width: 520,
              height: 440,
              child: Column(
                children: [
                  TextField(
                    controller: search,
                    decoration: input(
                      'ค้นหาชื่อหรือรหัสพนักงาน',
                    ).copyWith(prefixIcon: const Icon(Icons.search)),
                    onChanged: (_) => refresh(() {}),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<int?>(
                    value: department,
                    style: Theme.of(context).textTheme.titleMedium,
                    decoration: input('แผนก'),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('ทั้งหมด'),
                      ),
                      ...departments.map(
                        (d) => DropdownMenuItem<int?>(
                          value: _IntranetPageState.idOf(d),
                          child: Text(_IntranetPageState.textOf(d, 'name')),
                        ),
                      ),
                    ],
                    onChanged: (v) => refresh(() => department = v),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: rows.isEmpty
                        ? const Center(child: Text('ไม่พบพนักงาน'))
                        : ListView.separated(
                            itemCount: rows.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (_, index) => ListTile(
                              title: Text(
                                _IntranetPageState.textOf(rows[index], 'name'),
                              ),
                              onTap: () => Navigator.pop(
                                dialogContext,
                                _IntranetPageState.idOf(rows[index]),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('ยกเลิก'),
              ),
            ],
          );
        },
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 500), search.dispose);
    if (result != null && mounted) {
      setState(() => contentDefaultApprovers[key] = result);
    }
  }

  Widget settingsView(
    Map<String, dynamic> data,
    Map<String, dynamic> actions,
    Map<String, dynamic> options,
  ) {
    if (!settingsReady) {
      settingsReady = true;
      showCentralMenus = data['showCentralMenus'] == true;
      for (final key in [
        'requireApprovalAnnouncement',
        'requireApprovalDocument',
        'requireApprovalNews',
        'requireApprovalActivity',
        'requireApprovalVideo',
      ]) {
        contentApproval[key] = data[key] != false;
      }
      for (final key in [
        'defaultApproverAnnouncementID',
        'defaultApproverDocumentID',
        'defaultApproverNewsID',
        'defaultApproverActivityID',
        'defaultApproverVideoID',
      ]) {
        contentDefaultApprovers[key] = data[key] == null
            ? null
            : _IntranetPageState.intOf(data[key]);
      }
      birthdayEnabled = data['birthdayEnabled'] == true;
      birthdayCardDisplayMode = data['birthdayCardDisplayMode'] == 'MANUAL'
          ? 'MANUAL'
          : 'AUTO';
      welcomeCardDisplayMode = data['welcomeCardDisplayMode'] == 'MANUAL'
          ? 'MANUAL'
          : 'AUTO';
      birthdayAllowLike = data['birthdayAllowLike'] != false;
      birthdayAllowMessage = data['birthdayAllowMessage'] != false;
      birthdayAllowImage = data['birthdayAllowImage'] != false;
      newEmployeeWelcomeEnabled = data['newEmployeeWelcomeEnabled'] == true;
      newEmployeeWelcomeAllowLike =
          data['newEmployeeWelcomeAllowLike'] != false;
      newEmployeeWelcomeAllowMessage =
          data['newEmployeeWelcomeAllowMessage'] != false;
      newEmployeeWelcomeAllowImage =
          data['newEmployeeWelcomeAllowImage'] != false;
      annualHolidayEnabled = data['annualHolidayEnabled'] == true;
      otherServicesEnabled = data['otherServicesEnabled'] == true;
      newsEnabled = data['newsEnabled'] == true;
      newsDisplayMode = data['newsDisplayMode'] == 'SLIDER' ? 'SLIDER' : 'CARD';
      videoEnabled = data['videoEnabled'] == true;
      activityPhotosEnabled = data['activityPhotosEnabled'] == true;
      birthdayDays.text = (data['birthdayDisplayDaysAfterBirthday'] ?? 7)
          .toString();
      birthdayDisplayMode = data['birthdayDisplayMode'] == 'MONTH'
          ? 'MONTH'
          : 'DAYS';
      birthdayBefore.text = (data['birthdayDaysBefore'] ?? 15).toString();
      birthdayAfter.text = (data['birthdayDaysAfter'] ?? 15).toString();
      newsImageMax.text = (data['newsImageMaxMb'] ?? 3).toString();
      activityImageMax.text = (data['activityImageMaxMb'] ?? 3).toString();
      videoMax.text = (data['videoMaxMb'] ?? 100).toString();
      newEmployeeDays.text = (data['newEmployeeWelcomeDaysAfterStart'] ?? 7)
          .toString();
      otherServices = _IntranetPageState.rowsOf(data['otherServices'])
          .map<Map<String, dynamic>>(
            (row) => <String, dynamic>{
              'draftKey': nextServiceDraftKey++,
              'isEnabled': row['isEnabled'] != false,
              'serviceName': (row['serviceName'] ?? '').toString(),
              'serviceLink': (row['serviceLink'] ?? '').toString(),
            },
          )
          .toList();
      days.text = (data['defaultPublishDays'] ?? 30).toString();
      Map<String, dynamic> typeSettings = {};
      try {
        final raw = data['contentTypeSettingsJson'];
        if (raw is String && raw.isNotEmpty) {
          typeSettings = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        }
      } catch (_) {
        typeSettings = {};
      }
      for (final code in _IntranetPageState.contentTypes) {
        final value = typeSettings[code];
        final config = value is Map ? value : const {};
        contentPublishDays[code]!.text =
            (config['days'] ?? data['defaultPublishDays'] ?? 30).toString();
        contentRecentLimits[code]!.text =
            (config['limit'] ?? (code == 'VIDEO' ? 3 : 10)).toString();
      }
      final activitySettings = typeSettings['ACTIVITY'];
      activityCardWidth.text =
          ((activitySettings is Map ? activitySettings['cardWidth'] : null) ??
                  280)
              .toString();
      activityCardHeight.text =
          ((activitySettings is Map ? activitySettings['cardHeight'] : null) ??
                  260)
              .toString();
      activityTitlePosition =
          activitySettings is Map &&
              (activitySettings['titlePosition'] == 'BOTTOM' ||
                  activitySettings['titlePosition'] == 'NONE')
          ? activitySettings['titlePosition'] as String
          : 'TOP';
      final newsSettings = typeSettings['NEWS'];
      newsSliderSeconds.text =
          ((newsSettings is Map ? newsSettings['sliderSeconds'] : null) ?? 5)
              .toString();
      final videoSettings = typeSettings['VIDEO'];
      videoDisplayMode = videoSettings is Map && videoSettings['displayMode'] == 'CARD' ? 'CARD' : 'SLIDER';
      videoSliderSeconds.text = ((videoSettings is Map ? videoSettings['sliderSeconds'] : null) ?? 5).toString();
    }
    final canEdit = actions['edit'] == true;
    return DefaultTabController(
      length: 4,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Builder(
            builder: (context) => AnimatedBuilder(
              animation: DefaultTabController.of(context),
              builder: (context, _) =>
                  ValueListenableBuilder<(bool, bool, bool)>(
                    valueListenable: publicEditorActions,
                    builder: (context, state, _) => caption(
                      trailing: DefaultTabController.of(context).index != 2
                          ? null
                          : Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.end,
                              children: [
                                OutlinedButton(
                                  onPressed: state.$1
                                      ? () => publicEditorKey.currentState
                                            ?.preview()
                                      : null,
                                  child: const Text('ดูตัวอย่าง'),
                                ),
                                OutlinedButton(
                                  onPressed: state.$2
                                      ? () =>
                                            publicEditorKey.currentState?.save()
                                      : null,
                                  child: const Text('บันทึกฉบับร่าง'),
                                ),
                                FilledButton(
                                  onPressed: state.$3
                                      ? () => publicEditorKey.currentState
                                            ?.publish()
                                      : null,
                                  child: const Text('เผยแพร่'),
                                ),
                              ],
                            ),
                    ),
                  ),
            ),
          ),
          SizedBox(height: intranetUiTokens.sectionSpacing),
          LaooSurfaceCard(
            tokens: intranetUiTokens,
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicatorSize: TabBarIndicatorSize.label,
              tabs: const [
                Tab(
                  child: Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('ตั้งค่าระบบ'),
                  ),
                ),
                Tab(
                  child: Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('บริการอื่น'),
                  ),
                ),
                Tab(
                  child: Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('ออกแบบหน้าแรก'),
                  ),
                ),
                Tab(
                  child: Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('กำหนดต้นแบบ'),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: intranetUiTokens.sectionSpacing),
          Expanded(
            child: TabBarView(
              children: [
                SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LaooSurfaceCard(
                        tokens: intranetUiTokens,
                        child: _settingsCardCaption('ตั้งค่าระบบ', canEdit),
                      ),
                      SizedBox(height: intranetUiTokens.sectionSpacing),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final gap = intranetUiTokens.sectionSpacing;
                          final cardWidth = constraints.maxWidth >= 760
                              ? (constraints.maxWidth - gap) / 2
                              : constraints.maxWidth;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              SizedBox(
                                width: cardWidth,
                                child: LaooSurfaceCard(
                                  tokens: intranetUiTokens,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _settingsSectionTitle(
                                        'ค่าการทำงานปัจจุบัน',
                                      ),
                                      _settingsDivider(height: 36),
                                      _settingSwitch(
                                        'แสดงเมนูส่วนกลางที่หน้า Intranet',
                                        showCentralMenus,
                                        canEdit,
                                        (value) => showCentralMenus = value,
                                      ),
                                      _settingsDivider(),
                                      _settingsSectionTitle(
                                        'ประเภทเนื้อหาที่ต้องผ่านการอนุมัติ',
                                      ),
                                      for (final item
                                          in <(String, String, String)>[
                                            (
                                              'requireApprovalAnnouncement',
                                              'ประกาศ',
                                              'defaultApproverAnnouncementID',
                                            ),
                                            (
                                              'requireApprovalDocument',
                                              'เอกสาร',
                                              'defaultApproverDocumentID',
                                            ),
                                            (
                                              'requireApprovalNews',
                                              'ข่าว',
                                              'defaultApproverNewsID',
                                            ),
                                            (
                                              'requireApprovalActivity',
                                              'กิจกรรม',
                                              'defaultApproverActivityID',
                                            ),
                                            (
                                              'requireApprovalVideo',
                                              'Video',
                                              'defaultApproverVideoID',
                                            ),
                                          ])
                                        LayoutBuilder(
                                          builder: (context, constraints) {
                                            final toggle = _settingSwitch(
                                              item.$2,
                                              contentApproval[item.$1] ?? true,
                                              canEdit,
                                              (value) =>
                                                  contentApproval[item.$1] =
                                                      value,
                                            );
                                            final field = _defaultApproverField(
                                              item.$3,
                                              options,
                                              canEdit,
                                            );
                                            final code = switch (item.$1) {
                                              'requireApprovalAnnouncement' =>
                                                'ANNOUNCEMENT',
                                              'requireApprovalDocument' =>
                                                'DOCUMENT',
                                              'requireApprovalNews' => 'NEWS',
                                              'requireApprovalActivity' =>
                                                'ACTIVITY',
                                              _ => 'VIDEO',
                                            };
                                            final inputs = [
                                              TextFormField(
                                                controller:
                                                    contentPublishDays[code],
                                                enabled: canEdit,
                                                keyboardType:
                                                    TextInputType.number,
                                                style:
                                                    intranetUiTokens.tableStyle,
                                                decoration: input(
                                                  'จำนวนวันเผยแพร่ *',
                                                ),
                                              ),
                                              TextFormField(
                                                controller:
                                                    contentRecentLimits[code],
                                                enabled: canEdit,
                                                keyboardType:
                                                    TextInputType.number,
                                                style:
                                                    intranetUiTokens.tableStyle,
                                                decoration: input(
                                                  'แสดงรายการล่าสุด *',
                                                ),
                                              ),
                                            ];
                                            if (constraints.maxWidth >= 520) {
                                              return Padding(
                                                padding: const EdgeInsets.only(
                                                  bottom: 16,
                                                ),
                                                child: Row(
                                                  children: [
                                                    Expanded(
                                                      flex: 2,
                                                      child: toggle,
                                                    ),
                                                    if (contentApproval[item
                                                            .$1] ==
                                                        true) ...[
                                                      const SizedBox(width: 12),
                                                      Expanded(
                                                        flex: 3,
                                                        child: field,
                                                      ),
                                                    ],
                                                    const SizedBox(width: 12),
                                                    Expanded(
                                                      flex: 2,
                                                      child: inputs[0],
                                                    ),
                                                    const SizedBox(width: 12),
                                                    Expanded(
                                                      flex: 2,
                                                      child: inputs[1],
                                                    ),
                                                  ],
                                                ),
                                              );
                                            }
                                            return Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                if (contentApproval[item.$1] !=
                                                    true)
                                                  toggle
                                                else if (constraints.maxWidth <
                                                    430)
                                                  Column(
                                                    children: [toggle, field],
                                                  )
                                                else
                                                  Row(
                                                    children: [
                                                      SizedBox(
                                                        width: 190,
                                                        child: toggle,
                                                      ),
                                                      const SizedBox(width: 16),
                                                      Expanded(child: field),
                                                    ],
                                                  ),
                                                const SizedBox(height: 12),
                                                if (constraints.maxWidth <
                                                    430) ...[
                                                  inputs[0],
                                                  const SizedBox(height: 12),
                                                  inputs[1],
                                                ] else
                                                  Row(
                                                    children: [
                                                      Expanded(
                                                        child: inputs[0],
                                                      ),
                                                      const SizedBox(width: 12),
                                                      Expanded(
                                                        child: inputs[1],
                                                      ),
                                                    ],
                                                  ),
                                                const SizedBox(height: 16),
                                              ],
                                            );
                                          },
                                        ),
                                      const SizedBox(height: 16),
                                      TextFormField(
                                        controller: newsImageMax,
                                        enabled: canEdit,
                                        keyboardType: TextInputType.number,
                                        style: intranetUiTokens.tableStyle,
                                        decoration: input(
                                          'ขนาดรูปข่าวสารไม่เกิน (MB) *',
                                        ),
                                      ),
                                      const SizedBox(height: 16),
                                      TextFormField(
                                        controller: activityImageMax,
                                        enabled: canEdit,
                                        keyboardType: TextInputType.number,
                                        style: intranetUiTokens.tableStyle,
                                        decoration: input(
                                          'ขนาดรูปภาพกิจกรรมไม่เกิน (MB) *',
                                        ),
                                      ),
                                      const SizedBox(height: 16),
                                      TextFormField(
                                        controller: videoMax,
                                        enabled: canEdit,
                                        keyboardType: TextInputType.number,
                                        style: intranetUiTokens.tableStyle,
                                        decoration: input(
                                          'ขนาดคลิป MP4 ไม่เกิน (MB) *',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: cardWidth,
                                child: LaooSurfaceCard(
                                  tokens: intranetUiTokens,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _settingsSectionTitle(
                                        'เนื้อหาและการมีส่วนร่วม',
                                      ),
                                      _settingsDivider(height: 36),
                                      LayoutBuilder(
                                        builder: (context, constraints) {
                                          final label = Text(
                                            'ข้อมูลข่าวสาร',
                                            style: intranetUiTokens.tableStyle,
                                          );
                                          final selector =
                                              DropdownButtonFormField<String>(
                                                style:
                                                    intranetUiTokens.tableStyle,
                                                value: newsDisplayMode,
                                                isExpanded: true,
                                                decoration: input('รูปแบบแสดง'),
                                                items: const [
                                                  DropdownMenuItem(
                                                    value: 'CARD',
                                                    child: Text('Card'),
                                                  ),
                                                  DropdownMenuItem(
                                                    value: 'SLIDER',
                                                    child: Text('รูปภาพเลื่อน'),
                                                  ),
                                                ],
                                                onChanged: canEdit
                                                    ? (value) => setState(
                                                        () => newsDisplayMode =
                                                            value ?? 'CARD',
                                                      )
                                                    : null,
                                              );
                                          final seconds = TextFormField(
                                            controller: newsSliderSeconds,
                                            enabled: canEdit,
                                            keyboardType: TextInputType.number,
                                            style: intranetUiTokens.tableStyle,
                                            decoration: input(
                                              'เลื่อนทุก (วินาที) *',
                                            ),
                                          );
                                          if (constraints.maxWidth < 360) {
                                            return Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                label,
                                                const SizedBox(height: 12),
                                                selector,
                                                const SizedBox(height: 12),
                                                seconds,
                                              ],
                                            );
                                          }
                                          return Row(
                                            children: [
                                              SizedBox(
                                                width: 150,
                                                child: label,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(child: selector),
                                              const SizedBox(width: 12),
                                              Expanded(child: seconds),
                                            ],
                                          );
                                        },
                                      ),
                                      _settingsDivider(),
                                      LayoutBuilder(builder: (context, constraints) {
                                        final selector = DropdownButtonFormField<String>(
                                          value: videoDisplayMode,
                                          isExpanded: true,
                                          style: intranetUiTokens.tableStyle,
                                          decoration: input('รูปแบบแสดง'),
                                          items: const [
                                            DropdownMenuItem(value: 'CARD', child: Text('Card')),
                                            DropdownMenuItem(value: 'SLIDER', child: Text('เลื่อน')),
                                          ],
                                          onChanged: canEdit ? (value) => setState(() => videoDisplayMode = value ?? 'SLIDER') : null,
                                        );
                                        final seconds = TextFormField(
                                          controller: videoSliderSeconds,
                                          enabled: canEdit && videoDisplayMode == 'SLIDER',
                                          keyboardType: TextInputType.number,
                                          style: intranetUiTokens.tableStyle,
                                          decoration: input('เลื่อนทุก (วินาที) *'),
                                        );
                                        if (constraints.maxWidth < 360) {
                                          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                            Text('คลิป', style: intranetUiTokens.tableStyle),
                                            const SizedBox(height: 12), selector,
                                            const SizedBox(height: 12), seconds,
                                          ]);
                                        }
                                        return Row(children: [
                                          SizedBox(width: 150, child: Text('คลิป', style: intranetUiTokens.tableStyle)),
                                          const SizedBox(width: 12), Expanded(child: selector),
                                          const SizedBox(width: 12), Expanded(child: seconds),
                                        ]);
                                      }),
                                      _settingsDivider(),
                                      Wrap(
                                        spacing: 12,
                                        runSpacing: 12,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          SizedBox(
                                            width: 150,
                                            child: Text(
                                              '\u0e02\u0e19\u0e32\u0e14 Card \u0e01\u0e34\u0e08\u0e01\u0e23\u0e23\u0e21',
                                              style:
                                                  intranetUiTokens.tableStyle,
                                            ),
                                          ),
                                          SizedBox(
                                            width: 90,
                                            child: TextFormField(
                                              controller: activityCardWidth,
                                              style: const TextStyle(
                                                fontSize: 14,
                                              ),
                                              enabled: canEdit,
                                              keyboardType:
                                                  TextInputType.number,
                                              decoration: input(
                                                '\u0e01\u0e27\u0e49\u0e32\u0e07 (px) *',
                                              ),
                                            ),
                                          ),
                                          SizedBox(
                                            width: 90,
                                            child: TextFormField(
                                              controller: activityCardHeight,
                                              style: const TextStyle(
                                                fontSize: 14,
                                              ),
                                              enabled: canEdit,
                                              keyboardType:
                                                  TextInputType.number,
                                              decoration: input(
                                                '\u0e2a\u0e39\u0e07 (px) *',
                                              ),
                                            ),
                                          ),
                                          SizedBox(
                                            width: 125,
                                            child: DropdownButtonFormField<String>(
                                              value: activityTitlePosition,
                                              isExpanded: true,
                                              decoration: input(
                                                '\u0e0a\u0e37\u0e48\u0e2d\u0e40\u0e19\u0e37\u0e49\u0e2d\u0e2b\u0e32',
                                              ),
                                              items: const [
                                                DropdownMenuItem(
                                                  value: 'TOP',
                                                  child: Text(
                                                    '\u0e14\u0e49\u0e32\u0e19\u0e1a\u0e19',
                                                  ),
                                                ),
                                                DropdownMenuItem(
                                                  value: 'BOTTOM',
                                                  child: Text(
                                                    '\u0e14\u0e49\u0e32\u0e19\u0e25\u0e48\u0e32\u0e07',
                                                  ),
                                                ),
                                                DropdownMenuItem(
                                                  value: 'NONE',
                                                  child: Text(
                                                    '\u0e44\u0e21\u0e48\u0e41\u0e2a\u0e14\u0e07',
                                                  ),
                                                ),
                                              ],
                                              onChanged: canEdit
                                                  ? (value) => setState(
                                                      () =>
                                                          activityTitlePosition =
                                                              value ?? 'TOP',
                                                    )
                                                  : null,
                                            ),
                                          ),
                                        ],
                                      ),
                                      _settingsDivider(),
                                      LayoutBuilder(
                                        builder: (context, constraints) {
                                          final label = Text(
                                            'อวยพรวันเกิด',
                                            style: intranetUiTokens.tableStyle,
                                          );
                                          final formatButton =
                                              OutlinedButton.icon(
                                                onPressed: () =>
                                                    showDialog<void>(
                                                      context: context,
                                                      builder: (_) =>
                                                          _BirthdayLayoutDialog(
                                                            api: api,
                                                            canEdit: canEdit,
                                                          ),
                                                    ),
                                                icon: const Icon(
                                                  Icons.palette_outlined,
                                                ),
                                                label: const Text('รูปแบบ'),
                                              );
                                          final selector =
                                              DropdownButtonFormField<String>(
                                                style:
                                                    intranetUiTokens.tableStyle,
                                                initialValue:
                                                    birthdayDisplayMode,
                                                decoration: input(
                                                  'ช่วงวันแสดงข้อมูลวันเกิด',
                                                ),
                                                isExpanded: true,
                                                items: const [
                                                  DropdownMenuItem(
                                                    value: 'DAYS',
                                                    child: Text('ตามจำนวนวัน'),
                                                  ),
                                                  DropdownMenuItem(
                                                    value: 'MONTH',
                                                    child: Text(
                                                      'ประจำเดือนเกิด',
                                                    ),
                                                  ),
                                                ],
                                                onChanged: canEdit
                                                    ? (value) => setState(
                                                        () =>
                                                            birthdayDisplayMode =
                                                                value ?? 'DAYS',
                                                      )
                                                    : null,
                                              );
                                          if (constraints.maxWidth < 480) {
                                            return Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(child: label),
                                                    const SizedBox(width: 8),
                                                    formatButton,
                                                  ],
                                                ),
                                                const SizedBox(height: 16),
                                                selector,
                                              ],
                                            );
                                          }
                                          return Row(
                                            children: [
                                              SizedBox(
                                                width: 145,
                                                child: label,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(child: selector),
                                              const SizedBox(width: 12),
                                              formatButton,
                                            ],
                                          );
                                        },
                                      ),
                                      ...[
                                        _greetingDisplayMode(false, canEdit),
                                        if (birthdayDisplayMode == 'DAYS') ...[
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              left: 24,
                                              top: 16,
                                              bottom: 12,
                                            ),
                                            child: LayoutBuilder(
                                              builder: (context, constraints) {
                                                final before = _daysInput(
                                                  birthdayBefore,
                                                  'ก่อนถึงวันเกิด (วัน) *',
                                                  canEdit,
                                                );
                                                final after = _daysInput(
                                                  birthdayAfter,
                                                  'สิ้นสุดหลังวันเกิด (วัน) *',
                                                  canEdit,
                                                );
                                                return constraints.maxWidth <
                                                        340
                                                    ? Column(
                                                        children: [
                                                          before,
                                                          const SizedBox(
                                                            height: 16,
                                                          ),
                                                          after,
                                                        ],
                                                      )
                                                    : Row(
                                                        children: [
                                                          Expanded(
                                                            child: before,
                                                          ),
                                                          const SizedBox(
                                                            width: 16,
                                                          ),
                                                          Expanded(
                                                            child: after,
                                                          ),
                                                        ],
                                                      );
                                              },
                                            ),
                                          ),
                                        ],
                                        Wrap(
                                          spacing: 12,
                                          children: [
                                            _settingSubSwitch(
                                              'เปิดกด Like',
                                              birthdayAllowLike,
                                              canEdit,
                                              (value) =>
                                                  birthdayAllowLike = value,
                                            ),
                                            _settingSubSwitch(
                                              'เปิดให้ส่งข้อความ',
                                              birthdayAllowMessage,
                                              canEdit,
                                              (value) =>
                                                  birthdayAllowMessage = value,
                                            ),
                                            _settingSubSwitch(
                                              'เปิดให้ส่งรูปภาพ (ขนาดไม่เกิน 1 MB)',
                                              birthdayAllowImage,
                                              canEdit,
                                              (value) =>
                                                  birthdayAllowImage = value,
                                            ),
                                          ],
                                        ),
                                      ],
                                      _settingsDivider(),
                                      LayoutBuilder(
                                        builder: (context, constraints) {
                                          final label = Text(
                                            'ต้อนรับพนักงานใหม่',
                                            style: intranetUiTokens.tableStyle,
                                          );
                                          final field = _daysInput(
                                            newEmployeeDays,
                                            'แสดงข้อมูลกี่วันนับจากวันที่เริ่มงาน *',
                                            canEdit,
                                          );
                                          final formatButton =
                                              OutlinedButton.icon(
                                                onPressed: () =>
                                                    showDialog<void>(
                                                      context: context,
                                                      builder: (_) =>
                                                          _BirthdayLayoutDialog(
                                                            api: api,
                                                            canEdit: canEdit,
                                                            welcome: true,
                                                          ),
                                                    ),
                                                icon: const Icon(
                                                  Icons.palette_outlined,
                                                ),
                                                label: const Text('รูปแบบ'),
                                              );
                                          if (constraints.maxWidth < 520) {
                                            return Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(child: label),
                                                    const SizedBox(width: 8),
                                                    formatButton,
                                                  ],
                                                ),
                                                const SizedBox(height: 16),
                                                field,
                                              ],
                                            );
                                          }
                                          return Row(
                                            children: [
                                              SizedBox(
                                                width: 165,
                                                child: label,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(child: field),
                                              const SizedBox(width: 12),
                                              formatButton,
                                            ],
                                          );
                                        },
                                      ),
                                      ...[
                                        _greetingDisplayMode(true, canEdit),
                                        Wrap(
                                          spacing: 12,
                                          children: [
                                            _settingSubSwitch(
                                              'เปิดกด Like',
                                              newEmployeeWelcomeAllowLike,
                                              canEdit,
                                              (value) =>
                                                  newEmployeeWelcomeAllowLike =
                                                      value,
                                            ),
                                            _settingSubSwitch(
                                              'เปิดให้ส่งข้อความ',
                                              newEmployeeWelcomeAllowMessage,
                                              canEdit,
                                              (value) =>
                                                  newEmployeeWelcomeAllowMessage =
                                                      value,
                                            ),
                                            _settingSubSwitch(
                                              'เปิดให้ส่งรูปภาพ (ขนาดไม่เกิน 1 MB)',
                                              newEmployeeWelcomeAllowImage,
                                              canEdit,
                                              (value) =>
                                                  newEmployeeWelcomeAllowImage =
                                                      value,
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                otherServicesView(canEdit),
                IntranetPublicEditor(
                  key: publicEditorKey,
                  api: api,
                  canEdit: canEdit,
                  actionState: publicEditorActions,
                ),
                IntranetTemplateSetup(canEdit: canEdit, api: api, onTemplatesChanged: () => publicEditorKey.currentState?.refreshTemplates()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _settingSwitch(
    String label,
    bool value,
    bool canEdit,
    ValueChanged<bool> onChanged,
  ) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label, style: intranetUiTokens.tableStyle),
    value: value,
    onChanged: canEdit ? (next) => setState(() => onChanged(next)) : null,
  );

  Widget _settingsCardCaption(String label, bool canEdit) => Row(
    children: [
      Expanded(child: Text(label, style: intranetUiTokens.sectionStyle)),
      if (canEdit)
        FilledButton.icon(
          onPressed: _saveSettings,
          icon: const Icon(Icons.save_outlined),
          label: const Text('บันทึก'),
        ),
    ],
  );

  Widget _settingsDivider({double height = 20}) => Divider(
    height: height,
    thickness: .6,
    color: intranetUiTokens.borderColor,
  );

  Widget _settingsSectionTitle(String title) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      title,
      textAlign: TextAlign.left,
      style: intranetUiTokens.sectionStyle,
    ),
  );

  Widget _daysInput(
    TextEditingController controller,
    String label,
    bool canEdit,
  ) => TextFormField(
    controller: controller,
    style: intranetUiTokens.tableStyle,
    enabled: canEdit,
    keyboardType: TextInputType.number,
    decoration: input(label),
  );

  Widget _settingSubSwitch(
    String label,
    bool value,
    bool canEdit,
    ValueChanged<bool> onChanged,
  ) => InkWell(
    onTap: canEdit ? () => setState(() => onChanged(!value)) : null,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Checkbox(
          value: value,
          onChanged: canEdit
              ? (next) => setState(() => onChanged(next == true))
              : null,
        ),
        Text(label, style: intranetUiTokens.tableStyle),
      ],
    ),
  );

  Widget otherServicesView(bool canEdit) => SingleChildScrollView(
    child: LaooSurfaceCard(
      tokens: intranetUiTokens,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _settingsCardCaption('บริการอื่น', canEdit),
          _settingsDivider(height: 36),
          if (otherServices.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: Text('ยังไม่มีรายการบริการอื่น')),
            )
          else
            ...otherServices.asMap().entries.map(
              (entry) => _otherServiceRow(entry.value, entry.key, canEdit),
            ),
          if (canEdit) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => setState(() {
                  otherServices.add({
                    'draftKey': nextServiceDraftKey++,
                    'isEnabled': true,
                    'serviceName': '',
                    'serviceLink': '',
                  });
                }),
                icon: const Icon(Icons.add),
                label: const Text('เพิ่มบรรทัด'),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _otherServiceRow(Map<String, dynamic> row, int index, bool canEdit) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 700;
                final active = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: row['isEnabled'] == true,
                      onChanged: canEdit
                          ? (value) => setState(() => row['isEnabled'] = value)
                          : null,
                    ),
                    Text('ใช้งาน', style: intranetUiTokens.tableStyle),
                  ],
                );
                final name = TextFormField(
                  style: intranetUiTokens.tableStyle,
                  key: ValueKey('service-name-${row['draftKey']}'),
                  initialValue: row['serviceName']?.toString() ?? '',
                  enabled: canEdit,
                  decoration: input('ชื่อบริการ'),
                  onChanged: (value) => row['serviceName'] = value,
                );
                final link = TextFormField(
                  style: intranetUiTokens.tableStyle,
                  key: ValueKey('service-link-${row['draftKey']}'),
                  initialValue: row['serviceLink']?.toString() ?? '',
                  enabled: canEdit,
                  keyboardType: TextInputType.url,
                  decoration: input('Link'),
                  onChanged: (value) => row['serviceLink'] = value,
                );
                final remove = IconButton(
                  tooltip: 'ลบบรรทัด ${index + 1}',
                  onPressed: canEdit
                      ? () => setState(() => otherServices.remove(row))
                      : null,
                  icon: const Icon(Icons.delete_outline),
                  color: Theme.of(context).colorScheme.error,
                );
                return narrow
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(child: active),
                              remove,
                            ],
                          ),
                          name,
                          const SizedBox(height: 16),
                          link,
                        ],
                      )
                    : Row(
                        children: [
                          SizedBox(width: 150, child: active),
                          const SizedBox(width: 8),
                          Expanded(child: name),
                          const SizedBox(width: 8),
                          Expanded(child: link),
                          remove,
                        ],
                      );
              },
            ),
            if (index < otherServices.length - 1) _settingsDivider(),
          ],
        ),
      );

  Widget _greetingDisplayMode(bool welcome, bool canEdit) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 12),
    child: DropdownButtonFormField<String>(
      initialValue: welcome ? welcomeCardDisplayMode : birthdayCardDisplayMode,
      style: intranetUiTokens.tableStyle,
      decoration: input('วิธีการแสดงข้อมูล'),
      items: const [
        DropdownMenuItem(value: 'AUTO', child: Text('อัตโนมัติ')),
        DropdownMenuItem(value: 'MANUAL', child: Text('ใส่รูปเอง')),
      ],
      onChanged: canEdit
          ? (value) => setState(() {
              if (welcome) {
                welcomeCardDisplayMode = value ?? 'AUTO';
              } else {
                birthdayCardDisplayMode = value ?? 'AUTO';
              }
            })
          : null,
    ),
  );

  Future<void> _saveSettings() async {
    final typeSettings = <String, Map<String, dynamic>>{};
    for (final code in _IntranetPageState.contentTypes) {
      final publishDays = int.tryParse(contentPublishDays[code]!.text);
      final recentLimit = int.tryParse(contentRecentLimits[code]!.text);
      if (publishDays == null ||
          publishDays < 1 ||
          publishDays > 3650 ||
          recentLimit == null ||
          recentLimit < 1 ||
          recentLimit > 1000) {
        showIntranetMessage(
          context,
          message:
              'จำนวนวันเผยแพร่ต้องอยู่ระหว่าง 1–3650 และจำนวนรายการล่าสุดต้องอยู่ระหว่าง 1–1000',
          error: true,
        );
        return;
      }
      typeSettings[code] = {'days': publishDays, 'limit': recentLimit};
    }
    final sliderSeconds = int.tryParse(newsSliderSeconds.text.trim());
    if (sliderSeconds == null || sliderSeconds < 1 || sliderSeconds > 300) {
      showIntranetMessage(
        context,
        message: 'ระยะเวลาเลื่อนข่าวต้องอยู่ระหว่าง 1–300 วินาที',
        error: true,
      );
      return;
    }
    typeSettings['NEWS']!['sliderSeconds'] = sliderSeconds;
    final videoSeconds = int.tryParse(videoSliderSeconds.text.trim());
    if (videoSeconds == null || videoSeconds < 1 || videoSeconds > 300) {
      showIntranetMessage(context, message: 'ช่วงเวลาเลื่อนคลิปต้องอยู่ระหว่าง 1 ถึง 300 วินาที', error: true);
      return;
    }
    typeSettings['VIDEO']!['sliderSeconds'] = videoSeconds;
    typeSettings['VIDEO']!['displayMode'] = videoDisplayMode;
    final cardWidth = int.tryParse(activityCardWidth.text.trim());
    final cardHeight = int.tryParse(activityCardHeight.text.trim());
    if (cardWidth == null ||
        cardWidth < 160 ||
        cardWidth > 1000 ||
        cardHeight == null ||
        cardHeight < 160 ||
        cardHeight > 1000) {
      showIntranetMessage(
        context,
        message:
            '\u0e02\u0e19\u0e32\u0e14 Card \u0e01\u0e34\u0e08\u0e01\u0e23\u0e23\u0e21\u0e15\u0e49\u0e2d\u0e07\u0e2d\u0e22\u0e39\u0e48\u0e23\u0e30\u0e2b\u0e27\u0e48\u0e32\u0e07 160?1000 px',
        error: true,
      );
      return;
    }
    typeSettings['ACTIVITY']!['cardWidth'] = cardWidth;
    typeSettings['ACTIVITY']!['cardHeight'] = cardHeight;
    typeSettings['ACTIVITY']!['titlePosition'] = activityTitlePosition;

    final videoLimit = int.tryParse(videoMax.text);
    if (videoLimit == null || videoLimit < 1 || videoLimit > 1000) {
      showIntranetMessage(
        context,
        message: 'ขนาดคลิปต้องอยู่ระหว่าง 1 ถึง 1000 MB',
        error: true,
      );
      return;
    }
    final newsMax = int.tryParse(newsImageMax.text);
    final activityMax = int.tryParse(activityImageMax.text);
    if (newsMax == null ||
        activityMax == null ||
        newsMax < 1 ||
        activityMax < 1 ||
        newsMax > 10 ||
        activityMax > 10) {
      showIntranetMessage(
        context,
        message: 'ขนาดรูปข่าวและกิจกรรมต้องอยู่ระหว่าง 1 ถึง 10 MB',
        error: true,
      );
      return;
    }
    final before = int.tryParse(birthdayBefore.text.trim());
    final after = int.tryParse(birthdayAfter.text.trim());
    if (birthdayDisplayMode == 'DAYS' &&
        (before == null ||
            before < 0 ||
            before > 365 ||
            after == null ||
            after < 0 ||
            after > 365)) {
      showIntranetMessage(
        context,
        message: 'จำนวนวันก่อนและหลังวันเกิดต้องอยู่ระหว่าง 0 ถึง 365 วัน',
        error: true,
      );
      return;
    }
    if (otherServices.any(
      (row) =>
          row['serviceName'].toString().trim().isEmpty ||
          row['serviceLink'].toString().trim().isEmpty,
    )) {
      showIntranetMessage(
        context,
        message: 'กรอกชื่อบริการและ Link ให้ครบ หรือกดลบบรรทัดที่ไม่ใช้',
        error: true,
      );
      return;
    }
    await run(
      () => api.put(
        '/api/company/intranet/settings',
        body: {
          'isEnabled': true,
          'showCentralMenus': showCentralMenus,
          ...contentApproval,
          ...contentDefaultApprovers,
          'defaultPublishDays': int.tryParse(days.text) ?? 0,
          'contentTypeSettingsJson': jsonEncode(typeSettings),
          'newsImageMaxMb': newsMax,
          'activityImageMaxMb': activityMax,
          'videoMaxMb': videoLimit,
          'birthdayDisplayDaysAfterBirthday':
              int.tryParse(birthdayDays.text) ?? 0,
          'birthdayDisplayMode': birthdayDisplayMode,
          'birthdayCardDisplayMode': birthdayCardDisplayMode,
          'welcomeCardDisplayMode': welcomeCardDisplayMode,
          'birthdayDaysBefore': before,
          'birthdayDaysAfter': after,
          'newEmployeeWelcomeDaysAfterStart':
              int.tryParse(newEmployeeDays.text) ?? 0,
          'birthdayEnabled': true,
          'birthdayAllowLike': birthdayAllowLike,
          'birthdayAllowMessage': birthdayAllowMessage,
          'birthdayAllowImage': birthdayAllowImage,
          'newEmployeeWelcomeEnabled': true,
          'newEmployeeWelcomeAllowLike': newEmployeeWelcomeAllowLike,
          'newEmployeeWelcomeAllowMessage': newEmployeeWelcomeAllowMessage,
          'newEmployeeWelcomeAllowImage': newEmployeeWelcomeAllowImage,
          'annualHolidayEnabled': true,
          'otherServicesEnabled': true,
          'newsEnabled': true,
          'newsDisplayMode': newsDisplayMode,
          'videoEnabled': true,
          'activityPhotosEnabled': true,
          'otherServices': otherServices
              .map(
                (row) => {
                  'isEnabled': row['isEnabled'] == true,
                  'serviceName': row['serviceName'].toString().trim(),
                  'serviceLink': row['serviceLink'].toString().trim(),
                },
              )
              .toList(),
        },
      ),
      'บันทึกการตั้งค่าแล้ว',
    );
  }

  Widget contentsView(
    Map<String, dynamic> data,
    Map<String, dynamic> actions,
    Map<String, dynamic> options,
  ) {
    final rows = _IntranetPageState.rowsOf(data['items']);
    final total = _IntranetPageState.intOf(data['total']);
    final pageCount = total == 0
        ? 1
        : (total / _IntranetPageState.pageSize).ceil();
    return LayoutBuilder(
      builder: (context, viewport) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          caption(
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (MediaQuery.sizeOf(context).width > 600)
                  LaooListCardToggle(
                    tokens: intranetUiTokens,
                    cards: cards,
                    onChanged: (value) => setState(() => cards = value),
                  ),
                if (MediaQuery.sizeOf(context).width > 600 &&
                    actions['create'] == true)
                  const SizedBox(width: 8),
                if (actions['create'] == true)
                  FilledButton.icon(
                    onPressed: () =>
                        openContent(null, options, actions: actions),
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
              builder: (context, searchKey, height) => Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 300,
                    child: TextField(
                      key: searchKey,
                      controller: search,
                      onSubmitted: (_) {
                        page = 1;
                        reload();
                      },
                      decoration: input('ค้นหาชื่อเนื้อหา', icon: Icons.search),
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
                        status = '';
                        displayedFilter = '';
                        contentTypeFilter = '';
                        page = 1;
                        reload();
                      },
                      icon: const Icon(Icons.filter_alt_off_outlined),
                      label: const Text('ล้าง Filter'),
                    ),
                  ),
                  SizedBox(
                    width: 190,
                    child: DropdownButtonFormField<String>(
                      value: contentTypeFilter,
                      isExpanded: true,
                      decoration: input('ประเภท'),
                      items: const [
                        DropdownMenuItem(value: '', child: Text('ทั้งหมด')),
                        DropdownMenuItem(
                          value: 'ANNOUNCEMENT',
                          child: Text('ประกาศ'),
                        ),
                        DropdownMenuItem(
                          value: 'DOCUMENT',
                          child: Text('เอกสาร'),
                        ),
                        DropdownMenuItem(value: 'NEWS', child: Text('ข่าว')),
                        DropdownMenuItem(
                          value: 'ACTIVITY',
                          child: Text('กิจกรรม'),
                        ),
                        DropdownMenuItem(value: 'VIDEO', child: Text('Video')),
                      ],
                      onChanged: (value) {
                        contentTypeFilter = value ?? '';
                        page = 1;
                        reload();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<String>(
                      value: status,
                      isExpanded: true,
                      decoration: input('สถานะ'),
                      items: const [
                        DropdownMenuItem(value: '', child: Text('ทั้งหมด')),
                        DropdownMenuItem(
                          value: 'DRAFT',
                          child: Text('ฉบับร่าง'),
                        ),
                        DropdownMenuItem(
                          value: 'PENDING_APPROVAL',
                          child: Text('รออนุมัติ'),
                        ),
                        DropdownMenuItem(
                          value: 'PUBLISHED',
                          child: Text('เผยแพร่'),
                        ),
                        DropdownMenuItem(
                          value: 'RETURNED',
                          child: Text('ส่งกลับแก้ไข'),
                        ),
                      ],
                      onChanged: (value) {
                        status = value ?? '';
                        page = 1;
                        reload();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<String>(
                      value: displayedFilter,
                      decoration: input('แสดง'),
                      isExpanded: true,
                      items: const [
                        DropdownMenuItem(value: '', child: Text('ทั้งหมด')),
                        DropdownMenuItem(value: 'true', child: Text('เปิด')),
                        DropdownMenuItem(value: 'false', child: Text('ปิด')),
                      ],
                      onChanged: (value) {
                        displayedFilter = value ?? '';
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
              child: LayoutBuilder(
                builder: (context, constraints) => rows.isEmpty
                    ? const Center(child: Text('ไม่พบข้อมูล'))
                    : cards || MediaQuery.sizeOf(context).width <= 600
                    ? contentCards(rows, actions, options)
                    : Padding(
                        padding: const EdgeInsets.all(10),
                        child: contentTable(rows, actions, options),
                      ),
              ),
            ),
          ),
          SizedBox(height: intranetUiTokens.sectionSpacing),
          LaooPaginationCard(
            tokens: intranetUiTokens,
            borderless: true,
            page: page,
            pageCount: pageCount,
            pageSize: _IntranetPageState.pageSize,
            total: total,
            onPrevious: page > 1
                ? () {
                    page--;
                    reload();
                  }
                : null,
            onNext: page < pageCount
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

  static const _contentFields = <String, String>{
    'isDisplayed': 'แสดง',
    'status': 'สถานะ',
    'title': 'ชื่อเนื้อหา',
    'type': 'ประเภท',
    'body': 'รายละเอียด',
    'approver': 'ผู้อนุมัติ',
    'publishAt': 'วันที่เผยแพร่',
    'updatedByName': 'ชื่อผู้ทำรายการล่าสุด',
    'updatedAt': 'วันที่ทำรายการล่าสุด',
  };

  List<String> get _visibleContentFields {
    final seen = <String>{};
    final order = [...contentFieldOrder];
    if (!order.contains('approver') && order.contains('body')) {
      order.insert(order.indexOf('body') + 1, 'approver');
    }
    return [...order, ..._contentFields.keys]
        .where((key) => _contentFields.containsKey(key) && seen.add(key))
        .where((key) => key == 'title' || !hiddenContentFields.contains(key))
        .toList();
  }

  Widget _contentFieldValue(String key, Map<String, dynamic> row) {
    switch (key) {
      case 'title':
        return Text(
          _IntranetPageState.textOf(row, 'title'),
          overflow: TextOverflow.ellipsis,
        );
      case 'type':
        return Text(
          _IntranetPageState.typeLabel(_IntranetPageState.textOf(row, 'type')),
        );
      case 'status':
        return _contentStatus(row);
      case 'body':
        return Text(
          _IntranetPageState.textOf(row, 'body'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        );
      case 'approver':
        return Text(_IntranetPageState.textOf(row, 'approver'));
      case 'isDisplayed':
        final visible = row['isDisplayed'] == true;
        return Icon(
          visible ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          color: visible
              ? intranetUiTokens.primaryColor
              : Theme.of(context).colorScheme.onSurfaceVariant,
          semanticLabel: visible ? 'แสดง' : 'ไม่แสดง',
        );
      case 'publishAt':
        return Text(_contentUpdatedAt(row['publishAt']).split(' ').first);
      case 'updatedByName':
        return Text(_IntranetPageState.textOf(row, 'updatedByName'));
      case 'updatedAt':
        return Text(_contentUpdatedAt(row['updatedAt']));
      default:
        return const SizedBox.shrink();
    }
  }

  String _contentUpdatedAt(dynamic value) {
    if (value == null) return '-';
    final raw = value.toString();
    final date = DateTime.tryParse(
      raw.endsWith('Z') ? raw : '${raw}Z',
    )?.toLocal();
    if (date == null) return '-';
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(date.day)}/${two(date.month)}/${date.year} ${two(date.hour)}:${two(date.minute)}';
  }

  Widget contentTable(
    List<Map<String, dynamic>> rows,
    Map<String, dynamic> actions,
    Map<String, dynamic> options,
  ) {
    final fields = _visibleContentFields;
    return LaooWorkspaceDataTable(
      tokens: intranetUiTokens,
      columns: [
        LaooWorkspaceTableColumns.id,
        if (!contentActionOnRight) const DataColumn(label: Text('จัดการ')),
        for (final field in fields)
          DataColumn(label: Text(_contentFields[field]!)),
        if (contentActionOnRight) const DataColumn(label: Text('จัดการ')),
      ],
      rows: rows.asMap().entries.map((entry) {
        final row = entry.value;
        return DataRow(
          cells: [
            DataCell(
              Text(
                (((page - 1) * _IntranetPageState.pageSize) + entry.key + 1)
                    .toString(),
              ),
            ),
            if (!contentActionOnRight)
              DataCell(
                SizedBox(
                  width: 160,
                  child: contentActions(row, actions, options),
                ),
              ),
            for (final field in fields)
              DataCell(_contentFieldValue(field, row)),
            if (contentActionOnRight)
              DataCell(
                SizedBox(
                  width: 160,
                  child: contentActions(row, actions, options),
                ),
              ),
          ],
        );
      }).toList(),
    );
  }

  Widget contentCards(
    List<Map<String, dynamic>> rows,
    Map<String, dynamic> actions,
    Map<String, dynamic> options,
  ) => ListView.separated(
    padding: intranetUiTokens.cardPadding,
    itemCount: rows.length,
    separatorBuilder: (_, _) => const SizedBox(height: 8),
    itemBuilder: (_, index) {
      final row = rows[index];
      final visible = _visibleContentFields.toSet();
      return Card(
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide.none,
        ),
        child: Padding(
          padding: intranetUiTokens.cardPadding,
          child: LayoutBuilder(
            builder: (context, constraints) {
              Widget cardField(String field) => ConstrainedBox(
                constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${_contentFields[field]}: '),
                    Flexible(child: _contentFieldValue(field, row)),
                  ],
                ),
              );
              Widget line(List<String> fields) => Wrap(
                spacing: 24,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final field in fields)
                    if (visible.contains(field)) cardField(field),
                ],
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (visible.contains('isDisplayed'))
                        cardField('isDisplayed'),
                      contentActions(row, actions, options),
                      if (visible.contains('status')) cardField('status'),
                    ],
                  ),
                  const SizedBox(height: 6),
                  line(['type', 'title']),
                  if (visible.contains('body')) ...[
                    const SizedBox(height: 6),
                    line(['body']),
                  ],
                  const SizedBox(height: 6),
                  line(['publishAt', 'updatedByName', 'updatedAt']),
                  if (visible.contains('approver')) ...[
                    const SizedBox(height: 6),
                    line(['approver']),
                  ],
                ],
              );
            },
          ),
        ),
      );
    },
  );

  Widget _contentStatus(Map<String, dynamic> row) {
    final value = _IntranetPageState.textOf(row, 'status');
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (value) {
      'DRAFT' => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
      'PENDING_APPROVAL' => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      'RETURNED' ||
      'CANCELLED' => (scheme.errorContainer, scheme.onErrorContainer),
      'PUBLISHED' => (scheme.primaryContainer, scheme.onPrimaryContainer),
      _ => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        _IntranetPageState.statusLabel(value),
        style: TextStyle(color: foreground, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget contentActions(
    Map<String, dynamic> row,
    Map<String, dynamic> actions,
    Map<String, dynamic> options,
  ) {
    final editable = const {
      'DRAFT',
      'RETURNED',
    }.contains(_IntranetPageState.textOf(row, 'status'));
    final pending =
        _IntranetPageState.textOf(row, 'status') == 'PENDING_APPROVAL';
    final assigned =
        options['canApproveAssigned'] == true &&
        row['approverId'] != null &&
        _IntranetPageState.intOf(row['approverId']) ==
            _IntranetPageState.intOf(options['currentEmployeeId']);
    final cancelApproval =
        assigned &&
        _IntranetPageState.textOf(row, 'status') == 'PUBLISHED' &&
        row['lastApprovalAction'] == 'APPROVE' &&
        row['lastApprovalBy'] != null &&
        _IntranetPageState.intOf(row['lastApprovalBy']) ==
            _IntranetPageState.intOf(options['currentUserId']);
    return Wrap(
      spacing: 2,
      children: [
        if (actions['edit'] == true)
          IconButton(
            tooltip: 'แก้ไข',
            onPressed: () => openContent(row, options, actions: actions),
            icon: const Icon(Icons.edit_outlined),
            color: intranetUiTokens.primaryColor,
          ),
        if (actions['submit'] == true && editable && !assigned)
          IconButton(
            tooltip: 'ส่งอนุมัติ',
            onPressed: () => confirmContentSubmission(row, false),
            icon: const Icon(Icons.send_outlined),
            color: intranetUiTokens.primaryColor,
          ),
        if (actions['submit'] == true && pending && !assigned)
          IconButton(
            tooltip: 'ยกเลิกส่งขออนุมัติ',
            onPressed: () => confirmContentSubmission(row, true),
            icon: const Icon(Icons.undo),
            color: intranetUiTokens.primaryColor,
          ),
        if (assigned && (pending || editable))
          IconButton(
            tooltip: 'รอกดอนุมัติ',
            onPressed: () => confirmAssignedApproval(row),
            icon: const Icon(Icons.task_alt),
            color: intranetUiTokens.primaryColor,
          ),
        if (cancelApproval)
          IconButton(
            tooltip: 'ยกเลิกอนุมัติ',
            onPressed: () => confirmAssignedApproval(row, cancel: true),
            icon: const Icon(Icons.undo),
            color: intranetUiTokens.primaryColor,
          ),
        if (actions['delete'] == true && (editable || pending))
          IconButton(
            tooltip: 'ลบ',
            onPressed: () => deleteContent(row),
            icon: const Icon(Icons.delete_outline),
            color: Colors.red,
          ),
      ],
    );
  }

  Future<void> confirmAssignedApproval(
    Map<String, dynamic> row, {
    bool cancel = false,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => LaooActionDialog(
        tokens: intranetUiTokens,
        icon: cancel ? Icons.undo : Icons.task_alt,
        title: cancel ? 'ยืนยันยกเลิกอนุมัติ' : 'ยืนยันอนุมัติ',
        content: Text(
          'ต้องการ${cancel ? 'ยกเลิกอนุมัติ' : 'อนุมัติ'}หรือไม่?\nชื่อเนื้อหา: ${_IntranetPageState.textOf(row, 'title')}',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(cancel ? 'ยืนยัน' : 'อนุมัติ'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await run(
        () => api.post(
          '/api/company/intranet/contents/${_IntranetPageState.idOf(row)}/${cancel ? 'cancel-assigned-approval' : 'approve-assigned'}',
        ),
        cancel ? 'ยกเลิกอนุมัติแล้ว' : 'อนุมัติและเผยแพร่แล้ว',
      );
    }
  }

  Future<void> confirmContentSubmission(
    Map<String, dynamic> row,
    bool cancel,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => LaooActionDialog(
        tokens: intranetUiTokens,
        icon: cancel ? Icons.undo : Icons.send_outlined,
        title: cancel ? 'ยืนยันยกเลิกส่งขออนุมัติ' : 'ยืนยันส่งขออนุมัติ',
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('ชื่อเนื้อหา: ${_IntranetPageState.textOf(row, 'title')}'),
            const SizedBox(height: 12),
            Text(
              cancel
                  ? 'ต้องการยกเลิกการส่งและกลับเป็นฉบับร่างหรือไม่?'
                  : 'ต้องการส่งเนื้อหานี้เพื่อขออนุมัติหรือไม่?',
            ),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ยืนยัน'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      final id = _IntranetPageState.idOf(row);
      await run(
        () => api.post(
          '/api/company/intranet/contents/$id/${cancel ? 'cancel-submission' : 'submit'}',
        ),
        cancel ? 'ยกเลิกส่งอนุมัติแล้ว' : 'ส่งขออนุมัติแล้ว',
      );
    }
  }

  Future<void> openContent(
    Map<String, dynamic>? row,
    Map<String, dynamic> options, {
    Map<String, dynamic> actions = const <String, dynamic>{},
  }) async {
    Map<String, dynamic>? detail;
    if (row != null) {
      detail = _IntranetPageState.mapOf(
        await api.get(
          '/api/company/intranet/contents/' +
              _IntranetPageState.idOf(row).toString(),
        ),
      );
    }
    if (!mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ContentDialog(
        api: api,
        detail: detail,
        options: options,
        canSubmit: actions['submit'] == true,
      ),
    );
    if (saved == true && mounted) {
      showIntranetMessage(
        context,
        message: row == null ? 'เพิ่มเนื้อหาแล้ว' : 'แก้ไขเนื้อหาแล้ว',
      );
      reload();
    }
  }

  Future<void> deleteContent(Map<String, dynamic> row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => LaooActionDialog(
        tokens: intranetUiTokens,
        width: 480,
        icon: Icons.delete_outline,
        title: 'ลบเนื้อหา',
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _IntranetPageState.textOf(row, 'title'),
              style: intranetUiTokens.sectionStyle.copyWith(color: Colors.red),
            ),
            const SizedBox(height: 8),
            const Text('ต้องการลบรายการนี้หรือไม่'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.delete_outline),
            label: const Text('ลบ'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await run(
        () => api.delete(
          '/api/company/intranet/contents/' +
              _IntranetPageState.idOf(row).toString(),
        ),
        'ลบเนื้อหาแล้ว',
      );
    }
  }

  Widget approvalsView(
    List<Map<String, dynamic>> rows,
    Map<String, dynamic> actions,
  ) {
    final filtered = rows
        .where(
          (row) =>
              (type.isEmpty || row['type'] == type) &&
              ('${row['title']} ${row['body']}'.toLowerCase().contains(
                approvalSearch.toLowerCase(),
              )),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        caption(),
        SizedBox(height: intranetUiTokens.sectionSpacing),
        LaooFilterCard(
          tokens: intranetUiTokens,
          child: FilterHeightSync(
            builder: (context, searchKey, height) => Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: (MediaQuery.sizeOf(context).width - 64)
                      .clamp(0, 300)
                      .toDouble(),
                  child: TextField(
                    key: searchKey,
                    controller: search,
                    decoration: input(
                      'ค้นหาชื่อเนื้อหาหรือรายละเอียด',
                    ).copyWith(prefixIcon: const Icon(Icons.search)),
                    onSubmitted: (_) =>
                        setState(() => approvalSearch = search.text.trim()),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () =>
                      setState(() => approvalSearch = search.text.trim()),
                  style: filterActionHeightStyle(height),
                  icon: const Icon(Icons.search),
                  label: const Text('ค้นหา'),
                ),
                OutlinedButton.icon(
                  onPressed: () => setState(() {
                    search.clear();
                    approvalSearch = '';
                    type = '';
                    approvalStatus = 'PENDING_APPROVAL';
                    future = _load();
                  }),
                  style: filterActionHeightStyle(height),
                  icon: const Icon(Icons.filter_alt_off_outlined),
                  label: const Text('ล้าง Filter'),
                ),
                SizedBox(
                  width: 190,
                  child: DropdownButtonFormField<String>(
                    value: type,
                    style: Theme.of(context).textTheme.titleMedium,
                    decoration: input('ประเภท'),
                    items: const [
                      DropdownMenuItem(value: '', child: Text('ทั้งหมด')),
                      DropdownMenuItem(
                        value: 'ANNOUNCEMENT',
                        child: Text('ประกาศ'),
                      ),
                      DropdownMenuItem(
                        value: 'DOCUMENT',
                        child: Text('เอกสาร'),
                      ),
                      DropdownMenuItem(value: 'NEWS', child: Text('ข่าว')),
                      DropdownMenuItem(
                        value: 'ACTIVITY',
                        child: Text('กิจกรรม'),
                      ),
                      DropdownMenuItem(value: 'VIDEO', child: Text('Video')),
                    ],
                    onChanged: (value) => setState(() => type = value ?? ''),
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: DropdownButtonFormField<String>(
                    value: approvalStatus,
                    style: Theme.of(context).textTheme.titleMedium,
                    decoration: input('สถานะ'),
                    items: const [
                      DropdownMenuItem(value: '', child: Text('ทั้งหมด')),
                      DropdownMenuItem(
                        value: 'PENDING_APPROVAL',
                        child: Text('รออนุมัติ'),
                      ),
                      DropdownMenuItem(
                        value: 'RETURNED',
                        child: Text('ส่งกลับ'),
                      ),
                      DropdownMenuItem(
                        value: 'PUBLISHED',
                        child: Text('เผยแพร่'),
                      ),
                    ],
                    onChanged: (value) => setState(() {
                      approvalStatus = value ?? '';
                      future = _load();
                    }),
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: intranetUiTokens.sectionSpacing),
        Expanded(
          child: LaooSurfaceCard(
            tokens: intranetUiTokens,
            child: filtered.isEmpty
                ? const Center(child: Text('ไม่พบรายการตามตัวกรอง'))
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) =>
                        Divider(color: intranetUiTokens.borderColor),
                    itemBuilder: (_, index) {
                      final row = filtered[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 24,
                              runSpacing: 6,
                              children: [
                                _contentStatus(row),
                                Text(
                                  'ประเภท: ${_IntranetPageState.typeLabel(_IntranetPageState.textOf(row, 'type'))}',
                                ),
                                Text(
                                  'เนื้อหา: ${_IntranetPageState.textOf(row, 'title')}',
                                  style: intranetUiTokens.sectionStyle,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'รายละเอียด: ${_IntranetPageState.textOf(row, 'body')}',
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 24,
                              runSpacing: 6,
                              children: [
                                Text(
                                  'วันที่เผยแพร่: ${_contentUpdatedAt(row['publishAt'])}',
                                ),
                                Text(
                                  'ผู้ทำรายการล่าสุด: ${_IntranetPageState.textOf(row, 'updatedByName')}',
                                ),
                                Text(
                                  'วันที่ทำรายการล่าสุด: ${_contentUpdatedAt(row['updatedAt'])}',
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () => previewApproval(row),
                                  icon: const Icon(Icons.visibility_outlined),
                                  label: const Text('ดูตัวอย่าง'),
                                ),
                                if (row['status'] == 'PENDING_APPROVAL' &&
                                    actions['return'] == true)
                                  OutlinedButton(
                                    onPressed: () => decision(row, false),
                                    child: const Text('ส่งกลับ'),
                                  ),
                                if (row['status'] == 'PENDING_APPROVAL' &&
                                    actions['approve'] == true)
                                  FilledButton.icon(
                                    onPressed: () => decision(row, true),
                                    icon: const Icon(Icons.check),
                                    label: const Text('อนุมัติ'),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Future<void> previewApproval(Map<String, dynamic> row) async {
    final videoFuture = row['type'] == 'VIDEO'
        ? api.post(
            '/api/company/intranet/approvals/${_IntranetPageState.idOf(row)}/video-playback',
          )
        : null;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => LaooActionDialog(
        tokens: intranetUiTokens,
        icon: Icons.visibility_outlined,
        title: 'ตัวอย่างเนื้อหา',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _IntranetPageState.textOf(row, 'title'),
              style: intranetUiTokens.sectionStyle,
            ),
            const SizedBox(height: 8),
            Text(
              'ประเภท: ${_IntranetPageState.typeLabel(_IntranetPageState.textOf(row, 'type'))}',
            ),
            if (row['imageData'] != null) ...[
              const SizedBox(height: 12),
              Image.memory(
                base64Decode(row['imageData'].toString()),
                height: 180,
                fit: BoxFit.contain,
              ),
            ],
            if (videoFuture != null) ...[
              const SizedBox(height: 12),
              FutureBuilder<dynamic>(
                future: videoFuture,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Text(
                      'ไม่สามารถเปิดคลิปได้ กรุณาตรวจสอบไฟล์และสิทธิ์',
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final data = _IntranetPageState.mapOf(snapshot.data);
                  final url = data['url'];
                  if (url is! String || url.isEmpty) {
                    return const Text('ไม่พบคลิป');
                  }
                  return AspectRatio(
                    aspectRatio: 16 / 9,
                    child: IntranetInlineVideo(url: url),
                  );
                },
              ),
            ],
            const SizedBox(height: 12),
            Text(_IntranetPageState.textOf(row, 'body')),
            if (_IntranetPageState.textOf(row, 'sourceUrl', '').isNotEmpty) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () => openPreviewLink(
                  _IntranetPageState.textOf(row, 'sourceUrl', ''),
                ),
                icon: const Icon(Icons.open_in_new),
                label: Text(_IntranetPageState.textOf(row, 'sourceUrl')),
              ),
            ],
            if (row['type'] == 'ACTIVITY') ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => showApprovalActivityAlbum(row),
                icon: const Icon(Icons.photo_library_outlined),
                label: Text(
                  'แสดงรูปกิจกรรม (${_IntranetPageState.intOf(row['albumCount'])} รูป)',
                ),
              ),
            ],
          ],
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

  Future<void> showApprovalActivityAlbum(Map<String, dynamic> row) async {
    final id = _IntranetPageState.idOf(row);
    final future = api.get('/api/company/intranet/approvals/$id/album');
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => LaooActionDialog(
        tokens: intranetUiTokens,
        width: 720,
        maxWidth: 720,
        icon: Icons.photo_library_outlined,
        title: 'รูปกิจกรรม',
        content: SizedBox(
          width: 700,
          height: 420,
          child: FutureBuilder<dynamic>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(child: Text('โหลดรูปกิจกรรมไม่สำเร็จ'));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final items = _IntranetPageState.rowsOf(
                _IntranetPageState.mapOf(snapshot.data)['items'],
              );
              if (items.isEmpty) {
                return const Center(child: Text('ไม่มีรูปกิจกรรม'));
              }
              return GridView.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 180,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                ),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final imageId = _IntranetPageState.idOf(items[index]);
                  return FutureBuilder<dynamic>(
                    future: api.get(
                      '/api/company/intranet/approvals/$id/album/$imageId',
                    ),
                    builder: (context, image) {
                      if (image.hasError) {
                        return const Card(
                          child: Center(child: Text('โหลดรูปไม่ได้')),
                        );
                      }
                      if (!image.hasData) {
                        return const Card(
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      final encoded = _IntranetPageState.mapOf(
                        image.data,
                      )['imageData'];
                      Uint8List bytes;
                      try {
                        bytes = base64Decode(encoded.toString());
                      } catch (_) {
                        return const Card(
                          child: Center(child: Text('รูปไม่ถูกต้อง')),
                        );
                      }
                      return Card(
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => showDialog<void>(
                            context: context,
                            builder: (zoomContext) => Dialog(
                              child: SizedBox(
                                width: 800,
                                height: 600,
                                child: Stack(
                                  children: [
                                    Positioned.fill(
                                      child: InteractiveViewer(
                                        minScale: 0.5,
                                        maxScale: 5,
                                        child: Center(
                                          child: Image.memory(
                                            bytes,
                                            fit: BoxFit.contain,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      right: 0,
                                      top: 0,
                                      child: IconButton(
                                        tooltip: 'ปิด',
                                        onPressed: () =>
                                            Navigator.pop(zoomContext),
                                        icon: const Icon(Icons.close),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.memory(bytes, fit: BoxFit.cover),
                              const Positioned(
                                right: 8,
                                bottom: 8,
                                child: Icon(Icons.zoom_in),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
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
    );
  }

  Future<void> openPreviewLink(String value) async {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      if (mounted) {
        showIntranetMessage(context, message: 'ลิงก์ไม่ถูกต้อง', error: true);
      }
      return;
    }
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Show the same user-facing message for launch failures on any platform.
    }
    if (mounted) {
      showIntranetMessage(context, message: 'เปิดลิงก์ไม่ได้', error: true);
    }
  }

  Future<void> decision(Map<String, dynamic> row, bool approve) async {
    var reason = '';
    if (approve) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => LaooActionDialog(
          tokens: intranetUiTokens,
          icon: Icons.task_alt,
          title: 'ยืนยันอนุมัติ',
          content: Text(
            'ต้องการอนุมัติหรือไม่?\nชื่อเนื้อหา: ${_IntranetPageState.textOf(row, 'title')}',
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('อนุมัติ'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    if (!approve) {
      final controller = TextEditingController();
      final value = await showDialog<String>(
        context: context,
        builder: (context) => LaooActionDialog(
          tokens: intranetUiTokens,
          width: 480,
          icon: Icons.undo_outlined,
          title: 'ส่งกลับแก้ไข',
          content: TextField(
            controller: controller,
            maxLines: 4,
            decoration: input('เหตุผล *'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('ยืนยัน'),
            ),
          ],
        ),
      );
      controller.dispose();
      if (value == null || value.isEmpty) return;
      reason = value;
    }
    await run(
      () => api.post(
        '/api/company/intranet/approvals/' +
            _IntranetPageState.idOf(row).toString() +
            '/decision',
        body: {'action': approve ? 'APPROVE' : 'RETURN', 'reason': reason},
      ),
      approve ? 'อนุมัติและเผยแพร่แล้ว' : 'ส่งกลับให้แก้ไขแล้ว',
    );
  }
}

class _ContentDialog extends StatefulWidget {
  const _ContentDialog({
    required this.api,
    required this.detail,
    required this.options,
    required this.canSubmit,
  });
  final JsonApiClient api;
  final Map<String, dynamic>? detail;
  final Map<String, dynamic> options;
  final bool canSubmit;

  @override
  State<_ContentDialog> createState() => _ContentDialogState();
}

class _ContentDialogState extends State<_ContentDialog> {
  int _defaultDaysFor(String contentType) {
    final rows = _IntranetPageState.rowsOf(widget.options['features']);
    if (rows.isEmpty) return 30;
    final feature = rows.first;
    try {
      final raw = feature['contentTypeSettingsJson'];
      if (raw is String && raw.isNotEmpty) {
        final settings = jsonDecode(raw);
        if (settings is Map && settings[contentType] is Map) {
          final days = _IntranetPageState.intOf(
            (settings[contentType] as Map)['days'],
          );
          if (days > 0) return days;
        }
      }
    } catch (_) {}
    final fallback = _IntranetPageState.intOf(feature['defaultPublishDays']);
    return fallback > 0 ? fallback : 30;
  }

  final key = GlobalKey<FormState>();
  late final TextEditingController code;
  late final TextEditingController title;
  late final TextEditingController summary;
  late final TextEditingController body;
  late final TextEditingController url;
  late final TextEditingController publish;
  late final TextEditingController expire;
  String type = 'NEWS';
  int? _defaultApproverFor(String contentType) {
    final rows = _IntranetPageState.rowsOf(widget.options['features']);
    if (rows.isEmpty) return null;
    final key = switch (contentType) {
      'ANNOUNCEMENT' => 'defaultApproverAnnouncementID',
      'DOCUMENT' => 'defaultApproverDocumentID',
      'NEWS' => 'defaultApproverNewsID',
      'ACTIVITY' => 'defaultApproverActivityID',
      'VIDEO' => 'defaultApproverVideoID',
      _ => '',
    };
    return rows.first[key] == null
        ? null
        : _IntranetPageState.intOf(rows.first[key]);
  }

  bool get requiresApproval {
    final features = _IntranetPageState.rowsOf(widget.options['features']);
    final policy = features.isEmpty ? <String, dynamic>{} : features.first;
    final key = switch (type) {
      'ANNOUNCEMENT' => 'requireApprovalAnnouncement',
      'DOCUMENT' => 'requireApprovalDocument',
      'NEWS' => 'requireApprovalNews',
      'ACTIVITY' => 'requireApprovalActivity',
      'VIDEO' => 'requireApprovalVideo',
      _ => 'requireApproval',
    };
    return policy[key] != false;
  }

  String target = 'ALL';
  bool pinned = false;
  bool ack = false;
  bool displayed = true;
  int? approver;
  final departments = <int>{};
  final employees = <int>{};
  bool saving = false;
  bool uploadingVideo = false;
  bool pickingVideo = false;
  bool savedForSubmission = false;
  String contentStatus = '';
  Uint8List? contentImage;
  Uint8List? videoBytes;
  String? videoName;
  Future<dynamic>? editorVideo;
  bool playingEditorVideo = false;
  final List<Map<String, dynamic>> album = [];
  final List<int> removedAlbumIds = [];
  int? savedContentId;
  bool albumLoading = false;

  @override
  void initState() {
    super.initState();
    final rows = _IntranetPageState.rowsOf(widget.detail?['header']);
    final row = rows.isEmpty ? <String, dynamic>{} : rows.first;
    if (row['type'] == 'VIDEO' && _IntranetPageState.idOf(row) > 0) {
      editorVideo = widget.api.post(
        '/api/company/intranet/contents/${_IntranetPageState.idOf(row)}/editor-video-playback',
      );
    }
    contentStatus = _IntranetPageState.textOf(row, 'status', '');
    savedForSubmission =
        widget.detail != null &&
        const {'DRAFT', 'RETURNED'}.contains(contentStatus);
    if (widget.detail != null && row['type'] == 'ACTIVITY') {
      savedContentId = _IntranetPageState.idOf(row);
      _loadAlbum(savedContentId!);
    }
    try {
      if (row['imageData'] != null) {
        contentImage = base64Decode(row['imageData'].toString());
      }
    } catch (_) {}
    code = TextEditingController(
      text: _IntranetPageState.textOf(row, 'code', ''),
    );
    title = TextEditingController(
      text: _IntranetPageState.textOf(row, 'title', ''),
    );
    summary = TextEditingController(
      text: _IntranetPageState.textOf(row, 'summary', ''),
    );
    body = TextEditingController(
      text: _IntranetPageState.textOf(row, 'body', ''),
    );
    url = TextEditingController(
      text: _IntranetPageState.textOf(row, 'sourceUrl', ''),
    );
    publish = TextEditingController(
      text: row['publishAt'] == null
          ? _dateText(DateTime.now())
          : _storedDateText(row['publishAt']),
    );
    type = _IntranetPageState.textOf(row, 'type', 'NEWS');
    final defaultDays = _defaultDaysFor(type);
    final start = _parseDateTimeText(publish.text) ?? DateTime.now();
    expire = TextEditingController(
      text: row['expireAt'] == null
          ? (widget.detail == null
                ? _dateText(start.add(Duration(days: defaultDays)))
                : '')
          : _storedDateText(row['expireAt']),
    );
    target = _IntranetPageState.textOf(row, 'targetMode', 'ALL');
    pinned = row['pinned'] == true;
    ack = row['requiresAck'] == true;
    displayed = row['isDisplayed'] != false;
    approver = row['approverId'] == null
        ? (widget.detail == null && requiresApproval
              ? _defaultApproverFor(type)
              : null)
        : _IntranetPageState.intOf(row['approverId']);
    departments.addAll(
      _IntranetPageState.rowsOf(
        widget.detail?['departments'],
      ).map(_IntranetPageState.idOf),
    );
    employees.addAll(
      _IntranetPageState.rowsOf(
        widget.detail?['employees'],
      ).map(_IntranetPageState.idOf),
    );
  }

  Future<void> _loadAlbum(int contentId) async {
    albumLoading = true;
    try {
      final result = await widget.api.get(
        '/api/company/intranet/contents/$contentId/album',
      );
      final rows = _IntranetPageState.rowsOf(
        result is Map ? result['items'] : null,
      );
      for (final row in rows) {
        final imageId = _IntranetPageState.idOf(row);
        final image = await widget.api.get(
          '/api/company/intranet/contents/$contentId/album/$imageId',
        );
        if (image is Map && image['imageData'] != null) {
          album.add({
            'id': imageId,
            'bytes': base64Decode(image['imageData'].toString()),
          });
        }
      }
    } catch (_) {
      if (mounted) {
        showIntranetMessage(
          context,
          message: 'โหลดรูปอัลบั้มไม่สำเร็จ กรุณาปิดและเปิดรายการอีกครั้ง',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => albumLoading = false);
    }
  }

  Future<void> _showAlbumZoom(Uint8List bytes) => showDialog<void>(
    context: context,
    builder: (dialog) => Dialog(
      child: SizedBox(
        width: 720,
        height: 600,
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                minScale: .5,
                maxScale: 5,
                child: Center(child: Image.memory(bytes, fit: BoxFit.contain)),
              ),
            ),
            Positioned(
              right: 4,
              top: 4,
              child: IconButton(
                tooltip: 'ปิด',
                onPressed: () => Navigator.pop(dialog),
                icon: const Icon(Icons.close),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Future<bool> _confirmAlbumDelete(BuildContext context) async {
    final color = Theme.of(context).colorScheme.error;
    return await showDialog<bool>(
          context: context,
          builder: (dialog) => Dialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
              side: BorderSide(color: color),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Padding(
                padding: const EdgeInsets.all(20),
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
                          style: intranetUiTokens.captionStyle,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      color: color.withValues(alpha: .1),
                      padding: const EdgeInsets.all(12),
                      child: const Text('รูปภาพในอัลบั้ม'),
                    ),
                    const SizedBox(height: 12),
                    const Text('เมื่อลบแล้วไม่สามารถเรียกคืนได้'),
                    const Divider(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialog, false),
                          child: const Text('ยกเลิก'),
                        ),
                        FilledButton.icon(
                          onPressed: () => Navigator.pop(dialog, true),
                          style: FilledButton.styleFrom(
                            backgroundColor: color,
                            foregroundColor: Theme.of(
                              dialog,
                            ).colorScheme.onError,
                          ),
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
        ) ??
        false;
  }

  Future<void> _openAlbum(Map<String, dynamic> features) async {
    final configured = _IntranetPageState.intOf(features['activityImageMaxMb']);
    final limit = configured > 0 ? configured : 3;
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => LaooActionDialog(
          tokens: intranetUiTokens,
          width: 720,
          maxWidth: 720,
          icon: Icons.photo_library_outlined,
          title: 'อัลบั้มกิจกรรม',
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await FilePicker.platform.pickFiles(
                    type: FileType.custom,
                    allowedExtensions: ['jpg', 'jpeg', 'png'],
                    allowMultiple: true,
                    withData: true,
                  );
                  if (!context.mounted || picked == null) return;
                  final valid = <Map<String, dynamic>>[];
                  var rejected = 0;
                  for (final file in picked.files) {
                    final bytes = file.bytes;
                    if (bytes == null ||
                        bytes.isEmpty ||
                        bytes.length > limit * 1024 * 1024) {
                      rejected++;
                      continue;
                    }
                    valid.add({'bytes': bytes});
                  }
                  update(() => album.addAll(valid));
                  if (mounted) setState(() {});
                  if (rejected > 0 && context.mounted) {
                    showIntranetMessage(
                      context,
                      message:
                          'มี $rejected รูปที่อ่านไม่ได้หรือเกิน $limit MB กรุณาเลือกใหม่',
                      error: true,
                    );
                  }
                },
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text('เลือกรูปภาพ (ไม่เกิน $limit MB ต่อรูป)'),
              ),
              const SizedBox(height: 12),
              const Text('การเพิ่มหรือลบรูปจะมีผลเมื่อกดบันทึกเนื้อหา'),
              const SizedBox(height: 8),
              if (album.isEmpty)
                const Text('ยังไม่มีรูปภาพในอัลบั้ม')
              else
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final entry in album)
                      SizedBox(
                        width: 190,
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: () =>
                                    _showAlbumZoom(entry['bytes'] as Uint8List),
                                child: SizedBox(
                                  height: 140,
                                  width: double.infinity,
                                  child: Image.memory(
                                    entry['bytes'] as Uint8List,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => const Center(
                                      child: Text('แสดงรูปไม่ได้'),
                                    ),
                                  ),
                                ),
                              ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  IconButton(
                                    tooltip: 'ขยายรูป',
                                    onPressed: () => _showAlbumZoom(
                                      entry['bytes'] as Uint8List,
                                    ),
                                    color: intranetUiTokens.primaryColor,
                                    icon: const Icon(Icons.zoom_in),
                                  ),
                                  IconButton(
                                    tooltip: 'ลบรูป',
                                    onPressed: () async {
                                      if (await _confirmAlbumDelete(context) &&
                                          context.mounted) {
                                        update(() {
                                          if (entry['id'] != null) {
                                            removedAlbumIds.add(
                                              _IntranetPageState.intOf(
                                                entry['id'],
                                              ),
                                            );
                                          }
                                          album.remove(entry);
                                        });
                                        if (mounted) setState(() {});
                                      }
                                    },
                                    icon: Icon(
                                      Icons.delete_outline,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.error,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('ปิด'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    for (final item in [code, title, summary, body, url, publish, expire]) {
      item.dispose();
    }
    super.dispose();
  }

  InputDecoration field(String label) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(4),
      borderSide: BorderSide(color: intranetUiTokens.borderColor),
    );
    return InputDecoration(
      labelText: label,
      labelStyle: intranetUiTokens.inputStyle,
      floatingLabelStyle: WidgetStateTextStyle.resolveWith(
        (states) => intranetUiTokens.inputStyle.copyWith(
          fontSize: (intranetUiTokens.tableStyle.fontSize ?? 14) / .75,
          color: states.contains(WidgetState.disabled)
              ? Theme.of(context).disabledColor
              : intranetUiTokens.primaryColor,
        ),
      ),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(
          color: intranetUiTokens.primaryColor,
          width: 1.5,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allEmployeeOptions = _IntranetPageState.rowsOf(
      widget.options['employees'],
    );
    final approverOptions = allEmployeeOptions
        .where((row) => row['isApprover'] == true)
        .toList();
    final featureRows = _IntranetPageState.rowsOf(widget.options['features']);
    final features = featureRows.isEmpty
        ? <String, dynamic>{}
        : featureRows.first;
    final contentTypes = <(String, String, bool)>[
      ('ANNOUNCEMENT', 'ประกาศ', true),
      ('DOCUMENT', 'เอกสาร', true),
      ('NEWS', 'ข่าว', features['newsEnabled'] == true),
      ('ACTIVITY', 'กิจกรรม', features['activityPhotosEnabled'] == true),
      if (type == 'HOLIDAY') ('HOLIDAY', 'วันหยุดประจำปี', false),
      ('VIDEO', 'Video', true),
    ];
    final availableTypes = contentTypes
        .where((item) => item.$3 || item.$1 == type)
        .toList();
    return LaooActionDialog(
      tokens: intranetUiTokens,
      width: 720,
      maxWidth: 720,
      icon: Icons.article_outlined,
      headerDividerGap: 10,
      headerTopInset: 6,
      leadingActions: [
        if (widget.canSubmit &&
            requiresApproval &&
            savedForSubmission &&
            const {'DRAFT', 'RETURNED'}.contains(contentStatus))
          OutlinedButton.icon(
            onPressed: saving || pickingVideo
                ? null
                : () => save(submitAfterSave: true),
            icon: const Icon(Icons.send_outlined),
            label: const Text('ส่งขออนุมัติ'),
          ),
      ],
      title:
          'เนื้อหา Intranet > ' + (widget.detail == null ? 'เพิ่ม' : 'แก้ไข'),
      content: Form(
        key: key,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('แสดง'),
                  const SizedBox(width: 8),
                  Switch(
                    value: displayed,
                    onChanged: (value) => setState(() => displayed = value),
                  ),
                ],
              ),
            ),
            SizedBox(height: intranetUiTokens.popupFieldSpacing),
            _contentFormRow(
              DropdownButtonFormField<String>(
                value: type,
                style: Theme.of(context).textTheme.titleMedium,
                decoration: field('ประเภท *'),
                items: availableTypes
                    .map(
                      (item) => DropdownMenuItem(
                        value: item.$1,
                        child: Text(item.$2),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() {
                  type = value ?? 'NEWS';
                  if (widget.detail == null) {
                    final start =
                        _parseDateTimeText(publish.text) ?? DateTime.now();
                    expire.text = _dateText(
                      start.add(Duration(days: _defaultDaysFor(type))),
                    );
                  }
                  approver = requiresApproval
                      ? _defaultApproverFor(type)
                      : null;
                  if (type != 'VIDEO') {
                    videoBytes = null;
                    videoName = null;
                  }
                  if (type != 'ANNOUNCEMENT') {
                    target = 'ALL';
                  }
                  if (type != 'ANNOUNCEMENT') {
                    ack = false;
                  }
                }),
              ),
              TextFormField(
                controller: title,
                decoration: field('ชื่อเนื้อหา *'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'กรุณาระบุชื่อเนื้อหา'
                    : null,
              ),
              firstFlex: 4,
              secondFlex: 6,
            ),
            SizedBox(height: intranetUiTokens.popupFieldSpacing),
            TextFormField(controller: url, decoration: field('ลิงก์อ้างอิง')),
            if (uploadingVideo) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              const Text('กำลังอัปโหลดคลิป MP4 กรุณารอสักครู่'),
            ],
            if (pickingVideo) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              const Text('กำลังเลือกหรืออ่านไฟล์ MP4 กรุณารอสักครู่'),
            ],
            if (type == 'VIDEO') ...[
              if (editorVideo != null)
                FutureBuilder<dynamic>(
                  future: editorVideo,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Padding(padding: EdgeInsets.only(top: 12), child: Text('กำลังโหลดคลิป MP4 เดิม'));
                    }
                    final url = _IntranetPageState.mapOf(snapshot.data)['url'];
                    if (url is! String || url.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Row(children: [
                          const Expanded(child: Text('ไม่สามารถโหลดคลิป MP4 เดิมได้')),
                          TextButton(onPressed: () => setState(() {
                            final records = _IntranetPageState.rowsOf(widget.detail?['header']);
                            final contentId = savedContentId ?? (records.isEmpty ? 0 : _IntranetPageState.idOf(records.first));
                            editorVideo = widget.api.post('/api/company/intranet/contents/$contentId/editor-video-playback');
                          }), child: const Text('ลองอีกครั้ง')),
                        ]),
                      );
                    }
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Padding(padding: EdgeInsets.only(top: 12), child: Text('คลิป MP4 เดิม')),
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: playingEditorVideo
                              ? IntranetInlineVideo(url: url)
                              : Material(
                                  color: Colors.black87,
                                  child: InkWell(
                                    onTap: () => setState(
                                      () => playingEditorVideo = true,
                                    ),
                                    child: const Center(
                                      child: Icon(
                                        Icons.play_circle_fill,
                                        color: Colors.white,
                                        size: 64,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                    ]);
                  },
                ),
              SizedBox(height: intranetUiTokens.popupFieldSpacing),
              OutlinedButton.icon(
                onPressed: pickingVideo || saving
                    ? null
                    : () async {
                        FilePickerResult? picked;
                        try {
                          picked = await FilePicker.platform.pickFiles(
                            type: FileType.custom,
                            allowedExtensions: ['mp4'],
                            withData: true,
                            onFileLoading: (status) {
                              if (mounted) {
                                setState(
                                  () => pickingVideo =
                                      status == FilePickerStatus.picking,
                                );
                              }
                            },
                          );
                        } finally {
                          if (mounted) setState(() => pickingVideo = false);
                        }
                        if (!mounted || picked == null) return;
                        final file = picked.files.single;
                        final max = _IntranetPageState.intOf(
                          features['videoMaxMb'],
                        );
                        if (file.bytes == null ||
                            file.size > (max > 0 ? max : 100) * 1048576) {
                          showIntranetMessage(
                            context,
                            message: 'ไฟล์ MP4 มีขนาดเกินที่กำหนด',
                            error: true,
                          );
                          return;
                        }
                        setState(() {
                          videoBytes = file.bytes;
                          videoName = file.name;
                        });
                      },
                icon: const Icon(Icons.video_file_outlined),
                label: Text(videoName ?? 'เลือกคลิป MP4'),
              ),
              const SizedBox(height: 4),
              Text(
                'รองรับคลิป MP4 ขนาดไม่เกิน ${_IntranetPageState.intOf(features['videoMaxMb']) > 0 ? _IntranetPageState.intOf(features['videoMaxMb']) : 100} MB',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (videoName != null && !pickingVideo && !uploadingVideo) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'เลือกคลิปแล้ว กดบันทึกเพื่ออัปโหลด',
                          style: TextStyle(
                            color: Theme.of(
                              context,
                            ).colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'ลบคลิปที่เลือก',
                        color: Theme.of(context).colorScheme.error,
                        onPressed: saving
                            ? null
                            : () => setState(() {
                                videoBytes = null;
                                videoName = null;
                              }),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ),
              ],
            ],
            SizedBox(height: intranetUiTokens.popupFieldSpacing),
            TextFormField(
              controller: body,
              maxLines: 3,
              decoration: field(
                type == 'ANNOUNCEMENT'
                    ? 'ข้อความประกาศ (แสดงหลัง Login เข้าระบบ)'
                    : 'รายละเอียด',
              ),
            ),
            if (type == 'NEWS' || type == 'ANNOUNCEMENT' || type == 'ACTIVITY' || type == 'VIDEO') ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await FilePicker.platform.pickFiles(
                    type: FileType.custom,
                    allowedExtensions: ['jpg', 'jpeg', 'png'],
                    withData: true,
                  );
                  if (!mounted || picked == null) return;
                  final bytes = picked.files.single.bytes;
                  final max = _IntranetPageState.intOf(
                    features[type == 'NEWS' || type == 'ANNOUNCEMENT'
                        ? 'newsImageMaxMb'
                        : 'activityImageMaxMb'],
                  );
                  final configuredLimit = max > 0 ? max : 3;
                  final limit = type == 'VIDEO' ? 3 : type == 'ACTIVITY' && configuredLimit > 3
                      ? 3
                      : configuredLimit;
                  if (bytes == null ||
                      bytes.isEmpty ||
                      bytes.length > limit * 1024 * 1024) {
                    showIntranetMessage(
                      context,
                      message: 'เลือกรูป JPG หรือ PNG ขนาดไม่เกิน $limit MB',
                      error: true,
                    );
                    return;
                  }
                  setState(() => contentImage = bytes);
                },
                icon: const Icon(Icons.image_outlined),
                label: Text(
                  '${type == 'ACTIVITY' || type == 'VIDEO' ? 'รูปปก' : 'แนบรูป'} (ไม่เกิน ${type == 'VIDEO' ? 3 : type == 'ACTIVITY' ? ((_IntranetPageState.intOf(features['activityImageMaxMb']) > 0 && _IntranetPageState.intOf(features['activityImageMaxMb']) < 3) ? features['activityImageMaxMb'] : 3) : (features['newsImageMaxMb'] ?? 3)} MB)',
                ),
              ),
              if (contentImage != null) ...[
                const SizedBox(height: 8),
                Image.memory(contentImage!, height: 100, fit: BoxFit.contain),
                TextButton(
                  onPressed: () => setState(() => contentImage = null),
                  child: const Text('นำรูปออก'),
                ),
              ],
              if (type == 'ACTIVITY') ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: albumLoading || saving
                      ? null
                      : () => _openAlbum(features),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(
                    albumLoading
                        ? 'กำลังโหลดอัลบั้ม...'
                        : 'อัลบั้ม (${album.length} รูป)',
                  ),
                ),
              ],
            ],
            SizedBox(height: intranetUiTokens.popupFieldSpacing),
            if (type == 'ANNOUNCEMENT') ...[
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('พนักงานทุกคน'),
                value: target == 'ALL',
                onChanged: (value) =>
                    setState(() => target = value == true ? 'ALL' : 'EMPLOYEE'),
              ),
              if (target != 'ALL')
                OutlinedButton.icon(
                  onPressed: () => _chooseEmployees(allEmployeeOptions),
                  icon: const Icon(Icons.search),
                  label: Text('ค้นหาพนักงาน (เลือก ${employees.length} คน)'),
                ),
            ],
            if (type == 'ANNOUNCEMENT') ...[
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('ผู้ใช้งานทุกคนต้องรับทราบ'),
                value: ack,
                onChanged: (value) => setState(() => ack = value == true),
              ),
            ],
            SizedBox(height: intranetUiTokens.popupFieldSpacing),
            _contentFormRow(
              TextFormField(
                controller: publish,
                readOnly: true,
                onTap: () => _pickDateTime(publish, updateExpiry: true),
                decoration: field('วันเวลาเผยแพร่ *').copyWith(
                  suffixIcon: const Icon(Icons.calendar_today_outlined),
                ),
                validator: dateValidator,
              ),
              TextFormField(
                controller: expire,
                readOnly: true,
                onTap: () => _pickDateTime(expire),
                decoration: field('วันเวลาสิ้นสุด').copyWith(
                  suffixIcon: const Icon(Icons.calendar_today_outlined),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? null
                    : dateValidator(value),
              ),
            ),
            SizedBox(height: intranetUiTokens.popupFieldSpacing),
            if (requiresApproval)
              DropdownButtonFormField<int?>(
                value:
                    approverOptions.any(
                      (row) => _IntranetPageState.idOf(row) == approver,
                    )
                    ? approver
                    : null,
                style: Theme.of(context).textTheme.titleMedium,
                isExpanded: true,
                decoration: field('ผู้อนุมัติ *').copyWith(
                  suffixIcon: IconButton(
                    tooltip: 'ค้นหาผู้อนุมัติ',
                    icon: const Icon(Icons.search),
                    onPressed: () =>
                        _chooseEmployees(approverOptions, selectApprover: true),
                  ),
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: SizedBox.shrink(),
                  ),
                  ...approverOptions.map(
                    (row) => DropdownMenuItem<int?>(
                      value: _IntranetPageState.idOf(row),
                      child: Text(
                        _IntranetPageState.textOf(row, 'name'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (value) => setState(() => approver = value),
              ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: saving ? null : () => Navigator.pop(context, false),
          child: const Text('ยกเลิก'),
        ),
        FilledButton.icon(
          onPressed: saving || pickingVideo ? null : save,
          icon: saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_outlined),
          label: Text(saving ? 'กำลังบันทึก' : 'บันทึก'),
        ),
      ],
    );
  }

  static String _dateText(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year.toString().padLeft(4, '0')} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  static DateTime? _parseDateTimeText(String value) {
    final parts = value.trim().split(RegExp(r'\s+'));
    if (parts.length != 2) return null;
    final date = parts.first.split('/');
    final time = parts.last.split(':');
    if (date.length != 3 || time.length != 2) return null;
    final day = int.tryParse(date[0]);
    final month = int.tryParse(date[1]);
    final year = int.tryParse(date[2]);
    final hour = int.tryParse(time[0]);
    final minute = int.tryParse(time[1]);
    if (day == null ||
        month == null ||
        year == null ||
        hour == null ||
        minute == null ||
        month < 1 ||
        month > 12 ||
        day < 1 ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      return null;
    }
    final result = DateTime(year, month, day, hour, minute);
    if (result.year != year || result.month != month || result.day != day) {
      return null;
    }
    return result;
  }

  Widget _contentFormRow(
    Widget first,
    Widget second, {
    int firstFlex = 1,
    int secondFlex = 1,
  }) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxWidth < 460
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              first,
              SizedBox(height: intranetUiTokens.popupFieldSpacing),
              second,
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: firstFlex, child: first),
              const SizedBox(width: 12),
              Expanded(flex: secondFlex, child: second),
            ],
          ),
  );

  static String _storedDateText(dynamic value) {
    final raw = value.toString();
    final parsed = DateTime.tryParse(raw.endsWith('Z') ? raw : '${raw}Z');
    return parsed == null ? '' : _dateText(parsed.toLocal());
  }

  Future<void> _pickDateTime(
    TextEditingController controller, {
    bool updateExpiry = false,
  }) async {
    final initial = _parseDateTimeText(controller.text) ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    final selected = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    setState(() {
      controller.text = _dateText(selected);
      if (updateExpiry) {
        expire.text = _dateText(
          selected.add(Duration(days: _defaultDaysFor(type))),
        );
      }
    });
  }

  Future<void> _chooseEmployees(
    List<Map<String, dynamic>> employeeOptions, {
    bool selectApprover = false,
  }) async {
    final selected = Set<int>.from(employees);
    final search = TextEditingController();
    final departmentOptions = _IntranetPageState.rowsOf(
      widget.options['departments'],
    );
    // Start with the first department so the lookup is scoped immediately
    // instead of opening on every employee in the company.
    int? department = departmentOptions.isEmpty
        ? null
        : _IntranetPageState.idOf(departmentOptions.first);
    final result = await showDialog<Set<int>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final query = search.text.trim().toLowerCase();
          final rows = employeeOptions
              .where(
                (row) =>
                    (department == null ||
                        _IntranetPageState.intOf(row['departmentId']) ==
                            department) &&
                    '${row['name']} ${row['code']}'.toLowerCase().contains(
                      query,
                    ),
              )
              .toList();
          return AlertDialog(
            title: Row(
              children: [
                Icon(Icons.search, color: intranetUiTokens.primaryColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    selectApprover ? 'ค้นหาผู้อนุมัติ' : 'ค้นหาพนักงาน',
                    style: intranetUiTokens.captionStyle,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 520,
              height: 440,
              child: Column(
                children: [
                  TextField(
                    controller: search,
                    decoration: field(
                      'ค้นหาชื่อหรือรหัสพนักงาน',
                    ).copyWith(prefixIcon: const Icon(Icons.search)),
                    onChanged: (_) => update(() {}),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<int?>(
                    value: department,
                    style: Theme.of(context).textTheme.titleMedium,
                    decoration: field('แผนก'),
                    isExpanded: true,
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('ทั้งหมด'),
                      ),
                      ...departmentOptions.map(
                        (row) => DropdownMenuItem<int?>(
                          value: _IntranetPageState.idOf(row),
                          child: Text(
                            _IntranetPageState.textOf(row, 'name'),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                    onChanged: (value) => update(() => department = value),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: rows.isEmpty
                        ? const Center(child: Text('ไม่พบพนักงาน'))
                        : ListView.separated(
                            itemCount: rows.length,
                            separatorBuilder: (_, _) => Divider(
                              height: 1,
                              thickness: .6,
                              color: intranetUiTokens.borderColor,
                            ),
                            itemBuilder: (context, index) {
                              final row = rows[index];
                              final id = _IntranetPageState.idOf(row);
                              if (selectApprover) {
                                return ListTile(
                                  title: Text(
                                    _IntranetPageState.textOf(row, 'name'),
                                  ),
                                  onTap: () =>
                                      Navigator.pop(context, <int>{id}),
                                );
                              }
                              return CheckboxListTile(
                                value: selected.contains(id),
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                title: Text(
                                  _IntranetPageState.textOf(row, 'name'),
                                ),
                                onChanged: (value) => update(() {
                                  if (value == true) {
                                    selected.add(id);
                                  } else {
                                    selected.remove(id);
                                  }
                                }),
                              );
                            },
                          ),
                  ),
                  Divider(thickness: .6, color: intranetUiTokens.borderColor),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: intranetUiTokens.primaryColor,
                  side: BorderSide(color: intranetUiTokens.primaryColor),
                ),
                child: const Text('ยกเลิก'),
              ),
              if (!selectApprover)
                FilledButton(
                  onPressed: () => Navigator.pop(context, selected),
                  child: const Text('เลือก'),
                ),
            ],
          );
        },
      ),
    );
    search.dispose();
    if (result != null && mounted) {
      setState(() {
        if (selectApprover) {
          approver = result.firstOrNull;
        } else {
          employees
            ..clear()
            ..addAll(result);
          target = 'EMPLOYEE';
        }
      });
    }
  }

  String? dateValidator(String? value) =>
      _parseDateTimeText(value ?? '') == null
      ? 'รูปแบบวันเวลาไม่ถูกต้อง'
      : null;

  Future<void> save({bool submitAfterSave = false}) async {
    if (!key.currentState!.validate()) return;
    if (requiresApproval && approver == null) {
      showIntranetMessage(
        context,
        message: 'กรุณาเลือกผู้อนุมัติ',
        error: true,
      );
      return;
    }
    if (submitAfterSave) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => LaooActionDialog(
          tokens: intranetUiTokens,
          icon: Icons.send_outlined,
          title: 'ยืนยันส่งขออนุมัติ',
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('ชื่อเนื้อหา: ${title.text.trim()}'),
              const SizedBox(height: 12),
              const Text('ต้องการส่งเนื้อหานี้เพื่อขออนุมัติหรือไม่?'),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('ยืนยัน'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    final start = _parseDateTimeText(publish.text)!;
    final end = expire.text.trim().isEmpty
        ? null
        : _parseDateTimeText(expire.text)!;
    if (end != null && !end.isAfter(start)) {
      showIntranetMessage(
        context,
        message: 'วันเวลาสิ้นสุดต้องมากกว่าวันเวลาเผยแพร่',
        error: true,
      );
      return;
    }
    if ((target == 'DEPARTMENT' && departments.isEmpty) ||
        (target == 'EMPLOYEE' && employees.isEmpty)) {
      showIntranetMessage(
        context,
        message: 'กรุณาเลือกกลุ่มเป้าหมายอย่างน้อย 1 รายการ',
        error: true,
      );
      return;
    }
    setState(() => saving = true);
    final rows = _IntranetPageState.rowsOf(widget.detail?['header']);
    final id =
        savedContentId ??
        (rows.isEmpty ? null : _IntranetPageState.idOf(rows.first));
    final payload = {
      'submitForApproval':
          submitAfterSave && requiresApproval && videoBytes == null,
      'videoUploadPending': type == 'VIDEO' && videoBytes != null,
      'code': code.text.trim(),
      'type': type,
      'title': title.text.trim(),
      'summary': summary.text.trim(),
      'body': body.text.trim(),
      'sourceUrl': url.text.trim(),
      'imageData':
          contentImage == null || (type != 'NEWS' && type != 'ANNOUNCEMENT' && type != 'ACTIVITY' && type != 'VIDEO')
          ? null
          : base64Encode(contentImage!),
      'targetMode': target,
      'isPinned': pinned,
      'isDisplayed': displayed,
      'requiresAcknowledgement': type == 'ANNOUNCEMENT' && ack,
      'publishAt': _parseDateTimeText(publish.text)!.toUtc().toIso8601String(),
      'expireAt': expire.text.trim().isEmpty
          ? null
          : _parseDateTimeText(expire.text)!.toUtc().toIso8601String(),
      'approverEmployeeID': requiresApproval ? approver : null,
      'albumImages': type == 'ACTIVITY'
          ? album
                .where((item) => item['id'] == null)
                .map((item) => base64Encode(item['bytes'] as Uint8List))
                .toList()
          : <String>[],
      'removedAlbumIDs': type == 'ACTIVITY'
          ? removedAlbumIds.toList()
          : <int>[],
      'departmentIDs': target == 'DEPARTMENT' ? departments.toList() : <int>[],
      'employeeIDs': target == 'EMPLOYEE' ? employees.toList() : <int>[],
    };
    try {
      dynamic saveResult;
      if (id == null) {
        final result = await widget.api.post(
          '/api/company/intranet/contents',
          body: payload,
        );
        saveResult = result;
        savedContentId = result is Map
            ? _IntranetPageState.intOf(result['id'])
            : null;
        if (result is Map && result['code'] != null) {
          code.text = result['code'].toString();
        }
        if (savedContentId == null || savedContentId == 0) {
          throw StateError('บันทึกแล้วแต่ไม่พบรหัสเนื้อหา');
        }
      } else {
        saveResult = await widget.api.put(
          '/api/company/intranet/contents/' + id.toString(),
          body: payload,
        );
      }
      final savedStatus = saveResult is Map
          ? (saveResult['status'] as String? ?? '')
          : '';
      if (type == 'VIDEO' && videoBytes != null) {
        final uploadId = savedContentId ?? id;
        if (uploadId == null) throw StateError('ไม่พบรหัสเนื้อหา');
        if (mounted) setState(() => uploadingVideo = true);
        try {
          await uploadIntranetFile(
            '/api/company/intranet/contents/$uploadId/video',
            videoBytes!,
            videoName!,
          );
        } finally {
          if (mounted) setState(() => uploadingVideo = false);
        }
        videoBytes = null;
        videoName = null;
        editorVideo = widget.api.post(
          '/api/company/intranet/contents/$uploadId/editor-video-playback',
        );
        playingEditorVideo = false;
        if (submitAfterSave && requiresApproval) {
          await widget.api.post(
            '/api/company/intranet/contents/$uploadId/submit',
          );
        }
      }
      if (mounted) {
        final currentEmployee = widget.options['currentEmployeeId'];
        final previousStatus = rows.isEmpty
            ? 'DRAFT'
            : _IntranetPageState.textOf(rows.first, 'status');
        if (requiresApproval &&
            widget.options['canApproveAssigned'] == true &&
            currentEmployee != null &&
            approver != null &&
            _IntranetPageState.intOf(currentEmployee) == approver &&
            (id == null ||
                previousStatus == 'DRAFT' ||
                previousStatus == 'RETURNED' ||
                previousStatus == 'PENDING_APPROVAL')) {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => LaooActionDialog(
              tokens: intranetUiTokens,
              icon: Icons.task_alt,
              title: 'ยืนยันอนุมัติ',
              content: Text(
                'ต้องการอนุมัติเลยหรือไม่?\nชื่อเนื้อหา: ${title.text.trim()}',
              ),
              actions: [
                OutlinedButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('ไม่ใช่'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('อนุมัติ'),
                ),
              ],
            ),
          );
          if (!mounted) return;
          if (confirmed == true) {
            try {
              await widget.api.post(
                '/api/company/intranet/contents/${savedContentId ?? id}/approve-assigned',
              );
              if (mounted) Navigator.pop(context, true);
              return;
            } catch (_) {
              if (mounted) {
                setState(() => saving = false);
                showIntranetMessage(
                  context,
                  message:
                      'บันทึกแล้ว แต่อนุมัติไม่สำเร็จ กรุณาตรวจสอบสิทธิ์และสถานะ',
                  error: true,
                );
              }
              return;
            }
          }
        }
        if (!submitAfterSave &&
            widget.canSubmit &&
            requiresApproval &&
            const {'DRAFT', 'RETURNED'}.contains(savedStatus)) {
          setState(() {
            saving = false;
            savedForSubmission = true;
            contentStatus = savedStatus;
          });
          showIntranetMessage(
            context,
            message: 'บันทึกแล้ว สามารถส่งอนุมัติได้',
            error: false,
          );
        } else {
          Navigator.pop(context, true);
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() => saving = false);
        showIntranetMessage(
          context,
          message:
              'บันทึกเนื้อหาหรือรูปอัลบั้มไม่ครบ กรุณาตรวจสอบสิทธิ์และขนาดรูป แล้วกดบันทึกอีกครั้ง',
          error: true,
        );
      }
    }
  }
}
