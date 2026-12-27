import 'package:flutter/material.dart';

import '../app_state.dart';

Future<void> showAbout(BuildContext context, AppState state) async {
  String? cmpl;
  try {
    cmpl = await state.backend.version();
  } catch (_) {
    // no connection to the server
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Row(
        spacing: 14,
        children: [
          Logo(56),
          Text(
            '$appName $appVersion',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: SelectableText(
          '${state.strings('about.text')}\n\n'
          '${cmpl == null ? '' : '${state.strings(state.onServer ? 'about.serverCmpl' : 'about.cmpl', {'version': cmpl})}\n\n'}'
          'www.coliop.org\n\n'
          'Cmpl, Coliop, pyCmpl, jCmpl, CmplServer: Mike Steglich\n'
          'CMPL: Thomas Schleiff, Mike Steglich\n\n'
          '© 2026 Mike Steglich, Technische Hochschule Wildau\n'
          '${state.strings('about.license')}: AGPL-3.0-or-later\n'
          'https://github.com/MikeSteglich/CmplIde',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () =>
              showLicensePage(context: context, applicationName: appName),
          child: Text(state.strings('about.licenses')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(state.strings('ok')),
        ),
      ],
    ),
  );
}

class Logo extends StatelessWidget {
  final double size;
  const Logo(this.size, {super.key});

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/icon/cmpl_studio.png',
    width: size,
    height: size,
    filterQuality: FilterQuality.medium,
  );
}
