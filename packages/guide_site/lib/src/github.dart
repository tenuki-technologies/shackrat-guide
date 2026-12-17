import 'dart:convert';

import 'package:guide_data/guide_data.dart';
import 'package:http/http.dart' as http;

/// What went wrong talking to GitHub, for the log; the person is told only
/// that it didn't work.
class GitHubException implements Exception {
  GitHubException(this.message);

  final String message;

  @override
  String toString() => 'GitHubException: $message';
}

/// A pull request that was opened.
class Opened {
  const Opened(this.url, this.number);

  final Uri url;
  final int number;
}

/// Opens pull requests on the data repository for corrections made on the
/// site, as the account [token] belongs to (a bot's, with permission to
/// write branches and pull requests there and nowhere else).
///
/// Only GitHub's REST API, through [client]; nothing site-specific is
/// assumed but the repository's name and where the facts tree is in it.
class DataRepository {
  DataRepository({
    required this.repository,
    required this.token,
    this.factsPath = 'facts',
    http.Client? client,
    Uri? api,
  }) : _client = client ?? http.Client(),
       _api = api ?? Uri.parse('https://api.github.com');

  /// `owner/name`.
  final String repository;
  final String token;

  /// Where the facts tree is in the repository.
  final String factsPath;

  final http.Client _client;
  final Uri _api;

  /// Proposes [change] -- the source's file as it should be, given what it
  /// was (or null if there's none yet) -- in a pull request with [title]
  /// and [body], labelled [label]. The facts' evidence is the pull request
  /// itself, which doesn't exist until it's opened: [change] is called
  /// again with its address once it is, and that version committed on top.
  Future<Opened> propose({
    required String relativePath,
    required SourceFacts Function(SourceFacts? existing, Uri pullRequest)
    change,
    required String title,
    required String body,
    required String branch,
    String? label,
  }) async {
    final base = (await _get('/repos/$repository'))['default_branch'] as String;
    final head = await _get('/repos/$repository/git/ref/heads/$base');
    final sha = (head['object'] as Map<String, dynamic>)['sha'] as String;
    await _send('POST', '/repos/$repository/git/refs', {
      'ref': 'refs/heads/$branch',
      'sha': sha,
    });

    final path = '$factsPath/$relativePath';
    final current = await _contents(path, base);
    final existing = current == null
        ? null
        : SourceFacts.fromYaml(current.text);
    final pending = Uri.https('github.com', '/$repository/tree/$branch');
    final first = await _put(
      path,
      branch: branch,
      text: change(existing, pending).toYaml(),
      message: title,
      sha: current?.sha,
    );

    final pr = await _send('POST', '/repos/$repository/pulls', {
      'title': title,
      'head': branch,
      'base': base,
      'body': body,
      'maintainer_can_modify': true,
    });
    final opened = Opened(
      Uri.parse(pr['html_url'] as String),
      pr['number'] as int,
    );
    await _put(
      path,
      branch: branch,
      text: change(existing, opened.url).toYaml(),
      message: 'Evidence: pull request #${opened.number}',
      sha: first,
    );
    if (label != null) {
      try {
        await _send(
          'POST',
          '/repos/$repository/issues/${opened.number}/labels',
          {
            'labels': [label],
          },
        );
      } on GitHubException {
        // A label is a convenience; the pull request stands without it.
      }
    }
    return opened;
  }

  Future<({String text, String sha})?> _contents(
    String path,
    String ref,
  ) async {
    final response = await _client.get(
      _uri('/repos/$repository/contents/$path', {'ref': ref}),
      headers: _headers,
    );
    if (response.statusCode == 404) return null;
    final json = _decode(response, 'read $path');
    final content = (json['content'] as String).replaceAll('\n', '');
    return (
      text: utf8.decode(base64.decode(content)),
      sha: json['sha'] as String,
    );
  }

  /// Commits [text] as [path] on [branch]; the new file's blob SHA.
  Future<String> _put(
    String path, {
    required String branch,
    required String text,
    required String message,
    String? sha,
  }) async {
    final json = await _send('PUT', '/repos/$repository/contents/$path', {
      'message': message,
      'content': base64.encode(utf8.encode(text)),
      'branch': branch,
      'sha': ?sha,
    });
    return (json['content'] as Map<String, dynamic>)['sha'] as String;
  }

  Future<Map<String, dynamic>> _get(String path) async =>
      _decode(await _client.get(_uri(path), headers: _headers), 'GET $path');

  Future<Map<String, dynamic>> _send(
    String method,
    String path,
    Map<String, dynamic> body,
  ) async {
    final request = http.Request(method, _uri(path))
      ..headers.addAll(_headers)
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode(body);
    final response = await http.Response.fromStream(
      await _client.send(request),
    );
    return _decode(response, '$method $path');
  }

  Uri _uri(String path, [Map<String, String>? query]) =>
      _api.replace(path: '${_api.path}$path', queryParameters: query);

  Map<String, String> get _headers => {
    'authorization': 'Bearer $token',
    'accept': 'application/vnd.github+json',
    'x-github-api-version': '2022-11-28',
    'user-agent': 'shackrat-guide-site',
  };

  static Map<String, dynamic> _decode(http.Response response, String what) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GitHubException('$what: ${response.statusCode} ${response.body}');
    }
    final json = jsonDecode(response.body);
    if (json is! Map<String, dynamic>) {
      throw GitHubException('$what: not an object');
    }
    return json;
  }
}
