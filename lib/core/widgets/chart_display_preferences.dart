import 'package:flutter/material.dart';

const chartModes = <String, (String, IconData)>{
  'horizontal': ('แท่งนอน', Icons.horizontal_split),
  'vertical': ('แท่งตั้ง', Icons.bar_chart),
  'circle': ('วงกลม', Icons.pie_chart_outline),
  'line': ('เส้น', Icons.show_chart),
};

String normalizeChartMode(Object? value) {
  final mode = value?.toString().trim().toLowerCase();
  return chartModes.containsKey(mode) ? mode! : 'horizontal';
}

final userDefaultChartModeNotifier = ValueNotifier<String>('horizontal');

Widget chartModeLabel(String mode) {
  final option = chartModes[normalizeChartMode(mode)]!;
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(option.$2, size: 20),
      const SizedBox(width: 8),
      Text(option.$1),
    ],
  );
}
