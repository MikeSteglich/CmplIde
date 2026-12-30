/// Entry of a CmplData or XlsData file up to the <, and the sets that fit a number of rows and columns.
library;

/// Attributes of variables and constraints in the output section of an XlsData file, the most frequent first.
const xlsAttributes = [
  'activity',
  'marginal',
  'lowerBound',
  'upperBound',
  'type',
  'name',
];

/// Information about the solution in the output section.
const xlsInfos = [
  'objValue',
  'objStatus',
  'objName',
  'objSense',
  'nrOfVars',
  'nrOfCons',
  'solver',
  'solverMsg',
];

/// `S set[2]`, `c[S,D]`, `x[S,D].activity` or a name alone
class ElementEntry {
  final String name;
  final int rank; // of a set, 0: no set
  final List<String> sets;
  final String? attribute;
  const ElementEntry(
    this.name, {
    this.rank = 0,
    this.sets = const [],
    this.attribute,
  });

  bool get isSet => rank > 0;

  static final _set = RegExp(r'^(\S+)\s+set\s*(?:\[\s*(\d+)\s*\])?$');
  static final _over = RegExp(
    r'^([^\s\[\].]+)\s*(?:\[([^\[\]]*)\])?\s*(?:\.\s*(\w+))?$',
  );

  /// null if [text] is none of the forms; [output]: only there is a point followed by an attribute
  static ElementEntry? parse(String text, {bool output = false}) {
    final t = text.trim();
    if (!output) {
      final m = _set.firstMatch(t);
      if (m != null) {
        final rank = int.parse(m[2] ?? '1');
        return rank < 1 ? null : ElementEntry(m[1]!, rank: rank);
      }
    }
    final m = _over.firstMatch(t);
    if (m == null || (m[3] != null && !output)) return null;
    if (m[3] != null && !xlsAttributes.contains(m[3])) return null;
    return ElementEntry(
      m[1]!,
      sets: [
        for (final s in (m[2] ?? '').split(','))
          if (s.trim().isNotEmpty) s.trim(),
      ],
      attribute: m[3],
    );
  }

  @override
  String toString() => isSet
      ? '$name set${rank == 1 ? '' : '[$rank]'}'
      : '$name${sets.isEmpty ? '' : '[${sets.join(',')}]'}'
            '${attribute == null ? '' : '.$attribute'}';
}

typedef KnownSet = ({String name, int size});

/// How many of the [sizes] belong to the rows if values over sets of these sizes stand in [rows] and [columns]. They
/// are read row by row, so the first sets belong to the rows and the last ones to the columns. In one row or column
/// all of them, null: they do not fit.
int? rowSets(List<int> sizes, int rows, int columns) {
  final all = sizes.fold(1, (n, s) => n * s);
  if (all != rows * columns) return null;
  if (rows == 1 || columns == 1) return sizes.length;
  var n = 1;
  for (var k = 0; k < sizes.length - 1; k++) {
    n *= sizes[k];
    if (n == rows) return k + 1;
  }
  return null;
}

/// Sets a parameter with values in [rows] and [columns] can be defined over, the most likely ones first.
List<List<String>> fittingSets(List<KnownSet> sets, int rows, int columns) {
  if (rows * columns == 1) return const [[]];
  final different = <List<String>>[], repeated = <List<String>>[];
  void search(int length, List<KnownSet> chosen) {
    if (chosen.length == length) {
      final sizes = [for (final s in chosen) s.size];
      if (rowSets(sizes, rows, columns) == null) return;
      final names = [for (final s in chosen) s.name];
      (names.toSet().length == length ? different : repeated).add(names);
      return;
    }
    for (final s in sets) {
      if (s.size > 1 && rows * columns % s.size == 0) {
        search(length, [...chosen, s]);
      }
    }
  }

  // more sets than necessary are hardly meant
  for (var n = rows == 1 || columns == 1 ? 1 : 2; n <= 3; n++) {
    if (n == 3 && sets.length > 30) break;
    search(n, const []);
    if (different.isNotEmpty || repeated.isNotEmpty) break;
  }
  return [...different, ...repeated];
}

/// Rank of a set whose entries stand in [rows] and [columns]: every row is an entry. In a single row every cell is one,
/// or with [single] all of them together.
int rankOf(int rows, int columns, {bool single = false}) =>
    rows > 1 || single ? columns : 1;

/// Cells copied in Excel: columns separated by tabs, rows by line ends. Values typed in one line are separated by
/// spaces. Rows without any content are left out, short ones filled.
List<List<String>> pastedCells(String text) {
  final lines = [
    for (final l in text.split(RegExp(r'\r\n?|\n')))
      if (l.trim().isNotEmpty) l,
  ];
  if (lines.isEmpty) return const [];
  if (lines.length == 1 && !text.contains('\t')) {
    return [lines.single.trim().split(RegExp(r'\s+'))];
  }
  final rows = [
    for (final l in lines) [for (final c in l.split('\t')) c.trim()],
  ];
  final n = rows.fold(0, (n, r) => r.length > n ? r.length : n);
  return [
    for (final r in rows) [...r, for (var i = r.length; i < n; i++) ''],
  ];
}
