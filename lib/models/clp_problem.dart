import 'package:path/path.dart' as p;

/// Async solve modes recognised in the source ( -url / -send / -knock / -retrieve ).
class AsyncMode {
  static const int solve = 0;
  static const int send = 1;
  static const int knock = 2;
  static const int retrieve = 3;
}

/// Dart port of Coliop's ClpProblem: holds the currently open .cmpl problem,
/// the list of related files (the main file plus %data/%xlsdata/%include files)
/// and a couple of bits of transient UI state.
class ClpProblem {
  String _problemName = '';
  String _problemBaseName = '';
  String _problem = '';
  String _problemPath = '';

  int _activeCmplIndex = 0;
  final List<String> _cmplList = [];

  bool _isChanged = false;
  int _asyncMode = AsyncMode.solve;

  ClpProblem() {
    setDefaults();
  }

  void setDefaults() {
    _problemName = '';
    _problem = '';
    _isChanged = false;
    _cmplList.clear();
    _activeCmplIndex = 0;
    _asyncMode = AsyncMode.solve;
  }

  String get problemName => _problemName;
  String get problemBaseName => _problemBaseName;
  String get problem => _problem;
  String get problemPath => _problemPath;

  void setProblem(String prob) {
    _problem = prob;
    _problemName = p.basename(prob);
    _problemBaseName = p.basenameWithoutExtension(prob);
    _problemPath = p.dirname(prob);
  }

  int get activeCmplIndex => _activeCmplIndex;
  set activeCmplIndex(int idx) => _activeCmplIndex = idx;

  String cmplListElement(int idx) => _cmplList[idx];
  int get cmplListLength => _cmplList.length;
  List<String> get cmplList => List.unmodifiable(_cmplList);

  void addCmplList(String name) => _cmplList.add(name);
  void clearCmplList() => _cmplList.clear();

  bool get isProblemChanged => _isChanged;
  set isProblemChanged(bool changed) => _isChanged = changed;

  int get asyncMode => _asyncMode;
  set asyncMode(int mode) => _asyncMode = mode;
}
