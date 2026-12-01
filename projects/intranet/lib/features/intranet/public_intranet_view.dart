import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'package:url_launcher/url_launcher.dart';
import 'intranet_public_grid.dart';
import 'intranet_greeting_ratio.dart';
import 'intranet_greeting_stickers.dart';
import 'intranet_greeting_messages.dart';
import 'inline_video_stub.dart' if (dart.library.html) 'inline_video_web.dart';
import 'intranet_template_runtime_stub.dart'
    if (dart.library.html) 'intranet_template_runtime_web.dart';

/// Presentation shared by the public homepage and the unpublished preview.
class PublicIntranetView extends StatelessWidget {
  const PublicIntranetView({
    super.key,
    required this.data,
    this.onLogin,
    this.loginBuilder,
    this.topLoginBuilder,
    this.api,
    this.preview = false,
  });
  final Map<String, dynamic> data;
  final VoidCallback? onLogin;
  final WidgetBuilder? loginBuilder;
  final WidgetBuilder? topLoginBuilder;
  final JsonApiClient? api;
  final bool preview;

  @override
  Widget build(BuildContext context) {
    final brand = data['brand'] is Map
        ? Map<String, dynamic>.from(data['brand'] as Map)
        : <String, dynamic>{};
    final version = (brand['version'] as String?)?.trim();
    Uint8List? logo;
    try {
      final layoutSettings = data['layout'] is Map
          ? (data['layout'] as Map)['settings']
          : null;
      final encoded =
          layoutSettings is Map &&
              (layoutSettings['logoBase64'] as String?)?.isNotEmpty == true
          ? layoutSettings['logoBase64']
          : brand['logoBase64'];
      if (encoded is String && encoded.isNotEmpty) logo = base64Decode(encoded);
    } on FormatException {
      logo = null;
    }
    final layout = data['layout'] is Map
        ? Map<String, dynamic>.from(data['layout'] as Map)
        : null;
    final settings = layout?['settings'] is Map
        ? Map<String, dynamic>.from(layout!['settings'] as Map)
        : null;
    final configuredTitle = (settings?['brandText'] as String?)?.trim();
    final title = configuredTitle != null && configuredTitle.isNotEmpty
        ? configuredTitle
        : (brand['title'] as String?)?.trim();
    final showTopBar = settings?['showTopBar'] != false;
    final blocks =
        (layout?['blocks'] is List ? layout!['blocks'] as List : const [])
            .whereType<Map>()
            .map((x) => Map<String, dynamic>.from(x))
            .toList();
    final topLogin = settings != null
        ? showTopBar
        : blocks.any((b) => b['type'] == 'LOGIN' && b['position'] == 'TOP');
    final topText = (settings?['topText'] as String?)?.trim() ?? '';
    final topTextWidth = topText.isEmpty
        ? 0.0
        : (MediaQuery.sizeOf(context).width * .18).clamp(0.0, 220.0);
    final gridBlocks = blocks
        .where((b) => !(b['type'] == 'LOGIN' && b['position'] == 'TOP'))
        .toList();
    final activities =
        (data['activities'] is List ? data['activities'] as List : const [])
            .whereType<Map>()
            .toList();
    final allActivities =
        (data['allActivities'] is List ? data['allActivities'] as List : activities)
            .whereType<Map>()
            .toList();
    final services =
        (data['services'] is List ? data['services'] as List : const [])
            .whereType<Map>()
            .toList();
    final videos = (data['videos'] is List ? data['videos'] as List : const [])
        .whereType<Map>()
        .toList();
    final celebrations =
        (data['celebrations'] is List ? data['celebrations'] as List : const [])
            .whereType<Map>()
            .toList();
    final celebrationLayouts = data['celebrationLayouts'] is Map
        ? Map<String, dynamic>.from(data['celebrationLayouts'] as Map)
        : <String, dynamic>{};
    final news = (data['news'] is List ? data['news'] as List : const [])
        .whereType<Map>()
        .toList();
    final announcements =
        (data['announcements'] is List
                ? data['announcements'] as List
                : const [])
            .whereType<Map>()
            .toList();
    final documents =
        (data['documents'] is List ? data['documents'] as List : const [])
            .whereType<Map>()
            .toList();
    final holidays =
        (data['holidays'] is List ? data['holidays'] as List : const [])
            .whereType<Map>()
            .toList();
    Widget loginButtonTheme(Widget child) {
      if (settings == null) return child;
      final base = Theme.of(context);
      final background = _headerColor(
        settings['buttonColor'],
        base.colorScheme.primary,
      );
      final foreground = _headerColor(
        settings['buttonTextColor'],
        base.colorScheme.onPrimary,
      );
      return Theme(
        data: base.copyWith(
          colorScheme: base.colorScheme.copyWith(
            primary: background,
            onPrimary: foreground,
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              backgroundColor: background,
              foregroundColor: foreground,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              backgroundColor: background,
              foregroundColor: foreground,
            ),
          ),
          textButtonTheme: TextButtonThemeData(
            style: TextButton.styleFrom(
              backgroundColor: background,
              foregroundColor: foreground,
            ),
          ),
        ),
        child: child,
      );
    }

    Widget block(Map<String, dynamic> b) => Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (b['headerEnabled'] == true) IntranetCardHeader(block: b),
          Padding(
            padding: b['type'] == 'BIRTHDAY' || b['type'] == 'WELCOME'
                ? const EdgeInsets.fromLTRB(16, 8, 16, 16)
                : const EdgeInsets.all(16),
            child: b['type'] == 'NEWS'
                ? _NewsBlock(
                    items: news,
                    slider: b['mode'] == 'SLIDER',
                    imageOnly: true,
                    showTextOverlay: b['showTextOverlay'] == true,
                    height: ((b['height'] as num?)?.toDouble() ?? 280).clamp(
                      100,
                      800,
                    ),
                  )
                : b['type'] == 'ANNOUNCEMENT'
                ? _NewsBlock(
                    items: announcements,
                    slider: false,
                    listItems: b['mode'] != 'CARD',
                    emptyText: 'ยังไม่มีประกาศที่เปิดเผย',
                  )
                : b['type'] == 'DOCUMENT'
                ? _PublicDocumentsBlock(
                    items: documents,
                    cards: b['mode'] == 'CARD',
                  )
                : b['type'] == 'ACTIVITY'
                ? _ActivityBlock(items: activities, api: api, preview: preview)
                : b['type'] == 'SERVICES'
                ? _PublicServicesBlock(
                    items: services,
                    cards: b['mode'] == 'CARD',
                  )
                : b['type'] == 'VIDEO'
                ? _PublicVideosBlock(
                    items: videos,
                    preview: preview,
                    slider: b['mode'] == 'SLIDER',
                  )
                : b['type'] == 'BIRTHDAY' || b['type'] == 'WELCOME'
                ? _PublicCelebrationBlock(
                    type: b['type'] as String,
                    items: celebrations,
                    layouts: celebrationLayouts,
                    api: api,
                    preview: preview,
                  )
                : b['type'] == 'HOLIDAYS'
                ? _HolidayBlock(items: holidays, cards: b['mode'] == 'CARD')
                : b['type'] == 'LOGIN'
                ? loginButtonTheme(
                    loginBuilder?.call(context) ??
                        (preview
                            ? const _LoginPreview()
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'เข้าสู่ระบบ',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleLarge,
                                  ),
                                  const SizedBox(height: 8),
                                  FilledButton.icon(
                                    onPressed: onLogin,
                                    icon: const Icon(Icons.login),
                                    label: const Text('เข้าสู่ระบบ'),
                                  ),
                                ],
                              )),
                  )
                : b['type'] == 'CENTRAL'
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('ยังไม่มีเมนูส่วนกลางที่กำหนดให้แสดง'),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
    final baseTheme = Theme.of(context);
    final pageBackground = _headerColor(
      settings?['backgroundColor'],
      baseTheme.scaffoldBackgroundColor,
    );
    final pageText = _headerColor(
      settings?['textColor'],
      baseTheme.colorScheme.onSurface,
    );
    final pageTheme = settings == null
        ? baseTheme
        : baseTheme.copyWith(
            scaffoldBackgroundColor: pageBackground,
            colorScheme: baseTheme.colorScheme.copyWith(onSurface: pageText),
            textTheme: baseTheme.textTheme.apply(
              bodyColor: pageText,
              displayColor: pageText,
            ),
          );
    if (layout?['templateMode'] == 'HTML' && layout?['templateSelection'] is Map) {
      final selection = Map<String, dynamic>.from(layout!['templateSelection'] as Map);
      final bindings = selection['bindings'] is Map
          ? (selection['bindings'] as Map).map((key, value) => MapEntry(key.toString(), value.toString()))
          : <String, String>{};
      final visible = selection['visibleSections'] is List
          ? (selection['visibleSections'] as List).whereType<String>().toSet()
          : <String>{};
      if (selection['bindings'] == null && visible.isEmpty && layout!['blocks'] is List) {
        visible.addAll((layout!['blocks'] as List).whereType<Map>().map((b) => b['type']).whereType<String>());
      }
      final templateHtml = data['templateHtml'];
      if (templateHtml is! String) {
        return const Scaffold(body: Center(child: Text('ไม่พบไฟล์ต้นแบบที่เผยแพร่')));
      }
      final publicData = Map<String, dynamic>.from(data)
        ..remove('templateHtml')
        ..remove('layout')
        ..['templateSlot'] = (selection['slot'] as num?)?.toInt()
        ..['templateBrand'] = {
          'text': title,
          'logoBase64': settings?['logoBase64'] ?? brand['logoBase64'],
          'logoWidth': settings?['logoWidth'],
          'logoHeight': settings?['logoHeight'],
          'footerLogoWidth': settings?['footerLogoWidth'],
          'footerLogoHeight': settings?['footerLogoHeight'],
          'footerText': settings?['topText'],
          'websiteUrl': brand['websiteUrl'],
          'facebookUrl': brand['facebookUrl'],
          'youtubeUrl': brand['youtubeUrl'],
        };
      Future<void> openEmployeeGreeting(BuildContext context, Object? itemId, String eventType) async {
        if (itemId is! Map || api == null || preview) return;
        final matching = celebrations.where((item) => item['type'] == eventType && '${item['employeeId']}' == '${itemId['employeeId']}' && '${item['companyId']}' == '${itemId['companyId']}' && '${item['eventDate']}' == '${itemId['eventDate']}');
        if (matching.isNotEmpty) {
          await showDialog<void>(context: context, builder: (dialog) => Dialog(
            child: _PublicGreetingActions(api: api!, item: matching.first, openMessages: true),
          ));
        }
      }
      return Scaffold(body: IntranetTemplateRuntime(
        html: templateHtml, data: publicData, bindings: bindings, visible: visible,
        onAction: (type, itemId) async {
          if (type == 'LOGIN') { onLogin?.call(); return; }
          if (type == 'VIDEO') { await _showPublicVideos(context, videos, preview); return; }
          if (type == 'BIRTHDAY_GREETING' || type == 'WELCOME_GREETING') {
            await openEmployeeGreeting(context, itemId, type == 'WELCOME_GREETING' ? 'WELCOME' : 'BIRTHDAY');
            return;
          }
          if (type == 'WELCOME') return;
          if (type == 'BIRTHDAY') {
            await showDialog<void>(context: context, builder: (dialog) => Dialog(
              child: SizedBox(width: 1100, height: 700, child: Column(children: [
                Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: Row(children: [
                  const Expanded(child: Text('วันเกิดทั้งหมด')),
                  IconButton(onPressed: () => Navigator.pop(dialog), icon: const Icon(Icons.close), tooltip: 'ปิด'),
                ])),
                const Divider(height: 1),
                Expanded(child: IntranetTemplateRuntime(
                  html: templateHtml,
                  data: {...publicData, 'birthdayPopup': true},
                  bindings: bindings,
                  visible: const {'BIRTHDAY'},
                  onAction: (action, id) async {
                    if (action == 'BIRTHDAY_GREETING') await openEmployeeGreeting(dialog, id, 'BIRTHDAY');
                  },
                )),
              ])),
            ));
            return;
          }
          if (type == 'NEWS' && itemId != null) {
            final matches = news.where((item) => '${item['id']}' == '$itemId');
            if (matches.isEmpty) return;
            final item = matches.first;
            final body = '${item['body'] ?? ''}'.trim();
            final detail = body.isNotEmpty ? body : '${item['summary'] ?? ''}'.trim();
            if (detail.isEmpty) return;
            await showDialog<void>(
              context: context,
              builder: (dialog) => Dialog(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600, maxHeight: 600),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Padding(padding: const EdgeInsets.all(16), child: Text('${item['title'] ?? ''}', style: Theme.of(dialog).textTheme.titleLarge)),
                    const Divider(height: 1),
                    Flexible(child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: Text(detail))),
                    const Divider(height: 1),
                    Padding(padding: const EdgeInsets.all(12), child: Align(alignment: Alignment.centerRight, child: OutlinedButton(onPressed: () => Navigator.pop(dialog), child: const Text('ปิด')))),
                  ]),
                ),
              ),
            );
            return;
          }
          if (type == 'ACTIVITY' && itemId != null) {
            final matches = activities.where((item) => '${item['id']}' == '$itemId');
            if (matches.isNotEmpty && api != null) {
              await _ActivityBlock(items: activities, api: api, preview: preview).openAlbum(context, matches.first);
            }
            return;
          }
          if (type == 'ACTIVITY') {
            await _showActivityGallery(context, allActivities, api, preview);
            return;
          }
          final entries = blocks.where((entry) => entry['type'] == type);
          if (entries.isEmpty) return;
          await showDialog<void>(context: context, builder: (dialog) => Dialog(
            child: SizedBox(width: 800, child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(padding: const EdgeInsets.all(12), child: Row(children: [
                const Expanded(child: Text('รายละเอียด', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
                IconButton(onPressed: () => Navigator.pop(dialog), icon: const Icon(Icons.close)),
              ])),
              const Divider(height: 1),
              Flexible(child: SingleChildScrollView(child: block(entries.first))),
            ])),
          ));
        },
      ));
    }
    if (layout?['templateMode'] == 'TEMPLATE' && layout?['templateSelection'] is Map) {
      return _ReferenceIntranetPage(
        title: title == null || title.isEmpty ? 'Intranet' : title,
        logo: logo,
        logoWidth: (settings?['logoWidth'] as num?)?.toDouble(),
        logoHeight: (settings?['logoHeight'] as num?)?.toDouble(),
        blocks: blocks,
        blockBuilder: block,
        login: onLogin,
        loginBuilder: loginBuilder,
        preview: preview,
      );
    }
    return Theme(
      data: pageTheme,
      child: Scaffold(
        appBar: !showTopBar
            ? null
            : AppBar(
                toolbarHeight:
                    ((settings?['topBarHeight'] as num?)?.toDouble() ?? 64)
                        .clamp(56, 240),
                backgroundColor: _headerColor(
                  settings?['topBackgroundColor'],
                  baseTheme.appBarTheme.backgroundColor ??
                      baseTheme.colorScheme.surface,
                ),
                title: Row(
                  children: [
                    if (logo != null)
                      Image.memory(
                        logo,
                        width: (settings?['logoWidth'] as num?)?.toDouble() ?? 40,
                        height: (settings?['logoHeight'] as num?)?.toDouble() ?? 40,
                        fit: BoxFit.contain,
                        semanticLabel: 'โลโก้บริษัท',
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.business_outlined, size: 40),
                      )
                    else
                      const Icon(Icons.business_outlined, size: 40),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            title == null || title.isEmpty ? 'Intranet' : title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: settings == null
                                  ? baseTheme.colorScheme.primary
                                  : _headerColor(
                                      settings['topTextColor'],
                                      pageText,
                                    ),
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (version != null && version.isNotEmpty)
                            Text(
                              'Version $version',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: baseTheme.textTheme.labelSmall?.copyWith(
                                color: settings == null
                                    ? null
                                    : _headerColor(
                                        settings['topTextColor'],
                                        pageText,
                                      ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                actions: [
                  if (topText.isNotEmpty)
                    SizedBox(
                      width: topTextWidth,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Text(
                            topText,
                            maxLines: 1,
                            textAlign: TextAlign.right,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize:
                                  ((settings?['topTextSize'] as num?)
                                              ?.toDouble() ??
                                          14)
                                      .clamp(10, 72),
                              color: _headerColor(
                                settings?['topTextColor'],
                                pageText,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (topLogin)
                    SizedBox(
                      width:
                          (MediaQuery.sizeOf(context).width -
                                  170 -
                                  topTextWidth)
                              .clamp(100.0, 580.0),
                      child: Padding(
                        padding: const EdgeInsets.only(right: 20),
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: loginButtonTheme(
                            topLoginBuilder?.call(context) ??
                                const _TopLoginPreview(),
                          ),
                        ),
                      ),
                    )
                  else if (onLogin != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: FilledButton.icon(
                        onPressed: onLogin,
                        icon: const Icon(Icons.login),
                        label: const Text('เข้าสู่ระบบ'),
                      ),
                    ),
                ],
              ),
        body: layout == null
            ? Center(
                child: Text(
                  data['error'] == true
                      ? 'โหลดหน้า Intranet ไม่สำเร็จ'
                      : 'กำลังพัฒนา',
                ),
              )
            : LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (settings?['showMessage'] == true) ...[
                        _PublicMessageBanner(lines: settings?['messageLines']),
                        const SizedBox(height: 12),
                      ],
                      IntranetPublicGrid(
                        blocks: gridBlocks,
                        builder: (_, b) => block(b),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

/// Flutter implementation of the first uploaded visual reference.
class _ReferenceIntranetPage extends StatelessWidget {
  const _ReferenceIntranetPage({required this.title, required this.logo, this.logoWidth, this.logoHeight,
    required this.blocks, required this.blockBuilder, required this.login,
    required this.loginBuilder, required this.preview});
  final String title;
  final Uint8List? logo;
  final double? logoWidth, logoHeight;
  final List<Map<String, dynamic>> blocks;
  final Widget Function(Map<String, dynamic>) blockBuilder;
  final VoidCallback? login;
  final WidgetBuilder? loginBuilder;
  final bool preview;
  static const yellow = Color(0xffffe17c);
  static const ink = Color(0xff171e19);
  static const sage = Color(0xffb7c6c2);
  static const labels = {
    'NEWS': 'ข่าวสาร', 'ANNOUNCEMENT': 'ประกาศ', 'DOCUMENT': 'เอกสาร',
    'ACTIVITY': 'กิจกรรม', 'HOLIDAYS': 'วันหยุด', 'SERVICES': 'บริการอื่น',
    'VIDEO': 'วิดีโอ', 'BIRTHDAY': 'อวยพรวันเกิด', 'WELCOME': 'ต้อนรับพนักงานใหม่',
  };

  @override
  Widget build(BuildContext context) {
    final byType = {for (final b in blocks) b['type']: b};
    Widget section(String type, {Color color = Colors.white}) {
      final entry = byType[type];
      if (entry == null) return const SizedBox.shrink();
      return Container(
        width: double.infinity,
        decoration: BoxDecoration(color: color, border: const Border(bottom: BorderSide(color: ink, width: 2))),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(labels[type] ?? '', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: ink)),
            const SizedBox(height: 12),
            blockBuilder(entry),
          ]),
        )),
      );
    }
    Widget newsHero() {
      final entry = byType['NEWS'];
      if (entry == null) return const SizedBox.shrink();
      return Container(
        width: double.infinity,
        decoration: const BoxDecoration(color: yellow, border: Border(bottom: BorderSide(color: ink, width: 2))),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
        child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1280),
          child: LayoutBuilder(builder: (context, constraints) {
            final heading = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title.toUpperCase(), style: const TextStyle(color: ink, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              const Text('ข่าวสารและความเคลื่อนไหว', style: TextStyle(color: ink, fontSize: 32, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              const Text('ติดตามข้อมูลล่าสุดขององค์กร', style: TextStyle(color: ink, fontSize: 16)),
            ]);
            if (constraints.maxWidth < 760) {
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [heading, const SizedBox(height: 20), blockBuilder(entry)]);
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Expanded(child: heading), const SizedBox(width: 24), Expanded(flex: 2, child: blockBuilder(entry)),
            ]);
          }),
        )),
      );
    }
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: yellow,
        title: Row(children: [
          if (logo != null) Image.memory(logo!, width: logoWidth ?? 36, height: logoHeight ?? 36, fit: BoxFit.contain)
          else const Icon(Icons.business_outlined, color: ink),
          const SizedBox(width: 10),
          Expanded(child: Text(title, overflow: TextOverflow.ellipsis, style: const TextStyle(color: ink, fontWeight: FontWeight.w800))),
        ]),
        actions: [if (byType.containsKey('LOGIN')) Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: FilledButton(onPressed: login, style: FilledButton.styleFrom(backgroundColor: ink, foregroundColor: Colors.white), child: const Text('เข้าสู่ระบบ')),
        )],
      ),
      body: SingleChildScrollView(child: Column(children: [
        newsHero(),
        section('ANNOUNCEMENT'),
        section('VIDEO', color: sage),
        section('ACTIVITY', color: yellow),
        section('HOLIDAYS'),
        section('BIRTHDAY', color: sage),
        section('WELCOME'),
        section('DOCUMENT', color: sage),
        section('SERVICES', color: yellow),
      ])),
    );
  }
}

class _PublicMessageBanner extends StatelessWidget {
  const _PublicMessageBanner({required this.lines});
  final dynamic lines;
  @override
  Widget build(BuildContext context) {
    final entries = lines is List
        ? (lines as List).whereType<Map>().take(3).toList()
        : <Map>[];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final entry in entries)
            if ('${entry['text'] ?? ''}'.isNotEmpty)
              Text(
                '${entry['text']}',
                style: TextStyle(
                  fontSize: ((entry['size'] as num?)?.toDouble() ?? 15).clamp(
                    10,
                    72,
                  ),
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
        ],
      ),
    );
  }
}

class IntranetCardHeader extends StatelessWidget {
  const IntranetCardHeader({super.key, required this.block});
  final Map<String, dynamic> block;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: _headerColor(
      block['headerBackground'],
      Theme.of(context).colorScheme.primary,
    ),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: Text(
      (block['headerText'] as String?)?.trim().isNotEmpty == true
          ? (block['headerText'] as String).trim()
          : _blockTitle(block['type']),
      style: TextStyle(
        color: _headerColor(block['headerForeground'], Colors.white),
        fontWeight: FontWeight.bold,
      ),
    ),
  );
}

Color _headerColor(dynamic value, Color fallback) {
  if (value is! String || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) {
    return fallback;
  }
  return Color(0xFF000000 | int.parse(value.substring(1), radix: 16));
}

String _blockTitle(dynamic type) => switch (type) {
  'NEWS' => 'ข่าวสาร',
  'ANNOUNCEMENT' => 'ประกาศ',
  'DOCUMENT' => 'เอกสาร',
  'ACTIVITY' => 'กิจกรรม',
  'HOLIDAYS' => 'วันหยุดประจำปี',
  'SERVICES' => 'บริการอื่น',
  'BIRTHDAY' => 'วันเกิด',
  'WELCOME' => 'พนักงานใหม่',
  'VIDEO' => 'วิดีโอ',
  'CENTRAL' => 'เมนูส่วนกลาง',
  'LOGIN' => 'เข้าสู่ระบบ',
  _ => '',
};

class _TopLoginPreview extends StatelessWidget {
  const _TopLoginPreview();
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        const SizedBox(
          width: 130,
          child: TextField(
            enabled: false,
            decoration: InputDecoration(
              hintText: 'ชื่อผู้ใช้งาน',
              isDense: true,
              constraints: BoxConstraints(minHeight: 48),
              prefixIcon: Icon(Icons.person_outline, size: 20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(4)),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        const SizedBox(
          width: 130,
          child: TextField(
            enabled: false,
            obscureText: true,
            decoration: InputDecoration(
              hintText: 'รหัสผ่าน',
              isDense: true,
              constraints: BoxConstraints(minHeight: 48),
              prefixIcon: Icon(Icons.lock_outline, size: 20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(4)),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 48,
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 48),
              fixedSize: const Size.fromHeight(48),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            onPressed: () {},
            child: const Text('เข้าสู่ระบบ'),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 48,
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 48),
              fixedSize: const Size.fromHeight(48),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            onPressed: () {},
            child: const Text('ลืมรหัส'),
          ),
        ),
      ],
    ),
  );
}

class _LoginPreview extends StatelessWidget {
  const _LoginPreview();
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 400),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('เข้าสู่ระบบ', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        const TextField(
          enabled: false,
          decoration: InputDecoration(
            labelText: 'ชื่อผู้ใช้งาน *',
            prefixIcon: Icon(Icons.person_outline),
          ),
        ),
        const SizedBox(height: 12),
        const TextField(
          enabled: false,
          obscureText: true,
          decoration: InputDecoration(
            labelText: 'รหัสผ่าน *',
            prefixIcon: Icon(Icons.lock_outline),
          ),
        ),
        const SizedBox(height: 12),
        const FilledButton(onPressed: null, child: Text('เข้าสู่ระบบ')),
      ],
    ),
  );
}

class _NewsBlock extends StatelessWidget {
  const _NewsBlock({
    required this.items,
    required this.slider,
    this.listItems = false,
    this.emptyText = 'ยังไม่มีข่าวที่เปิดเผย',
    this.imageOnly = false,
    this.height = 280,
    this.showTextOverlay = false,
  });
  final List<Map> items;
  final bool slider;
  final bool imageOnly;
  final double height;
  final bool showTextOverlay;
  final bool listItems;
  final String emptyText;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (items.isEmpty)
        Text(emptyText)
      else if (slider)
        _NewsSlider(
          items: items,
          height: height,
          imageOnly: imageOnly,
          showTextOverlay: showTextOverlay,
        )
      else if (listItems)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var index = 0; index < items.length; index++) ...[
              if (index > 0) const Divider(height: 1, thickness: .6),
              _NewsCard(item: items[index]),
            ],
          ],
        )
      else
        LayoutBuilder(
          builder: (context, constraints) => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in items)
                SizedBox(
                  width: constraints.maxWidth < 280
                      ? constraints.maxWidth
                      : 280,
                  child: _NewsCard(item: item, imageOnly: imageOnly),
                ),
            ],
          ),
        ),
    ],
  );
}

class _NewsSlider extends StatefulWidget {
  const _NewsSlider({
    required this.items,
    required this.height,
    required this.imageOnly,
    required this.showTextOverlay,
  });
  final List<Map> items;
  final double height;
  final bool imageOnly;
  final bool showTextOverlay;
  @override
  State<_NewsSlider> createState() => _NewsSliderState();
}

class _NewsSliderState extends State<_NewsSlider> {
  final controller = PageController();
  Timer? timer;
  int page = 0;
  @override
  void initState() {
    super.initState();
    scheduleSlide();
  }

  @override
  void didUpdateWidget(covariant _NewsSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (page >= widget.items.length) page = 0;
    scheduleSlide();
  }

  void scheduleSlide() {
    timer?.cancel();
    if (widget.items.length < 2) return;
    final seconds =
        (widget.items[page]['sliderSeconds'] as num?)?.toInt().clamp(1, 300) ??
        5;
    timer = Timer(Duration(seconds: seconds), () {
      if (!mounted) return;
      if (!controller.hasClients) {
        scheduleSlide();
        return;
      }
      controller.animateToPage(
        (page + 1) % widget.items.length,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    child: Stack(
      fit: StackFit.expand,
      children: [
        PageView(
          controller: controller,
          onPageChanged: (value) {
            setState(() => page = value);
            scheduleSlide();
          },
          children: [
            for (final item in widget.items)
              _NewsCard(
                item: item,
                imageOnly: widget.imageOnly,
                imageHeight: widget.height,
                containImage: true,
                showTextOverlay: widget.showTextOverlay,
              ),
          ],
        ),
        if (widget.items.length > 1)
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < widget.items.length; i++)
                      Tooltip(
                        message: 'ข่าว ${i + 1}',
                        child: InkWell(
                          onTap: () => controller.animateToPage(
                            i,
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeOut,
                          ),
                          child: SizedBox(
                            width: 40,
                            height: 40,
                            child: Center(
                              child: Container(
                                width: 24,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: i == page
                                      ? Colors.white
                                      : Colors.white60,
                                  borderRadius: BorderRadius.circular(4),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Colors.black54,
                                      blurRadius: 3,
                                    ),
                                  ],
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
          ),
      ],
    ),
  );
}

class _NewsCard extends StatelessWidget {
  const _NewsCard({
    required this.item,
    this.imageOnly = false,
    this.imageHeight = 150,
    this.containImage = false,
    this.showTextOverlay = false,
  });
  final Map item;
  final bool imageOnly;
  final double imageHeight;
  final bool containImage;
  final bool showTextOverlay;
  @override
  Widget build(BuildContext context) {
    Uint8List? image;
    try {
      if (item['imageBase64'] is String) {
        image = base64Decode(item['imageBase64'] as String);
      }
    } on FormatException {
      image = null;
    }
    final sourceUrl = '${item['sourceUrl'] ?? ''}'.trim();
    final link = Uri.tryParse(
      sourceUrl.startsWith('www.') ? 'https://$sourceUrl' : sourceUrl,
    );
    final canOpen =
        link != null &&
        (link.scheme == 'http' || link.scheme == 'https') &&
        link.host.isNotEmpty;
    final summary = '${item['summary'] ?? ''}'.trim();
    final body = '${item['body'] ?? ''}'.trim();
    final excerpt = summary.isNotEmpty ? summary : body;
    final detail = body.isNotEmpty ? body : summary;
    void openDetails() {
      if (detail.isEmpty && canOpen) {
        launchUrl(
          link,
          mode: LaunchMode.externalApplication,
          webOnlyWindowName: '_blank',
        );
        return;
      }
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('${item['title'] ?? ''}'),
          content: SingleChildScrollView(child: Text(detail)),
          actions: [
            if (canOpen)
              OutlinedButton.icon(
                onPressed: () => launchUrl(
                  link,
                  mode: LaunchMode.externalApplication,
                  webOnlyWindowName: '_blank',
                ),
                icon: const Icon(Icons.open_in_new),
                label: const Text('เปิดลิงก์'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('ปิด'),
            ),
          ],
        ),
      );
    }

    if (imageOnly) {
      return Material(
        color: Colors.white,
        child: InkWell(
          onTap: canOpen
              ? () => launchUrl(
                  link,
                  mode: LaunchMode.externalApplication,
                  webOnlyWindowName: '_blank',
                )
              : null,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              image == null
                  ? SizedBox(
                      height: imageHeight,
                      child: const Center(child: Icon(Icons.image_outlined)),
                    )
                  : Image.memory(
                      image,
                      width: double.infinity,
                      height: imageHeight,
                      fit: containImage ? BoxFit.contain : BoxFit.cover,
                      errorBuilder: (_, _, _) => SizedBox(height: imageHeight),
                    ),
              if (showTextOverlay &&
                  ('${item['title'] ?? ''}'.trim().isNotEmpty ||
                      excerpt.isNotEmpty))
                Positioned.fill(
                  child: Container(
                    child: LayoutBuilder(
                      builder: (context, constraints) => Align(
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                          width: constraints.maxWidth < 680
                              ? constraints.maxWidth
                              : 680,
                          child: SingleChildScrollView(
                            child: Container(
                              padding: EdgeInsets.fromLTRB(
                                constraints.maxWidth < 400 ? 16 : 32,
                                12,
                                16,
                                42,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if ('${item['title'] ?? ''}'
                                      .trim()
                                      .isNotEmpty)
                                    Text(
                                      '${item['title']}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: constraints.maxWidth < 400
                                            ? 20
                                            : 28,
                                      ),
                                    ),
                                  if (detail.isNotEmpty || canOpen) ...[
                                    const SizedBox(height: 12),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        if (canOpen)
                                          OutlinedButton.icon(
                                            onPressed: () => launchUrl(
                                              link,
                                              mode: LaunchMode
                                                  .externalApplication,
                                              webOnlyWindowName: '_blank',
                                            ),
                                            icon: const Icon(
                                              Icons.open_in_new,
                                              size: 18,
                                            ),
                                            label: const Text('Link'),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Colors.white,
                                              side: const BorderSide(
                                                color: Colors.white,
                                              ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                            ),
                                          ),
                                        if (detail.isNotEmpty)
                                          FilledButton.icon(
                                            onPressed: openDetails,
                                            style: FilledButton.styleFrom(
                                              backgroundColor: Colors.white,
                                              foregroundColor: const Color(
                                                0xFF063D32,
                                              ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                            ),
                                            icon: const Icon(
                                              Icons.article_outlined,
                                              size: 18,
                                            ),
                                            label: const Text(
                                              '\u0e41\u0e2a\u0e14\u0e07\u0e23\u0e32\u0e22\u0e25\u0e30\u0e40\u0e2d\u0e35\u0e22\u0e14',
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return Card(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (image != null)
              Image.memory(
                image,
                width: double.infinity,
                height: 150,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${item['title'] ?? ''}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if ('${item['companyName'] ?? ''}'.isNotEmpty)
                    Text('${item['companyName']}'),
                  if (excerpt.isNotEmpty)
                    Text(excerpt, maxLines: 3, overflow: TextOverflow.ellipsis),
                  if (body.isNotEmpty)
                    TextButton(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (dialogContext) => AlertDialog(
                          title: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('${item['title'] ?? ''}'),
                              const SizedBox(height: 12),
                              const Divider(height: 1, thickness: .6),
                            ],
                          ),
                          content: SingleChildScrollView(child: Text(body)),
                          actions: [
                            SizedBox(
                              width: double.infinity,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Divider(height: 1, thickness: .6),
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(dialogContext),
                                    child: const Text('ปิด'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      child: const Text('อ่านเพิ่มเติม'),
                    ),
                  if (canOpen)
                    TextButton.icon(
                      onPressed: () =>
                          launchUrl(link, mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('เปิดลิงก์'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HolidayBlock extends StatefulWidget {
  const _HolidayBlock({required this.items, required this.cards});
  final List<Map> items;
  final bool cards;
  @override
  State<_HolidayBlock> createState() => _HolidayBlockState();
}

class _HolidayBlockState extends State<_HolidayBlock> {
  Timer? _clock;
  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Widget _items(List<Map> items) => Column(
    children: [
      for (var index = 0; index < items.length; index++) ...[
        if (index > 0 && !widget.cards) const Divider(height: 1, thickness: .6),
        Builder(
          builder: (context) {
            final date = DateTime.parse('${items[index]['date']}');
            const days = [
              '\u0e08\u0e31\u0e19\u0e17\u0e23\u0e4c',
              '\u0e2d\u0e31\u0e07\u0e04\u0e32\u0e23',
              '\u0e1e\u0e38\u0e18',
              '\u0e1e\u0e24\u0e2b\u0e31\u0e2a\u0e1a\u0e14\u0e35',
              '\u0e28\u0e38\u0e01\u0e23\u0e4c',
              '\u0e40\u0e2a\u0e32\u0e23\u0e4c',
              '\u0e2d\u0e32\u0e17\u0e34\u0e15\u0e22\u0e4c',
            ];
            const colors = [
              Color(0xFFFFF2A8),
              Color(0xFFFFD3E3),
              Color(0xFFCDEED5),
              Color(0xFFFFD6A5),
              Color(0xFFC8E7FF),
              Color(0xFFE2D1F4),
              Color(0xFFFFCDCD),
            ];
            final formatted =
                '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
            return _IntranetBlockItem(
              card: widget.cards,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${items[index]['name'] ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(formatted),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: colors[date.weekday - 1],
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        days[date.weekday - 1],
                        style: const TextStyle(color: Color(0xFF202020)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().toUtc().add(const Duration(hours: 7));
    final today = DateTime(now.year, now.month, now.day);
    final visible = widget.items.where((item) {
      final date = DateTime.tryParse('${item['date'] ?? ''}');
      return date != null &&
          !DateTime(date.year, date.month, date.day).isBefore(today);
    }).toList();
    final groups = <String, List<Map>>{};
    for (final item in visible) {
      final key =
          '${item['companyId'] ?? item['companyName']}:${item['branchId'] ?? 'all'}';
      groups.putIfAbsent(key, () => []).add(item);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (visible.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('ยังไม่มีวันหยุดที่เปิดเผย'),
          ),
        for (final entry in groups.entries)
          Card(
            margin: const EdgeInsets.only(top: 8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: (entry.value.first['branchCount'] as num? ?? 0) > 1
                  ? ExpansionTile(
                      key: ValueKey(entry.key),
                      initiallyExpanded: false,
                      tilePadding: EdgeInsets.zero,
                      title: Text(
                        '${entry.value.first['companyName'] ?? ''} · ${entry.value.first['branch'] ?? 'ทุกสาขา'}',
                      ),
                      children: [_items(entry.value)],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            '${entry.value.first['companyName'] ?? ''}',
                          ),
                        ),
                        _items(entry.value),
                      ],
                    ),
            ),
          ),
      ],
    );
  }
}

class _PublicCelebrationBlock extends StatelessWidget {
  const _PublicCelebrationBlock({
    required this.type,
    required this.items,
    required this.layouts,
    required this.api,
    required this.preview,
  });
  final String type;
  final List<Map> items;
  final Map<String, dynamic> layouts;
  final JsonApiClient? api;
  final bool preview;
  static const labels = <String, String>{
    'code': 'รหัสพนักงาน',
    'name': 'ชื่อจริง',
    'nickname': 'ชื่อเล่น',
    'division': 'ฝ่าย',
    'department': 'แผนก',
    'position': 'ตำแหน่ง',
    'birthday': 'วันเกิด',
    'startDate': 'วันที่เริ่มงาน',
  };
  @override
  Widget build(BuildContext context) {
    final matches = items
        .where(
          (item) =>
              item['type'] == type &&
              (item['cardDisplayMode'] != 'MANUAL' ||
                  (item['manualPhotoData'] is String &&
                      (item['manualPhotoData'] as String).isNotEmpty)),
        )
        .toList();
    return LayoutBuilder(
      builder: (context, available) => Wrap(
        alignment: WrapAlignment.start,
        spacing: 8,
        runSpacing: 8,
        children: [
          if (matches.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('ไม่มีรายการในช่วงเวลานี้'),
            ),
          for (final item in matches)
            SizedBox(
              width: available.maxWidth.clamp(0.0, 440.0),
              child: Column(
                children: [
                  Builder(
                    builder: (context) {
                      if (item['cardDisplayMode'] == 'MANUAL') {
                        try {
                          return Image.memory(
                            base64Decode(item['manualPhotoData'] as String),
                            fit: BoxFit.contain,
                            width: double.infinity,
                          );
                        } on FormatException {
                          return const SizedBox.shrink();
                        }
                      }
                      final raw = layouts['${item['layoutKey']}'];
                      final layout = raw is Map ? raw : const {};
                      final fields = layout['fields'] is List
                          ? (layout['fields'] as List).whereType<String>()
                          : const <String>[];
                      Uint8List? background;
                      try {
                        if (layout['backgroundBase64'] is String) {
                          background = base64Decode(
                            layout['backgroundBase64'] as String,
                          );
                        }
                      } on FormatException {
                        background = null;
                      }
                      final positions = layout['positions'] is Map
                          ? layout['positions'] as Map
                          : const {};
                      final portrait = layout['orientation'] == 'PORTRAIT';
                      final details = [
                        for (final field in fields)
                          if (labels.containsKey(field))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '${labels[field]}: ${item[field] ?? '-'}',
                              ),
                            ),
                      ];
                      return Padding(
                        padding: EdgeInsets.zero,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final width = constraints.maxWidth.clamp(
                              0.0,
                              portrait ? 260.0 : 440.0,
                            );
                            Uint8List? photo;
                            try {
                              final raw = item['photoData'];
                              if (raw is String && raw.isNotEmpty) {
                                photo = base64Decode(raw);
                              }
                            } on FormatException {
                              photo = null;
                            }
                            double coord(String key, double fallback) =>
                                ((positions[key] as num?)?.toDouble() ??
                                        fallback)
                                    .clamp(0.0, 95.0) /
                                100;
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: SizedBox(
                                width: width,
                                child: FutureBuilder<double>(
                                  future: greetingImageRatio(
                                    background,
                                    portrait ? 55 / 85 : 85 / 55,
                                  ),
                                  builder: (context, snapshot) => AspectRatio(
                                    aspectRatio:
                                        snapshot.data ??
                                        (portrait ? 55 / 85 : 85 / 55),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(4),
                                        image: background == null
                                            ? null
                                            : DecorationImage(
                                                image: MemoryImage(background),
                                                fit: BoxFit.contain,
                                                alignment: Alignment.topCenter,
                                              ),
                                      ),
                                      child: LayoutBuilder(
                                        builder: (context, box) => Stack(
                                          clipBehavior: Clip.hardEdge,
                                          children: [
                                            Positioned(
                                              left:
                                                  box.maxWidth *
                                                  coord('photoLeft', 5),
                                              top:
                                                  box.maxHeight *
                                                  coord('photoTop', 20),
                                              child: SizedBox(
                                                width:
                                                    box.maxWidth *
                                                    ((layout['photoWidthPercent']
                                                                    as num?)
                                                                ?.toDouble() ??
                                                            22)
                                                        .clamp(1.0, 100.0) /
                                                    100,
                                                height:
                                                    box.maxHeight *
                                                    ((layout['photoHeightPercent']
                                                                    as num?)
                                                                ?.toDouble() ??
                                                            55)
                                                        .clamp(1.0, 100.0) /
                                                    100,
                                                child: photo == null
                                                    ? const SizedBox.shrink()
                                                    : Image.memory(
                                                        photo,
                                                        fit: BoxFit.contain,
                                                      ),
                                              ),
                                            ),
                                            Positioned(
                                              left:
                                                  box.maxWidth *
                                                  coord('dataLeft', 35),
                                              top:
                                                  box.maxHeight *
                                                  coord('dataTop', 15),
                                              right: 4,
                                              bottom: 4,
                                              child: FittedBox(
                                                alignment: Alignment.topLeft,
                                                fit: BoxFit.scaleDown,
                                                child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [...details],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
                  if (api != null && !preview)
                    _PublicGreetingActions(api: api!, item: item),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _PublicGreetingActions extends StatefulWidget {
  const _PublicGreetingActions({required this.api, required this.item, this.openMessages = false});
  final JsonApiClient api;
  final Map item;
  final bool openMessages;
  @override
  State<_PublicGreetingActions> createState() => _PublicGreetingActionsState();
}

class _PublicGreetingActionsState extends State<_PublicGreetingActions> {
  String? browserKey;
  int likes = 0, messageCount = 0;
  bool liked = false, busy = false;
  Map<String, dynamic> get target => {
    'companyId': widget.item['companyId'],
    'employeeId': widget.item['employeeId'],
    'type': widget.item['type'],
    'eventDate': widget.item['eventDate'],
    'browserKey': browserKey,
  };

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final prefs = await SharedPreferences.getInstance();
    var key = prefs.getString('intranet_public_greeting_browser');
    if (key == null) {
      final random = Random.secure();
      final bytes = List<int>.generate(16, (_) => random.nextInt(256));
      bytes[6] = (bytes[6] & 15) | 64;
      bytes[8] = (bytes[8] & 63) | 128;
      final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      key =
          '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
      await prefs.setString('intranet_public_greeting_browser', key);
    }
    browserKey = key;
    await _load();
    if (widget.openMessages && mounted) {
      await _showMessages();
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.post(
        '/api/intranet-public/greetings/list',
        body: target,
        authenticated: false,
      );
      if (mounted && data is Map)
        setState(() {
          likes = (data['count'] as num?)?.toInt() ?? 0;
          messageCount = (data['messageTotal'] as num?)?.toInt() ?? 0;
          liked = data['liked'] == true;
        });
    } catch (_) {
      if (mounted) await _alert('โหลดข้อความไม่สำเร็จ', error: true);
    }
  }

  Future<void> _like() async {
    if (busy || browserKey == null) return;
    setState(() => busy = true);
    try {
      await widget.api.post(
        '/api/intranet-public/greetings/like',
        body: target,
        authenticated: false,
      );
      await _load();
    } catch (_) {
      if (mounted) await _alert('กด Like ไม่สำเร็จ', error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _alert(String message, {bool error = false}) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(error ? 'แจ้งเตือน' : 'สำเร็จ'),
        content: Text(message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('ตกลง'),
          ),
        ],
      ),
    );
  }

  Widget _greetingVisual(String code) {
    if (code.startsWith('EMOJI_')) {
      final index = int.tryParse(code.substring(6));
      if (index != null && index > 0 && index <= greetingEmojis.length) {
        return Text(greetingEmojis[index - 1], style: const TextStyle(fontSize: 36));
      }
    }
    return greetingSticker(code);
  }

  Future<String?> _chooseSticker() async {
    final pack = widget.item['type'] == 'BIRTHDAY'
        ? birthdayStickers
        : welcomeStickers;
    return showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('เลือกสติกเกอร์'),
        content: SizedBox(
          width: 480,
          height: 420,
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 92,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: pack.length,
            itemBuilder: (context, index) {
              final code = '${widget.item['type']}_${index + 1}';
              return InkWell(
                onTap: () => Navigator.pop(dialog, code),
                child: greetingSticker(code),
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

  Future<String?> _choosePreset() async {
    final birthday = widget.item['type'] == 'BIRTHDAY';
    final normal = birthday ? birthdayNormalMessages : welcomeNormalMessages;
    final playful = birthday ? birthdayPlayfulMessages : welcomePlayfulMessages;
    return showDialog<String>(
      context: context,
      builder: (dialog) => DefaultTabController(
        length: 2,
        child: AlertDialog(
          title: const Text('เลือกข้อความสำเร็จ'),
          content: SizedBox(
            width: 500,
            height: min(440.0, MediaQuery.sizeOf(dialog).height * .65),
            child: Column(
              children: [
                const TabBar(
                  tabs: [
                    Tab(text: 'ข้อความปกติ'),
                    Tab(text: 'ข้อความกวน'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      for (final group in [normal, playful])
                        GridView.builder(
                          padding: const EdgeInsets.only(top: 12),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 240,
                                mainAxisExtent: 70,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                              ),
                          itemCount: group.length,
                          itemBuilder: (_, i) => Card(
                            elevation: 0,
                            margin: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              side: BorderSide(
                                color: Theme.of(dialog).colorScheme.outlineVariant,
                              ),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => Navigator.pop(dialog, group[i]),
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: Center(
                                  child: Text(
                                    group[i],
                                    textAlign: TextAlign.center,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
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

  Future<void> _showMessages() async {
    final text = TextEditingController();
    Uint8List? image;
    String? mime, filename, sticker;
    var sending = false,
        loading = true,
        loaded = false,
        failed = false,
        more = false;
    var historyPage = 1, likeTotal = likes, messageTotal = 0;
    final history = <Map>[];
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, update) {
          Future<void> fetchHistory() async {
            try {
              final result = await widget.api.post(
                '/api/intranet-public/greetings/history',
                authenticated: false,
                body: {...target, 'page': historyPage},
              );
              if (!dialog.mounted) return;
              if (result is! Map) throw StateError('Invalid history response');
              update(() {
                history.addAll(
                  (result['items'] is List ? result['items'] as List : const [])
                      .whereType<Map>(),
                );
                likeTotal = (result['likeTotal'] as num?)?.toInt() ?? 0;
                messageTotal = (result['messageTotal'] as num?)?.toInt() ?? 0;
                more = result['more'] == true;
                loading = false;
                failed = false;
                historyPage++;
              });
            } catch (_) {
              if (dialog.mounted)
                update(() {
                  loading = false;
                  failed = true;
                });
            }
          }

          if (!loaded) {
            loaded = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (dialog.mounted) fetchHistory();
            });
          }
          void insertText(String value) {
            final selection = text.selection;
            final start = selection.isValid
                ? selection.start
                : text.text.length;
            final end = selection.isValid ? selection.end : start;
            final next = text.text.replaceRange(start, end, value);
            if (next.length > 1000) return;
            text.value = TextEditingValue(
              text: next,
              selection: TextSelection.collapsed(offset: start + value.length),
            );
          }

          return AlertDialog(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('ข้อความ${('${widget.item['templateName'] ?? widget.item['name'] ?? ''}').trim().isEmpty ? '' : ' - ${widget.item['templateName'] ?? widget.item['name']}'}'),
                const SizedBox(height: 10),
                const Divider(height: 1),
              ],
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 12,
                      children: [
                        Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(Icons.thumb_up_outlined, size: 16),
                          label: Text('Like $likeTotal'),
                        ),
                        Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(
                            Icons.chat_bubble_outline,
                            size: 16,
                          ),
                          label: Text('ข้อความ $messageTotal'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 170,
                      child: loading && history.isEmpty
                          ? const Center(child: CircularProgressIndicator())
                          : history.isEmpty && !failed
                          ? const Center(child: Text('ยังไม่มีประวัติ'))
                          : ListView.separated(
                              itemCount:
                                  history.length + (more || failed ? 1 : 0),
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, index) {
                                if (index == history.length)
                                  return TextButton(
                                    onPressed: loading
                                        ? null
                                        : () {
                                            update(() {
                                              loading = true;
                                              failed = false;
                                            });
                                            fetchHistory();
                                          },
                                    child: Text(
                                      failed ? 'ลองอีกครั้ง' : 'แสดงเพิ่มเติม',
                                    ),
                                  );
                                final entry = history[index];
                                if (entry['kind'] == 'LIKE')
                                  return const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Icon(
                                        Icons.thumb_up_alt,
                                        color: Colors.blue,
                                      ),
                                    ),
                                  );
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (entry['message'] is String &&
                                          (entry['message'] as String)
                                              .isNotEmpty)
                                        SelectableText(
                                          entry['message'] as String,
                                        ),
                                      if (entry['stickerCode'] is String)
                                        _greetingVisual(
                                          entry['stickerCode'] as String,
                                        ),
                                      if (entry['imageBase64'] is String)
                                        Image.memory(
                                          base64Decode(
                                            entry['imageBase64'] as String,
                                          ),
                                          height: 120,
                                          fit: BoxFit.contain,
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 12),
                    const Divider(height: 1),
                    const SizedBox(height: 16),
                    if (widget.item['allowMessage'] == true)
                      TextField(
                        controller: text,
                        maxLength: 1000,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: 'ข้อความ',
                          labelStyle: TextStyle(
                            fontSize: 16,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          floatingLabelStyle: TextStyle(
                            fontSize: 16,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          border: const OutlineInputBorder(),
                          counterText: '',
                        ),
                      ),
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: OutlinedButtonTheme(
                        data: OutlinedButtonThemeData(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            textStyle: const TextStyle(fontSize: 14),
                            iconSize: 18,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                        child: Wrap(
                          spacing: 8,
                          children: [
                        if (widget.item['allowMessage'] == true)
                          OutlinedButton.icon(
                            onPressed: sending
                                ? null
                                : () async {
                                    final selected = await _choosePreset();
                                    if (selected != null && dialog.mounted)
                                      insertText(selected);
                                  },
                            icon: const Icon(Icons.format_quote),
                            label: const Text('ข้อความสำเร็จ'),
                          ),
                        if (widget.item['allowImage'] == true)
                          OutlinedButton.icon(
                            onPressed: sending
                                ? null
                                : () async {
                                    final selected = await showDialog<String>(
                                      context: dialog,
                                      builder: (picker) => AlertDialog(
                                        title: const Text('เลือกอิโมจิ'),
                                        content: SizedBox(
                                          width: 350,
                                          child: SingleChildScrollView(
                                            child: Wrap(
                                              children: [
                                                for (final emoji
                                                    in greetingEmojis)
                                                  TextButton(
                                                    onPressed: () =>
                                                        Navigator.pop(
                                                          picker,
                                                          'EMOJI_${greetingEmojis.indexOf(emoji) + 1}',
                                                        ),
                                                    child: Text(
                                                      emoji,
                                                      style: const TextStyle(
                                                        fontSize: 24,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        actions: [
                                          OutlinedButton(
                                            onPressed: () =>
                                                Navigator.pop(picker),
                                            child: const Text('ปิด'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (selected != null && dialog.mounted)
                                      update(() => sticker = selected);
                                  },
                            icon: const Icon(Icons.emoji_emotions_outlined),
                            label: const Text('อิโมจิ'),
                          ),
                        if (widget.item['allowImage'] == true)
                          OutlinedButton.icon(
                            onPressed: sending
                                ? null
                                : () async {
                                    final value = await _chooseSticker();
                                    if (value != null && dialog.mounted)
                                      update(() => sticker = value);
                                  },
                            icon: const Icon(Icons.sticky_note_2_outlined),
                            label: const Text('สติกเกอร์'),
                          ),
                        if (widget.item['allowImage'] == true)
                          OutlinedButton.icon(
                            onPressed: sending
                                ? null
                                : () async {
                                    final result = await FilePicker.platform
                                        .pickFiles(
                                          type: FileType.custom,
                                          allowedExtensions: [
                                            'jpg',
                                            'jpeg',
                                            'png',
                                            'webp',
                                          ],
                                          withData: true,
                                        );
                                    if (result == null ||
                                        result.files.isEmpty ||
                                        !dialog.mounted)
                                      return;
                                    final f = result.files.single;
                                    final bytes = f.bytes;
                                    if (bytes == null ||
                                        bytes.isEmpty ||
                                        bytes.length > 1024 * 1024) {
                                      await _alert(
                                        'เลือกรูปขนาดไม่เกิน 1 MB',
                                        error: true,
                                      );
                                      return;
                                    }
                                    update(() {
                                      image = bytes;
                                      filename = f.name;
                                      mime = switch (f.extension
                                          ?.toLowerCase()) {
                                        'jpg' || 'jpeg' => 'image/jpeg',
                                        'png' => 'image/png',
                                        'webp' => 'image/webp',
                                        _ => null,
                                      };
                                    });
                                  },
                            icon: const Icon(Icons.image_outlined),
                            label: Text(filename ?? 'แนบรูป (ไม่เกิน 1 MB)'),
                          ),
                          ],
                        ),
                      ),
                    ),
                    if (sticker != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(
                          children: [
                            _greetingVisual(sticker!),
                            IconButton(
                              onPressed: () => update(() => sticker = null),
                              icon: const Icon(Icons.close),
                              tooltip: 'นำสติกเกอร์ออก',
                            ),
                          ],
                        ),
                      ),
                    if (image != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(
                          children: [
                            Image.memory(
                              image!,
                              width: 70,
                              height: 70,
                              fit: BoxFit.contain,
                            ),
                            IconButton(
                              onPressed: () => update(() {
                                image = null;
                                mime = null;
                                filename = null;
                              }),
                              icon: const Icon(Icons.close),
                              tooltip: 'นำรูปออก',
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              const Divider(height: 1),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: sending ? null : () => Navigator.pop(dialog),
                    style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))),
                    child: const Text('ปิด'),
                  ),
                  if (widget.item['allowMessage'] == true ||
                      widget.item['allowImage'] == true) ...[
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))),
                      onPressed: sending
                          ? null
                          : () async {
                              if (text.text.trim().isEmpty &&
                                  image == null &&
                                  sticker == null) {
                                await _alert(
                                  'กรุณาพิมพ์ข้อความ เลือกสติกเกอร์ หรือแนบรูป',
                                  error: true,
                                );
                                return;
                              }
                              update(() => sending = true);
                              try {
                                await widget.api.post(
                                  '/api/intranet-public/greetings',
                                  authenticated: false,
                                  body: {
                                    ...target,
                                    'message': text.text.trim().isEmpty
                                        ? null
                                        : text.text.trim(),
                                    'imageBase64': image == null
                                        ? null
                                        : base64Encode(image!),
                                    'imageType': mime,
                                    'stickerCode': sticker,
                                  },
                                );
                                await _load();
                                if (dialog.mounted) Navigator.pop(dialog);
                                await _alert('ส่งข้อความสำเร็จ');
                              } catch (_) {
                                if (dialog.mounted)
                                  update(() => sending = false);
                                await _alert(
                                  'ส่งข้อความไม่สำเร็จ กรุณาลองอีกครั้ง',
                                  error: true,
                                );
                              }
                            },
                      child: const Text('ส่ง'),
                    ),
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
    text.dispose();
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      if (widget.item['allowLike'] == true)
        TextButton.icon(
          onPressed: busy || browserKey == null ? null : _like,
          icon: Icon(liked ? Icons.thumb_up : Icons.thumb_up_outlined),
          label: Text('Like $likes'),
        ),
      if (widget.item['allowLike'] == true ||
          widget.item['allowMessage'] == true ||
          widget.item['allowImage'] == true)
        TextButton.icon(
          onPressed: browserKey == null ? null : _showMessages,
          icon: const Icon(Icons.chat_bubble_outline),
          label: Text('ข้อความ $messageCount'),
        ),
    ],
  );
}

class _IntranetBlockItem extends StatelessWidget {
  const _IntranetBlockItem({required this.card, required this.child});
  final bool card;
  final Widget child;
  @override
  Widget build(BuildContext context) => card
      ? Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: child,
          ),
        )
      : child;
}

class _PublicServicesBlock extends StatelessWidget {
  const _PublicServicesBlock({required this.items, required this.cards});
  final List<Map> items;
  final bool cards;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (items.isEmpty) const Text('ไม่มีบริการที่เปิดใช้งาน'),
      for (var index = 0; index < items.length; index++) ...[
        if (index > 0)
          Divider(
            height: 1,
            thickness: .6,
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        Builder(
          builder: (context) {
            final item = items[index];
            final uri = Uri.tryParse('${item['link'] ?? ''}');
            final valid =
                uri != null &&
                (uri.scheme == 'http' || uri.scheme == 'https') &&
                uri.host.isNotEmpty;
            return _IntranetBlockItem(
              card: cards,
              child: ListTile(
                dense: true,
                visualDensity: const VisualDensity(vertical: -4),
                minTileHeight: 40,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${item['name'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                trailing: const Icon(Icons.open_in_new),
                onTap: valid
                    ? () => launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                        webOnlyWindowName: '_blank',
                      )
                    : null,
              ),
            );
          },
        ),
      ],
    ],
  );
}

class _PublicDocumentsBlock extends StatelessWidget {
  const _PublicDocumentsBlock({required this.items, required this.cards});
  final List<Map> items;
  final bool cards;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (items.isEmpty) const Text('ยังไม่มีเอกสารที่เผยแพร่'),
      for (final item in items)
        Builder(
          builder: (context) {
            final uri = Uri.tryParse('${item['sourceUrl'] ?? ''}');
            final valid =
                uri != null &&
                (uri.scheme == 'http' || uri.scheme == 'https') &&
                uri.host.isNotEmpty;
            final path = uri?.path.toLowerCase() ?? '';
            final icon = path.endsWith('.pdf')
                ? Icons.picture_as_pdf_outlined
                : (path.endsWith('.xls') || path.endsWith('.xlsx'))
                ? Icons.table_chart_outlined
                : (path.endsWith('.doc') || path.endsWith('.docx'))
                ? Icons.article_outlined
                : Icons.insert_drive_file_outlined;
            return Column(
              children: [
                _IntranetBlockItem(
                  card: cards,
                  child: ListTile(
                    leading: Icon(icon),
                    title: Text('${item['title'] ?? ''}'),
                    trailing: valid ? const Icon(Icons.open_in_new) : null,
                    onTap: valid
                        ? () => launchUrl(
                            uri,
                            mode: LaunchMode.externalApplication,
                            webOnlyWindowName: '_blank',
                          )
                        : null,
                  ),
                ),
                if (!cards) const Divider(height: 1),
              ],
            );
          },
        ),
    ],
  );
}

Future<void> _showPublicVideos(BuildContext context, List<Map> items, bool preview) {
  return showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 960,
              maxHeight: MediaQuery.sizeOf(dialogContext).height * .85,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(
                        Icons.video_library_outlined,
                        color: Theme.of(dialogContext).colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '\u0e27\u0e34\u0e14\u0e35\u0e42\u0e2d\u0e17\u0e31\u0e49\u0e07\u0e2b\u0e21\u0e14',
                        style: Theme.of(dialogContext).textTheme.titleLarge,
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final columns = constraints.maxWidth >= 700
                            ? 3
                            : constraints.maxWidth >= 440
                            ? 2
                            : 1;
                        final width =
                            (constraints.maxWidth - (columns - 1) * 12) /
                            columns;
                        return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            for (final item in items)
                              SizedBox(
                                width: width,
                                child: _PublicVideoCard(
                                  key: ValueKey(item['id']),
                                  item: item,
                                  preview: preview,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('\u0e1b\u0e34\u0e14'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _PublicVideosBlock extends StatelessWidget {
  const _PublicVideosBlock({
    required this.items,
    required this.preview,
    required this.slider,
  });
  final List<Map> items;
  final bool preview;
  final bool slider;
  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const Text(
        '\u0e22\u0e31\u0e07\u0e44\u0e21\u0e48\u0e21\u0e35\u0e27\u0e34\u0e14\u0e35\u0e42\u0e2d\u0e17\u0e35\u0e48\u0e40\u0e1c\u0e22\u0e41\u0e1e\u0e23\u0e48',
      );
    }
    final counts = <dynamic, int>{};
    final selected = <Map>[];
    for (final item in items) {
      final company = item['companyId'];
      final count = counts[company] ?? 0;
      final limit = (item['displayLimit'] as num?)?.toInt() ?? 3;
      if (count < limit) selected.add(item);
      counts[company] = count + 1;
    }


    final sliderItems = selected.where((item) => item['displayMode'] != 'CARD').toList();
    final cardItems = selected.where((item) => item['displayMode'] == 'CARD').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sliderItems.isNotEmpty)
          _PublicVideoSlider(
            items: sliderItems,
            preview: preview,
            onMore: () => _showPublicVideos(context, items, preview),
          ),
        for (final item in cardItems)
          _PublicVideoCard(
            key: ValueKey(item['id']),
            item: item,
            preview: preview,
            onMore: () => _showPublicVideos(context, items, preview),
          ),
      ],
    );
  }
}

class _PublicVideoSlider extends StatefulWidget {
  const _PublicVideoSlider({
    required this.items,
    required this.preview,
    required this.onMore,
  });
  final List<Map> items;
  final bool preview;
  final VoidCallback onMore;
  @override
  State<_PublicVideoSlider> createState() => _PublicVideoSliderState();
}

class _PublicVideoSliderState extends State<_PublicVideoSlider> {
  final controller = PageController();
  Timer? timer;
  int page = 0;
  bool playing = false;

  @override
  void initState() {
    super.initState();
    scheduleSlide();
  }

  @override
  void didUpdateWidget(covariant _PublicVideoSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (page >= widget.items.length) page = 0;
    scheduleSlide();
  }

  void scheduleSlide() {
    timer?.cancel();
    if (widget.items.length < 2 || playing) return;
    final seconds =
        (widget.items[page]['sliderSeconds'] as num?)?.toInt().clamp(1, 300) ??
        5;
    timer = Timer(Duration(seconds: seconds), () {
      if (!mounted) return;
      if (!controller.hasClients) {
        scheduleSlide();
        return;
      }
      controller.animateToPage(
        (page + 1) % widget.items.length,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SizedBox(
      height: (constraints.maxWidth * 9 / 16 + 64).clamp(180.0, 520.0),
      child: Stack(
        children: [
          PageView(
            controller: controller,
            onPageChanged: (value) {
              setState(() => page = value);
              scheduleSlide();
            },
            children: [
              for (final item in widget.items)
                _PublicVideoCard(
                  key: ValueKey(item['id']),
                  item: item,
                  preview: widget.preview,
                  onMore: widget.onMore,
                  onPlayingChanged: (value) {
                    playing = value;
                    scheduleSlide();
                  },
                ),
            ],
          ),
          if (widget.items.length > 1)
            Positioned(
              left: 0,
              right: 0,
              bottom: 58,
              child: Center(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < widget.items.length; i++)
                        Tooltip(
                          message: '${i + 1}',
                          child: InkWell(
                            onTap: () => controller.animateToPage(
                              i,
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeOut,
                            ),
                            child: SizedBox(
                              width: 40,
                              height: 40,
                              child: Center(
                                child: Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    border: Border.all(color: Colors.black),
                                    borderRadius: BorderRadius.circular(4),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Colors.black54,
                                        blurRadius: 3,
                                      ),
                                    ],
                                  ),
                                  child: Center(child: Text('${i + 1}', style: TextStyle(color: Colors.black, fontWeight: i == page ? FontWeight.bold : FontWeight.normal))),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _PublicVideoCard extends StatefulWidget {
  const _PublicVideoCard({
    super.key,
    required this.item,
    required this.preview,
    this.onMore,
    this.onPlayingChanged,
  });
  final Map item;
  final bool preview;
  final VoidCallback? onMore;
  final ValueChanged<bool>? onPlayingChanged;
  @override
  State<_PublicVideoCard> createState() => _PublicVideoCardState();
}

class _PublicVideoCardState extends State<_PublicVideoCard> {
  bool playing = false;
  @override
  Widget build(BuildContext context) {
    final url = widget.item['videoUrl'] as String?;
    final external = Uri.tryParse('${widget.item['sourceUrl'] ?? ''}');
    final validLink =
        external != null &&
        (external.scheme == 'http' || external.scheme == 'https') &&
        external.host.isNotEmpty;
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: playing && url != null && !widget.preview
                ? IntranetInlineVideo(url: url, onPlayingChanged: widget.onPlayingChanged)
                : Material(
                    color: Colors.white,
                    child: InkWell(
                      onTap: url != null && !widget.preview
                          ? () { setState(() => playing = true); widget.onPlayingChanged?.call(true); }
                          : validLink ? () => launchUrl(
                              external,
                              mode: LaunchMode.externalApplication,
                              webOnlyWindowName: '_blank',
                            )
                          : null,
                      child: Stack(fit: StackFit.expand, children: [
                        if (widget.item['imageBase64'] is String && (widget.item['imageBase64'] as String).isNotEmpty)
                          Image.memory(base64Decode(widget.item['imageBase64'] as String), fit: BoxFit.contain)
                        else Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text('${widget.item['title'] ?? ''}', textAlign: TextAlign.center),
                          const Text('ไม่พบภาพปก'),
                        ])),
                        Center(child: Icon(Icons.play_circle_fill, size: 56, color: Theme.of(context).colorScheme.primary)),
                      ]),
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${widget.item['title'] ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (widget.onMore != null)
                  TextButton(
                    onPressed: widget.onMore,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 36),
                    ),
                    child: const Text(
                      '\u0e40\u0e1e\u0e34\u0e48\u0e21\u0e40\u0e15\u0e34\u0e21',
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _showActivityGallery(
  BuildContext context,
  List<Map> items,
  JsonApiClient? api,
  bool preview,
) async {
  await showDialog<void>(
    context: context,
    builder: (dialog) => Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 960, maxHeight: MediaQuery.sizeOf(dialog).height * .85),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Icon(Icons.photo_library_outlined, color: Theme.of(dialog).colorScheme.primary),
              const SizedBox(width: 10),
              Text('แกลเลอรีทั้งหมด', style: Theme.of(dialog).textTheme.titleLarge),
            ]),
          ),
          const Divider(height: 1),
          Flexible(
            child: items.isEmpty
                ? const Padding(padding: EdgeInsets.all(16), child: Text('ไม่มีกิจกรรมที่แสดง'))
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: LayoutBuilder(builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 700 ? 3 : constraints.maxWidth >= 440 ? 2 : 1;
                      final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
                      return Wrap(spacing: 12, runSpacing: 12, children: [
                        for (final item in items)
                          SizedBox(
                            width: width,
                            child: Card(
                              clipBehavior: Clip.antiAlias,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4),
                                side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                              ),
                              child: InkWell(
                                onTap: api == null ? null : () => _ActivityBlock(items: items, api: api, preview: preview).openAlbum(dialog, item),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                  AspectRatio(aspectRatio: 16 / 9, child: _ActivityCover(item: item)),
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text('${item['title'] ?? ''}', style: Theme.of(context).textTheme.titleMedium),
                                  ),
                                ]),
                              ),
                            ),
                          ),
                      ]);
                    }),
                  ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Align(alignment: Alignment.centerRight, child: OutlinedButton(onPressed: () => Navigator.pop(dialog), child: const Text('ปิด'))),
          ),
        ]),
      ),
    ),
  );
}

class _ActivityBlock extends StatelessWidget {
  const _ActivityBlock({required this.items, this.api, required this.preview});
  final List<Map> items;
  final JsonApiClient? api;
  final bool preview;

  Future<void> openAlbum(BuildContext context, Map item) async {
    if (api == null) return;
    final future = api!.get(
      '/api/intranet-public/activity/${item['id']}/album',
      authenticated: preview,
      query: preview ? const {'preview': 'true'} : null,
    );
    final date = DateTime.tryParse('${item['updatedAt'] ?? ''}');
    final dateText = date == null
        ? '-'
        : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 960,
            maxHeight: MediaQuery.sizeOf(dialogContext).height * .85,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '\u0e2d\u0e31\u0e25\u0e1a\u0e31\u0e21 ${item['title'] ?? ''}',
                      style: Theme.of(dialogContext).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '\u0e2d\u0e31\u0e1b\u0e40\u0e14\u0e15\u0e25\u0e48\u0e32\u0e2a\u0e38\u0e14 $dateText',
                      style: Theme.of(dialogContext).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: FutureBuilder<dynamic>(
                  future: future,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          '\u0e42\u0e2b\u0e25\u0e14\u0e23\u0e39\u0e1b\u0e01\u0e34\u0e08\u0e01\u0e23\u0e23\u0e21\u0e44\u0e21\u0e48\u0e2a\u0e33\u0e40\u0e23\u0e47\u0e08',
                        ),
                      );
                    }
                    if (!snapshot.hasData) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    final images = <Uint8List>[];
                    for (final value
                        in snapshot.data is List
                            ? snapshot.data as List
                            : const []) {
                      if (value is String) {
                        try {
                          images.add(base64Decode(value));
                        } on FormatException {
                          continue;
                        }
                      }
                    }
                    if (images.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          '\u0e44\u0e21\u0e48\u0e21\u0e35\u0e23\u0e39\u0e1b\u0e01\u0e34\u0e08\u0e01\u0e23\u0e23\u0e21',
                        ),
                      );
                    }
                    return SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (
                            var imageIndex = 0;
                            imageIndex < images.length;
                            imageIndex++
                          )
                            Builder(
                              builder: (context) {
                                final bytes = images[imageIndex];
                                return Material(
                                  color: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    side: BorderSide(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.outlineVariant,
                                    ),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () => showDialog<void>(
                                      context: context,
                                      builder: (_) => _ActivityImageViewer(
                                        images: images,
                                        initialIndex: imageIndex,
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: SizedBox(
                                        width: 160,
                                        height: 130,
                                        child: Image.memory(
                                          bytes,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('\u0e1b\u0e34\u0e14'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (items.isEmpty)
        const Text(
          '\u0e22\u0e31\u0e07\u0e44\u0e21\u0e48\u0e21\u0e35\u0e01\u0e34\u0e08\u0e01\u0e23\u0e23\u0e21\u0e17\u0e35\u0e48\u0e40\u0e1b\u0e34\u0e14\u0e40\u0e1c\u0e22',
        ),
      LayoutBuilder(
        builder: (context, constraints) => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in items)
              SizedBox(
                width: ((item['cardWidth'] as num?)?.toDouble() ?? 280).clamp(
                  0,
                  constraints.maxWidth,
                ),
                height: ((item['cardHeight'] as num?)?.toDouble() ?? 260).clamp(
                  160,
                  1000,
                ),
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (item['titlePosition'] != 'BOTTOM' &&
                          item['titlePosition'] != 'NONE')
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Text(
                            '${item['title'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                      Expanded(
                        child: InkWell(
                          onTap:
                              api != null &&
                                  (item['albumCount'] as num? ?? 0) > 0
                              ? () => openAlbum(context, item)
                              : null,
                          child: _ActivityCover(item: item),
                        ),
                      ),
                      if (item['titlePosition'] == 'BOTTOM')
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Text(
                            '${item['title'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

class _ActivityImageViewer extends StatefulWidget {
  const _ActivityImageViewer({
    required this.images,
    required this.initialIndex,
  });
  final List<Uint8List> images;
  final int initialIndex;
  @override
  State<_ActivityImageViewer> createState() => _ActivityImageViewerState();
}

class _ActivityImageViewerState extends State<_ActivityImageViewer> {
  late int index = widget.initialIndex;
  @override
  Widget build(BuildContext context) => Dialog(
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 960,
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          InteractiveViewer(
            key: ValueKey(index),
            child: Image.memory(widget.images[index], fit: BoxFit.contain),
          ),
          if (index > 0)
            Positioned(
              left: 8,
              child: IconButton.filledTonal(
                tooltip:
                    '\u0e23\u0e39\u0e1b\u0e01\u0e48\u0e2d\u0e19\u0e2b\u0e19\u0e49\u0e32',
                onPressed: () => setState(() => index--),
                icon: const Icon(Icons.chevron_left),
              ),
            ),
          if (index < widget.images.length - 1)
            Positioned(
              right: 8,
              child: IconButton.filledTonal(
                tooltip: '\u0e23\u0e39\u0e1b\u0e16\u0e31\u0e14\u0e44\u0e1b',
                onPressed: () => setState(() => index++),
                icon: const Icon(Icons.chevron_right),
              ),
            ),
          Positioned(
            right: 4,
            top: 4,
            child: IconButton.filledTonal(
              tooltip: '\u0e1b\u0e34\u0e14',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ActivityCover extends StatelessWidget {
  const _ActivityCover({required this.item});
  final Map item;
  @override
  Widget build(BuildContext context) {
    try {
      final value = item['imageBase64'];
      if (value is String && value.isNotEmpty) {
        return Image.memory(
          base64Decode(value),
          width: double.infinity,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        );
      }
    } on FormatException {}
    return const Center(child: Icon(Icons.image_outlined));
  }
}
