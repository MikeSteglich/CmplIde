/// Settings: language, look and computing (this computer or a CMPL server).
library;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../backend/backend.dart';
import '../backend/backend_remote.dart';
import '../i18n/strings.dart';
import 'results_panel.dart' show Choice;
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
  bool _keyVisible = false;
  bool _badUrl = false;

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  late bool _use = state.onServer;
  bool _testing = false, _failed = false;
  String? _answer;

  bool _check({required bool needed}) {
    if (!localSupported) return true;
    final url = _url.text.trim(), u = Uri.tryParse(url);
    final ok = url.isEmpty
        ? !needed
        : u != null &&
              {'http', 'https'}.contains(u.scheme) &&
              u.host.isNotEmpty;
    if (!ok) setState(() => _badUrl = true);
    return ok;
  }

  void _ok() {
    if (!_check(needed: _use)) return;
    state.setServer(
      _url.text.trim(),
      _key.text.trim(),
      use: localSupported ? _use : null,
    );
    Navigator.pop(context);
  }

  Future<void> _test() async {
    if (!_check(needed: true)) return;
    setState(() => _testing = true);
    final s = state.strings;
    var failed = false;
    String answer;
    try {
      final i = await RemoteBackend(
        localSupported ? _url.text : state.serverUrl,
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
          width: 500,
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
                const SizedBox(height: 8),
                Text(
                  s('settings.server').toUpperCase(),
                  style: Ui.sectionLabel,
                ),
                const SizedBox(height: 8),
                if (localSupported)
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
                if (localSupported)
                  _row(
                    s('settings.url'),
                    TextField(
                      controller: _url,
                      decoration: InputDecoration(
                        hintText: 'https://…',
                        errorText: _badUrl ? s('settings.badUrl') : null,
                      ),
                      onChanged: (_) => setState(() => _badUrl = false),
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
