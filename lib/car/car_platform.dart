import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

/// Resolves "is this the iOS build?" for the offline car edition.
///
/// Every non-iOS target keeps the existing Android behaviour, including the
/// host tests. [override] lets tests exercise the iOS path explicitly without
/// having to run on an iPhone.
bool carIsIOS([bool? override]) {
  if (override != null) return override;
  return !kIsWeb && Platform.isIOS;
}
