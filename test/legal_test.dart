/// Links to the legal notice, privacy policy and source code in the web version.
library;

import 'dart:io';

import 'package:cmpl_ide/i18n/strings.dart';
import 'package:cmpl_ide/ui/legal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:url_launcher/link.dart';

void main() {
  testWidgets('links to the pages the server has', (t) async {
    Future<List<String>> links(String language, Set<String> pages) async {
      final s = (await t.runAsync(() => Strings.load(language)))!;
      final client = MockClient((r) async {
        final name = r.url.pathSegments.last;
        if (!pages.contains(name)) return http.Response('', 404);
        // this one stands for the app itself
        return http.Response(
          name == 'impressum_en.html' && pages.contains('app')
              ? '<script src="flutter_bootstrap.js">'
              : '<html>',
          200,
        );
      });
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LegalBar(s, key: UniqueKey(), client: client),
          ),
        ),
      );
      await t.pumpAndSettle();
      final urls = [
        for (final l in t.widgetList<Link>(find.byType(Link))) l.uri!,
      ];
      expect(urls.last.toString(), sourceCode);
      return [for (final u in urls.take(urls.length - 1)) u.pathSegments.last];
    }

    const german = {'impressum.html', 'datenschutz.html'};
    const english = {'impressum_en.html', 'datenschutz_en.html'};
    expect(await links('de', {}), isEmpty);
    expect(await links('de', {...german, ...english}), german);
    expect(await links('en', {...german, ...english}), english);
    expect(await links('en', german), german);
    expect(await links('en', {...german, ...english, 'app'}), [
      'impressum.html',
      'datenschutz_en.html',
    ]);
    expect(await links('fr', {'download.html', ...german}), [
      'download.html',
      ...german,
    ]);
  });

  test('downloads: all languages have all texts', () {
    final page = File('web/download.html').readAsStringSync();
    final keys = {
      for (final m in RegExp('data-t="([^"]+)"').allMatches(page)) m[1]!,
      'imprint',
      'privacy',
    };
    // the rest of the texts is English in the page itself
    for (final l in ['de', 'fr', 'it', 'es']) {
      final texts = RegExp(
        '\n  $l: \\{(.*?)\n  \\}',
        dotAll: true,
      ).firstMatch(page)![1]!;
      final found = {
        for (final m in RegExp(r"(\w+): '").allMatches(texts)) m[1]!,
      };
      // "Downloads" is the same in German
      expect({...found, 'title'}, keys, reason: l);
    }
  });

  test('templates', () {
    final pages = Directory(
      'legal',
    ).listSync().whereType<File>().where((f) => f.path.endsWith('.html'));
    expect(pages, hasLength(4));
    for (final f in pages) {
      final text = f.readAsStringSync();
      expect(text, contains('[['));
      for (final m in RegExp('(?:href|src)="([^":]+)"').allMatches(text)) {
        expect(
          ['legal', 'web'].any((d) => File('$d/${m[1]}').existsSync()),
          isTrue,
          reason: m[1],
        );
      }
    }
    // the web version itself has no pages of an operator
    for (final f in Directory('web').listSync()) {
      expect(f.path, isNot(matches('impressum|datenschutz')));
    }
  });
}
