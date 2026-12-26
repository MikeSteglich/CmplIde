// Formula text: Excel stores English function names, commas and decimal points.
// Functions added after Excel 2007 carry a prefix in the file that no user ever sees.

final _future = _words('''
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
  VALUETOTEXT VAR.P VAR.S VSTACK WEBSERVICE WEIBULL.DIST WRAPCOLS WRAPROWS XLOOKUP XMATCH XOR Z.TEST''');

final _worksheet = _words('''
  FILTER SORT''');

Set<String> _words(String s) => s.trim().split(RegExp(r'\s+')).toSet();

final _prefix = RegExp(r'_xl(fn|ws)\.', caseSensitive: false);
// strings, quoted sheet names, then identifiers
final _token = RegExp(r'''"(?:[^"]|"")*"|'(?:[^']|'')*'|[A-Za-z_\\$\u00C0-\uFFFF][A-Za-z0-9_.\\$\u00C0-\uFFFF]*''');
final _cell = RegExp(r'^\$?[A-Za-z]{1,3}\$?[0-9]+$');

String _map(String formula, String Function(String word, String next) f) => formula.replaceAllMapped(_token, (m) {
      final w = m[0]!;
      return w.startsWith('"') || w.startsWith("'") ? w : f(w, m.end < formula.length ? formula[m.end] : '');
    });

/// Formula from the file as the user sees it.
String fromFile(String formula) {
  final s = _map(formula, (w, _) => w.replaceAll(_prefix, ''));
  // excel_plus puts copies of shared formulas in brackets
  if (!s.startsWith('(') || !s.endsWith(')')) return s;
  var depth = 0;
  for (final m in RegExp(r'''"(?:[^"]|"")*"|'(?:[^']|'')*'|[()]''').allMatches(s)) {
    if (m[0] == '(') depth++;
    if (m[0] == ')' && --depth == 0) return m.end == s.length ? s.substring(1, s.length - 1) : s;
  }
  return s;
}

/// Formula of the user as it is stored in the file.
String toFile(String formula) => _map(formula, (w, next) {
      if (next != '(') return w;
      return _worksheet.contains(w) ? '_xlfn._xlws.$w' : _future.contains(w) ? '_xlfn.$w' : w;
    });

/// Capital letters for functions and cells, as Excel does it after the input.
String normalize(String formula) =>
    _map(formula.trim(), (w, next) => next == '(' || (next != '!' && _cell.hasMatch(w)) ? w.toUpperCase() : w);

/// A click on a cell inserts a reference if an operand is expected at [caret].
bool expectsReference(String text, int caret) {
  if (!text.startsWith('=') || caret < 1 || caret > text.length) return false;
  final before = text.substring(0, caret).trimRight();
  if ('"'.allMatches(before).length.isOdd) return false;
  return '=(,;+-*/^&<>:'.contains(before[before.length - 1]);
}
