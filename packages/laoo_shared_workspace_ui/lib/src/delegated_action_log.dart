import 'package:flutter/material.dart';

class DelegatedActionLog extends StatelessWidget {
  const DelegatedActionLog({
    super.key,
    required this.event,
    required this.action,
    required this.time,
  });
  final Map event;
  final String action;
  final String time;

  @override
  Widget build(BuildContext context) {
    final owner = event['onBehalfOf'];
    if (owner == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        'แทน',
        style: TextStyle(
          color: Theme.of(context).colorScheme.onPrimaryContainer,
        ),
      ),
    );
  }
}
