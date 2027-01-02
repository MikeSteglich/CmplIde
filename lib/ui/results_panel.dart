/// Results at the lower edge: solution, messages and output of the computation.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../model/cmpl_result.dart';
import 'dialogs.dart';
import 'grid.dart';
import 'theme.dart';

Widget _below(Widget header, Widget child) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    header,
    const Divider(),
    Expanded(child: child),
  ],
);

/// how much room the controls of the solution have
enum _Room {
  narrow, // a row of their own
  medium, // in the row of the tabs, the view is chosen in a list
  wide; // in the row of the tabs, all views side by side

  static _Room of(double width) => width < 800
      ? narrow
      : width < 1400
      ? medium
      : wide;
}

/// Tabs, state of the computation and button for the full height, on small screens in one row with the controls of the
/// solution
class _Header extends StatelessWidget {
  final AppState state;
  final VoidCallback onFull;
  final List<Widget> Function(_Room room)? controls;
  final VoidCallback? onCopy;
  const _Header({
    required this.state,
    required this.onFull,
    this.controls,
    this.onCopy,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final s = state.strings;
      final n = state.messages.length + (state.failure == null ? 0 : 1);
      final room = _Room.of(size.maxWidth);
      final row = controls == null
          ? null
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(spacing: 8, children: controls!(room)),
            );
      final below = row != null && room == _Room.narrow;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 40,
            child: Row(
              children: [
                const SizedBox(width: 6),
                _tab(ResultTab.solution, s('tab.solution')),
                _tab(
                  ResultTab.messages,
                  n == 0 ? s('tab.messages') : '${s('tab.messages')} ($n)',
                ),
                _tab(ResultTab.output, s('tab.output')),
                if (row != null && !below) ...[
                  const SizedBox(width: 10),
                  // the rest is for the tabs, the buttons and some of the state
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: size.maxWidth - 480),
                    child: row,
                  ),
                ],
                const SizedBox(width: 10),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onDoubleTap: onFull,
                    child: SizedBox.expand(child: _status()),
                  ),
                ),
                const SizedBox(width: 4),
                if (onCopy != null && !below)
                  IconButton(
                    tooltip: s('solution.copy'),
                    icon: const Icon(Icons.copy, size: 16),
                    onPressed: onCopy,
                  ),
                FullButton(
                  full: state.fullResults,
                  tooltip: s(
                    state.fullResults ? 'view.halfResults' : 'view.fullResults',
                  ),
                  onPressed: onFull,
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
          if (below) ...[
            const Divider(),
            SizedBox(
              height: 42,
              child: Row(
                children: [
                  const SizedBox(width: 10),
                  Expanded(child: row),
                  if (onCopy != null)
                    IconButton(
                      tooltip: s('solution.copy'),
                      icon: const Icon(Icons.copy, size: 16),
                      onPressed: onCopy,
                    ),
                  const SizedBox(width: 4),
                ],
              ),
            ),
          ],
        ],
      );
    },
  );

  Widget _tab(ResultTab t, String label) => InkWell(
    onTap: () => state.showTab(t),
    child: Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            width: 2,
            color: state.tab == t ? Ui.accent : Colors.transparent,
          ),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontWeight: state.tab == t ? FontWeight.w600 : FontWeight.w400,
          color: state.tab == t ? Ui.accent : Ui.textSecondary,
        ),
      ),
    ),
  );

  Widget _status() {
    final s = state.strings;
    if (state.status == RunStatus.none) return const SizedBox.shrink();
    final outdated = state.isOutdated();
    final (color, text) = switch (state.status) {
      RunStatus.running => (
        Ui.accent,
        s(state.cancelling ? 'status.cancelling' : 'status.running'),
      ),
      RunStatus.solved => (Ui.ok, _solved()),
      RunStatus.noSolution => (Ui.warning, s('status.noSolution')),
      RunStatus.done => (Ui.ok, s('status.done')),
      RunStatus.checked => (Ui.ok, s('status.checked')),
      RunStatus.failed => (Ui.error, s('status.failed')),
      _ => (Ui.warning, s('status.cancelled')),
    };
    final time = state.running
        ? ''
        : ' · ${s.number(state.duration.inMilliseconds / 1000)} s';
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (state.running)
          const SizedBox.square(
            dimension: 13,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else
          Icon(
            Icons.circle,
            size: 9,
            color: outdated ? Ui.textSecondary : color,
          ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            outdated
                ? '${s('status.outdated')} · $text'
                : '${state.solvedModel}: $text$time',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: outdated ? Ui.textSecondary : color),
          ),
        ),
      ],
    );
  }

  String _solved() {
    final x = state.solutions!.solutions[state.solutionIndex];
    final name = state.solutions!.objectiveName;
    return '${x.status.toLowerCase()} · ${name.isEmpty ? '' : '$name = '}${state.strings.number(x.value, decimals: 6)}';
  }
}

class ResultsPanel extends StatelessWidget {
  final AppState state;

  /// shows the results over the full height or the model above them again
  final VoidCallback onFull;
  const ResultsPanel({super.key, required this.state, required this.onFull});

  @override
  Widget build(BuildContext context) {
    final header = _Header(state: state, onFull: onFull);
    return ColoredBox(
      color: Ui.surface,
      child: switch (state.tab) {
        ResultTab.solution => SolutionView(state: state, onFull: onFull),
        ResultTab.messages => _below(header, _messages(context)),
        ResultTab.output => _below(header, OutputView(state: state)),
      },
    );
  }

  Widget _messages(BuildContext context) {
    final s = state.strings;
    final failure = state.failure;
    if (failure == null && state.messages.isEmpty) {
      return Center(
        child: Text(
          s(
            state.status == RunStatus.none || state.running
                ? 'messages.none'
                : 'messages.empty',
          ),
          style: Ui.small,
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 4),
      children: [
        if (failure != null)
          ListTile(
            dense: true,
            leading: Icon(Icons.error_outline, size: 18, color: Ui.error),
            title: SelectableText(s(failure, state.failureArgs)),
            subtitle: state.failure != 'run.fatal'
                ? null
                : SelectableText(state.errorLine ?? ''),
          ),
        for (final m in state.messages)
          InkWell(
            onTap: m.line > 0 ? () => state.goTo(m) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    m.isError ? Icons.error_outline : Icons.warning_amber,
                    size: 16,
                    color: m.isError ? Ui.error : Ui.warning,
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 190,
                    child: Text(
                      m.line > 0
                          ? '${m.file}, ${s('line', {'n': m.line})}'
                          : m.file,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Ui.accent),
                    ),
                  ),
                  Expanded(child: Text(m.description)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

//*********** output ************

class OutputView extends StatefulWidget {
  final AppState state;
  const OutputView({super.key, required this.state});

  @override
  State<OutputView> createState() => _OutputViewState();
}

class _OutputViewState extends State<OutputView> {
  final _scroll = ScrollController();
  bool _follow = true;

  @override
  void initState() {
    super.initState();
    widget.state.output.addListener(_more);
    _more();
  }

  void _more() {
    if (!mounted) return;
    setState(() {});
    if (_follow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients)
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }
  }

  @override
  void dispose() {
    widget.state.output.removeListener(_more);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.state.output.lines;
    if (lines.isEmpty)
      return Center(
        child: Text(widget.state.strings('output.empty'), style: Ui.small),
      );
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (n) {
        if (n.dragDetails != null || n.scrollDelta != null) {
          _follow = _scroll.offset > _scroll.position.maxScrollExtent - 30;
        }
        return false;
      },
      child: SelectionArea(
        child: Scrollbar(
          controller: _scroll,
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.all(10),
            itemExtent: 17,
            itemCount: lines.length,
            itemBuilder: (_, i) => Text(
              lines[i],
              softWrap: false,
              overflow: TextOverflow.visible,
              style: TextStyle(
                fontFamily: Ui.monospace,
                fontSize: 12,
                height: 1.3,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

//*********** solution ************

/// Values of a variable or constraint with an index, e.g. all x[...]
class _Group {
  final String name;
  final List<List<String>> keys = [];
  final List<SolutionLine> lines = [];
  _Group(this.name);

  bool get matrix =>
      keys.isNotEmpty &&
      keys.first.length == 2 &&
      keys.every((k) => k.length == 2);
}

class SolutionView extends StatefulWidget {
  final AppState state;
  final VoidCallback onFull;
  const SolutionView({super.key, required this.state, required this.onFull});

  @override
  State<SolutionView> createState() => _SolutionViewState();
}

class _SolutionViewState extends State<SolutionView> {
  String _view = 'table'; // overview, table, variables, constraints
  String _filter = '';
  bool _nonZero = false;
  String? _group;
  Solution? _solution;
  List<_Group> _groups = const [];

  static List<_Group> _grouped(List<SolutionLine> lines) {
    final result = <String, _Group>{};
    for (final l in lines) {
      final name = l.index.isEmpty ? '' : l.symbol;
      final g = result.putIfAbsent(name, () => _Group(name));
      g.keys.add(l.index.isEmpty ? [l.name] : l.index);
      g.lines.add(l);
    }
    return result.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state, s = state.strings;
    final all = state.solutions;
    if (all == null || all.solutions.isEmpty) {
      final text = switch (state.status) {
        RunStatus.none || RunStatus.running => s('solution.none'),
        RunStatus.noSolution => [
          s('status.noSolution'),
          all?.solverMessage ?? '',
        ].where((t) => t.isNotEmpty).join('\n'),
        RunStatus.done => s('solution.done'),
        _ => s('solution.missing'),
      };
      final note = Text(text, textAlign: TextAlign.center, style: Ui.small);
      return _below(
        _Header(state: state, onFull: widget.onFull),
        all == null || state.status != RunStatus.noSolution
            ? Center(child: note)
            : Column(
                children: [
                  Padding(padding: const EdgeInsets.all(10), child: note),
                  const Divider(),
                  Expanded(child: _grid(_overview(null))),
                ],
              ),
      );
    }
    final x =
        all.solutions[state.solutionIndex.clamp(0, all.solutions.length - 1)];
    if (x != _solution) {
      _solution = x;
      _groups = _grouped(x.variables);
    }
    return _below(
      _Header(
        state: state,
        onFull: widget.onFull,
        onCopy: () => _copy(context),
        controls: (room) => _controls(x, all, room),
      ),
      _grid(_table(x)),
    );
  }

  List<Widget> _controls(Solution x, CmplSolutions all, _Room room) {
    final state = widget.state, s = state.strings;
    final views = {
      'overview': s('solution.overview'),
      'table': s('solution.table'),
      'variables': '${s('solution.variables')} (${x.variables.length})',
      'constraints': '${s('solution.constraints')} (${x.constraints.length})',
    };
    void show(String v) => setState(() => _view = v);
    return [
      if (room == _Room.medium)
        Choice<String>(value: _view, items: views, onChanged: show)
      else
        Segments(values: views, value: _view, onChanged: show),
      if (_view == 'table' && _groups.length > 1)
        Choice<String>(
          value: _current.name,
          items: {
            for (final g in _groups)
              g.name: g.name.isEmpty ? s('solution.single') : g.name,
          },
          onChanged: (v) => setState(() => _group = v),
        ),
      if (all.solutions.length > 1)
        Choice<int>(
          value: state.solutionIndex,
          items: {
            for (final (i, y) in all.solutions.indexed)
              i: '${s('solution.number', {'n': i + 1})}: ${s.number(y.value, decimals: 6)}',
          },
          onChanged: state.showSolution,
        ),
      if (_view == 'variables' || _view == 'constraints') ...[
        SizedBox(
          width: room == _Room.medium ? 140 : 170,
          child: TextFormField(
            initialValue: _filter,
            decoration: InputDecoration(hintText: s('solution.filter')),
            onChanged: (v) => setState(() => _filter = v.toLowerCase()),
          ),
        ),
        FilterChip(
          label: Text(s('solution.nonZero')),
          selected: _nonZero,
          showCheckmark: false,
          onSelected: (v) => setState(() => _nonZero = v),
        ),
      ],
    ];
  }

  _Group get _current =>
      _groups.where((g) => g.name == _group).firstOrNull ?? _groups.first;

  Widget _grid(_Table t) => t.rows.isEmpty
      ? Center(
          child: Text(widget.state.strings('solution.noRows'), style: Ui.small),
        )
      : DataGrid(
          key: ValueKey((
            _view,
            _group,
            widget.state.solutions,
            widget.state.solutionIndex,
          )),
          rowCount: t.rows.length,
          columns: t.columns,
          headerColumns: 1,
          text: (r, c) => t.rows[r][c],
          numeric: (_, c) => c >= t.firstNumeric,
        );

  String _number(double v) => widget.state.strings.number(v, decimals: 6);

  (Object, Object, Object, Object, Object)? _cacheKey;
  _Table? _cache;

  _Table _table(Solution x) {
    final key = (
      x,
      _view,
      _filter,
      _nonZero,
      (_group ?? '', widget.state.strings.language, widget.state.duration),
    );
    if (_cacheKey == key) return _cache!;
    _cacheKey = key;
    return _cache = _build(x);
  }

  /// objective function, size of the problem and solver; [x] is null without a solution
  _Table _overview(Solution? x) {
    final state = widget.state, s = state.strings, all = state.solutions!;
    String types(List<SolutionLine>? lines, Map<String, String> names) {
      final n = <String, int>{};
      for (final l in lines ?? const <SolutionLine>[]) {
        n.update(names[l.type] ?? l.type, (v) => v + 1, ifAbsent: () => 1);
      }
      return n.entries.map((e) => '${s.number(e.value)} ${e.key}').join(', ');
    }

    String count(int n, List<SolutionLine>? lines, Map<String, String> names) {
      // the solution may be limited to some of them with %display
      final t = lines?.length == n ? types(lines, names) : '';
      return '${s.number(n)}${t.isEmpty ? '' : ' ($t)'}';
    }

    return _Table(
      [s('stat.item'), s('stat.value')],
      [
        [s('stat.problem'), state.solvedModel ?? ''],
        [s('stat.objective'), all.objectiveName],
        [
          s('stat.sense'),
          switch (all.objectiveSense) {
            'min' => s('stat.min'),
            'max' => s('stat.max'),
            final other => other,
          },
        ],
        if (x != null) [s('stat.objectiveValue'), _number(x.value)],
        [s('stat.status'), x?.status ?? s('status.noSolution')],
        [
          s('stat.variables'),
          count(all.nrOfVariables, x?.variables, {
            'C': s('stat.continuous'),
            'I': s('stat.integer'),
            'B': s('stat.binary'),
          }),
        ],
        [
          s('stat.constraints'),
          count(all.nrOfConstraints, x?.constraints, const {
            'L': '≤',
            'G': '≥',
            'E': '=',
          }),
        ],
        [s('stat.solutions'), s.number(all.solutions.length)],
        [s('stat.solver'), all.solver],
        if (all.solverMessage.isNotEmpty)
          [s('stat.solverMessage'), all.solverMessage],
        [s('stat.time'), '${s.number(state.duration.inMilliseconds / 1000)} s'],
      ],
      2,
    );
  }

  _Table _build(Solution x) {
    final s = widget.state.strings;
    if (_view == 'overview') return _overview(x);
    if (_view == 'table' && _groups.isNotEmpty) {
      final g = _current;
      if (g.matrix) {
        final rows = <String, int>{}, columns = <String, int>{};
        for (final k in g.keys) {
          rows.putIfAbsent(k[0], () => rows.length);
          columns.putIfAbsent(k[1], () => columns.length);
        }
        // a sparse matrix is clearer as list
        if (rows.length * columns.length <= 4 * g.lines.length + 100) {
          final cells = [
            for (final r in rows.keys) [r, ...List.filled(columns.length, '')],
          ];
          for (var i = 0; i < g.lines.length; i++) {
            cells[rows[g.keys[i][0]]!][columns[g.keys[i][1]]! + 1] = _number(
              g.lines[i].activity,
            );
          }
          return _Table([g.name, ...columns.keys], cells, 1);
        }
      }
      final n = g.keys.map((k) => k.length).reduce((a, b) => a > b ? a : b);
      return _Table(
        [
          for (var i = 0; i < n; i++)
            g.name.isEmpty
                ? s('solution.name')
                : (n == 1 ? 'Index' : 'Index ${i + 1}'),
          g.name.isEmpty ? s('solution.activity') : g.name,
        ],
        [
          for (var i = 0; i < g.lines.length; i++)
            [
              ...g.keys[i],
              ...List.filled(n - g.keys[i].length, ''),
              _number(g.lines[i].activity),
            ],
        ],
        n,
      );
    }
    return _Table(
      [
        s('solution.name'),
        s('solution.type'),
        s('solution.activity'),
        s('solution.lower'),
        s('solution.upper'),
        s('solution.marginal'),
      ],
      [
        for (final l in _view == 'constraints' ? x.constraints : x.variables)
          if ((_filter.isEmpty || l.name.toLowerCase().contains(_filter)) &&
              (!_nonZero || l.activity != 0))
            [
              l.name,
              _view == 'constraints'
                  ? const {'L': '≤', 'G': '≥', 'E': '='}[l.type] ?? l.type
                  : l.type,
              _number(l.activity),
              l.lower == null ? '-∞' : _number(l.lower!),
              l.upper == null ? '∞' : _number(l.upper!),
              l.marginal == null ? '' : _number(l.marginal!),
            ],
      ],
      2,
    );
  }

  /// for Excel: columns separated by tabs, numbers in the format of the language
  Future<void> _copy(BuildContext context) async {
    final t = _table(_solution!);
    await Clipboard.setData(
      ClipboardData(
        text: [t.columns, ...t.rows].map((r) => r.join('\t')).join('\n'),
      ),
    );
    if (context.mounted)
      showNote(context, widget.state.strings('solution.copied'));
  }
}

class _Table {
  final List<String> columns;
  final List<List<String>> rows;
  final int firstNumeric;
  const _Table(this.columns, this.rows, this.firstNumeric);
}

//*********** small controls ************

/// gives an area the full height or the half again
class FullButton extends StatelessWidget {
  final bool full;
  final String tooltip;
  final VoidCallback onPressed;
  const FullButton({
    super.key,
    required this.full,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    icon: Icon(
      full ? Icons.close_fullscreen : Icons.open_in_full,
      size: 17,
      color: Ui.accent,
    ),
    onPressed: onPressed,
  );
}

class Segments extends StatelessWidget {
  final Map<String, String> values;
  final String value;
  final ValueChanged<String> onChanged;
  const Segments({
    super.key,
    required this.values,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Container(
    height: 30,
    decoration: BoxDecoration(
      border: Border.all(color: Ui.inputBorder),
      borderRadius: BorderRadius.circular(Ui.radius),
    ),
    clipBehavior: Clip.antiAlias,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final e in values.entries)
          Material(
            color: e.key == value ? Ui.accentLight : Ui.surface,
            child: InkWell(
              onTap: () => onChanged(e.key),
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  e.value,
                  style: TextStyle(
                    color: e.key == value ? Ui.accent : Ui.textMuted,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class Choice<T> extends StatelessWidget {
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;
  final String? tooltip;
  const Choice({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) => PopupMenuButton<(T,)>(
    tooltip: tooltip ?? '',
    onSelected: (v) => onChanged(v.$1),
    itemBuilder: (_) => [
      for (final e in items.entries)
        PopupMenuItem(
          value: (e.key,),
          height: Ui.menuItem,
          child: Text(
            e.value,
            style: TextStyle(
              fontWeight: e.key == value ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
    ],
    child: Container(
      height: 32,
      padding: const EdgeInsets.only(left: 10, right: 6),
      decoration: BoxDecoration(
        color: Ui.surface,
        border: Border.all(color: Ui.inputBorder),
        borderRadius: BorderRadius.circular(Ui.radius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Text(items[value] ?? '', overflow: TextOverflow.ellipsis),
          ),
          Icon(Icons.expand_more, size: 17, color: Ui.textSecondary),
        ],
      ),
    ),
  );
}
