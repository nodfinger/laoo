import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';

import '../employee_schedules/employee_schedule_repository.dart';
import '../time/time_feature_host.dart';
import '../time/time_route_contract.dart';
import 'weekly_roster_dialog.dart';

class DutyRosterPage extends StatefulWidget {
  const DutyRosterPage({super.key});

  @override
  State<DutyRosterPage> createState() => _DutyRosterPageState();
}

class _DutyRosterPageState extends State<DutyRosterPage> {
  late final JsonApiClient api = createTimeApiClient();

  @override
  void dispose() {
    disposeTimeApiClient(api);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => buildTimeWorkspaceShell(
    pageTitle: 'ลงเวลาแบบเข้าเวร',
    activeMenu: TimeMenuCodes.dutyRoster,
    child: WeeklyRosterDialog.page(
      repository: EmployeeScheduleRepository(api),
      title: 'ลงเวลาแบบเข้าเวร',
    ),
  );
}
