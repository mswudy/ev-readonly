/// Field visibility rules for the cloud "更多数据" (raw payload) viewer.
///
/// The viewer intentionally hides credential / encryption / Wi-Fi / VIN
/// material, while keeping every ordinary telemetry field (including fields
/// such as `province` or `drivingMode` that merely contain similar letters).
library;

/// Keys that are sensitive only when the whole key equals one of these.
const Set<String> _sensitiveExactKeys = <String>{
  'vin',
  'vinno',
  'vincode',
  'frame',
  'frameno',
  'sn',
  'serialno',
};

/// Substrings that mark a key as sensitive wherever they appear.
const List<String> _sensitiveSubstrings = <String>[
  'token',
  'secret',
  'password',
  'encrypt',
  'wifiaddress',
  'authorization',
  'cookie',
  'signature',
];

/// Whether a raw vehicle-home field must be hidden from the "更多数据" view.
///
/// Hidden: VIN-like keys (`vin`, `vinNo`, `vinCode`, `frameNo`, `sn`, ...),
/// encryption material, Wi-Fi address/password links, tokens, secrets and
/// auth-related keys. Everything else is visible.
bool isSensitiveCloudField(String key) {
  final lower = key.trim().toLowerCase();
  if (lower.isEmpty) return true;
  if (_sensitiveExactKeys.contains(lower)) return true;
  // Vehicle VIN often appears as a prefixed/suffixed key (vehicleVin, vinNumber).
  if (lower.endsWith('vin') || lower.endsWith('vinnumber')) return true;
  for (final term in _sensitiveSubstrings) {
    if (lower.contains(term)) return true;
  }
  return false;
}

/// Inverse of [isSensitiveCloudField]: may this key be shown in the viewer?
bool isVisibleCloudField(String key) => !isSensitiveCloudField(key);
