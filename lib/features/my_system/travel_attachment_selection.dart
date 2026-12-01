import 'package:file_picker/file_picker.dart';

({List<PlatformFile> accepted, List<PlatformFile> rejected}) validateTravelAttachments(
  List<PlatformFile> files, {
  required int pendingBytes,
}) {
  final accepted = <PlatformFile>[];
  final rejected = <PlatformFile>[];
  var total = pendingBytes;
  for (final file in files) {
    if (file.bytes == null || file.size <= 0 || file.size > 2000000 || total + file.size > 20000000) {
      rejected.add(file);
    } else {
      accepted.add(file);
      total += file.size;
    }
  }
  return (accepted: accepted, rejected: rejected);
}
