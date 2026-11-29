import 'dart:convert';

import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_transport.dart';

/// A native Legado JSON definition with CSS, XPath, fallback and two page rules.
const legadoFixture = r'''
[{
  "bookSourceUrl":"https://legado.example",
  "bookSourceName":"Fixture Legado",
  "bookSourceType":0,
  "enabledExplore":true,
  "untouched":{"custom":true},
  "searchUrl":"/search?q={{key}}&p={{page}}",
  "exploreUrl":"Classics::/search?q=classics&p={{page}}",
  "ruleSearch":{
    "bookList":"@css:article",
    "name":"@css:.missing@text||@xpath:.//h2/text()##^\\[New\\]\\s*##",
    "author":"@css:.author@text",
    "bookUrl":"@css:a@href"
  },
  "ruleExplore":{"bookList":"@css:article","name":"@css:h2@text","bookUrl":"@css:a@href"},
  "ruleBookInfo":{"name":"@css:h1@text","tocUrl":"@css:.toc@href"},
  "ruleToc":{
    "chapterList":"@css:.chapter",
    "chapterName":"@css:a@text","chapterUrl":"@css:a@href",
    "nextTocUrl":"@css:.more@href"
  },
  "ruleContent":{"content":"@css:main@html","nextContentUrl":"@css:.more@href"}
}]
''';

/// Authored from the upstream Qingyue index and WebView function contract.
const qingyueHtml = r'''
<!doctype html><html><head><title>Fixture Qingyue</title></head>
<body><div id="source"></div></body>
<script>
const host = window.flutter_inappwebview;
const ready = host.callHandler('CookieJar', true);
const base = 'https://qingyue.example';
async function get(path) {
  await ready;
  const response = await host.callHandler('http', 'get', base + path, '', '{}', true, '');
  if (response.statusCode !== 200 || !response.body) throw Error('bad HTTP response');
  return response.data;
}
async function search(key, page) {
  if (!(await host.callHandler('device'))) throw Error('missing platform name');
  await host.callHandler('cache.set', 'keyword', key);
  return await get('/search?q=' + encodeURIComponent(key) + '&p=' + page);
}
async function info(bookurl) { return await get(bookurl); }
async function chapter(tocUrl, bookurl) {
  if (bookurl !== '/book/alpha') throw Error('unexpected book URL');
  return await get(tocUrl);
}
async function content(chapterId, bookurl, index) {
  if (bookurl !== '/book/alpha' || typeof index !== 'number') throw Error('missing args');
  return await get(chapterId);
}
async function getfinds() { return JSON.stringify([
  {title:'Classics',url:'classics',type:0,width:1},
  {title:'External',url:'https://example.com',type:1,width:3},
  {title:'Era',type:2,width:0,chars:['Any','Classic'],default:'Any'},
  {title:'Keyword',type:3,width:0,default:''},
  {title:'Apply',type:4,width:0,action:"await host.callHandler('cache.set', 'applied', (await host.callHandler('cache.get', 'Era')) + ':' + (await host.callHandler('cache.get', 'Keyword')));"}
]); }
async function find(url, page) {
  const applied = await host.callHandler('cache.get', 'applied');
  return get('/search?q=' + url + '&p=' + page + (applied ? '&filters=' + encodeURIComponent(applied) : ''));
}
</script></html>
''';

String qingyueIndex({
  String html = qingyueHtml,
  String url = 'https://qingyue.example',
}) => jsonEncode([
  {
    'bookSourceUrl': url,
    'bookSourceName': 'Fixture Qingyue',
    'bookSourceGroup': 'Fixture',
    'html': html,
    'enabled': true,
    'enabledExplore': true,
    'author': 'Fixture',
    'help': true,
    'login': false,
    'additional': 'retained',
  },
]);

const _book = {
  'bookUrl': '/book/alpha',
  'name': 'Alpha',
  'author': 'Reader',
  'tocUrl': '/toc/alpha',
  'intro': '@html:<p>Intro</p><script>alert(1)</script>',
  'latestChapterTitle': 'Chapter Two',
  'type': 0,
};

class OnlineFixtureTransport implements SourceTransport {
  final requests = <Uri>[];
  final sentRequests = <SourceRequest>[];
  final overrides = <String, SourceResponse>{};
  final pauses = <String, Future<void> Function()>{};
  bool offline = false;

  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async {
    cancel.check();
    final uri = request.uri;
    requests.add(uri);
    sentRequests.add(request);
    await pauses[uri.toString()]?.call();
    cancel.check();
    if (offline) {
      throw const SourceException(
        SourceErrorKind.network,
        'Fixture is offline',
      );
    }
    final override = overrides[uri.toString()];
    if (override != null) return override;
    final text = switch ((uri.host, uri.path)) {
      ('legado.example', '/source.json') => legadoFixture,
      ('legado.example', '/search') => uri.queryParameters['p'] == '2' ? '' : '<article><h2>[New] Alpha</h2><i class="author">Reader</i><a href="books/alpha">Alpha</a></article>',
      ('legado.example', '/books/alpha') =>
        '<h1>Alpha</h1><a class="toc" href="../toc/first">Contents</a>',
      ('legado.example', '/toc/first') => '<li class="chapter"><a href="../text/one">Chapter One</a></li><a class="more" href="second">More</a>',
      ('legado.example', '/toc/second') => '<li class="chapter"><a href="../text/one">Chapter One</a></li><li class="chapter"><a href="../text/two">Chapter Two</a></li><a class="more" href="first">More</a>',
      ('legado.example', '/text/one') => '<main><p>Legado chapter first.</p></main><a class="more" href="one-p2">More</a>',
      ('legado.example', '/text/one-p2') => '<main><p>Legado chapter second.</p></main><a class="more" href="two">Next chapter</a>',
      ('legado.example', '/text/two') =>
        '<main>Separate Legado chapter.</main>',
      ('qingyue.example', '/search') =>
        uri.queryParameters['p'] == '2' ? '[]' : jsonEncode([_book]),
      ('qingyue.example', '/book/alpha') => jsonEncode(_book),
      ('qingyue.example', '/toc/alpha') => jsonEncode([
        {'name': 'Volume', 'isVolume': true},
        {'chapterId': '/chapter/one', 'name': 'Chapter One', 'index': 0},
        {
          'chapterId': '/chapter/two',
          'name': 'Chapter Two',
          'index': 1,
          'isVip': true,
          'isPay': false,
        },
      ]),
      ('qingyue.example', '/chapter/one') => 'A Qingyue paragraph.\r\n<img src="https://img.example/one">Another line.',
      _ => throw StateError('Unmapped fixture request $uri'),
    };
    return SourceResponse(uri, text, bytes: utf8.encode(text));
  }
}
