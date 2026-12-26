// Formula text: Excel stores English function names, commas and decimal points.
// Functions added after Excel 2007 carry a prefix in the file that no user ever sees.

import 'formula_names_de.dart';

final _future = _words(
  '''
  ACOT ACOTH AGGREGATE ANCHORARRAY ARABIC ARRAYTOTEXT BASE BETA.DIST BETA.INV BINOM.DIST BINOM.DIST.RANGE
  BINOM.INV BITAND BITLSHIFT BITOR BITRSHIFT BITXOR BYCOL BYROW CEILING.MATH CEILING.PRECISE CHISQ.DIST
  CHISQ.DIST.RT CHISQ.INV CHISQ.INV.RT CHISQ.TEST CHOOSECOLS CHOOSEROWS COMBINA CONCAT CONFIDENCE.NORM
  CONFIDENCE.T COT COTH COVARIANCE.P COVARIANCE.S CSC CSCH DAYS DECIMAL DETECTLANGUAGE DROP ENCODEURL
  ERF.PRECISE ERFC.PRECISE EXPAND EXPON.DIST F.DIST F.DIST.RT F.INV F.INV.RT F.TEST FILTERXML FLOOR.MATH
  FLOOR.PRECISE FORECAST.ETS FORECAST.ETS.CONFINT FORECAST.ETS.SEASONALITY FORECAST.ETS.STAT FORECAST.LINEAR
  FORMULATEXT GAMMA GAMMA.DIST GAMMA.INV GAMMALN.PRECISE GAUSS GROUPBY HSTACK HYPGEOM.DIST IFNA IFS IMAGE
  IMCOSH IMCOT IMCSC IMCSCH IMPORTCSV IMPORTTEXT IMSEC IMSECH IMSINH IMTAN ISFORMULA ISOMITTED ISOWEEKNUM
  LAMBDA LET LOGNORM.DIST LOGNORM.INV MAKEARRAY MAP MAXIFS MINIFS MODE.MULT MODE.SNGL MUNIT NEGBINOM.DIST
  NORM.DIST NORM.INV NORM.S.DIST NORM.S.INV NUMBERVALUE PDURATION PERCENTILE.EXC PERCENTILE.INC PERCENTOF
  PERCENTRANK.EXC PERCENTRANK.INC PERMUTATIONA PHI PIVOTBY POISSON.DIST QUARTILE.EXC QUARTILE.INC QUERYSTRING
  RANDARRAY RANK.AVG RANK.EQ REDUCE REGEXEXTRACT REGEXREPLACE REGEXTEST RRI SCAN SEC SECH SEQUENCE SHEET
  SHEETS SINGLE SKEW.P SORTBY STDEV.P STDEV.S STOCKHISTORY SWITCH T.DIST T.DIST.2T T.DIST.RT T.INV T.INV.2T
  T.TEST TAKE TEXTAFTER TEXTBEFORE TEXTJOIN TEXTSPLIT TOCOL TOROW TRANSLATE TRIMRANGE UNICHAR UNICODE UNIQUE
  VALUETOTEXT VAR.P VAR.S VSTACK WEBSERVICE WEIBULL.DIST WRAPCOLS WRAPROWS XLOOKUP XMATCH XOR Z.TEST''',
);

final _worksheet = _words('''
  FILTER SORT''');

Set<String> _words(String s) => s.trim().split(RegExp(r'\s+')).toSet();

final _prefix = RegExp(r'_xl(fn|ws)\.', caseSensitive: false);
// strings, quoted sheet names, then identifiers
final _token = RegExp(
  r'''"(?:[^"]|"")*"|'(?:[^']|'')*'|[A-Za-z_\\$\u00C0-\uFFFF][A-Za-z0-9_.\\$\u00C0-\uFFFF]*''',
);
final _cell = RegExp(r'^\$?[A-Za-z]{1,3}\$?[0-9]+$');

String _map(String formula, String Function(String word, String next) f) =>
    formula.replaceAllMapped(_token, (m) {
      final w = m[0]!;
      return w.startsWith('"') || w.startsWith("'")
          ? w
          : f(w, m.end < formula.length ? formula[m.end] : '');
    });

/// Formula from the file as the user sees it.
String fromFile(String formula) {
  final s = _map(formula, (w, _) => w.replaceAll(_prefix, ''));
  // excel_plus puts copies of shared formulas in brackets
  if (!s.startsWith('(') || !s.endsWith(')')) return s;
  var depth = 0;
  for (final m in RegExp(
    r'''"(?:[^"]|"")*"|'(?:[^']|'')*'|[()]''',
  ).allMatches(s)) {
    if (m[0] == '(') depth++;
    if (m[0] == ')' && --depth == 0)
      return m.end == s.length ? s.substring(1, s.length - 1) : s;
  }
  return s;
}

/// Formula of the user as it is stored in the file.
String toFile(String formula) => _map(formula, (w, next) {
  if (next != '(') return w;
  return _worksheet.contains(w)
      ? '_xlfn._xlws.$w'
      : _future.contains(w)
      ? '_xlfn.$w'
      : w;
});

/// Capital letters for functions and cells, as Excel does it after the input.
String normalize(String formula) => _map(
  formula.trim(),
  (w, next) =>
      next == '(' || (next != '!' && _cell.hasMatch(w)) ? w.toUpperCase() : w,
);

/// A click on a cell inserts a reference if an operand is expected at [caret].
bool expectsReference(String text, int caret) {
  if (!text.startsWith('=') || caret < 1 || caret > text.length) return false;
  final before = text.substring(0, caret).trimRight();
  if ('"'.allMatches(before).length.isOdd) return false;
  return '=(,;+-*/^&<>:'.contains(before[before.length - 1]);
}

// Formulas as a German Excel shows them: =SUMME(A1;1,5) instead of =SUM(A1,1.5)

final Map<String, String> _toGerman = {
  for (final p in germanNames.trim().split(RegExp(r'\s+')))
    p.split('=').first: p.split('=').last,
};
final Map<String, String> _toEnglish = {
  for (final e in _toGerman.entries) e.value: e.key,
};
const _errors = {
  '#N/A': '#NV',
  '#VALUE!': '#WERT!',
  '#NUM!': '#ZAHL!',
  '#REF!': '#BEZUG!',
};

// strings, sheet names, table columns, errors | identifiers | numbers | separators
RegExp _lexer(String point) => RegExp(
  '("(?:[^"]|"")*"|\'(?:[^\']|\'\')*\'|\\[[^\\]]*\\]|#[A-Za-z0-9/]+[!?]?)'
  '|([A-Za-z_\\\\\$\u00C0-\uFFFF][A-Za-z0-9_.\\\\\$\u00C0-\uFFFF]*)'
  '|((?:[0-9]+(?:$point[0-9]*)?|$point[0-9]+)(?:[Ee][+-]?[0-9]+)?)'
  '|([,.;{}])',
);
final _english = _lexer(r'\.'), _german = _lexer(',');

String localError(String s) => _errors[s] ?? s;

String toGerman(String formula) {
  var array = false;
  return formula.replaceAllMapped(_english, (m) {
    final w = m[0]!;
    if (m[1] != null) return _errors[w] ?? w;
    if (m[2] != null)
      return formula.startsWith('!', m.end) ? w : _toGerman[w] ?? w;
    if (m[3] != null) return w.replaceAll('.', ',');
    if (w == '{' || w == '}') array = w == '{';
    return w == ',' ? (array ? '.' : ';') : w;
  });
}

/// English function names are understood as well. Throws a [FormatException] if the separators are wrong.
String fromGerman(String formula) {
  var array = false;
  return formula.replaceAllMapped(_german, (m) {
    final w = m[0]!;
    if (m[1] != null)
      return _errors.entries
              .where((e) => e.value == w.toUpperCase())
              .firstOrNull
              ?.key ??
          w;
    if (m[2] != null)
      return formula.startsWith('!', m.end)
          ? w
          : _toEnglish[w.toUpperCase()] ?? w;
    if (m[3] != null) {
      if (w.startsWith(',') &&
          RegExp(
            r'[\p{L}0-9)"]\s*$',
            unicode: true,
          ).hasMatch(formula.substring(0, m.start)))
        throw const FormatException();
      return w.replaceAll(',', '.');
    }
    if (w == '{' || w == '}') array = w == '{';
    if (w == ',' || (w == '.' && !array)) throw const FormatException();
    return array ? (w == '.' ? ',' : w) : (w == ';' ? ',' : w);
  });
}

/// 1,234.5 -> 1.234,5; other texts stay as they are.
String germanNumber(String s) =>
    RegExp(
      r'^[^0-9.,]*(\d{1,3}(,\d{3})+|\d+)(\.\d+)?([eE][+-]?\d+)?[^0-9.,]*$',
    ).hasMatch(s)
    ? s.replaceAllMapped(RegExp('[.,]'), (m) => m[0] == '.' ? ',' : '.')
    : s;

/// Number typed by the user, null for other texts.
double? parseNumber(String s, {required bool german}) {
  final group = german ? r'\.' : ',';
  var t = RegExp('^[+-]?\\d{1,3}($group\\d{3})+(\\D\\d*)?\$').hasMatch(s)
      ? s.replaceAll(german ? '.' : ',', '')
      : s;
  t = t.replaceAll(',', '.');
  final n = double.tryParse(t);
  return n != null && n.isFinite ? n : null;
}

final _reference = RegExp(r'^(\$?)([A-Za-z]{1,3})(\$?)([0-9]+)$');

/// Formula copied to a cell [rows] below and [columns] to the right: references without $ move along.
String moved(String formula, int rows, int columns) => _map(formula, (w, next) {
  final m = next == '(' || next == '!' ? null : _reference.firstMatch(w);
  if (m == null) return w;
  var col = 0;
  for (final c in m[2]!.toUpperCase().codeUnits) {
    col = col * 26 + c - 64;
  }
  var row = int.parse(m[4]!);
  if (m[1]!.isEmpty) col += columns;
  if (m[3]!.isEmpty) row += rows;
  if (col < 1 || row < 1 || col > 16384 || row > 1048576) return '#REF!';
  var name = '';
  for (var c = col; c > 0; c = (c - 1) ~/ 26) {
    name = String.fromCharCode(65 + (c - 1) % 26) + name;
  }
  return '${m[1]}$name${m[3]}$row';
});
