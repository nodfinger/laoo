import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_storage.dart';
import '../../../core/config/api_config.dart';
import '../../../core/company_setup/company_date_formatter.dart';
import '../meeting_feature_host.dart';
import '../meeting_route_contract.dart';

class MeetingRoomDisplayPage extends StatefulWidget {
  const MeetingRoomDisplayPage({super.key});
  @override
  State<MeetingRoomDisplayPage> createState() => _MeetingRoomDisplayPageState();
}

class _MeetingRoomDisplayPageState extends State<MeetingRoomDisplayPage> {
  final api = ApiClient();
  List<Map<String, dynamic>> rooms = [];
  Map<String, dynamic>? details;
  int? roomId;
  String? token;
  String? error;
  bool loading = true;
  Timer? refreshTimer;
  Timer? clockTimer;
  DateTime? serverTime;
  DateTime? receivedAt;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    loadRooms();
  }

  Future<void> loadRooms() async {
    final request = ++generation;
    setState(() { loading = true; error = null; });
    try {
      final values = await Future.wait([api.get('/api/company/meeting-room-display'), AuthStorage().readAccessToken()]);
      if (!mounted || request != generation) return;
      setState(() {
        rooms = (values[0] as List).map((r) => Map<String, dynamic>.from(r as Map)).toList();
        token = values[1] as String?;
        loading = false;
      });
    } catch (_) {
      if (mounted && request == generation) setState(() { error = 'โหลดห้องประชุมไม่สำเร็จ'; loading = false; });
    }
  }

  Future<void> selectRoom(int id) async {
    setState(() { roomId = id; details = null; error = null; loading = true; });
    refreshTimer?.cancel();
    clockTimer?.cancel();
    await refresh();
    if (!mounted || roomId != id) return;
    refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) => refresh());
    clockTimer = Timer.periodic(const Duration(seconds: 1), (_) { if (mounted) setState(() {}); });
  }

  Future<void> refresh() async {
    final id = roomId;
    if (id == null) return;
    final request = ++generation;
    try {
      final data = Map<String, dynamic>.from(await api.get('/api/company/meeting-room-display/$id') as Map);
      if (!mounted || roomId != id || request != generation) return;
      setState(() {
        details = data;
        serverTime = DateTime.parse(data['serverTime'] as String);
        receivedAt = DateTime.now();
        error = null;
        loading = false;
      });
    } catch (_) {
      if (mounted && roomId == id && request == generation) {
        setState(() { details = null; error = 'โหลดสถานะล่าสุดไม่สำเร็จ'; loading = false; });
      }
    }
  }

  void back() {
    refreshTimer?.cancel(); clockTimer?.cancel();
    setState(() { roomId = null; details = null; error = null; });
    loadRooms();
  }

  Widget image(int id, bool hasImage, {double? height}) {
    if (!hasImage) return Container(height: height, color: const Color(0xffe6f2f3), child: const Center(child: Icon(Icons.meeting_room_outlined, size: 56)));
    final url = Uri.parse(ApiConfig.baseUrl).resolve('/api/company/meeting-room-display/$id/image');
    return Image.network(url.toString(), headers: token == null ? null : {'Authorization': 'Bearer $token'}, height: height, width: double.infinity, fit: BoxFit.cover,
      errorBuilder: (_, _, _) => Container(height: height, color: const Color(0xffe6f2f3), child: const Center(child: Icon(Icons.broken_image_outlined))));
  }

  String hm(DateTime value) => '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    generation++;
    refreshTimer?.cancel(); clockTimer?.cancel(); api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (roomId != null) return display(context);
    return buildMeetingWorkspaceShell(pageTitle: 'สถานะห้องประชุม', activeMenu: MeetingRouteNames.roomDisplay,
      child: ColoredBox(color: Theme.of(context).scaffoldBackgroundColor, child: Padding(
        padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
            Icon(Icons.meeting_room_outlined, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            const Expanded(child: Text('เลือกห้องประชุม', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
            IconButton(onPressed: loadRooms, tooltip: 'โหลดใหม่', icon: const Icon(Icons.refresh)),
          ]))),
          const SizedBox(height: 8),
          Expanded(child: Card(child: loading ? const Center(child: CircularProgressIndicator())
              : error != null ? Center(child: TextButton(onPressed: loadRooms, child: Text('$error · ลองใหม่')))
              : rooms.isEmpty ? const Center(child: Text('ไม่มีห้องประชุม')) : LayoutBuilder(builder: (context, bounds) {
                final columns = bounds.maxWidth < 500 ? 1 : bounds.maxWidth < 900 ? 2 : 4;
                return GridView.builder(padding: const EdgeInsets.all(12), itemCount: rooms.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: columns, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 1.3),
                  itemBuilder: (context, index) {
                    final room = rooms[index];
                    return Card.outlined(clipBehavior: Clip.antiAlias, child: InkWell(onTap: () => selectRoom(room['id'] as int),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Expanded(child: image(room['id'] as int, room['hasImage'] == true)),
                        Padding(padding: const EdgeInsets.all(12), child: Text(room['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700))),
                      ])));
                  });
              }))),
        ]),
      )));
  }

  Widget display(BuildContext context) {
    final data = details;
    final navy = data?['layout'] == 'navy';
    final background = navy ? const Color(0xff0b2349) : const Color(0xffefeeeb);
    final foreground = navy ? Colors.white : const Color(0xff162321);
    if (loading || error != null || data == null) return Scaffold(
      appBar: AppBar(leading: IconButton(onPressed: back, icon: const Icon(Icons.arrow_back)), title: const Text('สถานะห้องประชุม')),
      body: Center(child: error == null ? const CircularProgressIndicator() : TextButton(onPressed: refresh, child: Text('$error · ลองใหม่'))));
    final now = serverTime!.add(DateTime.now().difference(receivedAt!));
    final bookings = (data['bookings'] as List).map((item) => Map<String, dynamic>.from(item as Map)).toList();
    Map<String, dynamic>? active;
    Map<String, dynamic>? next;
    for (final booking in bookings) {
      final start = DateTime.parse(booking['start'] as String);
      final end = DateTime.parse(booking['end'] as String);
      if (!now.isBefore(start) && now.isBefore(end)) active ??= booking;
      if (now.isBefore(start)) next ??= booking;
    }
    final current = active ?? next;
    final revision = data['backgroundRevision'];
    return Scaffold(backgroundColor: background, body: Stack(fit: StackFit.expand, children: [
      if (revision != null && token != null)
        Opacity(opacity: .32, child: Image.network(
          Uri.parse(ApiConfig.baseUrl).resolve('/api/company/meeting-room-display/background/${navy ? 'navy' : 'light'}?v=$revision').toString(),
          headers: {'Authorization': 'Bearer $token'}, fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        )),
      SafeArea(child: SingleChildScrollView(
      padding: const EdgeInsets.all(20), child: DefaultTextStyle(style: TextStyle(color: foreground, fontSize: 18), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          IconButton(onPressed: back, tooltip: 'เลือกห้อง', icon: Icon(Icons.arrow_back, color: foreground)),
          Expanded(child: Text(data['name'] as String, style: TextStyle(color: foreground, fontSize: 30, fontWeight: FontWeight.w700))),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(CompanyDateFormatter.formatDateByYearFormat(now, data['yearFormat'] as String? ?? 'AD'), style: TextStyle(color: foreground)),
            Text(hm(now), style: TextStyle(color: foreground, fontSize: 32, fontWeight: FontWeight.w700)),
          ]),
        ]),
        const SizedBox(height: 20),
        LayoutBuilder(builder: (context, bounds) {
          final content = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(color: active == null ? const Color(0xff53757a) : const Color(0xff079a72), borderRadius: BorderRadius.circular(12)),
              child: Text(active == null ? 'ห้องว่าง' : 'กำลังใช้งาน', style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w700))),
            if (current != null) Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (active == null) Text('การจองถัดไป', style: TextStyle(color: foreground)),
              if (current['subject'] != null) Text(current['subject'] as String, style: TextStyle(color: foreground, fontSize: 24, fontWeight: FontWeight.w700)),
              Text('${hm(DateTime.parse(current['start'] as String))} – ${hm(DateTime.parse(current['end'] as String))}', style: TextStyle(color: foreground)),
              if (current['requester'] != null) Text(current['requester'] as String, style: TextStyle(color: foreground)),
            ])),
          ]);
          if (navy) return content;
          if (bounds.maxWidth < 700) return Column(children: [image(roomId!, data['hasImage'] == true, height: 220), const SizedBox(height: 12), content]);
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(12), child: image(roomId!, data['hasImage'] == true, height: 300))),
            const SizedBox(width: 18), Expanded(child: content),
          ]);
        }),
        const SizedBox(height: 24),
        Text('ตารางการใช้งานวันนี้', style: TextStyle(color: foreground, fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        if (bookings.isEmpty) const Text('ไม่มีรายการจองวันนี้'),
        for (final booking in bookings)
          Container(margin: const EdgeInsets.only(bottom: 6), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: identical(booking, active) ? const Color(0xff079a72).withValues(alpha: .25) : foreground.withValues(alpha: .07), borderRadius: BorderRadius.circular(8)),
            child: Wrap(spacing: 16, runSpacing: 6, children: [
              Text('${hm(DateTime.parse(booking['start'] as String))} – ${hm(DateTime.parse(booking['end'] as String))}'),
              if (booking['subject'] != null) Text(booking['subject'] as String),
              if (booking['requester'] != null) Text(booking['requester'] as String),
              Text(identical(booking, active) ? 'กำลังประชุม' :
                  now.isBefore(DateTime.parse(booking['start'] as String)) ? 'รอดำเนินการ' : 'เสร็จสิ้น'),
            ])),
      ])),
    ))]));
  }
}
