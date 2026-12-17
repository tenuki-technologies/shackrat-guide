import 'package:yaml/yaml.dart';

/// A host name as it's compared: lower case, without the trailing dot a
/// fully qualified name can have. `blocked.example.` is the same host as
/// `blocked.example`, and a blocklist that didn't know so would be one
/// character from useless.
String normalizeHost(String host) {
  var name = host.trim().toLowerCase();
  while (name.endsWith('.')) {
    name = name.substring(0, name.length - 1);
  }
  return name;
}

/// One host the crawler must never read, and why.
class SourceRule {
  SourceRule(String host, this.why) : host = normalizeHost(host);

  /// A host name, lower case: `example.org`. It covers the host's own
  /// subdomains too.
  final String host;

  /// The reason, in words, so that anyone can see the list's choices were
  /// made and not just made.
  final String why;

  /// Whether [url] is on this host, or a subdomain of it.
  bool covers(Uri url) {
    final name = normalizeHost(url.host);
    return name == host || name.endsWith('.$host');
  }
}

/// The hosts the crawler never reads (guide/sources/blocked.yaml).
///
/// A blocklist, not a list of what's allowed: anything not on it may be
/// read. What keeps that safe is where the crawler goes, not this list --
/// it starts from the clubs in the clubs folder and stays on their own sites --
/// so this is the net under that, for the encumbered hosts we know of.
/// **Every address is asked about, not just the first one**: a club's page
/// that redirects to a blocked host must be refused when it does.
class SourcePolicy {
  const SourcePolicy({required this.blocked});

  final List<SourceRule> blocked;

  /// The policy in [yaml]: `blocked:`, a list of `host:` and `why:`.
  /// [FormatException] if it isn't one, or a rule has no reason.
  factory SourcePolicy.parse(String yaml) {
    final Object? document = loadYaml(yaml);
    if (document is! YamlMap) {
      throw const FormatException('The blocked file must be a map');
    }
    if (document.containsKey('allowed')) {
      throw const FormatException(
        'There is no allowed list: the crawler reads what it may unless a '
        'host is blocked. Move the host to the clubs folder, or drop it',
      );
    }
    final list = document['blocked'];
    if (list == null) return const SourcePolicy(blocked: []);
    if (list is! YamlList) {
      throw const FormatException('"blocked" must be a list');
    }
    return SourcePolicy(
      blocked: [
        for (final item in list)
          if (item is YamlMap &&
              item['host'] is String &&
              item['why'] is String)
            _rule(item['host'] as String, item['why'] as String)
          else
            throw FormatException(
              'Each of "blocked" needs a host and a why: $item',
            ),
      ],
    );
  }

  static SourceRule _rule(String host, String why) {
    final name = normalizeHost(host);
    if (name.isEmpty || name.contains('/') || name.contains(' ')) {
      throw FormatException('"$host" is not a host name');
    }
    if (why.trim().isEmpty) {
      throw FormatException('$name has no reason');
    }
    return SourceRule(name, why.trim());
  }

  /// Why [url] mustn't be read, or null if it may be.
  String? refusal(Uri url) {
    if (url.scheme != 'http' && url.scheme != 'https') {
      return 'only web pages are read, not ${url.scheme}:';
    }
    if (normalizeHost(url.host).isEmpty) return 'not an address';
    for (final rule in blocked) {
      if (rule.covers(url)) return '${rule.host} is blocked: ${rule.why}';
    }
    return null;
  }

  bool allows(Uri url) => refusal(url) == null;
}
