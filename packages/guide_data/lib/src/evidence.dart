import 'fields.dart';

/// How a page's words came to us.
enum EvidenceHow {
  /// Our crawler fetched the page, under robots.txt and the block list: the
  /// usual case, and what a file with no `how` means.
  fetched,

  /// **A person copied it from the page in a browser and gave it to us.**
  /// Our program didn't ask the site for it. Kept apart because it can
  /// matter, legally and otherwise: it was read by a person, in the way
  /// the site offers to people.
  copied,

  /// **A person told us**, in a correction to the Guide: the [Evidence.url]
  /// is the pull request it came in (opened by them on GitHub, or for them
  /// by the website's form), and [Evidence.retrievedAt] when it was made.
  /// What's published is that it was said, where and when; never who said
  /// it (docs/GUIDE.md, "Corrections").
  submitted,
}

/// Where a fact was read: the page, and when it was read. The crawler
/// also holds the words that said it, but they aren't published.
///
/// This is what makes the directory's data shown to be clean. A fact with
/// no evidence isn't published, and a wrong one can be traced to the page
/// that misled us (docs/GUIDE.md, "What 'no encumbered data' means").
class Evidence {
  const Evidence({
    required this.url,
    required this.retrievedAt,
    this.excerpt,
    this.how = EvidenceHow.fetched,
    this.sha256,
  });

  /// The page, as it was fetched.
  final Uri url;

  /// When it was fetched, in UTC: pages change, and this says which
  /// version was read.
  final DateTime retrievedAt;

  /// The words on the page that the fact was taken from, as they were
  /// written: the crawler's, for checking an entry against its page when
  /// asked. **Never published** -- they're someone else's words, which our
  /// licence can't cover (docs/GUIDE.md, 11 Oct 2026) -- so null in a
  /// published file, and [toJson] leaves them out unless told to.
  final String? excerpt;

  /// How the page's words reached us: [EvidenceHow.fetched] by the crawler,
  /// or [EvidenceHow.copied] by a person. Written to the file only when it
  /// isn't the usual, so a file without it is a fetched page.
  final EvidenceHow how;

  /// For [EvidenceHow.copied]: the SHA-256 of the text that was given to us,
  /// in hex, so that this fact can be tied to the copy we kept (not
  /// published) and to nothing else.
  final String? sha256;

  /// This as a published file has it: the address and the date. The
  /// [excerpt] goes in only with [withExcerpt], for the crawler's own
  /// records, so that writing a published file can't include it by
  /// forgetting something.
  Map<String, dynamic> toJson({bool withExcerpt = false}) => {
    'url': url.toString(),
    'retrievedAt': retrievedAt.toUtc().toIso8601String(),
    if (how != EvidenceHow.fetched) 'how': how.name,
    'sha256': ?sha256,
    if (withExcerpt && excerpt != null) 'excerpt': excerpt,
  };

  factory Evidence.fromJson(Map<String, dynamic> json) {
    final url = Uri.tryParse(requiredString(json, 'url'));
    final retrieved = DateTime.tryParse(requiredString(json, 'retrievedAt'));
    if (url == null || !url.hasScheme) {
      throw FormatException('"url" is not an address', json);
    }
    if (retrieved == null) {
      throw FormatException('"retrievedAt" is not a date and time', json);
    }
    return Evidence(
      url: url,
      retrievedAt: retrieved.toUtc(),
      excerpt: optionalString(json, 'excerpt'),
      how: json['how'] == null
          ? EvidenceHow.fetched
          : enumNamed(EvidenceHow.values, requiredString(json, 'how'), 'how'),
      sha256: optionalString(json, 'sha256'),
    );
  }
}
