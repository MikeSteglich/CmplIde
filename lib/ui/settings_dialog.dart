/// Settings: language, look and computing (this computer or a CMPL server).
library;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../backend/backend.dart';
import '../backend/backend_remote.dart';
import '../i18n/strings.dart';
import 'results_panel.dart' show Choice;
import 'solver_settings.dart';
import 'theme.dart';

Future<void> showSettings(BuildContext context, AppState state) =>
    showDialog<void>(context: context, builder: (_) => _Settings(state));

class _Settings extends StatefulWidget {
  final AppState state;
  const _Settings(this.state);

  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  AppState get state => widget.state;
  late final _url = TextEditingController(text: state.serverUrl);
  late final _key = TextEditingController(text: state.apiKey);
  late String _stored = state.apiKey; // key of the address in the field
  final _tested = <Uri, String>{}; // keys sent, not yet saved
  bool _keyVisible = false;
  String? _badUrl;

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  late bool _use = state.onServer;
  bool _testing = false, _failed = false;
  String? _answer;

  /// the address in the field, empty: the server of the page
  String get _address {
    final url = RemoteBackend.typedUrl(_url.text);
    return url.isEmpty ? state.pageServer ?? '' : url;
  }

  void _urlChanged(String _) => setState(() {
    _badUrl = _answer = null;
    // the key belongs to the address, one just typed in stays
    final typed = _key.text != _stored;
    _stored =
        (Uri.tryParse(_address) == null
            ? null
            : _tested[RemoteBackend.apiUrl(_address)]) ??
        state.apiKeyOf(_address);
    if (!typed) _key.text = _stored;
  });

  static const _publicServer = 'https://cmplstudio.de';

  bool _check({required bool needed}) {
    // the address shown in the empty field is meant
    if (needed && _address.isEmpty) {
      _url.text = _publicServer;
      _urlChanged('');
    }
    final url = _address, u = Uri.tryParse(url);
    final ok = url.isEmpty
        ? !needed
        : u != null &&
              {'http', 'https'}.contains(u.scheme) &&
              u.host.isNotEmpty;
    // browsers refuse http from a page with https, except for the own computer
    final blocked =
        ok &&
        u?.scheme == 'http' &&
        (state.pageServer ?? '').startsWith('https:') &&
        !{'localhost', '127.0.0.1'}.contains(u!.host);
    if (!ok || blocked) {
      setState(() => _badUrl = ok ? 'settings.httpsNeeded' : 'settings.badUrl');
    }
    return ok && !blocked;
  }

  void _ok() {
    if (!_check(needed: _use)) return;
    state.setServer(
      _address,
      _key.text.trim(),
      use: state.canComputeHere ? _use : null,
    );
    Navigator.pop(context);
  }

  Future<void> _test() async {
    if (!_check(needed: true)) return;
    _tested[RemoteBackend.apiUrl(_address)] = _stored = _key.text;
    setState(() => _testing = true);
    final s = state.strings;
    var failed = false;
    String answer;
    try {
      final i = await RemoteBackend(
        _address,
        _key.text.trim(),
        state.files,
      ).info();
      answer = s('settings.connected', {
        'version': '${i['cmpl']}',
        'solvers': (i['solvers'] as List? ?? const []).join(', '),
      });
    } on BackendException catch (e) {
      failed = true;
      answer = s(e.key, e.args);
    }
    if (!mounted) return;
    setState(() {
      _testing = false;
      _failed = failed;
      _answer = answer;
    });
  }

  Widget _row(String label, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        SizedBox(width: 130, child: Text(label)),
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: child),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) {
      final s = state.strings;
      return AlertDialog(
        title: Text(s('settings'), style: const TextStyle(fontSize: 18)),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _row(
                  s('settings.language'),
                  Choice<String>(
                    value: s.language,
                    items: {
                      for (final l in supportedLanguages) l: languageNames[l]!,
                    },
                    onChanged: state.setLanguage,
                  ),
                ),
                _row(
                  s('settings.look'),
                  Choice<ThemeMode>(
                    value: state.look,
                    items: {
                      for (final m in ThemeMode.values)
                        m: s('settings.look.${m.name}'),
                    },
                    onChanged: state.setLook,
                  ),
                ),
                if (state.solverSettings case final solvers?) ...[
                  const SizedBox(height: 8),
                  SolverSection(state, solvers),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 8),
                Text(
                  s('settings.server').toUpperCase(),
                  style: Ui.sectionLabel,
                ),
                const SizedBox(height: 8),
                if (state.canComputeHere)
                  _row(
                    s('settings.compute'),
                    Choice<bool>(
                      value: _use,
                      items: {
                        false: s('settings.compute.local'),
                        true: s('settings.compute.server'),
                      },
                      onChanged: (v) => setState(() => _use = v),
                    ),
                  ),
                _row(
                  s('settings.url'),
                  TextField(
                    controller: _url,
                    autocorrect: false,
                    decoration: InputDecoration(
                      hintText: state.pageServer ?? _publicServer,
                      helperText: state.pageServer == null
                          ? null
                          : s('settings.urlHint', {'url': state.pageServer!}),
                      helperMaxLines: 2,
                      errorText: _badUrl == null ? null : s(_badUrl!),
                      errorMaxLines: 2,
                    ),
                    onChanged: _urlChanged,
                    onSubmitted: (_) => _ok(),
                  ),
                ),
                _row(
                  s('settings.apiKey'),
                  TextField(
                    controller: _key,
                    obscureText: !_keyVisible,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      suffixIcon: IconButton(
                        tooltip: s('settings.showKey'),
                        onPressed: () =>
                            setState(() => _keyVisible = !_keyVisible),
                        icon: Icon(
                          _keyVisible
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 18,
                        ),
                      ),
                    ),
                    onSubmitted: (_) => _ok(),
                  ),
                ),
                Row(
                  spacing: 12,
                  children: [
                    OutlinedButton(
                      onPressed: _testing ? null : _test,
                      child: Text(s('settings.test')),
                    ),
                    Expanded(
                      child: Text(
                        _answer ?? '',
                        style: TextStyle(
                          color: _failed ? Ui.error : Ui.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(s('cancel')),
          ),
          FilledButton(onPressed: _ok, child: Text(s('ok'))),
        ],
      );
    },
  );
}
