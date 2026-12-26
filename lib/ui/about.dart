import 'package:flutter/material.dart';

import '../app_state.dart';

Future<void> showAbout(BuildContext context, AppState state) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(
          '$appName 2.0.0',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        content: SizedBox(
          width: 420,
          child: SelectableText(
            '${state.strings('about.text')}\n\nwww.coliop.org\n\n'
            'Cmpl, Coliop, pyCmpl, jCmpl, CmplServer: Mike Steglich\n'
            'CMPL: Thomas Schleiff, Mike Steglich',
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(state.strings('ok')),
          ),
        ],
      ),
    );
