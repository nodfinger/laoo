// ignore_for_file: deprecated_member_use, invalid_use_of_protected_member, prefer_interpolation_to_compose_strings

part of 'intranet_pages.dart';

extension _IntranetHomeViews on _IntranetPageState {
  Widget homeView(Map<String, dynamic> data) {
    final items = _IntranetPageState.rowsOf(data['items']);
    final required = _IntranetPageState.rowsOf(data['required']);
    final services = _IntranetPageState.rowsOf(data['otherServices']);
    final celebrations = _IntranetPageState.rowsOf(data['celebrations']);
    final greetings = _IntranetPageState.rowsOf(data['greetings']);
    final birthdayLayouts = _IntranetPageState.rowsOf(data['birthdayLayout']);
    final birthdayLayout = birthdayLayouts.isEmpty
        ? const _BirthdayLayout()
        : _BirthdayLayout.fromRow(birthdayLayouts.first);
    final welcomeLayouts = _IntranetPageState.rowsOf(data['welcomeLayout']);
    final welcomeLayout = welcomeLayouts.isEmpty
        ? const _BirthdayLayout(fields: ['name', 'startDate'])
        : _BirthdayLayout.fromRow(welcomeLayouts.first, welcome: true);
    final featureRows = _IntranetPageState.rowsOf(data['features']);
    final features = featureRows.isEmpty
        ? <String, dynamic>{}
        : featureRows.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        caption(),
        SizedBox(height: intranetUiTokens.sectionSpacing),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact =
                  constraints.maxWidth < intranetUiTokens.compactBreakpoint;
              final feed = feedPanel(items, features);
              final side = requiredPanel(required);
              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: intranetUiTokens.primaryColor.withValues(
                          alpha: .09,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.waving_hand_outlined,
                            size: 38,
                            color: intranetUiTokens.primaryColor,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'สวัสดี ยินดีต้อนรับสู่พื้นที่ทำงานของคุณ',
                                  style: intranetUiTokens.captionStyle,
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'ติดตามข่าว ประกาศ กิจกรรม และเอกสารสำคัญของบริษัทได้จากหน้านี้',
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: intranetUiTokens.sectionSpacing),
                    LaooFilterCard(
                      tokens: intranetUiTokens,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          SizedBox(
                            width: compact ? constraints.maxWidth : 320,
                            child: TextField(
                              controller: search,
                              onSubmitted: (_) => reload(),
                              decoration: input(
                                'ค้นหาเนื้อหา',
                                icon: Icons.search,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: compact ? constraints.maxWidth : 220,
                            child: DropdownButtonFormField<String>(
                              value: type,
                              decoration: input('ประเภท'),
                              items: [
                                const DropdownMenuItem(
                                  value: '',
                                  child: Text('ทั้งหมด'),
                                ),
                                const DropdownMenuItem(
                                  value: 'ANNOUNCEMENT',
                                  child: Text('ประกาศ'),
                                ),
                                const DropdownMenuItem(
                                  value: 'DOCUMENT',
                                  child: Text('เอกสาร'),
                                ),
                                if (features['newsEnabled'] == true)
                                  const DropdownMenuItem(
                                    value: 'NEWS',
                                    child: Text('ข่าว'),
                                  ),
                                if (features['activityPhotosEnabled'] == true)
                                  const DropdownMenuItem(
                                    value: 'ACTIVITY',
                                    child: Text('กิจกรรม'),
                                  ),
                                if (features['annualHolidayEnabled'] == true)
                                  const DropdownMenuItem(
                                    value: 'HOLIDAY',
                                    child: Text('วันหยุดประจำปี'),
                                  ),
                                if (features['videoEnabled'] == true)
                                  const DropdownMenuItem(
                                    value: 'VIDEO',
                                    child: Text('Video'),
                                  ),
                              ],
                              onChanged: (value) {
                                type = value ?? '';
                                reload();
                              },
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: reload,
                            icon: const Icon(Icons.search),
                            label: const Text('ค้นหา'),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: intranetUiTokens.sectionSpacing),
                    if (celebrations.isNotEmpty) ...[
                      birthdayWelcomePanel(
                        celebrations,
                        greetings,
                        features,
                        birthdayLayout,
                        welcomeLayout,
                      ),
                      SizedBox(height: intranetUiTokens.sectionSpacing),
                    ],
                    if (services.isNotEmpty) ...[
                      otherServicesPanel(services),
                      SizedBox(height: intranetUiTokens.sectionSpacing),
                    ],
                    if (compact) ...[
                      side,
                      SizedBox(height: intranetUiTokens.sectionSpacing),
                      feed,
                    ] else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 7, child: feed),
                          SizedBox(width: intranetUiTokens.sectionSpacing),
                          Expanded(flex: 3, child: side),
                        ],
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget birthdayWelcomePanel(
    List<Map<String, dynamic>> events,
    List<Map<String, dynamic>> posts,
    Map<String, dynamic> features,
    _BirthdayLayout birthdayLayout,
    _BirthdayLayout welcomeLayout,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ...events.map((event) {
        final type = _IntranetPageState.textOf(event, 'type');
        final employeeID = _IntranetPageState.intOf(event['employeeID']);
        final key = '$type:$employeeID';
        final employeePosts = posts.where(
          (post) =>
              _IntranetPageState.textOf(post, 'type') == type &&
              _IntranetPageState.intOf(post['targetEmployeeID']) == employeeID,
        );
        final allowLike =
            features[type == 'BIRTHDAY'
                ? 'birthdayAllowLike'
                : 'newEmployeeWelcomeAllowLike'] ==
            true;
        final allowMessage =
            features[type == 'BIRTHDAY'
                ? 'birthdayAllowMessage'
                : 'newEmployeeWelcomeAllowMessage'] ==
            true;
        final allowImage =
            features[type == 'BIRTHDAY'
                ? 'birthdayAllowImage'
                : 'newEmployeeWelcomeAllowImage'] ==
            true;
        return Padding(
          padding: EdgeInsets.only(bottom: intranetUiTokens.sectionSpacing),
          child: LaooSurfaceCard(
            tokens: intranetUiTokens,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _BirthdayBanner(
                  layout: type == 'BIRTHDAY' ? birthdayLayout : welcomeLayout,
                  event: event,
                  welcome: type != 'BIRTHDAY',
                ),
                const SizedBox(height: 12),
                if (employeePosts.isEmpty)
                  const Text('ยังไม่มีคำอวยพร')
                else
                  ...employeePosts.map(
                    (post) => greetingPostTile(post, allowLike),
                  ),
                if (allowMessage || allowImage) ...[
                  const Divider(height: 24),
                  if (allowMessage)
                    TextField(
                      controller: greetingTextFields.putIfAbsent(
                        key,
                        TextEditingController.new,
                      ),
                      maxLength: 1000,
                      minLines: 1,
                      maxLines: 4,
                      decoration: input(
                        type == 'BIRTHDAY'
                            ? 'เขียนคำอวยพร'
                            : 'เขียนข้อความต้อนรับ',
                      ),
                    ),
                  if (greetingImages.containsKey(key)) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            greetingImageNames[key] ?? 'แนบรูปภาพ',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          tooltip: 'เอารูปออก',
                          onPressed: () => setState(() {
                            greetingImages.remove(key);
                            greetingImageTypes.remove(key);
                            greetingImageNames.remove(key);
                          }),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Image.memory(
                        greetingImages[key]!,
                        height: 180,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (allowImage)
                        OutlinedButton.icon(
                          onPressed: () => pickGreetingImage(key),
                          icon: const Icon(Icons.image_outlined),
                          label: const Text('เพิ่มรูป (ไม่เกิน 1 MB)'),
                        ),
                      FilledButton.icon(
                        onPressed: () => sendGreeting(event, key, allowMessage),
                        icon: const Icon(Icons.send_outlined),
                        label: const Text('ส่ง'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      }),
    ],
  );

  Widget greetingPostTile(Map<String, dynamic> post, bool allowLike) {
    final data = post['imageData']?.toString();
    final image = data == null || data.isEmpty ? null : base64Decode(data);
    final liked = post['likedByMe'] == true;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.account_circle_outlined,
            color: intranetUiTokens.primaryColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _IntranetPageState.textOf(post, 'authorName'),
                  style: intranetUiTokens.tableStyle.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if ((post['message'] ?? '').toString().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(post['message'].toString()),
                ],
                if (image != null) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.memory(
                      image,
                      height: 220,
                      fit: BoxFit.contain,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (allowLike)
            TextButton.icon(
              onPressed: () => toggleGreetingLike(post),
              icon: Icon(liked ? Icons.thumb_up : Icons.thumb_up_outlined),
              label: Text(
                _IntranetPageState.intOf(post['likeCount']).toString(),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> pickGreetingImage(String key) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (!mounted || picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      showIntranetMessage(context, message: 'อ่านรูปภาพไม่ได้', error: true);
      return;
    }
    if (bytes.length > 1024 * 1024) {
      showIntranetMessage(
        context,
        message: 'รูปภาพมีขนาดเกิน 1 MB กรุณาเลือกไฟล์ที่เล็กกว่านี้',
        error: true,
      );
      return;
    }
    final extension = file.extension?.toLowerCase();
    final contentType = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => null,
    };
    if (contentType == null) {
      showIntranetMessage(
        context,
        message: 'รองรับไฟล์ JPG, PNG หรือ WebP เท่านั้น',
        error: true,
      );
      return;
    }
    setState(() {
      greetingImages[key] = bytes;
      greetingImageTypes[key] = contentType;
      greetingImageNames[key] = file.name;
    });
  }

  Future<void> sendGreeting(
    Map<String, dynamic> event,
    String key,
    bool allowMessage,
  ) async {
    final controller = greetingTextFields[key];
    final message = allowMessage ? controller?.text.trim() : null;
    final image = greetingImages[key];
    if ((message == null || message.isEmpty) && image == null) {
      showIntranetMessage(
        context,
        message: 'พิมพ์ข้อความหรือเพิ่มรูปภาพก่อนส่ง',
        error: true,
      );
      return;
    }
    try {
      await api.post(
        '/api/company/intranet/home/greetings',
        body: {
          'type': event['type'],
          'targetEmployeeID': _IntranetPageState.intOf(event['employeeID']),
          'message': message?.isEmpty == true ? null : message,
          'imageDataBase64': image == null ? null : base64Encode(image),
          'imageContentType': greetingImageTypes[key],
        },
      );
      if (!mounted) return;
      controller?.clear();
      setState(() {
        greetingImages.remove(key);
        greetingImageTypes.remove(key);
        greetingImageNames.remove(key);
      });
      showIntranetMessage(context, message: 'ส่งคำอวยพรแล้ว');
      reload();
    } catch (error) {
      if (mounted) {
        showIntranetMessage(context, message: error.toString(), error: true);
      }
    }
  }

  Future<void> toggleGreetingLike(Map<String, dynamic> post) async {
    try {
      await api.post(
        '/api/company/intranet/home/greetings/${_IntranetPageState.idOf(post)}/like',
      );
      if (mounted) reload();
    } catch (error) {
      if (mounted) {
        showIntranetMessage(context, message: error.toString(), error: true);
      }
    }
  }

  Widget otherServicesPanel(List<Map<String, dynamic>> rows) => LaooSurfaceCard(
    tokens: intranetUiTokens,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.apps_outlined, color: intranetUiTokens.primaryColor),
            const SizedBox(width: 8),
            Text('บริการอื่น', style: intranetUiTokens.sectionStyle),
          ],
        ),
        const SizedBox(height: 8),
        ...rows.map(
          (row) => ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.open_in_new_outlined,
              color: intranetUiTokens.primaryColor,
            ),
            title: Text(_IntranetPageState.textOf(row, 'name')),
            subtitle: Text(
              _IntranetPageState.textOf(row, 'link'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => openOtherService(row),
            trailing: IconButton(
              tooltip: 'เปิดบริการ',
              onPressed: () => openOtherService(row),
              icon: const Icon(Icons.arrow_forward_outlined),
              color: intranetUiTokens.primaryColor,
            ),
          ),
        ),
      ],
    ),
  );

  Future<void> openOtherService(Map<String, dynamic> row) =>
      openContentLink(_IntranetPageState.textOf(row, 'link', ''));

  Future<void> openContentLink(String value) async {
    final parsed = Uri.tryParse(value);
    if (parsed == null || value.isEmpty) {
      showIntranetMessage(
        context,
        message: 'ลิงก์บริการไม่ถูกต้อง',
        error: true,
      );
      return;
    }
    final uri = parsed.hasScheme ? parsed : Uri.base.resolveUri(parsed);
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      showIntranetMessage(
        context,
        message: 'เปิดบริการไม่ได้ กรุณาตรวจสอบ Link หรือติดต่อผู้ดูแลระบบ',
        error: true,
      );
    }
  }

  Widget feedPanel(
    List<Map<String, dynamic>> items,
    Map<String, dynamic> features,
  ) {
    final slider = features['newsDisplayMode'] == 'SLIDER';
    final news = items.where((row) => row['type'] == 'NEWS').toList();
    final remaining = slider
        ? items.where((row) => row['type'] != 'NEWS').toList()
        : items;
    return LaooSurfaceCard(
      tokens: intranetUiTokens,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('เรื่องล่าสุด', style: intranetUiTokens.sectionStyle),
          const SizedBox(height: 12),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('ยังไม่มีเนื้อหาที่เผยแพร่')),
            )
          else ...[
            if (slider && news.isNotEmpty)
              _NewsSlider(items: news, onOpen: openContentLink),
            ...remaining.map(
              (row) => Builder(
                builder: (context) {
                  final content = Padding(
                    padding: EdgeInsets.all(row['type'] == 'NEWS' ? 12 : 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: intranetUiTokens.primaryColor.withValues(
                              alpha: .10,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Icon(
                            typeIcon(_IntranetPageState.textOf(row, 'type')),
                            color: intranetUiTokens.primaryColor,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  if (row['pinned'] == true) ...[
                                    Icon(
                                      Icons.push_pin_outlined,
                                      size: 16,
                                      color: intranetUiTokens.primaryColor,
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                  Expanded(
                                    child: Text(
                                      _IntranetPageState.textOf(row, 'title'),
                                      style: intranetUiTokens.sectionStyle,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              if (row['imageData'] != null) ...[
                                Image.memory(
                                  base64Decode(row['imageData'].toString()),
                                  height: 160,
                                  fit: BoxFit.contain,
                                ),
                                const SizedBox(height: 8),
                              ],
                              Text(
                                _IntranetPageState.textOf(row, 'summary', ''),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _IntranetPageState.typeLabel(
                                      _IntranetPageState.textOf(row, 'type'),
                                    ) +
                                    ' • ' +
                                    _IntranetPageState.dateOf(row['publishAt']),
                                style: intranetUiTokens.tableStyle,
                              ),
                              if (row['type'] == 'VIDEO') ...[
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    try {
                                      final grant = await api.post('/api/company/intranet/contents/${_IntranetPageState.idOf(row)}/video-playback');
                                      if (grant is! Map || grant['url'] is! String) throw StateError('ไม่พบคลิป');
                                      await openVideoUrl(grant['url'] as String);
                                    } catch (_) {
                                      if (context.mounted) showIntranetMessage(context, message: 'ไม่สามารถเปิดคลิปได้ กรุณาตรวจสอบไฟล์และสิทธิ์', error: true);
                                    }
                                  },
                                  icon: const Icon(Icons.play_circle_outline),
                                  label: const Text('เล่นคลิป MP4'),
                                ),
                              ],
                              if (_IntranetPageState.textOf(
                                row,
                                'sourceUrl',
                                '',
                              ).isNotEmpty) ...[
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: () => openContentLink(
                                    _IntranetPageState.textOf(row, 'sourceUrl'),
                                  ),
                                  icon: const Icon(Icons.open_in_new_outlined),
                                  label: Text(
                                    _IntranetPageState.textOf(row, 'type') ==
                                            'VIDEO'
                                        ? 'เปิดวิดีโอ'
                                        : 'เปิดรายละเอียด',
                                  ),
                                ),
                              ],
                              if (row['type'] == 'ACTIVITY') ...[
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: () => showDialog<void>(
                                    context: context,
                                    builder: (_) => _PublishedAlbumDialog(
                                      api: api,
                                      contentId: _IntranetPageState.idOf(row),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.photo_library_outlined,
                                  ),
                                  label: const Text('ดูอัลบั้ม'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                  return row['type'] == 'NEWS' ? Card(child: content) : content;
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget requiredPanel(List<Map<String, dynamic>> rows) => LaooSurfaceCard(
    tokens: intranetUiTokens,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              Icons.fact_check_outlined,
              color: intranetUiTokens.primaryColor,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'รายการที่ต้องรับทราบ',
                style: intranetUiTokens.sectionStyle,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (rows.isEmpty)
          const Text('ไม่มีรายการค้างรับทราบ')
        else
          ...rows.map(
            (row) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_IntranetPageState.textOf(row, 'title')),
                  const SizedBox(height: 6),
                  FilledButton.tonalIcon(
                    onPressed: () => run(
                      () => api.post(
                        '/api/company/intranet/home/' +
                            _IntranetPageState.idOf(row).toString() +
                            '/receipt',
                        body: {'acknowledge': true},
                      ),
                      'บันทึกการรับทราบแล้ว',
                    ),
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text('รับทราบ'),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  Widget reportsView(Map<String, dynamic> data) {
    final summaries = _IntranetPageState.rowsOf(data['summary']);
    final summary = summaries.isEmpty ? <String, dynamic>{} : summaries.first;
    final items = _IntranetPageState.rowsOf(data['items']);
    final history = _IntranetPageState.rowsOf(data['history']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        caption(),
        SizedBox(height: intranetUiTokens.sectionSpacing),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: intranetUiTokens.sectionSpacing,
                  runSpacing: intranetUiTokens.sectionSpacing,
                  children: [
                    metric(
                      'เนื้อหาทั้งหมด',
                      _IntranetPageState.intOf(summary['totalContent']),
                      Icons.article_outlined,
                    ),
                    metric(
                      'เผยแพร่แล้ว',
                      _IntranetPageState.intOf(summary['publishedContent']),
                      Icons.public_outlined,
                    ),
                    metric(
                      'รออนุมัติ',
                      _IntranetPageState.intOf(summary['pendingContent']),
                      Icons.hourglass_top_outlined,
                    ),
                    metric(
                      'ต้องรับทราบ',
                      _IntranetPageState.intOf(
                        summary['acknowledgementContent'],
                      ),
                      Icons.fact_check_outlined,
                    ),
                  ],
                ),
                SizedBox(height: intranetUiTokens.sectionSpacing),
                LaooSurfaceCard(
                  tokens: intranetUiTokens,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'สถิติการอ่านและรับทราบ',
                        style: intranetUiTokens.sectionStyle,
                      ),
                      const SizedBox(height: 12),
                      if (items.isEmpty)
                        const Text('ยังไม่มีข้อมูล')
                      else
                        ...items.map(
                          (row) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              _IntranetPageState.textOf(row, 'title'),
                            ),
                            subtitle: Text(
                              _IntranetPageState.textOf(row, 'code') +
                                  ' • ' +
                                  _IntranetPageState.statusLabel(
                                    _IntranetPageState.textOf(row, 'status'),
                                  ),
                            ),
                            trailing: Text(
                              'อ่าน ' +
                                  _IntranetPageState.intOf(
                                    row['readCount'],
                                  ).toString() +
                                  ' / รับทราบ ' +
                                  _IntranetPageState.intOf(
                                    row['acknowledgedCount'],
                                  ).toString(),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(height: intranetUiTokens.sectionSpacing),
                LaooSurfaceCard(
                  tokens: intranetUiTokens,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'ประวัติการอนุมัติ',
                        style: intranetUiTokens.sectionStyle,
                      ),
                      const SizedBox(height: 12),
                      if (history.isEmpty)
                        const Text('ยังไม่มีประวัติ')
                      else
                        ...history.map(
                          (row) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.history,
                              color: intranetUiTokens.primaryColor,
                            ),
                            title: Text(
                              _IntranetPageState.textOf(row, 'title'),
                            ),
                            subtitle: Text(
                              _IntranetPageState.textOf(row, 'action') +
                                  ' • ' +
                                  _IntranetPageState.dateOf(row['actionAt']) +
                                  '\n' +
                                  _IntranetPageState.textOf(row, 'reason', ''),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget metric(String label, int value, IconData icon) => SizedBox(
    width: 230,
    child: LaooSurfaceCard(
      tokens: intranetUiTokens,
      child: Row(
        children: [
          Icon(icon, size: 32, color: intranetUiTokens.primaryColor),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value.toString(), style: intranetUiTokens.captionStyle),
              Text(label),
            ],
          ),
        ],
      ),
    ),
  );

  IconData typeIcon(String value) {
    if (value == 'ANNOUNCEMENT') return Icons.campaign_outlined;
    if (value == 'ACTIVITY') return Icons.event_outlined;
    if (value == 'HOLIDAY') return Icons.event_available_outlined;
    if (value == 'VIDEO') return Icons.play_circle_outline;
    if (value == 'DOCUMENT') return Icons.description_outlined;
    return Icons.newspaper_outlined;
  }
}

class _NewsSlider extends StatefulWidget {
  const _NewsSlider({required this.items, required this.onOpen});
  final List<Map<String, dynamic>> items;
  final Future<void> Function(String) onOpen;
  @override
  State<_NewsSlider> createState() => _NewsSliderState();
}

class _NewsSliderState extends State<_NewsSlider> {
  final PageController controller = PageController();
  int page = 0;
  @override
  void didUpdateWidget(covariant _NewsSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (page >= widget.items.length) page = 0;
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(
        height: 300,
        child: PageView.builder(
          controller: controller,
          itemCount: widget.items.length,
          onPageChanged: (value) => setState(() => page = value),
          itemBuilder: (context, index) {
            final item = widget.items[index];
            final image = item['imageData']?.toString();
            final link = _IntranetPageState.textOf(item, 'sourceUrl', '');
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: image == null || image.isEmpty
                          ? Center(
                              child: Icon(
                                Icons.image_outlined,
                                size: 48,
                                color: intranetUiTokens.primaryColor,
                              ),
                            )
                          : Image.memory(
                              base64Decode(image),
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) =>
                                  const Center(child: Text('แสดงรูปภาพไม่ได้')),
                            ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _IntranetPageState.textOf(item, 'title'),
                      style: intranetUiTokens.sectionStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      _IntranetPageState.textOf(item, 'summary', ''),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (link.isNotEmpty)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => widget.onOpen(link),
                          icon: const Icon(Icons.open_in_new),
                          label: const Text('เปิดรายละเอียด'),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
      if (widget.items.length > 1)
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: 'ก่อนหน้า',
              onPressed: page > 0
                  ? () => controller.previousPage(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeInOut,
                    )
                  : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Text('${page + 1} / ${widget.items.length}'),
            IconButton(
              tooltip: 'ถัดไป',
              onPressed: page < widget.items.length - 1
                  ? () => controller.nextPage(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeInOut,
                    )
                  : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
    ],
  );
}

class _PublishedAlbumDialog extends StatefulWidget {
  const _PublishedAlbumDialog({required this.api, required this.contentId});
  final JsonApiClient api;
  final int contentId;
  @override
  State<_PublishedAlbumDialog> createState() => _PublishedAlbumDialogState();
}

class _PublishedAlbumDialogState extends State<_PublishedAlbumDialog> {
  late Future<List<Map<String, dynamic>>> images;
  @override
  void initState() {
    super.initState();
    images = load();
  }

  Future<List<Map<String, dynamic>>> load() async {
    final result = await widget.api.get(
      '/api/company/intranet/home/${widget.contentId}/album',
    );
    return _IntranetPageState.rowsOf(result is Map ? result['items'] : null);
  }

  Future<Uint8List> loadImage(int id) async {
    final data = await widget.api.get(
      '/api/company/intranet/home/${widget.contentId}/album/$id',
    );
    if (data is! Map || data['imageData'] == null) {
      throw StateError('โหลดรูปไม่ได้');
    }
    return base64Decode(data['imageData'].toString());
  }

  @override
  Widget build(BuildContext context) => LaooActionDialog(
    tokens: intranetUiTokens,
    width: 720,
    maxWidth: 720,
    icon: Icons.photo_library_outlined,
    title: 'อัลบั้มกิจกรรม',
    content: FutureBuilder<List<Map<String, dynamic>>>(
      future: images,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return const Text('โหลดอัลบั้มไม่สำเร็จ กรุณาปิดและลองใหม่');
        }
        final rows = snapshot.data ?? [];
        if (rows.isEmpty) return const Text('ยังไม่มีรูปภาพในอัลบั้ม');
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final row in rows)
              SizedBox(
                width: 145,
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: FutureBuilder<Uint8List>(
                    future: loadImage(_IntranetPageState.idOf(row)),
                    builder: (context, image) {
                      if (image.hasError) {
                        return const SizedBox(
                          height: 120,
                          child: Center(child: Text('โหลดรูปไม่สำเร็จ')),
                        );
                      }
                      if (!image.hasData) {
                        return const SizedBox(
                          height: 120,
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      return InkWell(
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (zoomContext) => Dialog(
                            child: SizedBox(
                              width: 720,
                              height: 600,
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: InteractiveViewer(
                                      minScale: .5,
                                      maxScale: 5,
                                      child: Center(
                                        child: Image.memory(
                                          image.data!,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    right: 4,
                                    top: 4,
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
                        child: SizedBox(
                          height: 120,
                          child: Image.memory(
                            image.data!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const Center(child: Text('แสดงรูปไม่ได้')),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
          ],
        );
      },
    ),
    actions: [
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('ปิด'),
      ),
    ],
  );
}
