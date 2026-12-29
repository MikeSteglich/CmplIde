/// Links of the web version to the downloads (web/download.html), to the source code and to the legal notice and
/// privacy policy of the operator. The last two are not part of the app, but of the server (legal/README.md).
library;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/link.dart';

import '../i18n/strings.dart';
import 'theme.dart';

/// source code of the free software (AGPL)
const sourceCode = 'https://github.com/MikeSteglich/CmplIde';

/// whether the server has this page beside the web version
Future<bool> pageExists(String name) async {
  try {
    final r = await http.head(Uri.base.resolve(name));
    return r.statusCode == 200;
  } on Exception {
    return false;
  }
}

/// line at the bottom of the window
class LegalBar extends StatefulWidget {
  final Strings strings;

  /// for tests
  final http.Client? client;
  const LegalBar(this.strings, {super.key, this.client});

  @override
  State<LegalBar> createState() => _LegalBarState();
}

class _LegalBarState extends State<LegalBar> {
  static const _names = [
    'impressum.html',
    'impressum_en.html',
    'datenschutz.html',
    'datenschutz_en.html',
    _downloads,
  ];
  static const _downloads = 'download.html';
  Set<String> _pages = const {};

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    final client = widget.client ?? http.Client();
    final found = await Future.wait([
      for (final n in _names) _exists(client, n),
    ]);
    if (widget.client == null) client.close();
    if (!mounted) return;
    setState(
      () => _pages = {
        for (final (i, n) in _names.indexed)
          if (found[i]) n,
      },
    );
  }

  static Future<bool> _exists(http.Client client, String name) async {
    try {
      final r = await client.get(Uri.base.resolve(name));
      // some servers answer with the app itself instead of 404
      return r.statusCode == 200 && !r.body.contains('flutter_bootstrap.js');
    } on Exception {
      return false;
    }
  }

  /// the page in the language of the app if there is one, the original is German
  String? _page(String kind) {
    final names = ['$kind.html', '${kind}_en.html'];
    return (widget.strings.language == 'de' ? names : names.reversed)
        .where(_pages.contains)
        .firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final links = [
      if (_pages.contains(_downloads))
        (s('legal.downloads'), '$_downloads?lang=${s.language}'),
      if (_page('impressum') case final url?) (s('legal.imprint'), url),
      if (_page('datenschutz') case final url?) (s('legal.privacy'), url),
      (s('legal.source'), sourceCode),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Ui.surface,
        border: Border(top: BorderSide(color: Ui.border)),
      ),
      child: Wrap(
        alignment: WrapAlignment.end,
        children: [
          for (final (i, (text, url)) in links.indexed) ...[
            if (i > 0) Text(' · ', style: Ui.small),
            _link(text, url),
          ],
        ],
      ),
    );
  }

  /// a real link of the page: browsers block windows opened by a program as popups
  Widget _link(String text, String url) => Link(
    uri: Uri.base.resolve(url),
    target: LinkTarget.blank,
    builder: (context, follow) => InkWell(
      onTap: follow,
      child: Text(text, style: Ui.small.copyWith(color: Ui.accent)),
    ),
  );
}
