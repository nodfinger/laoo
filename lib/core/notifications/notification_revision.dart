import 'package:flutter/foundation.dart';

// Contains no notification data; listeners reload using their own session.
final ValueNotifier<int> notificationRevision = ValueNotifier<int>(0);
