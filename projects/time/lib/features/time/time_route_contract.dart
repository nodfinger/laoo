import 'package:laoo_shared_core/laoo_shared_core.dart';

abstract final class TimeProject {
  static const code = 'LAOO_TIME';
}

abstract final class TimeMenuGroups {
  static const attendance = '25';
  static const requests = '26';
  static const schedules = '27';
  static const setup = '28';
  static const periodsAndReports = '29';
  static const selfService = '30';
}

abstract final class TimeMenuCodes {
  static const attendanceEvents = '25001';
  static const attendanceResults = '25002';
  static const shiftTemplates = '27001';
  static const scheduleGroups = '27002';
  static const rotationPatterns = '27003';
  static const employeeSchedules = '27004';
  static const dutyRoster = '27005';
  static const employeeSettings = '28001';
  static const systemSettings = '28002';
  static const timeCorrectionProxy = '26001';
  static const timeApprovalInbox = '26002';
  static const onBehalfReasons = '28003';
  static const adjustmentReasons = '28004';
  static const leaveTypes = '28009';
  static const leaveEntitlementPolicies = '28010';
  static const leaveBalances = '28011';
  static const leaveReport = '28012';
  static const leaveRequests = '26003';
  static const leaveApprovalInbox = '26004';
  static const holidayCalendars = '28005';
  static const holidayDates = '28006';
  static const branchHolidayCalendars = '28007';
  static const branchHolidayExceptions = '28008';
  static const myTimeCorrections = '30001';
  static const myAttendanceHistory = '30002';
  static const myLeaveRequests = '30003';
  static const myLeaveBalance = '30004';
  static const attendancePeriodSchemes = '29001';
  static const attendancePeriodAssignments = '29002';
  static const attendancePeriods = '29003';
  static const attendanceSummaryReport = '29004';
  static const payrollExportProfiles = '28013';
  static const payrollExport = '25003';
  static const payrollExportHistory = '25004';
}

abstract final class TimeRouteNames {
  static const attendanceEvents = 'timeAttendanceEvents';
  static const attendanceResults = 'timeAttendanceResults';
  static const shiftTemplates = 'timeShiftTemplates';
  static const scheduleGroups = 'timeScheduleGroups';
  static const rotationPatterns = 'timeRotationPatterns';
  static const employeeSchedules = 'timeEmployeeSchedules';
  static const dutyRoster = 'timeDutyRoster';
  static const employeeSettings = 'timeEmployeeSettings';
  static const systemSettings = 'timeSystemSettings';
  static const timeCorrectionProxy = 'timeCorrectionProxy';
  static const timeApprovalInbox = 'timeApprovalInbox';
  static const onBehalfReasons = 'timeOnBehalfReasons';
  static const adjustmentReasons = 'timeAdjustmentReasons';
  static const leaveTypes = 'timeLeaveTypes';
  static const leaveEntitlementPolicies = 'timeLeaveEntitlementPolicies';
  static const leaveBalances = 'timeLeaveBalances';
  static const leaveReport = 'timeLeaveReport';
  static const leaveRequests = 'timeLeaveRequests';
  static const leaveApprovalInbox = 'timeLeaveApprovalInbox';
  static const holidayCalendars = 'timeHolidayCalendars';
  static const holidayDates = 'timeHolidayDates';
  static const branchHolidayCalendars = 'timeBranchHolidayCalendars';
  static const branchHolidayExceptions = 'timeBranchHolidayExceptions';
  static const myTimeCorrections = 'myTimeCorrections';
  static const myAttendanceHistory = 'myAttendanceHistory';
  static const myLeaveRequests = 'myLeaveRequests';
  static const myLeaveBalance = 'myLeaveBalance';
  static const attendancePeriodSchemes = 'timeAttendancePeriodSchemes';
  static const attendancePeriodAssignments = 'timeAttendancePeriodAssignments';
  static const attendancePeriods = 'timeAttendancePeriods';
  static const attendanceSummaryReport = 'timeAttendanceSummaryReport';
  static const payrollExportProfiles = 'timePayrollExportProfiles';
  static const payrollExport = 'timePayrollExport';
  static const payrollExportHistory = 'timePayrollExportHistory';
}

abstract final class TimeRoutePaths {
  static const attendanceEvents = '/company/time-attendance-events';
  static const attendanceResults = '/company/time-attendance-results';
  static const shiftTemplates = '/company/time-shift-templates';
  static const scheduleGroups = '/company/time-schedule-groups';
  static const rotationPatterns = '/company/time-rotation-patterns';
  static const employeeSchedules = '/company/time-employee-schedules';
  static const dutyRoster = '/company/time-duty-roster';
  static const employeeSettings = '/company/time-employee-settings';
  static const systemSettings = '/company/time-system-settings';
  static const timeCorrectionProxy = '/company/time-corrections';
  static const timeApprovalInbox = '/company/time-approval-inbox';
  static const onBehalfReasons = '/company/time-on-behalf-reasons';
  static const adjustmentReasons = '/company/time-adjustment-reasons';
  static const leaveTypes = '/company/time-leave-types';
  static const leaveEntitlementPolicies =
      '/company/time-leave-entitlement-policies';
  static const leaveBalances = '/company/time-leave-balances';
  static const leaveReport = '/company/time-leave-report';
  static const leaveRequests = '/company/time-leave-requests';
  static const leaveApprovalInbox = '/company/time-leave-approval-inbox';
  static const holidayCalendars = '/company/time-holiday-calendars';
  static const holidayDates = '/company/time-holiday-dates';
  static const branchHolidayCalendars =
      '/company/time-branch-holiday-calendars';
  static const branchHolidayExceptions =
      '/company/time-branch-holiday-exceptions';
  static const myTimeCorrections = '/company/my-time-corrections';
  static const myAttendanceHistory = '/company/my-attendance-history';
  static const myLeaveRequests = '/company/my-leave-requests';
  static const myLeaveBalance = '/company/my-leave-balance';
  static const attendancePeriodSchemes =
      '/company/time-attendance-period-schemes';
  static const attendancePeriodAssignments =
      '/company/time-attendance-period-assignments';
  static const attendancePeriods = '/company/time-attendance-periods';
  static const attendanceSummaryReport =
      '/company/time-attendance-summary-report';
  static const payrollExportProfiles = '/company/time-payroll-export-profiles';
  static const payrollExport = '/company/time-payroll-export';
  static const payrollExportHistory = '/company/time-payroll-export-history';
}

abstract final class TimeRoutes {
  static const dutyRoster = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.dutyRoster,
    screenType: 2,
    routeName: TimeRouteNames.dutyRoster,
    routePath: TimeRoutePaths.dutyRoster,
    isImplemented: true,
  );
  static const attendanceEvents = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.attendanceEvents,
    screenType: 3,
    routeName: TimeRouteNames.attendanceEvents,
    routePath: TimeRoutePaths.attendanceEvents,
    isImplemented: true,
  );

  static const attendanceResults = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.attendanceResults,
    screenType: 3,
    routeName: TimeRouteNames.attendanceResults,
    routePath: TimeRoutePaths.attendanceResults,
    isImplemented: true,
  );

  static const shiftTemplates = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.shiftTemplates,
    screenType: 1,
    routeName: TimeRouteNames.shiftTemplates,
    routePath: TimeRoutePaths.shiftTemplates,
    isImplemented: true,
  );

  static const scheduleGroups = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.scheduleGroups,
    screenType: 1,
    routeName: TimeRouteNames.scheduleGroups,
    routePath: TimeRoutePaths.scheduleGroups,
    isImplemented: true,
  );

  static const rotationPatterns = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.rotationPatterns,
    screenType: 1,
    routeName: TimeRouteNames.rotationPatterns,
    routePath: TimeRoutePaths.rotationPatterns,
    isImplemented: true,
  );

  static const employeeSchedules = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.employeeSchedules,
    screenType: 1,
    routeName: TimeRouteNames.employeeSchedules,
    routePath: TimeRoutePaths.employeeSchedules,
    isImplemented: true,
  );
  static const employeeSettings = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.employeeSettings,
    screenType: 2,
    routeName: TimeRouteNames.employeeSettings,
    routePath: TimeRoutePaths.employeeSettings,
    isImplemented: true,
  );

  static const systemSettings = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.systemSettings,
    screenType: 2,
    routeName: TimeRouteNames.systemSettings,
    routePath: TimeRoutePaths.systemSettings,
    isImplemented: true,
  );

  static const timeCorrectionProxy = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.timeCorrectionProxy,
    screenType: 1,
    routeName: TimeRouteNames.timeCorrectionProxy,
    routePath: TimeRoutePaths.timeCorrectionProxy,
    isImplemented: true,
  );
  static const timeApprovalInbox = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.timeApprovalInbox,
    screenType: 3,
    routeName: TimeRouteNames.timeApprovalInbox,
    routePath: TimeRoutePaths.timeApprovalInbox,
    isImplemented: true,
  );
  static const onBehalfReasons = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.onBehalfReasons,
    screenType: 1,
    routeName: TimeRouteNames.onBehalfReasons,
    routePath: TimeRoutePaths.onBehalfReasons,
    isImplemented: true,
  );
  static const adjustmentReasons = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.adjustmentReasons,
    screenType: 1,
    routeName: TimeRouteNames.adjustmentReasons,
    routePath: TimeRoutePaths.adjustmentReasons,
    isImplemented: true,
  );
  static const leaveTypes = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.leaveTypes,
    screenType: 1,
    routeName: TimeRouteNames.leaveTypes,
    routePath: TimeRoutePaths.leaveTypes,
    isImplemented: true,
  );
  static const leaveEntitlementPolicies = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.leaveEntitlementPolicies,
    screenType: 1,
    routeName: TimeRouteNames.leaveEntitlementPolicies,
    routePath: TimeRoutePaths.leaveEntitlementPolicies,
    isImplemented: true,
  );
  static const leaveBalances = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.leaveBalances,
    screenType: 3,
    routeName: TimeRouteNames.leaveBalances,
    routePath: TimeRoutePaths.leaveBalances,
    isImplemented: true,
  );
  static const leaveReport = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.leaveReport,
    screenType: 3,
    routeName: TimeRouteNames.leaveReport,
    routePath: TimeRoutePaths.leaveReport,
    isImplemented: true,
  );
  static const leaveRequests = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.leaveRequests,
    screenType: 4,
    routeName: TimeRouteNames.leaveRequests,
    routePath: TimeRoutePaths.leaveRequests,
    isImplemented: true,
  );
  static const leaveApprovalInbox = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.leaveApprovalInbox,
    screenType: 3,
    routeName: TimeRouteNames.leaveApprovalInbox,
    routePath: TimeRoutePaths.leaveApprovalInbox,
    isImplemented: true,
  );
  static const myLeaveRequests = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.myLeaveRequests,
    screenType: 4,
    routeName: TimeRouteNames.myLeaveRequests,
    routePath: TimeRoutePaths.myLeaveRequests,
    isImplemented: true,
  );
  static const myLeaveBalance = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.myLeaveBalance,
    screenType: 3,
    routeName: TimeRouteNames.myLeaveBalance,
    routePath: TimeRoutePaths.myLeaveBalance,
    isImplemented: true,
  );
  static const myTimeCorrections = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.myTimeCorrections,
    screenType: 4,
    routeName: TimeRouteNames.myTimeCorrections,
    routePath: TimeRoutePaths.myTimeCorrections,
    isImplemented: true,
  );
  static const myAttendanceHistory = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.myAttendanceHistory,
    screenType: 3,
    routeName: TimeRouteNames.myAttendanceHistory,
    routePath: TimeRoutePaths.myAttendanceHistory,
    isImplemented: true,
  );
  static const attendancePeriodSchemes = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.attendancePeriodSchemes,
    screenType: 1,
    routeName: TimeRouteNames.attendancePeriodSchemes,
    routePath: TimeRoutePaths.attendancePeriodSchemes,
    isImplemented: true,
  );
  static const attendancePeriodAssignments = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.attendancePeriodAssignments,
    screenType: 4,
    routeName: TimeRouteNames.attendancePeriodAssignments,
    routePath: TimeRoutePaths.attendancePeriodAssignments,
    isImplemented: true,
  );
  static const attendancePeriods = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.attendancePeriods,
    screenType: 3,
    routeName: TimeRouteNames.attendancePeriods,
    routePath: TimeRoutePaths.attendancePeriods,
    isImplemented: true,
  );
  static const holidayCalendars = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.holidayCalendars,
    screenType: 1,
    routeName: TimeRouteNames.holidayCalendars,
    routePath: TimeRoutePaths.holidayCalendars,
    isImplemented: true,
  );
  static const holidayDates = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.holidayDates,
    screenType: 1,
    routeName: TimeRouteNames.holidayDates,
    routePath: TimeRoutePaths.holidayDates,
    isImplemented: true,
  );
  static const branchHolidayCalendars = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.branchHolidayCalendars,
    screenType: 1,
    routeName: TimeRouteNames.branchHolidayCalendars,
    routePath: TimeRoutePaths.branchHolidayCalendars,
    isImplemented: true,
  );
  static const branchHolidayExceptions = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.branchHolidayExceptions,
    screenType: 1,
    routeName: TimeRouteNames.branchHolidayExceptions,
    routePath: TimeRoutePaths.branchHolidayExceptions,
    isImplemented: true,
  );
  static const attendanceSummaryReport = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.attendanceSummaryReport,
    screenType: 3,
    routeName: TimeRouteNames.attendanceSummaryReport,
    routePath: TimeRoutePaths.attendanceSummaryReport,
    isImplemented: true,
  );
  static const payrollExportProfiles = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.payrollExportProfiles,
    screenType: 1,
    routeName: TimeRouteNames.payrollExportProfiles,
    routePath: TimeRoutePaths.payrollExportProfiles,
    isImplemented: true,
  );
  static const payrollExport = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.payrollExport,
    screenType: 4,
    routeName: TimeRouteNames.payrollExport,
    routePath: TimeRoutePaths.payrollExport,
    isImplemented: true,
  );
  static const payrollExportHistory = FeatureRouteContract(
    projectCode: TimeProject.code,
    menuCode: TimeMenuCodes.payrollExportHistory,
    screenType: 3,
    routeName: TimeRouteNames.payrollExportHistory,
    routePath: TimeRoutePaths.payrollExportHistory,
    isImplemented: true,
  );

  static const all = <FeatureRouteContract>[
    dutyRoster,
    attendanceEvents,
    attendanceResults,
    shiftTemplates,
    scheduleGroups,
    rotationPatterns,
    employeeSchedules,
    employeeSettings,
    systemSettings,
    timeCorrectionProxy,
    timeApprovalInbox,
    onBehalfReasons,
    adjustmentReasons,
    leaveTypes,
    leaveEntitlementPolicies,
    leaveBalances,
    leaveReport,
    leaveRequests,
    leaveApprovalInbox,
    holidayCalendars,
    holidayDates,
    branchHolidayCalendars,
    branchHolidayExceptions,
    myTimeCorrections,
    myAttendanceHistory,
    myLeaveRequests,
    myLeaveBalance,
    attendancePeriodSchemes,
    attendancePeriodAssignments,
    attendancePeriods,
    attendanceSummaryReport,
    payrollExportProfiles,
    payrollExport,
    payrollExportHistory,
  ];

  static Iterable<FeatureRouteContract> get implemented =>
      all.where((route) => route.isImplemented);
}
