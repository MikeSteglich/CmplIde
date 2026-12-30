/// Parts of the fields for a new set, parameter or output, the same for XlsData and CmplData.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../i18n/strings.dart';
import '../model/element_entry.dart';
import 'splitter.dart';
import 'theme.dart';

abstract final class ElementFields {
  static Color _c(int light, int dark) => Color(Ui.dark ? dark : light);
  static Color get setColor => _c(0xFF7B5CC4, 0xFFB79CF0);
  static Color get setFill => _c(0xFFEFEAFA, 0xFF352C4C);
  static Color get dataColor => _c(0xFF1D5FD1, 0xFF7AAAF8);
  static Color get dataFill => _c(0xFFE6EEFC, 0xFF23344F);

  /// width of the area with the fields, of [whole]
  static double width(AppState state, double whole) =>
      state.size('form', 250).clamp(180.0, whole < 380 ? 180.0 : whole - 200);

  static Widget splitter(AppState state, double width) => Splitter(
    Axis.vertical,
    key: const ValueKey('form.splitter'),
    size: width,
    onMove: (v) => state.setSize('form', v),
    onReset: () => state.setSize('form', 250),
  );

  /// height of what is tapped
  static double get height => Ui.touch ? 40 : 28;

  static TextStyle get mono =>
      TextStyle(fontSize: 12, fontFamily: Ui.monospace);

  /// [child] with its label at the left
  static Widget row(String label, Widget child) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 64,
          height: height,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.only(right: 4),
          child: Text(
            label,
            style: Ui.small,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Expanded(child: child),
      ],
    ),
  );

  static InputDecoration input({String? hint, String? size}) => InputDecoration(
    hint: hint == null
        ? null
        : Text(
            hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: Ui.faint),
          ),
    contentPadding: EdgeInsets.symmetric(
      horizontal: 8,
      vertical: Ui.touch ? 10 : 6,
    ),
    suffixIcon: size == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(size, style: Ui.small),
          ),
    suffixIconConstraints: const BoxConstraints(),
  );

  static Widget note(String text) => Padding(
    padding: const EdgeInsets.only(top: 5),
    child: Text(text, style: Ui.small),
  );

  static Widget warning(String text) => Container(
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
    decoration: BoxDecoration(
      color: Ui.warningLight,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(text, style: TextStyle(fontSize: 12, color: Ui.warning)),
  );

  /// The fields with a frame. Escape is [cancel], undo works in the fields and not in the file.
  static Widget frame(List<Widget> children, {required VoidCallback cancel}) {
    const key = LogicalKeyboardKey.keyZ;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): cancel},
      child: Shortcuts(
        shortcuts: {
          SingleActivator(key, meta: mac, control: !mac): const UndoTextIntent(
            SelectionChangedCause.keyboard,
          ),
          SingleActivator(key, meta: mac, control: !mac, shift: true):
              const RedoTextIntent(SelectionChangedCause.keyboard),
        },
        child: Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Ui.surface,
            border: Border.all(color: Ui.accent, width: 1.5),
            borderRadius: BorderRadius.circular(Ui.radius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }

  static Widget buttons(
    Strings s, {
    required VoidCallback cancel,
    required VoidCallback? ok,
    Key? key,
  }) => Padding(
    key: key,
    padding: const EdgeInsets.only(top: 8),
    child: OverflowBar(
      alignment: MainAxisAlignment.end,
      overflowAlignment: OverflowBarAlignment.end,
      spacing: 6,
      children: [
        TextButton(
          style: TextButton.styleFrom(minimumSize: Size(0, height)),
          onPressed: cancel,
          child: Text(s('cancel')),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: Size(0, height)),
          onPressed: ok,
          child: Text(s('ok')),
        ),
      ],
    ),
  );

  /// Scrolls to the buttons with [key] if they are below the visible part.
  static void show(GlobalKey key) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = key.currentContext;
        if (c == null || !c.mounted) return;
        Scrollable.ensureVisible(
          c,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      });

  static Widget square(Color color) => Container(
    width: 10,
    height: 10,
    margin: const EdgeInsets.only(right: 8),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(2),
    ),
  );
}

/// two halves over the whole width
class Halves extends StatelessWidget {
  final String first, second;
  final bool value; // true: the first one
  final ValueChanged<bool> onChanged;
  const Halves({
    super.key,
    required this.first,
    required this.second,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget half(String text, bool v) => Expanded(
      child: Material(
        color: v == value ? Ui.accentLight : Ui.surface,
        child: InkWell(
          onTap: v == value ? null : () => onChanged(v),
          child: Center(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: v == value ? Ui.accent : Ui.textSecondary,
                fontWeight: v == value ? FontWeight.w500 : FontWeight.w400,
              ),
            ),
          ),
        ),
      ),
    );
    return Container(
      height: ElementFields.height,
      decoration: BoxDecoration(
        border: Border.all(color: Ui.inputBorder),
        borderRadius: BorderRadius.circular(Ui.radius),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          half(first, true),
          VerticalDivider(width: 1, color: Ui.inputBorder),
          half(second, false),
        ],
      ),
    );
  }
}

/// small box to tap
class Pill extends StatelessWidget {
  final String text;
  final String? size; // small behind it
  final bool chosen, removable, code;
  final VoidCallback? onTap;
  const Pill(
    this.text, {
    super.key,
    this.size,
    this.chosen = false,
    this.removable = false,
    this.code = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = chosen ? Ui.accent : Ui.text;
    return Material(
      color: chosen ? Ui.accentLight : Ui.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: chosen ? Ui.accent : Ui.inputBorder),
        borderRadius: BorderRadius.circular(Ui.radius),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: ElementFields.height - 2,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Flexible(
                child: Text(
                  text,
                  overflow: TextOverflow.ellipsis,
                  style: code
                      ? ElementFields.mono.copyWith(color: color)
                      : TextStyle(fontSize: 12, color: color),
                ),
              ),
              if (size != null) Text(size!, style: Ui.small),
              if (removable) Icon(Icons.close, size: 13, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _pills(List<Widget> children) =>
    Wrap(spacing: 6, runSpacing: 6, children: children);

/// The sets a parameter or an output is defined over. What fits [rows] and [columns] is offered, all others can be
/// added. Without a size of the values the sets decide on it.
class SetsField extends StatelessWidget {
  final Strings strings;
  final List<KnownSet> known;
  final int? rows, columns;
  final List<String> value;
  final ValueChanged<List<String>> onChanged;
  const SetsField({
    super.key,
    required this.strings,
    required this.known,
    required this.rows,
    required this.columns,
    required this.value,
    required this.onChanged,
  });

  static int _size(List<KnownSet> known, String name) =>
      known.where((s) => s.name == name).firstOrNull?.size ?? 0;

  /// whether [value] fits, null: not known
  static bool? fits(
    List<KnownSet> known,
    List<String> value,
    int? rows,
    int? columns,
  ) {
    if (rows == null || columns == null) return null;
    if (value.any((n) => !known.any((s) => s.name == n))) return null;
    final sizes = [for (final n in value) _size(known, n)];
    return rowSets(sizes, rows, columns) != null ||
        sizes.length == 1 && sizes.single == rows * columns;
  }

  @override
  Widget build(BuildContext context) {
    final s = strings, r = rows, c = columns;
    final sized = r != null && c != null;
    final fitting = sized
        ? fittingSets(known, r, c).take(8).toList()
        : const <List<String>>[];
    final several =
        fitting.length > 1 &&
        fitting.any((f) => f.join(',') == value.join(','));
    final sizes = [for (final n in value) _size(known, n)];
    final ok = fits(known, value, r, c);
    final many = sized && r * c > 1;
    if (known.isEmpty && value.isEmpty) {
      return many ? ElementFields.note(s('sets.none')) : const SizedBox();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ElementFields.row(
          s('sets.over'),
          Tooltip(
            message: several
                ? s('sets.several')
                : ok == true && value.isNotEmpty
                ? _fit(s, sizes, r!, c!)
                : '',
            child: _pills([
              if (several)
                for (final f in fitting)
                  Pill(
                    f.join(','),
                    chosen: f.join(',') == value.join(','),
                    onTap: () => onChanged(f),
                  )
              else
                for (final (i, n) in value.indexed)
                  Pill(
                    n,
                    chosen: true,
                    removable: true,
                    onTap: () => onChanged([...value]..removeAt(i)),
                  ),
              if (known.isNotEmpty)
                PopupMenuButton<String>(
                  tooltip: s('sets.add'),
                  onSelected: (n) => onChanged([...value, n]),
                  itemBuilder: (_) => [
                    for (final k in known)
                      PopupMenuItem(
                        value: k.name,
                        height: Ui.menuItem,
                        child: Row(
                          spacing: 12,
                          children: [
                            Text(k.name, style: ElementFields.mono),
                            Text(s.number(k.size), style: Ui.small),
                          ],
                        ),
                      ),
                  ],
                  child: IgnorePointer(
                    child: Pill(
                      value.isEmpty ? '+ ${s('element.set')}' : '+',
                      code: false,
                    ),
                  ),
                ),
            ]),
          ),
        ),
        if (many && value.isEmpty)
          ElementFields.warning(
            fitting.isEmpty
                ? s('sets.noFit', {
                    'size': '$r × $c',
                    'sets': known
                        .map((k) => '${k.name} (${k.size})')
                        .join(', '),
                  })
                : s('sets.needed'),
          )
        else if (ok == false)
          ElementFields.warning(
            s('sets.wrong', {
              'sets': value.isEmpty ? s('sets.noSet') : value.join(','),
              'need': value.isEmpty ? '1' : sizes.join(' × '),
              'size': '$r × $c',
            }),
          ),
      ],
    );
  }

  String _fit(Strings s, List<int> sizes, int r, int c) {
    final k = rowSets(sizes, r, c) ?? 0;
    return r == 1 || c == 1 || k == 0
        ? s('sets.fitOne', {'n': r * c, 'a': value.join(',')})
        : s('sets.fit', {
            'rows': r,
            'a': value.take(k).join(','),
            'columns': c,
            'b': value.skip(k).join(','),
          });
  }
}

/// Entries of a set in [rows] and [columns]. In a single row the question is whether it is one entry.
class SetSize extends StatelessWidget {
  final Strings strings;
  final int rows, columns, rank;
  final ValueChanged<bool> onSingle;
  const SetSize({
    super.key,
    required this.strings,
    required this.rows,
    required this.columns,
    required this.rank,
    required this.onSingle,
  });

  @override
  Widget build(BuildContext context) {
    final s = strings;
    if (rows == 1 && columns > 1) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: _pills([
          for (final single in const [false, true])
            Pill(
              s(single ? 'set.oneEntry' : 'data.elements', {'n': columns}),
              code: false,
              chosen: single == (rank > 1),
              onTap: () => onSingle(single),
            ),
        ]),
      );
    }
    return rank == 1
        ? const SizedBox()
        : ElementFields.note(s('set.tuples', {'n': rows, 'rank': rank}));
  }
}

/// parts of an entry of a set, if no values tell them
class RankField extends StatelessWidget {
  final Strings strings;
  final int value;
  final ValueChanged<int> onChanged;
  const RankField({
    super.key,
    required this.strings,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => ElementFields.row(
    strings('set.rank'),
    _pills([
      for (final n in [1, 2, 3, if (value > 3) value])
        Pill('$n', chosen: n == value, onTap: () => onChanged(n)),
      PopupMenuButton<int>(
        tooltip: '',
        onSelected: onChanged,
        itemBuilder: (_) => [
          for (var n = 4; n <= 9; n++)
            PopupMenuItem(value: n, height: Ui.menuItem, child: Text('$n')),
        ],
        child: IgnorePointer(child: Pill(strings('set.more'), code: false)),
      ),
    ]),
  );
}

/// one of [keys], each with its meaning
class KeyField extends StatelessWidget {
  final String value, tooltip;
  final Map<String, String> keys;
  final ValueChanged<String> onChanged;
  const KeyField({
    super.key,
    required this.value,
    required this.tooltip,
    required this.keys,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => PopupMenuButton<String>(
      tooltip: tooltip,
      initialValue: value,
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(minWidth: 270, maxWidth: 420),
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final k in keys.entries)
          PopupMenuItem(
            value: k.key,
            height: Ui.menuItem,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 86,
                  child: Text(k.key, style: ElementFields.mono),
                ),
                Flexible(
                  child: Text(
                    k.value,
                    style: Ui.small,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        height: ElementFields.height,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: Ui.surface,
          border: Border.all(color: Ui.inputBorder),
          borderRadius: BorderRadius.circular(Ui.radius),
        ),
        child: Row(
          children: [
            Expanded(child: Text(value, style: ElementFields.mono)),
            Icon(Icons.expand_more, size: 16, color: Ui.textSecondary),
          ],
        ),
      ),
    ),
  );
}
