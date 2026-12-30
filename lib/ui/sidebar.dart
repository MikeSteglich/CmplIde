/// Files of the project: every model with its data and included files. Files without a model are not shown.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../model/cmpl_model.dart';
import 'theme.dart';

class Sidebar extends StatelessWidget {
  final AppState state;
  final void Function(String name) onOpen;

  /// null while it is not possible
  final void Function(String name)? onDelete;
  const Sidebar({
    super.key,
    required this.state,
    required this.onOpen,
    this.onDelete,
  });

  Future<void> _menu(BuildContext context, String name, Offset at) async {
    // the position is one of the window, the menu is laid out in the enlarged area
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final f = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromSize(
        overlay.globalToLocal(at) & Size.zero,
        overlay.size,
      ),
      items: [
        PopupMenuItem(
          value: () => onDelete!(name),
          height: Ui.menuItem,
          child: Text(state.strings('delete.menu')),
        ),
      ],
    );
    f?.call();
  }

  @override
  Widget build(BuildContext context) {
    final s = state.strings, expanded = state.expanded;
    // the menu of the browser would cover the one of the list
    return MouseRegion(
      onEnter: kIsWeb ? (_) => BrowserContextMenu.disableContextMenu() : null,
      onExit: kIsWeb ? (_) => BrowserContextMenu.enableContextMenu() : null,
      child: ColoredBox(
        color: Ui.surface,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
              child: Text(s('files').toUpperCase(), style: Ui.sectionLabel),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final m in state.models)
                    if (!expanded.contains(m.name) && m.shown.isNotEmpty)
                      _file(m.name, 0, open: false, hidden: _below(m))
                    else ...[
                      _file(m.name, 0, open: m.shown.isEmpty ? null : true),
                      for (final f in m.shown) ...[
                        _file(f, 1, missing: state.missing.contains(f)),
                        if (state.bookOf[f] case final b?)
                          _file(b, 2, missing: state.missing.contains(b)),
                      ],
                    ],
                ],
              ),
            ),
            if (state.disk != null && state.directory != null)
              Tooltip(
                message: s(
                  state.bundle != null
                      ? !state.disk!.writes
                            ? 'web.placeBundleDownload'
                            : 'web.placeBundle'
                      : !state.disk!.writes
                      ? 'web.placeDownloadText'
                      : state.diskFolder == null
                      ? 'web.placeFilesText'
                      : 'web.placeFolderText',
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 10, 10),
                  child: Row(
                    spacing: 8,
                    children: [
                      Icon(
                        state.disk!.writes
                            ? Icons.save_outlined
                            : Icons.download_outlined,
                        size: 15,
                        color: Ui.textSecondary,
                      ),
                      Expanded(
                        child: Text(
                          !state.disk!.writes
                              ? s('web.placeDownload')
                              : state.bundle ??
                                    state.diskFolder ??
                                    s('web.placeFiles'),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: Ui.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Set<String> _below(ModelFiles m) => {
    for (final f in m.shown) ...[f, ?state.bookOf[f]],
  };

  /// [open]: whether the files of the model are shown, null without files. [hidden]: those not shown, the row stands
  /// for them
  Widget _file(
    String name,
    int level, {
    bool missing = false,
    bool? open,
    Set<String> hidden = const {},
  }) {
    final current = state.currentFile?.name;
    final selected = current == name || hidden.contains(current);
    final deletes = onDelete != null && !missing && !isOutside(name);
    late Offset at;
    final row = Builder(
      builder: (context) => InkWell(
        onTap: () => onOpen(name),
        onTapDown: (d) => at = d.globalPosition,
        onLongPress: deletes ? () => _menu(context, name, at) : null,
        onSecondaryTapUp: deletes
            ? (d) => _menu(context, name, d.globalPosition)
            : null,
        child: Container(
          color: selected ? Ui.accentLight : null,
          padding: EdgeInsets.fromLTRB(
            4.0 + (level == 0 ? 0 : 22 + 18 * level),
            0,
            10,
            0,
          ),
          constraints: const BoxConstraints(minHeight: 29),
          child: Row(
            children: [
              if (level == 0)
                SizedBox(
                  width: 22,
                  child: open == null
                      ? null
                      : IconButton(
                          onPressed: () => state.toggleExpanded(name),
                          tooltip: state.strings(
                            open ? 'files.collapse' : 'files.expand',
                          ),
                          icon: Icon(
                            open ? Icons.expand_more : Icons.chevron_right,
                            size: 17,
                          ),
                          constraints: const BoxConstraints.tightFor(
                            width: 22,
                            height: 26,
                          ),
                          padding: EdgeInsets.zero,
                        ),
                ),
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
              if (missing)
                Text(state.strings('files.missing'), style: Ui.small),
              if (state.isDirty(name) || hidden.any(state.isDirty))
                Icon(Icons.circle, size: 7, color: Ui.accent),
            ],
          ),
        ),
      ),
    );
    return missing
        ? Tooltip(message: state.strings('file.missing'), child: row)
        : row;
  }
}
