import 'dart:io';

import 'package:args/args.dart';
import 'package:guide_crawler/guide_crawler.dart' show SourcePolicy;
import 'package:guide_data/facts_tree.dart';
import 'package:guide_site/guide_site.dart';
import 'package:shelf/shelf_io.dart' as io;

/// Serves the website. Settings that are secret come from the environment,
/// never the command line (which other users of the machine can see):
///
/// - `GUIDE_GITHUB_TOKEN`: a token that may write branches and pull
///   requests on the data repository. Without it, a correction is shown,
///   not sent.
/// - `GUIDE_TURNSTILE_SITE_KEY` and `GUIDE_TURNSTILE_SECRET`: Cloudflare
///   Turnstile's keys, to keep programs from filling the form in.
Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addOption(
      'facts',
      help: 'The facts tree it serves: the data repository\'s facts/.',
      defaultsTo: '../../data/facts',
    )
    ..addOption(
      'blocked',
      help: 'The block list: a correction may not rest on a page on it.',
      defaultsTo: '../../sources/blocked.yaml',
    )
    ..addOption(
      'repository',
      help: 'The data repository, owner/name, that corrections go to.',
    )
    ..addOption(
      'repository-facts',
      help: 'Where the facts tree is in the data repository.',
      defaultsTo: 'facts',
    )
    ..addOption('site-url', help: 'The site\'s own address, for links to it.')
    ..addOption(
      'contact',
      help: 'An address to write to instead of using the form, shown as is.',
    )
    ..addOption('host', defaultsTo: '127.0.0.1')
    ..addOption('port', defaultsTo: '8080')
    ..addFlag(
      'trust-proxy',
      help:
          'Take the address a request came from from the proxy in front '
          '(CF-Connecting-IP, X-Forwarded-For). Only behind one.',
    )
    ..addFlag('help', abbr: 'h', negatable: false);
  final ArgResults options;
  try {
    options = parser.parse(args);
  } on FormatException catch (e) {
    stderr.writeln('${e.message}\n\n${parser.usage}');
    exit(64);
  }
  if (options.flag('help')) {
    stdout.writeln('Serves the ShackRat Guide website.\n\n${parser.usage}');
    return;
  }

  final env = Platform.environment;
  final tree = FactsTree(Directory(options.option('facts')!));
  Listing read() {
    final listing = Listing(tree.readAll());
    stdout.writeln('Serving ${listing.length} repeaters.');
    return listing;
  }

  var listing = read();
  // The data is read again on SIGHUP: after `git pull` in the data
  // repository, say, so a merged correction shows without a restart.
  if (!Platform.isWindows) {
    ProcessSignal.sighup.watch().listen((_) {
      try {
        listing = read();
      } on FormatException catch (e) {
        stderr.writeln('Not reloaded, the old data stays: ${e.message}');
      }
    });
  }

  final repositoryName = options.option('repository');
  final token = env['GUIDE_GITHUB_TOKEN'];
  final repository = repositoryName != null && token != null
      ? DataRepository(
          repository: repositoryName,
          token: token,
          factsPath: options.option('repository-facts')!,
        )
      : null;
  if (repository == null) {
    stdout.writeln(
      'Not sending corrections: needs --repository and GUIDE_GITHUB_TOKEN.',
    );
  }
  final siteKey = env['GUIDE_TURNSTILE_SITE_KEY'];
  final secret = env['GUIDE_TURNSTILE_SECRET'];
  final turnstile = siteKey != null && secret != null
      ? Turnstile(siteKey: siteKey, secret: secret)
      : null;
  if (repository != null && turnstile == null) {
    stdout.writeln(
      'Warning: corrections are sent, and no Turnstile guards '
      'the form. Set GUIDE_TURNSTILE_SITE_KEY and GUIDE_TURNSTILE_SECRET.',
    );
  }
  final siteUrl = options.option('site-url');

  final site = Site(
    listing: () => listing,
    config: SiteConfig(
      dataRepository: repositoryName,
      contact: options.option('contact'),
      turnstileSiteKey: turnstile?.siteKey,
      takingCorrections: repository != null,
    ),
    policy: SourcePolicy.parse(
      File(options.option('blocked')!).readAsStringSync(),
    ),
    repository: repository,
    turnstile: turnstile,
    trustProxy: options.flag('trust-proxy'),
    siteUrl: siteUrl == null ? null : Uri.parse(siteUrl),
  );
  final server = await io.serve(
    site.handler,
    options.option('host')!,
    int.parse(options.option('port')!),
  );
  stdout.writeln('At http://${server.address.host}:${server.port}/');
  // Stopped as a container is (SIGTERM, which PID 1 otherwise ignores) or
  // by Ctrl-C: what's being answered is finished first.
  for (final signal in [
    ProcessSignal.sigint,
    if (!Platform.isWindows) ProcessSignal.sigterm,
  ]) {
    signal.watch().listen((_) async {
      await server.close();
      exit(0);
    });
  }
}
