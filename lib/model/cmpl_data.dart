/// Reader for CmplData (.cdat) that keeps the position of every value in the text.
///
/// The text of the file stays authoritative: a change made in the table view is returned as list of [TextEdit]s for
/// the places concerned only, so comments and the layout of the rest are kept. The rules follow the reader of cmpl
/// (Extensions/DataImport/ExternDataFile.cc): a symbol starts with a line %name ... or name ... <, comments are whole
/// lines starting with #, values end with >. Without % a symbol starts only outside of the values of another one.
library;

class TextEdit {
  final int start;
  final int end;
  final String text;
  const TextEdit(this.start, this.end, this.text);

  @override
  String toString() => '[$start,$end) "$text"';
}

/// [text] after the changes [edits], whose positions all refer to [text]
String applyEdits(String text, List<TextEdit> edits) {
  final sorted = [...edits]..sort((a, b) => b.start.compareTo(a.start));
  for (final e in sorted) {
    text = text.replaceRange(e.start, e.end, e.text);
  }
  return text;
}

/// One value as written in the text.
class DataToken {
  final int start;
  final int end;
  final Object value; // int, double or String
  final bool quoted;
  const DataToken(this.start, this.end, this.value, this.quoted);

  String get display => showValue(value);
}

String showValue(Object v) =>
    v is double && v == v.roundToDouble() && v.abs() < 1e15
    ? v.toStringAsFixed(0)
    : '$v';

/// Key of a tuple: the number 1 and the string "1" are different elements in CMPL.
String tupleKey(List<Object> t) =>
    t.map((v) => v is String ? 's$v' : 'n$v').join('\u0001');

/// Written item of a set: an element, a tuple or a range such as 1..5
class SetItem {
  final int start;
  final int end;
  final List<DataToken> tokens; // empty for a range
  final List<List<Object>> tuples;
  const SetItem(this.start, this.end, this.tokens, this.tuples);

  bool get isRange => tokens.isEmpty;
}

enum DataKind { scalar, set, array, indices }

class DataError {
  final String key; // key of the text in assets/i18n
  final Map<String, Object> args;
  final int offset;
  final int line; // from 1
  const DataError(this.key, this.args, this.offset, this.line);
}

class DataElement {
  final String name;
  final int start; // of the line without spaces, i.e. of the % if there is one
  DataKind kind = DataKind.scalar;
  int rank = 1; // of a set
  List<String> setNames = const [];
  List<DataElement> sets = const [];
  DataToken? defaultValue;
  int valuesStart = 0; // after <
  int valuesEnd = 0; // position of >
  final List<DataToken> tokens = []; // scalar, array and indices
  final List<SetItem> items = []; // set
  List<List<Object>> tuples =
      const []; // elements of the set, in the order of the file without repetitions
  DataError? error;

  DataElement(this.name, this.start);

  String get label => setNames.isEmpty ? name : '$name[${setNames.join(',')}]';

  /// number of the components of an index
  int get indexRank => sets.fold(0, (n, s) => n + s.rank);

  /// number of the values an array has to have
  int get cellCount => sets.fold(1, (n, s) => n * s.tuples.length);

  /// rows of an array with indices: the components of the index and the value
  int get rowCount =>
      kind == DataKind.indices ? tokens.length ~/ (indexRank + 1) : 0;
  List<DataToken> row(int i) =>
      tokens.sublist(i * (indexRank + 1), (i + 1) * (indexRank + 1));

  bool get isNumeric => tokens.every((t) => t.value is num);
}

const _maxElements = 1000000;
final _number = RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$');
final _integer = RegExp(r'^[+-]?\d+$');

/// Rest of the head of a symbol after its name, up to <
const _headEnd =
    r'(?:[ \t]+set[ \t]*(?:\[[^\]\n]*\])?|[ \t]*\[[^\]\n]*\][ \t]*'
    r"""(?:=[ \t]*(?:"[^"\n]*"|'[^'\n]*'|[^\s>]+(?=\s))[ \t]*)?(?:indices)?)?[ \t]*<""";

/// Head of a symbol without % at the start of a line, group 1 is the name
const plainHead = r'^[ \t]*([A-Za-z_$][\w.]*)(?=' + _headEnd + ')';
final _plainHead = RegExp(r'[A-Za-z_$][\w.]*(?=' + _headEnd + ')');
final _percentHead = RegExp(r'%[^\s\[<]+(?=' + _headEnd + ')');
final _onlyRange = RegExp(r'^[\s0-9+\-.()]*$');

bool _isSpace(int c) => c == 32 || (c >= 9 && c <= 13);

class _Fail implements Exception {
  final String key;
  final Map<String, Object> args;
  final int offset;
  const _Fail(this.key, this.offset, [this.args = const {}]);
}

class CmplData {
  final String text;
  final List<DataElement> elements = [];
  final List<DataError> errors = [];
  int _pos = 0;
  int? _unclosed; // position of a head within the values of the element before

  CmplData.parse(this.text) {
    var recover = false;
    while (_nextLine(toHead: recover)) {
      recover = false;
      final start = _pos;
      if (!_atHead()) {
        _addError(const _Fail('dataNoSymbol', 0), start);
        recover = true;
        _toLineEnd();
        continue;
      }
      final e = _head(start);
      if (e == null) {
        recover = true;
        _toLineEnd();
        continue;
      }
      _unclosed = null;
      try {
        _headRest(e);
        e.valuesStart = _pos;
        switch (e.kind) {
          case DataKind.scalar:
            _scalar(e);
          case DataKind.set:
            _set(e);
          case DataKind.array:
            _array(e);
          case DataKind.indices:
            _indices(e);
        }
        e.valuesEnd = _pos;
        // the values can be meant like this
        if (_unclosed != null) _addError(_missingEnd(e), start);
      } on _Fail catch (f) {
        e.error = _unclosed == null
            ? _addError(f, f.offset)
            : _addError(_missingEnd(e), start);
        recover = true;
      }
      _toLineEnd(); // the rest of the line after > is ignored by cmpl
      elements.removeWhere((x) => x.name == e.name);
      elements.add(e);
    }
  }

  DataElement? operator [](String name) {
    for (final e in elements) {
      if (e.name == name) return e;
    }
    return null;
  }

  //*********** reading ************

  int lineOf(int offset) =>
      '\n'.allMatches(text.substring(0, offset.clamp(0, text.length))).length +
      1;

  DataError _addError(_Fail f, int offset) {
    final e = DataError(f.key, f.args, offset, lineOf(offset));
    errors.add(e);
    return e;
  }

  _Fail _missingEnd(DataElement e) =>
      _Fail('dataUnclosed', e.start, {'name': e.name, 'n': lineOf(_unclosed!)});

  /// a line starting with % is always meant as head
  bool _atHead() =>
      text.codeUnitAt(_pos) == 0x25 ||
      _plainHead.matchAsPrefix(text, _pos) != null;

  int get _lineEnd {
    final e = text.indexOf('\n', _pos);
    return e < 0 ? text.length : e;
  }

  void _toLineEnd() => _pos = _lineEnd;

  void _skipSpaces(int end) {
    while (_pos < end && _isSpace(text.codeUnitAt(_pos))) {
      _pos++;
    }
  }

  /// To the first character of the next line with content, false at the end of the file. A line is taken only from
  /// its start: at another position the search begins with the next line. [toHead]: only to the head of a symbol
  bool _nextLine({bool toHead = false}) {
    if (_pos > 0 && text.codeUnitAt(_pos - 1) != 10) {
      _pos = _lineEnd + 1;
    }
    while (_pos < text.length) {
      final end = _lineEnd;
      _skipSpaces(end);
      if (_pos < end) {
        if (text.codeUnitAt(_pos) != 0x23 && (!toHead || _atHead())) {
          return true;
        }
      }
      _pos = end + 1;
    }
    _pos = text.length;
    return false;
  }

  DataElement? _head(int start) {
    final end = _lineEnd;
    final name = text.codeUnitAt(start) == 0x25 ? start + 1 : start;
    var p = name;
    while (p < end &&
        !_isSpace(text.codeUnitAt(p)) &&
        text[p] != '[' &&
        text[p] != '<') {
      p++;
    }
    if (p == name || p == end) {
      _addError(const _Fail('dataNoName', 0), start);
      return null;
    }
    _pos = p;
    return DataElement(text.substring(name, p), start);
  }

  void _headRest(DataElement e) {
    final end = _lineEnd;
    _skipSpaces(end);
    if (text.startsWith('set', _pos) && _pos + 3 <= end) {
      e.kind = DataKind.set;
      _pos += 3;
      _skipSpaces(end);
      if (_pos < end && text[_pos] == '[') {
        final close = text.indexOf(']', _pos);
        final rank = close < 0 || close > end
            ? null
            : int.tryParse(text.substring(_pos + 1, close).trim());
        if (rank == null || rank < 1) throw _Fail('dataRank', _pos);
        e.rank = rank;
        _pos = close + 1;
        _skipSpaces(end);
      }
    } else if (_pos < end && text[_pos] == '[') {
      e.kind = DataKind.array;
      final close = text.indexOf(']', _pos);
      if (close < 0 || close > end) throw _Fail('dataHead', _pos);
      final names = text
          .substring(_pos + 1, close)
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      if (names.isEmpty) throw _Fail('dataNoSets', _pos);
      e.setNames = names;
      e.sets = [
        for (final n in names)
          switch (this[n]) {
            final DataElement s
                when s.kind == DataKind.set && s.error == null =>
              s,
            null => throw _Fail('dataUnknownSet', _pos, {'name': n}),
            _ => throw _Fail('dataNotASet', _pos, {'name': n}),
          },
      ];
      _pos = close + 1;
      _skipSpaces(end);
      if (_pos < end && text[_pos] == '=') {
        _pos++;
        e.defaultValue = _value(end);
        if (e.defaultValue == null) throw _Fail('dataDefault', _pos);
        _skipSpaces(end);
      }
      if (text.startsWith('indices', _pos) && _pos + 7 <= end) {
        e.kind = DataKind.indices;
        _pos += 7;
        _skipSpaces(end);
      }
    }
    if (_pos >= end || text[_pos] != '<') throw _Fail('dataHead', _pos);
    _pos++;
  }

  /// value at the position in the line up to [end], null if there is none
  DataToken? _value(int end) {
    _skipSpaces(end);
    if (_pos >= end) return null;
    final start = _pos;
    final c = text[start];
    if (c == '"' || c == "'") {
      final close = text.indexOf(c, start + 1);
      if (close < 0 || close >= end) return null;
      _pos = close + 1;
      return DataToken(start, _pos, text.substring(start + 1, close), true);
    }
    while (_pos < end &&
        !_isSpace(text.codeUnitAt(_pos)) &&
        text[_pos] != '>') {
      _pos++;
    }
    final s = text.substring(start, _pos);
    return DataToken(start, _pos, parseValue(s), false);
  }

  static Object parseValue(String s) {
    if (_integer.hasMatch(s)) return int.tryParse(s) ?? double.parse(s);
    if (_number.hasMatch(s)) return double.parse(s);
    return s;
  }

  /// To the next value or >, over lines: true if there is a value, false at >
  bool _more() {
    final end = _lineEnd;
    _skipSpaces(end);
    if (_pos >= end) {
      if (!_nextLine()) throw _Fail('dataEnd', text.length);
      if (_plainHead.matchAsPrefix(text, _pos) != null ||
          _percentHead.matchAsPrefix(text, _pos) != null) {
        _unclosed ??= _pos;
      }
    }
    return text[_pos] != '>';
  }

  DataToken _need(String key, {bool noReal = false}) {
    final at = _pos;
    final t = _value(_lineEnd);
    if (t == null || (noReal && t.value is double)) throw _Fail(key, at);
    return t;
  }

  void _scalar(DataElement e) {
    if (!_more()) throw _Fail('dataValueExpected', _pos);
    e.tokens.add(_need('dataValue'));
    if (_more()) throw _Fail('dataOneValue', _pos);
  }

  void _set(DataElement e) {
    final seen = <String>{};
    final all = <List<Object>>[];
    void add(SetItem item) {
      e.items.add(item);
      for (final t in item.tuples) {
        if (seen.add(tupleKey(t))) all.add(t);
      }
      if (all.length > _maxElements) throw _Fail('dataTooLarge', item.start);
    }

    while (_more()) {
      if (e.rank == 1) {
        final end = _lineEnd;
        // a range as the only content may contain spaces, e.g. 1 .. 5
        if (e.items.isEmpty && RegExp(r'\d').hasMatch(text[_pos])) {
          final close = text.indexOf('>', _pos);
          final stop = close < 0 || close > end ? end : close;
          final s = text.substring(_pos, stop);
          if (_onlyRange.hasMatch(s)) {
            final r = _range(s, _pos);
            if (r != null) {
              add(SetItem(_pos, _pos + s.trimRight().length, const [], r));
              _pos = stop;
              continue;
            }
          }
        }
        final t = _need('dataSetValue', noReal: true);
        final r = !t.quoted && t.value is String
            ? _range(t.value as String, t.start)
            : null;
        add(
          r != null
              ? SetItem(t.start, t.end, const [], r)
              : SetItem(
                  t.start,
                  t.end,
                  [t],
                  [
                    [t.value],
                  ],
                ),
        );
      } else {
        final tuple = <DataToken>[];
        for (var i = 0; i < e.rank; i++) {
          if (i > 0 && !_more()) {
            throw _Fail('dataSetCount', _pos, {'n': e.rank});
          }
          tuple.add(_need('dataSetValue', noReal: true));
        }
        add(
          SetItem(tuple.first.start, tuple.last.end, tuple, [
            tuple.map((t) => t.value).toList(),
          ]),
        );
      }
    }
    e.tuples = all;
  }

  /// elements of a range from..to or from(step)to, null if [s] is none
  List<List<Object>>? _range(String s, int offset) {
    final dots = s.indexOf('..'), open = s.indexOf('('), close = s.indexOf(')');
    if (dots < 0 && !(open >= 0 && close > open)) return null;
    final from = int.tryParse(
      (dots >= 0 ? s.substring(0, dots) : s.substring(0, open)).trim(),
    );
    final to = int.tryParse(
      (dots >= 0 ? s.substring(dots + 2) : s.substring(close + 1)).trim(),
    );
    final step = dots >= 0
        ? 1
        : int.tryParse(s.substring(open + 1, close).trim());
    if (from == null || to == null || step == null || step == 0) {
      throw _Fail('dataRange', offset);
    }
    if ((to - from) ~/ step > _maxElements) throw _Fail('dataTooLarge', offset);
    return [
      for (var i = from; step > 0 ? i <= to : i >= to; i += step) [i],
    ];
  }

  void _array(DataElement e) {
    final n = e.cellCount;
    while (_more()) {
      if (e.tokens.length == n) throw _Fail('dataTooMany', _pos, {'n': n});
      e.tokens.add(_need('dataValue'));
    }
    if (e.tokens.length < n) {
      throw _Fail('dataTooFew', _pos, {'n': n, 'found': e.tokens.length});
    }
  }

  void _indices(DataElement e) {
    final rank = e.indexRank;
    final allowed = [
      for (final s in e.sets) {for (final t in s.tuples) tupleKey(t)},
    ];
    final seen = <String>{};
    while (_more()) {
      final at = _pos;
      final row = <DataToken>[];
      for (var i = 0; i <= rank; i++) {
        if (i > 0 && !_more()) {
          throw _Fail('dataRowCount', _pos, {'n': rank + 1});
        }
        row.add(_need('dataValue', noReal: i < rank));
      }
      var c = 0;
      for (var k = 0; k < e.sets.length; k++) {
        final part = row
            .sublist(c, c += e.sets[k].rank)
            .map((t) => t.value)
            .toList();
        if (!allowed[k].contains(tupleKey(part))) {
          throw _Fail('dataIndex', at, {
            'value': part.map(showValue).join(' '),
            'name': e.setNames[k],
          });
        }
      }
      if (!seen.add(tupleKey(row.take(rank).map((t) => t.value).toList())) &&
          e.defaultValue == null) {
        throw _Fail('dataIndexTwice', at, {
          'value': row.take(rank).map((t) => t.display).join(' '),
        });
      }
      e.tokens.addAll(row);
    }
  }

  //*********** changes from the table ************

  /// % if the elements of the file are written with it, empty otherwise and in a new file
  String get prefix =>
      elements.isNotEmpty && text[elements.last.start] == '%' ? '%' : '';

  /// [input] of the user as written in the file, null if it cannot be written (both kinds of quotes or a line break).
  /// [asString]: the value was a string in quotes, it stays one
  static String? encode(String input, {bool asString = false}) {
    final s = asString ? input : input.trim();
    if (s.contains('\n')) return null;
    final plain =
        s.isNotEmpty &&
        !s.contains(RegExp(r'[\s<>]')) &&
        !s.startsWith(RegExp('["\'#%]')) &&
        !asString;
    if (plain) return s;
    if (!s.contains('"')) return '"$s"';
    if (!s.contains("'")) return "'$s'";
    return null;
  }

  List<TextEdit>? setValue(DataToken t, String input) {
    final s = encode(input, asString: t.quoted);
    return s == null ? null : [TextEdit(t.start, t.end, s)];
  }

  /// Change of an element of a set. Values of the parameters over the set stay with the element, and rows of
  /// parameters with indices are renamed as well.
  List<TextEdit>? renameSetToken(
    DataElement set,
    int item,
    DataToken t,
    String input,
  ) {
    final edit = setValue(t, input);
    if (edit == null) return null;
    final it = set.items[item];
    return _withDependents(set, edit, renamed: it.isRange ? null : it);
  }

  /// new content of an item of a set given as text, for ranges
  List<TextEdit>? setItemText(DataElement set, int item, String input) {
    if (input.trim().isEmpty || input.contains(RegExp(r'[>\n]'))) return null;
    return _withDependents(set, [
      TextEdit(set.items[item].start, set.items[item].end, input.trim()),
    ]);
  }

  /// new item with [values] at the end of the set
  List<TextEdit>? addSetItem(DataElement set, List<String> values) {
    final s = values.map(encode).toList();
    if (s.contains(null)) return null;
    final v = s.join(' ');
    if (set.items.isEmpty) {
      return [TextEdit(set.valuesStart, set.valuesEnd, ' $v ')];
    }
    final last = set.items.last;
    // one item per line: the new one as well
    final gap = set.items.length > 1
        ? _gap(set.items[set.items.length - 2].end, last.start)
        : ' ';
    return _withDependents(set, [TextEdit(last.end, last.end, '$gap$v')]);
  }

  List<TextEdit> removeSetItem(DataElement set, int item) {
    final it = set.items[item];
    return _withDependents(set, [_removal(set, it.start, it.end)]);
  }

  List<TextEdit>? addRow(DataElement e, List<String> values) {
    final s = values.map(encode).toList();
    if (s.contains(null)) return null;
    final v = s.join(' ');
    if (e.tokens.isEmpty) {
      return [TextEdit(e.valuesStart, e.valuesEnd, '\n   $v\n')];
    }
    final n = e.rowCount, last = e.tokens.last;
    final gap = n > 1
        ? _gap(e.row(n - 2).last.end, e.row(n - 1).first.start)
        : '\n   ';
    return [TextEdit(last.end, last.end, '$gap$v')];
  }

  List<TextEdit> removeRow(DataElement e, int row) {
    final r = e.row(row);
    return [_removal(e, r.first.start, r.last.end)];
  }

  /// white space between two values, without comments
  String _gap(int from, int to) {
    final g = text.substring(from, to);
    final nl = g.lastIndexOf('\n');
    return nl < 0 ? (g.isEmpty ? ' ' : g) : g.substring(nl);
  }

  /// removes the value from [start] to [end], with its line if nothing else is on it
  TextEdit _removal(DataElement e, int start, int end) {
    var a = start, b = end;
    while (a > e.valuesStart && (text[a - 1] == ' ' || text[a - 1] == '\t')) {
      a--;
    }
    while (b < e.valuesEnd && (text[b] == ' ' || text[b] == '\t')) {
      b++;
    }
    final lineStart = a > 0 && text[a - 1] == '\n',
        lineEnd = b < text.length && text[b] == '\n';
    if (lineStart && lineEnd) return TextEdit(a, b + 1, '');
    if (lineStart) {
      return TextEdit(start, b, ''); // the next value takes the place
    }
    return TextEdit(a, end, '');
  }

  /// [edit] of a set together with the changes it needs in the parameters over this set
  List<TextEdit> _withDependents(
    DataElement set,
    List<TextEdit> edit, {
    SetItem? renamed,
  }) {
    final result = [...edit];
    final after = CmplData.parse(applyEdits(text, edit))[set.name];
    if (after == null || after.error != null) return result;
    final oldIndex = {
      for (var i = 0; i < set.tuples.length; i++) tupleKey(set.tuples[i]): i,
    };
    final newKeys = after.tuples.map(tupleKey).toList();
    String? oldName, newName;
    if (renamed != null) {
      oldName = tupleKey(renamed.tuples.single);
      final k = set.items.indexOf(renamed);
      newName = tupleKey(after.items[k].tuples.first);
      if (oldIndex.containsKey(newName) ||
          newKeys.contains(oldName) ||
          after.items[k].isRange) {
        oldName = newName = null; // exists twice now: no renaming
      }
    }
    // position of every new element in the old set
    final from = [
      for (final k in newKeys) oldIndex[k == newName ? oldName : k],
    ];
    final same =
        from.length == set.tuples.length &&
        [for (var i = 0; i < from.length; i++) from[i] == i].every((b) => b);
    for (final e in elements) {
      if (e.error != null || !e.sets.contains(set)) continue;
      if (e.kind == DataKind.array && !same) {
        final s = _resized(e, set, from);
        result.add(TextEdit(e.valuesStart, e.valuesEnd, s));
      } else if (e.kind == DataKind.indices) {
        result.addAll(
          _adaptRows(e, set, newKeys.toSet(), oldName, after, renamed),
        );
      }
    }
    return result;
  }

  List<TextEdit> _adaptRows(
    DataElement e,
    DataElement set,
    Set<String> keys,
    String? oldName,
    DataElement after,
    SetItem? renamed,
  ) {
    final result = <TextEdit>[];
    for (var r = 0; r < e.rowCount; r++) {
      final row = e.row(r);
      final changes = <TextEdit>[];
      var c = 0, drop = false;
      for (final s in e.sets) {
        final part = row.sublist(c, c += s.rank);
        if (s != set) continue;
        final key = tupleKey(part.map((t) => t.value).toList());
        if (key == oldName) {
          final now = after.items[set.items.indexOf(renamed!)].tuples.first;
          for (var i = 0; i < part.length; i++) {
            if (part[i].value == now[i]) continue;
            final v = now[i];
            final asString = v is String && parseValue(v) is! String;
            changes.add(
              TextEdit(
                part[i].start,
                part[i].end,
                encode(showValue(v), asString: asString)!,
              ),
            );
          }
        } else if (!keys.contains(key)) {
          drop = true;
        }
      }
      if (drop) {
        result.add(_removal(e, row.first.start, row.last.end));
      } else {
        result.addAll(changes);
      }
    }
    return result;
  }

  /// Values of the array [e] after a change of [set], [from]: old position of every element of the set, null for new
  /// ones - they get 0 or an empty string. The layout of the other values stays.
  String _resized(DataElement e, DataElement set, List<int?> from) {
    final oldSize = [for (final s in e.sets) s.tuples.length];
    final newSize = [
      for (final s in e.sets) s == set ? from.length : s.tuples.length,
    ];
    final total = newSize.fold(1, (a, b) => a * b);
    final target = <int?>[]; // old position of every new value
    for (var i = 0; i < total; i++) {
      var rest = i, old = 0, factor = 1;
      int? position = 0;
      for (var k = newSize.length - 1; k >= 0; k--) {
        final x = rest % newSize[k];
        rest ~/= newSize[k];
        final o = e.sets[k] == set ? from[x] : x;
        position = o == null || position == null ? null : (old += o * factor);
        factor *= oldSize[k];
      }
      target.add(position);
    }
    final width = newSize.last;
    // a row starts on a new line if it does so in the text
    String? rowGap;
    if (e.sets.length > 1 &&
        e.tokens.length > oldSize.last &&
        oldSize.last > 0) {
      final t = oldSize.last;
      final g = _gap(e.tokens[t - 1].end, e.tokens[t].start);
      if (g.contains('\n')) rowGap = g;
    }
    final fill = e.isNumeric ? '0' : '""';
    final out = StringBuffer();
    var next = 0; // next old value not yet handled
    var pending = ''; // space before removed values
    String before(int i) => text.substring(
      i == 0 ? e.valuesStart : e.tokens[i - 1].end,
      e.tokens[i].start,
    );
    String join(String a, String b) => a.contains('#')
        ? (b.contains('\n') ? a.substring(0, a.lastIndexOf('\n')) + b : a)
        : a.contains('\n') && !b.contains('\n')
        ? a
        : b;
    for (var i = 0; i < total; i++) {
      final o = target[i];
      if (o == null) {
        final startsRow = rowGap != null && i % width == 0;
        out.write(
          startsRow && i > 0
              ? rowGap
              : (i == 0 && e.tokens.isNotEmpty ? before(0) : ' '),
        );
        out.write(fill);
        continue;
      }
      while (next < o) {
        pending = join(pending, before(next));
        next++;
      }
      var gap = join(pending, before(o));
      pending = '';
      if (out.isNotEmpty && gap.isEmpty) gap = ' ';
      out.write(gap);
      out.write(text.substring(e.tokens[o].start, e.tokens[o].end));
      next = o + 1;
    }
    while (next < e.tokens.length) {
      pending = join(pending, before(next));
      next++;
    }
    final tail = text.substring(
      e.tokens.isEmpty ? e.valuesStart : e.tokens.last.end,
      e.valuesEnd,
    );
    out.write(pending.contains('#') ? join(pending, tail) : tail);
    return out.toString();
  }
}
