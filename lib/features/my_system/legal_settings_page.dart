import 'package:flutter/material.dart';
import '../../app/theme/laoo_design_tokens.dart';
import '../../core/navigation/navigation_menu_repository.dart';
import '../support/presentation/widgets/support_workspace_shell.dart';
import 'approval_assignment_page.dart';
import 'menu_data_access_page.dart';
import 'travel_responsibility_settings.dart';
import '../support/document_number_format/document_number_format_page.dart';

class LegalSettingsPage extends StatelessWidget {
  const LegalSettingsPage({super.key});

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: NavigationMenuRepository().findMenu(menuCode: '70001'),
    builder: (context, snapshot) {
      final title = snapshot.data?.name ?? 'กำหนดค่าระบบ';
      return SupportWorkspaceShell(
        pageTitle: title,
        activeMenu: 'mySystemLegalSettings',
        menuScope: WorkspaceMenuScope.company,
        child: Padding(
          padding: const EdgeInsets.all(LaooLayout.cardMargin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: WorkspacePageTitle(
                    title: title,
                    favoriteKey: 'mySystemLegalSettings',
                  ),
                ),
              ),
              const SizedBox(height: LaooLayout.cardSpacing),
              const Expanded(
                child: Card(
                  margin: EdgeInsets.zero,
                  child: DefaultTabController(
                    length: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TabBar(
                          isScrollable: true,
                          tabAlignment: TabAlignment.start,
                          tabs: [
                            Tab(text: 'กำหนดความรับผิดชอบ'),
                            Tab(text: 'การเข้าถึงข้อมูล'),
                            Tab(text: 'กำหนดการอนุมัติ'),
                            Tab(text: 'ลำดับข้อมูล'),
                          ],
                        ),
                        Expanded(
                          child: TabBarView(
                            children: [
                              TravelResponsibilitySettings(
                                apiPath:
                                    '/api/company/legal-settings/responsibility',
                              ),
                              SingleChildScrollView(
                                child: MenuDataAccessPage(menuCode: '70002'),
                              ),
                              ApprovalAssignmentPage(
                                embedded: true,
                                menuCode: '70002',
                              ),
                              DocumentNumberFormatPage(
                                embedded: true,
                                menuCode: '70002',
                              ),
                            ],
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
    },
  );
}
