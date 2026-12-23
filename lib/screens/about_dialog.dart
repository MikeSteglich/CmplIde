import 'package:flutter/material.dart';

/// Dart port of Coliop's ClpAbout dialog.
class ClpAboutDialog extends StatelessWidget {
  const ClpAboutDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (context) => const ClpAboutDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(
        'Cmpl Studio 1.0.0',
        textAlign: TextAlign.center,
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 22),
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Text(
              'Coliop and CMPL are COIN-OR projects initiated by the '
              'Technical University of Applied Sciences Wildau.',
              textAlign: TextAlign.center,
            ),
            SizedBox(height: 16),
            Text(
              'www.coliop.org',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 16),
            Text(
              'Team',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              'Cmpl, Coliop, pyCmpl, jCmpl, CmplServer - Mike Steglich',
              textAlign: TextAlign.center,
            ),
            Text(
              'CMPL - Thomas Schleiff, Mike Steglich',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('OK'),
        ),
      ],
    );
  }
}
