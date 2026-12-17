import 'package:guide_data/guide_data.dart';
import 'package:guide_site/guide_site.dart';
import 'package:test/test.dart';

import 'fake_github.dart';
import 'helpers.dart';

void main() {
  SourceFacts Function(SourceFacts?, Uri) change(String owner) =>
      (existing, pr) => SourceFacts(
        source: communitySource,
        callsign: 'W0TST',
        outputHz: 146940000,
        owner: owner,
        pages: [
          ...?existing?.pages,
          Evidence(url: pr, retrievedAt: read, how: EvidenceHow.submitted),
        ],
      );

  Future<Opened> propose(FakeGitHub github, {String owner = 'A Club'}) =>
      DataRepository(
        repository: 'o/data',
        token: 'secret',
        client: github.client,
      ).propose(
        relativePath: 'w0tst/146.940/community.yaml',
        change: change(owner),
        title: 'Correct W0TST 146.940 MHz',
        body: 'The body',
        branch: 'correction/w0tst-146.940-1',
        label: 'correction',
      );

  test('opens a pull request whose evidence is itself', () async {
    final github = FakeGitHub();
    final opened = await propose(github);

    expect(opened.number, 1);
    expect(opened.url, Uri.parse('https://github.com/o/data/pull/1'));
    expect(github.token, 'Bearer secret');
    final pr = github.pulls.single;
    expect(pr['head'], 'correction/w0tst-146.940-1');
    expect(pr['base'], FakeGitHub.base);
    expect(pr['title'], 'Correct W0TST 146.940 MHz');
    expect(github.labels[1], ['correction']);

    final file = SourceFacts.fromYaml(
      github
          .branches['correction/w0tst-146.940-1']!['facts/w0tst/146.940/community.yaml']!,
    );
    expect(file.owner, 'A Club');
    expect(file.pages.single.url, opened.url);
    expect(file.pages.single.how, EvidenceHow.submitted);
  });

  test('builds on a correction already there', () async {
    final earlier = said(
      communitySource,
      location: const Location(city: 'Ames'),
      how: EvidenceHow.submitted,
    );
    final github = FakeGitHub(
      files: {'facts/w0tst/146.940/community.yaml': earlier.toYaml()},
    );
    await propose(github);
    final file = SourceFacts.fromYaml(
      github.branches.values.single['facts/w0tst/146.940/community.yaml']!,
    );
    expect(file.pages, hasLength(2));
    expect(file.pages.first.url, earlier.pages.single.url);
  });

  test('says what failed, and opens nothing after it', () async {
    final github = FakeGitHub(failOn: 'PUT');
    await expectLater(propose(github), throwsA(isA<GitHubException>()));
    expect(github.pulls, isEmpty);
  });

  test('stands without its label', () async {
    final github = FakeGitHub(failOn: 'POST /repos/o/data/issues');
    final opened = await propose(github);
    expect(opened.number, 1);
  });
}
