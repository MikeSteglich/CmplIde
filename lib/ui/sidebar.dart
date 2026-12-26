/// Files of the project: every model with its data and included files, then the others.
library;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../model/cmpl_model.dart';
import 'theme.dart';

class Sidebar extends StatelessWidget {
  final AppState state;
  final void Function(String name) onOpen;
  final VoidCallback onNew;
  const Sidebar({
    super.key,
    required this.state,
    required this.onOpen,
    required this.onNew,
  });

  @override
  Widget build(BuildContext context) {
    final s = state.strings;
    return ColoredBox(
      color: Ui.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(s('files').toUpperCase(), style: Ui.sectionLabel),
                ),
                IconButton(
                  onPressed: onNew,
                  tooltip: s('file.new'),
                  icon: const Icon(Icons.add, size: 18),
                  constraints: const BoxConstraints.tightFor(
                    width: 30,
                    height: 30,
                  ),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final m in state.models) ...[
                  _file(m.name, 0),
                  for (final f in m.files) ...[
                    _file(f, 1, missing: state.missing.contains(f)),
                    if (state.bookOf[f] case final b?)
                      _file(b, 2, missing: state.missing.contains(b)),
                  ],
                ],
                if (state.otherFiles.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 0, 4),
                    child: Text(
                      s('files.other').toUpperCase(),
                      style: Ui.sectionLabel,
                    ),
                  ),
                for (final f in state.otherFiles) _file(f, 0),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _file(String name, int level, {bool missing = false}) {
    final selected = state.currentFile?.name == name;
    final row = InkWell(
      onTap: () => onOpen(name),
      child: Container(
        color: selected ? Ui.accentLight : null,
        padding: EdgeInsets.fromLTRB(14.0 + 18 * level, 5, 10, 5),
        child: Row(
          children: [
            Icon(
              switch (kindOfFile(name)) {
                FileKind.model => Icons.functions,
                FileKind.data => Icons.table_rows_outlined,
                FileKind.xls => Icons.link,
                FileKind.excel => Icons.grid_on,
                _ => Icons.description_outlined,
              },
              size: 16,
              color: missing
                  ? Ui.inputBorder
                  : (selected ? Ui.accent : Ui.textSecondary),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                name,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: missing ? Ui.textSecondary : Ui.text,
                  fontStyle: missing ? FontStyle.italic : null,
                  fontWeight: level == 0 && name == state.model
                      ? FontWeight.w600
                      : null,
                ),
              ),
            ),
            if (state.isDirty(name))
              const Icon(Icons.circle, size: 7, color: Ui.accent),
          ],
        ),
      ),
    );
    return missing
        ? Tooltip(message: state.strings('file.missing'), child: row)
        : row;
  }
}
