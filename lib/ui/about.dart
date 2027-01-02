import 'package:flutter/material.dart';
import 'package:url_launcher/link.dart';

import '../app_state.dart';
import 'legal.dart' show sourceCode;
import 'theme.dart';

const _github = 'https://github.com/MikeSteglich';

Future<void> showAbout(BuildContext context, AppState state) async {
  String? cmpl;
  try {
    cmpl = await state.backend.version();
  } catch (_) {
    // no connection to the server
  }
  if (!context.mounted) return;
  final s = state.strings;

  Widget row(String what, Widget value) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            what,
            style: TextStyle(fontSize: 13, color: Ui.textSecondary),
          ),
        ),
        Expanded(child: value),
      ],
    ),
  );
  Widget text(String t) =>
      SelectableText(t, style: const TextStyle(fontSize: 13));

  /// one program: who wrote it, its license and its repository
  List<Widget> part(
    String name,
    List<(String, String)> people,
    String license,
    String url, [
    String? note,
  ]) => [
    const SizedBox(height: 16),
    Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
    const SizedBox(height: 6),
    if (note != null)
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(note, style: Ui.small),
      ),
    for (final (role, who) in people) row(role, text(who)),
    row(s('about.license'), text(license)),
    row(s('legal.source'), _RepositoryLink(url)),
  ];

  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Row(
        spacing: 14,
        children: [
          const Logo(56),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '$appName $appVersion',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
                Text(s('about.tagline'), style: Ui.small),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ...part(
                appName,
                [
                  (s('about.author'), 'Mike Steglich'),
                  (s('about.coAuthor'), 'Claude (Anthropic)'),
                ],
                'AGPL-3.0-or-later',
                sourceCode,
              ),
              ...part(
                'CMPL',
                [(s('about.authors'), 'Thomas Schleiff, Mike Steglich')],
                'GPL-3.0',
                '$_github/Cmpl2',
                [
                  s('about.text'),
                  if (cmpl != null)
                    '${s(state.onServer ? 'about.serverCmpl' : 'about.cmpl', {'version': cmpl})}',
                ].join('\n'),
              ),
              ...part(
                'pyCMPL',
                [(s('about.author'), 'Mike Steglich')],
                'LGPL-3.0-or-later',
                '$_github/pyCmpl',
                s('about.pyCmpl'),
              ),
              ...part(
                'CmplServer',
                [
                  (s('about.author'), 'Mike Steglich'),
                  (s('about.coAuthor'), 'Claude (Anthropic)'),
                ],
                'AGPL-3.0-or-later',
                '$_github/CmplServer',
              ),
              const SizedBox(height: 16),
              Text(
                s('about.thanksTitle'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              text(s('about.thanks')),
              const SizedBox(height: 16),
              Text(
                '© 2026 Mike Steglich, Technische Hochschule Wildau',
                style: Ui.small,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => showLicensePage(
            context: context,
            applicationName: appName,
            applicationVersion: appVersion,
          ),
          child: Text(s('about.licenses')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s('ok')),
        ),
      ],
    ),
  );
}

/// a real link in the web version: browsers block windows opened by a program as popups
class _RepositoryLink extends StatelessWidget {
  final String url;
  const _RepositoryLink(this.url);

  @override
  Widget build(BuildContext context) => Link(
    uri: Uri.parse(url),
    target: LinkTarget.blank,
    builder: (context, follow) => InkWell(
      onTap: follow,
      child: Text(
        url.replaceFirst('https://', ''),
        style: TextStyle(fontSize: 13, color: Ui.accent),
      ),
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
