/// Settings: language, look and computing (this computer or a CMPL server).
library;

import 'package:flutter/material.dart';

import '../app_state.dart';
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

  void _ok() {
    final url = _url.text.trim(), u = Uri.tryParse(url);
    if (url.isNotEmpty &&
        (u == null ||
            !{'http', 'https'}.contains(u.scheme) ||
            u.host.isEmpty)) {
      setState(() => _badUrl = true);
      return;
    }
    state.setServer(url, _key.text.trim());
    Navigator.pop(context);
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
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Ui.warningLight,
                    borderRadius: BorderRadius.circular(Ui.radius),
                  ),
                  child: Text(s('settings.serverLater')),
                ),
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
