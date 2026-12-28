/// Section of the settings for solvers that do not come with CMPL. Its entries count at once, also for cmpl itself.
library;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../backend/backend.dart';
import 'theme.dart';

class SolverSection extends StatefulWidget {
  final AppState state;
  final SolverSettings solvers;

  /// for tests: in place of the dialog of the system
  final Future<String?> Function()? choose;
  const SolverSection(this.state, this.solvers, {super.key, this.choose});

  @override
  State<SolverSection> createState() => _SolverSectionState();
}

class _SolverSectionState extends State<SolverSection> {
  SolverSettings get solvers => widget.solvers;
  Map<String, String> _own = const {}, _usable = const {};
  final _notes = <String, (String, bool)>{}; // text, whether it is an error
  String? _busy; // solver that is tested, empty: search
  bool _searched = false;

  String s(String key, [Map<String, Object> args = const {}]) =>
      widget.state.strings(key, args);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final own = await solvers.own(), usable = await solvers.usable();
    if (!mounted) return;
    setState(() {
      _own = own;
      _usable = usable;
    });
  }

  Future<void> _set(String name, String? path) async {
    _notes.remove(name);
    try {
      await solvers.set(name, path);
    } on BackendException catch (e) {
      _notes[name] = (s(e.key, e.args), true);
    } catch (e) {
      _notes[name] = ('$e', true);
    }
    await _load();
    await widget.state.connect(); // the list of solvers in the toolbar
  }

  Future<void> _choose(String name) async {
    final path = widget.choose != null
        ? await widget.choose!()
        : (await openFile())?.path;
    if (path == null || !mounted) return;
    await _set(name, path);
    if (_notes[name] == null && _usable[name] != null) await _test(name);
  }

  Future<void> _test(String name) async {
    if (!mounted) return;
    setState(() {
      _busy = name;
      _notes.remove(name);
    });
    String? error;
    try {
      error = await solvers.test(name);
    } on BackendException catch (e) {
      error = s(e.key, e.args);
    } catch (e) {
      error = '$e';
    }
    if (!mounted) return;
    setState(() {
      _busy = null;
      _notes[name] = error == null
          ? (s('solvers.works'), false)
          : (s('solvers.fails', {'reason': error}), true);
    });
  }

  Future<void> _search() async {
    setState(() => _busy = '');
    final found = <String>[];
    for (final name in solvers.names) {
      if (_usable[name] != null) continue;
      final path = await solvers.find(name);
      if (path == null) continue;
      await _set(name, path);
      if (_notes[name] == null) found.add(name);
    }
    for (final name in found) {
      await _test(name);
    }
    if (!mounted) return;
    setState(() {
      _busy = null;
      _searched = true;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(s('solvers').toUpperCase(), style: Ui.sectionLabel),
      const SizedBox(height: 6),
      Text(s('solvers.hint'), style: TextStyle(color: Ui.textSecondary)),
      const SizedBox(height: 6),
      for (final name in solvers.names) _row(name),
      const SizedBox(height: 4),
      Row(
        spacing: 12,
        children: [
          OutlinedButton(
            onPressed: _busy == null ? _search : null,
            child: Text(s('solvers.search')),
          ),
          Expanded(
            child: Text(
              _busy == ''
                  ? s('solvers.searching')
                  : _searched && solvers.names.any((n) => _usable[n] == null)
                  ? s('solvers.notFound', {
                      'names': solvers.names
                          .where((n) => _usable[n] == null)
                          .join(', '),
                    })
                  : '',
              style: TextStyle(color: Ui.textSecondary),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _row(String name) {
    final own = _own[name], path = _usable[name];
    final note = _busy == name
        ? (s('solvers.testing'), false)
        : _notes[name] ??
              (own != null && path != own && path == null
                  ? (s('solvers.noProgram'), true)
                  : null);
    return Padding(
      key: ValueKey('solver-$name'),
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(width: 72, child: Text(name)),
              Expanded(
                child: Tooltip(
                  message: own ?? path ?? '',
                  child: Text(
                    own ?? path ?? s('solvers.none'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: own == null && path == null
                        ? TextStyle(color: Ui.textSecondary)
                        : null,
                  ),
                ),
              ),
              if (own != null)
                IconButton(
                  tooltip: s('solvers.remove'),
                  onPressed: _busy == null ? () => _set(name, null) : null,
                  icon: const Icon(Icons.close, size: 16),
                ),
              TextButton(
                onPressed: _busy == null ? () => _choose(name) : null,
                child: Text(s('solvers.choose')),
              ),
              TextButton(
                onPressed: _busy == null && path != null
                    ? () => _test(name)
                    : null,
                child: Text(s('solvers.test')),
              ),
            ],
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(left: 72, bottom: 4),
              child: Text(
                note.$1,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: note.$2 ? Ui.error : Ui.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}
