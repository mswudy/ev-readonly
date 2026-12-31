/// Offline, pure parsers for the ZEEHO H5 sign-in page assets.
///
/// Nothing here executes JavaScript or touches the network. The sign-in page
/// ships its production H5 `appId` / `appSecret` as 16-bit binary groups in
/// the `VUE_APP_PRODUCTION_CONFIG` block of `app.<hash>.js`; each group's high
/// byte is an ASCII code and its low byte is always zero.
library;

/// A decoded production H5 credential pair. [toString] never exposes values.
class ExtractedH5Credentials {
  const ExtractedH5Credentials({required this.appId, required this.appSecret});

  final String appId;
  final String appSecret;

  @override
  bool operator ==(Object other) {
    return other is ExtractedH5Credentials &&
        other.appId == appId &&
        other.appSecret == appSecret;
  }

  @override
  int get hashCode => Object.hash(appId, appSecret);

  @override
  String toString() =>
      'ExtractedH5Credentials(appId: <redacted>, appSecret: <redacted>)';
}

/// Extracts the decoded `(appId, appSecret)` pair from the PRODUCTION config
/// block of the H5 JavaScript bundle.
///
/// Only `VUE_APP_PRODUCTION_CONFIG` is considered; the TEST and RELEASE
/// blocks are ignored even when they appear earlier in the file. Both the new
/// `i1` / `s1` field names and the legacy `appId` / `appSecret` names are
/// accepted, as are JavaScript string escapes (`\x22`, `\x20`, `\"`, ...) and
/// configs stored as JSON strings. Returns `null` when no production block is
/// found, when the values are malformed, or when the block carries conflicting
/// production values.
ExtractedH5Credentials? parseProductionH5Credentials(String jsText) {
  if (jsText.isEmpty) {
    return null;
  }
  // Normal bundles are parsed as written. Some builds embed the whole config
  // as an escaped string (\x22, \x7b, \x3a, ...), so a second pass parses an
  // unescaped copy of the text when the first pass finds nothing usable.
  return _parseProductionIn(jsText) ??
      _parseProductionIn(_unescapeJsLoose(jsText));
}

ExtractedH5Credentials? _parseProductionIn(String jsText) {
  const marker = 'VUE_APP_PRODUCTION_CONFIG';
  var searchFrom = 0;
  while (true) {
    final index = jsText.indexOf(marker, searchFrom);
    if (index < 0) {
      return null;
    }
    searchFrom = index + marker.length;
    final valueText = _configValueText(jsText, searchFrom);
    if (valueText == null) {
      continue;
    }
    final parsed = _parseCredentialFields(valueText);
    if (parsed != null) {
      return parsed;
    }
  }
}

/// Picks the URL of the `app.<hash>.js` entry bundle from the sign-in page
/// HTML.
///
/// Absolute, protocol-relative and relative references are recognized. When
/// [pageUrl] is given, relative and protocol-relative results are resolved
/// against it; without it a protocol-relative reference defaults to `https:`
/// and a relative reference is returned as written. Common non-bundle names
/// such as `app.config.js` are ignored. Returns `null` when no candidate is
/// found.
String? pickH5AppScriptUrl(String pageHtml, {String? pageUrl}) {
  if (pageHtml.trim().isEmpty) {
    return null;
  }
  final text = pageHtml
      .replaceAll('&amp;', '&')
      .replaceAll(r'\/', '/')
      .replaceAll(r'\u002F', '/')
      .replaceAll(r'\u002f', '/')
      .replaceAll(r'\x2F', '/')
      .replaceAll(r'\x2f', '/');

  final absolutePattern = RegExp(
    r'''(?:https?:)?//[^\s"'<>()\\]*?/app\.[A-Za-z0-9_-]{4,}\.js(?:\?[^\s"'<>()\\]*)?''',
  );
  final relativePattern = RegExp(
    r'''["'(\s=]((?:\.{0,2}/)?[^\s"'<>()\\]*?app\.[A-Za-z0-9_-]{4,}\.js(?:\?[^\s"'<>()\\]*)?)''',
  );
  final barePattern = RegExp(
    r'''app\.[A-Za-z0-9_-]{4,}\.js(?:\?[^\s"'<>()\\]*)?''',
  );

  final candidates = <String>[];
  for (final match in absolutePattern.allMatches(text)) {
    candidates.add(match.group(0)!);
  }
  for (final match in relativePattern.allMatches(text)) {
    candidates.add(match.group(1)!);
  }
  for (final match in barePattern.allMatches(text)) {
    candidates.add(match.group(0)!);
  }

  for (final candidate in candidates) {
    if (!_isLikelyAppBundle(candidate)) {
      continue;
    }
    return _resolveUrl(candidate, pageUrl);
  }
  return null;
}

const Set<String> _nonHashNames = <String>{
  'config',
  'runtime',
  'vendor',
  'vendors',
  'chunk',
  'main',
  'polyfills',
  'test',
  'preload',
  'manifest',
  'app',
  'entry',
  'index',
};

bool _isLikelyAppBundle(String candidate) {
  final path = candidate.split('?').first;
  final fileName = path.substring(path.lastIndexOf('/') + 1);
  if (!fileName.startsWith('app.') || !fileName.endsWith('.js')) {
    return false;
  }
  final middle = fileName.substring(4, fileName.length - 3);
  return middle.isNotEmpty && !_nonHashNames.contains(middle.toLowerCase());
}

String _resolveUrl(String found, String? pageUrl) {
  if (found.startsWith('https://') || found.startsWith('http://')) {
    return found;
  }
  if (found.startsWith('//')) {
    final base = pageUrl == null ? null : Uri.tryParse(pageUrl);
    if (base != null && base.scheme.isNotEmpty) {
      return '${base.scheme}:$found';
    }
    return 'https:$found';
  }
  if (pageUrl != null) {
    final base = Uri.tryParse(pageUrl);
    if (base != null) {
      return base.resolve(found).toString();
    }
  }
  return found;
}

String? _configValueText(String js, int from) {
  var i = from;
  while (i < js.length && _isJsWhitespace(js.codeUnitAt(i))) {
    i++;
  }
  // Closing quote/bracket of the property name when the marker was quoted.
  while (i < js.length &&
      (js[i] == '"' ||
          js[i] == "'" ||
          js[i] == '`' ||
          js[i] == ']' ||
          js[i] == ')')) {
    i++;
    while (i < js.length && _isJsWhitespace(js.codeUnitAt(i))) {
      i++;
    }
  }
  if (i >= js.length) {
    return null;
  }
  if (js[i] == ':' || js[i] == '=') {
    i++;
    while (i < js.length && _isJsWhitespace(js.codeUnitAt(i))) {
      i++;
    }
  }
  if (i >= js.length) {
    return null;
  }
  final first = js[i];
  if (first == '{') {
    final block = _extractBalanced(js, i);
    return block == null ? null : _unescapeJsLoose(block);
  }
  if (first == '"' || first == "'" || first == '`') {
    final literal = _readStringLiteral(js, i);
    return literal == null ? null : _unescapeJsLoose(literal);
  }
  return null;
}

/// Returns the substring from [openIndex] through the matching closing brace,
/// skipping braces inside string literals.
String? _extractBalanced(String js, int openIndex) {
  var depth = 0;
  var i = openIndex;
  String? quote;
  while (i < js.length) {
    final char = js[i];
    if (quote != null) {
      if (char == '\\') {
        i += 2;
        continue;
      }
      if (char == quote) {
        quote = null;
      }
      i++;
      continue;
    }
    if (char == '"' || char == "'" || char == '`') {
      quote = char;
      i++;
      continue;
    }
    if (char == '{') {
      depth++;
    } else if (char == '}') {
      depth--;
      if (depth == 0) {
        return js.substring(openIndex, i + 1);
      }
    }
    i++;
  }
  return null;
}

/// Returns the raw (still escaped) contents of the string literal that starts
/// at [quoteIndex], or `null` when it is not terminated.
String? _readStringLiteral(String js, int quoteIndex) {
  final quote = js[quoteIndex];
  final buffer = StringBuffer();
  var i = quoteIndex + 1;
  while (i < js.length) {
    final char = js[i];
    if (char == '\\') {
      if (i + 1 >= js.length) {
        return null;
      }
      buffer.write(char);
      buffer.write(js[i + 1]);
      i += 2;
      continue;
    }
    if (char == quote) {
      return buffer.toString();
    }
    buffer.write(char);
    i++;
  }
  return null;
}

String _unescapeJsLoose(String text) {
  final out = StringBuffer();
  var i = 0;
  while (i < text.length) {
    final char = text[i];
    if (char != '\\' || i + 1 >= text.length) {
      out.write(char);
      i++;
      continue;
    }
    final next = text[i + 1];
    if (next == 'n') {
      out.write('\n');
      i += 2;
    } else if (next == 'r') {
      out.write('\r');
      i += 2;
    } else if (next == 't') {
      out.write('\t');
      i += 2;
    } else if (next == 'b') {
      out.write('\b');
      i += 2;
    } else if (next == 'f') {
      out.write('\f');
      i += 2;
    } else if (next == 'v') {
      out.write('\v');
      i += 2;
    } else if (next == '0') {
      out.writeCharCode(0);
      i += 2;
    } else if (next == 'x') {
      final hex = (i + 4 <= text.length) ? text.substring(i + 2, i + 4) : '';
      final code = hex.length == 2 ? int.tryParse(hex, radix: 16) : null;
      if (code != null) {
        out.writeCharCode(code);
        i += 4;
      } else {
        out.write(char);
        i++;
      }
    } else if (next == 'u') {
      var consumed = false;
      if (i + 2 < text.length && text[i + 2] == '{') {
        final end = text.indexOf('}', i + 3);
        if (end > i + 3 && end - (i + 3) <= 6) {
          final code = int.tryParse(text.substring(i + 3, end), radix: 16);
          if (code != null && code <= 0x10FFFF) {
            out.write(String.fromCharCode(code));
            i = end + 1;
            consumed = true;
          }
        }
      } else {
        final hex = (i + 6 <= text.length) ? text.substring(i + 2, i + 6) : '';
        final code = hex.length == 4 ? int.tryParse(hex, radix: 16) : null;
        if (code != null) {
          out.writeCharCode(code);
          i += 6;
          consumed = true;
        }
      }
      if (!consumed) {
        out.write(char);
        i++;
      }
    } else {
      // Covers \" \' \\ \/ and unknown escapes (the backslash is dropped).
      out.write(next);
      i += 2;
    }
  }
  return out.toString();
}

ExtractedH5Credentials? _parseCredentialFields(String block) {
  final fieldPattern = RegExp(
    r'''(?:^|[^A-Za-z0-9_$])["']?(i1|s1|appId|appSecret)["']?\s*:\s*(?:"([^"]*)"|'([^']*)')''',
  );
  final appIds = <String>{};
  final secrets = <String>{};
  for (final match in fieldPattern.allMatches(block)) {
    final key = match.group(1)!;
    final rawValue = match.group(2) ?? match.group(3) ?? '';
    final decoded = _decodeValue(rawValue);
    if (decoded == null) {
      continue;
    }
    if (key == 'i1' || key == 'appId') {
      appIds.add(decoded);
    } else {
      secrets.add(decoded);
    }
  }
  if (appIds.length != 1 || secrets.length != 1) {
    return null;
  }
  final appId = appIds.single;
  final appSecret = secrets.single;
  if (!RegExp(r'^[A-Za-z0-9]{8}$').hasMatch(appId) ||
      !RegExp(r'^(?:[A-Za-z0-9]{32}|[A-Za-z0-9]{40})$').hasMatch(appSecret)) {
    return null;
  }
  return ExtractedH5Credentials(appId: appId, appSecret: appSecret);
}

/// Decodes a 16-bit-group binary value to ASCII. Values that are not binary
/// are accepted as already-plain text (length and charset are validated by
/// the caller).
String? _decodeValue(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final normalized = trimmed.replaceAll(RegExp(r'[\s\u00A0]+'), ' ');
  if (!RegExp(r'^[01 ]+$').hasMatch(normalized)) {
    return trimmed;
  }
  var groups = normalized
      .split(' ')
      .where((group) => group.isNotEmpty)
      .toList();
  if (groups.length == 1 &&
      groups.first.length > 16 &&
      groups.first.length % 16 == 0) {
    final data = groups.first;
    groups = <String>[
      for (var i = 0; i < data.length; i += 16) data.substring(i, i + 16),
    ];
  }
  final buffer = StringBuffer();
  for (final group in groups) {
    if (group.length != 16) {
      return null;
    }
    final value = int.tryParse(group, radix: 2);
    if (value == null || (value & 0xFF) != 0) {
      return null;
    }
    final code = value >> 8;
    if (code < 0x20 || code > 0x7E) {
      return null;
    }
    buffer.writeCharCode(code);
  }
  return buffer.toString();
}

bool _isJsWhitespace(int codeUnit) {
  return codeUnit == 0x20 ||
      codeUnit == 0x09 ||
      codeUnit == 0x0A ||
      codeUnit == 0x0D ||
      codeUnit == 0x0C ||
      codeUnit == 0xA0;
}
