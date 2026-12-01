/// Extracts explicit list entries without treating ordinary paragraphs as choices.
({String text, List<String> options}) assistantListOptions(String message) {
  final lines = message.split('\n');
  final marker = RegExp(r'^\s*(?:\d+[.)]|[-•])\s+(.+?)\s*$');
  final marked = <int, String>{};
  final tabular = <int, String>{};
  for (var i = 0; i < lines.length; i++) {
    final match = marker.firstMatch(lines[i]);
    if (match != null) {
      marked[i] = match.group(1)!;
    } else if (lines[i].contains(' • ')) {
      tabular[i] = lines[i].trim();
    }
  }
  final selected = marked.isNotEmpty
      ? marked
      : (tabular.isNotEmpty && lines.length > tabular.length
            ? tabular
            : <int, String>{});
  if (selected.isEmpty) return (text: message, options: const []);
  return (
    text: [
      for (var i = 0; i < lines.length; i++)
        if (!selected.containsKey(i)) lines[i],
    ].join('\n').trim(),
    options: selected.values.toList(growable: false),
  );
}
