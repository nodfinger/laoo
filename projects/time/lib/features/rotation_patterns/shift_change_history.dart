import 'package:flutter/material.dart';
import '../employee_schedules/employee_schedule_models.dart';
import '../employee_schedules/employee_schedule_repository.dart';
import '../time/time_feature_host.dart';

class ShiftChangeHistory extends StatefulWidget {
  const ShiftChangeHistory({
    super.key,
    required this.repo,
    required this.options,
    required this.searchOption,
  });
  final EmployeeScheduleRepository repo;
  final ScheduleLookups options;
  final Future<int?> Function(BuildContext, String, List<ScheduleOption>)
  searchOption;

  @override
  State<ShiftChangeHistory> createState() => _ShiftChangeHistoryState();
}

class _ShiftChangeHistoryState extends State<ShiftChangeHistory> {
  late DateTime from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime to = DateUtils.dateOnly(DateTime.now());
  int? department;
  int? employee;
  List<ScheduleOption> employees = [];
  List<Map<String, dynamic>> rows = [];
  bool loading = false;
  String? error;
  int requestId = 0;

  @override
  void initState() {
    super.initState();
    selectDepartment(widget.options.departments.firstOrNull?.id);
  }

  Future<void> load() async {
    final request = ++requestId;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await widget.repo.overrideHistory(
        from: from,
        to: to,
        departmentId: department,
        employeeId: employee,
      );
      result.sort((a, b) {
        final byDepartment = (a['department']?.toString() ?? '').compareTo(
          b['department']?.toString() ?? '',
        );
        if (byDepartment != 0) return byDepartment;
        final byEmployee = (a['employee']?.toString() ?? '').compareTo(
          b['employee']?.toString() ?? '',
        );
        if (byEmployee != 0) return byEmployee;
        final byWorkDate = (b['workDate']?.toString() ?? '').compareTo(
          a['workDate']?.toString() ?? '',
        );
        if (byWorkDate != 0) return byWorkDate;
        return (b['changedAt']?.toString() ?? '').compareTo(
          a['changedAt']?.toString() ?? '',
        );
      });
      if (mounted && request == requestId)
        setState(() {
          rows = result;
          loading = false;
        });
    } catch (e) {
      if (mounted && request == requestId)
        setState(() {
          error = timeErrorText(e);
          loading = false;
        });
    }
  }

  Future<void> chooseDate(bool start) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: start ? from : to,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          datePickerTheme: Theme.of(
            context,
          ).datePickerTheme.copyWith(backgroundColor: Colors.white),
        ),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        from = picked;
        if (from.isAfter(to)) to = from;
      } else {
        to = picked;
        if (to.isBefore(from)) from = to;
      }
    });
    await load();
  }

  String date(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';
  String changed(Object? value) {
    final d = DateTime.tryParse(value?.toString() ?? '');
    return d == null
        ? '-'
        : '${date(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Future<void> selectDepartment(int? value) async {
    setState(() {
      department = value;
      employee = null;
      employees = [];
    });
    try {
      final options = await widget.repo.lookups(departmentId: value);
      if (!mounted || department != value) return;
      setState(() => employees = options.employees);
      await load();
    } catch (e) {
      if (mounted) setState(() => error = timeErrorText(e));
    }
  }

  void selectEmployee(int? value) {
    setState(() => employee = value);
    load();
  }

  IconButton searchFilter(
    String label,
    List<ScheduleOption> options,
    ValueChanged<int> select,
  ) {
    return IconButton(
      tooltip: 'ค้นหา$label',
      icon: const Icon(Icons.search),
      onPressed: () async {
        final id = await widget.searchOption(context, label, options);
        if (mounted && id != null) select(id);
      },
    );
  }

  String workDate(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    return parsed == null ? '-' : date(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final primary = timeUiTokens.primaryColor;
    final separator = BorderSide(
      color: Theme.of(context).dividerColor,
      width: 0.6,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'ประวัติการเปลี่ยนกะ',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            OutlinedButton.icon(
              onPressed: () => chooseDate(true),
              icon: const Icon(Icons.calendar_today),
              label: Text('ตั้งแต่ ${date(from)}'),
            ),
            OutlinedButton.icon(
              onPressed: () => chooseDate(false),
              icon: const Icon(Icons.calendar_today),
              label: Text('ถึง ${date(to)}'),
            ),
            SizedBox(
              width: 250,
              child: DropdownButtonFormField<int>(
                key: ValueKey(('historyDepartment', department)),
                initialValue: department,
                isExpanded: true,
                decoration: InputDecoration(
                  suffixIcon: searchFilter(
                    'แผนก',
                    widget.options.departments,
                    selectDepartment,
                  ),
                  labelText: 'แผนก',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<int>(
                    value: null,
                    child: Text('ทุกแผนก'),
                  ),
                  for (final item in widget.options.departments)
                    DropdownMenuItem(
                      value: item.id,
                      child: Text(item.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: selectDepartment,
              ),
            ),
            SizedBox(
              width: 300,
              child: DropdownButtonFormField<int>(
                key: ValueKey(('historyEmployee', department, employee)),
                initialValue: employee,
                isExpanded: true,
                decoration: InputDecoration(
                  suffixIcon: searchFilter(
                    'พนักงาน',
                    employees,
                    selectEmployee,
                  ),
                  labelText: 'พนักงาน',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<int>(
                    value: null,
                    child: Text('ทุกคน'),
                  ),
                  for (final item in employees)
                    DropdownMenuItem(
                      value: item.id,
                      child: Text(item.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: selectEmployee,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (loading) const LinearProgressIndicator(),
        if (error != null)
          Text(error!, style: const TextStyle(color: Colors.red)),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SingleChildScrollView(
              child: DataTable(
                headingRowColor: WidgetStatePropertyAll(
                  primary.withValues(alpha: .12),
                ),
                headingTextStyle: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(
                      color: primary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                border: TableBorder(
                  horizontalInside: separator,
                  bottom: separator,
                ),
                dividerThickness: 0,
                horizontalMargin: 8,
                columnSpacing: 20,
                columns: const [
                  DataColumn(label: SizedBox(width: 120, child: Text('แผนก'))),
                  DataColumn(
                    label: SizedBox(width: 190, child: Text('พนักงาน')),
                  ),
                  DataColumn(
                    label: SizedBox(width: 100, child: Text('วันที่ทำงาน')),
                  ),
                  DataColumn(
                    label: SizedBox(
                      width: 150,
                      child: Text('วันที่–เวลาเปลี่ยน'),
                    ),
                  ),
                  DataColumn(
                    label: SizedBox(width: 110, child: Text('กะเดิม')),
                  ),
                  DataColumn(
                    label: SizedBox(width: 110, child: Text('กะใหม่')),
                  ),
                  DataColumn(
                    label: SizedBox(width: 65, child: Text('วันหยุด')),
                  ),
                  DataColumn(
                    label: SizedBox(width: 150, child: Text('ผู้เปลี่ยน')),
                  ),
                  DataColumn(
                    label: SizedBox(width: 180, child: Text('หมายเหตุ')),
                  ),
                ],
                rows: [
                  for (final row in rows)
                    DataRow(
                      cells: [
                        DataCell(Text(row['department']?.toString() ?? '-')),
                        DataCell(Text(row['employee']?.toString() ?? '-')),
                        DataCell(Text(workDate(row['workDate']))),
                        DataCell(Text(changed(row['changedAt']))),
                        DataCell(
                          Text(
                            row['oldIsDayOff'] == true
                                ? 'วันหยุด'
                                : row['oldShift']?.toString() ?? '-',
                          ),
                        ),
                        DataCell(
                          Text(
                            row['newIsDayOff'] == true
                                ? 'วันหยุด'
                                : row['newShift']?.toString() ?? '-',
                          ),
                        ),
                        DataCell(
                          row['newIsDayOff'] == true
                              ? const Icon(Icons.check, color: Colors.red)
                              : const SizedBox.shrink(),
                        ),
                        DataCell(Text(row['changedBy']?.toString() ?? '-')),
                        DataCell(Text(row['reason']?.toString() ?? '')),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
        if (!loading && error == null && rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('ไม่พบประวัติตามเงื่อนไขที่เลือก'),
          ),
      ],
    );
  }
}
