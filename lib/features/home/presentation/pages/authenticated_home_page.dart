import 'package:flutter/material.dart';
import 'package:laoo_service/service_feature.dart';

import '../../../../core/auth/app_auth_controller.dart';
import '../../../../core/api/api_client.dart';
import '../../../../core/api/api_exception.dart';
import '../../../support/presentation/widgets/support_workspace_shell.dart';
import '../../../partner/pages/partner_company_page.dart';
import '../../../company/item/pages/item_page.dart';

class AuthenticatedHomePage extends StatefulWidget {
  const AuthenticatedHomePage({super.key});

  @override
  State<AuthenticatedHomePage> createState() => _AuthenticatedHomePageState();
}

class _AuthenticatedHomePageState extends State<AuthenticatedHomePage> {
  @override
  void initState() {
    super.initState();
    if (appAuthController.takeLoginAnnouncements()) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showAnnouncements());
    }
  }

  Future<void> _showAnnouncements() async {
    final api = ApiClient();
    try {
      final response = await api.get(
        '/api/company/intranet/home',
        query: {'type': 'ANNOUNCEMENT'},
      );
      if (!mounted ||
          !appAuthController.isCompanyUser ||
          response is! Map ||
          response['items'] is! List) {
        return;
      }
      final announcements = (response['items'] as List)
          .whereType<Map>()
          .toList();
      if (announcements.isEmpty) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('ประกาศ'),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final item in announcements) ...[
                    Text(
                      '${item['title'] ?? ''}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text('${item['body'] ?? item['summary'] ?? ''}'),
                    const Divider(height: 24),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('ปิด'),
            ),
          ],
        ),
      );
    } catch (_) {
      // Users without Intranet access can continue to their normal home page.
    } finally {
      api.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = appAuthController.isPartnerUser
        ? WorkspaceMenuScope.partner
        : WorkspaceMenuScope.company;

    return SupportWorkspaceShell(
      pageTitle: appAuthController.isCompanyUser ? 'MyTask' : 'หน้าหลัก',
      activeMenu: 'home',
      menuScope: scope,
      child: appAuthController.isCompanyUser
          ? const _MyTaskContent()
          : const _DashboardContent(),
    );
  }
}

class _MyTaskContent extends StatefulWidget {
  const _MyTaskContent();

  @override
  State<_MyTaskContent> createState() => _MyTaskContentState();
}

class _MyTaskContentState extends State<_MyTaskContent> {
  final _api = ApiClient();
  List<Map<String, dynamic>> _announcements = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await _api.get(
        '/api/company/intranet/home',
        query: {'type': 'ANNOUNCEMENT'},
      );
      if (response is! Map || response['items'] is! List) {
        throw const FormatException();
      }
      final items = (response['items'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted) setState(() => _announcements = items);
    } on ApiException catch (e) {
      if (mounted) {
        setState(
          () => _error = e.isForbidden
              ? 'ไม่มีสิทธิ์ดูประกาศ กรุณาติดต่อผู้ดูแลระบบ'
              : 'โหลดประกาศไม่สำเร็จ กรุณาลองอีกครั้ง',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'โหลดประกาศไม่สำเร็จ กรุณาลองอีกครั้ง');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(Icons.task_alt, color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Text('MyTask', style: theme.textTheme.titleLarge),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.campaign_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text('ประกาศ', style: theme.textTheme.titleMedium),
                  ],
                ),
                const SizedBox(height: 12),
                if (_loading)
                  const Center(child: CircularProgressIndicator())
                else if (_error != null) ...[
                  Text(_error!),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('ลองอีกครั้ง'),
                    ),
                  ),
                ] else if (_announcements.isEmpty)
                  const Text('ไม่มีประกาศสำหรับคุณ')
                else
                  for (final item in _announcements) ...[
                    const Divider(thickness: .6),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${item['title'] ?? '-'}',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if ('${item['body'] ?? item['summary'] ?? ''}'
                              .trim()
                              .isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text('${item['body'] ?? item['summary']}'),
                          ],
                        ],
                      ),
                    ),
                  ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DashboardContent extends StatelessWidget {
  const _DashboardContent();

  @override
  Widget build(BuildContext context) {
    final session = appAuthController.session;
    return Container(
      color: const Color(0xFFF1F3F7),
      width: double.infinity,
      height: double.infinity,
      padding: const EdgeInsets.all(8),
      child: Card(
        color: Colors.white,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'หน้าหลัก',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'ยินดีต้อนรับ ${session?.displayName ?? session?.username ?? '-'}',
              ),
              const SizedBox(height: 24),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _InfoCard(
                    icon: Icons.badge_outlined,
                    label: 'ประเภทผู้ใช้งาน',
                    value: session?.userType ?? '-',
                  ),
                  _InfoCard(
                    icon: Icons.business_outlined,
                    label: 'บริษัท / Partner',
                    value: session?.partnerId != null
                        ? 'Partner #${session!.partnerId}'
                        : 'Company #${session?.companyId ?? '-'}',
                  ),
                  _InfoCard(
                    icon: Icons.folder_outlined,
                    label: 'Project',
                    value: session?.projectCode ?? '-',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 280,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Icon(
                icon,
                size: 32,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 4),
                    Text(
                      value,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CompanyModulePlaceholderPage extends StatelessWidget {
  const CompanyModulePlaceholderPage({
    required this.title,
    required this.menuScope,
    required this.activeMenu,
    super.key,
  });

  final String title;
  final WorkspaceMenuScope menuScope;
  final String activeMenu;

  @override
  Widget build(BuildContext context) {
    if (menuScope == WorkspaceMenuScope.company &&
        activeMenu == 'companyProducts') {
      return ItemPage(activeMenu: activeMenu);
    }
    if (menuScope == WorkspaceMenuScope.company &&
        activeMenu == 'companyCustomers') {
      return const CustomerPage();
    }
    if (menuScope == WorkspaceMenuScope.partner &&
        activeMenu == 'partnerCompanies') {
      return const PartnerCompanyPage();
    }
    return SupportWorkspaceShell(
      pageTitle: title,
      activeMenu: activeMenu,
      menuScope: menuScope,
      child: Center(child: Text('$title จะพัฒนาต่อในขั้นตอนถัดไป')),
    );
  }
}
