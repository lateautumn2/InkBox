import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/features/online/source_login.dart';

OnlineSource _source(Object original, {String engine = 'legado'}) =>
    OnlineSource(
      id: 1,
      engine: engine,
      identity: 'https://books.example/library/',
      name: 'Source',
      sourceUrl: 'https://books.example/library/',
      sourceGroup: '',
      original: original is String ? original : jsonEncode(original),
      revision: 1,
      enabled: true,
      discoverEnabled: true,
      searchable: true,
      discoverable: true,
    );

void main() {
  test(
    'Legado resolves loginUrl against the source and preserves URL state',
    () {
      final login = SourceLogin.fromSource(
        _source({'loginUrl': '../passport?continue=%2Flibrary#sign-in'}),
      );
      expect(login.kind, SourceLoginKind.web);
      expect(
        login.url.toString(),
        'https://books.example/passport?continue=%2Flibrary#sign-in',
      );
      expect(
        SourceLogin.fromSource(_source({'loginUrl': '//id.example/sign-in'}))
            .url
            ?.host,
        'id.example',
      );
    },
  );

  test(
    'Legado loginUi has priority, preserves field keys and button actions',
    () {
      final login = SourceLogin.fromSource(
        _source({
          'loginUi': jsonEncode([
            {'name': '账号'},
            {'name': '密码', 'type': 'password'},
            {
              'name': '帮助',
              'type': 'button',
              'action': 'https://books.example/help',
            },
          ]),
          'loginUrl': '@js:function login() {}',
        }),
      );
      expect(login.kind, SourceLoginKind.form);
      expect(login.fields.map((row) => (row.name, row.type)), [
        ('账号', 'text'),
        ('密码', 'password'),
        ('帮助', 'button'),
      ]);
      expect(login.fields.last.action, 'https://books.example/help');
      expect(login.url, isNull);
      expect(
        SourceLogin.fromSource(
          _source({
            'loginUi': [
              {'name': '账号'},
            ],
            'loginUrl': '/signin',
          }),
        ).url,
        Uri.https('books.example', '/signin'),
      );
      expect(
        SourceLogin.fromSource(_source({'loginUrl': '<js>login()</js>'})).kind,
        SourceLoginKind.script,
      );
    },
  );

  test(
    'malformed forms and unsupported URLs never fall back to the source home',
    () {
      for (final entry in [
        {'loginUi': '[', 'loginUrl': '/signin'},
        {
          'loginUi': [
            {'name': 'account', 'type': 'slider'},
          ],
        },
        {'loginUrl': 'javascript:submit()'},
        {'loginUrl': 'content://example.directory/private'},
        {'loginUrl': 'goToLogin()'},
        {
          'loginUrl': Uri.https(
            'books.example',
            '/sign-in',
          ).replace(userInfo: 'demo').toString(),
        },
      ]) {
        final login = SourceLogin.fromSource(_source(entry));
        expect(login.kind, SourceLoginKind.unsupported);
        expect(login.url, isNull);
      }
      expect(SourceLogin.fromSource(_source({})).kind, SourceLoginKind.none);
    },
  );

  test('Qingyue index login flag and standalone HTML callback declare a capability', () {
    const stub = '<script>async function getloginurl() { return ""; }</script>';
    for (final flag in [true, false]) {
      final login = SourceLogin.fromSource(
        _source({'html': stub, 'login': flag}, engine: 'qingyue'),
      );
      expect(login.kind, flag ? SourceLoginKind.qingyue : SourceLoginKind.none);
      expect(login.url, isNull);
    }
    expect(
      SourceLogin.fromSource(_source(stub, engine: 'qingyue')).kind,
      SourceLoginKind.qingyue,
    );
    expect(
      SourceLogin.fromSource(
        _source('<title>getloginurl</title>', engine: 'qingyue'),
      ).kind,
      SourceLoginKind.none,
    );
  });

  test('Qingyue getloginurl result distinguishes a web page, a form, and unusable data', () {
    final source = _source({'login': true}, engine: 'qingyue');
    // The Qingyue #151 definition returns the login.php URL including jumpurl.
    const url =
        'https://www.wenku8.net/login.php?jumpurl=https%3A%2F%2Fwww.wenku8.net%2Findex.php';
    expect(SourceLogin.fromQingyueResult(source, url).url?.toString(), url);
    final form = SourceLogin.fromQingyueResult(
      source,
      '[{"name":"用户","type":"text"},{"name":"口令","type":"password"}]',
    );
    expect(form.kind, SourceLoginKind.form);
    expect(form.fields.last.type, 'password');
    for (final invalid in [
      true,
      null,
      '',
      '[]',
      '[/login]',
      '/login',
      '//other.example/login',
    ]) {
      expect(
        SourceLogin.fromQingyueResult(source, invalid).kind,
        SourceLoginKind.unsupported,
      );
    }
  });
}
