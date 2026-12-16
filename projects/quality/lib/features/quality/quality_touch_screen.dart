import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'quality_feature_host.dart';
import 'quality_route_contract.dart';

class QualityTouchScreen extends StatefulWidget {
  const QualityTouchScreen({super.key, required this.route, required this.child});
  final FeatureRouteContract route;
  final Widget child;

  @override
  State<QualityTouchScreen> createState() => _QualityTouchScreenState();
}

class _QualityTouchScreenState extends State<QualityTouchScreen> {
  late final JsonApiClient api = createQualityApiClient();
  Map? settings;
  bool showMenu = true;
  bool failed = false;
  static const titles = {'88001': 'กำหนดค่าระบบ', '88002': 'การใช้แบบฟอร์ม', '88003': 'บันทึกผลการตรวจ'};
  static const icons = {'88001': Icons.settings_outlined, '88002': Icons.description_outlined, '88003': Icons.fact_check_outlined};

  @override
  void initState() { super.initState(); load(); }

  Future<void> load() async {
    setState(() => failed = false);
    try {
      final value = await api.get('/api/company/quality/settings/display') as Map;
      if (mounted) setState(() => settings = value);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() { disposeQualityApiClient(api); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    if (settings == null) {
      return buildQualityWorkspaceShell(pageTitle: titles[widget.route.menuCode]!, activeMenu: widget.route.menuCode,
        child: Center(child: failed ? Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('โหลดการตั้งค่าไม่สำเร็จ'), TextButton(onPressed: load, child: const Text('ลองใหม่'))
        ]) : const CircularProgressIndicator()));
    }
    final touch = MediaQuery.sizeOf(context).width < (settings!['touchWidth'] as num);
    if (!touch || widget.route.menuCode == '88003') return widget.child;
    final media = MediaQuery.of(context);
    final scaled = MediaQuery(data: media.copyWith(textScaler: TextScaler.linear(media.textScaler.scale(1) * (1 + (settings!['fontIncrease'] as num) / 100))), child: widget.child);
    if (!showMenu || (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)) return scaled;
    final dark = settings!['touchTheme'] == 'dark';
    final allowed = (settings!['menus'] as List).cast<String>();
    return buildQualityWorkspaceShell(pageTitle: 'ระบบคุณภาพ', activeMenu: widget.route.menuCode,
      child: Container(color: dark ? const Color(0xff182322) : Colors.white, padding: const EdgeInsets.all(16),
        child: MediaQuery(data: media.copyWith(textScaler: TextScaler.linear(media.textScaler.scale(1) * (1 + (settings!['fontIncrease'] as num) / 100))),
          child: SingleChildScrollView(child: Wrap(spacing: 12, runSpacing: 12, children: [
            for (final route in QualityRoutes.implemented.where((r) => allowed.contains(r.menuCode)))
              SizedBox(width: 135, height: 120, child: OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: dark ? Colors.white : null, backgroundColor: dark ? const Color(0xff263937) : Colors.white),
                onPressed: () { if (route.menuCode == widget.route.menuCode) { setState(() => showMenu = false); } else { context.go(route.routePath); } },
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icons[route.menuCode]), const SizedBox(height: 8), Text(titles[route.menuCode]!, textAlign: TextAlign.center)]),
              )),
          ])))));
  }
}
