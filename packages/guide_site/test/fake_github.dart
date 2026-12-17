import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Just enough of GitHub's REST API for opening a pull request with one
/// file in it, in memory: [files] on [base], and what was asked of it.
class FakeGitHub {
  FakeGitHub({this.files = const {}, this.failOn});

  /// Files on the default branch, by path.
  final Map<String, String> files;

  /// A request (`METHOD /path`, the start of it) to answer with a 500.
  final String? failOn;

  final requests = <String>[];
  final branches = <String, Map<String, String>>{};
  final pulls = <Map<String, dynamic>>[];
  final labels = <int, List<String>>{};
  String? token;

  static const base = 'trunk';

  http.Client get client => MockClient((request) async {
    final what = '${request.method} ${request.url.path}';
    requests.add(what);
    token = request.headers['authorization'];
    if (failOn != null && what.startsWith(failOn!)) {
      return http.Response('{"message":"broken"}', 500);
    }
    final path = request.url.path;
    final body = request.body.isEmpty ? null : jsonDecode(request.body);
    if (request.method == 'GET' && path == '/repos/o/data') {
      return _json({'default_branch': base});
    }
    if (request.method == 'GET' &&
        path == '/repos/o/data/git/ref/heads/$base') {
      return _json({
        'object': {'sha': 'abc123'},
      });
    }
    if (request.method == 'POST' && path == '/repos/o/data/git/refs') {
      final ref = (body as Map)['ref'] as String;
      branches[ref.substring('refs/heads/'.length)] = {...files};
      return _json({'ref': ref}, 201);
    }
    final contents = RegExp(r'^/repos/o/data/contents/(.+)$').firstMatch(path);
    if (contents != null && request.method == 'GET') {
      final ref = request.url.queryParameters['ref'];
      final text = ref == base
          ? files[contents[1]]
          : branches[ref]?[contents[1]];
      if (text == null) return http.Response('{"message":"Not Found"}', 404);
      return _json({
        'content': base64.encode(utf8.encode(text)),
        'sha': 'old-sha',
      });
    }
    if (contents != null && request.method == 'PUT') {
      final map = body as Map;
      final branch = branches[map['branch']]!;
      final path = contents[1]!;
      final expected = branch.containsKey(path)
          ? (files[path] == branch[path]
                ? 'old-sha'
                : 'sha-${branch[path].hashCode}')
          : null;
      if (map['sha'] != expected) {
        return http.Response('{"message":"sha mismatch"}', 409);
      }
      final text = utf8.decode(base64.decode(map['content'] as String));
      branch[path] = text;
      return _json({
        'content': {'sha': 'sha-${text.hashCode}'},
      }, 201);
    }
    if (request.method == 'POST' && path == '/repos/o/data/pulls') {
      final number = pulls.length + 1;
      pulls.add({...body as Map<String, dynamic>, 'number': number});
      return _json({
        'number': number,
        'html_url': 'https://github.com/o/data/pull/$number',
      }, 201);
    }
    final label = RegExp(
      r'^/repos/o/data/issues/(\d+)/labels$',
    ).firstMatch(path);
    if (label != null && request.method == 'POST') {
      labels[int.parse(label[1]!)] = [
        for (final l in (body as Map)['labels'] as List) l as String,
      ];
      return _json([]);
    }
    return http.Response('{"message":"no such route: $what"}', 404);
  });

  static http.Response _json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);
}
