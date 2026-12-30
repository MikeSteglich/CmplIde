library;

import 'package:flutter/material.dart';

import '../i18n/strings.dart';
import 'theme.dart';

/// short note at the lower edge
void showNote(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          behavior: SnackBarBehavior.floating,
          width: 520,
        ),
      );

/// Question with [answers] (key of the text -> value), the last one is emphasised; null: closed.
Future<T?> ask<T>(
  BuildContext context,
  String title,
  String text,
  List<(String, T)> answers,
) => showDialog<T>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title, style: const TextStyle(fontSize: 18)),
    content: SizedBox(width: 400, child: SelectableText(text)),
    actions: [
      for (final (i, (label, value)) in answers.indexed)
        i == answers.length - 1
            ? FilledButton(
                autofocus: true,
                onPressed: () => Navigator.pop(context, value),
                child: Text(label),
              )
            : TextButton(
                onPressed: () => Navigator.pop(context, value),
                child: Text(label),
              ),
    ],
  ),
);

/// Question before deleting; [items]: files the user may choose, a fixed one stays chosen. The names of the chosen ones,
/// null if cancelled.
Future<Set<String>?> confirmDelete(
  BuildContext context,
  Strings s,
  String title,
  String text,
  List<({String name, String note, bool chosen, bool fixed})> items,
) {
  final chosen = {
    for (final i in items)
      if (i.chosen) i.name,
  };
  return showDialog<Set<String>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title, style: const TextStyle(fontSize: 18)),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(text),
                if (items.isNotEmpty) const SizedBox(height: 10),
                for (final i in items)
                  CheckboxListTile(
                    value: chosen.contains(i.name),
                    onChanged: i.fixed
                        ? null
                        : (v) => setState(
                            () =>
                                v! ? chosen.add(i.name) : chosen.remove(i.name),
                          ),
                    enabled: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(i.name, style: const TextStyle(fontSize: 14)),
                    subtitle: i.note.isEmpty
                        ? null
                        : Text(i.note, style: Ui.small),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context),
            child: Text(s('cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Ui.error,
              foregroundColor: Ui.onAccent,
            ),
            onPressed: () => Navigator.pop(context, chosen),
            child: Text(s('delete')),
          ),
        ],
      ),
    ),
  );
}

/// input of one value for each of [names], null if cancelled
Future<List<String>?> askValues(
  BuildContext context,
  Strings s,
  String title,
  List<String> names, {
  List<String> initial = const [],
  String? text,
  bool secret = false,
}) => showDialog<List<String>>(
  context: context,
  builder: (_) => _ValuesDialog(s, title, names, initial, text, secret),
);

class _ValuesDialog extends StatefulWidget {
  final Strings strings;
  final String title;
  final List<String> names;
  final List<String> initial;
  final String? text; // above the fields
  final bool secret;
  const _ValuesDialog(
    this.strings,
    this.title,
    this.names,
    this.initial,
    this.text,
    this.secret,
  );

  @override
  State<_ValuesDialog> createState() => _ValuesDialogState();
}

class _ValuesDialogState extends State<_ValuesDialog> {
  /// the text is selected, of a file name the part before the ending
  static TextEditingController _field(String text) {
    final dot = text.lastIndexOf('.');
    return TextEditingController.fromValue(
      TextEditingValue(
        text: text,
        selection: TextSelection(
          baseOffset: 0,
          extentOffset: dot > 0 ? dot : text.length,
        ),
      ),
    );
  }

  late final _fields = [
    for (var i = 0; i < widget.names.length; i++)
      _field(widget.initial.elementAtOrNull(i) ?? ''),
  ];

  @override
  void dispose() {
    for (final f in _fields) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = _fields.every((f) => f.text.trim().isNotEmpty);
    void done() =>
        Navigator.pop(context, [for (final f in _fields) f.text.trim()]);
    return AlertDialog(
      title: Text(widget.title, style: const TextStyle(fontSize: 18)),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.text != null) Text(widget.text!),
            for (final (i, n) in widget.names.indexed)
              TextField(
                controller: _fields[i],
                autofocus: i == 0,
                obscureText: widget.secret,
                decoration: InputDecoration(labelText: n),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) =>
                    ok ? done() : FocusScope.of(context).nextFocus(),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(widget.strings('cancel')),
        ),
        FilledButton(
          onPressed: ok ? done : null,
          child: Text(widget.strings('ok')),
        ),
      ],
    );
  }
}

/// one of [names], null: none
Future<String?> choose(
  BuildContext context,
  String title,
  List<String> names,
) => showDialog<String>(
  context: context,
  builder: (context) => SimpleDialog(
    title: Text(title, style: const TextStyle(fontSize: 18)),
    children: [
      for (final n in names)
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, n),
          child: Text(n),
        ),
    ],
  ),
);
