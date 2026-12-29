/// Versions of Cmpl Studio and CMPL. A CMPL server names the oldest version of Cmpl Studio it works with
/// (minClientVersions of its info), and this app knows the oldest CMPL it needs on a server.
library;

const appVersion = '1.0.0'; // as in pubspec.yaml, not that of cmpl

/// To raise only if this app sends something that an older server does not understand or handles in a wrong way, not
/// for each new version.
const minServerCmpl = '3.0.0';

/// The numbers of 3.0.0 or 3.0.0 (6ef5ea8), null if it is no version.
List<int>? _numbers(String? version) {
  final m = RegExp(r'^(\d+)(?:\.(\d+))?(?:\.(\d+))?').firstMatch(version ?? '');
  return m == null
      ? null
      : [for (var i = 1; i < 4; i++) int.parse(m[i] ?? '0')];
}

/// The commit in 3.0.0 (6ef5ea8), null if there is none.
String? _build(String version) =>
    RegExp(r'\((.+)\)$').firstMatch(version.trim())?[1];

/// Whether [a] is older than [b], false if one of them is unknown.
bool isOlder(String? a, String? b) {
  final x = _numbers(a), y = _numbers(b);
  if (x == null || y == null) return false;
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i] < y[i];
  }
  return false;
}

/// Whether the cmpl of a server is older than the [own] one or, with the same number, built from another commit.
bool isOlderOrOther(String server, String own) {
  if (isOlder(server, own)) return true;
  if (_numbers(server) == null || isOlder(own, server)) return false;
  final a = _build(server), b = _build(own);
  return a != null && b != null && a != b;
}
