/// Default ignore patterns applied when scanning folders for sending.
const List<String> kDefaultIgnorePatterns = [
  '.DS_Store',
  'Thumbs.db',
  'desktop.ini',
  'node_modules',
  '.git',
];

class _IgnoreRule {
  final String? parentPrefix;
  final bool anchored;
  final bool dirOnly;
  final bool negated;
  final RegExp? singleSegmentRegex;
  final RegExp? relativePathRegex;

  const _IgnoreRule({
    required this.parentPrefix,
    required this.anchored,
    required this.dirOnly,
    required this.negated,
    this.singleSegmentRegex,
    this.relativePathRegex,
  });

  bool matches(String normalizedPath, {required bool isDirectory}) {
    final String scopedPath;
    if (parentPrefix != null && parentPrefix!.isNotEmpty) {
      if (normalizedPath == parentPrefix) {
        return false;
      }
      final prefixWithSlash = '$parentPrefix/';
      if (!normalizedPath.startsWith(prefixWithSlash)) {
        return false;
      }
      scopedPath = normalizedPath.substring(prefixWithSlash.length);
    } else {
      scopedPath = normalizedPath;
    }

    if (scopedPath.isEmpty) {
      return false;
    }

    final segments = scopedPath.split('/');
    if (anchored) {
      final pathRegex = relativePathRegex;
      if (pathRegex == null) {
        return false;
      }
      if (!dirOnly && pathRegex.hasMatch(scopedPath)) {
        return true;
      }
      // Matches any ancestor directory prefix (e.g. anchored "build" or "build/" ignores "build/out.js")
      for (var i = 0; i < segments.length; i++) {
        final isSegmentDir = i < segments.length - 1 || isDirectory;
        if (dirOnly && !isSegmentDir) {
          continue;
        }
        final prefix = segments.sublist(0, i + 1).join('/');
        if (pathRegex.hasMatch(prefix)) {
          return true;
        }
      }
      return false;
    }

    final segRegex = singleSegmentRegex;
    if (segRegex == null) {
      return false;
    }
    for (var i = 0; i < segments.length; i++) {
      final isSegmentDir = i < segments.length - 1 || isDirectory;
      if (dirOnly && !isSegmentDir) {
        continue;
      }
      if (segRegex.hasMatch(segments[i])) {
        return true;
      }
    }
    return false;
  }
}

class SendIgnore {
  static const String ignoreFileName = '.sendignore';
  final List<_IgnoreRule> _rules = [];

  SendIgnore({List<String> initialPatterns = const []}) {
    if (initialPatterns.isNotEmpty) {
      loadIgnoreContent(parentPath: null, ignoreContents: initialPatterns);
    }
  }

  static List<String> parsePatterns(String raw) {
    return raw
        .split(RegExp(r'[\r\n,]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
  }

  bool isIgnoreFile(String fileName) {
    return fileName == ignoreFileName;
  }

  void loadIgnoreContent({
    required String? parentPath,
    required List<String> ignoreContents,
  }) {
    final normalizedParent = _normalizePath(parentPath);
    for (final rawLine in ignoreContents) {
      final rule = _compileRule(rawLine, normalizedParent);
      if (rule != null) {
        _rules.add(rule);
      }
    }
  }

  bool isIgnored(String relativePath, {bool isDirectory = false}) {
    final normalized = _normalizePath(relativePath);
    if (normalized == null || normalized.isEmpty) {
      return false;
    }
    var ignored = false;
    for (final rule in _rules) {
      if (rule.matches(normalized, isDirectory: isDirectory)) {
        ignored = !rule.negated;
      }
    }
    return ignored;
  }

  static String? _normalizePath(String? path) {
    if (path == null) {
      return null;
    }
    var normalized = path.replaceAll('\\', '/').trim();
    while (normalized.startsWith('./')) {
      normalized = normalized.substring(2);
    }
    while (normalized.startsWith('/')) {
      normalized = normalized.substring(1);
    }
    while (normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    if (normalized.isEmpty || normalized == '.') {
      return null;
    }
    return normalized;
  }

  static _IgnoreRule? _compileRule(String rawLine, String? parentPrefix) {
    var pattern = rawLine.trim();
    if (pattern.isEmpty || pattern.startsWith('#')) {
      return null;
    }

    var negated = false;
    if (pattern.startsWith('!')) {
      negated = true;
      pattern = pattern.substring(1).trim();
      if (pattern.isEmpty) {
        return null;
      }
    }

    pattern = pattern.replaceAll('\\', '/');
    var dirOnly = false;
    if (pattern.endsWith('/')) {
      dirOnly = true;
      while (pattern.endsWith('/')) {
        pattern = pattern.substring(0, pattern.length - 1);
      }
      if (pattern.isEmpty) {
        return null;
      }
    }

    var anchored = false;
    if (pattern.startsWith('/')) {
      anchored = true;
      while (pattern.startsWith('/')) {
        pattern = pattern.substring(1);
      }
    } else if (pattern.contains('/')) {
      anchored = true;
    }

    if (pattern.isEmpty) {
      return null;
    }

    if (anchored) {
      return _IgnoreRule(
        parentPrefix: parentPrefix,
        anchored: true,
        dirOnly: dirOnly,
        negated: negated,
        relativePathRegex: _globToRegExp(pattern, anchoredPath: true),
      );
    }

    return _IgnoreRule(
      parentPrefix: parentPrefix,
      anchored: false,
      dirOnly: dirOnly,
      negated: negated,
      singleSegmentRegex: _globToRegExp(pattern, anchoredPath: false),
    );
  }

  static RegExp _globToRegExp(String glob, {required bool anchoredPath}) {
    final buf = StringBuffer('^');
    var i = 0;
    while (i < glob.length) {
      final ch = glob[i];
      if (ch == '*') {
        if (i + 1 < glob.length && glob[i + 1] == '*') {
          if (i + 2 < glob.length && glob[i + 2] == '/') {
            buf.write('(?:.*/)?');
            i += 3;
            continue;
          }
          buf.write('.*');
          i += 2;
          continue;
        }
        buf.write(anchoredPath ? '[^/]*' : '.*');
        i++;
      } else if (ch == '?') {
        buf.write(anchoredPath ? '[^/]' : '.');
        i++;
      } else {
        buf.write(RegExp.escape(ch));
        i++;
      }
    }
    buf.write(r'$');
    return RegExp(buf.toString());
  }
}
