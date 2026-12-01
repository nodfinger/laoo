import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:go_router/go_router.dart';
import 'package:laoo_intranet/intranet_feature.dart';

import '../../../auth/presentation/pages/login_page.dart';
import '../../../auth/presentation/widgets/intranet_login_form.dart';
import '../../../../core/api/api_client.dart';
import '../../../../app/router/route_names.dart';
import '../../data/home_page_config.dart';
import 'landing_page.dart';
import 'external_home_frame.dart';

class HomePageEntry extends StatefulWidget {
  const HomePageEntry({
    super.key,
    this.service,
    this.openUrl,
    this.loadIntranet,
  });
  @visibleForTesting
  static HomePageConfigService Function() serviceFactory =
      HomePageConfigService.new;
  final HomePageConfigService? service;
  final Future<bool> Function(Uri uri)? openUrl;
  final Future<Map<String, dynamic>> Function()? loadIntranet;

  @override
  State<HomePageEntry> createState() => _HomePageEntryState();
}

class _HomePageEntryState extends State<HomePageEntry> {
  HomePageConfig? _config;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final config = await (widget.service ?? HomePageEntry.serviceFactory())
        .load();
    if (!mounted) return;
    if (config.mode == 2 &&
        config.externalUrl != null &&
        !config.showLoginButton) {
      try {
        final opened =
            await (widget.openUrl?.call(config.externalUrl!) ??
                launchUrl(config.externalUrl!, webOnlyWindowName: '_self'));
        if (opened) return;
      } catch (_) {
        // Display the existing landing page if opening the configured URL fails.
      }
      if (!mounted) return;
      setState(
        () => _config = const HomePageConfig(
          mode: 3,
          message: 'ไม่สามารถเปิด URL หน้าแรกได้ จึงแสดงหน้าค้นหาช่าง',
        ),
      );
      return;
    }
    setState(() => _config = config);
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) {
      return const _HomeLoadingPage();
    }
    if (config.mode == 1) {
      return LoginPage(homePageConfig: config, openUrl: widget.openUrl);
    }
    if (config.mode == 2 &&
        config.externalUrl != null &&
        config.showLoginButton) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: () => launchUrl(
                        config.externalUrl!,
                        webOnlyWindowName: '_blank',
                      ),
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('เปิดเว็บไซต์'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: () => context.go('/login'),
                      icon: const Icon(Icons.login),
                      label: const Text('เข้าสู่ระบบ'),
                    ),
                  ],
                ),
              ),
              Expanded(child: ExternalHomeFrame(url: config.externalUrl!)),
            ],
          ),
        ),
      );
    }
    if (config.mode == 4) {
      return _PublicIntranet(load: widget.loadIntranet);
    }
    if (config.message == null) return const LandingPage();
    return Column(
      children: [
        Material(
          color: Theme.of(context).colorScheme.errorContainer,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(config.message!, textAlign: TextAlign.center),
            ),
          ),
        ),
        const Expanded(child: LandingPage()),
      ],
    );
  }
}

class _HomeLoadingPage extends StatelessWidget {
  const _HomeLoadingPage();

  @override
  Widget build(BuildContext context) => const Scaffold(
    backgroundColor: Colors.white,
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 64,
            height: 64,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(child: CircularProgressIndicator(strokeWidth: 4)),
                Icon(Icons.access_time, size: 32, color: Color(0xFF147955)),
              ],
            ),
          ),
          SizedBox(height: 20),
          Text('โปรดรอสักครู่', style: TextStyle(fontSize: 20, color: Color(0xFF20312B))),
        ],
      ),
    ),
  );
}

class _PublicIntranet extends StatefulWidget {
  const _PublicIntranet({this.load});
  final Future<Map<String, dynamic>> Function()? load;
  @override
  State<_PublicIntranet> createState() => _PublicIntranetState();
}

class _PublicIntranetState extends State<_PublicIntranet> {
  final _api = ApiClient();
  late final Future<Map<String, dynamic>> _data;
  Duration? _alertDuration(Map<String, dynamic>? data) {
    final brand = data?['brand'];
    final seconds = brand is Map ? brand['alertSeconds'] : null;
    return seconds is num
        ? Duration(seconds: seconds.toInt().clamp(1, 3600))
        : null;
  }

  @override
  void initState() {
    super.initState();
    _data = widget.load?.call() ?? _fetch();
  }

  Future<Map<String, dynamic>> _fetch() async {
    final result = await _api.get('/api/intranet-public', authenticated: false);
    return result is Map
        ? Map<String, dynamic>.from(result)
        : <String, dynamic>{};
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _data,
    builder: (context, snapshot) => snapshot.connectionState != ConnectionState.done
        ? const _HomeLoadingPage()
        : PublicIntranetView(
      api: _api,
      data:
          snapshot.data ??
          (snapshot.hasError ? const {'error': true} : const {}),
      onLogin: () => context.go('/login'),
      topLoginBuilder: (_) => IntranetLoginForm(
        compact: true,
        alertDuration: _alertDuration(snapshot.data),
        onSuccess: (support) {
          if (context.mounted) {
            context.goNamed(
              support ? RouteNames.supportHome : RouteNames.authenticatedHome,
            );
          }
        },
      ),
      loginBuilder: (_) => IntranetLoginForm(
        alertDuration: _alertDuration(snapshot.data),
        onSuccess: (support) {
          if (context.mounted) {
            context.goNamed(
              support ? RouteNames.supportHome : RouteNames.authenticatedHome,
            );
          }
        },
      ),
    ),
  );
}
