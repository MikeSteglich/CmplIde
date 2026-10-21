import 'package:flutter/material.dart';

/// A single coloring rule: text matching [pattern] is painted with [style].
/// Rules are applied in order and later rules win on overlap - this mirrors
/// Coliop's CmplHighlighter (a QSyntaxHighlighter), which calls setFormat()
/// for each rule in sequence so later rules overwrite earlier ones.
class _Rule {
  const _Rule(this.pattern, this.style);
  final RegExp pattern;
  final TextStyle style;
}

// Qt named colors used by the original highlighter (Qt::darkMagenta etc.),
// reproduced with their exact RGB values so the palette matches Coliop.
const _darkMagenta = Color(0xFF800080);
const _blue = Color(0xFF0000FF);
const _darkYellow = Color(0xFF808000);
const _darkCyan = Color(0xFF008080);
const _darkRed = Color(0xFF800000);
const _darkBlue = Color(0xFF000080);
const _darkGreen = Color(0xFF008000);
const _darkGray = Color(0xFF808080);

final TextStyle _multiLineCommentStyle = const TextStyle(color: _darkGray);

List<_Rule> _buildRules() {
  final rules = <_Rule>[];

  const sectionStyle =
      TextStyle(color: _darkMagenta, fontWeight: FontWeight.bold);
  for (final pattern in [
    r'\bparameters\b',
    r'\bvariables\b',
    r'\bobjectives\b',
    r'\bconstraints\b',
    r'\bpar\b',
    r'\bvar\b',
    r'\bobj\b',
    r'\bcon\b',
    r'\bsource\b',
    r'\binput\b',
    r'\boutput\b',
  ]) {
    rules.add(_Rule(RegExp(pattern), sectionStyle));
  }

  const functionStyle = TextStyle(color: _blue, fontStyle: FontStyle.italic);
  rules.add(_Rule(RegExp(r'\b[a-z]+(?=\()'), functionStyle));

  const numbersStyle = TextStyle(color: _darkYellow);
  rules.add(_Rule(
    RegExp(r'\b([\+-]?[0-9]+(\.[0-9]+)?([eE][\+-]?[0-9]+)?)'),
    numbersStyle,
  ));

  const headerStyle =
      TextStyle(color: _darkCyan, fontWeight: FontWeight.bold);
  for (final pattern in [
    '%arg',
    '%display',
    '%data',
    '%xlsdata',
    '%opt',
    '%include',
  ]) {
    rules.add(_Rule(RegExp(RegExp.escape(pattern)), headerStyle));
  }

  const typeKeywordStyle =
      TextStyle(color: _blue, fontWeight: FontWeight.bold);
  for (final pattern in [
    r'\bstring\b', r'\bbinary\b', r'\binteger\b', r'\breal\b', r'\bset\b',
    r'\bas_string\b', r'\bas_var\b', r'\bas_obj\b', r'\bas_con\b',
    r'\bbin\b', r'\bint\b', r'\btuple\b', r'\binterval\b', r'\bformula\b',
    r'\bcontainer\b',
    r'\bindexpart\b', r'\btype\b', r'\bobjecttype\b',
    r'\bmax\b', r'\bmin\b', r'\bof\b',
    r'\belement\b', r'\bin\b',
    // fixed two dead patterns from the original (\default\b / \cbontinue\b,
    // which - because \d and \c are regex escapes - could never match "default"
    // or "continue"; restored to the evidently intended word-boundary form
    r'\bdefault\b', r'\bbreak\b', r'\bcontinue\b', r'\brepeat\b', r'\breturn\b',
    r'\bsum\b', r'\bdiv\b', r'\bmod\b', r'\bT\b',
    r'\bindices\b', r'\bsos\b',
    r'\bsolutionPool\b', r'\bnonZeros\b', r'\bignoreCons\b', r'\bignoreVars\b',
    r'\bactivity\b', r'\bmarginal\b', r'\blowerBound\b', r'\bupperBound\b',
    r'\btype\b', r'\bname\b',
    r'\bfile\b', r'\bsheet\b', r'\bobjValue\b', r'\bobjName\b',
    r'\bobjSense\b', r'\bobjStatus\b',
    r'\bnrOfVars\b', r'\bnrOfCons\b', r'\bsolver\b', r'\bsolverMsg\b',
  ]) {
    rules.add(_Rule(RegExp(pattern), typeKeywordStyle));
  }

  const valueStateStyle =
      TextStyle(color: _darkRed, fontWeight: FontWeight.bold);
  for (final pattern in [
    r'\bnull\b',
    r'\binf\b',
    r'\binvalid\b',
    r'\btrue\b',
    r'\bfalse\b',
  ]) {
    rules.add(_Rule(RegExp(pattern), valueStateStyle));
  }

  const attributeStyle =
      TextStyle(color: _darkBlue, fontWeight: FontWeight.bold);
  for (final pattern in [
    r'\bclass\b', r'\bconst\b', r'\bref\b', r'\bpublic\b',
    r'\bprivate\b', r'\blocal\b', r'\bnew\b', r'\bordered\b',
    r'\binitial\b', r'\bextern\b', r'\bassert\b',
    r'\$arg', r'\$this', // original had unescaped "$arg"/"$this" (dead patterns)
    r'\bdestName\b', r'\bdestTuple\b', r'\bdestNameTuple\b',
    r'\bdestFullTuple\b',
  ]) {
    rules.add(_Rule(RegExp(pattern), attributeStyle));
  }

  const quotationStyle = TextStyle(color: _darkGreen);
  rules.add(_Rule(RegExp(r'"[^"]*"'), quotationStyle));

  const commentStyle = TextStyle(color: _darkGray);
  rules.add(_Rule(RegExp(r'#[^\n]*'), commentStyle));
  rules.add(_Rule(RegExp(r'//[^\n]*'), commentStyle));

  return rules;
}

class _Range {
  const _Range(this.start, this.end);
  final int start;
  final int end;
}

/// finds all /* ... */ block comments in [source], extending an unterminated
/// block comment to the end of the text (mirrors CmplHighlighter's carry-over
/// block state, but computed over the whole document at once)
List<_Range> _findBlockComments(String source) {
  final ranges = <_Range>[];
  final startPattern = RegExp(r'/\*');
  final endPattern = RegExp(r'\*/');

  int pos = 0;
  while (pos < source.length) {
    final startMatch = startPattern.firstMatch(source.substring(pos));
    if (startMatch == null) break;

    final start = pos + startMatch.start;
    final searchFrom = pos + startMatch.end;
    final endMatch = endPattern.firstMatch(source.substring(searchFrom));

    if (endMatch == null) {
      ranges.add(_Range(start, source.length));
      break;
    }

    final end = searchFrom + endMatch.end;
    ranges.add(_Range(start, end));
    pos = end;
  }

  return ranges;
}

/// Dart port of Coliop's CmplHighlighter. A TextEditingController that colors
/// .cmpl source the same way the original QSyntaxHighlighter did.
class CmplEditingController extends TextEditingController {
  CmplEditingController({super.text});

  static final List<_Rule> _rules = _buildRules();

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final source = text;
    if (source.isEmpty) {
      return TextSpan(style: style, text: source);
    }

    final styles = List<TextStyle?>.filled(source.length, null);

    for (final rule in _rules) {
      for (final match in rule.pattern.allMatches(source)) {
        for (var i = match.start; i < match.end && i < styles.length; i++) {
          styles[i] = rule.style;
        }
      }
    }

    for (final range in _findBlockComments(source)) {
      for (var i = range.start; i < range.end && i < styles.length; i++) {
        styles[i] = _multiLineCommentStyle;
      }
    }

    final spans = <TextSpan>[];
    var runStart = 0;
    for (var i = 1; i <= source.length; i++) {
      if (i == source.length || styles[i] != styles[runStart]) {
        final runStyle = styles[runStart];
        spans.add(TextSpan(
          text: source.substring(runStart, i),
          style: runStyle == null ? style : (style ?? const TextStyle()).merge(runStyle),
        ));
        runStart = i;
      }
    }

    return TextSpan(style: style, children: spans);
  }
}
